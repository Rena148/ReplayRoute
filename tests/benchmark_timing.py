"""Compare OBS alone, routing, timing repair and the previous test's extra copy.

Opt in on Windows with OBS 33, NVENC and Python 64-bit. Each letter starts a
fresh portable OBS with the same synthetic 1080p120 scene and two audio tracks.
Use --rounds 4 for a balanced block. Only anonymized measurements are retained.
With --baseline PATH, run B/C/D in pairs (old first in odd rounds, current
first in even rounds), plus a single OBS-only control A per round. Both
scripts must support the final-frame correction and the same test hooks.
Use --arms C --saves 24 for longer runs with the correction active.
"""
import argparse
import contextlib
import ctypes
import hashlib
import io
import json
from pathlib import Path
import re
import statistics
import tempfile

import benchmark_obs
import portable_obs
import portable_timing
import verify_replay_av as av


ORDERS = ("ABDC", "BCAD", "CDBA", "DACB")
NAMES = dict(A="OBS", B="ReplayRoute", C="ReplayRoute+fix", D="ReplayRoute+fix+test_copy")


def schedule(rounds, paired):
    for index in range(rounds):
        pair = ("current", "baseline") if index % 2 else ("baseline", "current")
        versions = pair if paired else ("current",)
        for arm in ORDERS[index % len(ORDERS)]:
            for variant in (("control",) if arm == "A" else versions):
                yield index + 1, arm, variant


# Count at the same boundaries in every arm. Keep the high-frequency trace
# in memory until the encoder has stopped. Counters are cumulative, not rates.
MONITOR = benchmark_obs.PROBE_BASE + r"""
local write_report,buffered=report,{}
if @BUFFER@ then
    -- sample() runs on the graphics thread too. Do not write to OBS's
    -- log while timing a clip, even for the once-a-second counters.
    report=function(line) buffered[#buffered+1]=line end
end
ffi.cdef[[uint32_t video_output_get_total_frames(void*);]]
local trace,prev,lag,started,request,received={},0,0,nil,nil,0
local function mark(tag)
    local v=lib.obs_get_video()
    local n,r=lib.video_output_get_skipped_frames(v),obs.obs_get_lagged_frames()
    if tag or prev~=n or lag~=r then
        trace[#trace+1]=string.format('T %s %.3f %d %d %d %d',tag or 'edge',
            (ns()-started)/1e6,n,lib.video_output_get_total_frames(v),r,obs.obs_get_total_frames())
        prev,lag=n,r
    end
end
local function tick() mark(nil) end
local function stop()
    obs.timer_remove(stop)
    obs.timer_remove(sample)
    mark('stop')
    sample()
    obs.obs_frontend_replay_buffer_stop()
end
local function save()
    obs.timer_remove(save)
    assert(obs.obs_frontend_replay_buffer_active() and not request)
    mark('request')
    request=ns()
    obs.obs_frontend_replay_buffer_save()
    if received < @LAST@ then obs.timer_add(save,1117+(received%6)*11)
    else obs.timer_add(stop,2000) end
end
local function done()
    obs.timer_remove(done)
    obs.timer_remove(tick)
    mark('end')
    for _,line in ipairs(trace) do report(line) end
    for _,line in ipairs(buffered) do write_report(line) end
    write_report('DONE')
end
local function event(e)
    if e==obs.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STARTED then
        mark('active')
        sample()
        obs.timer_add(sample,1000)
        obs.timer_add(tick,25)
    elseif e==obs.OBS_FRONTEND_EVENT_REPLAY_BUFFER_SAVED then
        received=received+1
        mark('saved')
        trace[#trace+1]=string.format('V %.3f',(ns()-request)/1e6)
        request=nil
    elseif e==obs.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STOPPED then
        mark('stopped')
        obs.timer_add(done,300)
    end
end
local function start()
    obs.timer_remove(start)
    assert(obs.obs_frontend_get_current_profile()=='ReplayTest')
    report('OBS '..obs.obs_get_version_string())
    started=ns()
    mark('start')
    obs.obs_frontend_replay_buffer_start()
end
function script_load()
    obs.obs_frontend_add_event_callback(event)
    obs.timer_add(start,1000)
    obs.timer_add(save,5500)
end
"""

