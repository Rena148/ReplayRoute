-- New OBS replays only. The muxer can close the file after a future reference
-- picture but before one or two B pictures which would precede it on screen.
-- Never remux or rewrite samples. Only an isolated presentation offset in the
-- final moov is eligible. Unsupported layouts fall through to normal routing.
do
ffi.cdef[[
BOOL SetFilePointerEx(HANDLE,int64_t,int64_t*,DWORD);
BOOL WriteFile(HANDLE,const void*,DWORD,DWORD*,void*);
BOOL SetFileTime(HANDLE,const RR_FILETIME*,const RR_FILETIME*,const RR_FILETIME*);
BOOL GetVolumeInformationByHandleW(HANDLE,LPWSTR,DWORD,DWORD*,DWORD*,DWORD*,LPWSTR,DWORD);
]]

-- Offsets inside strings and on disk are zero-based. No pointer arithmetic on
-- untrusted box offsets. The whole parser runs under pcall and never writes.
local function uint(s,i)
    local a,b,c,d=s:byte(i+1,i+4)
    return ((a*256+b)*256+c)*256+d
end
local function be32(n)
    return string.char(math.floor(n/16777216),math.floor(n/65536)%256,math.floor(n/256)%256,n%256)
end
local function boxes(data,parent)
    local pos,limit=parent.pos,parent.limit
    local out={tracks={}}
    local count=0
    while pos<limit do
        count=count+1
        assert(count<=64 and pos+8<=limit)
        local size,kind=uint(data,pos),data:sub(pos+5,pos+8)
        assert(size>=8 and pos+size<=limit)
        local b={pos=pos+8,limit=pos+size}
        if kind=='trak' then
            table.insert(out.tracks,b)
        else
            assert(not out[kind])
            out[kind]=b
        end
        pos=pos+size
    end
    return out
end
local function full(data,b,min)
    assert(b and b.limit-b.pos>=min and uint(data,b.pos)==0)
    return b.pos
end
local function entries(data,b,width,max)
    local p=full(data,b,8)
    local n=uint(data,p+4)
    assert(n>0 and n<=max and p+8+n*width==b.limit)
    return p+8,n
end

-- Require a single sample description and local chunks wholly inside mdat
-- for every track. In particular, no audio sample may alias the patched bytes.
local function samples(data,stbl,codec,start,stop)
    local desc=full(data,stbl.stsd,24)
    assert(uint(data,desc+4)==1 and desc+8+uint(data,desc+8)==stbl.stsd.limit)
    assert(data:sub(desc+13,desc+16)==codec and uint(data,desc+20)%65536==1 and not stbl.stz2)
    local sizes=full(data,stbl.stsz,12)
    local n=uint(data,sizes+8)
    assert(n>0 and n<=216000 and uint(data,sizes+4)==0 and sizes+12+n*4==stbl.stsz.limit)
    local wide=stbl.co64~=nil
    assert(not (wide and stbl.stco))
    local stride=wide and 8 or 4
    local offsets,chunks=entries(data,stbl.co64 or stbl.stco,stride,n)
    local map=entries(data,stbl.stsc,12,chunks)
    local cursor,per,next_run=0,0,1
    local previous=start
    for i=1,chunks do
        if i==next_run then
            assert(uint(data,map)==i and uint(data,map+8)==1)
            per=uint(data,map+4)
            assert(per>0)
            map=map+12
            next_run=map<stbl.stsc.limit and uint(data,map) or chunks+1
            assert(next_run>i and (map==stbl.stsc.limit or next_run<=chunks))
        end
        local pos=uint(data,offsets)
        if wide then pos=pos*4294967296+uint(data,offsets+4) end
        assert(pos>=previous and pos<stop and cursor+per<=n)
        for j=1,per do
            local size=uint(data,sizes+12+cursor*4)
            assert(size>0)
            pos=pos+size
            cursor=cursor+1
        end
        assert(pos<=stop)
        previous=pos
        offsets=offsets+stride
    end
    assert(cursor==n and map==stbl.stsc.limit)
    return n
end

