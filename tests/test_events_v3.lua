-- Exercise a save without a new clip, then check the following normal save.
return function(h)
    local o,s=h.o,h.settings
    local saved,active,starts='',false,0
    function o.obs_frontend_get_last_replay() return saved end
    function o.obs_frontend_replay_buffer_active() return active end
    function o.obs_frontend_replay_buffer_save() end
    function o.obs_frontend_replay_buffer_start() starts=starts+1 end
    s.auto_start_replay_buffer=true
    -- Previously saved patterns still work, and removed features never
    -- register a Save shortcut or prevent a normal save.
    s.rr_category_1='';s.rr_category_2='?';s.rr_notification='invalid'
    local key,callback,unregistered
    function o.obs_hotkey_register_frontend(id,_,fn)
        assert(id=='ReplayRoute.rr_key_4' and not callback)
        key,callback=id,fn
        return 123
    end
    function o.obs_hotkey_unregister(fn) assert(fn==callback);unregistered=true;callback=nil end
    function o.obs_hotkey_save(id) assert(id==123);return {'test'} end
    function o.obs_hotkey_load(id,arr) assert(id==123 and arr[1]=='test') end
    s.rr_idle='1'
    s.rr_layout='{game}/{session}'
    s.game_rules_v2='one.exe = One\ntwo.exe = Two'
    h.reload()
    local t=h.get()
    local rr=t.rr
    local function timer(ms)
        for fn,interval in pairs(h.timers) do if interval==ms then return fn end end
    end
    local function save(path)
        saved=path
        h.event(o.OBS_FRONTEND_EVENT_REPLAY_BUFFER_SAVED)
        h.tick()
        return t.queue[#t.queue]
    end

    -- A manual stop takes precedence over the delayed startup check.
    assert(timer(1000))
    h.event(o.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STOPPED)
    assert(not timer(1000),'Pending auto-start would restart a stopped buffer')
    h.event(o.OBS_FRONTEND_EVENT_FINISHED_LOADING)
    timer(1000)()
    assert(starts==1 and timer(3000))
    h.event(o.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STOPPED)
    assert(not timer(3000),'Delayed verification would overwrite stopped status')
    active=true
    h.event(o.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STARTED)
    h.scene.items={h.capture('one.exe')}
    assert(key and callback and not rr.request_replay)
    callback(false);assert(rr.probe=='')
    callback(true);assert(rr.probe_exe=='one.exe' and rr.probe~='')
    script_save(s);assert(s.rr_key_4[1]=='test' and not s.rr_key_1)
    save('')
    assert(not rr.request and #t.queue==0,'Save event with empty path left a pending category')
    local file=h.write('one.mkv','one')
    local first=save(file)
    assert(not first.category and not rr.probe_exe and rr.probe=='' and first.src:find('\\One\\',1,true))
    save(file)
    assert(not rr.request and #t.queue==1,'Duplicate save event left a pending category')

    -- Testing detection must predict a session without starting or refreshing it.
    assert(rr.test_detection():find(first.session,1,true))
    h.scene.items={h.capture('two.exe')}
    assert(rr.test_detection():find(' - 002\\Replay.mkv',1,true),
        'Preview for a different game reused the previous session')
    h.scene.items={h.capture('one.exe')}
    h.advance(59)
    assert(rr.test_detection():find(first.session,1,true))
    h.advance(1)
    assert(rr.test_detection():find(' - 002\\Replay.mkv',1,true),
        'Preview reused an expired session')
    local next_clip=save(h.write('two.mkv','two'))
    assert(not next_clip.category and first.session~=next_clip.session)
    assert(next_clip.session:find(' - 002',1,true))
    -- Versioned capture IDs must use the same matching rule for activation,
    -- deactivation and inspection of a visible scene.
    if timer(50) then timer(50)() end
    local game=h.capture('two.exe')
    game.id='game_capture_v2'
    function o.obs_source_get_unversioned_id(source)
        return source==game and 'game_capture' or source.id
    end
    h.scene.items={game}
    o.obs_get_signal_handler().source_activate({source=game})
    assert(timer(50),'Versioned source activation did not schedule detection')
    timer(50)()
    assert(game.signals.hooked)
    game.visible=false
    o.obs_get_signal_handler().source_deactivate({source=game})
    timer(50)()
    assert(not game.signals.hooked)
    s.rr_layout='';s.rr_template='';s.rr_idle='0'
    s.rr_exclusions='fpsaimtrainer.exe'
    script_update(s)
    callback(true)
    s.rr_exclusions='fpsaimtrainer.exe, unfin'
    script_update(s)
    assert(rr.probe=='' and not rr.probe_exe and rr.exclusions['fpsaimtrainer.exe'])
    h.reload()
    assert(unregistered and callback)
    t=h.get()
    local normal=save(h.write('normal.mkv','normal'))
    assert(not normal.category and not normal.session and normal.layout=='{game}')
    print('PASS: buffer stop, duplicate and empty save events, session preview, versioned sources')
end