# This suffix is appended exclusively to the disposable B/C/D copies.
WRAP = r"""
do
    ffi.cdef[[BOOL CopyFileW(LPCWSTR,LPCWSTR,BOOL);]]
    local raw,check,index=enqueue,rr.correct_tail,0
    local logs={}
    local ns=obs.os_gettime_ns
    enqueue=function(path,...)
        index=index+1
        if @COPY@ then
            local t=ns()
            assert(kernel32.CopyFileW(to_wide(path),to_wide(script_path()..'before'..index..'.mp4'),1)~=0)
            logs[#logs+1]=string.format('RRBENCH COPY %.3f',(ns()-t)/1e6)
        end
        return raw(path,...)
    end
    local function measured(t,...)
        local result=...
        logs[#logs+1]=string.format('RRBENCH FIX %.3f %s %.6f',
            (ns()-t)/1e6,tostring(result),t/1e9)
        return ...
    end
    rr.correct_tail=function(...)
        local t=ns()
        return measured(t,check(...))
    end
    local handle=on_event
    on_event=function(e)
        handle(e)
        if e==obs.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STOPPED then
            for _,line in ipairs(logs) do obs.script_log(obs.LOG_INFO,line) end
        end
    end
end
"""


# Optional second pass. Buffer nested durations until OBS stops so writing
# the trace cannot block the queue. The queue includes the inner timings.
TRACE_ROUTING = r"""
do
    local times,ns={},obs.os_gettime_ns
    local function thread()
        if not obs.obs_in_task_thread then return 'unknown' end
        if obs.obs_in_task_thread(obs.OBS_TASK_GRAPHICS) then return 'video' end
        if obs.obs_in_task_thread(obs.OBS_TASK_UI) then return 'ui' end
        return 'other'
    end
    local function finish(label,t,...)
        times[#times+1]={label,t,ns()-t,thread()}
        return ...
    end
    local function timed(label,fn)
        return function(...)
            local t=ns()
            return finish(label,t,fn(...))
        end
    end
    enqueue=timed('enqueue',enqueue)
    process_queue=timed('queue',process_queue)
    destination=timed('destination',destination)
    persist=timed('persist',persist)
    journal=timed('journal',journal)
    note=timed('note',note)
    complete=timed('complete',complete)
    local original=on_event
    on_event=function(e)
        original(e)
        if e==obs.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STOPPED then
            local batch={}
            for i,v in ipairs(times) do
                batch[#batch+1]=string.format('%s,%.6f,%.3f,%s',v[1],v[2]/1e9,v[3]/1e6,v[4])
                if #batch==7 or i==#times then
                    obs.script_log(obs.LOG_INFO,'RRBENCH OP '..table.concat(batch,' '))
                    batch={}
                end
            end
        end
    end
end
"""


# Controlled, opt-in delay in the final receipt, only in the disposable
# script. Use identical delays in both versions, never pool with normal runs.
DELAY = r"""
do
    ffi.cdef[[void Sleep(uint32_t);]]
    local save=persist
    persist=function(...)
        local item=queue[#queue]
        if item and item.phase=='unclassified' then kernel32.Sleep(@DELAY@) end
        return save(...)
    end
end
"""


def prepare(folder, arm, detailed, source, saves, delay=0, live_samples=False):
    wrapper = WRAP.replace("@COPY@", str(arm == "D").lower())
    config, clips = portable_timing.prepare(folder, True, False, "")
    probe = folder / "rrbench.lua"
    probe.write_text(MONITOR.replace("@LAST@", str(saves - 1)).replace("@BUFFER@", str(not live_samples).lower()),
                     encoding="utf-8")
    scripts = [dict(path=probe.as_posix(), settings={})]
    if arm != "A":
        # Preserve the exact original bytes, including CRLF and BOM. Only
        # the private copy gets instrumented, always at the same file name.
        script = folder / portable_obs.SOURCE.name
        stall = DELAY.replace("@DELAY@", str(delay)) if delay else ""
        suffix = wrapper + stall + (TRACE_ROUTING if detailed else "")
        instrumented = source + suffix.encode("utf-8")
        script.write_bytes(instrumented)
        av.require(script.read_bytes() == instrumented, "Script staging failed")
        scripts.append(dict(path=script.as_posix(),
                            settings=dict(auto_start_replay_buffer=False, rr_manifests=False,
                                          rr_fix_tail=arm in "CD", game_rules_v2="")))
    path = config / "basic/scenes/ReplayTest.json"
    scene = json.loads(path.read_text(encoding="utf-8"))
    scene["modules"]["scripts-tool"] = scripts
    path.write_text(json.dumps(scene), encoding="utf-8")
    return config, clips


