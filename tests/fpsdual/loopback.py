"""Add a 60 FPS loopback stream to a disposable 120 FPS ReplayTest session.

Use local_stream() *after* building the temporary profile and scene, before
launching portable OBS. No service account, external server, or media file is
used for streaming. Only the temporary copy of FPSDual gets the test hooks.
"""
import configparser
import contextlib
import ctypes as c
import hashlib
import json
import os
from pathlib import Path
import re
import socket
import threading


FPSDUAL = Path(__file__).resolve().parents[2] / "FPSDual.lua"

# Check both the selected profile and the actual service immediately before
# asking OBS to start. Refuse to stream if either was changed during startup.
PROBE = r"""
local concurrent_saves = 0
local function begin_local()
    obs.timer_remove(begin_local)
    assert(obs.obs_frontend_get_current_profile() == "ReplayTest")
    assert(obs.obs_frontend_replay_buffer_active() and not obs.obs_frontend_streaming_active())
    local service = assert(obs.obs_frontend_get_streaming_service())
    local data = assert(obs.obs_service_get_settings(service))
    local server = obs.obs_data_get_string(data, "server")
    local key = obs.obs_data_get_string(data, "key")
    obs.obs_data_release(data)
    assert(server == "@LOCAL@" and key == "synthetic" and owned, "invalid local service or FPS divisor")
    obs.obs_frontend_streaming_start()
end
local function inspect_local(e)
    if e == obs.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STARTED then
        obs.timer_add(begin_local, 500)
    elseif e == obs.OBS_FRONTEND_EVENT_REPLAY_BUFFER_SAVED then
        assert(obs.obs_frontend_streaming_active() and obs.obs_frontend_replay_buffer_active() and owned)
        concurrent_saves = concurrent_saves + 1
    elseif e == obs.OBS_FRONTEND_EVENT_REPLAY_BUFFER_STOPPED then
        assert(obs.obs_frontend_streaming_active(), "local stream ended before buffer")
        obs.obs_frontend_streaming_stop()
        obs.script_log(obs.LOG_INFO, "RRLOCAL simultaneous_saves=" .. concurrent_saves)
    end
end
obs.obs_frontend_add_event_callback(inspect_local)
"""


class FlvCounter:
    """Read across AVIO packet boundaries and retain at most one partial tag."""

    def __init__(self):
        self.buffer = bytearray()
        self.header = False
        self.first = self.last = None
        self.frames = self.audio = self.irregular = self.maximum = 0

    def feed(self, data):
        buf = self.buffer
        buf.extend(data)
        if not self.header:
            if len(buf) < 13:
                return
            if buf[:4] != b"FLV\x01" or int.from_bytes(buf[5:9], "big") != 9:
                raise ValueError("Expected an FLV header from the RTMP listener")
            del buf[:13]
            self.header = True
        while len(buf) >= 11:
            length = int.from_bytes(buf[1:4], "big")
            if len(buf) < length + 15:
                break
            if buf[0] == 9 and length > 5 and buf[11] & 15 == 7 and buf[12] == 1:
                stamp = int.from_bytes(buf[4:7], "big") + (buf[7] << 24)
                if self.frames == 0:
                    self.first = stamp
                else:
                    delta = stamp - self.last
                    self.irregular += delta not in (16, 17)
                    self.maximum = max(self.maximum, delta)
                self.last = stamp
                self.frames += 1
            elif buf[0] == 8 and length > 2 and buf[11] >> 4 == 10 and buf[12] == 1:
                self.audio += 1
            del buf[:length + 15]

    def metrics(self):
        if self.frames < 120 or not self.audio or self.last <= self.first:
            raise ValueError(f"Insufficient RTMP data ({self.frames} AVC frames, {self.audio} AAC packets)")
        seconds = (self.last - self.first) / 1000
        fps = (self.frames - 1) / seconds
        return dict(frames=self.frames, fps=round(fps, 3), seconds=seconds, audio_packets=self.audio,
                    interval_anomalies=self.irregular, max_interval_ms=self.maximum,
                    trailing_bytes=len(self.buffer),
                    cadence_ok=abs(fps - 60) < .2 and not self.irregular and not self.buffer)


