# Guía de ReplayRoute 3.0.0

[English](GUIDE.md) · [Español](#carga-o-actualización)

## Carga o actualización

1. Guarda `obs_replay_organizer.lua` en una carpeta fija con permisos de escritura. Es el único archivo que necesita OBS Studio en Windows de 64 bits.
2. En **OBS → Herramientas → Scripts**, pulsa **+** y elige el archivo. Verifica que aparezca **ReplayRoute 3.0.0**. Carga una sola copia.
3. Activa el **Búfer de reproducción** en **Ajustes → Salida** y asigna una tecla para guardar el replay en **Ajustes → Atajos**. Inicia el búfer.
4. Deja **Carpeta base** vacía para seguir la carpeta donde OBS guardó cada clip. Así, `C:\Videos\Replay.mkv` puede terminar en `C:\Videos\Rocket League\Replay.mkv`. Si eliges otra ruta, debe estar en el mismo volumen local. **Usar carpeta de grabación de OBS** elimina esa preferencia.
5. Guarda un replay dentro del juego. Pulsa **Actualizar estado** y, si está disponible, **Abrir carpeta del último clip** para verificar el video.

**Si vienes de la versión 2.x**, exporta los ajustes si tu versión lo permite y cierra OBS. Respalda el script, `obs_organizer_state.json` y su `.bak` si existen. Reemplaza solo el Lua en la misma ubicación y con el mismo nombre. La versión 3.0.0 admite la cola de formato 2 y los ajustes exportados por la 2.4.0. Las entradas antiguas pueden carecer de plantilla o datos para deshacer. Antes de volver a una versión anterior, revisa las operaciones pendientes y conserva una copia del estado actual. Restaurar un JSON antiguo no devuelve los videos a su ruta anterior.

## Novedades de la versión 3.0.0

Activa **Administrar juegos y ajustes** y elige una **Sección**. Puedes [guardar destacados](#atajos-y-avisos), [organizar por sesión](#nombres-y-carpetas), [comprobar la detección](#juegos-y-detección) y [revisar o deshacer movimientos](#clips-y-deshacer). La [biblioteca opcional](#biblioteca-opcional) permite organizar archivos anteriores fuera de OBS.

## Atajos y avisos

- Personaliza las tres categorías iniciales, `Highlights`, `Funny` y `Edit`. Recarga el script para actualizar sus nombres en **Ajustes → Atajos**.
- Busca **ReplayRoute** y asigna una tecla distinta a cada acción. Por ejemplo, puedes reservar F8 para el guardado normal de OBS, F9 para destacados, F10 para momentos graciosos y F11 para edición. Las teclas las eliges tú.
- Un atajo de categoría ya solicita guardar el replay. Espera a que OBS termine antes de guardar otro. La categoría se vincula al siguiente aviso de guardado durante un máximo de 15 segundos. Evita combinar dos atajos de guardado al mismo tiempo.
- El atajo **Probar detección** registra la fuente, el ejecutable, el motivo y una ruta de ejemplo cuando están disponibles. Úsalo dentro del juego y revisa el registro del script. La prueba no guarda videos ni crea carpetas.
- En **Avisos**, elige **Silencio** (predeterminado), **Sonido**, **Aviso de Windows** o **Solo errores**. Los avisos visuales dependen de Windows y podrían verse al capturar la pantalla. Para evitarlo, usa sonido o silencio.
- **Iniciar búfer automáticamente** solicita a OBS que lo active al arrancar. Configura primero la salida y comprueba el estado real del búfer.

## Nombres y carpetas

Deja ambas plantillas vacías para conservar el nombre de OBS y organizar por juego. Puedes activar **Subcarpetas por año y mes** cuando la plantilla de carpetas está vacía.

| Campo | Ejemplo | Variables disponibles |
|---|---|---|
| Plantilla de carpetas | `{game}/{category}/{date}` | `{game}`, `{category}`, `{date}`, `{year}`, `{month}`, `{session}` |
| Plantilla de nombre | `{game} - Clip {number}` | `{game}`, `{category}`, `{date}`, `{time}`, `{session}`, `{original}`, `{number}` |

Con esos ajustes, un destacado podría quedar en `Rocket League\Highlights\2026-12-19\Rocket League - Clip 007.mkv`. La vista previa usa un ejemplo. El nombre definitivo conserva la extensión y recibe un sufijo numérico si está ocupado.

- Separa hasta seis niveles con `/` e incluye `{game}`. Si omites `{category}`, los clips guardados con atajo de categoría usan una subcarpeta adicional. Si incluyes la variable, los guardados normales usan `Normal`.
- `{original}` excluye la extensión. La hora y la fecha son locales. El contador es general para todos los juegos.
- `{session}` usa la fecha, hora y número del primer clip. Una nueva sesión empieza al guardar otro juego, tras la **Pausa de sesión** entre clips (30 minutos por defecto, de 1 a 1440), al reiniciar el búfer, al cambiar el perfil de OBS o al recargar el script.
- **Actualizar el juego en el nombre al reclasificar** está activado por defecto. Si la plantilla original contenía `{game}`, `Unclassified - 007.mkv` puede convertirse en `Rocket League - 007.mkv` sin cambiar la fecha ni el contador. Desactívalo para conservar el nombre.

## Juegos y detección

ReplayRoute revisa las fuentes visibles de la escena de programa, incluidos grupos y escenas anidadas. **Captura de juego** puede identificar juegos nuevos. **Captura de ventana** reconoce juegos registrados. Tras un Alt-Tab, se recuerda hasta 45 segundos el último juego confirmado en esa fuente mientras siga abierto. Cambiar de escena u ocultar la fuente borra ese recuerdo.

Las reglas guardadas tienen prioridad. **Crear carpetas de juegos** reutiliza una carpeta coincidente única y, si hace falta, consulta títulos locales, metadatos y nombres conocidos. Como último recurso limpia sufijos del ejecutable. Guarda la regla tras el primer movimiento correcto.

- **Usar títulos locales de Steam y Epic** lee por lotes los manifiestos locales al cargar el script. Pulsa **Actualizar bibliotecas locales** tras instalar un juego. El índice usa la ruta de instalación y se mantiene en memoria. No modifica las reglas guardadas.
- En **Ignorar aplicaciones**, escribe nombres como `discord.exe, chrome.exe`. Una captura excluida o ambigua va a **Carpeta sin clasificar** (por defecto, `Unclassified`). El replay se conserva.
- **Captura de pantalla (experimental)** permite descubrir juegos a pantalla completa en bibliotecas reconocidas. La ventana activa debe coincidir con [el monitor identificado por OBS](https://github.com/obsproject/obs-studio/blob/master/plugins/win-capture/duplicator-monitor-capture.c). Usa el atajo de prueba para mantener el juego en primer plano.

## Clips y deshacer

### Corregir un clip

Filtra por **Estado**, fecha (`AAAA-MM-DD` o `AAAA-MM`), nombre, juego, categoría o fuente. El selector muestra 50 clips por página, del más reciente al más antiguo. Elige uno para ver su ruta y el motivo de la clasificación. Escribe la **Carpeta** y pulsa **Asignar al clip seleccionado**. También puedes usar **Seleccionar último clip movido** para revisar el último archivo completado.

### Revisar cambios de reglas

Para cambiar un juego, rellena **Ejecutable** y **Carpeta** y pulsa **Guardar regla y reclasificar**. Para editar varias reglas, abre **Juegos y detección**, busca una regla o edita **Lista de juegos** y pulsa **Aplicar lista y reintentar**. Usa una línea por ejecutable.

```text
rocketleague.exe = Rocket League
cs2.exe = Counter-Strike 2
```

Las reglas duplicadas o inválidas impiden guardar el borrador. Si hay clips afectados, revisa los movimientos, archivos no disponibles, conflictos de nombre y hasta tres rutas de ejemplo. Los filtros del selector no limitan el alcance de una regla.

| Acción | Resultado |
|---|---|
| **Aplicar a clips en seguimiento** | Guarda las reglas y pone en cola las reclasificaciones aplicables. |
| **Solo clips nuevos** | Guarda las reglas y conserva la ubicación de los clips anteriores para ese cambio. |
| **Cancelar vista previa** | Conserva las reglas guardadas y permite editar el borrador. |

Si cambia el conjunto de clips, vuelve a revisar la vista previa. **Finalizar seguimiento** deja en su sitio los clips automáticos de meses anteriores y los excluye de futuras reclasificaciones por reglas.

### Revertir movimientos

**Deshacer último movimiento** restaura un archivo. Para revertir un lote, elige una de hasta 20 **Operaciones recientes** y pulsa **Deshacer operación seleccionada**. Si un clip se movió varias veces, deshaz primero su movimiento más reciente. Las reglas se conservan.

ReplayRoute verifica la identidad de los videos y que las rutas anteriores sigan libres antes de empezar. Los archivos se mueven de uno en uno. Un bloqueo posterior puede dejar parte del lote en pausa. Corrige la causa y pulsa **Reintentar clips bloqueados**.

## Perfiles e idioma

Escribe un **Nombre de perfil** y pulsa **Guardar o reemplazar perfil**. Para recuperarlo, escribe el mismo nombre y pulsa **Cargar perfil**. Se guarda en `ReplayRoute-profile-Nombre.json`. **Exportar ajustes** utiliza `ReplayRoute-settings.json`. Ambos archivos se guardan en **Carpeta de ajustes** o junto al script si está vacía.

Cargar un perfil o importar ajustes reemplaza preferencias y reglas. Exporta primero las actuales si quieres recuperarlas. La cola, el historial, el contador, los atajos asignados en OBS y los videos quedan fuera. Reabre **Scripts** tras cambiar **Idioma**.

## Diagnóstico y recuperación

Pulsa **Actualizar estado** para ver los contadores. **Diagnóstico** muestra los títulos locales y eventos recientes. El historial conserva hasta 80 mensajes. Se mantienen hasta 500 clips automáticos recientes, con excepciones para archivos inaccesibles. Los clips sin resolver siguen en cola.

| Situación | Qué hacer |
|---|---|
| Archivo en uso | Espera hasta seis intentos con pausas crecientes. Libera el archivo y pulsa **Reintentar clips bloqueados**. |
| El origen cambió | Comprueba el video. Si OBS guarda otro replay con la misma ruta, ReplayRoute vuelve a detectar el juego para ese archivo. |
| Unidad desconectada | Reconéctala con la misma letra y actualiza el estado. Consulta **Clips y deshacer → Clips no disponibles**. Quitar referencias conserva los videos. La limpieza en grupo requiere confirmación. |
| Error al guardar la cola | Revisa permisos y espacio libre junto al script. Los movimientos se pausan. Conserva el JSON y su copia de respaldo si ambos son ilegibles. |

El script registra cada movimiento antes de ejecutarlo para poder recuperarlo al recargar. A partir de 1.000 entradas en la cola, puede aparecer un archivo temporal `obs_organizer_state.json.intent`. Si lo encuentras tras un cierre inesperado, consérvalo junto al JSON y su respaldo. Vuelve a abrir OBS para que ReplayRoute compruebe la operación antes de reorganizar los archivos. Guarda una copia independiente de tus videos importantes.

## Biblioteca opcional

Extrae el ZIP completo y abre `library/replayroute_library.pyw` con Python 3.12 o posterior y Tcl/Tk en Windows x64. Elige una carpeta para consultar estadísticas y buscar por juego o fecha de modificación. El juego se deduce de la primera subcarpeta.

Para mover grabaciones antiguas, cierra OBS, selecciona el `obs_organizer_state.json` correspondiente y revisa **Vista previa**. Los archivos protegidos permanecen en su sitio. **Deshacer lote** usa un historial independiente del script. Consulta la [guía de la biblioteca](../library/README.md#español).

## Comprobación opcional

Prueba un replay normal, otro con categoría y uno tras hacer Alt-Tab durante menos de 45 segundos con el juego abierto. Verifica las carpetas y reproduce los archivos.

Para desarrollar, edita `src/*.lua` y ejecuta `python build.py` para generar el Lua único. Con Windows, Python de 64 bits y OBS instalado, puedes probar sin tocar tus grabaciones.

```powershell
python build.py --check
python tests/run_lua.py
python tests/run_lua.py tests/test_bindings.lua
Get-ChildItem tests -Filter 'test_*_v3.lua' | ForEach-Object { python tests/run_lua.py $_.FullName }
python -m unittest discover -s library
```

Si OBS está en otra ruta, define `$env:OBS_BIN` con la carpeta `bin\64bit` de tu instalación. Las pruebas anteriores usan archivos temporales y simulan los eventos de OBS.

Para probar el búfer de OBS 33 con una escena de color, ejecuta `python tests/portable_obs.py`. Esta prueba abre una copia temporal de OBS con un perfil aislado, guarda un MKV y verifica la ruta. Necesitas espacio libre para copiar los archivos de la aplicación.

## Referencias de OBS

[Scripts y atajos](https://docs.obsproject.com/scripting) · [Búfer de reproducción](https://docs.obsproject.com/reference-frontend-api) · [Parámetros de inicio para el modo portátil](https://obsproject.com/kb/launch-parameters)