def inspect_clips(folder, clips, arm, libs, saves):
    files = list(clips.rglob("*.mp4"))
    av.require(len(files) == saves, f"Expected {saves} MP4s")
    state = folder / "obs_organizer_state.json"
    if arm == "A":
        av.require(not state.exists(), "Unexpected routing in arm A")
    else:
        queue = json.loads(state.read_text(encoding="utf-8-sig"))["queue"]
        routed = [Path(row["src"]) for row in queue if row["phase"] == "unclassified"]
        av.require(len(routed) == saves and set(routed) == set(files), "Routing failed")
        files = routed
    gaps, verified, anomalies = [], 0, []
    for index, path in enumerate(files, 1):
        tracks, packets = av.demux(path, *libs)
        video, = [i for i, track in enumerate(tracks) if track.kind == 0]
        audio = [i for i, track in enumerate(tracks) if track.kind == 1]
        av.require(len(audio) == 2 and all(len({p[4] for p in packets[i]}) > 1 for i in audio),
                   "Expected two populated audio tracks")
        pts = sorted(p[0] for p in packets[video])
        period, remainder = divmod(tracks[video].den, 120 * tracks[video].num)
        av.require(not remainder and len(pts) > 240 and
                   all(b-a == period for a, b in zip(pts, pts[1:-1])), "Unexpected frame cadence")
        gaps.append((pts[-1] - pts[-2]) / period)
        if gaps[-1] != 1 and arm in "CD":
            anomalies.append(dict(clip=index, frames=len(pts), last_intervals=gaps[-1],
                                  last_is_key=any(p[0]==pts[-1] and p[3]&1 for p in packets[video]),
                                  tail_pts=[(p[0]-pts[-1])/period for p in packets[video][-6:]]))
        if arm == "D":
            before = folder / f"before{index}.mp4"
            if before.read_bytes() != path.read_bytes():
                with contextlib.redirect_stdout(io.StringIO()):
                    av.verify(before, path)
                verified += 1
    return dict(clips=len(files), last_intervals=gaps, verified_edits=verified, anomalies=anomalies)


def analyze(records, log, arm, detailed, saves):
    def lines(tag):
        return [fields for kind, *fields in records if kind == tag]

    rows = [list(map(float, row)) for row in lines("S")]
    trace = [dict(event=e, ms=float(ms), skipped=int(s), total=int(n), lagged=int(l), rendered=int(r))
             for e, ms, s, n, l, r in lines("T")]
    latencies = [float(t) for t, in lines("V")]
    copies = [float(t) for t, in lines("COPY")]
    checks = [dict(ms=float(t), result=result, from_active_ms=round(1000*(float(start)-rows[0][0]), 3))
              for t, result, start in lines("FIX")]
    operations = [entry.split(",") for batch in lines("OP") for entry in batch]
    timings = [dict(op=op, ms=float(t), from_active_ms=round(1000*(float(start)-rows[0][0]), 3), thread=thread)
               for op, start, t, thread in operations]
    if detailed and arm != "A":
        for op in ("enqueue", "complete"):
            av.require(sum(x["op"] == op for x in timings) == saves, f"Missing {op} timings")
        # Planning, retries and journaling may change the number of calls.
        for names in (("queue",), ("destination",), ("persist", "journal")):
            av.require(any(x["op"] in names for x in timings), f"Missing timings for {names}")
    av.require(len(rows) >= 10 and len(latencies) == saves and len(copies) == (saves if arm == "D" else 0)
               and len(checks) == (saves if arm in "CD" else 0), "Incomplete probe data")
    first = next(t for t in trace if t["event"] == "request")
    stop = next(t for t in trace if t["event"] == "stop")
    end = trace[-1]
    match = re.search(r"skipped frames due to encoding lag:\s*(\d+)/(\d+)", log)
    skipped, total = end["skipped"], end["total"]
    av.require(total > 1200 and stop["total"] > 1200, f"Invalid video counters {stop} {end}")
    params = re.findall(r"^\s*(?:[\d:.]+)?\s*((?:rate_control|cqp|preset|multipass|tuning|profile|"
                        r"b-frames|lookahead|keyint|width|height|fps):[ \t]*[^\r\n]+)", log, re.M | re.I)
    actual = dict(s.lower().split(":", 1) for s in params)
    required = dict(rate_control="cqp", cqp="23", keyint="240", preset="p5", tuning="hq", profile="high",
                    multipass="disabled", width="1920", height="1080", fps="120/1", lookahead="false")
    required["b-frames"] = "2"
    for key, value in required.items():
        av.require(actual.get(key, "").strip().split(" ", 1)[0] == value, f"Unexpected encoder setting {key}")
    return dict(obs=lines("OBS")[0][0], settings=[s.strip() for s in params], skipped=skipped,
                total=total, log_count=bool(match), log_frames=list(map(int, match.groups())) if match else None,
                before=first["skipped"], detailed=detailed, timings=timings,
                saving=stop["skipped"]-first["skipped"], closing=skipped-stop["skipped"],
                active=benchmark_obs.phase(rows), stable=benchmark_obs.phase(rows[2:]),
                saved_ms=latencies, copy_ms=copies, checks=checks, trace=trace)