class Listener:
    def __init__(self, config, server, digest):
        self.config, self.server, self.digest = config, server, digest
        self.count = FlvCounter()
        self.error = None
        self.thread = threading.Thread(target=self.receive, daemon=True)

    def receive(self):
        # avio_open2 in listen mode converts the RTMP stream to FLV. The
        # listen and read timeouts are in seconds and microseconds respectively.
        try:
            # Use the installed libraries. An open DLL in the temporary copy
            # would keep Windows from removing the portable OBS folder.
            binary = Path(os.getenv("OBS_BIN", r"C:\Program Files\obs-studio\bin\64bit")).resolve()
            with os.add_dll_directory(str(binary)):
                fmt = c.CDLL(str(binary / "avformat-62.dll"))
                av = c.CDLL(str(binary / "avutil-60.dll"))
            pointer, string = c.c_void_p, c.c_char_p
            fmt.avio_open2.argtypes = [c.POINTER(pointer), string, c.c_int, pointer, c.POINTER(pointer)]
            fmt.avio_read_partial.argtypes = [pointer, pointer, c.c_int]
            fmt.avio_closep.argtypes = [c.POINTER(pointer)]
            av.av_dict_set.argtypes = [c.POINTER(pointer), string, string, c.c_int]
            av.av_dict_free.argtypes = [c.POINTER(pointer)]
            av.av_dict_free.restype = None
            handle, opts = pointer(), pointer()
            try:
                for key, value in ((b"listen", b"1"), (b"timeout", b"12"), (b"rw_timeout", b"10000000")):
                    if av.av_dict_set(c.byref(opts), key, value, 0) < 0:
                        raise RuntimeError("Failed to set RTMP options")
                endpoint = (self.server + "/synthetic").encode("ascii")
                status = fmt.avio_open2(c.byref(handle), endpoint, 1, None, c.byref(opts))
                if status < 0:
                    raise RuntimeError(f"RTMP listener failed ({status})")
                block = c.create_string_buffer(65536)
                while True:
                    size = fmt.avio_read_partial(handle, block, len(block))
                    if size <= 0:
                        break
                    self.count.feed(block[:size])
            finally:
                av.av_dict_free(c.byref(opts))
                if handle:
                    fmt.avio_closep(c.byref(handle))
        except Exception as exc:
            self.error = exc

    def summary(self):
        if self.thread.is_alive():
            raise RuntimeError("RTMP receiver still active after shutdown")
        if self.error is not None:
            raise RuntimeError("Local RTMP receiver failed") from self.error
        log = "\n".join(p.read_text(encoding="utf-8-sig", errors="replace")
                        for p in (self.config / "logs").glob("*.txt"))
        counts = re.findall(r"RRLOCAL simultaneous_saves=(\d+)", log)
        if (len(counts) != 1 or not int(counts[0]) or log.count("==== Streaming Start") != 1
                or log.count("==== Streaming Stop") != 1 or "Failed to call" in log):
            raise RuntimeError("Expected one uninterrupted local stream with simultaneous saves")
        return dict(**self.count.metrics(), replay_saves=int(counts[0]), fpsdual_sha256=self.digest)


@contextlib.contextmanager
def local_stream(folder, config):
    """Inject FPSDual in a fresh profile. Inspect stream.summary() after exit."""
    folder, config = folder.resolve(), config.resolve()
    if not (folder / "portable_mode.txt").is_file() or config != folder / "config/obs-studio":
        raise ValueError("Expected a disposable portable OBS installation")
    profile = config / "basic/profiles/ReplayTest"
    scene_path = config / "basic/scenes/ReplayTest.json"
    scene = json.loads(scene_path.read_text(encoding="utf-8-sig"))
    ini = configparser.ConfigParser(interpolation=None)
    ini.optionxform = str
    ini.read(profile / "basic.ini", encoding="utf-8-sig")
    if (scene.get("name") != "ReplayTest" or ini["General"]["Name"] != "ReplayTest"
            or ini["Video"].getint("FPSInt") != 120 or ini["Output"]["Mode"] != "Advanced"
            or ini["AdvOut"]["RecEncoder"] not in ("obs_nvenc_h264_tex", "obs_x264")
            or (profile / "service.json").exists()):
        raise ValueError("Expected a new ReplayTest 120 FPS profile with an independent H.264 encoder")
    if "Stream1" not in ini:
        ini.add_section("Stream1")
    ini["Stream1"]["EnableMultitrackVideo"] = "false"
    ini["AdvOut"]["ApplyServiceSettings"] = "false"
    ini["AdvOut"]["Encoder"] = ini["AdvOut"]["RecEncoder"]
    with (profile / "basic.ini").open("w", encoding="utf-8") as stream:
        ini.write(stream, space_around_delimiters=False)
    with socket.socket() as reservation:
        reservation.bind(("127.0.0.1", 0))
        server = f"rtmp://127.0.0.1:{reservation.getsockname()[1]}/check"
    service = dict(type="rtmp_custom", settings=dict(server=server, key="synthetic", use_auth=False))
    (profile / "service.json").write_text(json.dumps(service), encoding="utf-8")
    encoder = dict(rate_control="CBR", bitrate=6000, keyint_sec=2, lookahead=False, multipass="qres")
    if ini["AdvOut"]["Encoder"] == "obs_x264":
        encoder["preset"] = "ultrafast"
    (profile / "streamEncoder.json").write_text(json.dumps(encoder), encoding="utf-8")
    script = folder / "FPSDual.lua"
    source = FPSDUAL.read_bytes()
    script.write_bytes(source + PROBE.replace("@LOCAL@", server).encode("utf-8"))
    scene["modules"]["scripts-tool"].append(dict(path=script.as_posix(), settings=dict(profile="ReplayTest")))
    scene_path.write_text(json.dumps(scene), encoding="utf-8")
    receiver = Listener(config, server, hashlib.sha256(source).hexdigest())
    receiver.thread.start()
    try:
        yield receiver
    finally:
        receiver.thread.join(timeout=14)
