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

    for _,name in ipairs({'NUL .mkv','con .mp4','COM¹.txt','LPT²','COM³'}) do
        assert(not t.safe_folder(name) and not t.valid_base('C:\\Clips\\'..name),name)
    end
    -- Older Windows hosts may lack symlink privileges.
    ffi.cdef[[unsigned char CreateSymbolicLinkW(LPCWSTR,LPCWSTR,DWORD);]]
    local target=h.write('target.mkv','target')
    local link=h.root..'/alias.mkv'
    if k.CreateSymbolicLinkW(wide(link),wide(target),0)~=0 then
        assert(t.rr.identity(target) and not t.rr.identity(link),'followed a file symlink')
        assert(os.remove(link) and h.read(target)=='target')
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

    -- Reusing a deleted destination must replace its stale receipt. Keeping
    -- both paths used to discard the valid row on the next OBS reload.
    local stale=save('reuse.mkv','first capture')
    assert(os.remove(stale.src))
    local replacement=save('reuse.mkv','second capture')
    assert(replacement.src==stale.src and h.read(replacement.src)=='second capture')
    for _,entry in ipairs(t.queue) do assert(entry~=stale,'duplicate persisted path') end
    -- Also recover a snapshot created by a version that kept both rows.
    table.insert(t.queue,1,stale)
    assert(t.persist())
    reload()
    assert(t.rr.last_available() and t.rr.last_available().file_id==replacement.file_id,
        'stale receipt hid the new file')
    assert(t.rr.undo() and h.read(h.root..'/reuse.mkv')=='second capture')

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

    -- A completed rename can also be followed by a replacement before
    -- startup, without an OBS event. Reconcile only the verified file.
    t.enqueue(h.write('restored.mkv','original capture'))
    local restored=newest()
    restored.phase='moving';restored.dst=assert(t.destination(restored))
    assert(t.persist() and os.rename(restored.src,restored.dst))
    h.write('restored.mkv','replacement')
    reload();h.tick()
    assert(newest().phase=='done' and newest().src==restored.dst)
    assert(h.read(restored.src)=='replacement' and h.read(restored.dst)=='original capture')
    assert(os.remove(restored.src))
    newest().phase='undoing';newest().dst=restored.src
    assert(t.persist() and os.rename(restored.dst,restored.src))
    h.write('dest/Second/restored.mkv','another replacement')
    reload()
    assert(newest().phase=='undone' and newest().src==restored.src)
    assert(h.read(restored.src)=='original capture' and h.read(restored.dst)=='another replacement')

    -- Both ends of an interrupted operation can be links to one file.
    -- Do not infer success, or move either link to a suffixed destination.
    ffi.cdef[[BOOL CreateHardLinkW(LPCWSTR,LPCWSTR,void*);]]
    t.enqueue(h.write('linked.mkv','shared'))
    local linked=newest()
    local src,dst=linked.src,assert(t.destination(linked))
    linked.phase='moving';linked.dst=dst
    assert(t.persist() and k.CreateHardLinkW(wide(dst),wide(src),nil)~=0)
    reload();h.tick()
    assert(newest().phase=='blocked' and newest().dst==dst)
    assert(h.read(src)=='shared' and h.read(dst)=='shared')
    assert(os.remove(dst))
    t.retry(true);h.tick()
    assert(newest().phase=='done' and newest().src==dst and not exists(src))
    newest().phase='undoing';newest().dst=src
    assert(t.persist() and k.CreateHardLinkW(wide(src),wide(dst),nil)~=0)
    reload()
    assert(newest().phase=='undoing' and newest().src==dst and newest().next==-1)
    assert(h.read(src)=='shared' and h.read(dst)=='shared')
    assert(os.remove(src))
    t.retry(true);h.tick()
    assert(newest().phase=='undone' and h.read(src)=='shared' and not exists(dst))

    -- An interrupted legacy job without an identity cannot adopt an
    -- unrelated file merely because it occupies the intended destination.
    local legacy=h.write('unknown.mkv','old')
    t.enqueue(legacy)
    local orphan=newest()
    orphan.phase='moving';orphan.dst=assert(t.destination(orphan))
    orphan.file_id='';orphan.signature=''
    assert(t.persist() and os.remove(legacy))
    local unrelated=assert(io.open(orphan.dst,'wb'))
    unrelated:write('unrelated');unrelated:close()
    t.enqueue(h.write('uncertain.mkv','another old capture'))
    local uncertain=newest()
    uncertain.phase='moving';uncertain.dst=assert(t.destination(uncertain))
    uncertain.file_id='';uncertain.signature=''
    assert(t.persist() and os.rename(uncertain.src,uncertain.dst))
    h.write('uncertain.mkv','replacement')
    reload();h.tick()
    local blocked=t.queue[#t.queue-1]
    assert(blocked.phase=='blocked' and blocked.dst==orphan.dst and t.rr.last_available()~=blocked)
    assert(h.read(orphan.dst)=='unrelated' and not h.read(legacy))
    assert(newest().phase=='blocked' and newest().dst==uncertain.dst)
    assert(h.read(uncertain.src)=='replacement' and h.read(uncertain.dst)=='another old capture')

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
    s.rr_section='clips';script_update(s)
    local props=script_properties()
    s.selected_clip=newest().src;s.rr_clip_folder='Rocket League'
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

    -- A v3.6 batch already queued on upgrade retains its operation id,
    -- collision handling, and all-or-nothing preflight on legacy restores.
    input('batchgame.exe')
    local a=save('one.mkv','first')
    local b=save('two.mkv','second')
    local from_a,from_b=a.src,b.src
    assert(t.rr.assign(a,'Batch') and t.rr.assign(b,'Batch'))
    a.batch='500';b.batch='500'
    assert(t.persist())
    reload()
    a,b=t.queue[#t.queue-1],newest()
    assert(t.tick() and a.phase=='done' and b.phase=='pending')
    for _,entry in ipairs(t.rr.undo_groups()) do assert(entry.id~=a.undo_batch) end
    h.tick()
    assert(a.undo_batch==b.undo_batch and a.undo_batch=='500')
    assert(h.read(h.root..'/dest/Batch/Batch.mkv')=='first')
    assert(h.read(h.root..'/dest/Batch/Batch (1).mkv')=='second')
    local group=a.undo_batch
    reload()
    local history=t.rr.undo_groups()
    assert(history[1].id==group and history[1].count==2)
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

    -- Rule edits apply to future clips. Retry cannot reclassify past saves.
    input('future.exe')
    local waiting=save('before.mkv','before').src
    local future=first..'\nfuture.exe = Future'
    configure(future)
    reload()
    assert(t.rr.preview_rules==nil and t.rr.freeze_rules==nil)
    t.retry();h.tick()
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
    local changed
    for _,item in ipairs(t.queue) do if item.src==waiting then changed=item end end
    assert(changed and not t.rr.assign(changed,'Changed'))
    configure(first..'\nfuture.exe = Changed')
    t.retry();h.tick()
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
    -- Only an explicit retry may change the destination of a blocked clip.
    local prior_base=s.destination_base_dir
    local frozen=h.write('frozen.mkv','frozen')
    t.enqueue(frozen)
    s.destination_base_dir=h.root..'/elsewhere'
    script_update(s)
    reload()
    assert(newest().base==t.norm(prior_base))
    h.tick()
    assert(newest().src==t.norm(prior_base..'/Changed/frozen.mkv') and h.read(newest().src)=='frozen')
    local copy=h.write('redirect.mkv','redirect')
    s.destination_base_dir=(h.root:sub(1,1):upper()=='C' and 'D:/Other' or 'C:/Other')
    script_update(s)
    t.enqueue(copy);h.tick()
    assert(newest().phase=='blocked' and h.read(copy)=='redirect')
    s.destination_base_dir=prior_base;script_update(s)
    t.retry();h.tick()
    assert(newest().phase=='blocked' and h.read(copy)=='redirect')
    s.rr_section='clips';s.selected_clip=newest().src;script_update(s)
    props=script_properties()
    assert(props.rr_redirect.visible and not props.rr_confirm_file.visible)
    props.rr_redirect(props);h.tick()
    assert(newest().phase=='done' and h.read(newest().src)=='redirect' and not h.read(copy))

    -- Multiple undos from the same button must follow the visible receipt.
    -- A new event between refresh and click must never target a different clip.
    local earlier=newest()
    local latest=save('latest.mkv','latest')
    assert(not t.rr.undo(earlier.seq,earlier.src) and h.read(latest.src)=='latest')
    local actual=latest.src
    assert(os.rename(actual,h.root..'/hidden.mkv'))
    assert(not t.rr.last_available() and not t.rr.undo() and h.read(earlier.src)=='redirect')
    assert(os.rename(h.root..'/hidden.mkv',actual))
    assert(t.rr.undo(latest.seq,latest.src) and h.read(h.root..'/latest.mkv')=='latest')
    assert(t.rr.last_available()==earlier and t.rr.undo(earlier.seq,earlier.src))
    assert(h.read(copy)=='redirect')

    -- Both events arrive before the first tick. Their persisted names
    -- must remain distinct and keep the same ordering after a power cut.
    input('first.exe')
    configure(first,'{game}')
    t.enqueue(h.write('same-a.mkv','A'))
    local left=assert(newest().plan).dst
    t.enqueue(h.write('same-b.mkv','B'))
    local right=assert(newest().plan).dst
    assert(left~=right and right==left:gsub('%.mkv$',' (1).mkv'))
    h.crash();t=h.get()
    assert(t.queue[#t.queue-1].dst==left and newest().dst==right)
    h.tick()
    assert(h.read(left)=='A' and h.read(right)=='B')
    -- Planning has a small search budget, delivery has the full one.
    -- Exhaust the first 16 names and preserve an ordinary pending row.
    for i=2,15 do
        local occupied=left:gsub('%.mkv$',' ('..i..').mkv')
        local f=assert(io.open(occupied,'wb'))
        f:write(tostring(i));f:close()
    end
    t.enqueue(h.write('overflow.mkv','overflow'))
    assert(not newest().plan and newest().phase=='pending')
    h.crash();t=h.get()
    assert(newest().phase=='pending' and newest().dst=='')
    h.tick()
    assert(newest().src==left:gsub('%.mkv$',' (16).mkv') and h.read(newest().src)=='overflow')
    assert(h.read(left)=='A' and h.read(right)=='B')
    print('PASS: clip identity, frozen destinations, individual corrections, future rules and undo history')
end
