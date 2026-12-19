# Changelog

## 3.0.0

- Track clip identity from the first save event. Recheck it before moves, retries and reclassification. Detect a new recording at a reused path independently of the prior game.
- Preserve the original filename template, date and sequence. Optionally update the game name on reclassification.
- Preview rule changes with conflicts and sample destinations. Choose tracked clips or future clips only. Undo individual moves or batches across restarts, with up to 20 operations.
- Add three customizable category hotkeys, a detection hotkey, session folders, filename and folder previews, optional Windows notifications and named profiles.
- Look up local Steam and Epic titles in a bounded background scan. Support app exclusions, source details and display matching.
- Add bilingual sections, game search, clip filters and last-folder access inside OBS.
- Journal individual move intents for large queues. Keep the v2 state format and read 2.4 settings.
- Add an optional bilingual Python desktop library for statistics, searching and moving older clips with preview, protected paths and independent undo.
- Generate the standalone Lua script from src/ with build.py. Extend native and simulated tests and add an opt-in portable OBS 33 smoke test.

## 2.4.0 — 2026-12-12

- Start with an empty game list and automatic routing. Group unavailable references separately and support individual removal or confirmed cleanup without deleting videos.

- Follow each replay's original recording folder by default. Preserve custom paths, preview detection and retry blocked clips independently.
- Protect disconnected and inaccessible files from cleanup. Explain file errors and preserve the no-overwrite, same-volume move policy.
- Resolve readable game titles from matching folders, local version metadata and aliases. Add optional fullscreen discovery for Display Capture.
- Add filename templates, persistent one-step undo with identity checks, last-clip selection, English and Spanish controls and validated settings transfer.
- Omit empty queue fields, avoid redundant saves and limit automatic tracking to 500 recent entries with offline exceptions. Keep unresolved records.
- Extend Windows integration tests and add a GitHub Actions workflow. Set `RR_BENCHMARK=1` to time synthetic snapshots of 1,000, 5,000 and 10,000 unresolved records.

## 2.3.1 — 2026-11-24

- Prune deleted `unclassified` and `auto_routed` clips from **Clip to reclassify** and status counts when opening **Scripts**, expanding **Manage games and settings**, clicking **Refresh status**, or retrying rules, while preserving entries when **Base folder** is unavailable.
- Update project branding and documentation with a ReplayRoute app icon, borderless OBS Studio previews, prominent script/ZIP download links, and Spanish documentation (`README.es.md` and `docs/GUIDE.es.md`).

## 2.3.0 — 2026-11-24

- Identify the executable reported by an active Game Capture hook, including fullscreen capture. Recognize registered games in Window Capture.
- Remember capture loss in the same program scene for up to 45 seconds while the game process is running.
- Strip common technical executable suffixes (`-Win64-Shipping`, `_dx12`, etc.), reuse uniquely matching existing folders in **Base folder**, and remove empty leftover game folders after reclassification.
- Compact OBS Scripts labels with hover tooltips and prioritize game management controls inside **Manage games and settings** for wider input space.
- Apply game-list edits together, retain games learned while editing and fill in the executable when a clip is selected.
- Page the clip selector and optionally finish tracking auto-routed clips from previous calendar months.
- Support drive roots and dot-prefixed base directories. Check mounted volumes before moving a clip.
- Test hook loss, scene changes, nested and hidden sources, rule edits, folder matching, empty folder cleanup, archive persistence and destination paths.

## 2.2.0 — 2026-11-18

- Remember a newly detected Game Capture executable after its first successful move.
- Group manual game management and recovery under **Manage games and advanced settings**.

## 2.1.0 — 2026-11-05

- Automatically create executable-named folders for unknown specific Game Capture targets, with an enabled-by-default toggle.
- Keep ambiguous targets and unknown foreground-only detections unclassified.
- Preserve automatic routing metadata across reloads and allow later reclassification with friendly rules.
- Validate generated folder names and preserve non-overwriting moves.
- Add tests for automatic routing, option disabling, rule precedence, unsafe names, ambiguous captures, persistence, and reclassification.

## 2.0.1 — 2026-11-05

- Rename the project to **ReplayRoute**.
- Translate the interface, messages, comments, documentation, and repository description into English.
- Use `Unclassified` as the default for new installations while retaining existing folder preferences.
- Keep the Lua filename and state schema unchanged for upgrade compatibility.

## 2.0.0 — 2026-11-05

Initial public recovery-enabled version:

- Non-replacing moves and numbered collision suffixes.
- Visible Game Capture target and foreground-window detection, with ambiguity handling.
- Persistent JSON queue, backup, and interrupted-move reconciliation.
- Bounded retries for temporary failures and manual review for permanent errors.
- Rules editing and reclassification within OBS script properties.
- Replay Buffer state checks and bounded history.
- Cross-drive copy and network-destination rejection.
- Windows tests with real file operations and simulated OBS events.
