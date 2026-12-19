-- A non-nil reservation table is a read-only preview. Allocate names in the
-- same order as the queue, including collisions within the proposed batch.
local function destination(item,reserved)
    local folder=item.folder~='' and item.folder or default_folder
    local base=rr.base(item)
    if not valid_base(base) or not safe_folder(folder) then return nil,tr('Invalid destination','Destino no válido') end
    local dir,why=rr.clip_dir(item,folder)
    if not dir then return nil,why end
    if kernel32.GetDriveTypeW(to_wide(base:sub(1,3)))==4 then return nil,tr('Network drive: choose a local destination','Unidad de red: usa una ruta local') end
    -- Never allow cross-volume copying in OBS's timer callback.
    if item.src:sub(1,2):lower()~=dir:sub(1,2):lower() then return nil,tr('Different drive. Use OBS folder and retry','Unidad distinta. Usa la carpeta de OBS y reintenta') end
    if not same_volume(item.src,dir) then return nil,tr('Choose a folder on the same local volume as the clip','Elige una carpeta en el mismo volumen local que el clip') end
    local name=item.name and item.name~='' and item.name or get_filename_from_path(item.src)
    if not safe_folder(name) then return nil,tr('Invalid filename','Nombre de archivo no válido') end
    if not reserved then
        local ok,err=mkdir(dir)
        if not ok then return nil,err end
    end
    local stem,ext=name:match('^(.*)(%.[^.]*)$'); stem=stem or name; ext=ext or ''
    local source=key(item.src)
    local stem_key=key(join(dir,name))
    -- Identical templates are common when a batch uses only {game}.
    -- Avoid rescanning every earlier reservation for each subsequent row.
    if reserved then reserved.cursor=reserved.cursor or {} end
    for n=reserved and reserved.cursor[stem_key] or 0,9999 do
        local path=dir..'\\'..stem..(n==0 and '' or ' ('..n..')')..ext
        local k=key(path)
        if (not reserved or not reserved[k]) and (k==source or not exists(path)) then
            if reserved then reserved[k]=true;reserved.cursor[stem_key]=n+1 end
            return path,nil,n>0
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
    if item.phase=='blocked' then rr.notify(item,false) end
end
local function trim_completed(rows)
    local count=0
    for _,item in ipairs(rows) do if item.phase=='done' and (not item.undo_from or item.undo_from=='') then count=count+1 end end
    if count<=100 then return end
    local keep=1
    for _,item in ipairs(rows) do
        if item.phase=='done' and (not item.undo_from or item.undo_from=='') and count>100 then count=count-1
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
-- Keep the file identity independently of undo history. Legacy v2 rows can
-- supply a signature, or acquire their first identity on their next move.
local function present(s) return s and s~='' end
local function expected_id(row)
    if present(row.file_id) then return row.file_id end
    if present(row.signature) then return row.signature end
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

-- "Last moved clip" always means the most recent move, even when it has
-- since been undone. Older operations remain explicitly selectable.
function rr.last()
    local row,last=nil,-1
    for _,r in ipairs(queue) do
        local seq=tonumber(r.seq) or (present(r.undo_from) and 0 or -1)
        if seq>last then row,last=r,seq end
    end
    if row and present(row.undo_from) and present(row.signature) then return row end
end
function rr.last_available()
    local row=rr.last()
    if row and can_undo(row) and rr.local_path(row.src) and rr.identity(row.src)==row.signature then return row end
end

local function complete(item)
    if key(item.src)~=key(item.dst) then
        local actual=rr.identity(item.dst)
        item.file_id=rr.after_rename(expected_id(item),actual) or expected_id(item) or actual
        remember_move(item)
    end
    item.batch=''
    item.src=item.dst; item.dst=''; item.error=''; item.attempts=0
    item.phase=item.folder=='' and 'unclassified' or (item.routing=='auto' and 'auto_routed' or 'done')
    if item.routing=='auto' and not game_rules[item.exe] and settings_ref and config_error=='' then
        learned[item.exe]=item.folder
        game_rules[item.exe]=item.folder
        obs.obs_data_set_string(settings_ref,'game_rules_v2',rules_text())
        obs.obs_data_set_string(settings_ref,'learned_games',rules_text(learned))
    end
    note(tr('Saved: ','Guardado: ')..item.src..' | '..rr.translate(item.reason))
    if item.phase=='auto_routed' then rr.bound_auto(queue) end
    trim_completed(queue)
    if persist() then rr.notify(item,true) end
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
    if rr.identity(src)==expected then
        local parent=rr.parent(dst)
        if exists(dst) or not same_volume(src,parent) or not mkdir(parent)
            or rr.identity(src)~=expected or kernel32.MoveFileExW(to_wide(src),to_wide(dst),0)==0 then
            note(tr('Undo paused: check the original path or file lock','Deshacer en pausa: revisa la ruta original o el bloqueo'))
            return false
        end
    elseif not rr.gone(src) or not rr.after_rename(expected,rr.identity(dst)) then
        note(tr('Undo paused: file changed or unavailable','Deshacer en pausa: archivo modificado o no disponible'))
        return false
    end
    expected=rr.after_rename(expected,rr.identity(dst)) or expected
    item.src=dst;item.dst='';item.undo_from='';item.undo_batch='';item.signature=''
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
    local first
    for _,row in ipairs(queue) do
        if row.phase=='undoing' then row.next=0;first=first or row end
    end
    if first and storage_ok then rr.finish_undo(first) end
