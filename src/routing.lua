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
    local dir=base or rr.base(item)
    for _,part in ipairs(parts) do dir=join(dir,part) end
    if category~='' and not layout:find('{category}',1,true) then dir=join(dir,category) end
    return dir
end
function rr.prepare_clip(item)
    local now=obs.os_gettime_ns()
    local game=item.exe~='' and item.exe or item.folder
    local current=rr.session
    if not current or current.game~=game or now-current.last>=(rr.idle_minutes or 30)*60e9 then
        current={game=game,name=item.stamp:sub(1,19)..' - '..item.stamp:sub(21)}
        rr.session=current
    end
    current.last=now
    local request=rr.request
    rr.request=nil
    item.category=request and request.expires>now and request.name or ''
    item.session=current.name
    item.origin_source=rr.source_name or ''
    -- An ordinary OBS save can arrive while the user is halfway through
    -- editing a pattern. Never freeze an invalid draft into the queue.
    item.layout=rr.layout and rr.valid_layout(rr.layout) and rr.layout or ''
    if item.layout=='' then item.layout=subfolder_by_date and '{game}/{year}-{month}' or '{game}' end
    item.capture_date=item.stamp:sub(1,10)
end
function rr.sample_path(folder,layout,template)
    local stamp=os.date('%Y-%m-%d %H-%M-%S')..' '..string.format('%03d',rr.serial+1)
    local sample={stamp=stamp,original='Replay.mkv',capture_date=stamp:sub(1,10),
        layout=layout or rr.layout,session=rr.session and rr.session.name or stamp:sub(1,19)..' - '..stamp:sub(21)}
    local dir,why=rr.clip_dir(sample,folder,destination_base_dir~='' and destination_base_dir or '…')
    if not dir then return why end
    return join(dir,rr.filename(sample,folder,template))
end

-- A single outstanding categorized save avoids assigning a later replay to
-- a stale request. OBS does not provide a correlation id for save requests.
function rr.request_replay(index)
    if not loaded or not storage_ok or config_error~='' then
        note(tr('Check ReplayRoute settings and storage','Revisa los ajustes y el almacenamiento'));return false
    end
    if not obs.obs_frontend_replay_buffer_active() then
        note(tr('Start the replay buffer first','Inicia primero el búfer de reproducción')); return false
    end
    local now=obs.os_gettime_ns()
    if rr.request and rr.request.expires>now then
        note(tr('Waiting for the previous replay','Esperando el replay anterior'));return false
    end
    rr.request={name=rr.categories[index],expires=now+15e9}
    local ok=pcall(obs.obs_frontend_replay_buffer_save)
    if not ok then rr.request=nil; note(tr('Replay request failed','Error al solicitar el replay')) end
    return ok
end
rr.hotkeys={}
function rr.register_keys(s)
    if not obs.obs_hotkey_register_frontend then return end
    for i=1,4 do
        local index=i
        local key='rr_key_'..i
        local label=i==4 and tr('Test detection','Probar detección') or
            tr('Save category ','Guardar categoría ')..i..' · '..rr.categories[i]
        local function callback(pressed)
            if not pressed or not loaded then return end
            if index==4 then note(rr.test_detection()) else rr.request_replay(index) end
        end
        local id=obs.obs_hotkey_register_frontend('ReplayRoute.'..key,'ReplayRoute · '..label,callback)
        if id and id~=obs.OBS_INVALID_HOTKEY_ID then
            rr.hotkeys[key]={id=id,callback=callback}
            local a=obs.obs_data_get_array(s,key)
            if a then obs.obs_hotkey_load(id,a);obs.obs_data_array_release(a) end
        end
    end
end
function rr.save_keys(s)
    for key,k in pairs(rr.hotkeys) do
        local a=obs.obs_hotkey_save(k.id)
        if a then obs.obs_data_set_array(s,key,a);obs.obs_data_array_release(a) end
    end
end
function rr.unregister_keys()
    for _,k in pairs(rr.hotkeys) do obs.obs_hotkey_unregister(k.callback) end
    rr.hotkeys={}
