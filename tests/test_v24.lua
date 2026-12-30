-- The harness supplies simulated OBS callbacks and an isolated temporary volume.
return function(h)
    local o,s,root,scene,t=h.o,h.settings,h.root,h.scene,h.get()
    local function reload() h.reload();t=h.get() end
    local function save(name,content)
        t.enqueue(h.write(name,content));h.tick()
        return t.queue[#t.queue]
    end
    local output=root
    function o.obs_frontend_get_current_record_output_path() return output end
    function o.obs_get_locale() return 'es-MX' end
    local fresh={};script_defaults(fresh)
    assert(fresh.destination_base_dir=='' and not fresh.rr_display and fresh.rr_template=='')
    s.destination_base_dir='';s.rr_language='auto';script_update(s)
    local props=script_properties()
    assert(t.rr.es and props.test_detection.description=='Probar detección')
    assert(t.report():find('Automática',1,true))
    s.rr_language='en';script_update(s)
    scene.items={h.capture('r5apex.exe')}
    local count=#t.queue
    props.test_detection(props)
    assert(t.report():find('Apex Legends',1,true) and count==#t.queue and not h.read(root..'/Apex Legends/test.mp4'))
    assert(t.rr.product(h.runner,'python')=='Python','version resource parsing failed')
    assert(t.rr.title('gta5_enhanced.exe','gta5_enhanced')=='Grand Theft Auto V')
    assert(t.rr.title('dungeoncrawler.exe','dungeoncrawler')=='Dark and Darker')
    s.rr_template='{game} - {date} {time} - {original} {number}';script_update(s)
    t.enqueue(h.write('game.mkv','first'))
    output=root..'/input2'
    o.OBS_FRONTEND_EVENT_PROFILE_CHANGED=77;h.event(77)
    h.tick()
    local row=t.queue[#t.queue]
    assert(row.src:find('\\Apex Legends\\Apex Legends - ',1,true) and row.src:match('game %d+%.mkv$'))
    assert(not row.src:find('input2',1,true) and h.read(row.src)=='first')
    assert(row.signature and row.signature~='' and row.undo_from==t.norm(root..'/game.mkv'))
    reload()
    assert(t.rr.last() and t.rr.last().src==row.src)
    h.write('game.mkv','new recording')
    t.rr.undo()
    assert(h.read(root..'/game.mkv')=='new recording' and h.read(row.src)=='first')
    os.remove(root..'/game.mkv')
    h.fail(true);t.rr.undo();h.fail(false)
    assert(h.read(row.src)=='first' and not h.read(root..'/game.mkv'))
    assert(t.persist())
    t.rr.undo()
    assert(h.read(root..'/game.mkv')=='first' and not h.read(row.src) and (not t.rr.last() or t.rr.last().src~=row.src))
    assert(t.queue[#t.queue].phase=='undone')
    output=root
    s.rr_template='';script_update(s)
    row=save('tamper.mp4','first version')
    local changed=assert(io.open(row.src,'ab'));changed:write(' modified');changed:close()
    t.rr.undo()
    assert(not h.read(root..'/tamper.mp4') and h.read(row.src)=='first version modified')
    s.rr_section='clips';script_update(s);props=script_properties()
    assert(not props.undo.visible and not props.last_clip)
    row=save('gone-after-move.mp4','temporary')
    props.refresh(props)
    assert(props.undo.visible and not props.last_clip)
    assert(os.remove(row.src))
    props.refresh(props)
    assert(not props.undo.visible and not props.last_clip)
    row=save('interrupted-undo.mp4','journal')
    row.phase='undoing';row.dst=row.undo_from;assert(t.persist())
    assert(os.rename(row.src,row.dst));reload()
    assert(t.queue[#t.queue].phase=='undone' and h.read(root..'/interrupted-undo.mp4')=='journal')
    assert(not t.rr.valid_template('../{game}') and not t.rr.valid_template('{unknown}'))
    assert(t.rr.valid_template('{game} - {original}'))
    assert(t.rr.filename({original='C:\\clips\\movie.mkv',stamp=''},'Foo')=='movie.mkv')

    -- Do not discover a game from a hidden display source or a fullscreen browser.
    local display={name='Desktop',id='monitor_capture',settings={monitor_id='TEST_MONITOR'}}
    scene.items={display}
    h.focus('newtitle.exe','C:\\SteamLibrary\\steamapps\\common\\Title\\newtitle.exe',true)
    assert(not select(2,t.detect()))
    s.rr_display=true;script_update(s)
    assert(select(2,t.detect())=='newtitle')
    display.visible=false;assert(not select(2,t.detect()));display.visible=true
    h.focus('chrome.exe','C:\\steamapps\\common\\Title\\chrome.exe',true)
    assert(not select(2,t.detect()))
    h.focus('newtitle.exe','C:\\steamapps\\common\\Title\\newtitle.exe',false)
    assert(not select(2,t.detect()))
    h.focus('newtitle.exe','C:\\Other\\newtitle.exe',true);assert(not select(2,t.detect()))
    h.focus('test-desktop.exe')
    scene.items={h.capture('cs2.exe')}
    local offline
    for _,drive in ipairs({'Z','Y','X','W','V'}) do
        if not t.rr.local_path(drive..':\\') then offline=drive..':\\ReplayRouteTest';break end
    end
    assert(offline)
    local receipt={src=offline..'\\missing.mp4',phase='auto_routed',exe='offline.exe',folder='Offline',month='2001-01'}
    table.insert(t.queue,receipt)
    s.destination_base_dir=offline;script_update(s)
    local blocked=save('offline.mp4','keep')
    assert(blocked.phase=='blocked' and h.read(blocked.src)=='keep')
    props=script_properties();props.use_obs(props)
    assert(s.destination_base_dir=='')
    s.game_rules_editor='invalid draft'
    props.retry_blocked(props);h.tick()
    assert(blocked.phase=='blocked','retry redirected an offline clip without confirmation')
    s.selected_clip=blocked.src
    props.selected_clip.modified(props,props.selected_clip,s)
    assert(props.rr_redirect.visible);props.rr_redirect(props);h.tick()
    assert(blocked.phase=='done' and h.read(blocked.src)=='keep')
    assert(s.game_rules_editor=='invalid draft')
    local kept=false
    for _,r in ipairs(t.queue) do if r==receipt then kept=true end end
    assert(kept and not t.rr.gone(offline..'\\missing.mp4'))
    assert(not t.rr.gone(root..'/inaccessible-parent/file.mp4'))
    s.selected_clip=blocked.src
    props.selected_clip.modified(props,props.selected_clip,s)
    assert(s.selected_clip==blocked.src and blocked.phase=='done')
    s.rr_clip_folder='Corrected';props.classify_clip(props);h.tick()
    assert(blocked.src:find('\\Corrected\\',1,true))
    props.undo(props)
    assert(blocked.src:find('\\CS2\\',1,true))
    s.game_rules_editor=s.game_rules_v2
    s.rr_language='es';s.rr_template='{game} - {time}';script_update(s)
    local old_rules=s.game_rules_v2
    count=#t.queue
    reload()
    assert(not t.rr.transfer and s.rr_template=='{game} - {time}' and s.game_rules_v2==old_rules)
    assert(t.rr.display and t.rr.es and count==#t.queue)
    assert(not h.read(root..'/ReplayRoute-settings.json'))
    receipt=nil
    for _,r in ipairs(t.queue) do if r.exe=='offline.exe' then receipt=r end end
    assert(receipt)
    s.rr_template='';s.rr_language='en';script_update(s)

    -- Legacy unavailable references belong in a separate selector. Clearing
    -- works on references only, never active, completed or in-flight work.
    local offline_rows={receipt}
    for i=1,7 do
        local r={src=offline..'\\clip'..i..'.mp4',phase='blocked',exe='old.exe',
                 attempts=1,next=0,error='Source unavailable. Check the drive and permissions'}
        offline_rows[#offline_rows+1]=r
        t.queue[#t.queue+1]=r
    end
    local blocked_count=#t.queue
    s.rr_section='clips'
    props=script_properties()
    assert(props.unavailable_clip.visible and t.report():find('Drive offline: '..offline:sub(1,2)..' (8)',1,true))
    for _,v in ipairs(props.selected_clip.values) do assert(not v:find(offline,1,true)) end
    s.selected_clip=receipt.src
    props.refresh(props)
    assert(s.selected_clip=='')
    props.retry_blocked(props);h.tick()
    assert(offline_rows[2].phase=='blocked' and offline_rows[2].attempts==1)
    props.forget_all(props)
    assert(props.cancel_forget.visible and #t.queue==blocked_count)
    props.cancel_forget(props)
    assert(not props.cancel_forget.visible and #t.queue==blocked_count)
    s.unavailable_clip=offline_rows[2].src
    h.fail(true);props.forget_one(props);h.fail(false)
    assert(#t.queue==blocked_count and t.persist())
    props.forget_one(props)
    assert(#t.queue==blocked_count-1 and s.unavailable_clip=='')
    props.forget_all(props)
    local extra={src=offline..'\\late.mp4',phase='blocked',exe='other.exe',attempts=1,next=0}
    table.insert(t.queue,extra)
    props.forget_all(props)
    assert(#t.queue==blocked_count and props.cancel_forget.visible,'changed set needs a new confirmation')
    props.forget_all(props)
    assert(not props.cancel_forget.visible and #t.queue<blocked_count)
    assert(h.read(blocked.src)=='keep')
    reload()
    for _,r in ipairs(t.queue) do assert(not r.src:find(offline,1,true)) end
    assert(h.read(blocked.src)=='keep')
    local rows={receipt}
    for i=1,505 do table.insert(rows,{phase='auto_routed',src=blocked.src}) end
    t.rr.bound_auto(rows)
    assert(rows[1].phase=='auto_routed' and rows[6].phase=='done' and rows[7].phase=='auto_routed')
    if os.getenv('RR_BENCHMARK')=='1' then
        -- Keep every unresolved record, even at sizes well above the auto limit.
        local start=#t.queue
        for _,size in ipairs({1000,5000,10000}) do
            for i=#t.queue-start+1,size do
                local p=t.norm(root..'/synthetic/'..i..'.mkv')
                table.insert(t.queue,{src=p,original=p,phase='unclassified',month='2026-01',reason='test'})
            end
            local before=os.clock()
            assert(t.persist())
            local elapsed=os.clock()-before
            local saved=dofile('tests/native_json_adapter.lua').load(root..'/obs_organizer_state.json')
            assert(#saved.queue==start+size)
            print(string.format('BENCH %d unresolved rows: %.1f ms for one full snapshot',size,elapsed*1000))
        end
        for i=#t.queue,start+1,-1 do table.remove(t.queue,i) end
        assert(t.persist())
    end
    print('PASS: automatic paths, metadata, template, display, undo, offline drives, settings and tracking limits')
end
