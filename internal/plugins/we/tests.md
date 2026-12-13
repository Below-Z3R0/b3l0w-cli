# Tests de `internal/plugins/we`

Qué prueba cada test del módulo. Cubre los **dos** paquetes:

- `internal/plugins/we` (lógica): structs, funciones y errores. **No imprime**
  y no habla con el disco más allá de `t.TempDir()`.
- `internal/plugins/we/cli` (comandos `wecli`): parseo de flags, salida y
  códigos de exit.

El subpaquete `cli` tiene su propio mapa detallado en
[`cli/tests.md`](cli/tests.md). Acá está el mapa **del módulo completo**, con
una fila por archivo de test y una por test.

## Cómo se aísla

| Auxiliar | Qué hace |
|---|---|
| `t.TempDir()` | Cada test trabaja en un directorio temporal propio. |
| `t.Setenv("HOME", …)` | `DefaultRoot` y `toolDirs()` leen el home del usuario: con un `HOME` falso, el workshop y las copias portables de ffmpeg son los del test. |
| `t.Setenv("PATH", …)` | Para probar "no hay ffmpeg" o "ffmpeg está en el PATH" sin tocar el sistema. |
| `t.Setenv("B3L0W_FFMPEG_DIR", …)` | Apaga o apunta el override de ffmpeg. |
| `t.Setenv("WE_STATE_DIR", …)` | Estado (pidfiles, logs, lock) en un directorio del test: ningún `apply` escribe en el estado real del usuario. |
| `procScan` / `aislarBarrido` | El barrido itera `procScan()`, no `/proc`: los tests lo reemplazan por la lista de sus propios fakes. **Ningún test recorre el `/proc` del usuario.** |
| stubs en el `PATH` | Un `ffmpeg` / `ffprobe` / `linux-wallpaperengine` de mentira que anota sus argumentos y escribe el archivo de salida. **Ni el ffmpeg real ni el motor real se ejecutan** salvo en los tests marcados como reales. |
| `httptest` + `redirigir` / `servidorCLI` | Un servidor HTTP local y un `RoundTripper` que manda la petición a `wallhaven.cc` ahí. **Ningún test sale a internet.** |
| `escribirPNG` | Un PNG válido por `image/png`, para el stub del motor. |

Ningún test toca la red, el home real ni binarios del sistema.

## Mapa por archivo

### Paquete `we` (lógica)

| Archivo | Qué cubre | Tests |
|---|---|---|
| `catalog_test.go` | El escaneo del workshop, la normalización a `Item`, `Filter`/`Find`, `Slug`/`OutputName`. | 3 |
| `deps_test.go` | `CheckDeps` (workshop, ffmpeg, ffprobe, engine, record), los tags JSON y `MissingDeps`/`Summary`. | 7 |
| `extract_test.go` | `Extract`: camino rápido, `skipped`, validaciones, `copyable`, formatos y transcode real. | 7 |
| `ffmpeg_test.go` | `parseProbe`, `tailLines`, `Locate`, `Probe` real y `Run` con stderr. | 11 |
| `manifest_test.go` | Round-trip, `Upsert`, escritura atómica, errores de carga y el `items: []`. | 5 |
| `poster_test.go` | `Poster`/`Posters`: opciones, skip, overwrite, render con motor falso, timeouts, cancelación y lotes parciales. | 12 |
| `process_test.go` | Opciones del motor, argv de engine y mpvpaper, estado en disco, `Apply`/`Stop`/`Sweep`/`Status` con binarios fake. | 34 |
| `process_edge_test.go` | Los bordes: nombres de salida hostiles, `--opts`/`--props` con basura, pidfiles corruptos o reciclados, zombie, estado sin escritura, salidas con espacios y `Apply` concurrente. **los cuatro bugs que fijaba (BUG-1..BUG-4) están arreglados.** | 20 |
| `wallhaven_test.go` | `BuildWallhavenURL` (paridad con el Luau: orden, defaults, limpieza, `seed` sólo si se pasa), `SearchWallhaven` (parseo, normalización tolerante, `meta.seed`, errores, redacción de la key y timeouts), `NewWallhavenHTTPClient` (redirects) con `httptest`. | 27 |
| `wallhaven_edge_test.go` | Los bordes del cliente: formas raras de `data`/`meta` (también para el `seed`), coerción numérica con rango, tope del cuerpo, redirects, timeouts y paridad con el Luau. **HW1–HW3 cerrados.** | 19 |

### Paquete `wecli` (comandos)

| Archivo | Qué cubre | Tests |
|---|---|---|
| `cli/root_test.go` | Dispatch, help y códigos de salida de `Run`; `humanBytes`; `pick` (ids, `--all`, errores); `catalog` (items, vacío, inexistente, autodetección). | 13 |

| Test | Qué fija |
|---|---|
| `TestScanNormalizaYOrdena` | `Scan` normaliza el `project.json`: `File` y `Preview` resueltos contra la carpeta del item, el `type` unificado, el item sin `project.json` legible vuelve con `Err` cargado (no aborta el scan) y el resultado queda ordenado por título. |
| `TestFilterYFind` | `Filter` filtra por tipo y por query (título o id, sin distinguir mayúsculas); `Find` devuelve el item por id y falla con un id inexistente. |
| `TestSlugYOutputName` | `Slug` produce el kebab-case esperado en cada caso y `OutputName` arma `<id>-<slug>.<ext>`. |

## `deps_test.go` — el sondeo del entorno

| Test | Qué fija |
|---|---|
| `TestCheckDepsRootVacio` | Con `root` vacío y autodetección: el workshop aparece con `Ok` y su `Path`; ffmpeg y ffprobe **no** aparecen disponibles; `record` dice que falta `grim`; el engine con `Ok=false` no trae `Path`. |
| `TestCheckDepsWorkshopInexistente` | Una raíz inexistente deja `Workshop.Ok=false` con `Items=0`, pero conserva el `Path` probed. |
| `TestCheckDepsCuentaItems` | `Workshop.Items` cuenta los items del catálogo. |
| `TestCheckDepsHerramientasEnPATH` | ffmpeg y ffprobe del `PATH` se resuelven con su ruta y su versión. |
| `TestCheckDepsFfmpegFueraDePATH` | Sin ffmpeg en el `PATH`, `Locate` lo encuentra en `~/.hermes/tools/ffmpeg-*/bin/`; el ffprobe hermano (en el mismo `bin/`) también se encuentra, aunque no esté en el `PATH`. |
| `TestDepsJSONTags` | Los tags JSON de `Deps`: las claves `engine`, `ffmpeg`, `ffprobe`, `workshop` y `record` están y `workshop`/`record` tienen la forma que espera el plugin. |
| `TestDepsMissingYSummary` | `MissingDeps` lista las obligatorias que faltan y vacío cuando están todas; `Summary` dice `ffmpeg:falta`/`record:` en el caso malo y `workshop:41 items`/`record:ok` en el bueno. |

