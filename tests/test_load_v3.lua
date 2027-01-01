-- Count bytes passed to OBS's safe JSON writer and exercise real file moves
-- over a simulated eight-hour session. No render loop or wall-clock sleeps.
return function(h)
    local t,s,o=h.get(),h.settings,h.o
    local state=h.root..'/obs_organizer_state.json'
    local write=o.obs_data_save_json_safe
    local bytes,full,intents,largest=0,0,0,0
    function o.obs_data_save_json_safe(data,path,...)
        if not write(data,path,...) then return false end
        local file=assert(io.open(path,'rb'))
        local size=assert(file:seek('end'))
        file:close()
        bytes=bytes+size
        if path==state then full=full+1
        elseif path==state..'.intent' then
            intents=intents+1
            largest=math.max(largest,size)
        else error('Unexpected state path') end
        return true
    end
    s.rr_manifests=false
    s.game_rules_v2='alpha.exe = Alpha\nbeta.exe = Beta'
    s.rr_layout=''
    script_update(s)
    o.blog=function() end
    local source
    function o.obs_frontend_get_last_replay() return source end
    local function reload()
        h.reload();t=h.get()
        -- Allow the two one-shot setup timers to finish.
        for _,interval in ipairs({50,1000}) do
            for fn,delay in pairs(h.timers) do if delay==interval then fn() end end
        end
        assert(next(h.timers)==nil,'timer left running in idle OBS')
    end
    reload()
    assert(h.read(state),'initial checkpoint missing')
    local count=full
    h.event(o.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STARTED)
    h.event(o.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STOPPED)
    reload()
    local idle_writes=full-count
    full,bytes=0,0
    local files={}
    for batch=1,32 do
        local game=batch%2==1 and 'Alpha' or 'Beta'
        h.scene.items={h.capture(game:lower()..'.exe')}
        for i=1,8 do
            source=h.write('burst-'..i..'.mkv',batch..'-'..i)
            for _=1,2 do h.event(o.OBS_FRONTEND_EVENT_REPLAY_BUFFER_SAVED) end
        end
        assert(h.timers[t.tick]==200)
        for i=1,8 do
            assert(t.tick(),'queued clip missing')
            local row=t.queue[#t.queue-8+i]
            assert(row.phase=='done' and row.folder==game)
            assert(not row.session and not row.category and row.layout=='{game}')
            assert(not files[row.src] and h.read(row.src)==batch..'-'..i)
            files[row.src]=batch..'-'..i
        end
        assert(not h.timers[t.tick])
        h.advance(15*60)
    end
    reload()
    assert(#t.rr.undo_groups()==20 and #t.queue<=120)
    for path,contents in pairs(files) do assert(h.read(path)==contents) end
    print(string.format('BURST 256 clips: %d bytes, %d full writes, %d intents, %d idle writes',
        bytes,full,intents,idle_writes))
    assert(full+intents==512,'expected one durable intent and one receipt per clip')

    -- Simulate many unresolved rows without creating thousands of videos.
    for _,size in ipairs({128,500,1000,10000}) do
        for i=#t.queue+1,size-1 do
            local p=t.norm(h.root..'/synthetic/'..i..'.mkv')
            t.queue[i]={src=p,original=p,phase='unclassified',month='2026-01',reason='test'}
        end
        -- Start the measured event from a durable checkpoint as on load.
        assert(t.persist())
        t.rr.reindex()
        bytes,full,intents,largest=0,0,0,0
        local start=os.clock()
        t.enqueue(h.write('large-'..size..'.mkv','video'))
        assert(t.tick() and h.read(t.queue[#t.queue].src)=='video')
        local elapsed=(os.clock()-start)*1000
        print(string.format('LOAD %d rows: %.1f ms, %d bytes, %d full writes, %d intents, %d intent bytes',
            size,elapsed,bytes,full,intents,largest))
        assert(intents==1 and full==1 and largest<2048,'excessive journal writes')
        assert(not h.read(state..'.intent') and not h.timers[t.tick])
    end
    assert(idle_writes==0,'buffer events alone rewrote the state')
    -- Repeat a real burst through the UI event path with 10k rows.
    -- Neither the size of the checkpoint nor a duplicate event should
    -- put delivery back onto the video timer.
    o.OBS_TASK_UI,o.OBS_TASK_GRAPHICS=0,1
    function o.obs_in_task_thread(thread) return thread==o.OBS_TASK_UI end
    full,intents=0,0
    for i=1,8 do
        local name='ui-burst-'..i..'.mkv'
        source=h.write(name,name)
        h.event(o.OBS_FRONTEND_EVENT_REPLAY_BUFFER_SAVED)
        local delivered=t.queue[#t.queue]
        assert(not h.timers[t.tick] and delivered.phase=='done' and h.read(delivered.src)==name)
        h.event(o.OBS_FRONTEND_EVENT_REPLAY_BUFFER_SAVED)
        assert(delivered==t.queue[#t.queue] and not h.timers[t.tick])
    end
    assert(full==8 and intents==8 and not h.read(state..'.intent'))
    print('PASS: idle, rapid duplicate events, bounded history and large queue')
end