end

-- No console, spawned helper or source added to the composition. The shell
-- owns the notification. Keep only a temporary tray icon on the OBS window.
if not pcall(ffi.typeof,'RR_NOTIFYICONDATAW') then
    ffi.cdef[[
    typedef struct {
        DWORD cbSize; HWND hWnd; DWORD uID,uFlags,uCallbackMessage; HANDLE hIcon;
        wchar_t szTip[128]; DWORD dwState,dwStateMask; wchar_t szInfo[256];
        DWORD uTimeout; wchar_t szInfoTitle[64]; DWORD dwInfoFlags;
        unsigned char guidItem[16]; HANDLE hBalloonIcon;
    } RR_NOTIFYICONDATAW;
    BOOL Shell_NotifyIconW(DWORD,RR_NOTIFYICONDATAW*);
    intptr_t ShellExecuteW(HWND,LPCWSTR,LPCWSTR,LPCWSTR,LPCWSTR,int);
    BOOL MessageBeep(unsigned int);
    DWORD GetCurrentProcessId(void);
    HWND GetTopWindow(HWND);
    HWND GetWindow(HWND,unsigned int);
    BOOL IsWindowVisible(HWND);
    HANDLE LoadIconW(HANDLE,LPCWSTR);
    ]]
end
local shell32=ffi.load('shell32')
local function clear_notice()
    obs.timer_remove(clear_notice)
    if rr.notice then shell32.Shell_NotifyIconW(2,rr.notice);rr.notice=nil end
end
function rr.stop_notice() if rr.notice then clear_notice() end end
local function notify_window()
    local pid=ffi.new('DWORD[1]')
    local hwnd=user32.GetTopWindow(nil)
    local owner=kernel32.GetCurrentProcessId()
    local hidden
    for _=1,2048 do
        if hwnd==nil then break end
        user32.GetWindowThreadProcessId(hwnd,pid)
        if pid[0]==owner then
            if user32.IsWindowVisible(hwnd)~=0 then return hwnd end
            hidden=hidden or hwnd
        end
        hwnd=user32.GetWindow(hwnd,2)
    end
    return hidden -- OBS can be minimized to the system tray.
end
function rr.notify(item,success)
    local mode=rr.notification
    if not mode or mode=='off' or (mode=='errors' and success) then return end
    if mode=='sound' then user32.MessageBeep(success and 64 or 48);return end
    local hwnd=notify_window()
    if not hwnd then return end
    clear_notice()
    local data=ffi.new('RR_NOTIFYICONDATAW')
    data.cbSize=ffi.sizeof(data);data.hWnd=hwnd;data.uID=0x525233
    data.uFlags=18 -- NIF_ICON | NIF_INFO
    data.hIcon=user32.LoadIconW(nil,ffi.cast('LPCWSTR',32512))
    data.dwInfoFlags=bit.bor(success and 1 or 2,16) -- NIIF_NOSOUND
    local title='ReplayRoute · '..(success and tr('Saved','Guardado') or tr('Blocked','Bloqueado'))
    local info=success and ((item.folder~='' and item.folder or default_folder)..'\n'..get_filename_from_path(item.src))
        or (item.error or '')
    local wide=to_wide(info)
    if not wide then return end
    ffi.copy(data.szInfo,wide,math.min(ffi.sizeof(wide),510))
    local header=to_wide(title)
    ffi.copy(data.szInfoTitle,header,math.min(ffi.sizeof(header),126))
    if shell32.Shell_NotifyIconW(0,data)~=0 then rr.notice=data;obs.timer_add(clear_notice,10000) end
end
function rr.open_last_folder()
    local item=rr.last_available()
    if not item then return false end
    local dir=rr.parent(item.src)
    if not rr.local_path(dir) or not directory(dir) then return false end
    if tonumber(shell32.ShellExecuteW(nil,to_wide('open'),to_wide(dir),nil,nil,1))>32 then return true end
    note(tr('Could not open folder','No se pudo abrir la carpeta'));return false
end
