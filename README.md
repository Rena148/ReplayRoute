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
    <a href="#releases--download"><img alt="Version 3.7.0" src="https://img.shields.io/badge/version-3.7.0-2563eb?style=flat-square"></a>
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

ReplayRoute 3.7.0 organizes each replay saved by OBS. By default it keeps the video name and moves the file to a per-game folder under your recording directory. It works offline with a single Lua file.

| Section | What you can do |
|---|---|
| **Home** | Check the buffer, test detection and open the last clip folder. |
| **Settings** | Choose the destination, file name and folder structure. Adjust detection, exclusions, language and buffer startup. |
| **Fix and undo** | Move one clip, remember a folder for future clips or undo the last move. |

## Releases & download

- [Standalone Lua](https://github.com/Rena148/ReplayRoute/releases/download/v3.7.0/obs_replay_organizer.lua) or [ReplayRoute-3.7.0.zip](https://github.com/Rena148/ReplayRoute/releases/download/v3.7.0/ReplayRoute-3.7.0.zip) with a [quick start](docs/START.md) and license.
- [ReplayRoute-3.7.0-source.zip](https://github.com/Rena148/ReplayRoute/releases/download/v3.7.0/ReplayRoute-3.7.0-source.zip) contains the script sources, guides and tests. ReplayRoute Library development is paused.

[Published releases](https://github.com/Rena148/ReplayRoute/releases) · [Changelog](CHANGELOG.md) · [Full guide](docs/GUIDE.md)

## Quick start

1. Keep `obs_replay_organizer.lua` in a permanent writable folder. Add it once under **Tools → Scripts → +**.
2. Enable **Replay Buffer** under **Settings → Output**, assign **Save Replay** under **Settings → Hotkeys** and start the buffer.
3. Save a replay in game. On **Home**, click **Refresh status** and **Open last clip folder**.

Already running ReplayRoute? [Upgrade in place](docs/GUIDE.md#install-or-upgrade) and keep the state and its backups.

## Managing games and clips

- In **Settings**, choose **Game and month** and **Game and number** for a path like `Valorant\2026-12\Valorant - 001.mkv`.
- To play Valorant with KovaaK’s open, add `fpsaimtrainer.exe, fpsaimtrainer-win64-shipping.exe` to **Ignore apps**. If you capture a monitor, enable **Display Capture (experimental)** and test with the game in full screen. Exclusions affect identification only. OBS still records the same image.
- If a clip landed in the wrong folder, select it in **Fix and undo** and enter a game folder. **Remember for future clips** appears when ReplayRoute identified the executable. Click **Move only this clip** as well to correct the selected file.

## Behavior and limits

Ambiguous clips go to `Unclassified`. ReplayRoute moves files on the same local volume, checks file identity and avoids overwrites. You can undo up to 20 operations. See the [recovery guide](docs/GUIDE.md#recovery) if a move is blocked. The history contains paths and verification data. Keep separate backups of your recordings.

## Tests

Edit the modules in `src/` and run `python build.py`. Follow the [integration checks](docs/GUIDE.md#optional-checks) before generating both ZIPs with `python build.py --release`.

[MIT License](LICENSE) · ReplayRoute is independent of OBS Studio.
