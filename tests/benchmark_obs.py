"""Compare two disposable OBS sessions with the same synthetic replay workload.

Run on 64-bit Windows. No user profile, screen source, audio device or network
service is required. The measured FPS belong to OBS, not to a running game.
Use --idle 30 --saves 60 --runs 2 for a longer, order-balanced comparison.
"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import statistics
import subprocess
import tempfile
import time

import portable_obs


# A separate probe runs in both sessions. ReplayRoute itself stays unmodified.
# Start timing after a warm-up with the buffer active. The delivered timer
# observes the destination on the next 15 ms probe (subject to OBS scheduling).
# GetProcessTimes measures actual CPU time on all cores. IO counters include
# buffered writes and pipes, so they are not a measure of physical disk writes.
PROBE_BASE = r"""
local obs,ffi=obslua,require('ffi')
ffi.cdef[[
    void *GetCurrentProcess(void);
    int GetProcessTimes(void *,uint64_t*,uint64_t*,uint64_t*,uint64_t*);
    int GetProcessIoCounters(void *,uint64_t*);
    typedef struct {
        uint32_t size, faults;
        size_t peak, rss, pool[6];
    } RRBenchMemory;
    int K32GetProcessMemoryInfo(void *,RRBenchMemory*,uint32_t);
    int MultiByteToWideChar(unsigned, unsigned, const char*, int, wchar_t*, int);
    unsigned GetFileAttributesW(const wchar_t*);
    void *obs_get_video(void);
    uint32_t video_output_get_skipped_frames(void*);
]]
local kernel,lib=ffi.load('kernel32'),ffi.load('obs')
local process=kernel.GetCurrentProcess()
local cpu,io,mem=ffi.new('uint64_t[4]'),ffi.new('uint64_t[6]'),ffi.new('RRBenchMemory')
local ns=obs.os_gettime_ns
local function report(line)
    obs.script_log(obs.LOG_INFO,'RRBENCH '..line)
end
local function sample()
    assert(kernel.GetProcessTimes(process,cpu,cpu+1,cpu+2,cpu+3)~=0)
    assert(kernel.GetProcessIoCounters(process,io)~=0)
    assert(kernel.K32GetProcessMemoryInfo(process,mem,ffi.sizeof(mem))~=0)
    report(string.format('S %.6f %.6f %.3f %.0f %.3f %.6f %d %d',
        ns()/1e9,tonumber(cpu[2]+cpu[3])/1e7,tonumber(mem.rss)/1048576,
        tonumber(io[4]),obs.obs_get_active_fps(),obs.obs_get_average_frame_time_ns()/1e6,
        obs.obs_get_lagged_frames(),lib.video_output_get_skipped_frames(lib.obs_get_video())))
end
"""

PROBE = PROBE_BASE + r"""
local idle,saves,interval,route=@IDLE@,@SAVES@,@INTERVAL@,@ROUTE@
local second,requested,finished=0,0,0
local request,saved,target
local function delivered()
    if kernel.GetFileAttributesW(target)==0xFFFFFFFF then return end
    obs.timer_remove(delivered)
    finished=finished+1
    report(string.format('M %.3f',(ns()-saved)/1e6))
end
local function event(e)
    if e~=obs.OBS_FRONTEND_EVENT_REPLAY_BUFFER_SAVED then return end
    saved=ns()
    assert(request)
    report(string.format('V %.3f',(saved-request)/1e6))
    request=nil
    if route then obs.timer_add(delivered,15) else finished=finished+1 end
