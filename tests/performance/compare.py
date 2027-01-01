"""Offline A–E comparison. Windows x64, OBS 33, NVENC, FFmpeg/FFprobe.

A OBS alone, B published 3.7.0, C candidate default, D candidate opt-in,
E candidate default with independent FPSDual and a local RTMP receiver.
Only the synthetic loop and two pulse tracks are recorded. One OBS at a time.
"""
import argparse
import contextlib
import ctypes as ct
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import statistics as stat
import subprocess
import sys
import tempfile
import threading
import time

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import benchmark_obs
import portable_obs
import portable_timing
from verify_replay_av import require

RELEASE = "d4d6bc27c827f07cc28cad911356fe47f789df3115e3f4f0386d43e6019acd1c"


def digest(data):
    return hashlib.sha256(data).hexdigest()


def pattern(movie):
    subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi", "-i",
                    "testsrc2=size=1920x1080:rate=120", "-t", "6", "-filter:v",
                    "scroll=horizontal=0.001:vertical=0.0005", "-c:v", "libx264",
                    "-threads", "6", "-crf", "18", "-preset", "ultrafast", "-g", "120",
                    "-pix_fmt", "yuv420p", str(movie)], check=True, timeout=120)


def prepare(folder, movie, arm, source, duration, count):
    config, clips = portable_timing.prepare(folder, True, True, "")
    profile = config / "basic/profiles/ReplayTest/basic.ini"
    ini = profile.read_text("utf-8").replace("RecRBSize=64", "RecRBSize=4096")
    require("RecRBTime=120" in ini and "RecRBSize=4096" in ini, "Incorrect buffer")
    profile.write_text(ini, encoding="utf-8")
    for name in ("user.ini", "global.ini"):
        file = config / name
        file.write_text(file.read_text("utf-8").replace("[General]", "[General]\nLanguage=en-US"),
                        encoding="utf-8")
    (folder / "sorted").mkdir()
    first = 122 if duration >= 130 else (duration - 8 if count == 1 else 4)
    interval = (duration - first - 5) // max(count - 1, 1)
    require(interval >= 3, "Too many saves for the chosen duration")
    params = dict(DURATION=duration, IDLE=first, INTERVAL=interval, SAVES=count,
                  ROUTE="false" if arm == "A" else "true")
    probe = folder / "rrbench.lua"
    code = (HERE / "observe.lua").read_text("utf-8")
    for key, value in params.items():
        code = code.replace("@" + key + "@", str(value))
    probe.write_text(code, encoding="utf-8")
    scripts = [dict(path=probe.as_posix(), settings={})]
    if arm != "A":
        lua = folder / portable_obs.SOURCE.name
        lua.write_bytes(source)
        settings = dict(auto_start_replay_buffer=False, rr_manifests=False,
                        game_rules_v2="rr-synthetic.exe = Test", rr_language="en",
                        destination_base_dir=(folder / "sorted").as_posix())
        if arm == "D":
            settings["rr_fix_tail"] = True
        scripts.append(dict(path=lua.as_posix(), settings=settings))
    path = config / "basic/scenes/ReplayTest.json"
    scene = json.loads(path.read_text("utf-8"))
    color, = [s for s in scene["sources"] if s["name"] == "Color"]
    color.update(id="ffmpeg_source", versioned_id="ffmpeg_source",
                 settings=dict(local_file=movie.as_posix(), is_local_file=True,
                               looping=True, restart_on_activate=True, hw_decode=True))
    scene["modules"]["scripts-tool"] = scripts
    path.write_text(json.dumps(scene), encoding="utf-8")
    return config, clips, first, interval


class Gpu:
    def __init__(self):
        self.lib=None
        try:
            n=ct.WinDLL("nvml.dll")
            self.handle=ct.c_void_p()
            if n.nvmlInit_v2()==0 and n.nvmlDeviceGetHandleByIndex_v2(0,ct.byref(self.handle))==0:
                self.lib=n
        except (OSError,AttributeError):
            pass
    def sample(self):
        if not self.lib:
            return
        pair=(ct.c_uint*2)()
        use=ct.c_uint()
        period=ct.c_uint()
        if (self.lib.nvmlDeviceGetUtilizationRates(self.handle,pair)==0 and
            self.lib.nvmlDeviceGetEncoderUtilization(self.handle,ct.byref(use),ct.byref(period))==0):
            def read_uints(name, count, *args):
                fn = getattr(self.lib, name, None)
                values = [ct.c_uint() for _ in range(count)]
                if fn and fn(self.handle, *args, *(ct.byref(v) for v in values)) == 0:
                    return [v.value for v in values]
                return [None] * count
            sessions, fps, latency = read_uints("nvmlDeviceGetEncoderStats", 3)
            return dict(gpu_pct=pair[0], nvenc_pct=use.value, nvenc_sessions=sessions,
                        nvenc_fps=fps, nvenc_latency_us=latency,
                        decode_pct=read_uints("nvmlDeviceGetDecoderUtilization", 2)[0],
                        video_mhz=read_uints("nvmlDeviceGetClockInfo", 1, 3)[0],
                        pstate=read_uints("nvmlDeviceGetPerformanceState", 1)[0])
    def close(self):
        if self.lib:
            self.lib.nvmlShutdown()


