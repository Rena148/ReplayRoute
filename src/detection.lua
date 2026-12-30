-- OBS stores either the monitor interface path or its GDI name in monitor_id.
-- Resolve the foreground monitor only when Display Capture is the fallback.
if not pcall(ffi.typeof,'RR_MONITORINFOEX') then
    ffi.cdef[[
    typedef struct { RR_MONITORINFO info; wchar_t device[32]; } RR_MONITORINFOEX;
    typedef struct {
        DWORD cb; wchar_t name[32], label[128]; DWORD flags;
        wchar_t id[128], key[128];
    } RR_DISPLAY_DEVICE;
    BOOL EnumDisplayDevicesW(LPCWSTR,DWORD,RR_DISPLAY_DEVICE*,DWORD);
    BOOL ReadFile(HANDLE,void*,DWORD,DWORD*,void*);
    long RegGetValueW(HANDLE,LPCWSTR,LPCWSTR,DWORD,DWORD*,void*,DWORD*);
    ]]
end
local function matching_display(displays,hwnd)
    if type(hwnd)=='string' then return displays[hwnd:lower()] end
    if hwnd==nil then return end
    local monitor=user32.MonitorFromWindow(hwnd,0)
    local info=ffi.new('RR_MONITORINFOEX')
    info.info.cbSize=ffi.sizeof(info)
    if monitor==nil or user32.GetMonitorInfoW(monitor,ffi.cast('RR_MONITORINFO*',info))==0 then return end
    local name=from_wide(info.device):lower()
    if displays[name] then return displays[name] end
    local device=ffi.new('RR_DISPLAY_DEVICE')
    device.cb=ffi.sizeof(device)
    for i=0,31 do
        if user32.EnumDisplayDevicesW(info.device,i,device,1)==0 then break end
        if bit.band(device.flags,1)~=0 then
            local source=displays[from_wide(device.id):lower()]
            if source then return source end
        end
    end
end
function rr.fullscreen(hwnd)
    local monitor=user32.MonitorFromWindow(hwnd,0)
    local info,rect=ffi.new('RR_MONITORINFO'),ffi.new('RR_RECT')
    info.cbSize=ffi.sizeof(info)
    if monitor==nil or user32.GetMonitorInfoW(monitor,info)==0 or user32.GetWindowRect(hwnd,rect)==0 then return false end
    local r=info.rcMonitor
    return math.abs(r.left-rect.left)<=2 and math.abs(r.top-rect.top)<=2 and
           math.abs(r.right-rect.right)<=2 and math.abs(r.bottom-rect.bottom)<=2
end
local function process_path(pid)
    local h=kernel32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,0,pid)
    if h==nil then return nil end
    local p=ffi.new('wchar_t[32768]'); local n=ffi.new('DWORD[1]',32768)
    local ok=kernel32.QueryFullProcessImageNameW(h,0,p,n); kernel32.CloseHandle(h)
    if ok==0 then return nil end
    return from_wide(p)
end
local function foreground()
    local pid=ffi.new('DWORD[1]'); local hwnd=user32.GetForegroundWindow()
    if hwnd==nil then return nil end
    user32.GetWindowThreadProcessId(hwnd,pid)
    local path=process_path(pid[0])
    if not path then return nil end
    return get_filename_from_path(path):lower(),path,rr.display and rr.fullscreen(hwnd),hwnd
end
local function retain_running(recent)
    if not next(recent) then return end
    local missing={}
    for exe in pairs(recent) do missing[exe]=true end
    local snapshot=kernel32.CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS,0)
    if snapshot~=nil and snapshot~=ffi.cast('HANDLE',-1) then
        local entry=ffi.new('PROCESSENTRY32W[1]')
        entry[0].dwSize=ffi.sizeof('PROCESSENTRY32W')
        local more=kernel32.Process32FirstW(snapshot,entry)
        while more~=0 do
            local exe=from_wide(entry[0].szExeFile):lower()
            local watch=recent[exe]
            if watch and (not watch.path or key(watch.path)==key(process_path(entry[0].th32ProcessID))) then
                missing[exe]=nil
            end
            if not next(missing) then break end
            more=kernel32.Process32NextW(snapshot,entry)
        end
        kernel32.CloseHandle(snapshot)
    end
    for exe in pairs(missing) do
        recent[exe].exe=nil
        recent[exe]=nil
    end
