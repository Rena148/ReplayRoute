# OBS 33 · 1080p120 · NVENC H.264

## Español

### Resultados de la 3.7.1

**Rocket League.** Dos rondas de cuatro pasadas de 120 s, primero en el orden de la tabla y luego en sentido inverso. Se reprodujo el mismo tramo de una repetición local con la misma cámara. Se excluyó y repitió una pasada de la 3.7.0 porque coincidió con la verificación de vídeo de la prueba anterior. Los ocho ensayos válidos sumaron 345.358 intervalos del juego.

| Condición | FPS medios | 1 % bajo por ronda | 1 % bajo combinado | 0,1 % bajo combinado | Peor intervalo del juego en los 2 s siguientes a cada solicitud |
|---|---:|---:|---:|---:|---:|
| Juego solo | 359,79 | 216,8 / 220,5 | 218,5 | 139,2 | 4,61 ms¹ |
| OBS sin ReplayRoute | 359,67 | 215,1 / 205,6 | 209,7 | 128,4 | 5,06 ms |
| OBS + 3.7.0 | 359,77 | 211,5 / 210,1 | 210,8 | 142,1 | 6,49 ms |
| OBS + 3.7.1 | 359,76 | 214,9 / 200,0 | 206,4 | 141,6 | 4,83 ms |

¹ En el juego solo se compararon los mismos segundos sin guardar. Se usó PresentMon 2.6.1 con `msBetweenPresents` del proceso del juego. Los FPS bajos se calculan dividiendo 1.000 entre el tiempo medio en ms del 1 % o 0,1 % más lento de los fotogramas. Para el resultado combinado se agruparon los intervalos de las dos rondas. Con solo dos pasadas por condición y medias cercanas a 360 FPS, las diferencias pequeñas requieren cautela.

OBS 33.1.0 capturó la ventana de 1568 × 1080 centrada, sin estirarla, con salida de 1920 × 1080 a 120 FPS. Se usó una RTX 3060 Ti con NVENC H.264, CQP 23, P5 HQ, una pasada, dos fotogramas B y búfer de 120 s. Hubo tres solicitudes por pasada con OBS. Se midió hasta observar el archivo en la carpeta del juego, incluido el tiempo de escritura de OBS y el sondeo de unos 10 ms. Se usó una regla explícita para el juego, sin búsqueda de manifiestos.

| Solicitud | 3.7.0, rondas 1 / 2 | 3.7.1, rondas 1 / 2 |
|---|---:|---:|
| 40 s | 683 / 658 ms | 483 / 458 ms |
| 77 s | 908 / 942 ms | 733 / 758 ms |
| 114 s | 1.167 / 1.208 ms | 1.042 / 1.042 ms |
| Mediana de los seis guardados | 925 ms | 746 ms |

El tiempo mediano bajó un 19,4 %. En las seis pasadas con OBS hubo cero omisiones de codificación y cero retrasos de renderizado. Se decodificaron los 18 MP4 y se verificó el destino de los 12 gestionados por ReplayRoute. Con la corrección desactivada, el intervalo final fue de 25 ms en 0/6 clips con OBS solo, 6/6 con la 3.7.0 y 3/6 con la 3.7.1. Los tres clips de cada pasada compartían el resultado. El último intervalo del archivo y las omisiones del codificador son medidas distintas.

**Ensayo sintético independiente.** Diez sesiones de 1.805 s con 60 MP4 decodificados. La mediana de entrega bajó de 798 a 583 ms. Una sesión con la 3.7.1 registró 7.624 omisiones sin retrasos de renderizado, ninguna en los dos segundos posteriores a las solicitudes. En una prueba posterior de carga breve, al saturar NVENC hubo 1.481 omisiones antes del guardado tanto con OBS solo como con la 3.7.1. Falta telemetría por segundo del incidente original para atribuirle una causa. En el caso D se activó el ajuste opcional y los 12 clips terminaron con intervalos regulares.

### Reproducir el ensayo sintético

El comparador crea perfiles portátiles temporales. Reproduce un patrón de movimiento calculado localmente y pulsos sintéticos en dos pistas AAC. No captura pantalla, cámara, micrófono ni sonido del equipo. Necesita Windows x64, Python de 64 bits, OBS 33 con NVENC, NVML, FFmpeg y FFprobe en PATH. Usa un disco con al menos 27 GiB libres para seis guardados. Solo se conserva el archivo JSONL de resultados.

Guarda el Lua oficial de la 3.7.0 en otra carpeta. Su SHA-256 debe coincidir con el de la publicación. Desde la raíz del proyecto, elige un archivo de salida nuevo y ejecuta las dos rondas en orden inverso. Las sesiones duran 1805 segundos cada una más el arranque y la decodificación. Cada una usa un búfer de 120 s y 4096 MB. Cierra otras instancias de OBS antes de medir para evitar que compitan por la GPU.

