<div align="center">
  <br>
  <p>
    <img src="docs/brand/replayroute-icon.png" width="112" height="112" alt="ReplayRoute icon">
  </p>
  <h1>ReplayRoute</h1>
  <p>
    <b>English</b> · <a href="README.es.md">Español</a>
  </p>
  <p>
    <b>Save the replay. Keep it organized.</b><br>
    A lightweight OBS Studio Lua script for <b>64-bit Windows</b> that routes Replay Buffer clips straight into per-game folders and works offline.
  </p>
  <p>
    <a href="#releases--download"><img alt="Version 3.0.0" src="https://img.shields.io/badge/version-3.0.0-2563eb?style=flat-square"></a>
    <img alt="Platform: Windows x64" src="https://img.shields.io/badge/Windows_x64-OBS_Studio_(LuaJIT)-1e293b?style=flat-square">
    <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-3a3a3a?style=flat-square"></a>
    <img alt="No telemetry · Offline" src="https://img.shields.io/badge/offline-no_telemetry-16a34a?style=flat-square">
  </p>
  <p>
    <a href="obs_replay_organizer.lua"><img alt="View obs_replay_organizer.lua" src="https://img.shields.io/badge/View-obs__replay__organizer.lua-2563eb?style=for-the-badge&logo=lua&logoColor=white" height="40"></a>
    <a href="https://github.com/Rena148/ReplayRoute/releases"><img alt="Published releases" src="https://img.shields.io/badge/Published-releases-334155?style=for-the-badge" height="40"></a>
  </p>
  <p>
    <sub>Only <code>obs_replay_organizer.lua</code> is needed to run inside OBS Studio · <a href="#releases--download">Releases and packages</a></sub>
  </p>
  <p>
    <a href="#features">Features</a> ·
    <a href="#releases--download">Download</a> ·
    <a href="#quick-start">Quick start</a> ·
    <a href="#managing-games-and-clips">Manage games</a> ·
    <a href="#behavior-and-limits">Behavior &amp; limits</a> ·
    <a href="#tests">Tests</a> ·
    <a href="docs/GUIDE.md">User guide</a>
  </p>
</div>

## Features

ReplayRoute 3.0.0 organizes Replay Buffer clips on 64-bit Windows. Start with your normal OBS save hotkey and customize the rest as needed.

| Feature | What you can do |
|---|---|
| Detection | Recognize games, use local Steam and Epic titles, exclude applications and check the captured monitor. |
| Shortcuts | Save to three customizable categories or test detection from inside the game. |
| Organization | Preview filenames and folders, split sessions and enable optional notifications. |
| Corrections | Search games, filter clips, preview conflicts before applying rules and undo up to 20 operations. |
| Optional library | Check statistics and organize older recordings with a [local bilingual app](library/README.md#english). |

## Releases & Download

OBS only needs the [standalone script for this version](obs_replay_organizer.lua). On GitHub open the file and select **Download raw file**. The full ZIP includes the optional library, guides, tests and development modules.

[Published releases](https://github.com/Rena148/ReplayRoute/releases) · [Changelog](CHANGELOG.md) · [3.0.0 guide](docs/GUIDE.md#new-in-300)

## Quick start

1. Place `obs_replay_organizer.lua` in a permanent writable folder. Open **Tools → Scripts → +** in OBS and select the file.
2. Leave **Base folder** empty to follow each replay's original recording directory. Custom destinations must use the same local volume.
3. Enable Replay Buffer in **Settings → Output** and assign a save shortcut in **Settings → Hotkeys**. Search for **ReplayRoute** to bind separate category and detection actions.
4. Start the buffer, save a replay in game and click **Refresh status**. You can open the last clip's folder from the script panel.

When upgrading, close OBS and back up the script, `obs_organizer_state.json`, its `.bak` and any `.intent` file. Replace the script in place. Keep its filename and load only one copy. Version 2 queues and 2.4.0 preferences are supported.

## Managing games and clips

In **Manage games and settings → Filenames and folders**, try `{game}/{category}/{date}` and `{game} - {number}`. Your first highlight could land in `Rocket League/Highlights/2026-12-19/Rocket League - 001.mkv`.

Add rules like `rocketleague.exe = Rocket League` under **Games and detection**. If a change affects earlier clips, review the destinations before choosing **Future clips only** or **Apply to tracked clips**. Use **Clips and undo** to correct one clip, inspect the detection reason and undo operations. [See the guide](docs/GUIDE.md#clips-and-undo).

To organize older recordings, open [ReplayRoute Library](library/replayroute_library.pyw) with Python 3.12+ and Tcl/Tk. Link the state file for your installation and close OBS before moving clips. The app protects tracked paths and has its own undo history. [Library guide](library/README.md#english).

## Behavior and limits

- Ambiguous or excluded clips go to `Unclassified`. A confirmed game can be remembered for up to 45 seconds after Alt-Tab in the same scene while the process is running.
- The script checks file identity before retrying a move and never overwrites a destination. Legacy clips can lack identity or original template data.
- Batches run one file at a time. A lock can interrupt a batch. Keep disconnected drive references and retry after reconnecting. The journal does not contain video backups.
- Each category hotkey waits up to 15 seconds for the next OBS save event. Wait for completion before requesting another replay. Visual notifications may appear in Display Capture. The default is silent.

## Tests

Edit modules in `src/` and run `python build.py` to regenerate the standalone script. See the [integration and live Replay Buffer tests](docs/GUIDE.md). Build the release in `dist/` with `python build.py --release`.

[MIT license](LICENSE) · ReplayRoute is independent of OBS Studio.