def trial(arm, libs, detailed, source, saves, delay=0, live_samples=False):
    with tempfile.TemporaryDirectory(prefix="rr-compare-") as temp:
        folder = Path(temp)
        config, clips = prepare(folder, arm, detailed, source, saves, delay, live_samples)
        records = benchmark_obs.launch(folder, config, 14 + (saves - 6) * 1.2)
        log = "\n".join(p.read_text(encoding="utf-8-sig", errors="replace")
                        for p in (config / "logs").glob("*.txt"))
        metrics = analyze(records, log, arm, detailed, saves)
        media = inspect_clips(folder, clips, arm, libs, saves)
        if arm in "CD":
            av.require(all(c["result"] in ("1", "2", "nil") for c in metrics["checks"]),
                       "ReplayRoute could not verify an MP4")
            # Preserve diagnostics from every paired run, including any
            # unsupported tail. Fail the benchmark after flushing both arms.
            for item in media["anomalies"]:
                item["result"] = metrics["checks"][item["clip"] - 1]["result"]
        if arm == "D":
            av.require(media["verified_edits"] == sum(c["result"] != "nil" for c in metrics["checks"]),
                       "Reported timing edits do not match original files")
        if delay and arm != "A":
            av.require(sum(t["op"] == "persist" and t["ms"] >= delay-1 for t in metrics["timings"]) >= saves,
                       "Receipt delay was not observed")
        return dict(arm=arm, name=NAMES[arm], delay_ms=delay, live_samples=live_samples, **metrics, **media)


def summarize(trials):
    """Separate controls from each version, even across alternating rounds."""
    for variant in ("control", "baseline", "current"):
        subset = [r for r in trials if r.get("variant", "current") == variant]
        if subset:
            print(f"\n{variant} {subset[0].get('sha256') if variant != 'control' else ''}".rstrip())
            summarize_arms(subset)
    if any(r.get("variant") == "baseline" for r in trials) and all(r.get("detailed") for r in trials):
        summarize_pairs(trials)


def summarize_pairs(trials):
    """Combine disjoint callbacks per clip and compare matching sessions."""
    print("\nPaired comparison (baseline -> current)")
    for arm in "BCD":
        if not any(r["arm"] == arm for r in trials):
            continue
        versions = {}
        for variant in ("baseline", "current"):
            runs = [r for r in trials if r["variant"] == variant and r["arm"] == arm]
            clips, writes, sessions = [], 0, {}
            for r in runs:
                enqueue = [t["ms"] for t in r["timings"] if t["op"] == "enqueue"]
                queue = [t["ms"] for t in r["timings"] if t["op"] == "queue"]
                av.require(len(enqueue) == len(queue) == r["clips"], "Unexpected delivery count")
                writes += sum(t["op"] in ("persist", "journal") for t in r["timings"])
                # Requests in this workload are spaced so each clip has
                # completed before the next one. Nested timers overlap.
                durations = [a + b for a, b in zip(enqueue, queue)]
                sessions[r["round"]] = statistics.median(durations)
                clips.extend(durations)
            versions[variant] = writes, statistics.median(clips), sessions
        (old_writes, old_ms, old), (new_writes, new_ms, new) = versions.values()
        av.require(old.keys() == new.keys(), "Unpaired sessions")
        faster = sum(new[k] < old[k] for k in new)
        print(f"{arm}: {old_writes} -> {new_writes} state writes, "
              f"median enqueue + queue {old_ms:.3f} -> {new_ms:.3f} ms/clip, "
              f"lower median in {faster}/{len(new)} pairs")


