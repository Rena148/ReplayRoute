"""Opt-in OBS 33 Windows smoke test with a synthetic scene and disposable profile."""
from pathlib import Path
import ctypes
from ctypes import wintypes
import json
import os
import shutil
import subprocess
import tempfile
import time


OBS = Path(os.getenv("OBS_BIN", r"C:\Program Files\obs-studio\bin\64bit")).resolve().parents[1]
SOURCE = Path(__file__).resolve().parents[1] / 'obs_replay_organizer.lua'
# Run after OBS has initialized the Replay Buffer. Use the same callback as
# the category hotkey and check that creating the properties has no errors.
PROBE = """
local function request_sample()
    obs.timer_remove(request_sample)
    local props=script_properties()
    obs.obs_properties_destroy(props)
    assert(rr.hotkeys.rr_key_1 and rr.hotkeys.rr_key_4)
    rr.hotkeys.rr_key_4.callback(true)
    rr.hotkeys.rr_key_1.callback(true)
end
local function stop_sample()
    obs.timer_remove(stop_sample)
    if obs.obs_frontend_replay_buffer_active() then obs.obs_frontend_replay_buffer_stop() end
end
obs.timer_add(request_sample,6500)
obs.timer_add(stop_sample,10500)
"""


def prepare(folder):
    # OBS verifies all its core modules at startup. The scene below has only
    # a color source, with no audio inputs, outputs or monitor captures.
    for name in ('bin', 'data', 'core'):
        shutil.copytree(OBS / name, folder / name, ignore=shutil.ignore_patterns('*.pdb'))
    (folder / 'portable_mode.txt').touch()
    config = folder / "config/obs-studio"
    profile = config / "basic/profiles/ReplayTest"
    scenes = config / "basic/scenes"
    profile.mkdir(parents=True)
    scenes.mkdir(parents=True)
    clips = folder / "clips"
    clips.mkdir()
    script = folder / SOURCE.name
    script.write_text(SOURCE.read_text(encoding='utf-8') + PROBE, encoding='utf-8')
    scene = dict(name='ReplayTest', current_scene='Test', current_program_scene='Test',
                 sources=[dict(name='Color', id='color_source', versioned_id='color_source_v3',
                               settings=dict(color=4286023830, width=640, height=360)),
                          dict(name='Test', id='scene', settings=dict(items=[dict(name='Color', visible=True)]))],
                 modules={'scripts-tool': [dict(path=script.as_posix(),
                    settings=dict(rr_layout='{game}/{category}', rr_template='{game} - {number}',
                                  rr_manifests=False, auto_start_replay_buffer=True, show_options=True))]})
    (scenes / 'ReplayTest.json').write_text(json.dumps(scene), encoding='utf-8')
    settings = ('[General]\nFirstRun=false\nEnableAutoUpdates=false\n'
                'LastVersion=553648899\n[Basic]\nProfile=ReplayTest\nProfileDir=ReplayTest\n'
                'SceneCollection=ReplayTest\nSceneCollectionFile=ReplayTest\n'
                '[BasicWindow]\nShowWhatsNew=false\nWarnBeforeStartingStream=false\n')
    for filename in ('global.ini', 'user.ini'):
        (config / filename).write_text(settings, encoding='utf-8')
    (profile / 'basic.ini').write_text(f"""[General]
Name=ReplayTest
[Video]
BaseCX=640
BaseCY=360
OutputCX=640
OutputCY=360
FPSCommon=30
[Output]
Mode=Simple
[SimpleOutput]
FilePath={clips.as_posix()}
RecFormat2=mkv
RecRB=true
RecRBTime=3
RecRBSize=32
RecEncoder=x264
StreamEncoder=x264
RecQuality=Small
[AdvOut]
RecFilePath={clips.as_posix()}
RecRB=true
RecRBTime=3
""", encoding='utf-8')
    return config, clips


def close_test_process(process):
    user = ctypes.windll.user32
    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def close(window, _):
        pid = wintypes.DWORD()
        user.GetWindowThreadProcessId(wintypes.HWND(window), ctypes.byref(pid))
        if pid.value == process.pid:
            title = ctypes.create_unicode_buffer(256)
            user.GetWindowTextW(wintypes.HWND(window), title, 256)
            if title.value.startswith('OBS '):
                user.PostMessageW(wintypes.HWND(window), 16, 0, 0)
        return True
    if process.poll() is None:
        user.EnumWindows(close, 0)
        try:
            process.wait(7)
        except subprocess.TimeoutExpired:
            process.terminate()
            process.wait()


def main():
    with tempfile.TemporaryDirectory(prefix='replayroute-portable-') as temp:
        folder = Path(temp)
        config, clips = prepare(folder)
        bin_dir = folder / 'bin/64bit'
        startup = subprocess.STARTUPINFO()
        startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = 0
        process = subprocess.Popen([str(bin_dir / 'obs64.exe'), '--portable', '--multi',
            '--only-bundled-plugins', '--disable-updater', '--disable-missing-files-check',
            '--profile', 'ReplayTest', '--collection', 'ReplayTest', '--minimize-to-tray'],
            cwd=bin_dir, startupinfo=startup)
        try:
            for _ in range(50):
                if process.poll() is not None:
                    break
                time.sleep(.5)
                if any(clips.rglob('Unclassified - *.mkv')):
                    time.sleep(5)
                    break
        finally:
            close_test_process(process)
        log = '\n'.join(p.read_text('utf-8-sig', errors='replace') for p in (config / 'logs').glob('*.txt'))
        try:
            state = json.loads((folder / 'obs_organizer_state.json').read_text('utf-8-sig'))
            row, = state['queue']
            file = clips / 'Unclassified' / 'Highlights' / 'Unclassified - 001.mkv'
            assert Path(row['src']) == file and row['phase'] == 'unclassified', row
            assert file.stat().st_size > 500 and file.read_bytes()[:4] == b'\x1aE\xdf\xa3'
            assert 'Failed to call' not in log and 'Failed to load script' not in log
            assert process.returncode == 0, process.returncode
            print('PASS: live OBS replay, native hotkey callback, generated MKV, journaling and shutdown')
        except Exception:
            print(log[-3300:])
            raise


if __name__ == '__main__':
    main()
