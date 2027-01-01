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
    -- For a small queue the first checkpoint is also the rename intent.
    -- Planning must not create folders or make an in-memory pending row
    -- indistinguishable from a move that might already have happened.
    local state=h.root..'/obs_organizer_state.json'
    local function checkpoint()
        local rows=h.o.obs_data_create_from_json_file_safe(state,'bak').queue
        assert(#rows==#t.queue and #rows<64 and not h.read(state..'.intent'))
        return rows[#rows]
    end
    s.game_rules_v2='sample.exe = Planned\nreplacement.exe = Replacement'
    s.rr_layout='{game}';s.rr_template=''
    h.reload();t=h.get()
    local dir=t.norm(h.root..'/dest/Planned')
    local function planned(name)
        local input=t.norm(h.write(name,name))
        local output=dir..'\\'..name
        t.enqueue(input)
        local live,stored=t.queue[#t.queue],checkpoint()
        assert(live.phase=='pending' and live.dst=='' and h.read(input)==name)
        assert(stored.phase=='moving' and stored.src==input and stored.dst==output)
        assert(stored.file_id==t.rr.identity(input) and not h.read(output))
        return input,output
    end
    local save,writes=h.o.obs_data_save_json_safe,0
    h.o.obs_data_save_json_safe=function(...)
        writes=writes+1
        return save(...)
    end
    local input,output=planned('two-writes.mkv')
    assert(writes==1 and t.rr.gone(dir),'enqueue created a destination or wrote twice')
    assert(t.tick() and writes==2,'expected one intent and one receipt')
    h.o.obs_data_save_json_safe=save
    local receipt=checkpoint()
    assert(receipt.phase=='done' and receipt.src==output and receipt.undo_from==input)
    assert(receipt.signature==t.rr.identity(output) and h.read(output)=='two-writes.mkv')

    -- Even a byte-identical replacement is a different checkpoint. Refuse
    -- to move if the fresh write required to supersede it cannot succeed.
    for _,case in ipairs({'missing-state','replaced-state'}) do
        local name=case..'.mkv'
        input,output=planned(name)
        local contents=h.read(state)
        local id=assert(t.rr.identity(t.norm(state)))
        assert(os.rename(state,state..'.'..case))
        if case=='replaced-state' then h.write('obs_organizer_state.json',contents) end
        assert(t.rr.identity(t.norm(state))~=id)
        h.fail(true)
        assert(t.tick() and not h.timers[t.tick])
        assert(h.read(input)==name and not h.read(output),'moved without a valid checkpoint')
        h.fail(false)
        t.retry()
        assert(h.timers[t.tick] and t.tick() and h.read(output)==name and not h.read(input))
        assert(checkpoint().phase=='done')
    end

    -- Simulate a power cut after rename when only the first write survived.
    input,output=planned('receipt.mkv')
    h.fail(true)
    assert(t.tick() and not h.timers[t.tick] and not h.read(input))
    assert(h.read(output)=='receipt.mkv' and checkpoint().phase=='moving')
    h.crash();t=h.get()
    assert(h.timers[t.tick] and t.tick())
    receipt=checkpoint()
    assert(receipt.phase=='done' and receipt.src==output and receipt.undo_from==input)
    assert(receipt.signature==t.rr.identity(output) and t.rr.last_available()==t.queue[#t.queue])
    assert(t.rr.undo() and h.read(input)=='receipt.mkv' and not h.read(output))

    -- A second explicit OBS save at a reused source is a new capture. A
    -- duplicate notification for that same file must not enqueue it twice.
    input,output=planned('reuse-before-tick.mkv')
    local previous=h.root..'/preserved.mkv'
    local size,old_id=#t.queue,checkpoint().file_id
    assert(os.rename(input,previous))
    h.scene.items={h.capture('replacement.exe')}
    h.write('reuse-before-tick.mkv','second')
    t.enqueue(input);t.enqueue(input)
    local next_job=checkpoint()
    assert(#t.queue==size and next_job.file_id~=old_id and next_job.file_id==t.rr.identity(input))
    assert(next_job.folder=='Replacement' and next_job.dst~=output)
    assert(t.tick() and h.read(next_job.dst)=='second' and not h.read(output))
    assert(h.read(previous)=='reuse-before-tick.mkv' and not h.read(input))

    -- After a crash a planned move is restored as "moving". If the
    -- destination folder is now an ordinary file, the untouched source
    -- must still be eligible for Retry with current destination.
    s.game_rules_v2='replacement.exe = Obstructed'
    script_update(s)
    input=t.norm(h.write('obstructed.mkv','waiting'))
    t.enqueue(input)
    assert(checkpoint().phase=='moving')
    h.write('dest/Obstructed','occupied')
    h.crash();t=h.get()
    local blocked=t.queue[#t.queue]
    assert(t.tick() and blocked.phase=='blocked' and h.read(input)=='waiting')
    s.destination_base_dir=h.root..'/reconnected'
    script_update(s)
    assert(t.rr.redirect(blocked),'planned path still reserved despite intact source')
    assert(t.tick() and blocked.phase=='done' and not h.read(input))
    assert(h.read(h.root..'/reconnected/Obstructed/obstructed.mkv')=='waiting')
    assert(h.read(h.root..'/dest/Obstructed')=='occupied')
    print('PASS: storage recovery, two-write delivery, reused paths and verified move and undo')
end
