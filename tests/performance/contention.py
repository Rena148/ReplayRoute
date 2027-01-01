"""Opt-in, short NVENC contention experiment. No capture devices or streaming.

Keep the measured OBS profile identical. Extra portable instances encode
synthetic material into temporary replay buffers. Their shutdown can take
longer than requested when the GPU is heavily loaded. Check the GPU trace.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import re
import tempfile
import time

import compare
from compare import benchmark_obs, digest, portable_obs, require


LOAD = """
local obs=obslua
local function done()
    obs.timer_remove(done)
    assert(not obs.obs_frontend_replay_buffer_active())
    obs.script_log(obs.LOG_INFO,'RRBENCH DONE')
end
local function event(e)
    if e==obs.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STOPPED then
        obs.timer_add(done,@DELAY@)
    end
end
local function finish()
    obs.timer_remove(finish)
    assert(obs.obs_frontend_replay_buffer_active())
    obs.obs_frontend_replay_buffer_stop()
end
local function start()
    obs.timer_remove(start)
    assert(obs.obs_frontend_get_current_profile()=='ReplayTest')
    obs.obs_frontend_replay_buffer_start()
    obs.timer_add(finish,@LOAD_MS@)
end
function script_load()
    obs.obs_frontend_add_event_callback(event)
    obs.timer_add(start,9500)
end
"""


def check_load(samples, extra):
    """Keep a failed load or an unexpected extra encoder out of the comparison."""
    counts = [sample["nvenc_sessions"] for sample in samples]
    require(counts and None not in counts, "NVENC session telemetry unavailable")
    require(max(counts) == extra + 1, "NVENC session count did not match the experiment")


def trial(movie, arm, script, extra, load_seconds, result):
    with tempfile.TemporaryDirectory(prefix="rr-pressure-") as tmp:
        loads = []
        for number in range(extra):
            folder = Path(tmp)/str(number)
            config, _, _, _ = compare.prepare(folder, movie, "A", None, 30, 1)
            code = LOAD.replace("@DELAY@", str(1000 + number * 3000))
            code = code.replace("@LOAD_MS@", str(load_seconds * 1000))
            (folder / "rrbench.lua").write_text(code, encoding="utf-8")
            loads.append((folder, config))
        with ThreadPoolExecutor(max_workers=max(1, extra)) as pool:
            tasks = [pool.submit(benchmark_obs.launch, folder, config, 30) for folder, config in loads]
            result.update(compare.trial(movie, arm, script, 30, 1))
            for task in tasks:
                task.result()
        for _, config in loads:
            text = "\n".join(p.read_text("utf-8-sig",errors="replace")
                             for p in (config/"logs").glob("*.txt"))
            require("[obs-nvenc: 'advanced_video_recording'] settings:" in text and
                    "Replay Buffer Stop" in text and "ReplayRoute " not in text,
                    "Auxiliary encoder did not run as expected")
        result["auxiliary_checks"] = len(loads)
        check_load(result["gpu_trace"], extra)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--order", default="ACCA", help="A OBS only, C default 3.7.1")
    parser.add_argument("--extra", required=True, type=int, choices=[0,1,2],
                        help="independent 1080p120 synthetic encoders")
    parser.add_argument("--load-seconds", type=int, choices=range(1, 16), default=7,
                        help="seconds until requesting auxiliary buffer shutdown")
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    require(re.fullmatch("[AC]{1,8}", args.order), "Expected one to eight A/C runs")
    script = portable_obs.SOURCE.read_bytes()
    require(b"ReplayRoute 3.7.1" in script, "Unexpected build")
    with tempfile.TemporaryDirectory(prefix="rr-pattern-") as tmp, args.output.open("x", encoding="utf-8") as out:
        movie = Path(tmp)/"motion.mp4"
        compare.pattern(movie)
        pattern = digest(movie.read_bytes())
        for index, arm in enumerate(args.order,1):
            gpu = compare.Gpu()
            try:
                status = gpu.sample()
                require(status and status["nvenc_sessions"] is not None, "NVENC session telemetry unavailable")
                require(status["nvenc_sessions"] == 0, "Another NVENC encoder is already active")
            finally:
                gpu.close()
            require(portable_obs.SOURCE.read_bytes()==script, "Lua changed during trials")
            print(time.strftime("%H:%M:%S"),"start",index,arm,"extra",args.extra,flush=True)
            result = dict(index=index, arm=arm, sha256=digest(script) if arm!="A" else None,
                          load_seconds=args.load_seconds if args.extra else 0,
                          pattern=pattern, extra=args.extra, start=time.strftime("%Y-%m-%dT%H:%M:%S%z"))
            try:
                trial(movie, arm, script, args.extra, args.load_seconds, result)
                print(arm,result["from_start_to_request"],result["from_start_to_stop"],
                      "motion",result["clips"][0]["distinct_sample"],flush=True)
            except Exception as exc:
                result["error"] = type(exc).__name__
                raise
            finally:
                print(json.dumps(result),file=out,flush=True)


if __name__=="__main__":
    main()
