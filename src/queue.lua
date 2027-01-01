-- Keep the timer and path reservations independent of the size of the
-- review history. Rows are still checkpointed in their original order.
local active,by_source,indexed={},{},0
local function index_row(item)
    by_source[key(item.src)]=item
    indexed=indexed+1
    if unsettled[item.phase] then active[#active+1]=item end
end
function rr.reindex()
    active,by_source,indexed={},{},0
    for _,item in ipairs(queue) do index_row(item) end
end
local function remove_row(item)
    for i=#queue,1,-1 do
        if queue[i]==item then
            table.remove(queue,i)
            rr.reindex()
            return
        end
    end
end
local function active_paths(except)
    local paths={}
    for _,row in ipairs(active) do
        if row~=except then
            paths[key(row.src)]=true
            if present(row.dst) then paths[key(row.dst)]=true end
            if row.plan then paths[key(row.plan.dst)]=true end
        end
    end
    return paths
end
-- Retire any stale receipt at the newly verified destination. An interrupted
-- operation may have been followed by a different recording at its source.
local function settle(item)
    local src,dst=key(item.src),key(item.dst)
    local old=by_source[dst]
    if old and old~=item and not unsettled[old.phase] then remove_row(old) end
    for i,entry in ipairs(active) do
        if entry==item then table.remove(active,i); break end
    end
    by_source[src]=nil
    by_source[dst]=item
    item.src=item.dst;item.dst='';item.base=''
end

local function destination(item,preview,planning)
    local folder=item.folder~='' and item.folder or default_folder
    local base=rr.base(item)
    if not valid_base(base) or not safe_folder(folder) then return nil,tr('Invalid destination','Destino no válido') end
    local dir,why=rr.clip_dir(item,folder)
    if not dir then return nil,why end
    if kernel32.GetDriveTypeW(to_wide(base:sub(1,3)))==4 then return nil,tr('Network drive: choose a local destination','Unidad de red: usa una ruta local') end
    -- Never allow cross-volume copying in OBS's timer callback.
    if item.src:sub(1,2):lower()~=dir:sub(1,2):lower() then
        return nil,tr('Different drive. Use the OBS folder, then select Retry with current destination.',
            'Unidad distinta. Usa la carpeta de OBS y elige Reintentar con destino actual.')
    end
    -- A prediction never creates directories or authorizes a move. Keep
    -- mount resolution on the delivery tick, including for planned clips.
    if not planning and not same_volume(item.src,dir) then return nil,tr('Choose a folder on the same local volume as the clip','Elige una carpeta en el mismo volumen local que el clip') end
    local name=item.name and item.name~='' and item.name or get_filename_from_path(item.src)
    if not safe_folder(name) then return nil,tr('Invalid filename','Nombre de archivo no válido') end
    if not preview then
        local ok,err=mkdir(dir)
        if not ok then return nil,err end
    end
    local stem,ext=name:match('^(.*)(%.[^.]*)$'); stem=stem or name; ext=ext or ''
    local source=key(item.src)
    local active_paths_now=active_paths(item)
    -- Bound work in the saved-event callback for crowded destinations.
    for n=0,planning and 15 or 9999 do
        local path=join(dir,stem..(n==0 and '' or ' ('..n..')')..ext)
        local k=key(path)
        if k==source then return path end
        if not active_paths_now[k] and not exists(path) then
            if planning then
                local err=kernel32.GetLastError()
                if err~=2 and err~=3 then return nil end
            end
            return path
        end
    end
    return nil,tr('Too many filename collisions','Demasiados nombres repetidos')
end
local function fail(item,message,permanent)
    item.error=message; item.attempts=item.attempts+1
    item.phase=(permanent or item.attempts>=6) and 'blocked' or 'pending'
    item.next=os.time()+math.min(60,2^item.attempts)
    note(get_filename_from_path(item.src)..': '..message..' ['..item.phase..']')
    persist()
end
local function trim_completed(rows)
    local count=0
    for _,item in ipairs(rows) do if item.phase=='done' and (not item.undo_from or item.undo_from=='') then count=count+1 end end
    if count<=100 then return end
    local keep=1
    for _,item in ipairs(rows) do
        if item.phase=='done' and not present(item.undo_from) and count>100 then
            count=count-1
            if rows==queue then by_source[key(item.src)]=nil;indexed=indexed-1 end
        else
            rows[keep]=item
            keep=keep+1
        end
    end
    for i=#rows,keep,-1 do rows[i]=nil end
end
-- Only deliveries are eligible for automatic retirement. Never evict an
-- unresolved clip, interrupted operation or receipt on an unavailable volume.
function rr.bound_auto(rows)
    local count=0
    for i=#rows,1,-1 do
        local row=rows[i]
        if row.phase=='auto_routed' then
            count=count+1
            if count>500 and rr.local_path(row.src) and exists(row.src) then
                row.phase='done';row.routing=''
            end
        end
    end
end
-- The operation sequence is unique across reloads, including pending groups.
local sequence
local function next_sequence()
    if not sequence then
        sequence=0
        for _,row in ipairs(queue) do
            sequence=math.max(sequence,tonumber(row.seq) or 0,tonumber(row.batch) or 0,tonumber(row.undo_batch) or 0)
        end
    end
    sequence=sequence+1
    return tostring(sequence)
end

-- A receipt belongs to the clip, so it follows the file across moves and
-- survives a reload. Pipe and newline cannot occur in Windows file names.
local function receipt_id(row)
    return present(row.undo_batch) and row.undo_batch or '0'
end
local function can_undo(row)
    return (row.phase=='done' or row.phase=='auto_routed' or row.phase=='unclassified' or
        row.phase=='review' or row.phase=='undone') and present(row.undo_from) and present(row.signature)
end
local function receipts()
    local groups,index={},{}
    local function add(seq,id,row)
        local group=index[id]
        if not group then
            group={id=id,seq=0,count=0,rows={}}
            index[id]=group
            groups[#groups+1]=group
        end
        group.seq=math.max(group.seq,tonumber(seq) or 0)
        if not row or not can_undo(row) then group.busy=true end
        if row then
            group.count=group.count+1
            group.rows[group.count]=row
        end
    end
    for _,row in ipairs(queue) do
        if present(row.undo_from) then add(row.seq,receipt_id(row),row) end
        if present(row.undo_stack) then
            for seq,id in row.undo_stack:gmatch('(%d+)|(%d+)|[^\n]+\n') do add(seq,id) end
        end
        if present(row.batch) and (row.phase=='moving' or row.phase=='pending') then
            add(0,row.batch)
        end
    end
    table.sort(groups,function(a,b) return a.seq>b.seq end)
    return groups
end

local function remember_move(row)
    if present(row.undo_from) then
        row.undo_stack=table.concat({tonumber(row.seq) or 0,receipt_id(row),row.undo_from},'|')..'\n'..(row.undo_stack or '')
    end
    row.seq=next_sequence()
    row.undo_batch=present(row.batch) and row.batch or row.seq
    row.undo_from=norm(row.src)
    row.signature=row.file_id
    row.batch=''

    -- Expire complete operations together, including stacked receipts for
    -- earlier locations of the same file. Never discard an in-flight move.
    local groups=receipts()
    local expired,count={},0
    for _,g in ipairs(groups) do
        if g.seq>0 or g.count>0 then
            count=count+1
            if count>20 then expired[g.id]=true end
        end
    end
    if not next(expired) then return end
    for _,item in ipairs(queue) do
        if expired[receipt_id(item)] and can_undo(item) then
            item.undo_from='';item.undo_batch='';item.signature=''
        end
        if present(item.undo_stack) then
            item.undo_stack=item.undo_stack:gsub('%d+|(%d+)|[^\n]+\n',function(id)
                if expired[id] then return '' end
            end)
        end
    end
end

function rr.undo_groups()
    local result={}
    for _,g in ipairs(receipts()) do
        if not g.busy and g.count>0 then
            local name=get_filename_from_path(g.rows[1].src)
            g.label='#'..g.id..' · '..name..(g.count>1 and (' (+'..(g.count-1)..')') or '')
            result[#result+1]=g
        end
    end
    return result
end

-- Undoing a move exposes the previous receipt. Do not skip a newer
-- receipt just because its file is missing, locked, or has changed.
function rr.last()
    local row,last=nil,-1
    for _,r in ipairs(queue) do
        local seq=tonumber(r.seq) or 0
        if present(r.undo_from) and seq>last then row,last=r,seq end
    end
    if row and present(row.undo_from) and present(row.signature) then return row end
end
function rr.last_available()
    local row=rr.last()
    if row and can_undo(row) and rr.local_path(row.src) and rr.identity(row.src)==row.signature then return row end
end

local function complete(item)
    local verified=rr.after_rename(expected_id(item),rr.identity(item.dst))
    if not verified then
        -- Keep both paths reserved. An explicit retry can verify a delayed
        -- destination without repeating a rename that already succeeded.
        if key(item.src)==key(item.dst) then item.dst='' end
        fail(item,tr('Cannot confirm the moved file. Check the destination and retry.',
            'No se pudo verificar el archivo movido. Revisa el destino y reintenta.'),true)
        return false
    end
    item.file_id=verified
    -- Only the initial verified delivery of a new OBS event may edit timing.
    -- Undo, manual assignments and legacy rows never acquire this marker.
    local timing=''
    local proof=present(item.fix_tail) and item.fix_tail~='pending' and item.fix_tail or nil
    if proof or (item.fix_tail=='pending' and rr.fix_tail and not present(item.undo_from)
            and key(item.original)==key(item.src)) then
        local result,check=rr.correct_tail(item.dst,verified,proof)
        if result=='unverified' or (proof and result~='verified') or rr.identity(item.dst)~=verified then
            item.fix_tail=check or proof or ''
            if key(item.src)==key(item.dst) then item.dst='' end
            fail(item,tr('Check the MP4 at its destination. Could not verify the timing edit.',
                'Revisa el MP4 en su destino. No se pudo verificar el ajuste de tiempo.'),true)
            return false
        elseif result=='skipped' then
            timing=tr(' | Timing check skipped',' | Comprobación de tiempo omitida')
        elseif type(result)=='number' then
            timing=tr(' | Final frame advanced by ',' | Último fotograma adelantado ')
                ..string.format('%.2f ms',result*1000/120)
        end
    end
    item.fix_tail=''
    if key(item.src)~=key(item.dst) then remember_move(item) end
    settle(item)
    item.batch='';item.error='';item.attempts=0
    item.phase=item.folder=='' and 'unclassified' or (item.routing=='auto' and 'auto_routed' or 'done')
    if item.routing=='auto' and not game_rules[item.exe] and settings_ref and config_error=='' then
        learned[item.exe]=item.folder
        game_rules[item.exe]=item.folder
        obs.obs_data_set_string(settings_ref,'game_rules_v2',rules_text())
        obs.obs_data_set_string(settings_ref,'learned_games',rules_text(learned))
    end
    note(tr('Saved: ','Guardado: ')..item.src..' | '..rr.translate(item.reason)..timing)
    if item.phase=='auto_routed' then rr.bound_auto(queue) end
    trim_completed(queue)
    return persist()
end

-- A completed rename can be followed by a new capture at the old path
-- before the journal is replayed. An inaccessible source or a second hard
-- link to the same file does not prove that the rename completed.
local function left_source(src,actual,expected)
    if actual then return not rr.after_rename(expected,actual) end
    return rr.gone(src)
end

-- Journal the destination for every member before moving the first clip.
-- A paused item is retried explicitly, not on every turn of the OBS timer.
function rr.finish_undo(item)
    local src,dst,expected=item.src,item.dst,item.signature
    item.next=-1
    if not present(expected) or not rr.local_path(src) or not rr.local_path(dst) or dst~=item.undo_from then
        note(tr('Undo paused: drive unavailable','Deshacer en pausa: unidad no disponible'))
        return false
    end
    local actual=rr.identity(src)
    if actual==expected then
        local parent=rr.parent(dst)
        if exists(dst) or active_paths(item)[key(dst)] or not same_volume(src,parent) or not mkdir(parent)
            or rr.identity(src)~=expected or kernel32.MoveFileExW(to_wide(src),to_wide(dst),0)==0 then
            note(tr('Undo paused: check the original path or file lock','Deshacer en pausa: revisa la ruta original o el bloqueo'))
            return false
        end
    elseif not left_source(src,actual,expected) then
        note(tr('Undo paused: file changed or unavailable','Deshacer en pausa: archivo modificado o no disponible'))
        return false
    end
    expected=rr.after_rename(expected,rr.identity(dst))
    if not expected then
        note(tr('Undo paused: check the restored file and retry','Deshacer en pausa: revisa el archivo restaurado y reintenta'))
        return false
    end
    settle(item)
    item.undo_from='';item.undo_batch='';item.signature=''
    item.file_id=expected;item.next=0
    item.phase='undone';item.routing='';item.error='';item.name=''
    local seq,id,path,rest=(item.undo_stack or ''):match('^(%d+)|(%d+)|([^\n]+)\n(.*)$')
    if seq then
        item.seq=seq;item.undo_batch=id;item.undo_from=path;item.signature=expected;item.undo_stack=rest
    end
    item.reason=tr('Restored manually','Restaurado manualmente')
    note(tr('Restored: ','Restaurado: ')..dst)
    return persist()
end

function rr.resume_undo()
    rr.reindex()
    local first
    for _,row in ipairs(active) do
        if row.phase=='undoing' then row.next=0;first=first or row end
    end
    if first and storage_ok then rr.finish_undo(first) end
end

local function begin_undo(rows)
    if not loaded or not storage_ok or #rows==0 then return false end
    local reserved,phases=active_paths(),{}
    for _,item in ipairs(rows) do
        local path=item.undo_from
        if not can_undo(item) or not rr.local_path(item.src) or rr.identity(item.src)~=item.signature
            or not rr.local_path(path) or exists(path) or reserved[key(path)] or not same_volume(item.src,rr.parent(path)) then
            note(tr('Undo refused: file changed or original path occupied/unavailable',
                'No se puede deshacer: archivo modificado o ruta original ocupada o no disponible'))
            return false
        end
        reserved[key(path)]=true
    end
    for _,item in ipairs(rows) do
        phases[item]=item.phase
        item.phase='undoing';item.dst=item.undo_from;item.next=0
    end
    if not persist() then
        for _,row in ipairs(rows) do row.phase=phases[row];row.dst='' end
        return false
    end
    rr.reindex()
    local done=rr.finish_undo(rows[1])
    if #rows>1 then schedule() end
    return done
end
function rr.undo_batch(id)
    for _,g in ipairs(rr.undo_groups()) do
        if g.id==id then return begin_undo(g.rows) end
    end
    note(tr('Choose an available operation','Elige una operación disponible'))
    return false
end
function rr.undo(seq,src)
    if not loaded or not storage_ok then return end
    local item=rr.last()
    if not item then note(tr('No move to undo','Sin movimientos para deshacer'));return end
    if seq and (tostring(item.seq or '0')~=tostring(seq) or item.src~=src) then
        note(tr('Last move changed. Review it before undoing.','Cambió el último movimiento. Revísalo antes de deshacer.'))
        return false
    end
    if item.phase=='undoing' then return rr.finish_undo(item) end
    return begin_undo({item})
end
local timer_ms=0
local function stop_queue_timer()
    if timer_ms==0 then return end
    obs.timer_remove(process_queue)
    timer_ms=0
end
local function queued(item)
    return item.phase=='pending' or item.phase=='moving' or (item.phase=='undoing' and item.next>=0)
end
local function queue_state(now)
    local waiting=false
    for _,item in ipairs(active) do
        if queued(item) then
            if item.next<=now then return true,true end
            waiting=true
        end
    end
    return waiting,false
end
schedule=function()
    local waiting,ready=queue_state(os.time())
    if not waiting or not storage_ok or config_error~='' then stop_queue_timer();return end
    local ms=ready and 200 or 1000
    if timer_ms~=ms then
        obs.timer_remove(process_queue)
        obs.timer_add(process_queue,ms)
        timer_ms=ms
    end
end

local function changed_source(item)
    fail(item,tr('Source changed. Check the file before moving it.',
        'El archivo de origen cambió. Revísalo antes de moverlo.'),true)
end

local function move_one(item)
    local plan=item.plan
    item.plan=nil
    local src=norm(item.src)
    local expected=expected_id(item)
    if not rr.local_path(src) then
        return fail(item,tr('Drive unavailable: ','Unidad no disponible: ')..src:sub(1,2),true)
    end
    local actual=rr.identity(src)
    if expected=='?' then
        return fail(item,tr('Original identity unavailable. Confirm this file in Fix and undo.',
            'No se pudo identificar el original. Confirma este archivo en Corregir y deshacer.'),true)
    end
    if item.phase=='moving' then
        if not present(item.dst) or not rr.local_path(item.dst) then
            return fail(item,tr('Destination unavailable','Destino no disponible'),true)
        end
        if expected and rr.after_rename(expected,rr.identity(item.dst)) then
            if not left_source(src,actual,expected) then return changed_source(item) end
            if complete(item) and not actual then prune_empty_dirs(src,item) end
            return
        end
        -- A legacy job without an identity can only resume before rename.
        if not expected and not rr.gone(item.dst) then return changed_source(item) end
        if not exists(src) then
            return fail(item,tr('Source missing. Inspect before retrying.','Origen no disponible. Revisa el archivo antes de reintentar.'),true)
        end
    end
    if not exists(src) then
        return fail(item,tr('Source unavailable. Check the drive and permissions','Origen no disponible. Revisa la unidad y los permisos'),true)
    end
    if not actual then
        return fail(item,tr('Cannot verify file identity','No se puede verificar la identidad del archivo'),false)
    end
    if expected and expected~=actual then return changed_source(item) end
    item.file_id=actual
    local dst,err=destination(item)
    if not dst then
        -- A recovered plan can precede the creation of its folder. Allow
        -- redirection only with the original still verified here and no
        -- file at the planned path. Keep ambiguous moves reserved.
        if item.phase=='moving' and expected==actual and not exists(item.dst) then
            local code=kernel32.GetLastError()
            if code==2 or code==3 then item.dst='' end
        end
        return fail(item,err,true)
    end
    item.dst=dst
    if key(dst)==key(src) then return complete(item) end

    item.phase='moving'
    if not rr.persist_intent(item,plan) then return end -- durable intent before rename
    -- Re-check after writing the journal. Never replace a destination,
    -- and never perform a cross-volume copy in OBS's callback.
    local checked=rr.identity(src)
    if not checked then
        item.dst=''
        return fail(item,tr('Cannot verify file identity','No se puede verificar la identidad del archivo'),false)
    end
    if checked~=actual then item.dst='';return changed_source(item) end
    if kernel32.MoveFileExW(to_wide(src),to_wide(dst),0)~=0 then
        if complete(item) then prune_empty_dirs(src,item) end
    else
        local code=tonumber(kernel32.GetLastError())
        item.dst=''
        fail(item,rr.winerr(code),code~=32 and code~=33 and code~=80 and code~=183)
    end
end

process_queue=function()
    if not storage_ok or config_error~='' then stop_queue_timer(); return false end
    local now=os.time()
    for _,item in ipairs(active) do
        if queued(item) and item.next<=now then
            if item.phase=='undoing' then rr.finish_undo(item)
            else move_one(item) end
            schedule()
            return true -- one clip per tick, never a long batch in OBS
        end
    end
    schedule()
    return false
end
-- Show one result immediately. Continue the batch on the queue timer.
local function flush_ready()
    if storage_ok then process_queue() end
end

local function enqueue(path,from_ui)
    path=norm(path)
    if indexed~=#queue then rr.reindex() end
    local incoming=rr.local_path(path) and rr.identity(path) or nil
    local k=key(path)
    for _,row in ipairs(active) do
        if present(row.dst) and key(row.dst)==k then
            note(tr('Resolve the interrupted move first','Resuelve el movimiento interrumpido primero'))
            return
        end
    end
    local previous=by_source[k]
    if previous then
        -- A new recording can reuse a filename. A missing original identity
        -- cannot prove this is a new file, even on a duplicate OBS event.
        local old=expected_id(previous)
        if not incoming or incoming==old or old=='?' or previous.phase=='undoing' then return end
        if previous.phase=='moving' or present(previous.dst) then
            if not old or not left_source(path,incoming,old) or not present(previous.dst)
                or not rr.local_path(previous.dst) or not rr.after_rename(old,rr.identity(previous.dst)) then
                note(tr('Resolve the interrupted move first','Resuelve el movimiento interrumpido primero'))
                return
            end
            if not complete(previous) then return end
        else
            remove_row(previous)
        end
        note(tr('New recording at previous path: ','Grabación nueva en la ruta anterior: ')..path)
    elseif not incoming and not exists(path) then
        for _,row in ipairs(queue) do if key(row.original)==k then return end end
    end
    rr.last_dir=rr.parent(path)
    if rr.auto then destination_base_dir=rr.last_dir end
    rr.clear_probe()
    local exe,folder,why,routing=detect()
    rr.serial=rr.serial+1
    if settings_ref then obs.obs_data_set_int(settings_ref,'rr_serial',rr.serial) end
    local stamp=os.date('%Y-%m-%d %H-%M-%S')..' '..string.format('%03d',rr.serial)
    local item={src=path,original=path,dst='',exe=exe,folder=folder or '',reason=why,file_id=incoming or '?',
        phase='pending',error='',attempts=0,next=0,month=stamp:sub(1,7),routing=routing or '',stamp=stamp}
    if rr.fix_tail and incoming and path:lower():match('%.mp4$') then item.fix_tail='pending' end
    item.base=config_error=='' and rr.current_base(item) or ''
    rr.prepare_clip(item)
    if rr.template~='' and rr.valid_template(rr.template) then
        item.name_template=rr.template
        item.name=rr.filename(item,folder or default_folder,item.name_template)
    end
    if incoming and storage_ok and config_error=='' and valid_base(item.base) then
        local candidate=destination(item,true,true)
        if candidate and key(candidate)~=k then
            item.plan={src=path,id=incoming,dst=candidate}
        end
    end
    table.insert(queue,item)
    index_row(item)
    note(tr('Queued: ','En cola: ')..path..' | '..rr.translate(why)..' | '..exe)
    local ok
    if previous then ok=persist() else ok=rr.persist_new(item) end
    if not ok then item.plan=nil;return end
    -- Finish only this new save in the frontend event. Blocked history
    -- must not send later, independent clips back to the graphics thread.
    -- A pending retry or older work keeps its timer and ordering.
    if from_ui and timer_ms==0 and config_error=='' and incoming then
        for _,other in ipairs(active) do
            if other~=item and queued(other) then schedule();return end
        end
        return true
    end
    schedule()
end
local function prune_missing_clips()
    if not loaded or not storage_ok then return false end
    rr.update_base()
    local base=norm(destination_base_dir)
    -- Never forget an undo target just because its file disappeared.
    if not rr.local_path(base) or not directory(base) then return false end
    local write_idx,changed=1,false
    for i=1,#queue do
        local item=queue[i]
        if not present(item.undo_from) and (item.phase=='unclassified' or item.phase=='auto_routed' or item.phase=='review' or item.phase=='undone') and present(item.src) and rr.gone(item.src) then
            changed=true
        else
            if write_idx~=i then queue[write_idx]=item end
            write_idx=write_idx+1
        end
    end
    for i=#queue,write_idx,-1 do queue[i]=nil end
    if not changed then return false end
    rr.reindex()
    return persist()
end
-- A correction affects only the chosen clip. Preserve the original
-- capture's name format, timestamp, counter, and extension.
function rr.assign(item,folder)
    if not loaded or not storage_ok or config_error~='' or not safe_folder(folder) then return false end
    if present(item.dst) then
        note(tr('Resolve the interrupted move first','Resuelve el movimiento interrumpido primero'))
        return false
    end
    local actual=rr.local_path(norm(item.src)) and rr.identity(item.src)
    local expected=expected_id(item)
    if not actual or (expected and expected~=actual) then
        note(tr('Source changed or unavailable. Check the file before moving it.',
            'Origen modificado o no disponible. Revísalo antes de moverlo.'))
        return false
    end
    item.file_id=actual
    item.plan=nil
    item.fix_tail=''
    if rr.rename_on_change~=false and present(item.name_template) and item.name_template:find('{game}',1,true) then
        item.name=rr.filename(item,folder,item.name_template)
    elseif item.phase~='pending' and item.phase~='blocked' then
        item.name=get_filename_from_path(item.src)
    end
    item.base=rr.current_base(item)
    item.folder=folder;item.routing='';item.phase='pending'
    item.attempts=0;item.next=0;item.batch='';item.error=''
    item.reason=tr('Manual assignment','Asignación manual')
    rr.reindex()
    return true
end

-- A retry never learns, changes a destination, or silently adopts an
-- unverified recording. These two actions require an explicit selection.
local function retry_one(item)
    item.phase=present(item.dst) and 'moving' or 'pending'
    item.attempts=0;item.next=0;item.error=''
end
local function selectable_block(item)
    return loaded and storage_ok and config_error=='' and item and item.phase=='blocked'
        and not present(item.dst) and by_source[key(item.src)]==item
end
function rr.confirm_file(item,id)
    if not selectable_block(item) or item.file_id~='?' or not present(id)
        or not rr.local_path(item.src) or rr.identity(item.src)~=id then
        note(tr('File changed or unavailable. Review again.','El archivo cambió o no está disponible. Revísalo de nuevo.'))
        return false
    end
    item.file_id=id
    item.fix_tail=''
    retry_one(item)
    if not persist() then return false end
    schedule()
    return true
end
function rr.redirect(item)
    if not selectable_block(item) or item.file_id=='?' then return false end
    local base=rr.current_base(item)
    if not valid_base(base) or key(base)==key(rr.base(item)) then return false end
    item.base=base
    retry_one(item)
    if not persist() then return false end
    schedule()
    return true
end
local function retry()
    if not loaded or config_error~='' then return end
    if not storage_ok and not persist() then return end
    if indexed~=#queue then rr.reindex() end
    local changed=false
    for _,item in ipairs(active) do
        if item.phase=='undoing' then item.next=0;changed=true
        elseif item.phase=='blocked' and item.file_id~='?' and not rr.unavailable(item) then
            retry_one(item);changed=true
        end
    end
    if not changed or persist() then schedule() end
end