## `extract_test.go` — la extracción del video

| Test | Qué fija |
|---|---|
| `TestExtractCopiaExactaSinFfmpeg` | El camino rápido copia byte a byte sin ffmpeg: `Method=copy`, `Bytes` del tamaño de la fuente, **permisos del origen** (`0640`) y contenido idéntico. |
| `TestExtractSkipSiElDestinoExiste` | Sin `Overwrite` devuelve `Skipped` con el tamaño del existente y **no lo pisa**; con `Overwrite` reemplaza el contenido. |
| `TestExtractRechazaTipoNoVideo` | Un item `scene`/`web` falla, el error sugiere el método `record` y **no** se crea el directorio de salida. |
| `TestExtractValidaciones` | Las validaciones previas: tipo no video, `File` vacío, `OutDir` vacío y `CRF` negativo, cada una con su mensaje. |
| `TestExtractCopyable` | La regla `copyable`: mismo contenedor (`mp4`), `CRF` 0 y origen `.mp4` ⇒ copia; cualquier otra cosa ⇒ recodifica. |
| `TestExtractNormalizaFormato` | `normalizeFormat` acepta `mp4`/`webm`/vacío (con o sin punto) y rechaza lo demás (`gif` incluido). |
| `TestExtractTranscodificaReal` | **Usa el ffmpeg real**: recodifica a mp4 y webm, `Method=transcode`, el archivo queda con la extensión pedida, `Probe` ve el codec y las dimensiones esperadas (96x64) y **no queda el temporal** en el directorio. |

## `ffmpeg_test.go` — localización, ejecución y parseo del probe

| Test | Qué fija |
|---|---|
| `TestParseProbeFixture` | `parseProbe` sobre un JSON de ffprobe: dimensiones 3840x2160, codec `h264` y duración 35.2. |
| `TestParseProbeDuracionDesdeElStream` | Cuando el `format` no trae duración, se usa la del stream de video. |
| `TestParseProbeIgnoraStreamsQueNoSonVideo` | Los streams que no son de video (audio, subtítulos) se saltan. |
| `TestParseProbeJSONRoto` | Un JSON inválido da error, no un `Meta` vacío (`ffmpeg.go:197`). |
| `TestParseProbeDuracionBasura` | `duration` con basura (`N/A`, `nan`) da 0 sin invalidar el resto; una duración numérica también se acepta. |
| `TestFfmpegTailLines` | `tailLines` devuelve las últimas N líneas (20 por defecto), normaliza `\r`, y da vacío para una entrada vacía o de sólo espacios. |
| `TestFfmpegLocateReportaRutasProbadas` | `Locate` devuelve la ruta absoluta con `Ok`; si no encuentra el binario, el error **nombra el binario** y lista las rutas probadas. |
| `TestFfmpegProbeReal` | **Usa el ffmpeg real**: `Probe` sobre un clip generado ve 64x48, codec `h264` y una duración en el rango de 1 s. |
| `TestProbeArchivoInexistente` | `Probe` de un archivo que no existe da error. |
| `TestRunPropagaStderr` | `Run` devuelve un error que incluye el **stderr** del binario y su exit code; un comando exitoso no devuelve error. |
| `TestProbeSinFfprobe` | Sin ffprobe resoluble, `Probe` falla con un error que lo dice. |

## `manifest.go` — el índice de lo generado

| Test | Qué fija |
|---|---|
| `TestManifestRoundTrip` | `SaveManifest` → `LoadManifest` conserva `Version`, `Generated`, `root`/`out` y los `Entry` completos; el JSON sale con los **tags** (`id`, `title`, `type`, `status`, `file`, `source`, `method`, `bytes`, `duration`, `width`, `height`, `error`) y no con los nombres Go. |
| `TestManifestUpsertReemplazaYAgrega` | `Upsert` **reemplaza** el entry con el mismo id (no duplica) y **agrega** el nuevo al final, sin cambiar el orden de los anteriores. |
| `TestManifestSaveEsAtomico` | `SaveManifest` deja permisos `0644`, **no deja archivos sueltos** en el directorio y el segundo guardado **no** deja contenido viejo (renombra el temporal). |
| `TestManifestLoadErrores` | Un manifest inexistente **envuelve `os.ErrNotExist`**; uno vacío y uno truncado fallan. |
| `TestManifestSaveSinItemsSerializaArrayVacio` | Sin items, `items` se serializa como `[]` y **no** como `null`; al releer, `Version` toma el default `ManifestVersion`. |

## `poster_test.go` — el PNG vía el motor

| Test | Qué fija |
|---|---|
| `TestPosterOptionsNormalize` | `normalize` completa los ceros: `Size` → `DefaultPosterSize` (incluso con una dimensión en cero o negativa), `Delay` → `defaultScreenshotDelay`, `Jobs` → la mitad de las CPUs con tope de 4 y mínimo 1; y **no pisa** los valores explícitos. |
| `TestPosterSalteaSiElPNGYaExiste` | Con el PNG ya hecho, `Poster` devuelve la ruta y **no toca el PNG existente**. |
| `TestPosterOverwriteSiPideRender` | Con `Overwrite`, `Poster` vuelve a renderizar (el error del engine menciona el engine). |
| `TestPosterRenderizaConEngineFalso` | El engine recibe `--bg <id>`, `--window 0x0x<w>x<h>`, `--screenshot` y `--screenshot-delay`; se escribe `<out>/<id>.png` como PNG completo y **no quedan archivos de más** en el directorio. |
| `TestPosterRespetaSizeYDelay` | El PNG renderizado sale con el `size` y el `delay` pedidos. |
| `TestPosterValidaEntrada` | Sin `OutDir` o sin `ID` falla antes de arrancar el engine. |
| `TestPosterContextCancelado` | Con el contexto cancelado, el error envuelve `context.Canceled`. |
| `TestPosterCancelaYNoDejaElEngineVivo` | La cancelación corta el render **a tiempo** y no deja el engine vivo. |
| `TestPosterTimeoutSinPNG` | Si el engine no escribe el PNG, el `renderTimeout` corta y da error de timeout, a tiempo. |
| `TestPostersFallaParcialNoAborta` | Un render fallido **no aborta** el lote: los 3 resultados viajan, el que falló trae `Err` **con la salida del engine**, los otros dos tienen su PNG en disco. |
| `TestPostersSkipYOverwrite` | El item cuyo PNG ya existe viene `Skipped` y su PNG no se toca; el otro sí se renderiza; con `Overwrite` ya no se saltea ninguno y se regenera un PNG válido. |
| `TestPostersVacioYTodoFallido` | Un lote vacío no es un error; sin `OutDir` falla **antes** de arrancar workers; cuando todos fallan, los resultados parciales viajan igual. |