def sample_gpu(stop, data):
    gpu = Gpu()
    try:
        while not stop.wait(0.5):
            sample = gpu.sample()
            if sample:
                data.append((time.perf_counter(), sample))
    finally:
        gpu.close()


def regular_interval(ms):
    # FFprobe prints each pts_time rounded to a microsecond. Two adjacent
    # 120 FPS timestamps therefore differ by either 8.333 or 8.334 ms.
    return abs(ms - 1000 / 120) <= 0.001


def count_final_gaps(clips):
    return sum(not regular_interval(c["final_interval_ms"]) for c in clips)


def counter_changes(rows):
    """Report increments at sample boundaries. Never sum the two counters."""
    changes = []
    for i, (a, b) in enumerate(zip(rows, rows[1:])):
        lagged, skipped = int(b[5]-a[5]), int(b[6]-a[6])
        require(min(lagged, skipped) >= 0, "Unexpected OBS counter reset")
        if lagged or skipped:
            changes.append(dict(second=i, lagged=lagged, skipped=skipped))
    return changes


def inspect(path, full):
    probe = subprocess.run(["ffprobe", "-v", "error", "-show_entries",
                            "stream=codec_name,width,height,sample_rate,duration:packet=stream_index,pts_time",
                            "-of", "json", str(path)], capture_output=True, timeout=60, check=True)
    require(not probe.stderr, "MP4 read error")
    info = json.loads(probe.stdout)
    streams = info["streams"]
    require([s["codec_name"] for s in streams] == ["h264", "aac", "aac"], "Track mismatch")
    require(all(s["sample_rate"] == "48000" for s in streams[1:]), "Audio format mismatch")
    require((streams[0]["width"], streams[0]["height"]) == (1920, 1080), "Resolution mismatch")
    pts = [sorted(float(p["pts_time"]) for p in info["packets"] if p["stream_index"] == i)
           for i in range(3)]
    require(all(len(track) > 100 for track in pts), "Empty or incomplete track")
    require(pts[1] == pts[2], "Audio timeline mismatch")
    video = pts[0]
    require(all(regular_interval((b-a)*1000) for a,b in zip(video, video[1:-1])),
            "Irregular video intervals before final frame")
    require(not full or 117 <= video[-1]-video[0] <= 122, "Incomplete two-minute replay")
    # Full decode is deliberately outside the timed process.
    subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-xerror", "-threads", "4", "-i",
                    str(path), "-map", "0:v", "-map", "0:a", "-f", "null", "-"],
                   timeout=240, check=True)
    motion = subprocess.check_output(["ffmpeg", "-nostdin", "-v", "error", "-ss", str(video[len(video)//2]),
                                      "-i", str(path), "-t", "0.3", "-an", "-vf", "scale=48:27",
                                      "-f", "framemd5", "-"], timeout=30)
    unique = len({l.split(b",")[-1] for l in motion.splitlines() if l.startswith(b"0,")})
    require(unique > 1, "Static picture in moving pattern")
    return dict(frames=len(video), seconds=round(video[-1]-video[0]+1/120, 4),
                mib=round(path.stat().st_size/1048576, 2), distinct_sample=unique,
                audio_packets=len(pts[1]), audio_start_ms=round(1000*(pts[1][0]-video[0]), 3),
                audio_end_ms=round(1000*(pts[1][-1]-video[-1]), 3),
                final_interval_ms=round((video[-1]-video[-2])*1000, 3))


def event_trace(lines, rows, gpu_data):
    # Use one clock throughout. OBS already accumulated counts before the
    # first 1 Hz measurement, including time spent warming up the encoder.
    t0 = rows[0][0]
    events = [dict(event=event, t=round(float(timestamp)-t0, 4), lagged=int(lagged),
                   skipped=int(skipped), total=int(total), rendered=int(rendered))
              for kind,event,timestamp,lagged,skipped,total,rendered in (v for v in lines if v[0]=="T")]
    require(events and events[0]["event"]=="start" and events[-1]["event"]=="stop",
            "Missing buffer markers")
    start = events[0]
    first = next(v for v in events if v["event"]=="request")
    def delta(end):
        d = {k:end[k]-start[k] for k in ("lagged","skipped","total","rendered")}
        require(min(d.values())>=0, "Counter reset during warm-up")
        return d
    trace = [dict(t=round(stamp-t0, 4), **sample) for stamp,sample in gpu_data
             if start["t"] <= stamp-t0 <= events[-1]["t"]]
    return dict(markers=events, gpu_trace=trace, from_start_to_request=delta(first),
                from_start_to_stop=delta(events[-1]))


def analyze(folder, config, arm, count, duration, first, interval, gpu_data):
    log = "\n".join(p.read_text(encoding="utf-8-sig",errors="replace")
                    for p in (config / "logs").glob("*.txt"))
    version = "3.7.0" if arm == "B" else "3.7.1"
    require(log.count("ReplayRoute " + version + " loaded") == int(arm != "A")
            and (arm != "A" or "ReplayRoute " not in log), "Incorrect script loaded")
    require("Replay Buffer Stop" in log and "Failed to call" not in log, "OBS script error")
    require(re.search(r"fps:\s+120/1", log), "Unexpected FPS")
    section = log.partition("[obs-nvenc: 'advanced_video_recording'] settings:")[2]
    require(section, "NVENC recording was not confirmed")
    for field,value in dict(rate_control="CQP", cqp=23, keyint=240, multipass="disabled",
                            preset="p5", tuning="hq", lookahead="false", **{"b-frames":2}).items():
        require(re.search(r"\b"+field+r":\s+"+str(value)+r"\b",section[:1200]), field+" mismatch")
    lines = [l.split() for l in (folder / "measurements.txt").read_text("ascii").splitlines()]
    rows = [list(map(float, x)) for kind,*x in lines if kind=="S"]
    moves = [float(x[1]) for x in lines if x[0]=="M"]
    saves = [float(x[1]) for x in lines if x[0]=="V"]
    ticks = list(map(float,(folder / "intervals.txt").read_text().splitlines()))
    require(len(rows)==duration+1 and len(saves)==count and len(moves)==(count if arm!="A" else 0)
            and rows[-1][7]==len(ticks), "Incomplete measurement")
    gpu = [(v["gpu_pct"],v["nvenc_pct"]) for stamp,v in gpu_data if rows[0][0]<=stamp<=rows[-1][0]]
    require(len(gpu)>duration, "Insufficient GPU samples")
    def period(lo,hi):
        a,b = rows[lo],rows[hi]
        return dict(lagged=int(b[5]-a[5]), skipped=int(b[6]-a[6]))
    requests = [first+k*interval for k in range(count)]
    windows = [period(t,t+2) for t in requests]
    result = dict(obs=next(x[1] for x in lines if x[0]=="OBS"), seconds=round(rows[-1][0]-rows[0][0],3),
                  obs_fps=round(stat.mean(row[3] for row in rows[1:]),4),
                  cpu_pct=round(100*(rows[-1][1]-rows[0][1])/(rows[-1][0]-rows[0][0])/os.cpu_count(),3),
                  gpu_pct=round(stat.mean(x for x,_ in gpu),2), nvenc_pct=round(stat.mean(y for _,y in gpu),2),
                  ram_mib=round(stat.mean(row[2] for row in rows),2),
                  render_ms=round(stat.mean(row[4] for row in rows[1:]),4), ticks=len(ticks),
                  tick_p99_ms=round(sorted(ticks)[math.ceil(.99*len(ticks))-1],3),
                  request_seconds=requests, counter_changes=counter_changes(rows),
                  before_first_request=period(0,first),
                  **period(0,-1), windows_2s=windows, request_to_event_ms=saves,
                  event_to_observed_ms=moves, request_to_observed_ms=[round(a+b,3) for a,b in zip(saves,moves)],
                  corrections=log.count("Final frame advanced by"), checks_skipped=log.count("Timing check skipped"))
    result.update(event_trace(lines, rows, gpu_data))
    files = sorted((folder / ("clips" if arm=="A" else "sorted")).rglob("*.mp4"))
    require(len(files)==count, "Unexpected clip count")
    state = folder / "obs_organizer_state.json"
    if arm=="A":
        require(not state.exists(), "Unexpected router state")
    else:
        queue = json.loads(state.read_text("utf-8-sig"))["queue"]
        require(len(queue)==count and {Path(r["src"]) for r in queue}==set(files) and
                all(r["phase"]=="unclassified" and r["file_id"] and r["file_id"]==r["signature"]
                    and not Path(r["undo_from"]).exists() for r in queue)
                and not list((folder / "clips").iterdir()), "Unverified move")
    require(arm=="D" or result["corrections"]==0, "Unexpected MP4 edit")
    result["clips"] = [inspect(p, first>=120) for p in files]
    result["remaining_gaps"] = count_final_gaps(result["clips"])
    return result


def trial(movie, arm, source, duration, saves):
    with tempfile.TemporaryDirectory(prefix="rr-compare-") as tmp:
        folder = Path(tmp)
        require(shutil.disk_usage(folder).free > (saves*4096+2048)*1048576, "Insufficient temporary storage")
        config, _, first, interval = prepare(folder, movie, arm, source, duration, saves)
        context = contextlib.nullcontext()
        if arm=="E":
            from fpsdual import loopback
            context = loopback.local_stream(folder, config)
        data, stop = [], threading.Event()
        sampler = threading.Thread(target=sample_gpu, args=(stop,data))
        with context as stream:
            sampler.start()
            try:
                benchmark_obs.launch(folder, config, duration+8)
            finally:
                stop.set()
                sampler.join()
        result = analyze(folder, config, arm, saves, duration, first, interval, data)
        if arm=="E":
            result["stream"] = stream.summary()
            require(result["stream"]["replay_saves"]==saves, "Save outside active RTMP")
            require(result["stream"]["seconds"] >= duration - 1, "Short RTMP stream")
        return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", type=Path, required=True)
    parser.add_argument("--order", default="ABCDDCBA", help="use ABCDEEDCBA to include independent FPSDual")
    parser.add_argument("--seconds", type=int, default=1805)
    parser.add_argument("--saves", type=int, default=6)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    require(re.fullmatch("[ABCDE]+",args.order) and 12<=args.seconds<=7200 and 1<=args.saves<=20,
            "Invalid trial parameters")
    base = args.baseline.read_bytes()
    candidate = portable_obs.SOURCE.read_bytes()
    require(digest(base)==RELEASE and b"ReplayRoute 3.7.1" in candidate, "Unexpected build")
    if "E" in args.order:
        from fpsdual import loopback
        require(loopback.FPSDUAL.is_file(), "E requires the independent FPSDual.lua at the project root")
    require(shutil.which("ffmpeg") and shutil.which("ffprobe"), "FFmpeg and FFprobe are required")
    with tempfile.TemporaryDirectory(prefix="rr-motion-") as tmp, args.output.open("x",encoding="utf-8") as output:
        movie = Path(tmp) / "motion.mp4"
        pattern(movie)
        reference = digest(movie.read_bytes())
        for i,arm in enumerate(args.order,1):
            if args.output.with_suffix(".stop").exists():
                print("Stopped between sessions by request.", flush=True)
                return
            require(portable_obs.SOURCE.read_bytes()==candidate, "Candidate changed during measurement")
            source = base if arm=="B" else candidate
            print(time.strftime("%H:%M:%S"), "start",i,arm,flush=True)
            result = dict(index=i, arm=arm, sha256=digest(source) if arm!="A" else None, pattern=reference,
                          buffer_seconds=120, buffer_mib=4096, requested_seconds=args.seconds,
                          start=time.strftime("%Y-%m-%dT%H:%M:%S%z"))
            try:
                result.update(trial(movie,arm,source,args.seconds,args.saves))
            except Exception as exc:
                print(json.dumps(dict(**result,error=type(exc).__name__)),file=output,flush=True)
                raise
            print(json.dumps(result),file=output,flush=True)
            print(time.strftime("%H:%M:%S"),arm,"FPS",result["obs_fps"],"skipped",result["skipped"],
                  "lagged",result["lagged"],"clips",len(result["clips"]),flush=True)
            if (arm=="D" and result["remaining_gaps"]) or (arm=="E" and not result["stream"]["cadence_ok"]):
                print("Review timing or stream cadence in the saved measurements.",flush=True)


if __name__=="__main__":
    main()
