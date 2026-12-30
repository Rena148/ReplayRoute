-- Exercise recovery through the public OBS controls, without manually
-- ticking a queue whose timer may have stopped after a write failure.
return function(h)
    local t,s=h.get(),h.settings
    s.rr_manifests=false
    s.game_rules_v2='sample.exe = Sample'
    h.scene.items={h.capture('sample.exe')}
    h.reload()
    t=h.get()
    local p=script_properties()
    local function fail_save(name)
        local source=h.write(name,name)
        h.fail(true)
        t.enqueue(source)
        assert(not h.timers[t.tick] and h.read(source)==name)
        p.refresh(p)
        assert(p.status_info.description:find('STORAGE ERROR',1,true))
        return source
    end
    local source=fail_save('manual.mkv')
    assert(p.retry_blocked.visible,'a pending clip must offer a storage retry')
    p.retry_blocked(p)
    assert(not h.timers[t.tick] and h.read(source)=='manual.mkv')
    h.fail(false)
    p.retry_blocked(p)
    assert(h.timers[t.tick] and not p.retry_blocked.visible)
    assert(t.tick() and h.read(t.queue[1].src)=='manual.mkv')
    source=fail_save('automatic.mkv')
    h.fail(false)
    script_save(s)
    assert(h.timers[t.tick],'successful OBS save must resume the pending queue')
    assert(not t.report():find('unable to save',1,true))
    assert(t.tick() and h.read(t.queue[2].src)=='automatic.mkv')

    -- An incomplete edit must not silently disable an existing exclusion.
    s.rr_exclusions='sample.exe'
    script_update(s)
    s.rr_exclusions='sample.exe, unfinished'
    script_update(s)
    source=h.write('editing.mkv','editing')
    t.enqueue(source)
    assert(t.tick() and not h.read(source))
    local clip=t.queue[3]
    assert(clip.phase=='unclassified' and clip.exe=='' and h.read(clip.src)=='editing',
        'excluded game routed during a draft')

    -- Invalid opt-in features from previous releases cannot stop normal clips.
    s.rr_exclusions=''
    s.rr_idle='0';s.rr_category_1='';s.rr_category_2='CON'
    s.rr_notification='unknown'
    script_update(s)
    t.enqueue(h.write('simple.mkv','simple'))
    assert(t.tick() and t.queue[4].phase=='done' and h.read(t.queue[4].src)=='simple')

    -- Reproduce an OBS event for which GetFileInformationByHandle failed.
    -- A duplicate callback, reload or generic retry cannot adopt a substitute.
    local path=t.norm(h.write('unverified.mkv','unknown'))
    local identity=t.rr.identity
    t.rr.identity=function(filename)
        if filename~=path then return identity(filename) end
    end
    t.enqueue(path)
    t.rr.identity=identity
    t.enqueue(path)
    assert(t.tick() and #t.queue==5)
    local unverified=t.queue[5]
    assert(unverified.phase=='blocked' and unverified.file_id=='?')
    assert(not unverified.error:find('Source changed',1,true))
    local initial_id=assert(identity(path))
    assert(os.rename(path,h.root..'/first.mkv'))
    h.write('unverified.mkv','different')
    h.reload();t=h.get();unverified=t.queue[5]
    t.retry();h.tick()
    assert(unverified.phase=='blocked' and h.read(path)=='different')
    assert(not t.rr.assign(unverified,'Other'))
    assert(not t.rr.confirm_file(unverified,initial_id))
    assert(h.read(path)=='different' and h.read(h.root..'/first.mkv')=='unknown')
    s.rr_section='clips';s.selected_clip=path;script_update(s)
    p=script_properties()
    p.refresh(p)
    assert(p.rr_confirm_file.visible and not p.classify_clip.visible and not p.retry_blocked.visible)
    p.rr_confirm_file(p)
    assert(h.timers[t.tick] and not p.rr_confirm_file.visible)
    assert(t.tick() and unverified.phase=='done' and not h.read(path))
    assert(h.read(unverified.src)=='different')

    -- A transient failure after the journal write is different. The identity
    -- was known at enqueue, so automatic retries can safely use it.
    local known=t.norm(h.write('known.mkv','known'))
    t.enqueue(known)
    local pending=t.queue[#t.queue]
    local identity_check=t.rr.identity
    local reads=0
    t.rr.identity=function(filename)
        if filename==known then
            reads=reads+1
            if reads==2 then return nil end
        end
        return identity_check(filename)
    end
    assert(t.tick() and reads==2 and pending.phase=='pending' and pending.dst=='')
    assert(h.read(known)=='known' and pending.file_id==identity_check(known))
    t.rr.identity=identity_check
    h.tick()
    assert(pending.phase=='done' and not h.read(known) and h.read(pending.src)=='known')

    -- A successful MoveFileExW is insufficient for a receipt. Require a
    -- readable, matching identity on both the move and the undo path.
    for _,mode in ipairs({'missing','different'}) do
        local input=t.norm(h.write(mode..'.mkv',mode))
        t.enqueue(input)
        local row=t.queue[#t.queue]
        local output=assert(t.destination(row))
        local check=t.rr.identity
        local function disrupt(path)
            t.rr.identity=function(filename)
                local id=check(filename)
                if filename==path and id then
                    if mode=='different' then return initial_id end
                    return nil
                end
                return id
            end
        end
        disrupt(output)
        assert(t.tick() and row.phase=='blocked' and row.src==input and row.dst==output)
        t.enqueue(output)
        assert(t.queue[#t.queue]==row,'duplicate event stole a reserved destination')
        assert(not row.undo_from or row.undo_from=='')
        assert(h.read(output)==mode and not h.read(input))
        t.retry();h.tick()
        assert(row.phase=='blocked' and row.dst==output and h.read(output)==mode)
        t.rr.identity=check
        h.reload();t=h.get();row=t.queue[#t.queue]
        t.retry();h.tick()
        assert(row.phase=='done' and row.src==output and row.undo_from==input)
        assert(t.rr.last_available()==row)
        check=t.rr.identity
        disrupt(input)
        assert(not t.rr.undo() and row.phase=='undoing' and row.dst==input)
        assert(row.undo_from==input and row.src==output and h.read(input)==mode)
        assert(not h.timers[t.tick] and not h.read(output))
        t.retry()
        assert(t.tick() and row.phase=='undoing' and row.next==-1 and not h.timers[t.tick])
        t.rr.identity=check
        h.reload();t=h.get();row=t.queue[#t.queue]
        assert(row.phase=='undone' and row.src==input and h.read(input)==mode)
    end
    print('PASS: storage recovery, independent edits and positive verification after move and undo')
end
