-- Real Windows files, OBS LuaJIT and JSON. Only frontend events are simulated.
return function(h)
    local t,s=h.get(),h.settings
    local before='1:2:3:4:5:6:7:8:9'
    assert(t.rr.after_rename(before,'1:2:3:0:0:6:7:8:9'))
    assert(not t.rr.after_rename(before,'1:2:4:0:0:6:7:8:9'))
    assert(not t.rr.after_rename(before,'1:2:3:0:0:6:7:8:0'))
    local ffi=require('ffi')
    local k=ffi.load('kernel32')
    local function wide(path)
        local n=k.MultiByteToWideChar(65001,0,path,-1,nil,0)
        local buf=ffi.new('wchar_t[?]',n)
        k.MultiByteToWideChar(65001,0,path,-1,buf,n)
        return buf
    end
    local function exists(path)
        return k.GetFileAttributesW(wide(path))~=4294967295
    end
    local function reload()
        h.reload()
        t=h.get()
    end
    local function newest()
        return t.queue[#t.queue]
    end
    local function save(name,content)
        t.enqueue(h.write(name,content))
        h.tick()
        return newest()
    end
    local function configure(rules,template)
        s.game_rules_v2=rules
        s.rr_template=template or ''
        script_update(s)
    end
    local function input(exe)
        h.scene.items={h.capture(exe)}
    end

    -- A blocked replay was replaced at the original path. First retry the
    -- old job without a save event, then deliver the actual new save event.
    local first='first.exe = First\nsecond.exe = Second'
    configure(first)
    input('first.exe')
    local path=h.write('locked.mp4','old recording')
    local lock=k.CreateFileW(wide(path),0x80000000,0,nil,3,0,nil)
    assert(lock~=ffi.cast('HANDLE',-1))
    t.enqueue(path)
    local old_id=newest().file_id
    h.tick()
    k.CloseHandle(lock)
    assert(newest().phase=='blocked' and old_id==t.rr.identity(path))
    assert(os.rename(path,h.root..'/old.mp4'))
    h.write('locked.mp4','new recording')
    reload()
    assert(newest().file_id==old_id and old_id~=t.rr.identity(path))
    t.retry(true)
    h.tick()
    assert(newest().phase=='blocked' and h.read(path)=='new recording')
    assert(not h.read(h.root..'/dest/First/locked.mp4'))
    input('second.exe')
    t.enqueue(path)
    t.enqueue(path)
    h.tick()
    assert(#t.queue==1 and newest().phase=='done')
    assert(h.read(h.root..'/dest/Second/locked.mp4')=='new recording')
    assert(h.read(h.root..'/old.mp4')=='old recording')

    -- Reject source substitution between enqueue and the first timer tick.
    local pending=h.write('waiting.mp4','A')
    t.enqueue(pending)
    assert(os.rename(pending,h.root..'/waiting-original.mp4'))
    h.write('waiting.mp4','B')
    h.tick()
    assert(newest().phase=='blocked' and h.read(pending)=='B')
    assert(not t.rr.assign(newest(),'Wrong') and h.read(pending)=='B')

    -- A new save may arrive before a journalled, successful move has been
    -- reconciled. Recover the old receipt while classifying the new replay.
    input('first.exe')
    local interrupted=h.write('interrupted.mkv','first replay')
    t.enqueue(interrupted)
    local prior_job=newest()
    prior_job.phase='moving';prior_job.dst=assert(t.destination(prior_job))
    assert(t.persist() and os.rename(prior_job.src,prior_job.dst))
    reload()
    input('second.exe')
    local next_job=save('interrupted.mkv','second replay')
    assert(h.read(h.root..'/dest/First/interrupted.mkv')=='first replay')
    assert(next_job.folder=='Second' and h.read(next_job.src)=='second replay')

    -- Changing the global template must not change an existing capture's
    -- timestamp, counter, extension or original name on manual correction.
    h.scene.items={h.capture('first.exe'),h.capture('second.exe')}
    local template='{game} - {date} {time} - {original} {number}'
    configure(first,template)
    local clip=save('shot.mkv','ambiguous')
    assert(clip.phase=='unclassified' and clip.name:find('Unclassified',1,true))
    local corrected=clip.name:gsub('Unclassified','Rocket League')
    local prior=clip.src
    configure(first,'{game}')
    reload()
    assert(newest().name_template==template)
    s.show_options=true;script_update(s)
    local props=script_properties()
    s.selected_clip=newest().src;s.manual_folder='Rocket League'
    props.classify_clip(props)
    h.tick()
    assert(newest().src==t.norm(h.root..'/dest/Rocket League/'..corrected))
    assert(h.read(newest().src)=='ambiguous' and not h.read(prior))
    -- Undo the correction, then the initial delivery, across reloads.
    reload()
    assert(t.rr.undo())
    assert(h.read(prior)=='ambiguous')
    reload()
    assert(t.rr.undo())
    assert(h.read(h.root..'/shot.mkv')=='ambiguous')

    -- Preserving names is optional, including collision suffixes.
    s.rr_rename=false;script_update(s)
    local kept=save('keep.mkv','preserve name')
    assert(t.rr.assign(kept,'Keep'))
    h.tick()
    assert(kept.src==t.norm(h.root..'/dest/Keep/Unclassified.mkv'))
    s.rr_rename=true;script_update(s)

    -- Previews are read-only. A simulated collision between two incoming
    -- names must be counted even if the destination folder does not exist.
    input('batchgame.exe')
    local a=save('one.mkv','first')
    local b=save('two.mkv','second')
    local from_a,from_b=a.src,b.src
    local rules=first..'\nbatchgame.exe = Batch'
    local preview=t.rr.preview_rules(assert(t.parse_rules(rules)))
    assert(a.file_id==t.rr.identity(a.src) and b.file_id==t.rr.identity(b.src))
    assert(preview.count==2 and preview.conflicts==1 and preview.unavailable==0,preview.text)
    assert(#preview.examples==2 and preview.text:find('Batch',1,true))
    assert(not exists(h.root..'/dest/Batch'))
    assert(h.read(from_a)=='first' and h.read(from_b)=='second')
    s.rr_section='games';s.rr_template='{original}'
    script_update(s)
    props=script_properties()
    s.game_rules_editor=rules
    props.retry(props)
    assert(props.rr_plan.visible and not exists(h.root..'/dest/Batch'))
    -- Editing the draft invalidates confirmation, even for the same count.
    s.game_rules_editor=first..'\nbatchgame.exe = Different'
    props.rr_apply_all(props)
    assert(props.rr_plan.visible and props.rr_plan.description:find('Different',1,true))
    assert(not exists(h.root..'/dest/Different') and h.read(from_a)=='first')
    s.game_rules_editor=rules
    props.retry(props);props.rr_apply_all(props)
    assert(a.phase=='done' and b.phase=='pending','batch must advance one clip per tick')
    for _,entry in ipairs(t.rr.undo_groups()) do assert(entry.id~=a.undo_batch) end
    h.tick()
    assert(a.undo_batch==b.undo_batch and a.undo_batch~='')
    assert(h.read(h.root..'/dest/Batch/Batch.mkv')=='first')
    assert(h.read(h.root..'/dest/Batch/Batch (1).mkv')=='second')
    local group=a.undo_batch
    reload()
    local history=t.rr.undo_groups()
    assert(history[1].id==group and history[1].count==2)

    -- A conflict anywhere in a batch rejects it before any move begins.
    local occupied=assert(io.open(from_b,'wb'))
    occupied:write('another clip');occupied:close()
    assert(not t.rr.undo_batch(group) and not h.read(from_a))
    assert(h.read(from_b)=='another clip')
    assert(os.remove(from_b))
    h.fail(true)
    assert(not t.rr.undo_batch(group))
    h.fail(false)
    assert(t.persist() and not h.read(from_a) and not h.read(from_b))
    assert(t.rr.undo_batch(group))
    assert(h.read(from_a)=='first' and not h.read(from_b))
    reload()
    h.tick()
    assert(h.read(from_a)=='first' and h.read(from_b)=='second')

    -- A future-only edit survives restarts and unrelated rule changes.
    input('future.exe')
    local waiting=save('before.mkv','before').src
    local future=rules..'\nfuture.exe = Future'
    local draft=assert(t.parse_rules(future))
    assert(t.rr.preview_rules(draft).count==1)
    h.fail(true)
    assert(not t.rr.freeze_rules(draft))
    h.fail(false)
    assert(t.persist() and t.rr.preview_rules(draft).count==1)
    props=script_properties()
    s.game_rules_editor=future
    props.retry(props)
    assert(props.rr_apply_new.visible)
    props.rr_apply_new(props)
    assert(s.game_rules_v2:find('future.exe = Future',1,true))
    s.rr_template='';script_update(s)
    reload()
    assert(t.rr.preview_rules(draft).count==0)
    t.retry(false,true);h.tick()
    assert(h.read(waiting)=='before')
    local after=save('after.mkv','after')
    assert(after.src==t.norm(h.root..'/dest/Future/after.mkv'))

    -- Twenty operations remain available, including after reloading OBS.
    for i=1,22 do save('clip'..i..'.mkv','clip '..i) end
    reload()
    history=t.rr.undo_groups()
    assert(#history==20)
    assert(t.rr.undo_batch(history[20].id))
    assert(h.read(h.root..'/clip3.mkv')=='clip 3')
    assert(h.read(h.root..'/dest/Future/clip1.mkv')=='clip 1')

    -- Losing the old undo receipt must not disable identity checks when
    -- reclassifying a tracked clip after an external change.
    local file=assert(io.open(waiting,'ab'))
    file:write(' changed');file:close()
    local change=assert(t.parse_rules(rules..'\nfuture.exe = Changed'))
    local changed=t.rr.preview_rules(change)
    assert(changed.count==0 and changed.unavailable==1)
    configure(rules..'\nfuture.exe = Changed')
    t.retry(false,true);h.tick()
    assert(h.read(waiting)=='before changed')

    -- An operation limit also applies to repeated corrections of one file.
    -- Older paths must not reappear after popping the last live receipt.
    local layered=save('many.mkv','many moves')
    for i=1,22 do
        assert(t.rr.assign(layered,'Layer '..i))
        h.tick()
    end
    reload()
    for i=22,3,-1 do
        local groups=t.rr.undo_groups()
        assert(#groups==1 and t.rr.undo_batch(groups[1].id))
        assert(h.read(h.root..'/dest/Layer '..(i-1)..'/many.mkv')=='many moves')
    end
    assert(#t.rr.undo_groups()==0)
    print('PASS: clip identity, filename corrections, previews, future-only rules and persistent batch undo')
end
