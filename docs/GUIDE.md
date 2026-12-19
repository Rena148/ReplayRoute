# ReplayRoute 3.0.0 user guide

[English](#loading-or-upgrading) · [Español](GUIDE.es.md)

## Loading or upgrading

1. Save `obs_replay_organizer.lua` in a permanent, writable folder. This is the only file OBS Studio needs on 64-bit Windows.
2. Open **OBS → Tools → Scripts**, click **+** and select the file. Check that the description shows **ReplayRoute 3.0.0**. Load only one copy.
3. Enable **Replay Buffer** under **Settings → Output** and bind **Save Replay** under **Settings → Hotkeys**. Start the buffer.
4. Leave **Base folder** empty to follow each clip's original recording folder. For example, `C:\Videos\Replay.mkv` can become `C:\Videos\Rocket League\Replay.mkv`. A custom destination must be on the same local volume. **Use OBS recording folder** clears the override.
5. Save a replay in the game. Click **Refresh status** and, if available, **Open last clip folder** to check the video.

**Upgrading from 2.x?** Export your settings if your version supports it, then close OBS. Back up the script, `obs_organizer_state.json` and its `.bak` file if present. Replace just the Lua file at the same path under the same name. ReplayRoute 3.0.0 accepts version 2 queues and settings exported by 2.4.0. Older records may lack a filename template or undo information. Before downgrading, check pending operations and keep a copy of the current state. Restoring an earlier JSON file does not restore video locations.

## New in 3.0.0

Enable **Manage games and settings** and choose a **Section**. You can [save highlights](#shortcuts-and-alerts), [organize by session](#filenames-and-folders), [check game detection](#games-and-detection) and [review or undo moves](#clips-and-undo). The [optional library](#optional-library) helps organize older recordings outside OBS.

## Shortcuts and alerts

- Customize the three default categories, `Highlights`, `Funny` and `Edit`. Reload the script to update their names under **Settings → Hotkeys**.
- Search for **ReplayRoute** and assign a different key to each action. For example, you could use F8 for the normal OBS save, F9 for highlights, F10 for funny moments and F11 for editing. You choose the keys.
- A category hotkey already asks OBS to save a replay. Wait for it to finish before saving another. The category applies to the next save event for up to 15 seconds. Avoid pressing two save shortcuts at the same time.
- The **Test detection** hotkey logs the source, executable, reason and sample destination when available. Try it in the game and check **Script Log**. The test creates no folders or videos.
- Under **Notifications**, choose **Silent** (default), **Sound**, **Windows notification** or **Errors only**. Windows controls whether visual notifications appear. They may be visible in Display Capture. Choose sound or silence to avoid this.
- **Auto-start Replay Buffer** asks OBS to enable it on startup. Configure output first and verify that the buffer actually starts.

## Filenames and folders

Leave both templates empty to keep the OBS filename and organize clips by game. You can enable **Year-month subfolders** when the folder template is empty.

| Field | Example | Available variables |
|---|---|---|
| Folder template | `{game}/{category}/{date}` | `{game}`, `{category}`, `{date}`, `{year}`, `{month}`, `{session}` |
| Filename template | `{game} - Clip {number}` | `{game}`, `{category}`, `{date}`, `{time}`, `{session}`, `{original}`, `{number}` |

These examples could produce `Rocket League\Highlights\2026-12-19\Rocket League - Clip 007.mkv`. The live preview shows a sample. The final name keeps the original extension and gains a numbered suffix if needed.

- Separate up to six folder levels with `/` and include `{game}`. If you omit `{category}`, category hotkeys add a subfolder. If you include it, regular saves use `Normal`.
- `{original}` excludes the extension. Date and time are local. All games share one counter.
- `{session}` uses the first clip's date, time and number. A new session starts when you save a different game, reach the **Session break** between saves (30 minutes by default, adjustable from 1 to 1,440), restart the buffer, switch OBS profiles or reload the script.
- **Update game in filename when reclassifying** is enabled by default. If the original template contained `{game}`, `Unclassified - 007.mkv` can become `Rocket League - 007.mkv` with the original date and counter intact. Disable it to keep the current filename.

## Games and detection

ReplayRoute checks visible sources in the program scene, including groups and nested scenes. **Game Capture** can identify new games. **Window Capture** recognizes registered ones. After Alt-Tab, ReplayRoute remembers the last confirmed game on that source for up to 45 seconds while it remains open. Changing the scene or hiding the source clears that memory.

Saved rules take priority. **Auto-create game folders** reuses a uniquely matching folder and consults local titles, executable metadata and known aliases as needed. It falls back to a cleaned executable name. A successful first move saves the rule.

- **Use local Steam and Epic titles** reads local manifests in batches when the script loads. Click **Refresh local libraries** after installing a game. The in-memory index uses installation paths and leaves saved rules unchanged.
- Under **Ignore apps**, enter names such as `discord.exe, chrome.exe`. Excluded or ambiguous captures go to the **Unclassified folder** (default `Unclassified`). The replay is preserved.
- **Display Capture (experimental)** can discover fullscreen games in recognized libraries. The active window must match [the display identified by OBS](https://github.com/obsproject/obs-studio/blob/master/plugins/win-capture/duplicator-monitor-capture.c). Use the test hotkey to keep the game in front.

## Clips and undo

### Correct one clip

Filter by **Status**, date (`YYYY-MM-DD` or `YYYY-MM`), filename, game, category or source. The list shows 50 clips per page, newest first. Select a clip to see its path and routing reason. Enter a **Folder** and click **Assign to selected clip**. You can also use **Select last moved clip** to review the latest completed file.

### Preview rule changes

For one game, enter **Executable** and **Folder** and click **Save rule and reclassify**. To edit multiple rules, open **Games and detection**, search for a rule or edit **Game list**, then click **Apply game list and retry**. Use one line per executable.

```text
rocketleague.exe = Rocket League
cs2.exe = Counter-Strike 2
```

Duplicate or invalid entries prevent the draft from being saved. If clips are affected, check the planned moves, unavailable files, name conflicts and up to three example paths. Picker filters do not limit which clips a rule affects.

| Action | Result |
|---|---|
| **Apply to tracked clips** | Saves rules and queues applicable reclassifications. |
| **Future clips only** | Saves rules and leaves existing clips in place for that change. |
| **Cancel preview** | Keeps the saved rules and lets you edit the draft. |

Review the preview again if the set of clips changes. **Finish tracking** leaves automatically routed clips from previous months in place and excludes them from future rule-based reclassification.

### Restore earlier locations

**Undo last move** restores one file. For a batch, pick one of up to 20 **Recent operations** and click **Undo selected operation**. If a clip has moved several times, undo its latest move first. Rules stay in place.

ReplayRoute verifies the files and checks that the previous paths are free before starting. It moves one clip at a time. A later lock can pause part of a batch. Resolve the issue and click **Retry blocked clips**.

## Profiles and language

Enter a **Profile name** and click **Save or replace profile**. To restore it, enter the same name and click **Load profile**. The file is `ReplayRoute-profile-Name.json`. **Export settings** writes `ReplayRoute-settings.json`. Both use **Settings folder** or the script folder if left blank.

Loading a profile or importing settings replaces preferences and rules. Export your current settings first if you want to restore them. The queue, history, counter, OBS hotkey assignments and videos stay separate. Reopen **Scripts** after changing **Language**.

## Diagnostics and recovery

Click **Refresh status** for counters. **Diagnostics** shows local titles and recent events. History holds up to 80 messages. ReplayRoute tracks up to 500 recent automatic clips with exceptions for inaccessible files. Unresolved clips stay in the queue.

| Situation | What to do |
|---|---|
| File in use | Allow up to six attempts with increasing delays. Release the file and click **Retry blocked clips**. |
| Source changed | Check the video. When OBS saves a new replay at a reused path, ReplayRoute detects the game again for that file. |
| Drive offline | Reconnect it under the same letter and refresh. Check **Clips and undo → Unavailable clips**. Removing references leaves videos intact. Clearing the group requires confirmation. |
| Queue save error | Check permissions and free space beside the script. Moves pause. Preserve both the JSON and its backup if neither can be read. |

The script records each move before executing it so interrupted moves can be reconciled on reload. For queues of 1,000 or more entries, a temporary `obs_organizer_state.json.intent` file may appear. If it remains after a crash, keep it beside the JSON and its backup. Reopen OBS so ReplayRoute can check the operation before you reorganize the files. Keep independent backups of your important videos.

## Optional library

Extract the full ZIP and open `library/replayroute_library.pyw` with Python 3.12 or later and Tcl/Tk on Windows x64. Choose a folder to see statistics and search by game or modification date. Game names come from the first subfolder.

To move older recordings, close OBS, select the corresponding `obs_organizer_state.json` and check **Preview**. Protected files stay in place. **Undo batch** has its own history separate from OBS. See the [library guide](../library/README.md#english).

## Optional checks

Try a regular replay, a category replay and a replay within 45 seconds of using Alt-Tab while the game stays open. Check the folders and play the files.

For development, edit `src/*.lua` and run `python build.py` to generate the single Lua script. With Windows, 64-bit Python and OBS installed, you can test without touching your recordings.

```powershell
python build.py --check
python tests/run_lua.py
python tests/run_lua.py tests/test_bindings.lua
Get-ChildItem tests -Filter 'test_*_v3.lua' | ForEach-Object { python tests/run_lua.py $_.FullName }
python -m unittest discover -s library
```

For a custom OBS installation, set `$env:OBS_BIN` to its `bin\64bit` folder. The tests above use temporary files and simulate OBS events.

To test the OBS 33 buffer with a solid-color scene, run `python tests/portable_obs.py`. This opens a temporary copy of OBS with an isolated profile, saves an MKV and checks the destination. Allow enough free space to copy the application files.

## OBS references

[Scripting and hotkeys](https://docs.obsproject.com/scripting) · [Replay Buffer](https://docs.obsproject.com/reference-frontend-api) · [Portable launch parameters](https://obsproject.com/kb/launch-parameters)