end

local function executable(value,allow_path)
    if not value then return nil end
    if allow_path and (value:match('^[A-Za-z]:[/\\]') or value:match('^\\\\')) then
        value=get_filename_from_path(value)
    end
    value=value:lower()
    if value:match('^.+%.exe$') and not value:find('[%c<>:"/\\|?*]') then return value end
end

local function hook_info(source)
    if not obs.obs_source_get_proc_handler or not obs.calldata_create then return false end
    local handler=obs.obs_source_get_proc_handler(source)
    if not handler then return false end
    local data=obs.calldata_create()
    if not data then return false end
    local hooked=obs.proc_handler_call(handler,'get_hooked',data) and obs.calldata_bool(data,'hooked')
    local value=hooked and obs.calldata_string(data,'executable') or ''
    obs.calldata_destroy(data)
    return hooked,executable(value,true),value:match('^[A-Za-z]:[/\\].+$')
end

-- Listen for capture loss even before the user's first replay. Only visible
-- Game Capture sources in the program scene retain a reference and a signal pair.
local GRACE_NS=45*1000000000
local watches,program_scene={},nil
local function source_key(source)
    return obs.obs_source_get_uuid and obs.obs_source_get_uuid(source) or obs.obs_source_get_name(source)
end
local function remember(watch,exe,path)
    watch.exe=exe
    watch.path=path
    watch.seen=obs.os_gettime_ns()
    watch.lost=nil
end
local function watch_game(source,id)
    if watches[id] then return watches[id] end
    local ref=obs.obs_source_get_ref(source)
    if not ref then return nil end
    local watch={source=ref}
    watch.on_hook=function(data)
        local value=obs.calldata_string(data,'executable') or ''
        remember(watch,executable(value,true),value:match('^[A-Za-z]:[/\\].+$'))
    end
    watch.on_loss=function()
        if watch.exe and not watch.lost then watch.lost=obs.os_gettime_ns() end
    end
    local handler=obs.obs_source_get_signal_handler(source)
    obs.signal_handler_connect(handler,'hooked',watch.on_hook)
    obs.signal_handler_connect(handler,'unhooked',watch.on_loss)
    watches[id]=watch
    return watch
end
local function release_watch(id)
    local watch=watches[id]
    local handler=obs.obs_source_get_signal_handler(watch.source)
    obs.signal_handler_disconnect(handler,'hooked',watch.on_hook)
    obs.signal_handler_disconnect(handler,'unhooked',watch.on_loss)
    obs.obs_source_release(watch.source)
    watches[id]=nil
end
local function clear_watches()
    for id in pairs(watches) do release_watch(id) end
    program_scene=nil
end

local function configured_game(source)
    local s=obs.obs_source_get_settings(source)
    local exe
    if obs.obs_data_get_string(s,'capture_mode')=='window' then
        exe=executable(obs.obs_data_get_string(s,'window'):match(':([^:]+)$'))
    end
    obs.obs_data_release(s)
    return exe
