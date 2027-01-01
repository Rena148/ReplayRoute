-- Runs in its own OBS Lua environment. No changes to the script under test.
local obs,ffi=obslua,require('ffi')
local idle,saves,interval,route,duration=@IDLE@,@SAVES@,@INTERVAL@,@ROUTE@,@DURATION@
ffi.cdef[[
void *GetCurrentProcess(void);
int GetProcessTimes(void*,uint64_t*,uint64_t*,uint64_t*,uint64_t*);
typedef struct { uint32_t size,faults; size_t peak,rss,pool[6]; } RRMemory;
int K32GetProcessMemoryInfo(void*,RRMemory*,uint32_t);
int MultiByteToWideChar(unsigned,unsigned,const char*,int,wchar_t*,int);
unsigned GetFileAttributesW(const wchar_t*);
void *obs_get_video(void);
uint32_t video_output_get_skipped_frames(void*);
uint32_t video_output_get_total_frames(void*);
]]
local kernel,lib=ffi.load('kernel32'),ffi.load('obs')
local process=kernel.GetCurrentProcess()
local cpu,mem=ffi.new('uint64_t[4]'),ffi.new('RRMemory')
local ns=obs.os_gettime_ns
local second,requested,finished,previous=0,0,0
local request,saved,source,target
local frames,records={},{}
local function mark(label)
    local video=lib.obs_get_video()
    records[#records+1]=string.format('T %s %.6f %d %d %d %d',label,ns()/1e9,
        obs.obs_get_lagged_frames(),lib.video_output_get_skipped_frames(video),
        lib.video_output_get_total_frames(video),obs.obs_get_total_frames())
end
local function log(s)
    -- OBS collapses repeated log lines on long runs. Buffer the original
    -- per-second readings and flush once, after the last measurement.
    records[#records+1]=s
    if s=='DONE' then
        local f=assert(io.open(script_path()..'measurements.txt','wb'))
        f:write(table.concat(records,'\n')); f:close()
    end
    if s:sub(1,2)~='S ' or second==0 then obs.script_log(obs.LOG_INFO,'RRBENCH '..s) end
end
local function wide(path)
    local result=ffi.new('wchar_t[?]',#path+1)
    assert(kernel.MultiByteToWideChar(65001,0,path,-1,result,#path+1)>0)
    return result
end
local function exists(path)
    return kernel.GetFileAttributesW(path)~=0xFFFFFFFF
end
function script_tick()
    if not previous then return end
    local now=ns()
    frames[#frames+1]=(now-previous)/1e6
    previous=now
end
local function delivered()
    if not exists(target) or exists(source) then return end
    obs.timer_remove(delivered)
    finished=finished+1
    mark('observed')
    log(string.format('M %.3f',(ns()-saved)/1e6))
end
local function event(e)
    if e==obs.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STARTED then mark('active') end
    if e~=obs.OBS_FRONTEND_EVENT_REPLAY_BUFFER_SAVED then return end
    saved=ns()
    mark('saved')
    assert(request)
    log(string.format('V %.3f %.6f',(saved-request)/1e6,request/1e9))
    request=nil
    if route then
        local p=obs.obs_frontend_get_last_replay()
        local name=assert(p:match('([^/\\]+)$'))
        source=wide(p)
        target=wide(script_path()..'sorted/Unclassified/'..name)
        obs.timer_add(delivered,10)
    else finished=finished+1 end
end
local function sample()
    assert(kernel.GetProcessTimes(process,cpu,cpu+1,cpu+2,cpu+3)~=0)
    assert(kernel.K32GetProcessMemoryInfo(process,mem,ffi.sizeof(mem))~=0)
    log(string.format('S %.6f %.6f %.3f %.3f %.6f %d %d %d',
        ns()/1e9,tonumber(cpu[2]+cpu[3])/1e7,tonumber(mem.rss)/1048576,
        obs.obs_get_active_fps(),obs.obs_get_average_frame_time_ns()/1e6,
        obs.obs_get_lagged_frames(),lib.video_output_get_skipped_frames(lib.obs_get_video()),#frames))
end
local function tick()
    assert(obs.obs_frontend_replay_buffer_active(),'buffer inactive')
    if not previous then previous=ns() end
    sample()
    if second==duration then
        obs.timer_remove(tick)
        previous=nil
        assert(finished==saves,'incomplete saves')
        mark('stop')
        obs.obs_frontend_replay_buffer_stop()
        local f=assert(io.open(script_path()..'intervals.txt','wb'))
        f:write(table.concat(frames,'\n')); f:close()
        log('DONE')
        return
    end
    if requested<saves and second>=idle and (second-idle)%interval==0 then
        assert(finished==requested,'save exceeded interval')
        requested=requested+1
        mark('request')
        request=ns()
        obs.obs_frontend_replay_buffer_save()
    end
    second=second+1
end
local function warm()
    obs.timer_remove(warm)
    log('OBS '..obs.obs_get_version_string())
    obs.timer_add(tick,1000)
end
local function start()
    obs.timer_remove(start)
    assert(obs.obs_frontend_get_current_profile()=='ReplayTest')
    mark('start')
    if not obs.obs_frontend_replay_buffer_active() then obs.obs_frontend_replay_buffer_start() end
    obs.timer_add(warm,5000)
end
function script_load()
    obs.obs_frontend_add_event_callback(event)
    obs.timer_add(start,1500)
end
