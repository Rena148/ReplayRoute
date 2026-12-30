-- Follow a 3.6 user's OBS hotkey bindings, saved formats and learned games.
return function(h)
    local o,s=h.o,h.settings
    local keys,bindings,requests,saved={},0,0,''
    function o.obs_hotkey_register_frontend(name,_,cb)
        assert(name=='ReplayRoute.rr_key_4' and not keys[name])
        keys[name]=cb
        return 4
    end
    function o.obs_hotkey_unregister(fn)
        for k,v in pairs(keys) do if v==fn then keys[k]=nil;return end end
        error('Callback was not registered')
    end
    function o.obs_hotkey_save(id) return {{id=id}} end
    function o.obs_hotkey_load(id,data) assert(id==data[1].id);bindings=bindings+1 end
    function o.obs_frontend_replay_buffer_active() return true end
    function o.obs_frontend_replay_buffer_save() requests=requests+1 end
    function o.obs_frontend_get_last_replay() return saved end
    s.rr_section='games'
    s.rr_game_view='paths'
    s.auto_create_game_folders=true
    s.rr_key_1={{id=1}}
    s.rr_category_1=''
    s.rr_notification='invalid'
    s.rr_layout='{game}/{year}/{month}/{session}/{category}'
    s.rr_template='{game} - {category} {number}'
    s.rr_idle='10'
    s.rr_manifests=false
    h.reload()
    script_save(s)
    h.reload()
    assert(bindings==1 and s.rr_key_1[1].id==1 and s.rr_key_4[1].id==4)
    local t=h.get()
    local rr=t.rr
    local function replay(name)
        saved=h.write(name,name)
        h.event(o.OBS_FRONTEND_EVENT_REPLAY_BUFFER_SAVED)
        h.tick()
        local item=t.queue[#t.queue]
        assert(h.read(item.src)==name)
        return item
    end
    h.scene.items={h.capture('r5apex.exe','Apex capture')}
    local test=assert(keys['ReplayRoute.rr_key_4'])
    test(false)
    assert(rr.probe=='')
    test(true)
    assert(requests==0 and #t.queue==0 and t.report():find('Apex capture',1,true))
    local a=replay('first.mkv')
    assert(rr.probe=='' and not rr.probe_exe)
    assert(a.src:find('\\Apex Legends\\'..os.date('%Y\\%m')..'\\'..a.session..'\\Normal\\Apex Legends - Normal 001.mkv',1,true))
    assert(not a.category and a.origin_source=='Apex capture')
    local b=replay('second.mkv')
    assert(b.session==a.session and b.src:find('\\Normal\\Apex Legends - Normal 002.mkv',1,true))
    h.advance(600)
    local c=replay('third.mkv')
    assert(c.session~=b.session)
    h.event(o.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STOPPED)
    local d=replay('fourth.mkv')
    assert(d.session~=c.session)
    for _,layout in ipairs({'../{game}','{game}//A','C:/{game}','{game}/CON','{game}/{bad}',
            'a/b/c/d/e/f/{game}','{game}/..','{game}\\..','{game}/','{date}'}) do
        assert(not rr.valid_layout(layout),layout)
    end
    assert(rr.valid_layout('{game}/{session}/{date}') and rr.valid_layout(''))
    assert(not rr.clip_dir({original=d.src,layout='{game}/{session}',session='..'},'Valid'))
    local p=script_properties()
    local function modify(key,val)
        s[key]=val
        p[key].modified(p,p[key],s)
        script_update(s)
    end
    assert(p.rr_name_style.visible and p.rr_folder_style.visible and s.rr_folder_style=='legacy')
    modify('rr_folder_style','{game}')
    modify('rr_name_style','')
    local e=replay('fifth.mkv')
    assert(e.src:find('\\Apex Legends\\fifth.mkv',1,true) and not e.session and not e.category)
    -- Invalid old fields and an unfinished edit keep the last valid output.
    local base=s.destination_base_dir
    modify('destination_base_dir','../bad')
    assert(p.status_info.visible and not p.rr_sample.visible)
    s.rr_layout='{game}/../bad';s.rr_template='../bad';script_update(s)
    local f=replay('sixth.mkv')
    assert(f.src==t.norm(base..'/Apex Legends/sixth.mkv') and not f.session)
    s.rr_layout='';s.rr_template=''
    modify('destination_base_dir',base)
    assert(not p.status_info.visible and p.rr_sample.visible)
    modify('rr_section','clips')
    modify('selected_clip',f.src)
    assert(p.rr_clip_info.description:find('Apex capture',1,true))
    s.rr_clip_folder='My Apex'
    p.rr_rule_from_clip(p)
    assert(s.learned_games=='' and s.game_rules_v2=='r5apex.exe = My Apex')
    assert(f.src==t.norm(base..'/Apex Legends/sixth.mkv'))
    h.reload();t=h.get()
    local g=replay('seventh.mkv')
    assert(g.src==t.norm(base..'/My Apex/seventh.mkv') and g.phase=='done')
    p=script_properties()
    modify('selected_clip',g.src)
    assert(p.classify_clip.visible and p.rr_rule_from_clip.visible)
    s.rr_clip_folder='Stale destination'
    local replacement=assert(io.open(g.src,'wb'));replacement:write('replacement');replacement:close()
    t.enqueue(g.src)
    p.classify_clip(p)
    assert(s.selected_clip=='' and h.read(g.src)=='replacement')
    assert(t.queue[#t.queue].folder=='My Apex' and not p.classify_clip.visible)
    assert(requests==0)
    print('PASS: detection shortcut migration, legacy formats, independent edits, learned game override and stale selection')
end
