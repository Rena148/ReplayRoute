return function(h)
    local t=h.get()
    local state=h.root..'/obs_organizer_state.json'
    local intent=state..'.intent'
    local native=dofile('tests/native_json_adapter.lua')
    h.settings.auto_create_game_folders=true;script_update(h.settings)
    h.scene.items={h.capture('rocketleague.exe')}
    for i=1,1000 do
        local p=t.norm(h.root..'/offline/'..i..'.mkv')
        t.queue[i]={src=p,original=p,phase='unclassified',month='2026-10',exe='demo.exe'}
    end
    local function start_move(name)
        t.enqueue(h.write(name,name))
        local item=t.queue[#t.queue]
        item.phase='moving'
        item.dst=assert(t.destination(item))
        local before=t.rr.identity(t.norm(state))
        local start=os.clock()
        assert(t.rr.persist_intent(item))
        local elapsed=os.clock()-start
        assert(t.rr.identity(t.norm(state))==before)
        local data=native.load(intent)
        assert(data.base_id==before and #data.queue==1 and data.queue[1].dst==item.dst)
        if os.getenv('RR_BENCHMARK')=='1' then
            print(string.format('BENCH %d rows: %.1f ms for one incremental intent',#t.queue,elapsed*1000))
        end
        return item
    end
    local function restart()
        h.crash();t=h.get()
    end
    -- Termination both after and before the Win32 rename.
    local a=start_move('after.mkv')
    assert(os.rename(a.src,a.dst))
    restart()
    assert(t.queue[#t.queue].phase=='moving')
    h.tick()
    assert(not h.read(intent) and h.read(a.dst)=='after.mkv')
    assert(#native.load(state).queue==1001)
    local b=start_move('before.mkv')
    restart()
    assert(t.queue[#t.queue].dst==b.dst)
    h.tick()
    assert(not h.read(intent) and h.read(b.dst)=='before.mkv' and #t.queue==1002)
    t.enqueue(h.write('cannot-journal.mkv','kept'))
    -- A late collision makes the original intent unusable. If recording
    -- the new name fails, neither file may be moved or overwritten.
    local collision=assert(t.destination(t.queue[#t.queue]))
    local occupied=assert(io.open(collision,'wb'))
    occupied:write('other');occupied:close()
    h.fail(true)
    t.tick()
    assert(h.read(h.root..'/cannot-journal.mkv')=='kept' and h.read(collision)=='other')
    h.fail(false)
    assert(t.persist());restart();h.tick()
    assert(#t.queue==1003 and h.read(t.queue[#t.queue].src)=='kept')
    assert(h.read(collision)=='other' and t.queue[#t.queue].src~=collision)

    -- A live plan for a large history depends on its append journal.
    -- Simulate loss and same-content replacement between enqueue and tick.
    for _,case in ipairs({'lost','replaced'}) do
        local src=h.write(case..'-intent.mkv',case)
        t.enqueue(src)
        local row=t.queue[#t.queue]
        local planned=assert(row.plan).dst
        local data=assert(h.read(intent))
        assert(os.rename(intent,intent..'.'..case))
        if case=='replaced' then h.write('obs_organizer_state.json.intent',data) end
        h.fail(true)
        assert(t.tick() and h.read(src)==case and not h.read(planned))
        h.fail(false)
        t.retry();h.tick()
        assert(row.src==planned and h.read(planned)==case and not h.read(src))
        restart()
        -- A replaced journal is deliberately preserved until recovery
        -- matches the receipt and a checkpoint can retire its new identity.
        assert(t.queue[#t.queue].src==planned and not t.report():find('STORAGE ERROR',1,true))
        assert(t.persist() and not h.read(intent))
    end

    -- Simulate shutdown after checkpoint and before the intent cleanup.
    local destination=start_move('checkpoint.mkv').dst
    local stale=h.read(intent)
    h.tick()
    assert(h.read(destination)=='checkpoint.mkv')
    h.write('obs_organizer_state.json.intent',stale)
    restart();h.tick()
    assert(t.queue[#t.queue].src==destination and t.persist())
    assert(not h.read(intent))
    assert(t.rr.undo())
    h.write('obs_organizer_state.json.intent',stale)
    restart()
    assert(h.read(h.root..'/checkpoint.mkv')=='checkpoint.mkv' and t.persist())
    assert(not h.read(intent))
    local copied=start_move('copy.mkv')
    assert(os.rename(copied.src,copied.dst))
    local contents=h.read(state)
    assert(os.rename(state,state..'.old'))
    h.write('obs_organizer_state.json',contents)
    restart();h.tick()
    assert(t.queue[#t.queue].src==copied.dst and h.read(copied.dst)=='copy.mkv')
    assert(not h.read(intent))
    -- A restored checkpoint can also coincide with a new file at the old
    -- source. The destination still belongs to the journalled recording.
    local reused=start_move('reused.mkv')
    assert(os.rename(reused.src,reused.dst))
    h.write('reused.mkv','replacement')
    contents=h.read(state)
    assert(os.rename(state,state..'.previous'))
    h.write('obs_organizer_state.json',contents)
    restart();h.tick()
    assert(t.queue[#t.queue].src==reused.dst and t.queue[#t.queue].undo_from==reused.src)
    assert(h.read(reused.src)=='replacement' and h.read(reused.dst)=='reused.mkv')
    assert(not h.read(intent))
    -- Interrupt immediately after enqueue, before any move is attempted.
    local before=h.read(state)
    local early=h.write('early.mkv','pending')
    t.enqueue(early)
    local journal=native.load(intent)
    assert(h.read(state)==before and journal.append_to~='' and journal.queue[1].phase=='moving')
    assert(journal.queue[1].dst==t.destination(t.queue[#t.queue],true))
    assert(journal.queue[1].file_id==t.rr.identity(early))
    local base=journal.queue[1].base
    h.settings.destination_base_dir=h.root..'/later'
    restart()
    assert(t.queue[#t.queue].phase=='moving' and t.queue[#t.queue].base==base)
    assert(not t.queue[#t.queue].plan)
    assert(h.read(early)=='pending' and h.read(state)==before)
    h.tick()
    assert(t.queue[#t.queue].src:sub(1,#base)==base and h.read(t.queue[#t.queue].src)=='pending')
    assert(not h.read(intent))
    -- A second arrival must include both captures in the next checkpoint.
    t.enqueue(h.write('early-a.mkv','first'))
    t.enqueue(h.write('early-b.mkv','second'))
    restart();h.tick()
    assert(h.read(t.queue[#t.queue-1].src)=='first' and h.read(t.queue[#t.queue].src)=='second')
    -- OBS settings can be one save behind the journal. Exercise the
    -- mid-rotation window when only the .bak of this checkpoint exists.
    h.settings.rr_template='{game} - {number}'
    script_update(h.settings)
    t.enqueue(h.write('rotate.mkv','rotated'))
    local serial=t.rr.serial
    h.settings.rr_serial=0
    if h.read(intent..'.bak') then assert(os.remove(intent..'.bak')) end
    assert(os.rename(intent,intent..'.bak'))
    restart()
    assert(t.rr.serial==serial and t.queue[#t.queue].phase=='moving')
    h.tick()
    local rotated=t.queue[#t.queue]
    assert(h.read(rotated.src)=='rotated')
    restart()
    assert(t.queue[#t.queue].phase=='auto_routed' and not t.report():find('STORAGE ERROR',1,true))
    -- A second directory entry may share the identity of a prior clip.
    local ffi=require('ffi')
    ffi.cdef[[int CreateHardLinkA(const char*, const char*, void*);]]
    assert(ffi.load('kernel32').CreateHardLinkA(rotated.original,rotated.src,nil)~=0)
    t.enqueue(rotated.original)
    restart()
    assert(t.rr.serial==serial+1 and t.queue[#t.queue].phase=='moving')
    h.tick()
    assert(h.read(rotated.src)=='rotated' and h.read(t.queue[#t.queue].src)=='rotated')
    assert(rotated.src~=t.queue[#t.queue].src)
    local original=h.read(state)
    h.write('obs_organizer_state.json.intent','{"version":2,"queue":[]}')
    restart()
    assert(t.report():find('STORAGE ERROR',1,true))
    assert(original==h.read(state) and h.read(intent)=='{"version":2,"queue":[]}')
    assert(os.remove(intent))
    -- A parseable but incomplete v2 snapshot must not be silently rewritten
    -- as an empty queue, even if some of the other rows are valid.
    for _,broken in ipairs({
        '{"version":2}',
        '{"version":2,"queue":"not an array"}',
        '{"version":2,"queue":[{"src":"a.mkv","phase":"done"},{}]}',
        '{"version":2,"queue":[{"src":"a.mkv","phase":"unknown"}]}',
        '{"version":2,"queue":[{"src":"a.mkv","phase":"moving"}]}'
    }) do
        h.write('obs_organizer_state.json',broken)
        restart()
        assert(t.report():find('STORAGE ERROR',1,true) and #t.queue==0,broken)
        script_save(h.settings)
        restart()
        assert(h.read(state)==broken,'the invalid snapshot was overwritten')
    end
    h.write('obs_organizer_state.json','{"version":2,"queue":[]}')
    restart()
    assert(not t.report():find('STORAGE ERROR',1,true) and #t.queue==0)
    print('PASS: incremental intent, crash recovery before/after rename, protected journal')
end
