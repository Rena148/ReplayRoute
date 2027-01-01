# ReplayRoute 3.7.1 guide

[English](#install-or-upgrade) · [Español](GUIDE.es.md)

## Install or upgrade

On Windows x64 you need OBS Studio and `obs_replay_organizer.lua`. Keep the script in a permanent, writable directory.

- **First install.** Add the Lua file once under **Tools → Scripts → +**. Look for **ReplayRoute 3.7.1** in the description.
- **Upgrade.** Close OBS and back up the Lua file and all `obs_organizer_state.json*` files. Replace only the Lua file at the same path and reopen OBS. The script reads the version 2 queue, saved game mappings and existing OBS settings. Resolve pending operations before downgrading.

If you used a category shortcut, bind that key to **Save Replay** in OBS. ReplayRoute retains the detection shortcut. An existing custom file or folder pattern appears as **Previous format (kept)** until you select a preset. Each selector changes independently. Legacy session patterns retain their grouping. Legacy category patterns use `Normal` on new saves. The free-form editors, profile transfer, notifications and bulk reclassification have been retired. The app is paused.

## First replay

1. Enable **Replay Buffer** under **Settings → Output** and assign **Save Replay** under **Settings → Hotkeys**. Start the buffer.
2. On **Home**, click **Test detection** for the executable, reason and expected destination. The test creates no folders or videos. To test in full screen, assign **ReplayRoute · Test detection** to a key, use it with the game in front and check the script log.
3. Use the OBS hotkey in game. Click **Refresh status** for the most recent verified clip. **Open last clip folder** opens its location in Explorer.
4. If ReplayRoute lacks evidence to identify the game, look in `Unclassified`. You can correct the file later.

## Settings

| Setting | How it works |
|---|---|
| Destination | Leave empty to follow the folder where OBS saved the replay. Choose a custom folder on the same local volume. **Use OBS recording folder** restores automatic routing. |
| Organize by | **Game** creates one folder per title. **Game and month** adds a subfolder such as `2026-12`. |
| Clip name | Keep the OBS name, use the game with date and time, or use the game and a sequence number. The counter is global. The extension is retained. Check the live example. |
| Auto-start Replay Buffer | Requests buffer startup when OBS or the script loads. Enable the buffer in OBS first. |
| Correct last frame timing (120 FPS MP4) | Off by default. When enabled, checks each new replay for a final interval two or three times its normal length. |
| Auto-create game folders | Recognize new games and reuse an unambiguous existing folder. With this off, use known mappings. |
| Display Capture (experimental) | Enable for a monitor source. Keep the game in front, full screen and on the monitor captured by OBS. |
| Ignore apps | Enter executable names separated by commas. You can also click **Ignore this program** after **Test detection**. Remove a name from the list to include it again. |
| Language | Automatic, English or Spanish. Reopen Scripts to refresh the labels. |

With **Game and month** and **Game and number**, a first clip might land at `Videos\Valorant\2026-12\Valorant - 001.mkv`. If that name is taken, ReplayRoute looks for a free name with a suffix such as ` (1)`. An incomplete edit keeps the last valid value for that field while you type.

### Save timing and compatibility

When OBS confirms that the save event is running on the UI thread and there is no earlier work waiting, ReplayRoute delivers the clip during that event. The move and receipt no longer wait for a video timer. A slow drive can briefly delay the interface. Retries, queued work and OBS versions without thread detection keep the timer.

If another plugin reads the original clip path during the same notification, the file may already be in its destination folder. Check that workflow with a test replay. If the file is locked, ReplayRoute preserves the source and schedules a retry.

### Last frame of a replay

For compatible OBS MP4 files with 120 FPS H.264 video and AAC audio, ReplayRoute can present the last picture 8.33 or 16.67 ms earlier. This restores the 8.33 ms interval between pictures. The log records each adjustment. Encoded samples, keyframe spacing, B-frames and the timestamps of all audio tracks stay intact. Only the last picture moves relative to the sound. Missing pictures cannot be recovered.

The adjustment requires a fixed NTFS drive, exclusive access and a finalized MP4 with one constant-rate video track and a timing table at the end. Incompatible files, locked files and clips with other timing gaps are skipped. The option is off by default. Upgrades preserve an explicit choice in **Settings**. **Undo** restores the clip location and keeps the timing adjustment. Existing clips stay untouched.

To test with OBS 33 and a supported NVIDIA GPU, run `python tests/portable_timing.py --nvenc`. Add `--long` to test a 120-second buffer or `--default` to verify byte-for-byte preservation with the option unset. The test uses a temporary scene and compares packets and timestamps for video and two audio tracks before and after processing each clip.

## Game detection

ReplayRoute checks visible sources in the program scene, including groups and nested scenes. A single confirmed capture takes priority. A captured window can identify a known game. If two distinct live games are captured and neither is excluded, the clip stays unclassified.

**Playing Valorant with KovaaK’s open.** Add `fpsaimtrainer.exe, fpsaimtrainer-win64-shipping.exe` to exclusions. If both games are captured, Valorant remains eligible. ReplayRoute can also recognize Valorant on a captured monitor with experimental detection enabled and the game in full screen. An excluded capture alone leaves the clip unclassified. Exclusions only affect identification. OBS still records the same image.

A verified full-screen game on the captured monitor takes priority over an idle target. After Alt‑Tab, a recent Game Capture can remain eligible for up to 45 seconds while the process runs and the scene stays the same. Configured targets and known foreground games can also provide evidence. Ambiguous cases may require correction. Local Steam and Epic titles are read in small batches on demand when relevant sources are present. The script works offline.

## Fix and undo

Choose a clip and enter a single game folder name such as `Valorant`. To change both the future destination and the selected file, use the actions in this order.

1. **Remember for future clips** associates the executable with a folder. It appears for identifiable, permitted executables. Previous files and the current queue stay in place.
2. **Move only this clip** corrects the selected file. If the name includes the game, the original capture date or number stays the same.

**Undo last move** shows the filename. Check it before clicking. Repeat to work backwards through up to 20 operations. Undo keeps your mapping for future clips. The button is hidden if the file is missing, has changed or the previous path is occupied. If a new replay arrives while you are reviewing the action, refresh and check the name again.

## Recovery

| Situation | What to do |
|---|---|
| Buffer stopped | Check **Settings → Output**, start the buffer and click **Refresh status**. |
| File in use or drive offline | Close the program holding the file or reconnect the drive. Temporary errors allow up to six attempts. Then use **Retry blocked clips**. |
| Wrong destination or different volume | Change the destination under Settings. In Fix and undo, select the blocked file and click **Retry with current destination**. Ordinary retries retain the initial destination. |
| Initial file identity unavailable | Open the file at the displayed path and check it is the intended clip. Only then choose **Confirm file and retry**. If a known identity changed, the script blocks automatic movement. |
| Move could not be confirmed | Check both locations. Keep the state files and retry after resolving the issue. The script verifies the destination before reporting completion. |
| Storage error | Check free space and write permissions in the script directory. Use **Retry saving queue** when offered. If the queue is unreadable, close OBS, back up the state and inspect the script log before restoring a valid copy. |
| Invalid old rule | A repair field appears in Settings. Use one line per game, such as `game.exe = Game`. Avoid duplicates. |
| Unavailable entries | Reconnect the drive and refresh. Removing references keeps videos and discards their tracking records. Clearing all references requires confirmation. |

`obs_organizer_state.json`, its `.bak` copy, the temporary `.intent` journal and its possible backup contain paths, operations and verification data. Keep them together and private. Restoring the JSON alone does not return videos to previous paths. Keep separate backups of important recordings. Older records can lack identity or undo data.

## Optional checks

For development on Windows x64, use 64-bit Python and the OBS DLLs. For custom installations, set `$env:OBS_BIN` to the `bin\64bit` directory. Edit `src/` and run `python build.py` to assemble the script.

```powershell
python build.py --check
python tests/run_lua.py
python tests/run_lua.py tests/test_bindings.lua
Get-ChildItem tests -Filter 'test_*_v3.lua' | ForEach-Object { python tests/run_lua.py $_.FullName }
python -m unittest discover -s tests -p test_build.py -v
```

`python tests/portable_obs.py` creates a temporary OBS copy with a color scene and checks the panel, two MKVs and their journal entries. With `ffprobe` available, it also checks decoded frames. `python tests/benchmark_obs.py --idle 10 --saves 10 --runs 2` alternates four sessions to compare the OBS process with and without the script. The load test uses a simulated clock, 256 temporary files and up to 10,000 records. Run `python build.py --release` to create both packages.

To compare two versions that support MP4 timing correction, use OBS 33 and NVENC. Choose a fresh output path and replace `previous.lua` with a trusted copy of the previous version. The test runs portable OBS sessions with a synthetic 1080p120 scene and two audio tracks. It alternates versions and measures enqueue and queue processing separately. Those two measurements already include the time spent writing state.

```powershell
python tests/benchmark_timing.py --baseline previous.lua --trace-routing --rounds 4 --output dist/comparison.jsonl
python tests/benchmark_timing.py --baseline previous.lua --trace-routing --arms C --saves 24 --rounds 2 --output dist/continuous.jsonl
```

The probe buffers counters until the session ends. To reproduce the earlier measurements, add `--live-samples` to log counters every second. If a final gap remains, the test preserves the measurements from both sides of the comparison and returns an error after the last session.

To simulate a slow receipt, use `--arms C --saves 6 --rounds 2 --trace-routing --delay-ms 32` with a fresh output path. The delay affects only the disposable script copies during the final state write. Compare the queue thread and skipped frames separately from the runs without a delay.

To compare the published 3.7.0 script with 3.7.1, use the [moving pattern test](../tests/performance/README.md). It includes an OBS-only control, an opt-in timing case and a separate FPSDual case with a local receiver. The `benchmark_timing.py` comparison above requires two versions that both support timing correction.

## OBS references

[Scripting and hotkeys](https://docs.obsproject.com/scripting) · [Replay Buffer](https://docs.obsproject.com/reference-frontend-api) · [Portable launch parameters](https://obsproject.com/kb/launch-parameters)
