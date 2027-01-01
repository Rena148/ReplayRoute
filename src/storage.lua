-- A v2 snapshot remains authoritative for the history. For large queues,
-- journal a single new row or a move against that exact snapshot. Compact
-- at completion, before another edit or on shutdown.
ffi.cdef[[BOOL DeleteFileW(LPCWSTR);]]
local intent_path=state_path..'.intent'
local intent_id,append_row
local snapshot_id,snapshot_tag,saved_count
local function serialize(rows,checkpoint)
    local d = obs.obs_data_create()
    obs.obs_data_set_int(d,'version',2)
    local arr = obs.obs_data_array_create()
    for _,item in ipairs(rows or queue) do
        local row = obs.obs_data_create()
        -- A fresh save can carry its rename intent in the same v2 record.
        -- In memory it remains pending until the timer rechecks the paths.
        -- After a crash even an older reader sees a normal recoverable move.
        local plan=item.plan
        if item.phase~='pending' or item.dst~='' then plan=nil end
        for _,f in ipairs(fields) do
            local v=item[f]
            if plan then
                if f=='dst' then v=plan.dst elseif f=='phase' then v='moving' end
            end
            if v and v~='' and v~=0 and not (f=='original' and v==item.src) then
                obs.obs_data_set_string(row,f,tostring(v))
            end
        end
        obs.obs_data_array_push_back(arr,row); obs.obs_data_release(row)
    end
    obs.obs_data_set_array(d,'queue',arr); obs.obs_data_array_release(arr)
    if checkpoint then
        obs.obs_data_set_string(d,'base_id',checkpoint)
    else
        obs.obs_data_set_string(d,'history',table.concat(history,'\n'))
    end
    return d
end
local function persist(rows)
    if not loaded then return true end
    local d = serialize(rows)
    -- Keep the tag inside both files so an exact copy of the checkpoint
    -- remains recoverable even when Windows gives it a new file id.
    local tag=string.format('%.0f/%d/%d',obs.os_gettime_ns(),os.time(),rr.serial)
    if snapshot_id then tag=tag..'/'..snapshot_id end
    obs.obs_data_set_string(d,'snapshot_tag',tag)
    if intent_id then obs.obs_data_set_string(d,'compacted_intent',intent_id) end
    local ok = obs.obs_data_save_json_safe(d,state_path,'tmp','bak')
    obs.obs_data_release(d)
    storage_ok = ok
    if ok then
        saved_count=#(rows or queue)
        snapshot_id=rr.identity(state_path)
        snapshot_tag=tag
        append_row=nil
        rr.history_dirty=false
        if intent_id and rr.identity(intent_path)==intent_id then
            -- The checkpoint supersedes the journal even if a lock delays cleanup.
            if kernel32.DeleteFileW(to_wide(intent_path))~=0 then intent_id=nil end
        end
    end
    if not ok then status = tr('ERROR: unable to save the queue. Clip moves are paused. ','ERROR: no se pudo guardar la cola. Movimientos en pausa. ')..state_path end
    return ok
end
local function journal(item,append)
    local d=serialize({item},snapshot_id)
    if append then obs.obs_data_set_string(d,'append_to',snapshot_tag) end
    local ok=obs.obs_data_save_json_safe(d,intent_path,'tmp','bak')
    obs.obs_data_release(d)
    if ok then
        intent_id=rr.identity(intent_path)
        if intent_id then return true end
    end
    status=tr('Cannot journal move. Check permissions.','No se pudo registrar el movimiento. Revisa los permisos.')
    storage_ok=false
    return false
end
function rr.persist_new(item)
    -- Only append when no rows have been displaced, edited or omitted.
    if not storage_ok or append_row or not valid_base(item.base or '') or not valid_base(item.src) or #queue<64 or not saved_count or #queue~=saved_count+1
        or not snapshot_id or snapshot_tag=='' or exists(intent_path)
        or rr.identity(state_path)~=snapshot_id then return persist() end
    if not journal(item,true) then return false end
    append_row=item
    return true