def summarize_arms(trials):
    """Weight the skipped-frame fraction by frames, not by sessions."""
    for arm, name in NAMES.items():
        runs = [r for r in trials if r["arm"] == arm]
        if not runs:
            continue
        skipped = sum(r["skipped"] for r in runs)
        total = sum(r["total"] for r in runs)
        before = sum(r["before"] for r in runs)
        fps = statistics.mean(r["stable"]["obs_fps"] for r in runs)
        gaps = sum(gap != 1 for r in runs for gap in r["last_intervals"])
        print(f"{arm} {name}: {skipped}/{total} ({100 * skipped / total:.3f}%), "
              f"{before} before first request, {fps:.2f} rendered FPS, {gaps} final gaps")
        # Inclusive timings overlap. A queue tick already includes any
        # destination, completion and persistence it calls.
        clips = sum(r["clips"] for r in runs)
        for label in ("enqueue", "queue", "destination", "complete", "persist", "journal", "check/repair"):
            durations = ([p["ms"] for r in runs for p in r["checks"]] if label == "check/repair" else
                         [p["ms"] for r in runs for p in r.get("timings", []) if p["op"] == label])
            if durations:
                print(f"  {label}: {len(durations)} calls, {sum(durations) / clips:.3f} ms/clip, "
                      f"median {statistics.median(durations):.3f} ms, max {max(durations):.3f} ms")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rounds", type=int, default=4)
    parser.add_argument("--arms", default="ABCD", help="subset of ABCD (A alone, B routing, C repair, D copy)")
    parser.add_argument("--saves", type=int, default=6, help="clips per session (minimum 6)")
    parser.add_argument("--baseline", type=Path, help="previous ReplayRoute Lua with timing support")
    parser.add_argument("--trace-routing", action="store_true", help="time individual routing operations")
    parser.add_argument("--delay-ms", type=int, default=0, help="simulate a slow receipt in a separate stress test")
    parser.add_argument("--live-samples", action="store_true", help="log counters each second, as in older trials")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.rounds < 1:
        parser.error("Expected a positive number of rounds")
    if not 0 <= args.delay_ms <= 100 or (args.delay_ms and not args.trace_routing):
        parser.error("Use --trace-routing and a delay between 0 and 100 ms")
    if args.saves < 6 or not args.arms or set(args.arms) - set(NAMES):
        parser.error("Expected at least six saves and one or more letters from ABCD")
    paths = {"current": portable_obs.SOURCE}
    if args.baseline:
        paths["baseline"] = args.baseline
    sources = {variant: path.read_bytes() for variant, path in paths.items()}
    digests = {variant: hashlib.sha256(data).hexdigest() for variant, data in sources.items()}
    if args.baseline and digests["baseline"] == digests["current"]:
        parser.error("The baseline and current scripts are identical")
    libs = av.libraries()
    ctypes.CDLL(str(portable_obs.OBS / "bin/64bit/avutil-60.dll")).av_log_set_level(16)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    trials = []
    with args.output.open("x", encoding="utf-8") as out:
        for number, arm, variant in schedule(args.rounds, bool(args.baseline)):
            if arm not in args.arms:
                continue
            for key, path in paths.items():
                av.require(hashlib.sha256(path.read_bytes()).hexdigest() == digests[key],
                           f"{key} script changed between trials")
            # Legacy unpaired reports identify the entire run by the current
            # hash. A paired control has no Lua and belongs to neither version.
            digest = digests.get(variant) if args.baseline else digests["current"]
            data = dict(round=number, variant=variant, sha256=digest,
                        **trial(arm, libs, args.trace_routing, sources.get(variant), args.saves,
                                args.delay_ms, args.live_samples))
            trials.append(data)
            print(json.dumps(data), file=out, flush=True)
            if data["anomalies"]:
                print("Remaining final gap", data["anomalies"], flush=True)
            print(f"{number} {arm} {variant} {data['skipped']}/{data['total']} "
                  f"before={data['before']} saving={data['saving']} closing={data['closing']} "
                  f"fps={data['stable']['obs_fps']} checks={len(data['checks'])}", flush=True)
    summarize(trials)
    av.require(not any(r["anomalies"] for r in trials), "Remaining final gap. See the recorded clip diagnostics.")


if __name__ == "__main__":
    main()