```powershell
python tests/performance/compare.py --baseline ../3.7.0/obs_replay_organizer.lua --order ABCDDCBA --output mediciones.jsonl
```

| Caso | Escena y scripts |
|---|---|
| A | Solo OBS y la sonda común |
| B | OBS con la 3.7.0 publicada |
| C | OBS con la 3.7.1 sin especificar la opción de tiempo |
| D | 3.7.1 con el ajuste de tiempo activado |
| E | 3.7.1 predeterminada y FPSDual con directo RTMP a 60 FPS a un receptor de este equipo |

El caso E es opcional. Requiere una copia de confianza de `FPSDual.lua` en la raíz, independiente de los paquetes de ReplayRoute. Para incluirlo usa `--order ABCDEEDCBA`. Solo transmite el patrón temporal a `127.0.0.1`. El receptor cuenta marcas de decodificación de vídeo y paquetes de audio. Para una calibración corta añade `--seconds 14 --saves 2`. En esa modalidad el búfer no llega a llenarse. Para parar entre sesiones crea un archivo vacío con la extensión `.stop` en vez de `.jsonl`.

La prueba mide OBS y el uso global de GPU. La sonda comprueba el archivo cada 10 ms aproximadamente. El tiempo hasta observarlo incluye el sondeo y la planificación de OBS. Las ventanas de dos segundos empiezan al solicitar cada guardado. Los retrasos de renderizado y las omisiones de codificación pueden coincidir y se analizan por separado. La escena sin juego debe producir archivos en `Unclassified`. El ensayo verifica el movimiento, el historial, las marcas de presentación y la decodificación completa. No mide los FPS del juego ni la sincronía perceptiva. Revisa `remaining_gaps` en D y `stream.cadence_ok` en E aunque el proceso termine correctamente.

Para investigar un arranque con omisiones, usa `--seconds 130 --saves 1` y revisa `before_first_request`. El campo `counter_changes` conserva el segundo de cada incremento de los contadores. Cada segundo se identifica por su inicio y la primera muestra corresponde al segundo cero. Los intervalos finales de 8,333 y 8,334 ms representan un paso normal de 120 FPS por el redondeo de FFprobe.

Para una comprobación rápida usa `--order ACB --seconds 24 --saves 1`. Con un solo guardado y menos de 130 s se pide el clip ocho segundos antes del final. El reloj empieza tras unos seis segundos de calentamiento. Los campos `markers`, `from_start_to_request` y `from_start_to_stop` incluyen también el arranque del búfer. Los tiempos negativos corresponden al calentamiento. La traza `gpu_trace` toma muestras cada medio segundo de los motores de vídeo, las sesiones de NVENC, la frecuencia y el estado de energía de la primera GPU NVIDIA. Son datos globales. Los valores no disponibles aparecen como `null`.

### Ensayo opcional de carga

Ejecuta estos comandos por separado con el equipo libre. El segundo añade dos copias portátiles de OBS que codifican el patrón en memoria. Pide detenerlas a los 7 s (`--load-seconds`), aunque la cola puede tardar más en vaciarse. Puede saturar NVENC y causar repeticiones de imagen deliberadamente. El programa exige que no haya sesiones de NVENC activas al comenzar cada caso. No lo uses durante una grabación o un directo.

```powershell
python tests/performance/contention.py --extra 0 --order CA --output sin-carga.jsonl
python tests/performance/contention.py --extra 2 --order AC --output con-carga.jsonl
```

Cada caso mide 30 s y pide un clip en el segundo 22. Compara las omisiones anteriores a la solicitud con el total. Comprueba en `gpu_trace` que la carga adicional realmente coincidió con los incrementos y terminó antes de guardar. Descarta ensayos con `error`. Reproducir el síntoma permite evaluar una posible causa. Para atribuir un incidente pasado se necesita telemetría del propio incidente.

## English

### 3.7.1 results

**Rocket League.** Two rounds of four 120 s runs, first in table order and then in reverse. Each run used the same segment of a local replay and the same camera. One 3.7.0 run overlapped with video verification from the previous test and was excluded and repeated. The eight valid runs covered 345,358 game frame intervals.

| Condition | Average FPS | 1% low by round | Pooled 1% low | Pooled 0.1% low | Worst game frame time within 2 s of a request |
|---|---:|---:|---:|---:|---:|
| Game only | 359.79 | 216.8 / 220.5 | 218.5 | 139.2 | 4.61 ms¹ |
| OBS without ReplayRoute | 359.67 | 215.1 / 205.6 | 209.7 | 128.4 | 5.06 ms |
| OBS + 3.7.0 | 359.77 | 211.5 / 210.1 | 210.8 | 142.1 | 6.49 ms |
| OBS + 3.7.1 | 359.76 | 214.9 / 200.0 | 206.4 | 141.6 | 4.83 ms |