end
local function tick()
    assert(obs.obs_frontend_replay_buffer_active())
    sample()
    if second==idle+saves*interval then
        obs.timer_remove(tick)
        assert(finished==saves)
        obs.obs_frontend_replay_buffer_stop()
        report('DONE')
        return
    end
    if second>=idle and (second-idle)%interval==0 then
        assert(finished==requested)
        requested=requested+1
        local path=script_path()..string.format('clips/Unclassified/RR-%03d.mkv',requested)
        target=ffi.new('wchar_t[?]',#path+1)
        assert(kernel.MultiByteToWideChar(65001,0,path,-1,target,#path+1)>0)
        request=ns()
        obs.obs_frontend_replay_buffer_save()
    end
    second=second+1
end
local function warm()
    obs.timer_remove(warm)
    report('OBS '..obs.obs_get_version_string())
    obs.timer_add(tick,1000)
end
local function start()
    obs.timer_remove(start)
    obs.obs_frontend_replay_buffer_start()
    obs.timer_add(warm,5000)
end
function script_load()
    obs.obs_frontend_add_event_callback(event)
    obs.timer_add(start,1500)
end
"""


def prepare(folder, args, route, source):
    config, clips = portable_obs.prepare(folder)
    script = folder / portable_obs.SOURCE.name
    script.write_bytes(source)
    probe = folder / "rrbench.lua"
    probe.write_text(PROBE.replace("@IDLE@", str(args.idle)).replace("@SAVES@", str(args.saves))
                     .replace("@INTERVAL@", str(args.interval)).replace("@ROUTE@", str(route).lower()),
                     encoding="utf-8")
    scene_path = config / "basic/scenes/ReplayTest.json"
    scene = json.loads(scene_path.read_text(encoding="utf-8"))
    scripts = [{"path": probe.as_posix(), "settings": {}}]
    if route:
        scripts.append({"path": script.as_posix(), "settings": {
            "auto_start_replay_buffer": False, "rr_manifests": False,
            "game_rules_v2": "", "rr_template": "RR-{number}"}})
    scene["modules"]["scripts-tool"] = scripts
    scene_path.write_text(json.dumps(scene), encoding="utf-8")
    return config, clips


def launch(folder, config, seconds):
    binary = folder / "bin/64bit/obs64.exe"
    startup = subprocess.STARTUPINFO()
    startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    startup.wShowWindow = 0
    process = subprocess.Popen([str(binary), "--portable", "--multi", "--only-bundled-plugins",
                                "--disable-updater", "--disable-missing-files-check", "--minimize-to-tray",
                                "--profile", "ReplayTest", "--collection", "ReplayTest"],
                               cwd=binary.parent, startupinfo=startup)
    log = ""
    try:
        deadline = time.monotonic() + seconds * 1.15 + 45
        while process.poll() is None and time.monotonic() < deadline:
            time.sleep(.5)
            files = list((config / "logs").glob("*.txt"))
            if not files:
                continue
            log = files[0].read_text(encoding="utf-8-sig", errors="replace")
            if "Failed to call" in log or "Failed to load script" in log:
                break
            if "RRBENCH DONE" in log:
                time.sleep(1.5)  # Let the encoder stop before requesting OBS shutdown.
                break
    finally:
        portable_obs.close_test_process(process)
    if process.returncode != 0 or "RRBENCH DONE" not in log:
        details = [line for line in log.splitlines() if "Failed to" in line or "rrbench.lua" in line]
        raise RuntimeError("OBS benchmark failed or timed out\n" + "\n".join(details[-5:]))
    return [line.split("RRBENCH ", 1)[1].split() for line in log.splitlines() if "RRBENCH " in line]


def phase(rows):
    start, end = rows[0], rows[-1]
    seconds = end[0] - start[0]
    return {
        "seconds": round(seconds, 2),
        "cpu_pct_machine": round(100 * (end[1] - start[1]) / seconds / os.cpu_count(), 3),
        "working_set_MiB": round(statistics.mean(row[2] for row in rows), 2),
        "write_KiB": round((end[3] - start[3]) / 1024, 1),
        "obs_fps": round(statistics.mean(row[4] for row in rows[1:]), 3),
        "render_ms": round(statistics.mean(row[5] for row in rows[1:]), 3),
        "lagged_frames": int(end[6] - start[6]),
        "skipped_frames": int(end[7] - start[7]),
    }


def trial(args, route, source):
    duration = args.idle + args.saves * args.interval
    with tempfile.TemporaryDirectory(prefix="rr-bench-") as temp:
        folder = Path(temp)
        config, clips = prepare(folder, args, route, source)
        records = launch(folder, config, duration)
        files = list(clips.rglob("*.mkv"))
        if len(files) != args.saves:
            raise RuntimeError(f"Expected {args.saves} MKVs, found {len(files)}")
        for path in files:
            portable_obs.verify_video(path, None)
        if route:
            state = json.loads((folder / "obs_organizer_state.json").read_text(encoding="utf-8-sig"))
            paths = {Path(row["src"]) for row in state["queue"] if row["phase"] == "unclassified"}
            if paths != set(files):
                raise RuntimeError("Queue and saved files disagree")

    rows = [list(map(float, fields)) for kind, *fields in records if kind == "S"]
    events = [float(line[1]) for line in records if line[0] == "V"]
    moves = [float(line[1]) for line in records if line[0] == "M"]
    if (len(rows) != duration + 1 or len(events) != args.saves
            or len(moves) != (args.saves if route else 0)):
        raise RuntimeError("Incomplete OBS measurements")
    result = {
        "obs": next(line[1] for line in records if line[0] == "OBS"),
        "replayroute": route,
        "idle": phase(rows[:args.idle + 1]),
        "saving": phase(rows[args.idle:]),
        "verified_mkvs": len(files),
        "request_to_saved_ms_median": round(statistics.median(events), 2),
    }
    if route:
        result["saved_to_destination_ms_median"] = round(statistics.median(moves), 2)
        result["saved_to_destination_ms_max"] = max(moves)
        result["request_to_destination_ms_median"] = round(
            statistics.median(save + move for save, move in zip(events, moves)), 2)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--idle", type=int, default=10, help="seconds with active buffer before saves")
    parser.add_argument("--saves", type=int, default=5, help="consecutive replay saves per session")
    parser.add_argument("--interval", type=int, default=2, help="seconds between requests, minimum 2")
    parser.add_argument("--runs", type=int, default=1, help="pairs of sessions, alternating order")
    args = parser.parse_args()
    if args.idle < 2 or args.saves < 1 or args.interval < 2 or args.runs < 1:
        parser.error("Require idle >= 2, saves >= 1, interval >= 2 and runs >= 1")
    source = portable_obs.SOURCE.read_bytes()
    print(json.dumps({**vars(args), "script_sha256": hashlib.sha256(source).hexdigest(),
                      "logical_cpus": os.cpu_count(), "scene": "640x360 30 fps x264 color"}), flush=True)
    for run in range(args.runs):
        for route in ((True, False) if run % 2 else (False, True)):
            print(json.dumps({"pair": run + 1, **trial(args, route, source)}), flush=True)


if __name__ == "__main__":
    main()