local function video_plan(data,movie,track,media,stbl,n)
    local md=full(data,media.mdhd,24)
    local timescale=uint(data,md+12)
    local step=timescale/120
    local st=entries(data,stbl.stts,8,1)
    assert(n>=5 and step>0 and uint(data,st)==n and uint(data,st+4)==step)
    if not stbl.ctts then return end
    local ct=entries(data,stbl.ctts,8,n)
    local origin=uint(data,ct+4)
    -- OBS H.264 with two frames of reordering and a simple, unit-rate edit.
    local edit=entries(data,boxes(data,track.edts).elst,12,1)
    assert(origin==2*step and uint(data,edit+4)==origin and uint(data,edit+8)==65536)
    local seen,decoded,patch={},0,nil
    for pos=ct,stbl.ctts.limit-8,8 do
        local run,offset=uint(data,pos),uint(data,pos+4)
        assert(run>0 and decoded+run<=n and offset%step==0 and offset<=4*step)
        for i=decoded,decoded+run-1 do
            -- Presentation order can differ from packet order. Require n-1
            -- distinct consecutive slots starting at zero, plus one outlier.
            local slot=i+(offset-origin)/step
            if slot>=n then
                local missing=slot-(n-1)
                assert(not patch and run==1 and i>=n-2 and offset==4*step and missing<=2)
                patch={pos=pos+4,old=be32(offset),new=be32(offset-missing*step),missing=missing,sample=i+1}
            else
                if slot==n-1 then return end -- healthy tail or an interior discontinuity
                assert(slot>=0 and not seen[slot])
                seen[slot]=true
            end
        end
        decoded=decoded+run
    end
    assert(decoded==n)
    if not patch then return end
    if patch.missing==1 then
        assert(uint(data,stbl.ctts.limit-8)==1 and uint(data,stbl.ctts.limit-4)==step)
    end
    -- Leave every random-access point at its original timestamp. In the
    -- absence of stss every sample is a sync sample, so skip that layout.
    local keys=entries(data,stbl.stss,4,n)
    local previous=0
    for p=keys,stbl.stss.limit-4,4 do
        local index=uint(data,p)
        assert(index>previous and index<=n and index~=patch.sample)
        previous=index
    end
    -- Refuse trimmed timelines. The OBS muxer can round its edit duration
    -- and track duration in opposite directions in the movie time base.
    local mv=full(data,movie.mvhd,100)
    local scale=uint(data,mv+12)
    local tk=track.tkhd
    assert(scale>=120 and tk.limit-tk.pos>=84 and data:byte(tk.pos+1)==0)
    local ticks=(n+patch.missing)*scale/120
    local duration=uint(data,tk.pos+20)
    assert(math.abs(ticks-duration)<=1 and math.abs(ticks-uint(data,edit))<=1
        and uint(data,mv+16)>=duration-1)
    local span=uint(data,md+16)-(n+patch.missing)*step
    assert(span==0 or span==step)
    return patch
end

local function check_audio(data,media,stbl,n)
    local md=full(data,media.mdhd,24)
    assert(not stbl.ctts and uint(data,md+12)>0)
    local first=entries(data,stbl.stts,8,n)
    local samples,duration=0,0
    for p=first,stbl.stts.limit-8,8 do
        local count,delta=uint(data,p),uint(data,p+4)
        assert(count>0 and delta>0 and samples+count<=n)
        samples=samples+count
        duration=duration+count*delta
    end
    assert(samples==n and duration==uint(data,md+16))
end