end

local function begin_undo(rows)
    if not loaded or not storage_ok or #rows==0 then return false end
    local reserved,phases={},{}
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
function rr.undo()
    if not loaded or not storage_ok then return end
    local item=rr.last()
    if not item then note(tr('No move to undo','Sin movimientos para deshacer'));return end
    if item.phase=='undoing' then return rr.finish_undo(item) end
    return begin_undo({item})
end
local timer_ms=0
local function stop_queue_timer()
    obs.timer_remove(process_queue)
    timer_ms=0
end
local function queued(item)
    return item.phase=='pending' or item.phase=='moving' or (item.phase=='undoing' and item.next>=0)
end
local function queue_state(now)
    local waiting=false
    for _,item in ipairs(queue) do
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
    local src=norm(item.src)
    local expected=expected_id(item)
    if not rr.local_path(src) then
        return fail(item,tr('Drive unavailable: ','Unidad no disponible: ')..src:sub(1,2),true)
    end
    local actual=rr.identity(src)
    if item.phase=='moving' and not exists(src) then
        if rr.gone(src) and present(item.dst) and rr.local_path(item.dst) then
            local moved=rr.identity(item.dst)
            if moved and (not expected or rr.after_rename(expected,moved)) then
                complete(item)
                prune_empty_dirs(src,item)
                return
            end
        end
        return fail(item,tr('Source missing. Inspect before retrying.','Origen no disponible. Revisa el archivo antes de reintentar.'),true)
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
    if not dst then return fail(item,err,true) end
    item.dst=dst
    if key(dst)==key(src) then return complete(item) end

    item.phase='moving'
    if not rr.persist_intent(item) then return end -- durable intent before rename
    -- Re-check after writing the journal. Never replace a destination,
    -- and never perform a cross-volume copy in OBS's callback.
    if rr.identity(src)~=actual then item.dst='';return changed_source(item) end
    if kernel32.MoveFileExW(to_wide(src),to_wide(dst),0)~=0 then
        complete(item)
        prune_empty_dirs(src,item)
    else
        local code=tonumber(kernel32.GetLastError())
        item.dst=''
        fail(item,rr.winerr(code),code~=32 and code~=33 and code~=80 and code~=183)
    end
end

process_queue=function()
    if not storage_ok or config_error~='' then stop_queue_timer(); return false end
    local now=os.time()
    for _,item in ipairs(queue) do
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

local function enqueue(path)
    path=norm(path)
    local incoming=rr.local_path(path) and rr.identity(path) or nil
    local k=key(path)
    for i,item in ipairs(queue) do
        if key(item.src)==k then
            -- Suppress duplicate OBS events for this exact file. A new replay
            -- with the same name must be detected and queued from scratch.
            local old=expected_id(item)
            if not incoming or incoming==old or item.phase=='undoing' then return end
            if item.phase=='moving' or present(item.dst) then
                -- A crash can leave a completed rename journalled as moving.
                -- Reconcile it only if the destination holds the old clip.
                if not old or not present(item.dst) or not rr.local_path(item.dst) or not rr.after_rename(old,rr.identity(item.dst)) then
                    note(tr('Resolve the interrupted move first','Resuelve el movimiento interrumpido primero'))
                    return
                end
                complete(item)
            else
                table.remove(queue,i)
            end
            note(tr('New recording at previous path: ','Grabación nueva en la ruta anterior: ')..path)
            break
        end
        if key(item.original)==k and not exists(path) then return end
    end
    rr.last_dir=rr.parent(path)
    if rr.auto then destination_base_dir=rr.last_dir end
    rr.probe=''
    local exe,folder,why,routing=detect()
    rr.serial=rr.serial+1
    if settings_ref then obs.obs_data_set_int(settings_ref,'rr_serial',rr.serial) end
    local stamp=os.date('%Y-%m-%d %H-%M-%S')..' '..string.format('%03d',rr.serial)
    local item={src=path,original=path,dst='',exe=exe,folder=folder or '',reason=why,file_id=incoming or '?',
        phase='pending',error='',attempts=0,next=0,month=stamp:sub(1,7),routing=routing or '',stamp=stamp}
    rr.prepare_clip(item)
    if rr.template~='' and rr.valid_template(rr.template) then
        item.name_template=rr.template
        item.name=rr.filename(item,folder or default_folder,item.name_template)
    end
    table.insert(queue,item)
    note(tr('Queued: ','En cola: ')..path..' | '..rr.translate(why)..' | '..exe)
    if persist() then schedule() end