end
local function capture_targets()
    local live,configured,recent,visited={},{},{},{}
    local unidentified_game=false
    local other_window,displays=false,nil
    local sources,paths={},{}
    local excluded_live,excluded_target=false,false
    local function add_live(exe,kind,name,path)
        -- A second, deliberately ignored source must not turn one
        -- unambiguous live game into a conflict.
        if rr.exclusions[exe] then excluded_live=true;return end
        -- Two captures can both be named game.exe but belong to different
        -- installations. Retain the full path if only one source supplies it.
        local previous=live[exe] and paths[exe]
        if previous and path and key(previous)~=key(path) then unidentified_game=true end
        paths[exe]=path or previous
        if not live[exe] or kind=='Game Capture' then live[exe]=kind; sources[exe]=name end
    end
    local function inspect(source,id,kind)
        local hooked,exe,path=hook_info(source)
        local name=obs.obs_source_get_name(source) or ''
        if kind=='window_capture' then
            if hooked and exe and (game_rules[exe] or (rr.exclusions and rr.exclusions[exe])) then
                add_live(exe,'Window Capture',name,path)
            elseif hooked then
                other_window=name
            end
            return
        end
        local watch=watch_game(source,id)
        if hooked then
            if watch then remember(watch,exe,path) end
            if exe then
                add_live(exe,'Game Capture',name,path)
            else unidentified_game=true end
            return
        end
        local target=configured_game(source)
        if target then
            if rr.exclusions[target] then excluded_target=true
            else configured[target]=true; sources[target]=sources[target] or name end
        end
        if watch and watch.exe then
            -- If a loss signal was missed, count from the last positive observation.
            watch.lost=watch.lost or watch.seen
            if obs.os_gettime_ns()-watch.lost > GRACE_NS then
                watch.exe=nil
            elseif rr.exclusions[watch.exe] then
                excluded_target=true
            else
                recent[watch.exe]=watch
                sources[watch.exe]=sources[watch.exe] or name
                if not live[watch.exe] then paths[watch.exe]=paths[watch.exe] or watch.path end
            end
        end
    end
    local function walk(scene,depth)
        if not scene or depth>12 then return end
        local items=obs.obs_scene_enum_items(scene)
        if not items then return end
        for _,item in ipairs(items) do
            if obs.obs_sceneitem_visible(item) then
                local source=obs.obs_sceneitem_get_source(item)
                local key=source_key(source)
                if not visited[key] then
                    visited[key]=true
                    local kind=(obs.obs_source_get_unversioned_id or obs.obs_source_get_id)(source)
                    if kind=='game_capture' or kind=='window_capture' then inspect(source,key,kind) end
                    if obs.obs_sceneitem_is_group(item) then
                        walk(obs.obs_sceneitem_group_get_scene(item),depth+1)
                    elseif kind=='monitor_capture' then
                        displays=displays or {}
                        local settings=obs.obs_source_get_settings(source)
                        if settings then
                            local id=obs.obs_data_get_string(settings,'monitor_id') or ''
                            obs.obs_data_release(settings)
                            if id~='' and id~='DUMMY' then
                                displays[id:lower()]=obs.obs_source_get_name(source) or ''
                            end
                        end
                    elseif kind=='scene' then walk(obs.obs_scene_from_source(source),depth+1) end
                end
            end
        end
        obs.sceneitem_list_release(items)
    end
    local s=obs.obs_frontend_get_current_scene()
    local scene_id=s and source_key(s)
    if scene_id~=program_scene then clear_watches(); program_scene=scene_id end
    if s then walk(obs.obs_scene_from_source(s),0); obs.obs_source_release(s) end
    for id in pairs(watches) do if not visited[id] then release_watch(id) end end
    if auto_create_game_folders and (next(watches) or (rr.display and displays and next(displays))) then
        rr.ensure_libraries()
    end
    return live,configured,recent,unidentified_game,other_window,displays,sources,paths,excluded_live,excluded_target
end
local function folder_match_key(s)
    return (s or ''):lower():gsub('[%s_%-%.]+','')
end
local function clean_stem(raw)
    local trimmed=raw
    if raw:find('[_%-]') then
        local previous
        repeat
            previous=trimmed
            trimmed=trimmed:gsub('%-win64%-shipping$',''):gsub('%-win32%-shipping$','')
                :gsub('%-shipping$',''):gsub('[_%-]dx1[12]$',''):gsub('[_%-]vulkan$','')
        until previous==trimmed
    end
    if #trimmed<=120 and safe_folder(trimmed) then return trimmed end
    if #raw<=120 and safe_folder(raw) then return raw end
end
-- Compare both the title and the executable in one pass. Treat a legacy
-- game-Win64-Shipping directory like game.exe, in either direction.
local function find_existing_folder(stem,title)
    if not rr.local_path(destination_base_dir) or not directory(destination_base_dir) then return nil end
    local stem_key,title_key=folder_match_key(stem),folder_match_key(title)
    local fd=ffi.new('RR_WIN32_FIND_DATAW')
    local handle=kernel32.FindFirstFileW(to_wide(join(destination_base_dir,'*')),fd)
    if handle==nil or handle==ffi.cast('HANDLE',-1) then return nil end
    local match
    local unclass=default_folder:lower()
    repeat
        if bit.band(fd.dwFileAttributes,0x410)==16 then
            local name=from_wide(fd.cFileName)
            local lower=name:lower()
            local k=lower~=unclass and folder_match_key(clean_stem(lower))
            if k and k~='' and (k==stem_key or k==title_key) then
                if match then match=nil; break end
                match=name
            end
        end
    until kernel32.FindNextFileW(handle,fd)==0
    kernel32.FindClose(handle)
    return match
