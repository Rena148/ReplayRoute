-- Exercise three sections via public OBS controls and temporary clips.
return function(h)
    local o,s=h.o,h.settings
    function o.obs_get_locale() return 'es-ES' end
    function o.obs_frontend_get_current_record_output_path() return h.root end
    s.destination_base_dir=''
    s.rr_manifests=false
    h.reload()
    local t=h.get()
    local p=script_properties()
    local function change(key,v)
        s[key]=v
        p[key].modified(p,p[key],s)
        script_update(s)
    end
    local function expect(key,part)
        assert(p[key].description:find(part,1,true),p[key].description)
    end
    local function view(v) change('rr_section',v) end
    assert(s.rr_section=='home' and not p.show_options)
    assert(table.concat(p.rr_section.values,',')=='home,settings,clips')
    for _,key in ipairs({'rr_game_view','rr_layout','rr_template','rr_idle','rr_rename','rr_profile','rr_transfer',
        'rr_category_1','rr_category_2','rr_category_3','rr_notification','rr_filter','rr_date','rr_search',
        'rr_manifests','rr_refresh_library','rr_export','rr_import','rr_apply_all','rr_apply_new','game_rules_editor'}) do
        assert(not p[key],'Retired property '..key)
    end
    local initial={rr_section=true,rr_guide=true,status_info=true,refresh=true,test_detection=true}
    for k,prop in pairs(p) do
        assert((prop.visible~=false)==(initial[k]==true),'Unexpected home visibility for '..k)
    end
    expect('status_info','Ajustes → Salida')
    expect('status_info','Búfer: Detenido')
    assert(not p.status_info.description:find('Pendientes'))
    h.scene.items={h.capture('fpsaimtrainer.exe')}
    p.test_detection(p)
    expect('status_info','Destino')
    assert(#t.queue==0 and t.rr.serial==0 and p.rr_ignore.visible)
    -- The detection shortcut can change the reported executable before
    -- the user presses a button that was drawn for the previous test.
    h.scene.items={h.capture('unrelated.exe')}
    t.rr.test_detection()
    p.rr_ignore(p)
    assert(s.rr_exclusions=='')
    h.scene.items={h.capture('fpsaimtrainer.exe')}
    p.test_detection(p);p.rr_ignore(p)
    assert(t.rr.exclusions['fpsaimtrainer.exe'] and not p.rr_ignore.visible)
    assert(s.rr_exclusions=='fpsaimtrainer.exe' and t.rr.probe=='')
    p.test_detection(p)
    expect('status_info','excluida')
    assert(not p.rr_ignore.visible)
    function o.obs_frontend_replay_buffer_active() return true end
    p.refresh(p)
    expect('status_info','Guardar repetición')
    expect('status_info','Búfer: Activo')
    h.scene.items={h.capture('sample.exe')}
    p.test_detection(p)
    view('settings')
    assert(not p.rr_ignore.visible and not p.test_detection.visible)
    assert(p.rr_exclusions.visible and p.rr_display.visible and p.auto_create_game_folders.visible)
    assert(p.rr_fix_tail.visible and s.rr_fix_tail==false and t.rr.fix_tail==false)
    expect('rr_fix_tail','120 FPS')
    assert(p.destination_base_dir.visible and p.auto_start_replay_buffer.visible and p.rr_language.visible)
    assert(p.rr_folder_style.visible and p.rr_name_style.visible and p.rr_sample.visible)
    assert(#p.rr_folder_style.values==2 and #p.rr_name_style.values==3)
    expect('rr_guide','fpsaimtrainer.exe')
    change('destination_base_dir',h.root..'/test-output')
    expect('rr_sample','test-output\\Rocket League\\Replay.mkv')
    assert(p.use_obs.visible)
    p.use_obs(p)
    assert(not p.use_obs.visible and s.destination_base_dir=='')
    change('rr_exclusions','Invalid')
    expect('status_info','.exe')
    assert(t.rr.exclusions['fpsaimtrainer.exe'])
    change('rr_exclusions','fpsaimtrainer.exe, example.exe')
    assert(not p.status_info.visible and t.rr.exclusions['example.exe'])
    assert(t.rr.probe=='' and not t.rr.probe_exe)
    expect('rr_sample','Rocket League\\Replay.mkv')
    change('rr_folder_style','{game}/{year}-{month}')
    expect('rr_sample','Rocket League\\'..os.date('%Y-%m')..'\\Replay.mkv')
    change('rr_name_style','{game} - {number}')
    expect('rr_sample','Rocket League - 001.mkv')
    change('rr_folder_style','{game}')
    change('rr_name_style','')
    assert(s.rr_layout=='' and s.rr_template=='')

    -- Existing selections remain effective on initial callback dispatch.
    -- Only an explicit preset change retires a legacy format.
    s.rr_layout='{game}/Saved/{date}';s.rr_template='{original} - {number}'
    s.rr_section='games';s.rr_game_view='paths';s.rr_display=true
    h.reload();t=h.get();p=script_properties()
    assert(s.rr_section=='settings' and s.rr_folder_style=='legacy' and s.rr_name_style=='legacy')
    for _,prop in pairs(p) do if prop.modified then prop.modified(p,prop,s) end end
    assert(s.rr_layout=='{game}/Saved/{date}' and s.rr_template=='{original} - {number}')
    assert(#p.rr_folder_style.values==3 and #p.rr_name_style.values==4)
    expect('rr_sample','\\Saved\\'..os.date('%Y-%m-%d')..'\\Replay - 001.mkv')
    change('rr_name_style','')
    assert(s.rr_template=='' and s.rr_folder_style=='legacy' and #p.rr_name_style.values==3)
    change('rr_folder_style','{game}')
    assert(s.rr_layout=='' and #p.rr_folder_style.values==2)
    assert(s.rr_display and s.rr_exclusions=='fpsaimtrainer.exe, example.exe')

    s.subfolder_by_date=true;s.show_options=false;s.rr_section='diagnostics'
    h.reload();t=h.get();p=script_properties()
    assert(s.rr_section=='home' and s.show_options==nil)
    view('settings')
    change('rr_folder_style',s.rr_folder_style)
    assert(s.rr_folder_style=='{game}/{year}-{month}' and s.rr_layout=='' and s.subfolder_by_date)
    change('rr_folder_style','{game}')
    assert(s.rr_layout=='' and not s.subfolder_by_date)
    change('rr_name_style','{game} - {date} {time}')
    change('rr_folder_style','{game}/{year}-{month}')
    t.enqueue(h.write('route.mkv','original'));h.tick()
    local item=t.queue[1]
    assert(item.src:find('\\Unclassified\\'..os.date('%Y-%m')..'\\Unclassified - ',1,true))
    assert(h.read(item.src)=='original')
    local original=item.src
    view('home')
    assert(p.rr_open.visible and not p.undo.visible)
    expect('status_info','Sin clasificar: 1')
    expect('status_info','Último juego · Sin clasificar')
    expect('status_info','Último clip · Unclassified - ')
    expect('status_info','Guardado en · '..t.rr.parent(item.src))
    view('clips')
    assert(not p.classify_clip.visible and not p.rr_rule_from_clip.visible)
    change('selected_clip',original)
    assert(p.classify_clip.visible and p.rr_rule_from_clip.visible)
    s.rr_clip_folder='../bad'
    p.rr_rule_from_clip(p);p.classify_clip(p)
    assert(s.game_rules_v2=='' and item.src==original)
    s.rr_clip_folder='My Game'
    p.rr_rule_from_clip(p)
    assert(s.game_rules_v2=='sample.exe = My Game' and item.src==original and item.phase=='unclassified')
    expect('status_info','Solo clips nuevos')
    s.rr_clip_folder='Only This Clip'
    p.classify_clip(p)
    assert(not p.classify_clip.visible and item.src:find('\\Only This Clip\\',1,true))
    assert(s.game_rules_v2=='sample.exe = My Game' and h.read(item.src)=='original')
    view('home')
    expect('status_info','Último juego · Only This Clip')
    view('clips')
    -- A newer replay between rendering and clicking Undo must not be
    -- silently undone. A refresh should then target the new receipt.
    local moved=item.src
    t.enqueue(h.write('second.mkv','second'));h.tick()
    local second=t.queue[2]
    assert(second.src:find('\\My Game\\',1,true) and item.src==moved)
    p.undo(p)
    assert(h.read(second.src)=='second' and not h.read(h.root..'/second.mkv') and item.src==moved)
    expect('undo',second.src:match('[^\\]+$'))
    p.undo(p);h.tick()
    assert(h.read(h.root..'/second.mkv')=='second' and item.src==moved)
    p.undo(p);h.tick()
    assert(h.read(original)=='original' and item.src==original)

    -- New arrivals can push the selected row onto another page between
    -- refreshes. The visible list and the active correction must agree.
    view('clips')
    change('selected_clip',original)
    s.rr_clip_folder='In progress'
    for i=1,50 do
        local src=h.write('other-'..i..'.mkv','other')
        table.insert(t.queue,{src=src,phase='unclassified',exe='other.exe'})
    end
    p.refresh(p)
    assert(p.clip_page.visible and p.classify_clip.visible and s.selected_clip==original)
    assert(p.selected_clip.values[3]==original and s.rr_clip_folder=='In progress',
        'selected clip is outside the displayed page')
    p.clip_page(p)
    assert(s.selected_clip=='' and s.rr_clip_folder=='' and not p.classify_clip.visible)


    -- Include OBS's initial pass through all control callbacks. The temporary
    -- base is online but its synthetic subfolder is absent.
    local function open_home()
        local panel=script_properties()
        for _,prop in pairs(panel) do if prop.modified then prop.modified(panel,prop,s) end end
        return panel
    end
    s.rr_section='home'
    if os.getenv('RR_BENCHMARK')=='1' then
        local before=#t.queue
        for _,count in ipairs({1000,10000}) do
            for i=#t.queue+1,count do
                local path=t.norm(h.root..'/synthetic/q-'..i..'.mkv')
                t.queue[i]={src=path,original=path,phase='unclassified',month='2025-11',reason='test'}
            end
            local start=os.clock()
            for _=1,20 do open_home() end
            print(string.format('BENCH Home %d rows: %.2f ms per render (mock controls)',count,(os.clock()-start)*50))
            assert(#t.queue==count)
        end
        for i=#t.queue,before+1,-1 do t.queue[i]=nil end
    end


    -- Settings never scan the queue or touch clip files. Home takes one
    -- summary and performs no reconciliation of missing source paths.
    local scans=0
    local unavailable=t.rr.unavailable_rows
    t.rr.unavailable_rows=function(counts) scans=scans+1;return unavailable(counts) end
    t.rr.gone=function() error('unexpected per-file pruning') end
    p=open_home()
    assert(scans==1 and #p.selected_clip.values==0)
    view('settings')
    change('rr_exclusions','fpsaimtrainer.exe')
    assert(scans==1)
    print('PASS: three sections, live examples, migration, exclusions, single-clip fixes, future rules and guarded undo')
end