end
local function prune_missing_clips()
    if not loaded or not storage_ok then return false end
    rr.update_base()
    local base=norm(destination_base_dir)
    -- Only prune already-delivered/reclassifiable entries when Base folder is mounted, so disconnected drives do not drop history.
    if not rr.local_path(base) or not directory(base) then return false end
    local write_idx,changed=1,false
    for i=1,#queue do
        local item=queue[i]
        if (item.phase=='unclassified' or item.phase=='auto_routed' or item.phase=='review' or item.phase=='undone') and item.src and item.src~='' and rr.gone(item.src) then
            changed=true
        else
            if write_idx~=i then queue[write_idx]=item end
            write_idx=write_idx+1
        end
    end
    for i=#queue,write_idx,-1 do queue[i]=nil end
    if not changed then return false end
    return persist()
end
-- Use the template in effect at capture time. A later preference change
-- must not rewrite a clip's original date, sequence, or extension.
local function reclassify(item,folder,batch)
    if rr.rename_on_change and present(item.name_template) and item.name_template:find('{game}',1,true) then
        item.name=rr.filename(item,folder,item.name_template)
    elseif item.phase~='pending' and item.phase~='blocked' then
        item.name=get_filename_from_path(item.src)
    end
    item.folder=folder;item.routing='';item.phase='pending'
    item.attempts=0;item.next=0;item.skip_rule='';item.batch=batch or ''
end

function rr.assign(item,folder)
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
    reclassify(item,folder)
    item.reason=tr('Manual assignment','Asignación manual')
    return true
end

local function rule_target(item,rules)
    local folder=rules[item.exe]
    if not folder or folder==item.folder or folder==item.skip_rule or present(item.dst) then return end
    if item.phase=='unclassified' or item.phase=='auto_routed'
        or ((item.phase=='pending' or item.phase=='blocked') and (item.folder=='' or item.routing=='auto')) then
        return folder
    end
end

local function preview_rule(item,folder,reserved)
    if not rr.local_path(norm(item.src)) then return end
    local identity=rr.identity(item.src)
    local expected=expected_id(item)
    if not identity or (expected and expected~=identity) then return end
    local preview={}
    for k,v in pairs(item) do preview[k]=v end
    reclassify(preview,folder)
    return identity,destination(preview,reserved)
end

function rr.preview_rules(rules)
    local plan={count=0,unavailable=0,conflicts=0,examples={},targets={}}
    local reserved,details={},{}
    for _,item in ipairs(queue) do
        local folder=rule_target(item,rules)
        if folder then
            local identity,dst,why,collision=preview_rule(item,folder,reserved)
            details[#details+1]=table.concat({item.src,identity or '',dst or '',why or ''},'|')
            if dst then plan.targets[item]={identity=identity,folder=folder} end
            if not dst then
                plan.unavailable=plan.unavailable+1
            elseif key(dst)~=key(item.src) then
                plan.count=plan.count+1
                if collision then plan.conflicts=plan.conflicts+1 end
                if #plan.examples<3 then
                    plan.examples[#plan.examples+1]=get_filename_from_path(item.src)..' → '..dst
                end
            end
        end
    end
    plan.text=string.format(tr('%d to move · %d unavailable · %d name conflicts',
        '%d para mover · %d no disponibles · %d conflictos de nombre'),
        plan.count,plan.unavailable,plan.conflicts)
    for _,line in ipairs(plan.examples) do plan.text=plan.text..'\n'..line end
    plan.key=table.concat(details,'\n')
    return plan
end

-- "Future clips only" is a per-rule exception. Preserve existing tracking,
-- including offline rows, across restarts and later edits to unrelated games.
function rr.freeze_rules(rules)
    if not loaded or not storage_ok then return false end
    local changes={}
    for _,item in ipairs(queue) do
        local folder=rule_target(item,rules)
        if folder then
            changes[item]=item.skip_rule or ''
            item.skip_rule=folder
        end
    end
    if not next(changes) or persist() then return true end
    for item,previous in pairs(changes) do item.skip_rule=previous end
    return false
end

local function retry(blocked_only,rules_only,plan)
    if not loaded or config_error~='' then return end
    if not storage_ok and not persist() then return end
    prune_missing_clips()
    if not storage_ok then return end
    local batch,reserved=nil,{}
    for _,item in ipairs(queue) do
        local folder=not blocked_only and rule_target(item,game_rules)
        -- Use exactly the rows checked on the confirmation click. The timer
        -- checks identity and collision-safe destination again before moving.
        local identity
        if folder and plan then
            local target=plan.targets[item]
            if target and target.folder==folder then identity=target.identity end
        elseif folder then
            local actual,dst=preview_rule(item,folder,reserved)
            if dst then identity=actual end
        end
        if identity then
            batch=batch or next_sequence()
            item.file_id=identity
            reclassify(item,folder,batch)
        elseif not rules_only then
            if item.phase=='undoing' then item.next=0
            elseif item.phase=='blocked' and not rr.unavailable(item) then
                item.phase=present(item.dst) and 'moving' or 'pending'
                item.attempts=0;item.next=0
            end
        end
    end
    if persist() then schedule() end
end
