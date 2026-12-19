-- UI behavior, profiles, OBS save callbacks, session boundaries and category expiry.
return function(h)
    local o,s=h.o,h.settings
    local keys,bindings,requests,active,saved={},0,0,false,''
    function o.obs_hotkey_register_frontend(name,_,cb)
        assert(not keys[name])
        keys[name]=cb
        return tonumber(name:sub(-1))
    end
    function o.obs_hotkey_unregister(fn)
        for k,v in pairs(keys) do if v==fn then keys[k]=nil;return end end
        error('Callback was not registered')
    end
    function o.obs_hotkey_save(id) return {{id=id}} end
    function o.obs_hotkey_load(id,data) assert(id==data[1].id);bindings=bindings+1 end
    function o.obs_frontend_replay_buffer_active() return active end
    function o.obs_frontend_replay_buffer_save() requests=requests+1 end
    function o.obs_frontend_get_last_replay() return saved end
    s.show_options=true
    s.auto_create_game_folders=true
    s.rr_category_1='Best'
    s.rr_layout='{game}/{year}/{month}/{session}/{category}'
    s.rr_template='{game} - {category} {number}'
    s.rr_idle='10'
    h.reload()
    local function press(i,down) keys['ReplayRoute.rr_key_'..i](down) end
    press(1,true)
    assert(requests==0)
    active=true
    press(1,false)
    assert(requests==0)
    script_save(s)
    h.reload()
    assert(bindings==4)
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
    press(4,true)
    assert(requests==0 and #t.queue==0 and t.report():find('Apex capture',1,true))
    press(1,true)
    press(2,true)
    assert(requests==1)
    local a=replay('first.mkv')
    assert(a.src:find('\\Apex Legends\\'..os.date('%Y\\%m')..'\\'..a.session..'\\Best\\Apex Legends - Best 001.mkv',1,true))
    assert(a.category=='Best' and a.origin_source=='Apex capture')
    local b=replay('second.mkv')
    assert(b.session==a.session and b.src:find('\\Normal\\Apex Legends - Normal 002.mkv',1,true))
    press(2,true)
    h.advance(16)
    local c=replay('third.mkv')
    assert(c.category=='' and c.session==b.session)
    h.advance(600)
    press(3,true)
    local d=replay('fourth.mkv')
    assert(c.session~=d.session and d.category=='Edit')
    press(2,true)
    h.event(o.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STOPPED)
    local e=replay('fifth.mkv')
    assert(e.session~=d.session and e.category=='')
    s.rr_layout='';s.rr_template='';s.subfolder_by_date=true;script_update(s)
    press(2,true)
    local f=replay('sixth.mkv')
    assert(f.src:find('\\'..os.date('%Y-%m')..'\\Funny\\sixth.mkv',1,true))
    for _,layout in ipairs({'../{game}','{game}//A','C:/{game}','{game}/CON','{game}/{bad}',
            'a/b/c/d/e/f/{game}','{game}/..','{game}\\..','{game}/','{date}'}) do
        assert(not rr.valid_layout(layout),layout)
    end
    assert(rr.valid_layout('{game}/{session}/{date}') and rr.valid_layout(''))
    assert(not rr.clip_dir({original=f.src,layout='{game}/{session}',session='..'},'Valid'))
    s.rr_layout='{game}/../bad';script_update(s)
    assert(t.report():find('safe folder',1,true) and not rr.request_replay(1))
    s.rr_layout='{game}/{category}/{date}';s.rr_template='{game}-{session}-{number}';script_update(s)
    local p=script_properties()
    local function modify(key,val)
        s[key]=val
        p[key].modified(p,p[key],s)
        script_update(s)
    end
    assert(p.rr_search.visible and not p.rr_layout.visible and p.rr_open.visible)
    modify('rr_search','FIRST.MKV')
    assert(#p.selected_clip.values==1)
    modify('rr_search','Best')
    assert(#p.selected_clip.values==2 and p.selected_clip.values[2]==a.src)
    modify('rr_filter','blocked')
    assert(#p.selected_clip.values==1)
    p.rr_reset_filters(p)
    modify('rr_date','1998-12')
    assert(#p.selected_clip.values==1)
    modify('rr_date',os.date('%Y-%m'))
    assert(#p.selected_clip.values==7)
    modify('selected_clip',a.src)
    assert(p.rr_clip_info.description:find('Apex capture',1,true))
    modify('rr_section','paths')
    assert(p.rr_layout.visible and not p.rr_search.visible and not p.rr_clip_info.visible)
    assert(not p.subfolder_by_date.visible)
    modify('rr_template','{game}-{number}')
    assert(p.rr_sample.description:find('Rocket League-007.mkv',1,true))
    modify('rr_section','games')
    modify('rr_find_game','Apex')
    assert(#p.rr_matches.values==2)
    modify('rr_matches','r5apex.exe')
    assert(s.manual_folder=='Apex Legends' and s.manual_exe=='r5apex.exe')
    modify('rr_section','profiles')
    s.rr_profile='Tournament';s.rr_notification='errors';s.rr_exclusions='foo.exe,bar.exe'
    script_update(s)
    p.rr_profile_save(p)
    local data=h.read(h.root..'/ReplayRoute-profile-Tournament.json')
    assert(data and not data:find('sixth.mkv',1,true) and not data:find('rr_key_',1,true))
    s.rr_layout='';s.rr_notification='off';s.rr_idle='55';s.rr_category_1='Changed';s.rr_exclusions='';script_update(s)
    p.rr_profile_load(p)
    assert(rr.notification=='errors' and rr.idle_minutes==10 and rr.categories[1]=='Best')
    assert(rr.exclusions['bar.exe'] and rr.layout=='{game}/{category}/{date}' and #t.queue==6)
    assert(not rr.transfer(false,'../bad'))
    h.write('ReplayRoute-profile-Bad.json',data:gsub('Best','..'))
    assert(not rr.transfer(true,'Bad') and rr.categories[1]=='Best')
    -- 2.4.0 settings have no optional 3.0.0 fields.
    h.write('ReplayRoute-settings.json',[[
        {"format":"ReplayRoute-settings-1","rr_language":"es","rr_template":"",
         "destination_base_dir":"","default_folder":"Unclassified","learned_games":"",
         "game_rules_v2":"","subfolder_by_date":"no","auto_create_game_folders":"yes",
         "auto_start_replay_buffer":"no","rr_display":"no"}]])
    assert(rr.transfer(true) and rr.es and rr.layout=='' and rr.rename_on_change)
    assert(rr.notification=='off' and rr.categories[1]=='Highlights')
    modify('rr_section','diagnostics')
    assert(t.report():find('Títulos locales',1,true) and not p.rr_search.visible)
    s.rr_layout='{game}/';script_update(s)
    local path=h.write('editing.mkv','editing')
    t.enqueue(path);h.tick();assert(h.read(path)=='editing')
    s.rr_layout='{game}';script_update(s);h.tick()
    assert(h.read(t.queue[#t.queue].src)=='editing' and not h.read(path))
    print('PASS: keys, category expiry, sessions, filters, preview, profile validation and legacy settings')
end
