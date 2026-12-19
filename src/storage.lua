-- With large queues the pending row is already durable. Journal only the
-- pending -> moving transition and compact it on the next full checkpoint.
-- Bind the intent to that exact snapshot, not just a reusable source path.
ffi.cdef[[BOOL DeleteFileW(LPCWSTR);]]
local intent_path=state_path..'.intent'
local intent_id
local function serialize(rows)
    local d = obs.obs_data_create()
    obs.obs_data_set_int(d,'version',2)
    local arr = obs.obs_data_array_create()
    for _,item in ipairs(rows or queue) do
        local row = obs.obs_data_create()
        for _,f in ipairs(fields) do
            local v=item[f]
            if v and v~='' and v~=0 then obs.obs_data_set_string(row,f,tostring(v)) end
        end
        obs.obs_data_array_push_back(arr,row); obs.obs_data_release(row)
    end
    obs.obs_data_set_array(d,'queue',arr); obs.obs_data_array_release(arr)
    obs.obs_data_set_string(d,'history',table.concat(history,'\n'))
    return d
end
local function persist(rows)
    if not loaded then return true end
    local d = serialize(rows)
    if intent_id then obs.obs_data_set_string(d,'compacted_intent',intent_id) end
    local ok = obs.obs_data_save_json_safe(d,state_path,'tmp','bak')
    obs.obs_data_release(d)
    storage_ok = ok
    if ok then
        rr.history_dirty=false
        if intent_id and rr.identity(intent_path)==intent_id then
            -- The checkpoint supersedes the journal even if a lock delays cleanup.
            if kernel32.DeleteFileW(to_wide(intent_path))~=0 then intent_id=nil end
        end
    end
    if not ok then status = tr('ERROR: unable to save the queue. Clip moves are paused. ','ERROR: no se pudo guardar la cola. Movimientos en pausa. ')..state_path end
    return ok
end
function rr.persist_intent(item)
    if #queue<1000 or exists(intent_path) then return persist() end
    local checkpoint=rr.identity(state_path)
    if not checkpoint then return persist() end
    local d=serialize({item})
    obs.obs_data_set_string(d,'base_id',checkpoint)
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
local function recover_intent(compacted)
    if not exists(intent_path) then return true end
    local d=obs.obs_data_create_from_json_file_safe(intent_path,'bak')
    if not d then return false end
    local base=obs.obs_data_get_string(d,'base_id')
    local arr=obs.obs_data_get_array(d,'queue')
    local row=arr and obs.obs_data_array_count(arr)==1 and obs.obs_data_array_item(arr,0)
    local src,dst,id
    if row and obs.obs_data_get_int(d,'version')==2 and obs.obs_data_get_string(row,'phase')=='moving' then
        src=obs.obs_data_get_string(row,'src')
        dst=obs.obs_data_get_string(row,'dst')
        id=obs.obs_data_get_string(row,'file_id')
    end
    if row then obs.obs_data_release(row) end
    if arr then obs.obs_data_array_release(arr) end
    obs.obs_data_release(d)
    if not src or src=='' or not valid_base(dst) or id=='' or base=='' then return false end
    intent_id=rr.identity(intent_path)
    local current=rr.identity(state_path)
    if not intent_id or not current then return false end
    if intent_id==compacted then return true end
    if base~=current then
        -- A successful checkpoint can race a shutdown before cleanup. Only
        -- retire a stale intent if the move has a matching receipt on disk.
        for _,item in ipairs(queue) do
            if item.file_id==id then
                if key(item.src)==key(dst) or (rr.local_path(item.src) and rr.identity(item.src)==id) then return true end
                if key(item.src)==key(src) and (item.phase=='blocked' or item.phase=='pending' or item.phase=='moving') then
                    -- A restored backup can have the same rows and a different file ID.
                    if rr.gone(src) and rr.local_path(dst) and rr.after_rename(id,rr.identity(dst)) then
                        item.dst=dst;item.phase='moving';item.next=0
                    end
                    return true
                end
            end
        end
        return false
    end
    for _,item in ipairs(queue) do
        if key(item.src)==key(src) and (item.phase=='pending' or item.phase=='moving')
            and (item.file_id=='' or item.file_id==id) then
            item.file_id=id;item.dst=dst;item.phase='moving';item.next=0
            return true
        end
    end
    return false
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
    if arr then
        local seen = {}
        for i=0,obs.obs_data_array_count(arr)-1 do
            local row = obs.obs_data_array_item(arr,i)
            local item = {}
            for _,f in ipairs(fields) do item[f] = obs.obs_data_get_string(row,f) end
            obs.obs_data_release(row)
            item.attempts = tonumber(item.attempts) or 0; item.next = tonumber(item.next) or 0
            if item.src ~= '' and not seen[key(item.src)] then
                seen[key(item.src)] = true; table.insert(queue,item)
            end
        end
        obs.obs_data_array_release(arr)
    end
    for line in obs.obs_data_get_string(d,'history'):gmatch('[^\n]+') do table.insert(history,line) end
    while #history>80 do table.remove(history,1) end
    local compacted=obs.obs_data_get_string(d,'compacted_intent')
    obs.obs_data_release(d)
    if not recover_intent(compacted) then
        storage_ok=false
        status=tr('Inspect the preserved movement journal.','Revisa el registro de movimiento conservado.')..' '..intent_path
        return false
    end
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