end
-- Check each directory below the chosen root before following it. A missing
-- component is fine only when preparing a destination that can be created.
local function local_dir(dir,base,allow_missing)
    if not rr.local_path(dir) then return false end
    local current=base or dir:sub(1,3)
    for part in dir:sub(#current+1):gmatch('[^\\]+') do
        current=join(current,part)
        local attrs=kernel32.GetFileAttributesW(to_wide(current))
        if allow_missing and attrs==4294967295 then
            local code=kernel32.GetLastError()
            return code==2 or code==3
        end
        if bit.band(attrs,0x410)~=16 then return false end
    end
    return true
end
local function prune_empty_dirs(old_src,item)
    if not old_src or old_src=='' then return end
    local base=rr.base(item)
    if not valid_base(base) then return end
    local orig_dir=norm(item.original):match('^(.*)\\[^\\]+$') or ''
    local unclass_dir=norm(join(base,default_folder))
    local base_prefix=base:lower()..(base:sub(-1)=='\\' and '' or '\\')
    local dir=norm(old_src):match('^(.*)\\[^\\]+$')
    if not dir or key(dir):sub(1,#base_prefix)~=base_prefix or not local_dir(dir,base) then return end
    for _=1,7 do
        if not dir or dir=='' then break end
        local dkey=key(dir)
        if dkey==key(base) or dkey==key(orig_dir) or dkey==key(unclass_dir) then break end
        if dkey:sub(1,#base_prefix)~=base_prefix then break end
        if kernel32.RemoveDirectoryW(to_wide(dir))==0 then break end
        dir=dir:match('^(.*)\\[^\\]+$')
    end
end
-- Small exceptions for launch names that don't resemble the game. This table
-- never registers games or overrides the user's mappings.
rr.titles={
    ['cs2.exe']='Counter-Strike 2',['r5apex.exe']='Apex Legends',
    ['rocketleague.exe']='Rocket League',['valorant-win64-shipping.exe']='Valorant',
    ['valorant.exe']='Valorant',['gta5_enhanced.exe']='Grand Theft Auto V',['gta5.exe']='Grand Theft Auto V',
    ['dungeoncrawler-win64-shipping.exe']='Dark and Darker',['dungeoncrawler.exe']='Dark and Darker',
    ['fortniteclient-win64-shipping.exe']='Fortnite',['overwatch.exe']='Overwatch 2',
    ['marvel-win64-shipping.exe']='Marvel Rivals',['marvelrivals.exe']='Marvel Rivals',
    ['fpsaimtrainer-win64-shipping.exe']="Kovaak's",['fpsaimtrainer.exe']="Kovaak's",['r5apex_dx12.exe']='Apex Legends',['eldenring.exe']='Elden Ring'}

-- Build an in-memory map from installation directories to game titles. A save
-- never traverses a library or parses manifests. A refresh replaces the old
-- map only when complete, and the short-lived timer closes on unload.
do
    local index,scan
    local INVALID=ffi.cast('HANDLE',-1)
    rr.library_count,rr.library_busy=0,false

    local function steam_path()
        local buf,n=ffi.new('wchar_t[32768]'),ffi.new('DWORD[1]',65536)
        local advapi=ffi.load('advapi32')
        if advapi.RegGetValueW(ffi.cast('HANDLE',-2147483647),to_wide('Software\\Valve\\Steam'),
                to_wide('SteamPath'),2,nil,buf,n)==0 then
            return from_wide(buf)
        end
        return join(os.getenv('ProgramFiles(x86)') or 'C:\\Program Files (x86)','Steam')
    end

    local function read_manifest(path)
        local file=kernel32.CreateFileW(to_wide(path),0x80000000,7,nil,3,0x00200000,nil)
        if file==nil or file==INVALID then return end
        local info=ffi.new('RR_FILE_INFO')
        local text
        if kernel32.GetFileInformationByHandle(file,info)~=0 and bit.band(info.attributes,0x410)==0
                and info.sizeHigh==0 and info.sizeLow>0 and info.sizeLow<=512*1024 then
            local buffer,count=ffi.new('char[?]',info.sizeLow),ffi.new('DWORD[1]')
            if kernel32.ReadFile(file,buffer,info.sizeLow,count,nil)~=0 and count[0]==info.sizeLow then
                text=ffi.string(buffer,count[0]):gsub('^\239\187\191','')
            end
        end
        kernel32.CloseHandle(file)
        return text
    end
    local function add_game(dir,title,store)
        dir=norm(dir)
        title=(title or ''):gsub(':%s*',' - '):gsub('[?"*<>|]',''):match('^%s*(.-)%s*$')
        if not safe_folder(title) or #title>120 or #dir<5 or not rr.local_path(dir) then return end
        local path=key(dir)
        local old=scan.index[path]
        if old==nil then
            scan.index[path]={title=title,store=store}
            scan.count=scan.count+1
        elseif old and old.title~=title then
            -- Ambiguous metadata, for example a DLC sharing its parent's folder.
            scan.index[path]=false
            scan.count=scan.count-1
        end
    end
    local function parse_manifest(dir,file)
        local data=read_manifest(join(dir.path,file))
        if not data or data:find('%z') then return end
        if dir.steam then
            local install=data:match('"installdir"%s*"([^"\r\n]+)"')
            local title=data:match('"name"%s*"([^"\r\n]+)"')
            if safe_folder(install) then add_game(join(dir.path,'common\\'..install),title,'Steam') end
        elseif obs.obs_data_create_from_json then
            local item=obs.obs_data_create_from_json(data)
            if not item then return end
            local install=obs.obs_data_get_string(item,'InstallLocation')
            local title=obs.obs_data_get_string(item,'DisplayName')
            local launch=obs.obs_data_get_string(item,'LaunchExecutable')
            local incomplete=obs.obs_data_get_bool(item,'bIsIncompleteInstall')
            obs.obs_data_release(item)
            if not incomplete and executable(get_filename_from_path(launch or '')) then
                add_game(install,title,'Epic')
            end
        end
    end
    local function roots()
        local seen={}
        local function add(path,steam)
            path=norm(path)
            if not valid_base(path) or seen[key(path)] or #scan.dirs>=34 then return end
            seen[key(path)]=true
            table.insert(scan.dirs,{path=path,steam=steam})
        end
        add(scan.epic or join(os.getenv('ProgramData') or 'C:\\ProgramData',
            'Epic\\EpicGamesLauncher\\Data\\Manifests'),false)
        local apps=join(norm(scan.steam or steam_path()),'steamapps')
        add(apps,true)
        if not local_dir(apps) then return end
        local vdf=read_manifest(join(apps,'libraryfolders.vdf')) or ''
        for root in vdf:gmatch('"path"%s*"([^"\r\n]+)"') do
            add(join(norm(root),'steamapps'),true)
        end
    end
    local function close_find()
        if scan and scan.handle then kernel32.FindClose(scan.handle); scan.handle=nil end
    end
    local function advance()
        if not scan.dirs then scan.dirs={}; roots(); return end
        local dir=scan.dirs[scan.next]
        if not dir or scan.files>=8192 then
            index,rr.library_count=scan.index,scan.count
            rr.stop_libraries()
            return
        end
        if not scan.handle then
            local pattern=dir.steam and 'appmanifest_*.acf' or '*.item'
            local h=local_dir(dir.path) and kernel32.FindFirstFileW(to_wide(join(dir.path,pattern)),scan.fd)
            if not h or h==INVALID then scan.next=scan.next+1; return end
            scan.handle=h
        end
        scan.files=scan.files+1
        if bit.band(scan.fd.dwFileAttributes,0x410)==0 then
            parse_manifest(dir,from_wide(scan.fd.cFileName))
        end
        if kernel32.FindNextFileW(scan.handle,scan.fd)==0 then close_find(); scan.next=scan.next+1 end
    end
    local function step()
        local start=obs.os_gettime_ns()
        for _=1,4 do
            if not scan then break end
            if not pcall(advance) then
                rr.stop_libraries()
                note(tr('Library refresh interrupted','Se interrumpió la lectura de bibliotecas'))
                break
            end
            if obs.os_gettime_ns()-start>=1500000 then break end
        end
    end
    function rr.stop_libraries()
        if scan then obs.timer_remove(step); close_find() end
        rr.library_busy,scan=false,nil
    end
    function rr.refresh_libraries(steam,epic)
        rr.stop_libraries()
        if not rr.manifests then index,rr.library_count=nil,0; return end
        index=index or {}
        scan={steam=steam,epic=epic,next=1,count=0,files=0,fd=ffi.new('RR_WIN32_FIND_DATAW'),index={}}
        rr.library_busy=true
        obs.timer_add(step,40)
    end
    function rr.ensure_libraries()
        if not index and rr.manifests then rr.refresh_libraries() end
    end
    function rr.library_title(path)
        if not index or not rr.manifests or not path or not valid_base(norm(path)) then return end
        local dir=key(rr.parent(path))
        while #dir>3 do
            local game=index[dir]
            if game==false then return end
            if game then return game.title,game.store end
            dir=rr.parent(dir)
        end
    end
end

-- Game Capture usually supplies a basename. If the game isn't in front, use
-- a process path only when all processes with that exact name agree.
local function unique_game_path(exe)
    local snapshot=kernel32.CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS,0)
    if snapshot==nil or snapshot==ffi.cast('HANDLE',-1) then return end
    local entry=ffi.new('PROCESSENTRY32W[1]')
    entry[0].dwSize=ffi.sizeof('PROCESSENTRY32W')
    local more=kernel32.Process32FirstW(snapshot,entry)
    local result
    while more~=0 do
        if from_wide(entry[0].szExeFile):lower()==exe then
            local path=process_path(entry[0].th32ProcessID)
            if not path or (result and key(result)~=key(path)) then result=nil; break end
            result=path
        end
        more=kernel32.Process32NextW(snapshot,entry)
    end
    kernel32.CloseHandle(snapshot)
    return result
end
local version=ffi.load('version')
function rr.product(path,stem,alias)
    if not path or not rr.local_path(path) then return nil end
    local wide=to_wide(path)
    local size=tonumber(version.GetFileVersionInfoSizeW(wide,nil))
    if size<1 or size>1048576 then return nil end
    local buf=ffi.new('uint8_t[?]',size)
    if version.GetFileVersionInfoW(wide,0,size,buf)==0 then return nil end
    local ptr,len=ffi.new('void*[1]'),ffi.new('unsigned int[1]')
    if version.VerQueryValueW(buf,to_wide('\\VarFileInfo\\Translation'),ptr,len)==0 or len[0]<4 then return nil end
    local lang=ffi.cast('unsigned short*',ptr[0])
    local prefix=string.format('\\StringFileInfo\\%04x%04x\\',lang[0],lang[1])
    for _,field in ipairs({'ProductName','FileDescription'}) do
        if version.VerQueryValueW(buf,to_wide(prefix..field),ptr,len)~=0 and len[0]>1 and len[0]<=121 then
            local title=from_wide(ffi.cast('wchar_t*',ptr[0])):match('^%s*(.-)%s*$')
            local k=folder_match_key(title)
            local expected=folder_match_key(alias or stem)
            if safe_folder(title) and #title<=120 and #k>=3 and k~='game' and k~='client'
                and not k:find('launcher') and not k:find('unrealengine') and not k:find('bootstrap')
                and not k:find('unityplayer') and not k:find('anticheat')
                and (k==expected or (not alias and #expected>=4 and k:find(expected,1,true))) then
                return title
            end
        end
    end
end
function rr.title(exe,stem,path)
    local alias=rr.titles[exe]
    if alias and not path then return alias end
    if not path then
        local fg,active=foreground()
        if fg==exe then path=active end
        if not path and rr.manifests and rr.library_count>0 then path=unique_game_path(exe) end
    end
    if path and executable(path,true)==exe then
        local title,store=rr.library_title(path)
        if title then rr.library_name=store; return title end
        if rr.names[key(path)] then return rr.names[key(path)] end
        local ok,title=pcall(rr.product,norm(path),stem,alias)
        if ok and title then rr.names[key(path)]=title;return title end
    end
    return alias or stem
end
function rr.display_candidate(exe,path,full)
    if not (rr.display and full and exe and path and executable(path,true)==exe) then return false end
    local p=norm(path):lower()
    if not rr.local_path(p) or p:find('\\windows\\',1,true) then return false end
    for _,name in ipairs({'chrome','msedge','firefox','brave','opera','discord','explorer','obs32','obs64',
        'steam','launcher','webhelper','vlc','mpv','browser','applicationframehost','gamebar','xbox','spotify'}) do
        if exe:find(name,1,true) then return false end
    end
    if game_rules[exe] or rr.titles[exe] or rr.library_title(p) then return true end
    for _,dir in ipairs({'\\steamapps\\common\\','\\epic games\\','\\xboxgames\\','\\riot games\\','\\gog galaxy\\games\\'}) do
        if p:find(dir,1,true) then return true end
    end
    return false
end
local function classify(exe,reason,can_learn,path)
    if rr.exclusions and rr.exclusions[exe] then return '',nil,'Excluded application' end
    local folder=game_rules[exe]
    if folder then return exe,folder,reason,learned[exe]==folder and 'auto' or nil end
    local stem=can_learn and auto_create_game_folders and clean_stem(exe:sub(1,-5))
    if stem and not exe:find('=') then
        local title=rr.title(exe,stem,path)
        local existing=find_existing_folder(stem,title)
        if existing then return exe,existing,reason..' (matched existing folder)','auto' end
        return exe,title,reason,'auto'
    end
    return exe,nil,'Unregistered game: '..exe
end
rr.source_name,rr.library_name='',''
local function detect()
    rr.source_name,rr.library_name='',''
    local live,configured,recent,unidentified,other_window,displays,sources,paths,excluded_live,excluded_target=capture_targets()
    local exe,kind=next(live)
    if unidentified or (exe and next(live,exe)) then return '',nil,'Ambiguous or unidentified live capture' end
    if exe then
        rr.source_name=sources[exe] or ''
        return classify(exe,'Captured by '..kind,kind=='Game Capture',paths[exe])
    end
    -- Only a verified, full-screen game on a visible captured monitor can
    -- outrank an ignored live capture or an idle Game Capture target.
    if excluded_live and not (rr.display and displays) then return '',nil,'Excluded application' end
    local fg,path,full,monitor=foreground()
    local excluded=fg and rr.exclusions and rr.exclusions[fg]
    local display
    if displays and fg and not excluded and (rr.display or game_rules[fg]) then
        display=matching_display(displays,monitor)
        if display and rr.display_candidate(fg,path,full) then
            rr.source_name=display
            return classify(fg,'Display Capture (experimental)',true,path)
        end
    end
    if excluded_live then return '',nil,'Excluded application' end
    local target=next(configured)
    if target and next(configured,target) then return '',nil,'Multiple configured Game Capture targets' end
    retain_running(recent)
    for candidate in pairs(recent) do
        if target and target~=candidate then return '',nil,'Conflicting recent and configured games' end
        target=candidate
    end
    if target then
        rr.source_name=sources[target] or ''
        if fg and not excluded and game_rules[fg] and fg~=target then return '',nil,'Capture and foreground game disagree' end
        return classify(target,configured[target] and 'Configured Game Capture target' or 'Recent Game Capture after Alt-Tab',
            true,fg==target and path or paths[target])
    end
    if other_window then
        rr.source_name=other_window
        return '',nil,'Window Capture is capturing an unregistered window'
    end
    if excluded or (excluded_target and not displays) then return '',nil,'Excluded application' end
    if displays and fg and (rr.display or game_rules[fg]) then
        if not display then return '',nil,'Wrong or unavailable display' end
        rr.source_name=display
    end
    if displays and rr.display and fg then
        if not full then return '',nil,'Not a full-screen game' end
        return '',nil,'Unregistered display application'
    end
    if fg and game_rules[fg] then return classify(fg,'Recognized foreground window',false) end
    return fg or '',nil,'No capture target or recognized foreground game'
end