end
function rr.persist_intent(item,plan)
    -- Only a live, unconsumed plan can avoid a second write. Never infer
    -- durability from a recovered .bak or an externally replaced state file.
    if plan and plan.src==item.src and plan.id==item.file_id and plan.dst==item.dst
        and snapshot_id and rr.identity(state_path)==snapshot_id then
        -- A burst may have added one more item to the journal on top
        -- of the snapshot holding this plan. Check both files in that case.
        if append_row and saved_count+1==#queue then
            if intent_id and rr.identity(intent_path)==intent_id then return true end
        elseif not append_row and not exists(intent_path) and saved_count==#queue then
            return true
        end
    end
    if #queue<64 or not snapshot_id or rr.identity(state_path)~=snapshot_id then return persist() end
    if append_row and append_row==item and intent_id and rr.identity(intent_path)==intent_id then
        return journal(item,true)
    end
    if exists(intent_path) or append_row or saved_count~=#queue then return persist() end
    -- An existing pending row needs only the transition to moving.
    return journal({src=item.src,dst=item.dst,file_id=item.file_id,phase='moving'})
end
local read_queue
local function recover_intent(compacted)
    -- A power cut can fall between rotating the pending journal to .bak
    -- and installing its replacement. Only that same snapshot may claim it.
    local backup=not exists(intent_path)
    local path=backup and intent_path..'.bak' or intent_path
    if backup and not exists(path) then return true end
    local d=obs.obs_data_create_from_json_file_safe(path,'bak')
    if not d then return backup end
    local base=obs.obs_data_get_string(d,'base_id')
    local tag=obs.obs_data_get_string(d,'append_to')
    if backup and (tag=='' or tag~=snapshot_tag) then obs.obs_data_release(d);return true end
    local arr=obs.obs_data_get_array(d,'queue')
    local rows=arr and obs.obs_data_array_count(arr)==1 and obs.obs_data_get_int(d,'version')==2 and read_queue(arr)
    if arr then obs.obs_data_array_release(arr) end
    obs.obs_data_release(d)
    local row=rows and rows[1]
    if not row or base=='' or row.file_id=='' or not valid_base(row.src) then return false end
    local src,dst,id=row.src,row.dst,row.file_id
    if row.phase=='moving' then
        if not valid_base(dst) then return false end
    elseif row.phase~='pending' or tag=='' or dst~='' then return false end
    intent_id=rr.identity(intent_path)
    local current=snapshot_id
    if (not backup and not intent_id) or not current then return false end
    if intent_id and intent_id==compacted then return true end
    if tag~='' and tag==snapshot_tag then
        if not valid_base(row.base) or row.stamp=='' then return false end
        for _,item in ipairs(queue) do
            -- Two hard links may legitimately share an id. The index
            -- reserves paths, and move_one verifies both ends separately.
            if key(item.src)==key(src) then return false end
        end
        queue[#queue+1]=row
        append_row=row
        return true
    end
    if base~=current then
        -- A successful checkpoint can race a shutdown before cleanup. Only
        -- retire a stale intent if the move has a matching receipt on disk.
        for _,item in ipairs(queue) do
            if item.file_id==id then
                if key(item.src)==key(dst) then return true end
                if key(item.src)==key(src) and (item.phase=='blocked' or item.phase=='pending' or item.phase=='moving') then
                    -- A restored backup can have a different checkpoint ID.
                    -- Let move_one distinguish a reused source from a hard link.
                    if rr.local_path(dst) and rr.after_rename(id,rr.identity(dst)) then
                        item.dst=dst;item.phase='moving';item.next=0
                    end
                    return true
                end
                if rr.local_path(item.src) and rr.identity(item.src)==id then return true end
            end
        end
        return false
    end
    if tag~='' then return false end
    for _,item in ipairs(queue) do
        if key(item.src)==key(src) and (item.phase=='pending' or item.phase=='moving')
            and (item.file_id=='' or item.file_id==id) then
            item.file_id=id;item.dst=dst;item.phase='moving';item.next=0
            return true
        end
    end
    return false
end
-- Keep the file identity independently of undo history. Legacy v2 rows can
-- supply a signature, or acquire their first identity on their next move.
local function present(s) return s and s~='' end
local function expected_id(row)
    if present(row.file_id) then return row.file_id end
    if present(row.signature) then return row.signature end
end
local unsettled={pending=true,moving=true,blocked=true,undoing=true}
read_queue=function(arr)
    local settled={done=true,auto_routed=true,unclassified=true,review=true,undone=true}
    local rows,seen={},{}
    for i=0,obs.obs_data_array_count(arr)-1 do
        local row = obs.obs_data_array_item(arr,i)
        if not row then return end
        local item = {}
        for _,f in ipairs(fields) do item[f] = obs.obs_data_get_string(row,f) end
        obs.obs_data_release(row)
        if item.original=='' then item.original=item.src end
        local phase=item.phase
        if item.src:match('^%s*$') or not (settled[phase] or unsettled[phase]) then return end
        if (phase=='moving' or phase=='undoing') and item.dst=='' then return end
        if phase=='undoing' and (item.dst~=item.undo_from or item.signature=='') then return end
        item.attempts = tonumber(item.attempts) or 0; item.next = tonumber(item.next) or 0
        local path=key(item.src)
        local index=seen[path]
        if index then
            -- Older versions could retain the receipt of a deleted clip
            -- after reusing its destination. Only a verified owner wins.
            local previous=rows[index]
            if unsettled[phase] or unsettled[previous.phase] or not rr.local_path(item.src) then return end
            local actual=rr.identity(item.src)
            if not actual then return end
            if expected_id(item)==actual then rows[index]=item
            elseif expected_id(previous)~=actual then return end
        else
            rows[#rows+1]=item
            seen[path]=#rows
        end
    end
    return rows
end
local function restore()
    local d = obs.obs_data_create_from_json_file_safe(state_path,'bak')
    if not d then
        if exists(state_path) or exists(state_path..'.bak') or exists(intent_path) then
            status = tr('ERROR: unreadable queue. Inspect the preserved JSON file.','ERROR: cola ilegible. Revisa el archivo JSON conservado.')
            storage_ok = false; return false
        end
        return true
    end
    if obs.obs_data_get_int(d,'version') ~= 2 then
        obs.obs_data_release(d); status = tr('ERROR: unsupported queue version','ERROR: versión de cola incompatible'); storage_ok=false; return false
    end
    local arr = obs.obs_data_get_array(d,'queue')
    local rows=arr and read_queue(arr)
    if arr then obs.obs_data_array_release(arr) end
    if not rows then
        obs.obs_data_release(d)
        storage_ok=false
        status=tr('Invalid queue. Inspect the preserved JSON file.','Cola no válida. Revisa el archivo JSON conservado.')
        return false
    end
    for i,item in ipairs(rows) do queue[i]=item end
    for line in obs.obs_data_get_string(d,'history'):gmatch('[^\n]+') do table.insert(history,line) end
    while #history>80 do table.remove(history,1) end
    saved_count=#queue
    snapshot_id=rr.identity(state_path)
    snapshot_tag=obs.obs_data_get_string(d,'snapshot_tag')
    local compacted=obs.obs_data_get_string(d,'compacted_intent')
    obs.obs_data_release(d)
    if not recover_intent(compacted) then
        storage_ok=false
        status=tr('Inspect the preserved movement journal.','Revisa el registro de movimiento conservado.')..' '..intent_path
        return false
    end
    -- OBS saves preferences independently. A crash can leave the serial
    -- older than the durable queue, including the last append.
    for _,item in ipairs(queue) do
        local serial=tonumber(item.stamp:sub(21))
        if serial and serial>rr.serial and serial<2147483647 then rr.serial=serial end
    end
    if settings_ref then obs.obs_data_set_int(settings_ref,'rr_serial',rr.serial) end
    return true
end
local function rules_text(rules)
    local lines={}; for exe,folder in pairs(rules or game_rules) do table.insert(lines,exe..' = '..folder) end
    table.sort(lines); return table.concat(lines,'\n')
end
local learned={}
local default_rules = rules_text()
local function parse_rules(text)
    local out={}
    for line in text:gmatch('[^\r\n]+') do
        if not line:match('^%s*$') then
            local exe,folder=line:match('^%s*(.-)%s*=%s*(.-)%s*$')
            if not exe or not exe:lower():match('%.exe$') or exe:find('[%c/\\:*?"<>|]') or not safe_folder(folder) then
                return nil,tr('Invalid rule: ','Regla no válida: ')..line
            end
            exe=exe:lower()
            if out[exe] then return nil,tr('Duplicate executable: ','Ejecutable duplicado: ')..exe end
            out[exe]=folder
        end
    end
    return out
end
