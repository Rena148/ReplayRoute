<div align="center">
  <br>
  <p>
    <img src="docs/brand/replayroute-icon.png" width="112" height="112" alt="Ícono de ReplayRoute">
  </p>
  <h1>ReplayRoute</h1>
  <p>
    <a href="README.md">English</a> · <b>Español</b>
  </p>
  <p>
    <b>Guarda el replay. Mantenlo ordenado.</b><br>
    Script Lua ligero para <b>OBS Studio en Windows de 64 bits</b> que organiza tus clips del búfer de repetición en carpetas por juego y funciona sin conexión.
  </p>
  <p>
    <a href="#versiones-y-descarga"><img alt="Versión 3.7.0" src="https://img.shields.io/badge/versi%C3%B3n-3.7.0-2563eb?style=flat-square"></a>
    <img alt="Plataforma: Windows x64" src="https://img.shields.io/badge/Windows_x64-OBS_Studio_(LuaJIT)-1e293b?style=flat-square">
    <a href="LICENSE"><img alt="Licencia: MIT" src="https://img.shields.io/badge/licencia-MIT-3a3a3a?style=flat-square"></a>
    <img alt="Sin telemetría · Offline" src="https://img.shields.io/badge/offline-sin_telemetr%C3%ADa-16a34a?style=flat-square">
  </p>
  <p>
    <a href="obs_replay_organizer.lua"><img alt="Ver obs_replay_organizer.lua" src="https://img.shields.io/badge/Ver-obs__replay__organizer.lua-2563eb?style=for-the-badge&logo=lua&logoColor=white" height="40"></a>
    <a href="https://github.com/Rena148/ReplayRoute/releases"><img alt="Ver versiones publicadas" src="https://img.shields.io/badge/Versiones-publicadas-334155?style=for-the-badge" height="40"></a>
  </p>
  <p>
    <sub>Solo necesitas <code>obs_replay_organizer.lua</code> para usarlo en OBS Studio · <a href="#versiones-y-descarga">Versiones y paquetes</a></sub>
  </p>
  <p>
    <a href="#características">Características</a> ·
    <a href="#versiones-y-descarga">Descarga</a> ·
    <a href="#inicio-rápido">Inicio rápido</a> ·
    <a href="#gestión-de-juegos-y-clips">Gestionar juegos</a> ·
    <a href="#comportamiento-y-límites">Comportamiento y límites</a> ·
    <a href="#pruebas">Pruebas</a> ·
    <a href="docs/GUIDE.es.md">Guía de usuario</a>
  </p>
</div>

## Características

ReplayRoute 3.7.0 organiza cada repetición que guarda OBS. Por defecto conserva el nombre del vídeo y lo coloca en una carpeta por juego, dentro de la ruta de grabaciones. Funciona sin conexión y sin instalar otra aplicación.

| Sección | Qué puedes hacer |
|---|---|
| **Inicio** | Comprobar el búfer, probar la detección y abrir la carpeta del último clip. |
| **Configuración** | Elegir destino, nombre y estructura de carpetas. Ajustar detección, exclusiones, idioma e inicio del búfer. |
| **Corregir y deshacer** | Mover un clip, recordar el destino para los siguientes o deshacer el último movimiento. |

## Versiones y descarga

- [Lua autónomo](https://github.com/Rena148/ReplayRoute/releases/download/v3.7.0/obs_replay_organizer.lua) o [ReplayRoute-3.7.0.zip](https://github.com/Rena148/ReplayRoute/releases/download/v3.7.0/ReplayRoute-3.7.0.zip) con [guía rápida](docs/START.md) y licencia.
- [ReplayRoute-3.7.0-source.zip](https://github.com/Rena148/ReplayRoute/releases/download/v3.7.0/ReplayRoute-3.7.0-source.zip) contiene el código, las guías y las pruebas del script. El desarrollo de ReplayRoute Library sigue en pausa.

[Versiones publicadas](https://github.com/Rena148/ReplayRoute/releases) · [Cambios](CHANGELOG.md) · [Guía completa](docs/GUIDE.es.md)

## Inicio rápido

1. Guarda `obs_replay_organizer.lua` en una carpeta fija con permiso de escritura. Cárgalo una sola vez en **Herramientas → Scripts → +**.
2. Activa **Búfer de repetición** en **Ajustes → Salida**, asigna una tecla a **Guardar repetición** en **Ajustes → Atajos** e inicia el búfer.
3. Guarda un clip en el juego. En **Inicio**, pulsa **Actualizar estado** y **Abrir carpeta del último clip**.

Si ya lo usas, [actualiza en la misma ruta](docs/GUIDE.es.md#carga-o-actualización). Conserva el estado y sus copias.

## Gestión de juegos y clips

- En **Configuración** elige **Juego y mes** y **Juego y número** para obtener, por ejemplo, `Valorant\2026-12\Valorant - 001.mkv`.
- Para jugar Valorant con KovaaK’s abierto, añade `fpsaimtrainer.exe, fpsaimtrainer-win64-shipping.exe` a **Ignorar aplicaciones**. Si usas una fuente de monitor, activa **Captura de pantalla (experimental)** y comprueba la detección con el juego a pantalla completa. Una exclusión solo afecta al nombre de la carpeta. OBS sigue grabando las mismas imágenes.
- Si un clip está en la carpeta equivocada, selecciona el archivo en **Corregir y deshacer** y escribe el nombre de la carpeta. **Recordar para próximos clips** aparece si se identificó el ejecutable. Pulsa también **Mover solo este clip** para corregir el archivo seleccionado.

## Comportamiento y límites

Los casos ambiguos se guardan en `Unclassified`. ReplayRoute mueve archivos en el mismo volumen local, comprueba su identidad y evita sobrescrituras. Conserva hasta 20 operaciones para deshacer. Consulta la [guía de recuperación](docs/GUIDE.es.md#recuperación) si hay un bloqueo. El historial guarda rutas y datos de verificación. Mantén copias independientes de tus vídeos.

## Pruebas

Modifica los módulos en `src/` y ejecuta `python build.py`. Sigue las [pruebas de integración](docs/GUIDE.es.md#comprobación-opcional) antes de generar los dos ZIP con `python build.py --release`.

[Licencia MIT](LICENSE) · ReplayRoute es independiente de OBS Studio.