local function plan(data,start,stop)
    local movie=boxes(data,{pos=0,limit=#data})
    assert(not movie.mvex and #movie.tracks>=1 and #movie.tracks<=7)
    local video,patch=false,nil
    for _,b in ipairs(movie.tracks) do
        local track=boxes(data,b)
        local media=boxes(data,track.mdia)
        local handler=full(data,media.hdlr,12)
        local kind=data:sub(handler+9,handler+12)
        local minf=boxes(data,media.minf)
        local ref=entries(data,boxes(data,minf.dinf).dref,12,1)
        assert(uint(data,ref)==12 and data:sub(ref+5,ref+8)=='url ' and uint(data,ref+8)==1)
        local stbl=boxes(data,minf.stbl)
        if kind=='vide' then
            assert(not video)
            video=true
            patch=video_plan(data,movie,track,media,stbl,samples(data,stbl,'avc1',start,stop))
            if not patch then return end
        else
            assert(kind=='soun')
            check_audio(data,media,stbl,samples(data,stbl,'mp4a',start,stop))
        end
    end
    return patch
end

local function correct(file,expected,attempt)
    -- Keep the queue's strict identity (including last write time) intact,
    -- even if OBS exits between this edit and the move checkpoint.
    if not attempt.verify then
        local keep=ffi.new('RR_FILETIME',4294967295,4294967295)
        if kernel32.SetFileTime(file,nil,nil,keep)==0 then return end
    end
    local info=ffi.new('RR_FILE_INFO')
    if kernel32.GetFileInformationByHandle(file,info)==0 or info.links~=1
       or bit.band(info.attributes,0x4e11)~=0 or rr.info_identity(info)~=expected then return end
    local fs=ffi.new('wchar_t[32]')
    if kernel32.GetVolumeInformationByHandleW(file,nil,0,nil,nil,nil,fs,32)==0 or from_wide(fs)~='NTFS' then return end
    local size=info.sizeHigh*4294967296+info.sizeLow
    if size<64 or size>2^40 then return end
    local count=ffi.new('DWORD[1]')
    local function read(pos,length)
        local buf=ffi.new('uint8_t[?]',length)
        if kernel32.SetFilePointerEx(file,pos,nil,0)~=0 and
           kernel32.ReadFile(file,buf,length,count,nil)~=0 and count[0]==length then
            return ffi.string(buf,length)
        end
    end
    -- After an unverified write, a retry must positively identify either
    -- the old or new field on the same file. It cannot patch from a journal.
    if attempt.verify then
        local at,old,new=attempt.verify:match('^verify:(%d+):(%d+):(%d+)$')
        at,old,new=tonumber(at),tonumber(old),tonumber(new)
        if not at or at>size-4 or old>4294967295 or new>=old then return end
        local value=read(at,4)
        if value==be32(old) or value==be32(new) then return 'verified' end
        return
    end
    -- OBS's replay muxer writes ftyp [free] mdat moov, including when
    -- Recording Format is Hybrid MP4. Never scan or copy the media payload.
    local head=read(0,64)
    if not head or head:sub(5,12)~='ftypisom' then return end
    local pos=uint(head,0)
    if pos<16 or pos>40 then return end
    if head:sub(pos+5,pos+8)=='free' and uint(head,pos)==8 then pos=pos+8 end
    if head:sub(pos+5,pos+8)~='mdat' then return end
    local length,start=uint(head,pos),pos+8
    if length==1 then
        length=uint(head,pos+8)*4294967296+uint(head,pos+12)
        start=pos+16
    end
    local stop=pos+length
    if stop<=start or size-stop<16 or size-stop>8*1024*1024 then return end
    local box=read(stop,8)
    if not box or box:sub(5)~='moov' or uint(box,0)~=size-stop then return end
    local data=read(stop+8,size-stop-8)
    if not data then return end
    local patch=plan(data,start,stop)
    if not patch then return end
    local at=stop+8+patch.pos
    if read(at,4)~=patch.old then return end
    -- Exclusive, write-through handle. Only write the bytes that differ,
    -- and never straddle a sector boundary.
    local first,last=1,4
    while patch.old:byte(first)==patch.new:byte(first) do first=first+1 end
    while patch.old:byte(last)==patch.new:byte(last) do last=last-1 end
    local address,length=at+first-1,last-first+1
    if address%512+length>512 then return 'skipped' end
    local function replace(value)
        return kernel32.SetFilePointerEx(file,address,nil,0)~=0
            and kernel32.WriteFile(file,value:sub(first,last),length,count,nil)~=0 and count[0]==length
            and read(at,4)==value
    end
    attempt.proof=string.format('verify:%.0f:%d:%d',at,uint(patch.old,0),uint(patch.new,0))
    if replace(patch.new) then return patch.missing end
    if read(at,4)==patch.old or replace(patch.old) then return 'skipped' end
    return 'unverified'
end

function rr.correct_tail(path,expected,verify)
    -- A receipt may still need verification after opt-out. That path only
    -- reads the saved field and never acquires write access.
    if not verify and not rr.fix_tail then return end
    if not rr.local_path(path) or not path:lower():match('%.mp4$')
       or kernel32.GetDriveTypeW(to_wide(path:sub(1,3)))~=3 then return end
    local file=kernel32.CreateFileW(to_wide(path),verify and 0x80000000 or 0xc0000000,0,nil,3,0x80200000,nil)
    if file==nil or file==ffi.cast('HANDLE',-1) then return 'skipped' end
    local attempt={verify=verify}
    local ok,result=pcall(correct,file,expected,attempt)
    kernel32.CloseHandle(file)
    if ok then return result,attempt.proof end
    if attempt.proof then return 'unverified',attempt.proof end
end
end
