-- A layout is a sequence of safe directory components relative to the base.
-- Validate both the literal pattern and the expanded components on every use.
local function layout_parts(layout,vars)
    local parts={}
    if #layout>160 or not layout:find('{game}',1,true) or layout:find('\\',1,true) then return nil end
    for part in (layout..'/'):gmatch('(.-)/') do
        local sample=part:gsub('{(%a+)}',{game='game',date='2026-01-01',year='2026',
            month='01',category='Normal',session='2026-01-01 17-30-00'})
        if sample:find('[{}]') or not safe_folder(sample) then return nil end
        local expanded=vars and part:gsub('{(%a+)}',vars) or sample
        if #parts>=6 or #expanded>240 or not safe_folder(expanded) then return nil end
        parts[#parts+1]=expanded
    end
    return parts
end
function rr.valid_layout(layout)
    return layout=='' or layout_parts(layout)~=nil
end
function rr.clip_dir(item,folder,base)
    local layout=item.layout or ''
    local category=item.category or ''
    if layout=='' then
        layout='{game}'
        if subfolder_by_date then layout=layout..'/{year}-{month}' end
    end
    local date=item.capture_date or ''
    if date=='' then date=(item.month or '')..'-01' end
    if (layout:find('{date}',1,true) or layout:find('{month}',1,true) or layout:find('{year}',1,true))
        and not date:match('^%d%d%d%d%-%d%d%-%d%d$') then
        return nil,tr('Invalid date','Fecha no válida')
    end
    local parts=layout_parts(layout,{game=folder,year=date:sub(1,4),month=date:sub(6,7),date=date,
        category=category~='' and category or 'Normal',session=item.session or ''})
    if not parts or (category~='' and not safe_folder(category)) then
        return nil,tr('Invalid folder template','Plantilla de carpetas no válida')
    end
    local root=base or rr.base(item)
    local dir=root
    for _,part in ipairs(parts) do dir=join(dir,part) end
    if category~='' and not layout:find('{category}',1,true) then dir=join(dir,category) end
    if valid_base(root) and not local_dir(dir,root,true) then
        return nil,tr('Destination folder unavailable or redirected','Carpeta de destino no disponible o redirigida')
    end
    return dir
end
-- Preview and delivery share the same boundary. Only delivery updates last.
local function session_for(game,stamp,now)
    local current=rr.session
    if current and current.game==game and now-current.last<(rr.idle_minutes or 30)*60e9 then
        return current
    end
    return {game=game,name=stamp:sub(1,19)..' - '..stamp:sub(21)}
end
-- Only an existing custom format can request a session. Normal saves
-- allocate no session state and cannot be tagged by a stale hotkey.
local function legacy_session(game,stamp,layout,template,commit)
    if not (layout:find('{session}',1,true) or template:find('{session}',1,true)) then return end
    local now=obs.os_gettime_ns()
    local current=session_for(game,stamp,now)
    if commit then current.last=now; rr.session=current end
    return current.name
end
function rr.prepare_clip(item)
    item.layout=rr.layout
    if item.layout=='' then item.layout=subfolder_by_date and '{game}/{year}-{month}' or '{game}' end
    item.capture_date=item.stamp:sub(1,10)
    item.session=legacy_session(item.exe~='' and item.exe or item.folder,item.stamp,item.layout,rr.template,true)
    item.origin_source=rr.source_name or ''
end
function rr.sample_path(folder,layout,template,base,category,game)
    local stamp=os.date('%Y-%m-%d %H-%M-%S')..' '..string.format('%03d',rr.serial+1)
    local sample={stamp=stamp,original='Replay.mkv',capture_date=stamp:sub(1,10),category=category,
        layout=layout or rr.layout,session=legacy_session(game,stamp,layout or rr.layout,template or rr.template)}
    local dir,why=rr.clip_dir(sample,folder,base or (destination_base_dir~='' and destination_base_dir or '…'))
    if not dir then return why end
    return join(dir,rr.filename(sample,folder,template))
end

-- Keep the original key id so existing detection shortcuts survive updates.
local function test_key(pressed)
    if pressed and loaded then note(rr.test_detection(),true) end
end
local test_key_id
function rr.register_keys(s)
    if not obs.obs_hotkey_register_frontend then return end
    local id=obs.obs_hotkey_register_frontend('ReplayRoute.rr_key_4',
        'ReplayRoute · '..tr('Test detection','Probar detección'),test_key)
    if id and id~=obs.OBS_INVALID_HOTKEY_ID then
        test_key_id=id
        local a=obs.obs_data_get_array(s,'rr_key_4')
        if a then obs.obs_hotkey_load(id,a);obs.obs_data_array_release(a) end
    end
end
function rr.save_keys(s)
    if not test_key_id then return end
    local a=obs.obs_hotkey_save(test_key_id)
    if a then obs.obs_data_set_array(s,'rr_key_4',a);obs.obs_data_array_release(a) end
end
function rr.unregister_keys()
    if test_key_id then obs.obs_hotkey_unregister(test_key);test_key_id=nil end
end

ffi.cdef[[intptr_t ShellExecuteW(HWND,LPCWSTR,LPCWSTR,LPCWSTR,LPCWSTR,int);]]
local shell32=ffi.load('shell32')
function rr.open_last_folder()
    local item=rr.last_available()
    if not item then return false end
    local dir=rr.parent(item.src)
    if not rr.local_path(dir) or not directory(dir) then return false end
    if tonumber(shell32.ShellExecuteW(nil,to_wide('open'),to_wide(dir),nil,nil,1))>32 then return true end
    note(tr('Could not open folder','No se pudo abrir la carpeta'));return false
end
