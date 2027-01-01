"""Opt-in OBS 33 test: synthetic 120 fps replays with two AAC tracks.

Use --default to check the untouched installation, otherwise the test opts
in to timing correction. Run with --nvenc for the hardware encoder.
Uses a separate, temporary OBS
installation. No screen, microphone, personal clips or streaming service.
"""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile
import time
import wave

import portable_obs


PROBE = r"""
-- Test only: retain the muxer's bytes before ReplayRoute processes each event.
ffi.cdef[[BOOL CopyFileW(LPCWSTR,LPCWSTR,BOOL);]]
local actual_enqueue, received = enqueue, 0
enqueue = function(path,...)
    assert(obs.obs_frontend_get_current_profile() == 'ReplayTest')
    received = received + 1
    assert(kernel32.CopyFileW(to_wide(path), to_wide(script_path()..'before'..received..'.mp4'), 1) ~= 0)
    return actual_enqueue(path,...)
end
local function stop()
    obs.timer_remove(stop)
    obs.obs_frontend_replay_buffer_stop()
end
local function save()
    obs.timer_remove(save)
    assert(obs.obs_frontend_replay_buffer_active())
    obs.obs_frontend_replay_buffer_save()
    if received < SAVE_COUNT - 1 then obs.timer_add(save, 1117 + received * 11)
    else obs.timer_add(stop, 2000) end
end
obs.timer_add(save, FIRST_SAVE_MS)
"""


def prepare(folder, nvenc, long, probe, *, fix_tail=False):
    """Share exactly the same synthetic workload with the performance test."""
    config, clips = portable_obs.prepare(folder, probe)
    # Short non-musical test pulses. Route the media source to both mixes.
    marker = folder / 'marker.wav'
    with wave.open(str(marker), 'wb') as wav:
        wav.setparams((2, 2, 48000, 0, 'NONE', ''))
        wav.writeframes((b'\x00\x20\x00\xe0' * 240 + bytes(47760 * 4)) * 24)
    scene_path = config / 'basic/scenes/ReplayTest.json'
    scene = json.loads(scene_path.read_text(encoding='utf-8'))
    if fix_tail:
        scene['modules']['scripts-tool'][0]['settings']['rr_fix_tail'] = True
    scene['sources'].insert(0, dict(name='Pulses', id='ffmpeg_source', mixers=3,
        settings=dict(is_local_file=True, local_file=marker.as_posix(), looping=True)))
    scene['sources'][-1]['settings']['items'].append(dict(name='Pulses', visible=True))
    scene_path.write_text(json.dumps(scene), encoding='utf-8')
    profile = config / 'basic/profiles/ReplayTest'
    encoder = 'obs_nvenc_h264_tex' if nvenc else 'obs_x264'
    width, height = (1920, 1080) if nvenc else (640, 360)
    (profile / 'basic.ini').write_text(f"""[General]
Name=ReplayTest
[Video]
BaseCX={width}
BaseCY={height}
OutputCX={width}
OutputCY={height}
FPSType=1
FPSInt=120
[Output]
Mode=Advanced
[AdvOut]
RecType=Standard
Encoder={encoder}
RecEncoder={encoder}
RecFilePath={clips.as_posix()}
RecFormat2=hybrid_mp4
RecTracks=3
RecRB=true
RecRBTime={120 if long else 5}
RecRBSize=64
""", encoding='utf-8')
    options = dict(keyint_sec=2, lookahead=False)
    if nvenc:
        options.update(rate_control='CQP', cqp=23, multipass='disabled')
    else:
        options.update(preset='veryfast', x264opts='bframes=2 b-adapt=0 scenecut=0')
    (profile / 'recordEncoder.json').write_text(json.dumps(options), encoding='utf-8')
    return config, clips


def capture(folder, nvenc, long=False, *, fix_tail=True):
    saves = 3 if long else 6
    delay = 121500 if long else 5500
    probe = PROBE.replace('SAVE_COUNT', str(saves)).replace('FIRST_SAVE_MS', str(delay))
    config, clips = prepare(folder, nvenc, long, probe, fix_tail=fix_tail)
    run_dir = folder / 'bin/64bit'
    startup = subprocess.STARTUPINFO()
    startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    startup.wShowWindow = 0
    proc = subprocess.Popen([str(run_dir / 'obs64.exe'), '--portable', '--multi',
        '--only-bundled-plugins', '--disable-updater', '--disable-missing-files-check',
        '--profile', 'ReplayTest', '--collection', 'ReplayTest', '--minimize-to-tray'],
        cwd=run_dir, startupinfo=startup)

    def logs():
        return '\n'.join(p.read_text('utf-8-sig', errors='replace') for p in (config / 'logs').glob('*.txt'))

    try:
        for _ in range(48 + delay // 500):
            time.sleep(.5)
            if proc.poll() is not None or 'Replay Buffer Stop' in logs():
                break
    finally:
        portable_obs.close_test_process(proc)
    log = logs()
    for line in log.splitlines():
        if any(x in line for x in ('[ReplayRoute]', 'Failed to call', 'Failed to load script',
                                   'Lua:', 'b-frames:', 'Replay Buffer Stop', 'encoding lag')):
            print(line)
    assert proc.returncode == 0 and 'Replay Buffer Stop' in log
    assert 'Failed to call' not in log and 'Failed to load script' not in log
    state = json.loads((folder / 'obs_organizer_state.json').read_text('utf-8-sig'))
    assert len(state['queue']) == saves
    for index, row in enumerate(state['queue'], 1):
        path = Path(row['src'])
        assert path.is_relative_to(clips) and path.is_file()
        assert row['file_id'] == row['signature'] and row['phase'] == 'unclassified'
        yield folder / f'before{index}.mp4', path


if __name__ == '__main__':
    from verify_replay_av import demux, libraries, verify
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--nvenc', action='store_true')
    parser.add_argument('--long', action='store_true', help='test a full 120-second buffer')
    parser.add_argument('--default', action='store_true', help='leave correction unset and verify byte identity')
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix='rr-timing-') as temp:
        changed = untouched = 0
        libs = libraries()
        for before, after in capture(Path(temp), args.nvenc, args.long, fix_tail=not args.default):
            tracks, packets = demux(before, *libs)
            video, = [i for i, track in enumerate(tracks) if track.kind == 0]
            audio = [i for i, track in enumerate(tracks) if track.kind == 1]
            assert len(audio) == 2 and all(len({p[4] for p in packets[i]}) > 1 for i in audio)
            timestamps = sorted(packet[0] for packet in packets[video])
            period, remainder = divmod(tracks[video].den, 120 * tracks[video].num)
            assert not remainder and len(timestamps) > (117*120 if args.long else 240)
            assert all(b - a == period for a, b in zip(timestamps, timestamps[1:-1]))
            assert sum(bool(packet[3] & 1) for packet in packets[video]) >= 2
            gap = timestamps[-1] - timestamps[-2]
            if args.default or gap == period:
                assert before.read_bytes() == after.read_bytes(), 'Expected byte-identical replay'
                untouched += 1
            else:
                assert gap in (2 * period, 3 * period)
                verify(before, after)
                changed += 1
        if not args.default:
            assert changed, 'No final gap observed. Repeat with --nvenc on a supported GPU.'
        print(f'PASS: {changed} corrected, {untouched} byte-identical')
