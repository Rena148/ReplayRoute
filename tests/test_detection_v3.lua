-- Synthetic launcher folders, genuine Win32 enumeration and OBS JSON parsing.
-- The temporary Steam and Epic roots replace the installed libraries.
return function(h)
    local t,s,scene=h.get(),h.settings,h.scene
    local rr,root=t.rr,t.norm(h.root)
    local ffi=require('ffi')
    ffi.cdef[[
        BOOL CreateDirectoryA(const char*,void*);
        HWND GetDesktopWindow(void);
    ]]
    local kernel32=ffi.load('kernel32')
    local function mkdir(path)
        assert(kernel32.CreateDirectoryA(root..'\\'..path,nil)~=0)
    end
    local dll=os.getenv('OBS_BIN')..'/../../data/obs-scripting/64bit/obslua.dll'
    local native=assert(package.loadlib(dll,'luaopen_obslua'))()
    function h.o.obs_data_create_from_json(data)
        local obj=native.obs_data_create_from_json(data)
        if not obj then return end
        local result={}
        for _,k in ipairs({'DisplayName','InstallLocation','LaunchExecutable'}) do
            result[k]=native.obs_data_get_string(obj,k)
        end
        result.bIsIncompleteInstall=native.obs_data_get_bool(obj,'bIsIncompleteInstall')
        native.obs_data_release(obj)
        return result
    end

    local steam,extra,epic=root..'\\Steam',root..'\\Other disk',root..'\\Manifests'
    mkdir('Steam'); mkdir('Steam\\steamapps')
    mkdir('Other disk'); mkdir('Other disk\\steamapps')
    mkdir('Manifests')
    h.write('Steam/steamapps/libraryfolders.vdf',
        '"libraryfolders"\n{\n"0" { "path" "'..steam:gsub('\\','\\\\')..'" }\n'..
        '"1" { "path" "'..extra:gsub('\\','\\\\')..'" }\n'..
        '"2" { "path" "\\\\server\\\\share" }\n}')
    local function steam_manifest(dir,name,title)
        return h.write(dir..'/steamapps/appmanifest_'..name..'.acf',
            '"AppState"\n{\n"name"\t"'..title..'"\n"installdir" "'..name..'"\n}')
    end
    steam_manifest('Steam','Demo','A Dance: Chapter 2')
    steam_manifest('Other disk','B','Juego del año')
    steam_manifest('Other disk','Reserved','NUL')
    h.write('Steam/steamapps/appmanifest_99.acf','"name" "Escape"\n"installdir" "..\\Folder"')
    h.write('Steam/steamapps/appmanifest_98.acf',string.rep(' ',524289)..'"name" "Bad" "installdir" "Bad"')
    for i=1,12 do h.write('Steam/steamapps/appmanifest_'..i..'.acf','invalid') end
    local epicGame=root..'\\Custom library\\My Epic Game'
    local epicData='{"DisplayName":"Adventure","InstallLocation":"'..epicGame:gsub('\\','\\\\')..
        '","LaunchExecutable":"Client/Binaries/Win64/Test.exe","bIsIncompleteInstall":false}'
    h.write('Manifests/game.item',epicData)
    h.write('Manifests/skip.item',epicData:gsub('Adventure','Other'):gsub('false','true'))
    local function scan_step()
        for fn,ms in pairs(h.timers) do if ms==40 then fn(); return end end
        error('Library refresh timer missing')
    end
    local function finish()
        for _=1,100 do
            if not rr.library_busy then return end
            scan_step()
        end
        error('Library timer did not stop')
    end
    assert(rr.manifests)
    rr.refresh_libraries(steam,epic)
    scan_step()
    assert(rr.library_busy and rr.library_count==0)
    rr.refresh_libraries(steam,epic) -- cancelling mid-enumeration closes handles
    finish()
    assert(rr.library_count==3,'Expected 3 installations, got '..rr.library_count)
    local primary=steam..'\\steamapps\\common\\Demo\\Win64\\Dance.exe'
    local secondary=extra..'\\steamapps\\common\\B\\bin\\game.exe'
    local custom=epicGame..'\\Client\\Binaries\\Win64\\Test.exe'
    assert(rr.library_title(primary)=='A Dance - Chapter 2')
    assert(rr.library_title(secondary:lower())=='Juego del año')
    assert(rr.library_title(custom)=='Adventure')
    assert(not rr.library_title(primary:gsub('Demo','Demo2')))
    assert(not rr.library_title('\\\\server\\share\\other.exe'))
    steam_manifest('Steam','Demo','Changed name')
    assert(rr.library_title(primary)=='A Dance - Chapter 2','Clip save read a manifest again')
    rr.refresh_libraries(steam,epic)
    assert(rr.library_title(primary)=='A Dance - Chapter 2','In-progress refresh lost old index')
    finish()
    assert(rr.library_title(primary)=='Changed name')

    s.auto_create_game_folders=true; s.rr_display=true; script_update(s)
    local game=h.capture('dance.exe','Main capture')
    game.hooked=true; game.hook_exe=primary
    scene.items={game}
    assert(select(2,t.detect())=='Changed name')
    assert(rr.source_name=='Main capture' and rr.library_name=='Steam')
    s.game_rules_v2='dance.exe = My folder'; script_update(s)
    assert(select(2,t.detect())=='My folder' and rr.library_name=='')
    s.rr_exclusions='FoO.Exe, DANCE.exe'; script_update(s)
    local function unclassified(reason)
        local exe,folder,why=t.detect()
        assert(exe=='' and not folder and why==reason,why)
    end
    unclassified('Excluded application')
    game.hooked=false
    unclassified('Excluded application')
    scene.items={}; h.focus('dance.exe',primary,true)
    unclassified('Excluded application')
    s.rr_exclusions=''; script_update(s)

    local monitor={name='Left display',id='monitor_capture',settings={monitor_id='SCREEN-A'}}
    local right={name='Right display',id='monitor_capture',settings={monitor_id='SCREEN-B'}}
    scene.items={monitor}
    h.focus('dance.exe',primary,true,'SCREEN-B')
    unclassified('Wrong or unavailable display') -- even a registered foreground app
    h.focus('test.exe',custom,true,'SCREEN-B')
    unclassified('Wrong or unavailable display')
    scene.items={monitor,right}
    h.focus('test.exe',custom,true,'screen-b')
    assert(select(2,t.detect())=='Adventure')
    assert(rr.source_name=='Right display' and rr.library_name=='Epic')
    right.visible=false
    unclassified('Wrong or unavailable display')
    h.focus('test.exe',custom,false,'screen-a')
    unclassified('Not a full-screen game')
    h.focus('chrome.exe',epicGame..'\\chrome.exe',true,'screen-a')
    unclassified('Unregistered display application')
    monitor.settings.monitor_id='DUMMY'
    h.focus('test.exe',custom,true,ffi.load('user32').GetDesktopWindow())
    unclassified('Wrong or unavailable display')

    s.rr_manifests=false; script_update(s)
    assert(not rr.library_busy and rr.library_count==0 and not rr.library_title(primary))
    monitor.settings.monitor_id='SCREEN-A'
    h.focus('test.exe',custom,true,'SCREEN-A')
    unclassified('Unregistered display application')
    s.rr_manifests=true; script_update(s)
    rr.refresh_libraries(steam,epic)
    scan_step() -- unload while enumeration is in flight
    print('PASS: Steam, Epic, library cache and cancellation, exclusions, foreground monitor and source')
end