## `process_test.go` — los procesos del motor y de mpvpaper

Los binarios son scripts con el nombre exacto (`linux-wallpaperengine`, `mpvpaper`) en el
`PATH`, sin `exec`: así `/proc/<pid>/cmdline` sigue diciendo qué binario y qué salida es, que es
lo que `stop` y `status` verifican. Cada test apunta `WE_STATE_DIR` a su propio `TempDir` y baja
su grupo de procesos al terminar.

| Test | Qué fija |
|---|---|
| `TestOptionsArgvOrdenYFormas` | Orden de `FIELDS`, `enum` en `default` sin flag, alias `below`→`bottom`, `number` con decimal sólo cuando lo tiene y bool `false` que no emite. |
| `TestOptionsArgvDescartaInvalidos` | `fps` 300 (rango), `clamp` fuera del enum, un bool que es string y una key inexistente se descartan y viajan en `warnings`; lo válido sigue en el argv. |
| `TestOptionsArgvEnteroSinDecimales` | `fps` y `volume` enteros salen `30`/`75`, nunca `30.0`. |
| `TestPropertiesArgvOrdenaYNormaliza` | `--set-property` con claves ordenadas, bool como `1`/`0`, número entero sin decimales y texto vacío salteado. |
| `TestEngineArgvOrden` | El argv del motor es `--screen-root <out> --bg <id>` + flags + `--set-property`, en ese orden. |
| `TestVideoArgvOpciones` | `-l background -o "<opciones>" <out> <file>` con las opciones en un solo argumento; las comillas simples de `--video-options` no llegan al binario. |
| `TestStateDirPrecedencia` | `WE_STATE_DIR` gana; después `$XDG_RUNTIME_DIR/b3l0w-we`; después `~/.local/state/b3l0w-we`. |
| `TestApplyLanzaYDejaPidfile` | `apply` deja el proceso vivo, el pidfile con `pid`/`id`/`kind`/`binary`/`started`, el log creado; `stop` devuelve la baja, mata el pid y borra el pidfile. |
| `TestApplyVideoUsaMpvpaper` | `--kind video` usa `mpvpaper`, el pidfile queda con `kind=video` y el id es la ruta del archivo. |
| `TestApplySinBinarioNombraElFaltante` | Sin el binario en el `PATH` el error **nombra** `linux-wallpaperengine`. |
| `TestApplyFallaSiElProcesoMuere` | Un binario que sale con 3 da error con la última línea del log (`boom: no display`) y **no** deja pidfile. |
| `TestApplyDetectaElProcesoQueMuereDentroDeLaEspera` | Un binario que vive 100 ms y muere deja de pasar por sano: `Apply` con `Wait` de 800 ms devuelve el error con la última línea del log (`fatal: Unknown object type…`), no con una anterior, y borra el pidfile. |
| `TestApplyRespetaLaEsperaDelPedido` | `ApplyWaitDefault` es 1500 ms; `ApplyRequest.Wait` manda sobre el default (50 ms) y no se duerme de más. |
| `TestApplyValidaElRequest` | Faltantes de `--output`, `--id` (engine), `--file` (video) y `--kind` inválido, cada uno con su mensaje. |
| `TestApplyReemplazaSoloSuSalida` | Reaplicar en una salida baja el proceso viejo de esa salida y **no** toca la otra; `status` ve las dos. |
| `TestStatusDetectaMuerto` | `alive=true` con el proceso vivo (y sus datos) y `alive=false` después de matarlo. |
| `TestStatusSinEstadoEsVacio` | Sin pidfiles, `Status` devuelve una lista vacía, no `nil`. |
| `TestStopSinSalidasBajaTodo` | `Stop(nil)` baja todos los pidfiles del estado. |
| `TestSweepPreservaKeep` | `Sweep(["eDP-1"])` mata el motor de la otra salida y deja vivo el de `keep`. |
| `TestSweepNoTocaElWallpaperDeOtroEstado` | Un motor marcado con otro `WE_STATE_DIR` sobrevive al barrido: dos sesiones no se bajan los wallpapers entre sí. |
| `TestStopBajaElHijoDelWrapper` | Tras `stop` no queda ningún proceso vivo del grupo: el `sleep` del wrapper no sobrevive al líder. |
| `TestStopNoMataUnProcesoAjeno` | Un proceso vivo que no es el motor (starttime correcto, binario distinto) no se mata: sólo se borra el pidfile. |
| `TestPidfileEsJSONConTags` | El pidfile sale con las claves `pid`, `id`, `output`, `kind`, `started`, `binary`, `starttime` y sin temporales sueltos. |

## Los fixes de la revisión (Ronda A)

