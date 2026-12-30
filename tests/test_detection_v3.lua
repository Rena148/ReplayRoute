-- Synthetic launcher folders, genuine Win32 enumeration and OBS JSON parsing.
-- The temporary Steam and Epic roots replace the installed libraries.
return function(h)
    local t,s,scene=h.get(),h.settings,h.scene
    local rr,root=t.rr,t.norm(h.root)
    local ffi=require('ffi')
    ffi.cdef[[
        BOOL CreateDirectoryA(const char*,void*);
        unsigned char CreateSymbolicLinkA(const char*,const char*,DWORD);
        DWORD GetFileAttributesA(const char*);
        DWORD GetModuleFileNameA(void*,char*,DWORD);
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
    assert(rr.manifests and not rr.library_busy,'Script load must not scan libraries eagerly')
    local refresh,starts=rr.refresh_libraries,0
    rr.refresh_libraries=function()
        starts=starts+1
        refresh(steam,epic)
    end
    local hidden=h.capture('dance.exe')
    hidden.visible=false
    scene.items={hidden}
    s.auto_create_game_folders=true; script_update(s)
    t.detect()
    assert(starts==0,'Hidden sources triggered a library scan')
    hidden.visible=true
    t.detect()
    t.detect()
    assert(starts==1,'Visible sources must start exactly one scan')
    scan_step()
    assert(rr.library_busy and rr.library_count==0,
        string.format('Expected a partial scan of %s, busy=%s, count=%d',root,tostring(rr.library_busy),rr.library_count))
    rr.refresh_libraries=refresh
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
    -- Identical basenames may be distinct games in different libraries.
    local second=h.capture('dance.exe','Second capture')
    second.hooked=true; second.hook_exe=primary:lower():gsub('\\','/')
    scene.items={game,second}
    assert(select(2,t.detect())=='Changed name')
    second.hook_exe=epicGame..'\\Dance.exe'
    for _,items in ipairs({{game,second},{second,game}}) do
        scene.items=items
        local exe,folder,why=t.detect()
        assert(exe=='' and not folder and why=='Ambiguous or unidentified live capture',
            'Two distinct executable paths were classified as one game')
    end
    second.hook_exe='dance.exe'
    scene.items={game,second}
    assert(select(2,t.detect())=='Changed name','A basename must not discard a known game path')
    scene.items={game}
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
    -- Two games can be open and captured at the same time. Exclude by
    -- executable before resolving competing sources, independent of order.
    local main,trainer='valorant-win64-shipping.exe','fpsaimtrainer.exe'
    local valorant,aim=h.capture(main,'Match'),h.capture(trainer,'Practice')
    valorant.hooked,valorant.hook_exe=true,main
    aim.hooked,aim.hook_exe=true,trainer
    s.game_rules_v2=main..' = Valorant\n'..trainer.." = KovaaK's"
    script_update(s)
    scene.items={aim,valorant}
    unclassified('Ambiguous or unidentified live capture')
    s.rr_exclusions='FPSAimTrainer.exe'; script_update(s)
    local function match()
        local exe,folder,why=t.detect()
        assert(exe==main and folder=='Valorant',why)
    end
    for _,order in ipairs({{aim,valorant},{valorant,aim}}) do
        scene.items=order
        match()
        assert(rr.source_name=='Match')
    end
    aim.id='window_capture'
    match()
    scene.items={aim}
    h.focus(main)
    unclassified('Excluded application') -- never attribute an excluded-only capture to another game
    aim.id='game_capture'
    scene.items={aim,valorant}
    aim.hooked=false; valorant.hooked=false
    h.focus(trainer)
    match()
    -- A dormant excluded target must not hide full-screen Display Capture.
    scene.items={aim,monitor}
    h.focus(main,root..'\\Riot Games\\'..main,true,'SCREEN-A')
    match()
    assert(rr.source_name=='Left display')
    -- A *live* but explicitly excluded hook must not mask a valid game
    -- playing on a captured display. A hidden, windowed or off-monitor
    -- game is insufficient evidence, even when registered.
    aim.hooked=true
    local old=h.capture('old.exe','Old target')
    local main_path=root..'\\Riot Games\\'..main
    for _,order in ipairs({{monitor,aim},{aim,monitor},{aim,old,monitor}}) do
        scene.items=order
        match()
        assert(rr.source_name=='Left display' and select(3,t.detect())=='Display Capture (experimental)')
    end
    h.focus(main,main_path,false,'SCREEN-A')
    unclassified('Excluded application')
    h.focus(main,main_path,true,'SCREEN-B')
    unclassified('Excluded application')
    h.focus(main,main_path,true,'SCREEN-A')
    monitor.visible=false
    unclassified('Excluded application')
    monitor.visible=true
    s.rr_display=false; script_update(s)
    unclassified('Excluded application')
    s.rr_display=true; script_update(s)
    scene.items={old,monitor}
    match()
    assert(rr.source_name=='Left display','A configured target beat the captured monitor')
    scene.items={old,h.capture('unused.exe'),monitor}
    match()
    s.game_rules_v2=''; script_update(s)
    match() -- works before the first automatic rule is learned
    scene.items={old,monitor}
    old.hooked,old.hook_exe=true,'old.exe'
    assert(t.detect()=='old.exe' and rr.source_name=='Old target','Monitor beat a confirmed hook')
    old.hooked=false
    scene.items={aim,monitor}
    h.focus(trainer,root..'\\Steam\\'..trainer,true,'SCREEN-A')
    unclassified('Excluded application')
    s.game_rules_v2='dance.exe = My folder'
    s.rr_exclusions=''; script_update(s)
    scene.items={monitor}
    h.focus('dance.exe',primary,false,'SCREEN-A')
    unclassified('Not a full-screen game')
    h.focus('dance.exe',primary,true,'SCREEN-A')
    rr.test_detection()
    assert(rr.probe_exe=='dance.exe')
    h.o.obs_get_signal_handler().source_update({source=monitor})
    assert(not rr.probe_exe and rr.probe=='')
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

    -- The last positive hook is valid for at most 45 seconds after a
    -- loss, only for the original executable and installation.
    local buffer=ffi.new('char[32768]')
    assert(kernel32.GetModuleFileNameA(nil,buffer,32768)>0)
    local host=ffi.string(buffer)
    local runner=host:match('([^\\/]+)$'):lower()
    local fullscreen=h.capture('ignored.exe','Fullscreen hook')
    fullscreen.settings.capture_mode='any_fullscreen'
    scene.items={fullscreen,monitor}
    t.detect()
    local function lose(path)
        fullscreen.signals.hooked({executable=path})
        fullscreen.signals.unhooked({})
    end
    lose(host)
    h.focus(main,main_path,true,'SCREEN-A')
    match()
    h.focus('desktop.exe',nil,false,'SCREEN-A')
    h.advance(45)
    assert(t.detect()==runner and rr.source_name=='Fullscreen hook')
    h.advance(1)
    assert(not select(2,t.detect()),'The Alt-Tab test extended its own grace period')
    lose(root..'\\Other installation\\'..runner)
    assert(not select(2,t.detect()),'A same-name process at a different path revived a lost capture')

    -- One normalized candidate is reusable. Two matches must not depend
    -- on filesystem enumeration order. User rules always take precedence.
    mkdir('dest')
    mkdir('dest\\VALORANT-Win64-Shipping')
    scene.items={h.capture('valorant.exe')}
    assert(select(2,t.detect())=='VALORANT-Win64-Shipping')
    mkdir('dest\\Valo rant')
    assert(select(2,t.detect())=='Valorant')
    s.game_rules_v2='valorant.exe = Ranked'; script_update(s)
    assert(select(2,t.detect())=='Ranked')
    mkdir('dest\\Apex-Legends')
    scene.items={h.capture('r5apex.exe')}
    assert(select(2,t.detect())=='Apex-Legends')

    -- A game directory might be an existing link to an unrelated location.
    -- Test on hosts that grant symbolic-link creation to this account.
    mkdir('Elsewhere');mkdir('Elsewhere\\Segment')
    local link,target=root..'\\dest\\Sim Link',root..'\\Elsewhere'
    if kernel32.CreateSymbolicLinkA(link,target,1)~=0 then
        scene.items={h.capture('simlink.exe')}
        h.focus('desktop.exe')
        assert(select(2,t.detect())=='simlink','Detection reused a redirected game directory')
        local src=h.write('original.mkv','source')
        local draft={src=src,original=src,folder='Sim Link',layout='{game}/Segment'}
        assert(not t.destination(draft,{}),'Preview followed a link outside the destination')
        assert(not t.destination(draft) and h.read(src)=='source','Save followed a link')

        -- A legacy clip may already have been moved into a redirected folder.
        h.write('Elsewhere/Segment/old.mkv','old')
        local old={src=link..'\\Segment\\old.mkv',original=root..'\\old.mkv',
            exe='old.exe',folder='Sim Link',phase='auto_routed',routing='auto'}
        table.insert(t.queue,old)
        assert(rr.assign(old,'Corrected'))
        h.tick()
        assert(old.phase=='done' and h.read(old.src)=='old')
        assert(kernel32.GetFileAttributesA(link)~=4294967295,'Cleanup deleted a directory link')
        assert(kernel32.GetFileAttributesA(target..'\\Segment')~=4294967295,
            'Cleanup deleted a directory outside the base')
    else
        print('SKIP: directory link creation unavailable ('..tonumber(kernel32.GetLastError())..')')
    end
    s.rr_manifests=true; script_update(s)
    rr.refresh_libraries(steam,epic)
    scan_step() -- unload while enumeration is in flight
    print('PASS: lazy Steam/Epic cache, exclusions, active hooks, display priority, Alt-Tab and folder reuse')
end
