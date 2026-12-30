# Guía de ReplayRoute 3.7.0

[English](GUIDE.md) · [Español](#carga-o-actualización)

## Carga o actualización

En Windows x64 solo necesitas `obs_replay_organizer.lua` y OBS Studio. Usa una carpeta fija donde puedas escribir.

- **Primera instalación.** Abre **Herramientas → Scripts → +** y añade el Lua una sola vez. Busca **ReplayRoute 3.7.0** en la descripción.
- **Actualización.** Cierra OBS, guarda una copia del Lua y de todos los archivos `obs_organizer_state.json*`. Sustituye solo el Lua en su ruta actual y vuelve a abrir OBS. La cola de formato 2, las asociaciones de juegos y los ajustes guardados en OBS se siguen leyendo. Deja que terminen las operaciones pendientes antes de volver a otra versión.

Si antes guardabas por categoría, asigna esa tecla a **Guardar repetición** de OBS. ReplayRoute conserva el atajo de prueba. Un formato personalizado de nombres o carpetas se muestra como **Formato anterior (conservado)** hasta que elijas un formato nuevo. El cambio de cada selector es independiente. Los patrones heredados de sesión conservan su agrupación y los de categoría usan `Normal` para los guardados nuevos. Ya no hay editor libre, importación de perfiles, avisos ni reclasificación en lote. La app sigue en pausa.

## Primeros pasos

1. En **Ajustes → Salida** activa **Búfer de repetición** y en **Ajustes → Atajos** asigna **Guardar repetición**. Inicia el búfer.
2. En **Inicio**, pulsa **Probar detección**. Verás el ejecutable, el motivo y el destino estimado. La prueba no crea carpetas ni guarda vídeos. Para probar en pantalla completa, asigna una tecla a **ReplayRoute · Probar detección** y úsala con el juego en primer plano. Consulta el registro de scripts para leer el resultado.
3. Guarda una repetición con la tecla de OBS. Pulsa **Actualizar estado** para ver el último archivo verificado. **Abrir carpeta del último clip** abre su ubicación en el Explorador.
4. Si faltan datos para elegir el juego, busca el vídeo en `Unclassified`. Puedes corregirlo después.

## Configuración

| Ajuste | Cómo se usa |
|---|---|
| Destino | Déjalo vacío para seguir la ubicación donde OBS guardó el vídeo. Si eliges otra carpeta, usa el mismo volumen local. **Usar carpeta de grabación de OBS** restablece el destino automático. |
| Organizar por | **Juego** crea una carpeta por título. **Juego y mes** añade una subcarpeta como `2026-12`. |
| Nombre del clip | Conserva el nombre de OBS o añade al juego la fecha y hora o un número consecutivo. El contador es general y mantiene la extensión. Revisa el ejemplo al cambiar las opciones. |
| Iniciar búfer automáticamente | Solicita el inicio al cargar OBS o el script. Antes debes habilitar el búfer en OBS. |
| Crear carpetas de juegos automáticamente | Permite reconocer juegos nuevos y reutilizar una carpeta coincidente inequívoca. Al desactivarlo se usan las asociaciones conocidas. |
| Captura de pantalla (experimental) | Actívala si usas una fuente de monitor. El juego debe estar en primer plano, a pantalla completa y en el monitor capturado. |
| Ignorar aplicaciones | Escribe ejecutables separados por comas. Después de **Probar detección** también puedes pulsar **Ignorar este programa**. Para volver a incluirlo, quítalo de la lista. |
| Idioma | Automático, inglés o español. Reabre la ventana de Scripts para renovar las etiquetas. |

Con **Juego y mes** y **Juego y número**, el primer clip de una instalación nueva puede quedar en `Videos\Valorant\2026-12\Valorant - 001.mkv`. Si el nombre está ocupado, el script busca uno libre con un sufijo como ` (1)`. Mientras escribes un ajuste incompleto, sigue usando el último valor válido de ese campo.

## Juegos y detección

ReplayRoute revisa las fuentes visibles de la escena en programa, incluidos grupos y escenas anidadas. Da prioridad a una captura activa inequívoca. Una ventana capturada puede identificar un juego que ya conoce. Si hay dos capturas activas de juegos distintos y ninguna está excluida, guarda el vídeo sin clasificar.

**Ejemplo con Valorant y KovaaK’s.** Añade `fpsaimtrainer.exe, fpsaimtrainer-win64-shipping.exe` a las exclusiones. Si ambas capturas están activas, queda Valorant. También puede reconocer Valorant por el monitor capturado si activas la detección experimental y el juego cumple las condiciones. Si solo hay una captura excluida, queda sin clasificar. Las exclusiones afectan a la clasificación, sin ocultar ventanas ni modificar el vídeo.

Una coincidencia de pantalla completa válida tiene prioridad sobre un objetivo inactivo. Tras Alt‑Tab, una captura de juego reciente puede seguir siendo válida hasta 45 segundos si el proceso continúa abierto y la escena se mantiene. También se tienen en cuenta objetivos configurados y juegos conocidos en primer plano. Las coincidencias dudosas pueden requerir corrección. Los títulos locales de Steam y Epic se consultan en pequeños grupos al detectar fuentes pertinentes. El Lua funciona sin conexión.

## Corregir y deshacer

Elige un clip y escribe un nombre de carpeta simple, por ejemplo `Valorant`. Las dos primeras acciones se pueden usar juntas en este orden.

1. **Recordar para próximos clips** asocia el ejecutable a esa carpeta. Solo aparece si hay un ejecutable identificable y permitido. Mantiene intactos los archivos anteriores y la cola.
2. **Mover solo este clip** corrige únicamente el archivo seleccionado. Si el nombre incluye el juego, se conserva la fecha o el número de la captura original.

**Deshacer último movimiento** muestra el nombre del archivo. Verifica que sea el correcto. Puedes volver a pulsar para retroceder en orden, hasta 20 operaciones. Deshacer un movimiento mantiene la asociación guardada para el futuro. La opción se oculta si falta el clip, si cambió o si su ubicación anterior está ocupada. Si llega otra repetición mientras revisas la acción, actualiza el estado y comprueba el nombre otra vez.

## Recuperación

| Situación | Qué hacer |
|---|---|
| El búfer está detenido | Comprueba **Ajustes → Salida**, inicia el búfer y pulsa **Actualizar estado**. |
| Archivo en uso o unidad desconectada | Cierra el programa que lo bloquea o reconecta el disco. Los fallos temporales admiten hasta seis intentos. Después usa **Reintentar clips bloqueados**. |
| Destino incorrecto o en otra unidad | Cambia el destino en Configuración. En Corregir y deshacer, selecciona el archivo bloqueado y pulsa **Reintentar con destino actual**. El reintento normal conserva la ruta elegida al guardar. |
| No se pudo identificar el archivo al guardarlo | Abre el archivo en su ruta y comprueba que sea el correcto. Solo entonces usa **Confirmar archivo y reintentar**. Si la identidad conocida cambió, el script impide moverlo automáticamente. |
| No se pudo confirmar un movimiento | Revisa las dos ubicaciones. Conserva los archivos de estado y reintenta después de resolver el bloqueo. El script comprueba el destino antes de dar el movimiento por terminado. |
| Error de almacenamiento | Revisa espacio y permisos de la carpeta del Lua. Si aparece, usa **Reintentar guardar la cola**. Si la cola es ilegible, cierra OBS, guarda copias del estado y revisa el registro de scripts antes de restaurar una copia válida. |
| Regla antigua dañada | En Configuración aparece un campo de reparación. Usa una línea por juego, como `juego.exe = Juego`. Evita duplicados. |
| Referencias no disponibles | Reconecta el disco y actualiza. Quitar referencias del historial conserva los vídeos y elimina su seguimiento. Limpiar todas requiere confirmación. |

El estado `obs_organizer_state.json`, su copia `.bak` y el registro temporal `.intent` con su posible copia guardan rutas, operaciones y datos de verificación. Mantén estos archivos juntos y privados. Restaurar el JSON por sí solo no devuelve un vídeo a su ruta anterior. Conserva copias de tus grabaciones importantes. Las entradas antiguas pueden carecer de identidad o datos para deshacer.

## Comprobación opcional

Para desarrollo en Windows x64 usa Python de 64 bits y las DLL de OBS. Si OBS está en otra ruta, apunta `$env:OBS_BIN` a `bin\64bit`. Edita `src/` y ejecuta `python build.py` para ensamblar el script.

```powershell
python build.py --check
python tests/run_lua.py
python tests/run_lua.py tests/test_bindings.lua
Get-ChildItem tests -Filter 'test_*_v3.lua' | ForEach-Object { python tests/run_lua.py $_.FullName }
python -m unittest discover -s tests -p test_build.py -v
```

`python tests/portable_obs.py` crea una copia temporal de OBS con una escena de color y comprueba el panel, dos MKV y el registro. Con `ffprobe` disponible, también verifica los fotogramas. `python tests/benchmark_obs.py --idle 10 --saves 10 --runs 2` alterna cuatro sesiones para comparar el proceso de OBS con y sin el script. La prueba de carga usa un reloj simulado, 256 archivos temporales y hasta 10 000 registros. Ejecuta `python build.py --release` para crear los dos paquetes.

## Referencias de OBS

[Scripts y atajos](https://docs.obsproject.com/scripting) · [Búfer de repetición](https://docs.obsproject.com/reference-frontend-api) · [Parámetros de inicio para el modo portátil](https://obsproject.com/kb/launch-parameters)
