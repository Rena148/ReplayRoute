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
    Script Lua ligero para <b>OBS Studio en Windows de 64 bits</b> que organiza tus clips del Búfer de Reproducción en carpetas por juego y funciona sin conexión.
  </p>
  <p>
    <a href="#versiones-y-descarga"><img alt="Versión 3.0.0" src="https://img.shields.io/badge/versi%C3%B3n-3.0.0-2563eb?style=flat-square"></a>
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

ReplayRoute 3.0.0 organiza los clips del búfer en Windows x64. Puedes empezar con el atajo habitual de OBS y personalizar el resto cuando lo necesites.

| Función | Qué puedes hacer |
|---|---|
| Detección | Reconocer juegos, consultar títulos locales de Steam y Epic, excluir aplicaciones y comprobar el monitor capturado. |
| Atajos | Guardar en tres categorías personalizables o probar la detección sin salir del juego. |
| Organización | Usar plantillas de nombre y carpeta, separar sesiones, ver un ejemplo y recibir avisos opcionales. |
| Correcciones | Buscar juegos, filtrar clips, revisar conflictos antes de aplicar reglas y deshacer hasta 20 operaciones. |
| Biblioteca opcional | Consultar estadísticas y organizar grabaciones antiguas con una [aplicación local bilingüe](library/README.md#español). |

## Versiones y descarga

Para utilizar ReplayRoute en OBS solo necesitas el [script de esta versión](obs_replay_organizer.lua). En GitHub abre el archivo y elige **Download raw file**. El ZIP completo incluye la biblioteca opcional, guías, pruebas y módulos de desarrollo.

[Versiones publicadas](https://github.com/Rena148/ReplayRoute/releases) · [Historial de cambios](CHANGELOG.md) · [Guía de la versión 3.0.0](docs/GUIDE.es.md#novedades-de-la-versión-300)

## Inicio rápido

1. Coloca `obs_replay_organizer.lua` en una carpeta fija con permisos de escritura. En OBS abre **Herramientas → Scripts → +** y selecciónalo.
2. Deja **Carpeta base** vacía para seguir la ruta de cada replay. Si eliges otra carpeta debe estar en el mismo volumen local.
3. Activa el búfer de reproducción en **Ajustes → Salida** y asígnale un atajo en **Ajustes → Atajos**. Busca **ReplayRoute** para asignar teclas diferentes a las categorías o al diagnóstico.
4. Inicia el búfer, guarda un replay dentro del juego y pulsa **Actualizar estado**. Puedes abrir la carpeta del último clip desde el panel.

Al actualizar, cierra OBS y respalda el script, `obs_organizer_state.json`, su `.bak` y el archivo `.intent` si existe. Sustituye el script conservando su nombre y ubicación. Carga una sola copia. Se admiten la cola de formato 2 y los ajustes de la versión 2.4.0.

## Gestión de juegos y clips

En **Administrar juegos y ajustes → Nombres y carpetas**, prueba `{game}/{category}/{date}` y `{game} - {number}`. Un destacado podría quedar en `Rocket League/Highlights/2026-12-19/Rocket League - 001.mkv`.

En **Juegos y detección**, añade reglas como `rocketleague.exe = Rocket League`. Si afectan a clips existentes, revisa los destinos antes de elegir **Solo clips nuevos** o **Aplicar a clips en seguimiento**. En **Clips y deshacer** puedes corregir un archivo individual, consultar el motivo de su clasificación y deshacer operaciones. [Ver instrucciones](docs/GUIDE.es.md#clips-y-deshacer).

Para organizar grabaciones antiguas, abre [ReplayRoute Library](library/replayroute_library.pyw) con Python 3.12 o posterior y Tcl/Tk. Vincula el archivo de estado de la instalación correcta y cierra OBS antes de mover clips. La aplicación protege las rutas en seguimiento y guarda su propio historial. [Guía de la biblioteca](library/README.md#español).

## Comportamiento y límites

- Los clips ambiguos o excluidos van a `Unclassified`. Tras un Alt-Tab, el juego confirmado puede recordarse hasta 45 segundos mientras siga abierto en la misma escena.
- El script comprueba la identidad del archivo antes de reintentar movimientos y evita sobrescrituras. Los clips de versiones anteriores pueden carecer de identidad o plantilla.
- Los lotes se procesan archivo por archivo. Un bloqueo puede interrumpirlos. Si una unidad está desconectada, conserva sus referencias y reintenta cuando esté disponible. El registro de la cola no contiene copias de los videos.
- Cada atajo de categoría espera el siguiente aviso de guardado de OBS durante 15 segundos. Espera a que termine antes de pedir otro. Los avisos visuales podrían verse en Captura de pantalla. El modo predeterminado es silencioso.

## Pruebas

Edita los módulos de `src/` y ejecuta `python build.py` para regenerar el script único. Consulta las [pruebas de integración y del búfer real](docs/GUIDE.es.md#comprobación-opcional). Genera el paquete en `dist/` con `python build.py --release`.

[Licencia MIT](LICENSE) · ReplayRoute es un proyecto independiente de OBS Studio.
