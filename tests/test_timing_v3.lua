-- Minimal ISO BMFF timing tables with opaque media. Real packets are tested
-- separately by portable_timing.py and the independent libavformat reader.
local function u(n)
    return string.char(math.floor(n/16777216),math.floor(n/65536)%256,math.floor(n/256)%256,n%256)
end
local function box(k,data) return u(#data+8)..k..data end
local function full(k,data) return box(k,u(0)..data) end
local function list(k,data,count) return full(k,u(count or 1)..data) end
local function zeros(n) return string.rep('\0',n) end
local function movie(offsets,opts)
    local o=opts or {}
    local n=#offsets
    local head=box('ftyp','isom'..u(512)..'isomiso2avc1mp41')..box('free','')
    local payload=string.rep('A',n)..'audio'
    local mdat=box('mdat',payload)
    local start=#head+8
    local seconds=(n+(o.extra or 2))/120
    local duration=math.ceil(seconds*1000)
    local function track(video)
        local count=video and n or 5
        local step=video and 128 or 1024
        local scale=video and (o.scale or 15360) or 48000
        local md=full('mdhd',zeros(8)..u(scale)..u(video and (n+(o.extra or 2)+1)*step or 5120)..zeros(4))
        local handler=full('hdlr',zeros(4)..(video and 'vide' or 'soun')..zeros(12))
        local ref=list('dref',box('url ',u(o.external and 0 or 1)))
        local desc=list('stsd',box(video and (o.codec or 'avc1') or 'mp4a',zeros(4)..u(1)))
        local time=list('stts',u(count)..u(step))
        if video and o.vfr then time=list('stts',u(n-1)..u(step)..u(1)..u(step*2),2) end
        if not video and o.bad_audio then time=list('stts',u(4)..u(step)) end
        local size=full('stsz',u(0)..u(count)..string.rep(u(1),count))
        local sc=list('stsc',u(1)..u(count)..u(1))
        local pos=video and start or (o.bad_chunk and start+n+50 or start+n)
        local chunks=o.wide and list('co64',u(0)..u(pos)) or list('stco',u(pos))
        local ct=''
        if video and not o.no_offsets then
            local bytes={}
            for i,v in ipairs(offsets) do bytes[i]=u(i==n and o.last_count or 1)..u(v*step) end
            ct=list('ctts',table.concat(bytes),n)
        end
        local keys=video and list('stss',u(o.keyframe or 1)) or ''
        local stbl=box('stbl',desc..time..sc..size..chunks..ct..keys)
        local media=box('mdia',md..handler..box('minf',box('dinf',ref)..stbl))
        local edit=list('elst',u(o.trim and 1 or duration)..u(video and 256 or 0)..u(65536))
        local tk=box('tkhd',u(3)..zeros(16)..u(duration)..zeros(60))
        return box('trak',tk..box('edts',edit)..media)
    end
    local mv=full('mvhd',zeros(8)..u(1000)..u(duration)..zeros(80))
    return head..mdat..box('moov',mv..track(true)..track(false)..(o.extra_track and track(true) or ''))
end

return function(h)
    local t,s=h.get(),h.settings
    assert(s.rr_fix_tail==false and t.rr.fix_tail==false)
    local function run(name,bytes,expected,restart)
        local path=h.write(name,bytes)
        local id=t.rr.identity(path)
        t.enqueue(path)
        t.enqueue(path)
        if restart then h.reload();t=h.get() end
        assert(t.tick())
        local item=t.queue[#t.queue]
        assert(item.phase=='unclassified' and item.signature==item.file_id and item.file_id==id,name)
        assert(h.read(item.src)==(expected or bytes),name)
        assert(item.fix_tail=='')
        return item,path
    end
    local two={2,4,1,1,4}
    local one={2,4,1,1,4,1}
    local src=movie(two)
    local fixed=movie({2,4,1,1,2})
    -- A fresh or upgraded profile with no explicit opt-in must leave even
    -- an eligible MP4 byte-identical. Future opt-in cannot affect old work.
    local untouched=run('default.mp4',src)
    assert(not t.rr.correct_tail(untouched.src,untouched.file_id) and h.read(untouched.src)==src)
    t.enqueue(h.write('before-opt-in.mp4',src))
    assert(not t.queue[#t.queue].fix_tail)
    s.rr_fix_tail=true;script_defaults(s);script_update(s)
    assert(s.rr_fix_tail==true and t.rr.fix_tail==true)
    assert(t.tick() and h.read(t.queue[#t.queue].src)==src)
    local item,path=run('two.MP4',src,fixed,true)
    assert(not t.rr.correct_tail(item.src,item.file_id) and h.read(item.src)==fixed)
    assert(t.rr.undo() and h.read(path)==fixed)
    local options={extra=1,wide=true}
    run('one.mp4',movie(one,options),movie({2,4,1,1,3,1},options))
    run('healthy.mp4',movie({2,4,1,1,4,1,1},{extra=0}))
    -- Two minutes of 120 fps timing entries and a reordered final picture.
    local long={2}
    for i=1,4799 do
        long[#long+1]=4
        long[#long+1]=1
        long[#long+1]=1
    end
    long[#long+1]=4
    local full=movie(long)
    long[#long]=2
    run('long.mp4',full,movie(long))
    run('other.mkv',src)
    run('truncated.mp4',src:sub(1,-2))
    run('duplicate.mp4',movie({2,4,1,2,4}))
    run('interior.mp4',movie({2,4,2,1,4}))
    run('large.mp4',movie({2,4,1,1,5}))
    run('fragmented.mp4',src..box('moof',''))
    for key,value in pairs({scale=7680,vfr=true,external=true,trim=true,bad_chunk=true,
            codec='hvc1',keyframe=5,last_count=2,bad_audio=true,extra_track=true,no_offsets=true}) do
        run(key..'.mp4',movie(two,{[key]=value}))
    end
    t.enqueue(h.write('before-opt-out.mp4',src))
    assert(t.queue[#t.queue].fix_tail=='pending')
    s.rr_fix_tail=false;script_defaults(s);script_update(s)
    assert(t.rr.fix_tail==false and t.tick() and h.read(t.queue[#t.queue].src)==src)
    local skipped=run('disabled.mp4',src)
    s.rr_fix_tail=true;script_update(s)
    assert(t.rr.assign(skipped,'Manual') and t.persist() and t.tick())
    assert(h.read(skipped.src)==src)
    local fresh=t.norm(h.write('guard.mp4',src))
    assert(not t.rr.correct_tail(fresh,'different') and h.read(fresh)==src)
    local id=t.rr.identity(fresh)
    local field=assert(src:find('ctts',1,true))+11+4*8+4
    assert(t.rr.correct_tail(fresh,id,'verify:'..field..':512:256')=='verified')
    assert(not t.rr.correct_tail(fresh,id,'verify:'..field..':600:256'))
    assert(h.read(fresh)==src)
    local ffi=require('ffi')
    ffi.cdef[[int CreateHardLinkA(const char*,const char*,void*);]]
    assert(ffi.C.CreateHardLinkA(h.root..'/alias.mp4',fresh,nil)~=0)
    assert(not t.rr.correct_tail(fresh,id) and h.read(fresh)==src)

    -- A shutdown after the edit but before the receipt leaves a moving row.
    t.enqueue(h.write('crash.mp4',src))
    local saved=t.queue[#t.queue]
    saved.phase='moving'
    saved.dst=assert(t.destination(saved))
    assert(t.rr.persist_intent(saved) and os.rename(saved.src,saved.dst))
    assert(t.rr.correct_tail(saved.dst,saved.file_id)==2)
    h.crash();t=h.get()
    assert(t.tick() and h.read(saved.dst)==fixed)
    assert(t.rr.undo() and h.read(saved.src)==fixed)

    -- If an I/O error prevented verification, retry checks the exact field
    -- after a restart. It must not apply the correction a second time.
    local actual=t.rr.correct_tail
    t.rr.correct_tail=function(p,expected)
        local changed,check=actual(p,expected)
        assert(changed and check)
        return 'unverified',check
    end
    t.enqueue(h.write('uncertain.mp4',src))
    assert(t.tick())
    local uncertain=t.queue[#t.queue]
    assert(uncertain.phase=='blocked' and uncertain.fix_tail:find('^verify:'))
    s.rr_fix_tail=false
    h.reload();t=h.get()
    assert(t.rr.fix_tail==false)
    t.retry()
    assert(t.tick() and t.queue[#t.queue].phase=='unclassified')
    assert(h.read(uncertain.dst)==fixed)
    s.rr_fix_tail=true;script_update(s)

    -- A replacement between the two identity checks cannot earn a receipt.
    local correct=t.rr.correct_tail
    t.rr.correct_tail=function(p)
        local file=assert(io.open(p,'wb'));file:write('replacement');file:close()
    end
    t.enqueue(h.write('replaced.mp4',src))
    assert(t.tick())
    local blocked=t.queue[#t.queue]
    assert(blocked.phase=='blocked' and not blocked.signature and h.read(blocked.dst)=='replacement')
    t.rr.correct_tail=correct
    print('PASS MP4 replay timing, stable identity, undo, retry guards and ignored inputs')
end
