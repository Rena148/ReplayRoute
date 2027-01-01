"""Opt-in OBS 32/33 Windows smoke test with a synthetic scene and disposable profile."""
from pathlib import Path
import ctypes
from ctypes import wintypes
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time


OBS = Path(os.getenv("OBS_BIN", r"C:\Program Files\obs-studio\bin\64bit")).resolve().parents[1]
SOURCE = Path(__file__).resolve().parents[1] / 'obs_replay_organizer.lua'
# Run after OBS has initialized the Replay Buffer. Use the same callback as
# a normal save and check that creating the properties has no errors.
PROBE = """
local function request_sample()
    obs.timer_remove(request_sample)
    local props=script_properties()
    obs.obs_properties_apply_settings(props,settings_ref)
    local function visible(name)
        return obs.obs_property_visible(obs.obs_properties_get(props,name))
    end
    local function choose(name,choice)
        local field=obs.obs_properties_get(props,name)
        obs.obs_data_set_string(settings_ref,name,choice)
        assert(obs.obs_property_modified(field,settings_ref),name)
        script_update(settings_ref)
    end
    assert(visible('test_detection') and not visible('destination_base_dir'))
    choose('rr_section','settings')
    assert(visible('destination_base_dir') and visible('rr_exclusions') and visible('rr_display'))
    assert(obs.obs_property_list_item_count(obs.obs_properties_get(props,'rr_section'))==3)
    assert(visible('rr_folder_style') and visible('rr_name_style'))
    assert(not obs.obs_properties_get(props,'rr_template') and not obs.obs_properties_get(props,'rr_category_1'))
    choose('rr_folder_style','{game}/{year}-{month}')
    choose('rr_name_style','{game} - {number}')
    assert(rr.layout=='{game}/{year}-{month}' and rr.template=='{game} - {number}')
    choose('rr_section','clips')
    assert(not visible('classify_clip') and not visible('selected_clip'))
    choose('rr_section','home')
    assert(visible('refresh') and not visible('rr_sample'))
    obs.obs_properties_destroy(props)
    assert(test_key_id)
    test_key(true)
    assert(rr.probe~='')
    obs.obs_frontend_replay_buffer_save()
end
local function request_normal()
    obs.timer_remove(request_normal)
    assert(#queue==1 and queue[1].phase=='unclassified' and not rr.probe_exe)
    assert(rr.last_available()==queue[1])
    obs.obs_frontend_replay_buffer_save()
end
local function stop_sample()
    obs.timer_remove(stop_sample)
    if obs.obs_frontend_replay_buffer_active() then obs.obs_frontend_replay_buffer_stop() end
end
obs.timer_add(request_sample,6500)
obs.timer_add(request_normal,10500)
obs.timer_add(stop_sample,14500)
"""


def prepare(folder, probe=None):
    # OBS verifies all its core modules at startup. The scene below has only
    # a color source, with no audio inputs, outputs or monitor captures.
    # OBS 33 moved bundled plugins from obs-plugins to core.
    modules = 'core' if (OBS / 'core').is_dir() else 'obs-plugins'
    last_version = 553648899 if modules == 'core' else 536870916
    for name in ('bin', 'data', modules):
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
    script.write_text(SOURCE.read_text(encoding='utf-8') + (PROBE if probe is None else probe), encoding='utf-8')
    scene = dict(name='ReplayTest', current_scene='Test', current_program_scene='Test',
                 sources=[dict(name='Color', id='color_source', versioned_id='color_source_v3',
                               settings=dict(color=4286023830, width=640, height=360)),
                          dict(name='Test', id='scene', settings=dict(items=[dict(name='Color', visible=True)]))],
                 modules={'scripts-tool': [dict(path=script.as_posix(),
                    settings=dict(rr_manifests=False, auto_start_replay_buffer=True))]})
    (scenes / 'ReplayTest.json').write_text(json.dumps(scene), encoding='utf-8')
    settings = ('[General]\nFirstRun=false\nEnableAutoUpdates=false\n'
                f'LastVersion={last_version}\n[Basic]\nProfile=ReplayTest\nProfileDir=ReplayTest\n'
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


def verify_video(path, probe):
    assert path.stat().st_size > 500
    with path.open('rb') as video:
        assert video.read(4) == b'\x1aE\xdf\xa3'
    if probe:
        result = subprocess.run([probe, '-v', 'error', '-select_streams', 'v:0', '-count_frames',
                                 '-show_entries', 'stream=width,height,nb_read_frames', '-of', 'json',
                                 str(path)], capture_output=True, check=True, timeout=15)
        stream, = json.loads(result.stdout)['streams']
        assert not result.stderr, result.stderr
        assert (stream['width'], stream['height']) == (640, 360), stream
        assert int(stream['nb_read_frames']) > 0, stream
        print(path.name, 'decoded frames:', stream['nb_read_frames'])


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
            for _ in range(70):
                if process.poll() is not None:
                    break
                time.sleep(.5)
                if any(clips.rglob('Unclassified - 002.mkv')):
                    time.sleep(5)
                    break
        finally:
            close_test_process(process)
        log = '\n'.join(p.read_text('utf-8-sig', errors='replace') for p in (config / 'logs').glob('*.txt'))
        try:
            state = json.loads((folder / 'obs_organizer_state.json').read_text('utf-8-sig'))
            rows = state['queue']
            assert len(rows) == 2 and len(list(clips.rglob('*.mkv'))) == 2, rows
            probe = shutil.which('ffprobe')
            for i in (1, 2):
                row = rows[i-1]
                file = clips / 'Unclassified' / row['month'] / f'Unclassified - {i:03d}.mkv'
                assert Path(row['src']) == file and row['phase'] == 'unclassified', row
                assert not row.get('category') and not row.get('session'), row
                assert row['signature'] == row['file_id'] and not Path(row['undo_from']).exists()
                verify_video(file, probe)
            assert rows[0]['file_id'] != rows[1]['file_id']
            assert 'Failed to call' not in log and 'Failed to load script' not in log
            assert process.returncode == 0, process.returncode
            print('PASS: native OBS panel, two game/month MKVs, journal and shutdown')
        except Exception:
            print(log[-3300:])
            raise


if __name__ == '__main__':
    sys.stdout.reconfigure(errors='backslashreplace')
    main()