¹ The game-only control uses the same time windows without saves. PresentMon 2.6.1 recorded `msBetweenPresents` for the game process. Lows are 1,000 divided by the mean frame time in ms of the slowest 1% or 0.1% of frames. Pooled results use intervals from both runs. Small differences need caution given the two runs per condition and averages near 360 FPS.

OBS 33.1.0 captured the 1568 × 1080 game window centered at its original size on a 1920 × 1080 canvas at 120 FPS. Hardware and settings included an RTX 3060 Ti, NVENC H.264, CQP 23, P5 HQ, one pass, two B-frames and a 120 s buffer. Each OBS run had three requests. Delivery includes the OBS write and polling for the file in the game folder about every 10 ms. The script used an explicit game rule with manifest scanning off.

| Request | 3.7.0, rounds 1 / 2 | 3.7.1, rounds 1 / 2 |
|---|---:|---:|
| 40 s | 683 / 658 ms | 483 / 458 ms |
| 77 s | 908 / 942 ms | 733 / 758 ms |
| 114 s | 1,167 / 1,208 ms | 1,042 / 1,042 ms |
| Median of six saves | 925 ms | 746 ms |

Median delivery time fell by 19.4%. The six OBS runs recorded zero encoding skips and zero frames missed due to rendering lag. All 18 MP4 files decoded fully, and all 12 handled by ReplayRoute reached the expected folder. With correction off, the final interval was 25 ms in 0/6 clips with OBS alone, 6/6 with 3.7.0 and 3/6 with 3.7.1. The three clips from each run shared the same outcome. Final MP4 intervals and encoding skips are separate metrics.

**Separate synthetic test.** Ten 1,805 s sessions, 60 fully decoded MP4 files. Median delivery time went from 798 to 583 ms. One 3.7.1 session logged 7,624 encoding skips with zero rendering lag, none within two seconds after a request. A subsequent brief NVENC saturation test produced 1,481 skips before the save both with OBS alone and with 3.7.1. The original incident lacks per-second telemetry to establish the trigger. In case D, timing correction was enabled and all 12 clips ended with regular intervals.

### Reproducing the synthetic test

Use 64-bit Python on Windows with OBS 33, NVENC, NVML and FFmpeg/FFprobe on PATH. Keep at least 27 GiB free for the six-save workload. The command above compares OBS alone (A), the original 3.7.0 Lua (B), default 3.7.1 (C) and timing enabled (D). Supply the official 3.7.0 script separately and a fresh output path. Each disposable OBS instance records the same moving pattern and synthetic pulses on two AAC tracks. It never records your desktop or input devices. Only the JSONL measurements remain.

For E, supply the independent trusted `FPSDual.lua` at the project root and set `--order ABCDEEDCBA`. The 60 FPS test stream stays on `127.0.0.1`. The receiver counts video decode timestamps and audio packets. Add `--seconds 14 --saves 2` for calibration without a full buffer. Normal sessions measure 1805 seconds each with a 120 s, 4096 MB replay buffer. Use a sibling `.stop` file with the same stem to stop between sessions.

The probe measures OBS, system-wide GPU usage and file arrival by polling about every 10 ms. Two-second windows begin with each save request. Rendering and encoding counters can overlap. Expect the synthetic scene to route to `Unclassified`. After shutdown, every clip is decoded and checked for motion, timestamps, tracks and verified moves. This does not establish in-game FPS or perceptual audio sync. Review `remaining_gaps` for D and `stream.cadence_ok` for E even when the command succeeds.

For a startup check, use `--seconds 130 --saves 1`. Inspect `before_first_request` and `counter_changes` for counter increments by second. Intervals are indexed by their start, beginning at zero. FFprobe rounds each timestamp to microseconds, so both 8.333 and 8.334 ms are normal at 120 FPS.

For a short check use `--order ACB --seconds 24 --saves 1`. A single save in a run shorter than 130 s occurs eight seconds before the end. The measurement clock starts after about six seconds of warm-up. The `markers`, `from_start_to_request` and `from_start_to_stop` fields include buffer startup. Negative times indicate warm-up. The half-second `gpu_trace` samples video engine use, NVENC sessions, clock and power state across the first NVIDIA GPU. Unavailable metrics are `null`.

### Optional load experiment

Run the two `contention.py` commands above separately on an idle machine. The second starts two extra portable OBS instances that encode the synthetic pattern into memory. It requests shutdown after 7 s (`--load-seconds`), though draining the queue can take longer. This can deliberately saturate NVENC and produce repeated frames. The script requires zero active NVENC sessions before each run. Avoid running it during a recording or stream.

Each 30 s run requests a replay at second 22. Compare the pre-request and full skip counts. Use `gpu_trace` to verify that the extra sessions overlapped the counter increments and stopped before saving. Exclude rows with `error`. Reproducing a symptom tests a possible mechanism. Attributing a past incident requires telemetry from that incident.