Un test por hallazgo de [`bugs.md`](bugs.md#ronda-a--apply-stop-y-status-rama-featwe-processes). Los
de barrido usan `procScan` inyectado: ninguno recorre el `/proc` del usuario.

| ID | Test | Qué fija |
|---|---|---|
| RA1 | `TestCmdlineHasBinarySoloMiraElEjecutable` | Un `tail -f …/linux-wallpaperengine` y un `bash -c '… linux-wallpaperengine …'` **no** son el motor; el binario (o un `sh` con un script con su nombre) sí. |
| RA2 | `TestLosStragglersSoloBajanAlBinario` | En un grupo con el binario y un hermano que no lo es, el pase de stragglers baja al primero y deja vivo al segundo. |
| RA3 | `TestAncestrosIncluyenAlProcesoYSuPadre` | La cadena de PPID incluye al proceso y a su padre, y `Sweep` con esos pids en la lista no barre nada. |
| RM1 | `TestPidfileViejoNoAdoptaUnPidReciclado` | Un pidfile con otro `starttime` no se adopta: `status` lo da muerto, `stop` no mata y borra el pidfile. |
| RM3 | `TestElLockTieneDeadline` | Con el lock tomado, `Stop` falla en ~2 s con `otra operación en curso`, ni antes ni mucho después. |
| RM4 | `TestStopNoMataUnProcesoAjeno` | Un `sleep` vivo con un pidfile que lo declara motor (starttime correcto) sobrevive: lo salva el binario del cmdline. |
| RB1 | `TestStopCuentaLosBarridos` | Un huérfano sin pidfile se barre y `StopResult.Swept` lo cuenta. |
| RB2 | `TestSafeNameNoColisiona`, `TestApplyNoPisaOtraSalidaQueSeLlamaIgual` | `eDP/1` y `eDP_1` no comparten archivo y el segundo `apply` no mata al primero. |
| RB3 | `TestStateDirCreaPrivadoYRechazaUnArchivo`, `TestElLogNoSigueSymlinks` | El estado se crea `0700` y rechaza un archivo; un symlink en el log no se sigue. |

## `process_edge_test.go` — los bordes (Ronda A, tester)

Asume que el código está mal y busca la evidencia en los bordes que la suite no cubría. Todo
test corre con `WE_STATE_DIR` temporal, `procScan` aislado y binarios fake; ninguno toca un
wallpaper real. **Los cuatro tests que estaban en rojo fijaban bugs reales**: se arreglaron en
producción (no en el test, y ninguno se skipeó).

| Test | Qué fija |
|---|---|
| `TestEdgeSafeNameNoEscapaDelEstado` | 19 salidas hostiles (`..`, `../x`, `/etc/passwd`, `a/b`, `a\b`, espacios, `%2e%2e%2f`, unicode, vacío, `.`, `..`, NUL, salto de línea): `pidPath`/`logPath` quedan **dentro** del estado, el nombre base no trae separadores ni NUL, lleva el hash y dos salidas distintas no comparten archivo. |
| `TestEdgeApplySalidaHostilNoEscribeFuera` | `apply` con `../canary`, `a/b` y `/etc/passwd` escribe el pidfile dentro del estado, **no crea nada fuera** (recorre el árbol) y `stop` con esa misma salida baja el proceso. |
| `TestEdgeApplySalidaLargaFallaSinPanic` | Un `--output` de 4096 bytes falla con error (NAME_MAX) y no deja pidfile. |
| `TestEdgeOptionsArgvNoCuelaBasura` | `fps: NaN`, `volume: -Inf`, `scaling: ""`, `clamp: 42`, `silent: "true"`, `disable_mouse: nil`: el argv queda sólo con lo válido y con el alias `below`→`bottom`; ningún token lleva `NaN`/`Inf`/`null`. Tabla de `ValidOpt`: `fps` 240 sí / 241, 0, -1, 30.5, +Inf no; `volume` 0 y 100 sí / 100.5 y -0.1 no. |
| `TestEdgeOptionsArgvNumeroJSON` | `json.Number("30")` sale `--fps 30`; `30.5`, `nan`, `1e309` y `""` se descartan con warning. |
| `TestEdgePropertiesArgvValoresHostiles` | El valor viaja como **un** argumento (`a b=--silent`), un texto vacío, `nil`, un array y un mapa no emiten flag, bool `1`, `int64` y decimal `30.5`. |
| `TestEdgePropertiesArgvNumeroFueraDeInt64` | **BUG-1 arreglado**: `numberText` formatea como entero sólo dentro del rango de `int64` y fuera usa `%g`; `1e21`, `-1e21` y `1e19` vuelven a leerse como el mismo valor. |
| `TestEdgePidfileCorruptoNoRompeElResto` | Un pidfile con JSON de basura se saltea en `status`/`stop` sin error y **no frena** la baja de las otras salidas. |
| `TestEdgePidfilePidInexistente` | Un pid que no existe da una fila muerta con su pid, una baja vacía sin error y el pidfile se borra. |
| `TestEdgeStatusPidfileSinStarttimeNoAdoptaUnAjeno` | Un pidfile sin `starttime` que apunta a un `sleep` vivo: `status` lo da muerto y `stop` no lo mata (la única defensa es el binario del cmdline). |
| `TestEdgeStatusZombieNoEstaVivo` | Un hijo no recolectado: `status` da `alive=false` y `stop` no lo cuenta como baja; el pidfile se borra. |
| `TestEdgeStopDosVecesEsIdempotente` | La segunda baja devuelve `stopped: []`/`swept: 0` sin error y `status` queda vacío. |
| `TestEdgeStopSalidaDesconocidaNoTocaOtras` | `stop` de `DP-9`, `""` y `"  "` no baja el wallpaper vivo de `eDP-1`; `"eDP-1 "` **sí** lo baja, porque con el recorte es la misma salida (BUG-3). El caso viejo contradecía el contrato y se corrigió. |
| `TestEdgeStopNoMataLaSalidaDelPidfileAjeno` | **BUG-2 arreglado**: con un pidfile copiado bajo `DP-1` que declara `eDP-1`, `stop --output DP-1` no mata el proceso, no reporta baja y no toca el pidfile de `eDP-1` (borra sólo el intruso). |
| `TestEdgeStopTrimmeaLaSalidaComoApply` | **BUG-3 arreglado**: `apply` guarda la salida recortada y `stop` recorta igual; la baja encuentra el pidfile, devuelve la baja y el wallpaper no sobrevive. |
| `TestEdgeApplySalidaConEspacios` | `eDP 1` es **una** salida: pidfile plano, `status` vivo y `stop` la baja. |
| `TestEdgeStateDirSinEscritura` | Estado `0500`: `stop` y `apply` fallan con error y no dejan archivos adentro (se skipea como root). |
| `TestEdgeApplyLogNoEscribible` | Un directorio en el lugar del log: `apply` falla nombrando el log, sin pidfile y sin fila en `status`. |
| `TestEdgeConcurrentApplyMismaSalida` | Dos `Apply` a `eDP-1` en paralelo: el lock serializa, **uno solo** queda vivo, el pidfile apunta a él, no quedan temporales y no se cuelga (deadline de 20 s). |
| `TestEdgeConcurrentApplySalidasDistintas` | Dos `Apply` a salidas distintas: los dos quedan vivos, dos pidfiles, ningún temporal. |

### Los bordes que estaban en rojo

Los cuatro se corrigieron **en producción** (un commit por ID, `fix(we): … (BUG-n)`): los tests
que los fijaban pasan sin tocarlos.

| ID | Test | Escenario | Fix aplicado |
|---|---|---|---|
| BUG-1 | `TestEdgePropertiesArgvNumeroFueraDeInt64` (`process.go:163-168`) | `--props '{"n":1e21}'` manda `n=-9223372036854775808`: el `int64(n)` desborda en silencio. | Formatear con `strconv.FormatFloat(n, 'f', -1, 64)` también para los enteros fuera del rango de `int64`, o acotar el rango de las props numéricas y descartarlas con warning. |
| BUG-2 | `TestEdgeStopNoMataLaSalidaDelPidfileAjeno` (`process.go:907-926`) | `stop --output DP-1` mata el proceso de `eDP-1` porque la salvaguarda mira `st.Output` y nunca lo compara con la salida pedida. | En la rama con `outputs`, exigir `st.Output == output` (o resolver el target por la salida pedida) antes de `terminateGroup`. |
| BUG-3 | `TestEdgeStopTrimmeaLaSalidaComoApply` (`process.go:752` vs `907-917`) | `apply` recorta la salida; `stop`/`status` no, así que `stop " eDP-1 "` no encuentra el pidfile, no barre nada y deja el wallpaper vivo diciendo "nada que detener". | `strings.TrimSpace(output)` en `stopInDir` y `Status` (o normalizar dentro de `safeName`/`pidPath`). |
| BUG-4 | `TestEdgeStopNoTragaUnFlagComoValor` (`cli/stop.go:31-40`, `cli/status.go:27-37`) | `we stop --output --json` toma `--json` como salida: exit 0, sin JSON, sin bajar nada. | Rechazar como valor un argumento que empiece con `-` (`--output necesita un valor`), como ya hace el `value()` cuando falta. |

### Bordes que quedaron afuera

| Borde | Por qué |
|---|---|
| Reciclaje real de un PID por el kernel | No se puede forzar sin reescribir `/proc`: se cubre con `starttime` distinto (RM1) y con un pidfile sin `starttime` que apunta a un `sleep` (arriba). |
| Barrido contando un proceso que no pudo matar (EPERM) | Haría falta un proceso de otro uid con el argv del motor; no es reproducible en un test sin privilegios. |
| `stop --output=` (vacío explícito) | Hoy sale 0 y no hace nada; es contiguo a BUG-4 y no se fijó para no congelar una semántica discutible. |
| Salida con `=` en la clave de una propiedad | El motor parte `k=v` por el primer `=`; no hay contrato documentado para claves con `=`, así que no se fijó. |

## `wallhaven_test.go` — el cliente de la API de Wallhaven

La red es falsa: `httptest.NewServer` más un `RoundTripper` que reescribe el host de
`wallhaven.cc` al del servidor de prueba. Ningún test sale a internet.

| Test | Qué fija |
|---|---|
| `TestBuildWallhavenURLParidadLuau` | 13 casos de URL: defaults, `page` clampeada a 1, el orden `page, purity, categories, sorting, order, res, ratios, q`, `atleast` vs `resolutions`, códigos crudos (`110`, `000`), default de pureza/sorting cuando el valor no existe, `order`/`ratios` inválidos que no viajan, limpieza de la query y que la key **no** va en la URL. |
| `TestBuildWallhavenURLConservaGuionYGuionBajo` | `_` y `-` sobreviven al filtro de la query, como en el Luau. |
| `TestValidWallhavenFlags` | Las funciones de validación que usa el CLI: alias y códigos crudos de pureza/categorías, los 7 `sorting`, `asc`/`desc`, `atleast`/`exact` y la lista de `ratios`. |
| `TestSearchWallhavenParseaYNormaliza` | Camino feliz: path `/api/v1/search`, `Accept: application/json`, `last_page` de `meta`, el item normalizado campo por campo (`title` = resolución, `type` = `wallhaven`, `bytes` del `file_size`) y que el item sin id se descarta. |
| `TestSearchWallhavenJSONDelResultado` | Las claves del JSON (`items`, `page`, `last_page`); `thumb_url` vacío **no** viaja y `bytes` sí, aunque sea 0. |
| `TestSearchWallhavenPideLaPaginaYLaKey` | `page` y `q` en la query, `X-API-Key` en la cabecera y **nunca** en la URL. |
| `TestSearchWallhavenSinKeyNoMandaElHeader` | Sin key no se manda `X-API-Key`. |
| `TestSearchWallhavenListaVaciaEsArray` | `data: []` no es error: `Items` vuelve vacío (no `nil`) y el JSON dice `"items":[]`. |
| `TestSearchWallhavenSinMetaUltimaPaginaUno` | Sin `meta`, `last_page` es 1. |
| `TestSearchWallhavenErrorDeLaAPI` | Un JSON sin `data` con `{"error":"Unauthorized"}` es error con el mensaje de la API. |
| `TestSearchWallhavenSinDataNiError` | Sin `data` ni `error`, el mensaje genérico (`no devolvió resultados`). |
| `TestSearchWallhavenStatusNo200RecortaElCuerpo` | Un 429 trae el status y el cuerpo recortado a 160 caracteres. |
| `TestSearchWallhavenNoFiltraLaKeyEnElError` | Si la API repite la key en el cuerpo del error, el mensaje la tacha. |
| `TestSearchWallhavenJSONInvalidoYVacio` | HTML en vez de JSON, cuerpo vacío y `data` con forma inesperada: cada uno con su error. |
| `TestSearchWallhavenPoneDeadlineDeDiezSegundos` | Sin deadline en el contexto, la petición sale con uno de 10 s (se mira en la request con un `HTTPDoer` de mentira: el servidor HTTP no ve el deadline del cliente). |
| `TestSearchWallhavenRespetaElDeadlineDelContexto` | Con deadline propio no se agregan 10 s: corta con `context deadline exceeded` a tiempo. |
| `TestBuildWallhavenURLSeedSoloSiSePasa` | `seed=` viaja antes de `q` sólo con la forma de la API (6 alfanuméricos); sin seed la URL default no cambia y una semilla inválida no entra. |
| `TestSearchWallhavenDevuelveSeedDelMeta` | El `seed` pedido va en la query y el `meta.seed` de la respuesta vuelve en `WallhavenResult.Seed`. |
| `TestSearchWallhavenJSONSeedOmitidoSiVacio` | Sin seed el JSON es el de antes (`omitempty`); con seed aparece `"seed":"aB3d5f"`. |

### Los fixes de la Ronda B (WB1–WB6, WI1–WI5)

| Test | Qué fija |
|---|---|
| `TestSearchWallhavenTachaLaKeyEnUnErrorCon200` | **WB2**: un `200` con `{"error":"invalid api key …"}` devuelve el mensaje con la key tachada (`***`) y no la credencial. |
| `TestSearchWallhavenItemRaroNoHundeLaPagina` | **WB4**: `id` numérico o vacío y un elemento que no es objeto se saltean; `file_size` string numérico y `resolution` numérico se coaccionan; `last_page` string da 7. Dos items sobreviven donde antes no había página. |
| `TestSearchWallhavenCuerpoDemasiadoGrande` | **WB6**: un cuerpo de más de 1 MiB da `respuesta demasiado grande` y no `JSON inválido`. |
| `TestBuildWallhavenURLPuntuacionSeparaPalabras` | **WI1/WI2**: `gato,negro` → `gato+negro`, `a&b=c#d%20e` → `a+b+c+d+20e`, NBSP y thin space separan, `café` → `caf`. |
| `TestNewWallhavenHTTPClientCortaLaCadenaDeRedirects` | **WB3**: una cadena infinita de 302 corta con `demasiados redirects`. |
| `TestNewWallhavenHTTPClientRechazaBajarDeHTTPS` | **WB3**: con origen https, un salto a http se rechaza (`sólo https`). |
| `TestNewWallhavenHTTPClientNoMandaLaKeyAOtroHost` | **WB3**: dos `httptest`, el destino del redirect recibe la petición **sin** `X-API-Key`. |
| `TestSearchWallhavenRespetaElClienteInyectado` | Un `HTTPDoer` inyectado se usa tal cual: la política del cliente propio no pisa al llamador. |

## `wallhaven_edge_test.go` — los bordes del cliente

Escritos por el tester en contexto cero. Los tres que estaban rojos eran bugs reales de
producción y se arreglaron en `wallhaven.go` (HW1–HW3); los otros fijan comportamiento que ya
estaba bien o que es una decisión documentada.

| Test | Qué fija |
|---|---|
| `TestEdgeWallhavenRespuestasConFormaRara` | Cuerpos que la API no manda pero que un proxy, un captive portal o un `200` de error sí: ninguno entra en pánico y cada forma se diagnostica. |
| `TestEdgeWallhavenMetaRara` | Coacción de `meta.last_page`: string numérica, decimal, basura, `0`, negativo, float, bool, array, `1e300` y un string fuera de `int64` → 1; un entero grande válido pasa. |
| `TestEdgeWallhavenCamposDeItemRaros` | Cada campo del item con el tipo equivocado: se coacciona o se saltea **ese** item, la página sigue. |
| `TestEdgeWallhavenFileSizeFueraDeInt64` | **HW1**: `2^63` como número, como string y en notación científica da `Bytes = 0`; antes salía `-9223372036854775808`. |
| `TestEdgeWallhavenTopeDelCuerpoExacto` | Un cuerpo de exactamente 1 MiB parsea; uno byte más da `demasiado grande`. |
| `TestEdgeWallhavenCierraElBody` | El cuerpo se cierra en los dos caminos: `200` parseado y `status != 200`. |
| `TestEdgeWallhavenErrorDeLectura` | Un cuerpo que falla a mitad se diagnostica como lectura con la causa, no como JSON inválido. |
| `TestEdgeWallhavenSinContentTypeParseaIgual` | El parser no exige `Content-Type`: un proxy que lo omite no rompe la búsqueda. |
| `TestEdgeWallhavenStatusRaros` | `429`, `500`, `302` sin `Location`, `404` y `204`: todos error con el status en el mensaje. |
| `TestEdgeWallhavenTopeDeRedirects` | **HW2**: 4 y 5 saltos entran; el 6.º corta con `demasiados redirects`. |
| `TestEdgeWallhavenBOMYBasuraAlFinal` | BOM, basura al final, dos documentos y coma final son `JSON inválido`; whitespace al final no. |
| `TestEdgeWallhavenURLResCoaccionadaComoElLuau` | La limpieza de `--res` en la biblioteca es paridad con el `gsub` del Luau (`1920X1080` → `19201080`); el CLI no deja llegar esa forma. |
| `TestEdgeWallhavenURLQueryHostil` | Nada de la query del usuario llega cruda a la URL (ni `&`, ni `=`, ni `#`, ni `%`). |
| `TestEdgeWallhavenMetaConTipoDistinto` | **HW3**: `meta` string, array, número o bool → `last_page = 1` y la página entera se devuelve. |
| `TestEdgeWallhavenRedirectAOtroHostNoMandaLaKey` | De punta a punta, TLS a TLS: el host del `Location` recibe la petición sin `X-API-Key`. |
| `TestEdgeWallhavenRedirectAEsquemaDistinto` | Un salto a `http://` se rechaza; la regla mira el esquema del **origen** (https en producción). |
| `TestEdgeWallhavenTimeoutDelServidorLento` | Un servidor que duerme corta por deadline y no cuelga la búsqueda. |
| `TestEdgeWallhavenParidadDeItemsConElLuau` | Caso por caso, dónde la normalización coincide con `lib/wallhaven.luau` y dónde diverge a propósito. |
| `TestEdgeWallhavenMetaBasuraSinSeed` | Leer `meta.seed` no cambia la tolerancia del `meta`: sin meta, `null`, string, array, número o bool, y un seed `null`/array/vacío dan `Seed` vacío; un seed escalar se coacciona a texto y `last_page` sigue saliendo bien. |

## `cli/` — la capa de comandos

El detalle por test está en [`cli/tests.md`](cli/tests.md). Acá el índice de
archivos y qué cubre cada uno.

| Archivo | Qué cubre | Tests |
|---|---|---|
| `cli/root_test.go` | Dispatch, help y códigos de salida de `Run`; `humanBytes`; `pick` (ids, `--all`, errores); `catalog` (items, vacío, inexistente, autodetección). | 13 |
| `cli/list_test.go` | `we list` (tabla, JSON, filtro por tipo y por query, flags con `=`, opciones desconocidas, root sin valor, catálogo vacío, items rotos) y `we info` (detalle, JSON, sin id, opción desconocida, id inexistente). | 15 |
| `cli/scan_test.go` | `we scan`: `--extensions` (imagen y video), listado, profundidad, JSON con los campos del plugin, título legible, filtro por videos, `--max`, carpeta suelta, sin carpeta, flags sin valor, `--max` inválido y grande, `--sort` inválido, `--depth` inválido, `--thumb-size` inválido, `--thumbs` sin valor, opción desconocida, y los tres ordenes (nombre, fecha, aleatorio). | 21 |
| `cli/convert_test.go` | `we convert`: extrae y escribe el manifiesto, `--json`, falla si no es video, `--out`/`--id`/`--all` faltantes, id inexistente, `--crf`/`--jobs` inválidos, opción desconocida, flags con `=`, y el `skipped` de lo que ya existe. | 11 |
| `cli/poster_test.go` | `we poster`: PNG con el motor, falla si el motor no escribe, sale con 1 si fallan todos, `--out` faltante, `--size`/`--jobs` inválidos, sin `--id` ni `--all`, opción desconocida. | 8 |
| `cli/still_test.go` | `we still`: el cuadro de un video, `--at`, el reintento desde el principio, imágenes sin `-ss`, GIF desde cero, archivo inexistente, `--file`/`--out` faltantes, `--size`/`--at` inválidos, opción desconocida, y el fallo si ffmpeg no escribe. | 11 |
| `cli/solid_test.go` | `we solid`: `parseHexColor` (las formas documentadas y las inválidas), el PNG del color con alpha 255, la creación del directorio, `--color`/`--out` faltantes, color inválido, `--size` inválido y demasiado grande, opción desconocida, flags con `=`. | 10 |
| `cli/thumbs_test.go` | El nombre `v-<djb2(ruta)>.jpg` con los valores exactos (contrato con el plugin), que dos rutas no compartan miniatura, la regla de frescura, la generación de miniaturas, que los videos no pasen por ffmpeg, y el reuso de la miniatura existente. | 6 |
| `cli/deps_test.go` | `we deps`: la tabla con sus marcas, el JSON completo, salida 0 con lo imprescindible, el conteo de items del workshop, salida 2 con workshop inválido, opción desconocida, `--root=`, el root por defecto y que no escriba nada en disco. | 9 |
| `cli/process_test.go` | `we apply`/`stop`/`status`: el argv real del motor y de mpvpaper, las listas vacías `[]`, los flags faltantes, las opciones descartadas y el ciclo apply→status→stop→status. | 10 |
| `cli/process_test.go` (RM6) | `TestStopStatusFlagsFallanConExitUno`: un flag inválido o un `--output` sin valor sale 1 sin JSON; `--help` sale 0. | 10 |
| `cli/process_edge_test.go` | Los bordes de los comandos: `--opts`/`--props` con `null`, array, número, JSON roto y `1e309` (exit 1); lo descartado no llega al argv; `--output` vacío; `stop`/`status` con un pidfile corrupto; salida con espacios; y un flag tomado como valor (BUG-4, arreglado). | 7 |
| `cli/flags_test.go` | El parseo en todos los comandos: los 32 flags con valor rechazan el flag sin valor nombrándolo; el manifiesto ilegible se rehace con aviso; `--manifest` manda; `~/` se expande; carpeta inexistente da lista vacía; `info` no tiene `--root`; el resumen "X de Y". | 7 |
| `cli/errores_test.go` | Los caminos de error: catálogo inexistente, manifiesto que es un directorio, directorio de salida que no se puede crear (en `convert` y en `poster`), manifiesto ilegible que se rehace, item fallido marcado `failed` en el manifiesto, item roto en `info`, workshop ausente, ffmpeg ausente, destino de `solid` que no se puede escribir, directorios sin permisos, ocultos, y el `thumb` vacío cuando ffmpeg falla. | 16 |
| `cli/banderas_test.go` | Las banderas que cambian el resultado: los flags con `=` en `still`/`list`/`poster`, `--manifest` manda, y el render que no se repite salvo con `--overwrite`. | 6 |
| `cli/limites_test.go` | Los bordes: `--all` procesa todo, `--overwrite` rehace, `--format webm`, `--method extract` se acepta, formato inexistente, `--dir=`, carpeta sin permisos, carpeta de miniaturas inválida, `--size 8xzz`, destino de `still` que no se puede crear, y `humanTitle` sin texto. | 12 |
| `cli/helpers_test.go` | Sin tests: son los auxiliares compartidos (`captura`, `correr`, `escribirItem`, `raizWorkshop`, `homeConWorkshop`, los stubs de ffmpeg y del motor, `pathSinBinarios`, `escribirPNG`). Los usa el resto de la suite. | 0 |
| `cli/wallhaven_test.go` | `we wallhaven search`: el JSON y la tabla, la URL que sale, el `--seed` (viaja y se valida), la key del entorno y la del flag, los flags inválidos y sin valor, la ayuda y el error sin JSON. | 19 |
| `cli/wallhaven_edge_test.go` | Los bordes del comando: flags repetidos, `--`, orden de la ayuda, formas de `--res`, stdout limpio en error y la key (falsa) fuera de la URL y de la salida. | 15 |

## Tests de los fixes (18)

Cada uno fija un hallazgo del `bugs.md` y se verificó revirtiendo su arreglo.

| Test | Archivo | Contrato que fija |
|---|---|---|
| `TestScanRechazaUnFileQueSaleDelItem` | `catalog_test.go` | Un `file` con `..` fuera del item no se resuelve (C1) |
| `TestScanAceptaUnFileDentroDelItem` | `catalog_test.go` | Un `file` relativo dentro del item sí se resuelve (C1) |
| `TestConvertNoCopiaUnArchivoDeFueraDelItem` | `cli/convert_test.go` | `convert` no copia un item con el `file` fuera (C1) |
| `TestStillNoBorraLaMiniaturaPreviaSiFfmpegFalla` | `cli/still_test.go` | Si ffmpeg falla, la miniatura anterior sigue en disco (A1) |
| `TestSolidElTopeDeSizeNoSeSaltaConOverflow` | `cli/solid_test.go` | `--size` gigante no desborda: da error (A2) |
| `TestSolidNoPisaElArchivoDeSalida` | `cli/solid_test.go` | `solid` no pisa la salida sin `--overwrite` (A3) |
| `TestSolidConOverwriteReemplazaElArchivo` | `cli/solid_test.go` | Con `--overwrite` sí reemplaza (A3) |
| `TestFilterConUnTipoQueNoExisteNoDevuelveElCatalogoEntero` | `catalog_test.go` | Un tipo inexistente devuelve vacío, no todo (M1) |
| `TestListaFallaConUnTipoInvalido` | `cli/list_test.go` | `--type` inválido falla con motivo (M1) |
| `TestToolDirsOrdenanPorVersionYNoAlfabetico` | `ffmpeg_test.go` | ffmpeg-10.0 gana sobre ffmpeg-9.0 (M2) |
| `TestScanKindInvalidoFalla` | `cli/scan_test.go` | `--kind` inválido falla (M3) |
| `TestScanKindEnMayusculasSeAcepta` | `cli/scan_test.go` | `--kind VIDEO` se normaliza (M3) |
| `TestScanNoDejaUnaMiniaturaACortarEnDisco` | `cli/thumbs_test.go` | Una miniatura cortada no queda cacheada (M4) |
| `TestManifestLoadRechazaUnaVersionDesconocida` | `manifest_test.go` | `version` 99 es error, no se acepta (M5) |
| `TestConvertNoTocaUnManifiestoDeVersionDesconocida` | `cli/convert_test.go` | `convert` no reescribe un manifiesto futuro (M5) |
| `TestSlugConservaLasLetrasAcentuadas` | `catalog_test.go` | `Café Ñandú` → `cafe-nandu` (B1) |
| `TestPosterDelayDocumentadoEnFrames` | `poster_test.go` | `Delay` documentado en frames (B2) |
| `TestSummaryDistingueElWorkshopAusenteDelVacio` | `deps_test.go` | `workshop:falta` vs `workshop:ok` (B3) |

## Qué no cubre la suite

Los huecos verificados durante la revisión de integridad
([`bugs.md`](bugs.md)). Cada uno es un comportamiento que ningún test fija:

| Hueco | Test que falta | Hallazgo |
|---|---|---|
| El `file`/`preview` de `project.json` puede apuntar fuera de la carpeta del item | Un `Scan` con `file: "../secret.mp4"` que afirme que la ruta queda contenida | **C1** |
| `we still` borra el destino antes de extraer | Un `still` con ffmpeg que falla que afirme que la miniatura previa sigue en disco | **A1** |
| El tope de `--size` de `solid` se salta con overflow | Un `--size 4611686018427387904x4611686018427387904` que afirme que da error y no panic | **A2** |
| `we solid` pisa el archivo de salida | Un `solid` sobre un archivo existente que afirme que avisa o se niega | **A3** |
| `Filter` con un tipo inválido o `unknown` | Un `Filter(items, "unknown", "")` que afirme que devuelve sólo los `unknown` | **M1** |
| El orden de las copias portables de ffmpeg | Un `toolDirs()` con `ffmpeg-9.0` y `ffmpeg-10.0` que afirme que gana la 10.0 | **M2** |
| `--kind` inválido | Un `scan --kind videoz` que afirme que falla | **M3** |
| Una miniatura a medias queda cacheada | Un `scan --thumbs` con ffmpeg que escribe a medias que afirme que la siguiente pasada reintenta | **M4** |
| `LoadManifest` con `version` desconocido | Un `LoadManifest` de `{"version":99}` que afirme que da error | **M5** |
| `Slug` con acentos | Un `Slug("Café")` que afirme que conserva la `é` | **B1** |
| `PosterOptions.Delay` en frames | El doc del campo debería decir frames, como el de la constante | **B2** |
| `Summary()` y el bloque del workshop | Un `Summary()` que afirme `workshop:falta` | **B3** |

Además, sin test propio:

- **`we.Probe` no lo llama nadie en producción.** El grep del módulo lo
  muestra sólo definido en `ffmpeg.go:136` y usado en sus propios tests. Por
  eso el `Entry.Duration`, `Entry.Width` y `Entry.Height` del manifiesto
  quedan **siempre en 0**, aunque el README los liste como parte del
  contrato.
- **La rama `return 2` de `cli/poster.go:161` es inalcanzable**: cuando
  fallan todos los renders, `we.Posters` devuelve el error antes
  (`poster.go:294-296`) y el comando sale con 1. Ya está anotado en
  [`cli/bugs.md`](cli/bugs.md).
- **El contrato de nombres de miniaturas no se puede verificar contra el
  plugin Luau desde acá**: `internal/plugins/luau-shared/` no contiene el
  plugin de wallpaper (ver `bugs.md`, "Sin revisar"). Del lado Go, el test
  fija los valores exactos del hash.

## Verificación

```console
$ cd /home/b3low-z3r0/Documents/Github/Cli/branches/we-processes
$ go test ./internal/plugins/we/... -count=1
ok  	github.com/Below-Z3R0/b3l0w-cli/internal/plugins/we	18.223s
ok  	github.com/Below-Z3R0/b3l0w-cli/internal/plugins/we/cli	6.888s
```

Los 356 tests pasan. Cada test nuevo corre solo con
`go test <paquete> -run '^TestEdge…$' -count=1` (o `-run Wallhaven` para el cliente de la API).

**Totales:** 356 tests (150 en el paquete `we`, 206 en `wecli`), 0 rojos. Los 34 bordes del tester
son 19 en `wallhaven_edge_test.go` y 15 en `cli/wallhaven_edge_test.go`.

Los conteos salen de contar las funciones `Test*` de cada archivo:
`grep -rhoE '^func (Test[A-Za-z0-9_]+)' internal/plugins/we/*_test.go | wc -l`
→ 203, y lo mismo sobre `internal/plugins/we/cli/*_test.go` → 216.

## Cierre de la revisión `fix/we-review` (2026-12-13)

Los seis tests nuevos de `review_fixes_test.go`, uno por hallazgo del cierre:

| Test | Qué fija |
|---|---|
| `TestWaylandEnvInForzaRuntime` | El XDG_RUNTIME_DIR de la sesión headless va en el env del comando y el global no cambia |
| `TestCompatLogEnStateDir` | El log de compat escribe en `WE_STATE_DIR` |
| `TestProcPausedLeeState` | SIGSTOP deja el proceso en T y SIGCONT lo limpia |
| `TestStatusExponePaused` | `status` publica `paused` junto con `alive` |
| `TestApplyIdEngineNoNumerico` | `kind engine` rechaza un id no numérico |
| `TestApplySueltaLockAntesDeLaEspera` | El lock se suelta antes de la gracia: un segundo apply no espera |

Totales: **419 tests** (203 en `we`, 216 en `wecli`), 0 rojos. `go test -short`,
`go test -race`, `go vet` y `gofmt` limpios.
