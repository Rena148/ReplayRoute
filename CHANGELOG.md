# Changelog

## 3.7.1

[Notas y resultados de las pruebas · Release notes and test results](https://github.com/Rena148/ReplayRoute/releases/tag/v3.7.1)

- En los guardados normales ReplayRoute comprueba si OBS ha enviado el evento desde la interfaz y puede completar el movimiento allí. Así evita que una escritura lenta en ese paso frene el renderizado. Los reintentos y las colas pendientes mantienen su temporizador.
- For regular saves ReplayRoute checks whether OBS sent the event from its UI thread and can finish delivery there. This keeps slow writes in that step off the graphics thread. Retries and existing backlogs retain their timer.
- Al recibir un clip, ReplayRoute registra el destino previsto junto con el archivo de origen. En los guardados habituales usa dos escrituras de estado en lugar de tres. Antes de mover vuelve a comprobar el destino, el archivo y el registro guardado. Conserva la recuperación y la opción de deshacer.
- ReplayRoute now records the intended destination when it queues a new clip. Typical saves use two state writes instead of three. The script rechecks the file, destination and saved state before moving, preserving crash recovery and undo.
- ReplayRoute corrige el intervalo final de repeticiones MP4 compatibles a 120 FPS sin recodificar ni tocar el audio. La opción está desactivada por defecto y se conserva la elección guardada en Configuración. Se aplica a guardados nuevos y conserva el historial de movimientos.
- ReplayRoute corrects the final interval of compatible 120 FPS MP4 replays without re-encoding or changing audio. The option is off by default and respects saved preferences. It applies to new saves and preserves move history.
- Tras un cierre inesperado, puedes reintentar en otra carpeta si la original queda obstruida y se comprueba que el clip sigue en origen y que el destino previsto no existe.
- After a shutdown, you can retry in another folder if the planned folder is blocked and ReplayRoute verifies the original clip and confirms that its intended destination is absent.

## 3.7.0

### Español

- El panel se reduce a **Inicio**, **Configuración** y **Corregir y deshacer**. Muestra el búfer real, el último destino verificable, ejemplos de nombres y acciones de recuperación cuando hacen falta.
- **Mover solo este clip** y **Recordar para próximos clips** son independientes. Se deshace un movimiento por vez. Se mantienen hasta veinte operaciones y se impide deshacer un archivo distinto si acaba de llegar otro clip.
- Una captura activa inequívoca tiene prioridad. La captura de pantalla experimental puede reconocer un juego a pantalla completa en el monitor correcto aunque haya una captura excluida o un objetivo inactivo. Puedes ignorar un programa desde la prueba.
- Los guardados conservan el destino de entrada. El script verifica la identidad después de mover o deshacer, protege los archivos sustituidos y solicita confirmación si faltaba la identidad inicial. Los borradores incompletos conservan el último valor válido durante la edición.
- La cola activa se procesa por separado. Desde 64 entradas, los guardados compatibles registran la nueva fila y el movimiento sin duplicar el historial completo. La lectura local de Steam y Epic comienza bajo demanda.
- Se retiran los atajos de categorías, el editor de plantillas, las sesiones configurables, los perfiles del script, los avisos y la reclasificación masiva. Se conservan los formatos personalizados ya guardados y los trabajos pendientes. Para guardar usa el atajo de OBS.
- La aplicación portátil queda en pausa y fuera de ambos paquetes de la 3.7.0.

### English

- **Home**, **Settings** and **Fix and undo** replace the previous panel. Check the actual buffer status, last verifiable destination, filename examples and contextual recovery actions.
- **Move only this clip** and **Remember for future clips** are independent. Undo one move at a time, with up to twenty operations retained. If a new clip arrives, the old button cannot undo a different file.
- A single confirmed capture takes priority. Experimental display detection can identify a full-screen game on the correct monitor despite excluded captures or idle targets. Ignore a program directly from a test.
- New saves retain their initial destination. File identity is verified after moving or undoing. Replaced files are protected and missing initial identity requires confirmation. Incomplete edits keep the previous valid value while typing.
- Active jobs are processed separately. At 64 entries or more, eligible saves journal the new row and move without duplicating the entire history. Local Steam and Epic metadata loads on demand.
- Retired category hotkeys, custom format editors, configurable sessions, script profiles, notifications and bulk reclassification. Existing custom formats and queued operations are retained. Use the OBS Save Replay shortcut.
- The portable app is paused and excluded from both 3.7.0 packages.

## 3.6.0

### Español

- El ZIP de OBS incluye solo el script Lua, la licencia y una guía rápida. La biblioteca portátil para Windows x64 y el código fuente se distribuyen en paquetes separados. La aplicación se abre bajo demanda sin instalar Python.
- Inicio muestra el búfer, el último juego y el clip. Configuración incluye las exclusiones y la captura de pantalla experimental. Opciones avanzadas conserva las reglas, las plantillas, las sesiones, los atajos de categoría, los avisos y los perfiles.
- Una fuente excluida ya no impide identificar otra captura activa inequívoca. Si solo se captura la aplicación excluida, el clip queda sin clasificar.
- Inicio aplaza la revisión de archivos eliminados a Clips y deshacer o Diagnóstico. Con 64 registros o más, el script puede anotar el movimiento pendiente sin volver a escribir el historial completo. Los eventos rutinarios del búfer por sí solos ya no obligan a reescribir una cola existente al cerrar.
- Se añadieron pruebas de guardados consecutivos, colas grandes, migración del panel y arranque del EXE extraído. Una prueba opcional compara OBS portátil con y sin ReplayRoute.

### English

- The OBS ZIP contains only the Lua script, license and quick start. The Windows x64 portable library and source code ship separately. Run the app on demand without installing Python.
- Home shows buffer status, the last game and the clip. Settings includes exclusions and experimental display capture. Advanced options keeps rules, templates, sessions, category shortcuts, alerts and profiles.
- An excluded source no longer prevents identification of a single other active game capture. An excluded-only capture keeps the clip unclassified.
- Home defers deleted file checks to Clips and undo or Diagnostics. With 64 or more records, the script can journal the pending move without rewriting the entire history. Routine buffer events alone no longer trigger an existing queue rewrite at shutdown.
- Added tests for rapid saves, large queues, panel migration and starting the extracted EXE. An optional benchmark compares portable OBS with and without ReplayRoute.

## 3.5.0

### Español

- La biblioteca opcional ofrece cuadrícula de miniaturas y lista, con temas claro y oscuro. Recuerda la vista, el tema y el idioma elegidos.
- Busca por nombre, juego o etiqueta mientras escribes. Marca favoritos, edita etiquetas y selecciona clips de varias páginas. Los filtros retiran de la selección los clips ocultos.
- Revisa sesiones por juego y fecha, y encuentra duplicados exactos mediante una comparación cancelable del contenido. La comparación conserva todos los archivos.
- Consulta duración, resolución, FPS y tamaño. La vista previa integrada permite pausar y saltar por el vídeo. FFmpeg, FFprobe y FFplay son opcionales. Las miniaturas se procesan en segundo plano y se guardan en una caché local limitada.
- El script de OBS sigue siendo autónomo. El catálogo de la biblioteca se mantiene separado de la cola de OBS y del historial para deshacer.

### English

- Browse the optional library as a thumbnail grid or a list in light or dark mode. The app remembers the view, theme and language.
- Search by name, game or tag as you type. Star favorites, edit tags and select across pages. Filters drop hidden clips from the selection.
- Browse sessions by game and date. Find exact duplicates with a cancelable comparison that keeps every file in place.
- Inspect duration, resolution, frame rate and size. Pause and seek in the built-in player. FFmpeg, FFprobe and FFplay are optional. Background workers generate thumbnails for a bounded local cache.
- The OBS script remains standalone. The library catalog stays separate from the OBS queue and undo history.

## 3.2.0-rc.1

### Español

- Inicio muestra el estado del búfer, el destino y el último clip disponible. El selector de sección queda siempre a la vista. Diagnóstico conserva los contadores y el historial.
- Elige entre cuatro estructuras de carpetas y tres formatos de nombre. Personalizado permite editar plantillas. La vista previa distingue el guardado normal del atajo de categoría cuando usas `{category}`.
- Mueve un solo clip o prepara una regla para el juego. La edición de una regla, la lista completa y la detección tienen vistas separadas. Un borrador de la lista debe resolverse antes de guardar una regla individual.
- Se mantienen los ajustes de las versiones 2.4 y 3.0, la cola de formato 2, la revisión de destinos y las operaciones para deshacer. La biblioteca sigue siendo opcional.
- La cola puede reanudar los movimientos tras un error de escritura. Al recuperar un movimiento o deshacerlo, verifica el archivo aunque otra grabación ya ocupe la ruta anterior. Conserva las colas incompletas para su revisión.
- Se corrigen las categorías pendientes tras avisos duplicados, la vista previa de sesiones caducadas y la selección de clips al cambiar de página. La detección distingue capturas con el mismo ejecutable en carpetas diferentes.
- La biblioteca reconoce rutas protegidas con alias de Windows y comprueba de nuevo el historial antes de deshacer. Los lotes interrumpidos ya no impiden deshacer movimientos anteriores.

### English

- Home shows buffer status, the destination and the latest available clip. The section menu stays visible. Diagnostics retains detailed counts and history.
- Choose from four folder layouts and three filename formats. Custom opens template editing. Previews distinguish regular saves from category hotkeys when using `{category}`.
- Move a single clip or prepare a game rule. One rule, the full list and detection have separate views. Save or discard list edits before saving a single rule.
- Keep 2.4 and 3.0 preferences, version 2 queues, destination previews and undo history. The library remains optional.
- Resume queued moves after a storage error. Recovery verifies the moved or restored file even when a new recording occupies the previous path. Incomplete queues stay intact for inspection.
- Clear pending categories on duplicate save events, refresh expired session previews and keep selected clips visible across page changes. Detection distinguishes captures of executables with the same name in different folders.
- The library recognizes Windows aliases for protected paths and rechecks history before undoing a batch. Interrupted batches no longer block earlier undo operations.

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
