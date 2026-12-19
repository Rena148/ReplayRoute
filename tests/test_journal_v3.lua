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
        h.reload();t=h.get()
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
    h.fail(true)
    t.tick()
    assert(h.read(h.root..'/cannot-journal.mkv')=='kept')
    h.fail(false)
    assert(t.persist());restart();h.tick()
    assert(#t.queue==1003 and h.read(t.queue[#t.queue].src)=='kept')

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
    local original=h.read(state)
    h.write('obs_organizer_state.json.intent','{"version":2,"queue":[]}')
    restart()
    assert(t.report():find('STORAGE ERROR',1,true))
    assert(original==h.read(state) and h.read(intent)=='{"version":2,"queue":[]}')
    print('PASS: incremental intent, crash recovery before/after rename, protected journal')
end
