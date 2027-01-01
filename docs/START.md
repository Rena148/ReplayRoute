# ReplayRoute 3.7.1 · OBS Studio · Windows x64

## Español

ReplayRoute puede mover el clip en cuanto OBS avisa del guardado. Si usas otro complemento que abre la ruta original, comprueba ambos con una repetición de prueba.

1. Extrae el ZIP en una carpeta aparte. Si es tu primera instalación, guarda `obs_replay_organizer.lua` en una carpeta fija con permiso de escritura.
2. Si ya lo usas, cierra OBS y haz una copia del Lua anterior y de todos los archivos `obs_organizer_state.json*`. Sustituye solo el Lua en su ruta habitual y vuelve a abrir OBS. Si es la primera instalación, cárgalo una vez en **Herramientas → Scripts → +**.
3. Activa **Búfer de repetición** en **Ajustes → Salida**. Asigna una tecla a **Guardar repetición** en **Ajustes → Atajos** e inicia el búfer.
4. Guarda una repetición en el juego. En **Inicio** pulsa **Actualizar estado** y **Abrir carpeta del último clip**.

En **Configuración**, **Corregir tiempo del último fotograma** viene desactivado. Si lo activas, se aplica a repeticiones nuevas en MP4 compatibles a 120 FPS. Solo ajusta la última marca de presentación si detecta un salto final. Conserva el audio, los fotogramas clave y los fotogramas B. Deshacer un movimiento mantiene ese ajuste.

Por defecto `Videos\Replay.mkv` puede quedar en `Videos\Valorant\Replay.mkv`. **Configuración** permite cambiar el nombre y el destino dentro del mismo volumen local. Si usabas un atajo de categoría, asigna la tecla a **Guardar repetición** de OBS. Los formatos personalizados anteriores se conservan hasta que elijas otro.

Usa **Probar detección** para ver el destino sin guardar. Si utilizas captura de monitor, activa **Captura de pantalla (experimental)** y asigna una tecla a **ReplayRoute · Probar detección** en **Ajustes → Atajos**. Púlsala con el juego a pantalla completa y consulta el registro de scripts. En **Ignorar aplicaciones** puedes escribir `fpsaimtrainer.exe, fpsaimtrainer-win64-shipping.exe` para excluir KovaaK’s. Las exclusiones solo afectan a la clasificación.

En **Corregir y deshacer**, elige el archivo y escribe la carpeta del juego. **Recordar para próximos clips** solo cambia el destino futuro. **Mover solo este clip** corrige el archivo elegido. Si hay un bloqueo, revisa el mensaje antes de reintentar. Conserva los archivos de estado y copias independientes de tus vídeos.

## English

ReplayRoute can move a clip as soon as OBS reports the save. If another plugin opens the original file path, check both plugins with a test replay.

1. Extract the ZIP to a separate folder. For a first install, keep `obs_replay_organizer.lua` in a permanent writable folder.
2. Upgrading? Close OBS and back up the existing script and all `obs_organizer_state.json*` files. Replace only the Lua file in its current location, then reopen OBS. On a first install, add the Lua file once under **Tools → Scripts → +**.
3. Enable **Replay Buffer** under **Settings → Output**. Assign **Save Replay** under **Settings → Hotkeys** and start the buffer.
4. Save a replay in game. On **Home**, click **Refresh status** and **Open last clip folder**.

In **Settings**, **Correct last frame timing** is off by default. If enabled, it applies to new compatible 120 FPS MP4 replays. It adjusts only the last presentation timestamp when a final gap is detected. Audio, keyframes and B-frames stay intact. Undoing a move keeps this adjustment.

By default `Videos\Replay.mkv` can become `Videos\Valorant\Replay.mkv`. **Settings** lets you change the name and destination on the same local volume. If you used a category shortcut, assign that key to **Save Replay** in OBS. Existing custom formats stay active until you choose another one.

Use **Test detection** to preview the destination without saving. For a monitor source, enable **Display Capture (experimental)** and bind **ReplayRoute · Test detection** under **Settings → Hotkeys**. Press that key in full screen and check the script log. Enter `fpsaimtrainer.exe, fpsaimtrainer-win64-shipping.exe` in **Ignore apps** to exclude KovaaK’s. Exclusions only affect classification.

In **Fix and undo**, select a file and enter the game folder. **Remember for future clips** changes the destination for subsequent saves only. **Move only this clip** corrects the selected file. If a move is blocked, read the message before retrying. Keep all state files and independent video backups.
