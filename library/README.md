# ReplayRoute Library 3.0.0

[Español](#español) · [English](#english)

## Español

Esta aplicación de escritorio opcional permite organizar grabaciones anteriores. El script de OBS sigue funcionando por sí solo. La biblioteca necesita Windows x64 y Python 3.12 o posterior con Tcl/Tk. Usa la biblioteca estándar de Python y funciona sin conexión.

1. Extrae el ZIP completo y abre **replayroute_library.pyw** con Python. Desde la raíz del proyecto también puedes ejecutar el comando que aparece más abajo. Pulsa **ES** para cambiar al español.
2. Pulsa **Elegir biblioteca** y selecciona la carpeta local que contiene las grabaciones. El análisis incluye subcarpetas. Verás el número de clips, juegos, espacio ocupado, vídeos sin clasificar y vídeos protegidos. Los totales reflejan los filtros actuales. No se analiza el contenido del vídeo.
3. Comprueba que la ruta de estado que aparece debajo de la biblioteca corresponde a la copia del script que utilizas. Si hace falta, pulsa **Estado de OBS…** y elige el archivo **obs_organizer_state.json** que está junto al script instalado. Sin un estado legible y compatible, puedes consultar los clips y abrir sus carpetas. La aplicación nunca modifica el estado de OBS.
4. Busca por nombre o juego y filtra por estado o fecha de modificación local. La fecha acepta año, año y mes o fecha completa, por ejemplo **2026**, **2026-12** o **2026-12-19**. El juego se deduce de la primera subcarpeta. Los archivos en la raíz, en **Unclassified** o en **Sin clasificar** cuentan como clips sin clasificar. Con diseños de carpetas personalizados, la primera subcarpeta puede representar otra cosa.
5. Cierra OBS antes de mover archivos. Selecciona varios clips de la misma página con **Ctrl** o **Mayús**. Escribe o elige una carpeta de juego y activa **Agrupar por mes** si quieres añadir una subcarpeta **AAAA-MM**. Pulsa **Vista previa** y revisa las rutas antes de confirmar. La aplicación conserva los nombres y añade sufijos numéricos cuando hay coincidencias. Al cancelar, los archivos se quedan en su sitio.
6. **Deshacer lote** muestra el último lote de esta biblioteca que puedes revertir. Revisa la vista previa y confirma. Puedes repetir la operación para los últimos 20 lotes. El historial se guarda localmente en **%LOCALAPPDATA%\ReplayRoute\library.sqlite3** e incluye rutas y datos de identificación, sin copias de los vídeos.

El estado **Protegido** indica que ReplayRoute tiene una referencia a la ruta en la cola o el historial de movimientos, o que el archivo tiene varios enlaces físicos o carece de un identificador utilizable. Gestiona esos clips desde OBS. Si hay un movimiento pendiente en **obs_organizer_state.json.intent**, deja que OBS termine la recuperación y actualiza la biblioteca. Se omiten los enlaces simbólicos, los puntos de unión y las carpetas inaccesibles. Los movimientos se limitan al mismo volumen local. Un bloqueo, un destino que se ocupa después de la vista previa o un cambio de identidad pueden detener un lote. Los movimientos ya completados quedan disponibles para deshacer. Las carpetas vacías se conservan.

## English

This optional desktop app organizes older recordings. The OBS script runs independently. The library needs Windows x64 and Python 3.12 or later with Tcl/Tk. It runs offline using the Python standard library.

1. Extract the full ZIP and open **replayroute_library.pyw** with Python. You can also run the command below from the project root. Select **EN** to switch to English.
2. Select **Choose library** and choose the local recordings folder. The scan includes subfolders. Counts show the clips, games, disk usage, unclassified videos and protected videos matching the current filters. The app does not analyze video content.
3. Check that the state path below the library belongs to the installed script you use. If needed, select **OBS state…** and choose **obs_organizer_state.json** next to that script. Without a readable, compatible state file, you can browse and open folders. The app never writes to OBS state.
4. Search by name or game and filter by status or local modification date. Dates accept a year, year and month, or full date, such as **2026**, **2026-12** or **2026-12-19**. Game names come from the first subfolder. Files in the root, **Unclassified** or **Sin clasificar** count as unclassified. In custom folder layouts, the first subfolder might represent something else.
5. Close OBS before moving clips. Use **Ctrl** or **Shift** to select clips on the same page. Enter or choose a game folder and optionally select **Group by month** to add a **YYYY-MM** subfolder. Select **Preview** and review all paths before confirming. The app keeps filenames and adds numeric suffixes for collisions. Canceling leaves files in place.
6. **Undo batch** displays the latest reversible batch for this library. Review the preview and confirm. Repeat to undo up to 20 batches. The local history at **%LOCALAPPDATA%\ReplayRoute\library.sqlite3** stores paths and file identifiers. It contains no video backups.

**Protected** indicates that ReplayRoute tracks a path in its queue or move history, or the file has multiple hard links or lacks a usable identifier. Manage tracked clips from OBS. If **obs_organizer_state.json.intent** holds a pending move, allow OBS to finish recovery and refresh the library. The scan skips symlinks, junctions and inaccessible folders. All moves stay on one local volume. File locks, a destination becoming occupied after preview or a changed file identity can stop a batch. Completed moves remain available for undo. Empty folders stay in place.

## Inicio / Launch

~~~powershell
python library/replayroute_library.pyw
~~~

## Pruebas / Tests

~~~powershell
python -m unittest discover -s library -v
~~~
