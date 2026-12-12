# Guía de usuario de ReplayRoute

[English](GUIDE.md) · [Español](#carga-o-actualización)

## Carga o actualización

En **OBS → Herramientas → Scripts**, agrega `obs_replay_organizer.lua` o selecciona el script existente y pulsa **Recargar (`↻`)**. La descripción debe mostrar **ReplayRoute 2.4.0**.

Conserva el nombre del archivo y su ubicación al actualizar. Usa una carpeta con permisos de escritura. Los clips ambiguos se guardan en `Unclassified` de forma predeterminada.

## Novedades de la versión 2.4.0

### Carpeta automática y diagnóstico

Deja **Carpeta base** vacía para usar la carpeta donde OBS guarda cada replay. Por ejemplo, si OBS crea `C:\Videos\Replay.mkv`, un clip de Rocket League puede terminar en `C:\Videos\Rocket League\Replay.mkv`. El archivo original de cada entrada determina su ubicación aunque cambies de perfil. Para elegir otra carpeta, selecciona una ruta local en el mismo volumen. **Usar carpeta de grabación de OBS** borra la ruta personalizada. Las rutas guardadas explícitamente se conservan al actualizar.

**Probar detección** muestra el ejecutable, el motivo y la ruta prevista sin crear carpetas ni mover clips. Comprueba el volumen, pero los permisos de escritura se comprueban al mover. **Reintentar clips bloqueados** vuelve a poner esos clips en cola sin aplicar el borrador de reglas. Si una unidad se desconecta, se conserva el seguimiento. La limpieza exige que Windows confirme la ausencia del archivo y que la carpeta que lo contenía esté disponible.

### Unidades desconectadas

**Unidad desconectada** indica qué unidad falta y cuántos clips esperan. En **Administrar juegos y ajustes → Clips no disponibles** puedes revisar las rutas. Las entradas quedan fuera de la lista de reclasificación y de los reintentos mientras el origen siga inaccesible. Para recuperarlas, reconecta la unidad con la misma letra, pulsa **Actualizar estado** y, si corresponde, **Reintentar clips bloqueados**.

**Quitar del historial** olvida la referencia elegida. **Limpiar clips no disponibles** requiere una segunda pulsación para confirmar. Si la lista cambia, revisa el nuevo total antes de confirmar. Ambas acciones conservan los archivos de video. Los movimientos interrumpidos mantienen su registro de recuperación.

### Nombres y captura de pantalla

Para juegos nuevos tienen prioridad las reglas y las carpetas existentes. Cuando el ejecutable está disponible en primer plano, el script consulta sus metadatos locales y acepta un título coherente con el juego. También reconoce nombres internos como `r5apex.exe` y `DungeonCrawler.exe`. Si nada coincide, utiliza el nombre limpio del ejecutable. El juego queda registrado tras el primer movimiento exitoso.

Activa **Captura de pantalla (experimental)** solo si la necesitas. El descubrimiento exige una fuente de pantalla visible, una ventana que cubra el monitor y un juego conocido o una ruta de biblioteca reconocida. Excluye aplicaciones comunes. La ventana activa podría pertenecer a otro monitor. Al pulsar el botón de prueba OBS puede quedar en primer plano, así que verifica también con el atajo del replay dentro del juego.

### Nombres de archivo, correcciones y ajustes

- Deja **Plantilla de nombre** vacía para preservar el nombre de OBS. Prueba `{game} - {date} {time}` o `{game} - Clip {number}`. También puedes incluir `{original}` sin extensión. La fecha y hora son locales, el contador es general y la extensión se conserva. La plantilla se fija al encolar un replay nuevo. Un nombre ocupado recibe un sufijo.
- En **Administrar juegos y ajustes**, usa **Seleccionar último clip movido** para reclasificarlo. **Deshacer último movimiento** devuelve el archivo a su ruta anterior, incluso después de reiniciar OBS. Comprueba su identidad, tamaño y marcas de tiempo. Si cambió o la ruta original está ocupada, se detiene. Las reglas aprendidas permanecen. Los movimientos anteriores a 2.4.0 carecen de identificador para deshacer.
- **Idioma** permite seguir a OBS o elegir inglés o español. Reabre Scripts para actualizar todas las etiquetas.
- **Exportar ajustes** guarda `ReplayRoute-settings.json` en la carpeta de ajustes o junto al script si está vacía. **Importar y reemplazar ajustes** sustituye las preferencias y reglas guardadas. Exporta primero tus preferencias actuales si quieres recuperarlas. Comprueba la ruta personalizada al cambiar de equipo. La cola, el historial, el contador y los videos quedan fuera del archivo.
- El seguimiento automático conserva hasta 500 clips recientes y protege las entradas inaccesibles. Los anteriores disponibles pasan a completados al recibir más clips automáticos. Esto no borra videos. La cola de clips sin resolver no se recorta.

## Reglas y reclasificación

### Carpetas automáticas para juegos nuevos

La opción **Auto-create game folders** viene activada por defecto. Abre un juego con una fuente **Game Capture** visible y guarda un replay. Si OBS identifica `newgame.exe`, ReplayRoute elimina sufijos técnicos comunes (`-win64-shipping`, `_dx12`, etc.), reutiliza una subcarpeta coincidente única si ya existe en **Base folder**, o crea una carpeta nueva con el nombre limpio y añade la regla a tu lista después de mover el clip. Si ya tienes una regla explícita para ese ejecutable, se usa tu carpeta configurada.

Una ventana desconocida en primer plano o una captura de **Window Capture** normal no registran juegos nuevos automáticamente. Capturas en conflicto o nombres de ejecutable inseguros van a tu carpeta `Unclassified`. Los nombres automáticos están limitados a 120 bytes.

Abre **Manage games and settings** para editar reglas o reclasificar clips. Los clips en seguimiento se conservan entre recargas. Para ver juegos aprendidos mientras la ventana de Scripts estaba abierta, pulsa **Refresh status**. Si estabas editando la lista, aplica primero tu borrador: ReplayRoute combina tus cambios con los juegos aprendidos mientras editabas.

Cada regla asocia un ejecutable a un único nombre de carpeta:

```text
newgame.exe = My Game
```

Usa **Executable** y **Folder** y pulsa **Save rule and reclassify**. Para modificar varias reglas a la vez, edita **Game list** y pulsa **Apply game list and retry**. Ambas acciones validan el borrador antes de guardarlo; hasta entonces los replays nuevos siguen usando las reglas guardadas. Si hay líneas inválidas o duplicadas, se conservan las reglas anteriores. Al recargar el script se descartan borradores no aplicados. Las subcarpetas vacías que queden dentro de **Base folder** tras reclasificar clips se eliminan automáticamente (tu carpeta original de clips y `Unclassified` nunca se borran).

Selecciona un clip en **Clip to reclassify** para autocompletar su ejecutable cuando esté disponible. Escribe una carpeta y pulsa **Assign to selected clip** para mover únicamente ese clip. El selector muestra 50 elementos por página, del más reciente al más antiguo; usa el botón de página para ver clips anteriores.

Si borraste manualmente de tu disco clips en estado `unclassified` o `auto_routed`, ReplayRoute los quita automáticamente de **Clip to reclassify** y del conteo al abrir **Scripts**, expandir **Manage games and settings**, pulsar **Refresh status** o pulsar **Apply game list and retry** (siempre que **Base folder** siga disponible).

Pulsa **Apply game list and retry** después de corregir una ruta, permisos o regla bloqueada.

## Detección del juego

ReplayRoute revisa las fuentes visibles de **Game Capture** y **Window Capture** en la escena de programa actual, incluidos grupos y escenas anidadas. Un hook activo de Game Capture identifica el ejecutable incluso en pantalla completa. Un Window Capture vivo puede identificar un juego que ya esté en tu lista. Si dos capturas visibles apuntan a juegos distintos, el clip va a `Unclassified`.

Si Game Capture pierde el hook al hacer Alt-Tab, ReplayRoute recuerda el último ejecutable confirmado en esa fuente durante 45 segundos. Solo consulta la lista de procesos de Windows cuando un replay guardado necesita usar ese respaldo. Cambiar la escena de programa u ocultar la fuente borra el juego recordado. Sin hook vivo, una captura configurada por ventana específica en Game Capture sigue aportando un candidato incluso en fuentes sin señal de hook. Cualquier desacuerdo entre candidatos o con un juego conocido en primer plano deja el clip sin clasificar. Un juego conocido en primer plano puede identificar el clip cuando no hay otro candidato de captura.

La lista de juegos empieza vacía. El primer movimiento correcto de un juego detectado crea su regla.

## Protección de archivos

El movimiento nativo nunca permite sobrescribir un archivo ya existente en el destino. Los conflictos de nombre se resuelven añadiendo sufijos numéricos, y la llamada nativa rechaza el reemplazo si aparece otro archivo entre la comprobación y el movimiento.

La cola registra la intención antes de mover, por lo que una interrupción tras renombrar puede reconciliarse al recargar. Las entradas se guardan en `obs_organizer_state.json`, con respaldo `.bak`, junto al script. Conserva estos archivos si actualizas o cambias de carpeta el script.

Los archivos bloqueados reciben hasta seis reintentos con pausas crecientes. Los errores permanentes quedan en estado `blocked` para revisión manual. Antes de mover, ReplayRoute verifica que origen y destino estén en el mismo volumen local, incluidos puntos de montaje dentro de una misma letra de unidad.

Si falla el guardado de la cola JSON, los movimientos se pausan. Si tanto el archivo principal como el respaldo quedan ilegibles, se conservan intactos para que puedas inspeccionarlos sin sobrescribirlos. Repara el archivo y recarga el script.

La cola no es una copia de seguridad de video: no repara grabaciones inconclusas de OBS, no vigila cada cambio externo en disco ni protege ante fallos de hardware.

## Estado e historial

Pulsa **Refresh status** para ver el estado del Búfer de reproducción, los contadores (`Pending`, `Blocked`, `Unclassified`, `Auto-routed`) y los eventos recientes. **Script Log** también muestra los mensajes de la sesión. No hay temporizadores continuos refrescando la interfaz en segundo plano.

El inicio automático del Búfer de reproducción solo se solicita cuando está activado en opciones, comprobando después su estado real. Activa y configura primero el Búfer de reproducción en **OBS → Ajustes → Salida**.

El historial conserva hasta 80 mensajes y 100 registros completados recientes. Abre **Manage games and settings** para consultar el historial reciente. Si los clips auto-clasificados de meses anteriores ya están en su carpeta final, usa **Finish tracking** para marcarlos como completados sin mover archivos y evitar que futuros renombrados de reglas los muevan. Esta acción manual omite los clips del mes actual, los bloqueados y los no clasificados.

## Comprobación inicial

1. Abre un juego con **Game Capture → Capturar cualquier aplicación a pantalla completa** visible en tu escena activa.
2. Guarda un replay y comprueba la carpeta, reproducción y ejecutable mostrados con **Refresh status**.
3. Con el juego aún abierto, haz Alt-Tab a otra ventana y guarda un segundo replay dentro de los primeros 45 segundos; confirma que ambos clips terminan en la carpeta del mismo juego.

## Cómo revertir una actualización

Cierra OBS, restaura tu copia de respaldo de `obs_replay_organizer.lua` con su nombre original y vuelve a abrir OBS. Conserva `obs_organizer_state.json` si aún tiene clips pendientes o sin resolver. No uses el script antiguo de PowerShell al mismo tiempo sobre los mismos clips.

## Referencias de implementación

- [OBS scripting](https://docs.obsproject.com/scripting)
- [OBS JSON settings API](https://docs.obsproject.com/reference-settings)
- [OBS Game Capture implementation](https://github.com/obsproject/obs-studio/blob/master/plugins/win-capture/game-capture.c)
