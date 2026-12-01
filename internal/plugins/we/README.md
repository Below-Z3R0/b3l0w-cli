# `internal/plugins/we` — soporte de Wallpaper Engine

Extensión del CLI `b3l0w` sobre la biblioteca de wallpapers de **Wallpaper Engine** (Steam
Workshop, app `431960`) y sobre carpetas de imágenes locales. Es la capa pesada que consume el
plugin de Noctalia `b3l0w/wallpaper`: el host de plugins da 25 ms de CPU por callback y recorrer
el workshop en Luau medía 26–30 ms, así que el trabajo real vive acá, en Go.

## Qué es un plugin en el CLI y cómo se invoca

Un "plugin" de `b3l0w` en este contexto es una **extensión binaria**: un ejecutable propio,
`b3l0w-<nombre>`, que el core del CLI encuentra en su directorio privado
(`~/.local/lib/b3l0w/plugins/`) y al que le pasa los argumentos tal cual. No es un script de
shell ni una biblioteca Go. Este módulo se expone como la extensión `b3l0w-we`, desde
`cmd/b3l0w-we/main.go`, que llama a `wecli.Run(os.Args[1:])`:

```bash
b3l0w we <comando> [opciones]   # el core resuelve b3l0w-we
b3l0w we help                   # ayuda
```

> `b3l0w plugin-exec` es otra cosa: corre los scripts `.sh` embebidos en `internal/plugins/scripts/`. Ahí **no** está `we` (sólo `igpu-power-menu.sh`), así que `b3l0w plugin-exec we` no funciona.

El código está en dos capas: la **lógica** (`internal/plugins/we`, este dir) expone structs,
funciones y errores y **no imprime nada**; los **comandos** (`internal/plugins/we/cli`) arman
flags, salida y códigos de exit. Por eso `b3l0w we list --json | jq` funciona sin filtrar logs.

## Comandos

Todos aceptan `--help`. Los que emiten JSON lo hacen **una sola vez** y completo.

| Comando | Qué hace | Dónde vive | Qué escribe en disco |
|---|---|---|---|
| `we list` | catálogo del workshop (tabla o JSON) | `catalog.go` + `cli/list.go` | nada |
| `we info <id>` | detalle de un item, con `properties` | `catalog.go` + `cli/list.go` | nada |
| `we convert --out DIR` | saca el video de un wallpaper | `extract.go` + `cli/convert.go` | `<id>-<slug>.<ext>` y `manifest.json` |
| `we poster --out DIR` | PNG del wallpaper con el motor | `poster.go` + `cli/poster.go` | `<id>.png` y `manifest.json` |
| `we still --file V --out J` | un cuadro de un video local | `cli/still.go` (ffmpeg) | la imagen de salida (atómica: si ffmpeg falla queda la anterior) |
| `we scan --dir R` | lista imágenes/videos de una carpeta | `cli/scan.go` | con `--thumbs`: miniaturas JPEG |
| `we solid --color H --out P` | PNG de un solo color | `cli/solid.go` | el PNG |
| `we deps` | qué falta en el sistema | `deps.go` + `cli/deps.go` | nada |
| `we apply --output O --id ID` | aplica un wallpaper o un video en una salida | `process.go` + `cli/apply.go` | pidfile y log en el estado |
| `we stop [--output O]` | baja los procesos aplicados | `process.go` + `cli/stop.go` | borra pidfiles |
| `we status [--output O]` | qué hay aplicado y si sigue vivo | `process.go` + `cli/status.go` | nada |
| `we compat status\|ensure\|clean` | escenas no soportadas: estado y conversión one-time a MP4 | `compat.go` + `cli/compat.go` | `<id>.mp4` y `<id>.json` en `~/Videos/wallpaper-compat` + índice |
| `we wallhaven search` | búsqueda en la API pública de Wallhaven (tabla o JSON) | `wallhaven.go` + `cli/wallhaven.go` | nada |

## Topes de seguridad

Dos entradas del usuario se usan **como capacidad de memoria**, así que llevan un techo duro.
Sin él, un valor absurdo revienta la máquina (OOM kill del kernel): el comando no "falla", mata
el proceso.

| Comando | Tope | Cómo se calcula | Por qué |
|---|---|---|---|
| `we solid --size` | `8192x8192` | se rechaza `width > 1<<26/height` (dividir, no multiplicar: el producto en `int64` se desborda y el tope se saltaba) | RGBA son 4 bytes por píxel: `100000x100000` son 40 GB de una, y el kernel mata el proceso |
| `we scan --max` | `100000` | se rechaza `max > 100000` | `--max` es la capacidad del slice de resultados: un valor enorme reserva esa memoria de una y mata el proceso |

El tope de `solid` es generoso para un fondo (3840x2160 entra sin problema) y corta el caso
patológico. **No los relajés sin rehacer el cálculo de memoria**: son la defensa contra un input
hostil o un typo.

## Procesos: `apply`, `stop` y `status`

Acá vive el manejo de procesos que antes estaba en Luau dentro del plugin: el motor
(`linux-wallpaperengine`) y los videos locales (`mpvpaper`) se lanzan desde Go, con pidfile, y
`stop`/`status` los verifican y los bajan sin dejar huérfanos.

```bash
b3l0w we apply --id 123 --output eDP-1 --opts '{"fps":30,"silent":true}' --json
b3l0w we apply --kind video --file ~/videos/a.mp4 --output eDP-1 --no-video-loop
b3l0w we apply --kind mpv --id 3619810336 --output eDP-1
b3l0w we status --json
b3l0w we stop --output eDP-1
```

**`apply` es idempotente por salida**: antes de arrancar baja lo que hubiera en ESA salida y no
toca las demás. Así nunca quedan dos renders peleando por la GPU en el mismo monitor, y aplicar
en el segundo monitor no mata el wallpaper del primero (era el bug de `output = "*"`).

**Argv.** El motor recibe `--screen-root <out> --bg <id>` y después los flags de `--opts` y un
`--set-property k=v` por cada propiedad de `--props`. Los `FIELDS` son el port 1:1 de
`lib/engine.luau`, con las mismas reglas: `enum` en `default` no emite flag, el alias `below`
sale como `bottom`, un entero va sin decimales (`30`, no `30.0`) y un valor inválido se
descarta avisando su key. mpvpaper recibe `-l background -o "<opciones>" <out> <file>`, con las
opciones de mpv en **un solo** argumento (`loop`, `--no-audio`, `--hwdec=auto-safe` y
`--video-options` al final, sin comillas simples: acá no hay shell que las interprete).

Un `--opts` con valores fuera de rango **no rompe el apply**: lo válido se aplica y las keys
descartadas vuelven en `warnings`, porque un typo en el panel no puede dejar el escritorio sin
wallpaper. Un `--kind video` sin `--id` usa la ruta del archivo como id: un video local no
tiene id de workshop.

**Modo `mpv` (escenas parciales).** Si el id es de workshop y el índice lo marca
`partial`/`unsupported`, `apply` resuelve solo el MP4 de compatibilidad: lo lanza con
`mpvpaper -vs -p -a FULL -o "no-audio loop" <out> <mp4>` y registra el proceso con `kind:"mpv"`.
Si el MP4 falta o el sidecar quedó viejo, convierte antes de lanzar (sincrónico, con el lock por
id de `compat ensure`). Si la conversión falla, **no rompe el apply**: cae al motor, deja el
motivo al principio del log de la salida y lo devuelve en `notices`. `--kind mpv` fuerza el modo
sin mirar el índice (y falla si el MP4 no se puede generar). Una escena `full` nunca va por acá.

**Estado en disco.** El directorio se resuelve en este orden: `$WE_STATE_DIR`,
`$XDG_RUNTIME_DIR/b3l0w-we`, `~/.local/state/b3l0w-we` y `/tmp/b3l0w-we-<uid>`. Se crea con
`0700` (si ya existía con permisos abiertos se ajusta) y se rechaza si no es un directorio del uid
actual. Adentro:

| Archivo | Qué es |
|---|---|
| `<output>-<hash>.json` | pidfile: `pid`, `id`, `output`, `kind` (`engine`/`video`/`mpv`), `started`, `binary`, `starttime` y, en el modo `mpv`, la foto del índice en `compat`. Se escribe a un temporal y se renombra, así un corte no deja un JSON a medias. El `hash` (djb2 de la salida, 8 hex) evita que `eDP/1` y `eDP_1` compartan archivo; el `output` real va en el JSON |
| `<output>-<hash>.log` | stdout+stderr del proceso; se trunca en cada `apply` y se abre con `O_NOFOLLOW` (un symlink en su lugar no hace que el motor escriba un archivo ajeno) |
| `lock` | `flock` exclusivo alrededor de `apply`/`stop`/`sweep`, **con deadline de 2 s**: dos invocaciones simultáneas no pueden intercalar "bajar el viejo" y "lanzar el nuevo", y una que se cuelga no cuelga a la otra (`otra operación en curso en <dir>`, exit 1) |

**Por qué un lock**: `apply` hace stop + spawn. Sin lock, dos `apply` en paralelo sobre la misma
salida pueden dejar dos procesos o ninguno.

**Identidad, no nombres.** Un proceso es "el motor" sólo si su `argv[0]` es el binario (o, sin
`exec`, un `sh` cuyo script se llama así). Que el nombre aparezca en cualquier argumento no
cuenta: antes un `tail -f …/linux-wallpaperengine` o un `bash -c '… linux-wallpaperengine …'`
entraban como motores y el barrido los mataba. El pidfile además guarda `starttime` (campo 22 de
`/proc/<pid>/stat`): un pidfile viejo no adopta un pid reciclado, y `status` lo da por muerto.

**Nunca mata lo que no es suyo.** Antes de matar, `stop` lee `/proc/<pid>/cmdline` y exige que
nombre el binario **y** la salida del pidfile, y que el `starttime` coincida. La baja es SIGTERM
**al grupo** (`kill(-pid)`, el grupo que armó `setsid`), 2 s de espera y SIGKILL al grupo: el
motor ignora SIGTERM. Después se matan los miembros vivos del grupo que sobrevivieron al líder,
pero **sólo los que son el binario**: un hermano inocente del mismo grupo (un `sh -c`, un
pipeline) no se toca.

**Un solo wallpaper vivo.** `stop` sin `--output` y `Sweep(keep)` recorren los pids del sistema
buscando los binarios exactos (`linux-wallpaperengine`, `mpvpaper`) y bajan a todos menos los que
estén en `keep`. El `keep` no puede matar la salida que se acaba de aplicar; un proceso sin
salida identificable se barre sólo cuando no hay `keep` (es un huérfano de una versión vieja).
Nunca se mata el propio proceso, ni el 1, ni **ningún ancestro**: `we stop` corre dentro de una
shell cuyo argv puede nombrar el motor, y esa shell sobrevive al barrido.

Cada hijo lleva `B3L0W_WE_STATE=<dir>` en el entorno: un proceso marcado con **otro** estado
—otra sesión, otro `WE_STATE_DIR`— no se toca. Sin esa marca, dos sesiones se bajaban los
wallpapers entre sí (y en los tests un paquete mataba los stubs del otro). Los procesos **sin**
marca son huérfanos de una versión anterior y sí se barren: son justo el motivo del barrido.

**`apply` no barre otras salidas, a propósito.** El barrido de huérfanos de todos los monitores
lo hace `stop`; si lo hiciera cada `apply`, aplicar en el segundo monitor mataría el del primero
(es el bug de `output = "*"` que se arregló al mudar el proceso a Go). Quien quiera limpiar
huérfanos tiene `we stop` sin `--output`, que reporta cuántos barrió (`swept`).

**Qué devuelven.** `stop --json` responde `{"ok":true,"stopped":[{"output","pid","id"}],"swept":N}`:
`swept` son los procesos sin pidfile que bajó el barrido, para que "nada que detener" no tape
que mató N. `status --json` responde `{"ok":true,"items":[…]}`.

**Arranque fallido.** Después de `Start()` se espera `ApplyWaitDefault` (**1500 ms**) y, si el
proceso murió, el error trae la **última línea** de su log y el pidfile se borra. La espera es lo
que distingue un wallpaper que carga de una escena que arranca, crea el contexto y muere a los
segundos (con 400 ms pasaba por sana). `--wait-ms N` la configura por invocación (0–60000; 0 usa
el default) y `ApplyRequest.Wait` hace lo mismo desde Go. `apply` no dice "aplicado" cuando el
binario no arrancó: eso era lo que hacía el `runAsync` del plugin con un comando inexistente.

Lo medido con el motor real y el argv del plugin está en
[`docs/performance.md`](docs/performance.md).

## Compatibilidad de escenas (`we compat`)

Una escena que el motor no renderiza bien se convierte **una vez** a un MP4 loop en
`~/Videos/wallpaper-compat/<id>.mp4` (con sidecar `<id>.json`). El pipeline es Xvfb +
motor forzado a X11 por software + `ffmpeg -f x11grab`, el del spike C0; no se usa el
conversor de terceros. El MP4 graba lo que el engine puede renderizar: no recupera los
shaders rotos, sólo mejora rendimiento y continuidad.

```bash
b3l0w we compat status 3619810336 --json
b3l0w we compat ensure 3619810336 --duration 4
b3l0w we compat clean --id 3619810336
b3l0w we compat clean --orphans
```

**Detección y reproducción.** `apply` clasifica el log del motor al aplicarlo: `partial` si
tiene un error conocido (`GLSL`, `compilation error`, `Parsing Failed`, `Failed to setup object`,
`ScriptEngine`, `createLayerScript failed`, `SyntaxError`, `mismatched #endif`), `full` si
está limpio y `unknown` si no hay texto. El estado vive en el índice
`~/.local/state/b3l0w/we/compat.json` (escritura atómica, tolerante a JSON corrupto), y
`list --json` / `status --json` lo exponen como `compat: {state, video}` — `unknown` cuando
el id no está clasificado. Un video aplicado con `mpvpaper` tiene el id igual a su ruta, así
que también reporta `unknown`.

Un id `partial`/`unsupported` se **reproduce con su MP4**: `apply` lo resuelve solo (o convierte
si falta) y registra `kind:"mpv"` en el pidfile, así `status --json` y `list --json` muestran el
modo y el `compat` real. Un `apply` posterior a una conversión fallida sigue por el motor con el
motivo en `notices` y en el log: nunca deja el escritorio sin wallpaper por compatibilidad.

**Conversión.** `ensure` no reconvierte si el MP4 existe y el sidecar coincide con el
`scene.pkg` (size+mtime); `--force` lo ignora. La duración sale del `preview.gif` redondeada
hacia arriba (sin preview, 30 s) y se puede fijar con `--duration` (1–600). El render usa el
primer display libre entre `:90` y `:99` con `Xvfb`, el motor en X11 puro
(`XDG_SESSION_TYPE=x11`, `LIBGL_ALWAYS_SOFTWARE=1`, sin `WAYLAND_DISPLAY`) y espera a que el
root deje de estar negro antes de grabar: con llvmpipe el contexto tarda ~5 s y una espera
fija producía un clip negro. Escribe a `<id>.mp4.tmp`, valida con `ffprobe` y publica con
`rename`. Un lock por id (`O_CREATE|O_EXCL` con pid y stale por pid muerto) impide dos
conversiones simultáneas, y los hijos (Xvfb y motor) se bajan por grupo al terminar, nunca
por patrón. El contrato completo, el índice y el sidecar están en
[`docs/compat.md`](docs/compat.md).

## El wallpaper sólido (`we solid`)

Genera un PNG de un solo color con la biblioteca estándar (`image/png`), sin ffmpeg ni motor.
Acepta `#rrggbb` y `#rgb` (este último se expande duplicando cada dígito: `#f0a` → `#ff00aa`),
También el valor sin `#`; cualquier otra cosa se rechaza con error. El PNG es opaco (alpha
`255`), sin canal transparente. Tamaño default `3840x2160`, override con `--size ANCHOxALTO`.
Imprime por stdout la ruta del PNG.

**Nunca pisa un archivo que ya existe** sin `--overwrite`: avisa por stderr y deja el
archivo como estaba (misma regla que `convert` y `poster`). El PNG se escribe a un
temporal en la misma carpeta y se renombra al final, así que el destino nunca queda a
medias.

**Paletas**: el módulo **no maneja paletas**. No hay concepto de paleta, tema ni colección acá:
el color entra ya resuelto como un hex por `--color` y sale como un PNG de ese color. Las
paletas viven en el plugin de Noctalia (verificar: el plugin está en otro repo, `b3l0w-plugins`,
así que no se puede verificar desde acá qué paleta le pasa).

## Búsqueda en Wallhaven (`we wallhaven search`)

Es el cliente HTTP de la API pública (`https://wallhaven.cc/api/v1/search`) que antes corría en
Luau dentro del plugin, en `lib/wallhaven.luau` más el `wallhaven_fetch` del service. La
normalización y el orden de los parámetros son **los mismos** (`lib/wallhaven.luau` es el
contrato): un resultado de acá se aplica sin tocar el panel.

```bash
b3l0w we wallhaven search --page 1 --query gato --json
b3l0w we wallhaven search --purity nsfw --sorting views --ratios 16x9 --res 3840x2160
b3l0w we wallhaven search --res 1920x1080 --resmode exact --order asc
b3l0w we wallhaven search --sorting random --seed aB3d5f --page 2 --json
```

El JSON es un documento único:

```json
{"items":[{"id":"8x9k2","title":"3840x2160","type":"wallhaven",
           "full":"https://w.wallhaven.cc/full/8x/wallhaven-8x9k2.jpg",
           "thumb_url":"https://th.wallhaven.cc/lg/8x/8x9k2.jpg",
           "page_url":"https://wallhaven.cc/w/8x9k2","bytes":2417345,"purity":"sfw"}],
 "page":1,"last_page":5}
```

**`sorting=random` y `--seed`.** Sin seed la API sortea de nuevo en cada página: dos páginas del
mismo filtro no comparten items y el merge por id pierde resultados (D6). `--seed` toma
exactamente 6 caracteres alfanuméricos (la forma de `meta.seed`) y fija la secuencia, así que la
página 2 continúa la 1. Con `sorting=random` el documento suma la semilla que usó la API
(`"seed":"aB3d5f"`) para reusarla en la página siguiente; es `omitempty`, así que en el resto de
los órdenes el JSON es el de antes. Una semilla con otra forma es error de uso en el CLI, y
`BuildWallhavenURL` sólo agrega `seed=` cuando tiene esa forma: la URL default no cambia.

**Filtros.** `--purity` y `--categories` aceptan el nombre o el código crudo de tres bits
(`sfw=100`, `sketchy=010`, `nsfw=001`, `all=111`; `general=100`, `anime=010`, `people=001`, y
`000` se traduce a `111` como en el panel, donde "ninguna marcada" es "todas"). `--sorting`
default `toplist`; `--res` con `--resmode atleast` (default) va como `atleast=`, con `exact` como
`resolutions=`; `--ratios` sólo viaja si está en la lista de la API. `--res` se valida:
`ANCHOxALTO` con 2 a 5 dígitos por lado (`1920x1080`; `1920X1080` se normaliza a minúsculas), y
`--resmode` sin `--res` es error de uso — un modo de resolución sin resolución no filtra nada.

**`toplist` sólo trae el ranking.** Con `--sorting toplist` (el default, heredado del Luau) la API
devuelve sólo los wallpapers del top: una búsqueda con texto que no matchea ninguno sale con
`items: []` y `last_page: 1`, que es un resultado válido y no un error (`--query landscape`
devuelve 24; `--query gato` devuelve 0). Para texto conviene `--sorting relevance` o
`date_added`, que sí buscan en todo el catálogo.

**Un flag inválido es error de uso, no un default.** `--sorting`, `--purity`, `--categories`,
`--order`, `--resmode`, `--ratios`, `--res`, `--seed` y `--page` se validan en el CLI y salen con
1 nombrando el flag. `BuildWallhavenURL` sí cae al default como el Luau, porque es la función de
biblioteca; la diferencia es a propósito: el CLI no puede convertir `--sorting caro` en `toplist`
sin avisar.

**Limpieza de entradas.** En `--query` quedan letras ASCII, dígitos, `-` y `_`; todo lo demás
—puntuación y espacios Unicode incluidos— cuenta como separador, los espacios se colapsan y las
palabras se unen con `+`: `"gato,negro"` → `gato+negro`, `"gato\u00a0negro"` → `gato+negro`,
`"café"` → `caf`. Es una mejora deliberada sobre el Luau, que **borraba** la puntuación y pegaba
dos palabras en una (`gatonegro`, 0 resultados con exit 0) y con un espacio duro se comía el
separador. Una query que queda vacía no se envía (el Luau manda `q=` vacío). En `--res` el CLI
valida la forma y `cleanWallhavenRes` queda como red de seguridad de la biblioteca.

**La key nunca se imprime.** Va en la cabecera `X-API-Key` (no en la URL, que sí va a los logs) y
sale de `--api-key` o de `WALLHAVEN_API_KEY`: el flag manda, y `--api-key=` **vacío** desactiva la
del entorno a propósito (probar sin key teniéndola exportada). Sin key la API sólo devuelve SFW. Se
tacha del texto de cualquier error —status != 200 **y** un 200 con `{"error": …}`— y un typo en el
flag (`--apikey=«key»`) reporta sólo el nombre del flag, nunca el valor: stderr va a
systemd/CI, que es justo donde no puede quedar una credencial.

**Redirects.** `NewWallhavenHTTPClient` acota la cadena a 5 saltos, rechaza bajar de https a otro
esquema y borra `X-API-Key` cuando el salto cambia de host: `net/http` sólo protege
`Authorization` y `Cookie`, así que una cabecera propia viajaría a donde diga el `Location`. Un
`HTTPDoer` inyectado se respeta tal cual (es lo que usan los tests).

**Errores, no JSON vacío.** Status distinto de 200 → error con el status y el cuerpo recortado a
160 caracteres en una línea. Un JSON sin `data` → error con el `error` de la API si existe
(`{"error":"Unauthorized"}`). `last_page` nunca baja de 1 y `items` es `[]`, no `null`. El
timeout es de 10 s si el contexto no trae deadline propio. Un cuerpo de más de 1 MiB se reporta
como tamaño (`respuesta demasiado grande`), no como «JSON inválido»: el diagnóstico no puede
mandar a mirar el parser.

**Un item raro no hunde la página.** Un `id` que no es string (o vacío) saltea **ese** item y el
resto se devuelve; `file_size` acepta número o string numérica (si no, 0); `resolution` numérica
se usa como título; `last_page` acepta string numérica (si no, 1); un elemento de `data` que no es
objeto se saltea. Sólo un `data` que no es lista es error. El Luau conserva el item con `id: ""`;
acá se descarta a propósito, porque sin id no hay nada que aplicar.

## Escaneo de una biblioteca de imágenes (`we scan`)

El criterio es recursivo con `--depth` (default 2), salteando directorios ocultos (`.algo`) y
`node_modules`, y también archivos ocultos. Extensiones: imágenes `.jpg .jpeg .png .webp .bmp
.avif .gif .tif .tiff` y videos `.mp4 .webm .mkv .mov .avi .m4v`, elegidas con `--kind
image|video`; `--extensions` imprime la lista en JSON y sale. Con `--json` el resultado es un
array de objetos con `id`, `file`, `type`, `size`, `mod`, `name`, `title` y `thumb` (opcional):
`title` es el nombre del archivo sin extensión con `_` y `-` convertidos en espacios, porque sin
él la tarjeta mostraba la ruta absoluta.

`--thumbs DIR` genera un JPEG por imagen con ffmpeg, en cuatro procesos en paralelo, reusado
mientras el original no cambie de fecha. Cada miniatura se escribe a un temporal y se
renombra al final: un ffmpeg cortado no deja un JPEG a medias que el caché daría por
fresco en la corrida siguiente. El nombre es `v-<djb2(ruta)>.jpg`: es el **mismo**
esquema que usa el plugin en Luau (`video_thumb_path`), así que si cambiás la fórmula hay que
cambiarla allá o el plugin deja de encontrar las miniaturas.

`DefaultRoot` es otra cosa y no va con `scan`: devuelve la **primera raíz del workshop de
Steam** que exista en disco, probando en orden `~/.steam/steam/…`, `~/.local/share/Steam/…` y
`~/.steam/root/…`, todas terminadas en el subpath `WorkshopSub`
(`steamapps/workshop/content/431960`). Si ninguna existe devuelve un error que lista las rutas
probadas.

## El catálogo del workshop

`Scan` recorre la raíz y lee el `project.json` de cada carpeta de nombre numérico (los ids del
workshop), normalizándolo a un `Item`. El `type` viene con capitalización inconsistente
(`Video`, `video`): `NormalizeType` lo baja a minúsculas y lo unifica a `video | scene | web |
unknown`. `Filter(items, typ, query)` filtra por tipo y busca en el título o en el id; un tipo que no
existe (`videoz`) no matchea con nada en vez de devolver el catálogo entero, y `unknown` es
un tipo legítimo que filtra por los items sin tipo conocido. `Find(items, id)` busca uno por
id. `Slug` convierte el título en un nombre de archivo seguro (kebab-case, 60 caracteres
máximo; las letras acentuadas se transliteran, no se pierden: `Café Münster Ñandú` →
`cafe-munster-nandu`) y `OutputName` arma `<id>-<slug>.<ext>`.

El `file` y el `preview` del `project.json` (que baja Steam, no lo escribió el usuario) se
**resuelven dentro de la carpeta del item**: una ruta con `..`, absoluta o un symlink que
apunte afuera deja el item roto con `Err` cargado y `File` vacío, en vez de apuntar a un
archivo cualquiera del disco. `Properties`
conserva el bloque `general.properties` **tal cual** (sin interpretarlo): es lo que el plugin
usa para configurar cada fondo. **Un item roto no aborta el catálogo**: si falta o no se puede
parsear el `project.json`, vuelve con `Err` cargado y el resto sigue.

## Dependencias externas (`we deps`)

`CheckDeps(ctx, root)` sondea el entorno y devuelve un `Deps` con cinco bloques: `Engine`,
`Ffmpeg`, `Ffprobe`, `Workshop` y `Record`. **Nunca falla por una dependencia ausente**: lo que
falta queda con `Ok=false` y el CLI decide el exit code (`we deps` sale con 2 si falta `ffmpeg`
o el workshop). `MissingDeps()` devuelve las **obligatorias** que faltan: `ffmpeg` y `workshop`
— el motor es opcional, porque los videos se extraen sin render, así que no entra en la lista.
`Summary()` arma una línea legible (`engine:ok ffmpeg:falta workshop:ok 41 items …`) para el
modo tabla: el bloque del workshop usa el mismo par `ok`/`falta` que los demás, así un
workshop inexistente y uno vacío se distinguen. El sondeo de
versión tiene timeout de 3 s: si un binario se cuelga, `we deps` no se queda esperando. `Record`
decide si se puede grabar video de un wallpaper renderizado: hacen falta `grim` (capturar
frames) y el motor, y se reporta el primer faltante.

`Locate` (ffmpeg) y `LocateProbe` (ffprobe) resuelven el binario en este orden: el `PATH`;
después `~/.hermes/tools/ffmpeg-*/bin/`, ordenados por versión (la más nueva primero: `ffmpeg-10.0`
gana sobre `ffmpeg-9.0`, que alfabéticamente pierde) (ffprobe se busca ahí mismo, como hermano
del ffmpeg, porque el tarball los trae juntos); y por
último `B3L0W_FFMPEG_DIR`, que manda **sólo** ese directorio. Si no aparece, el error lista las
rutas probadas.

## Extracción de video (`we convert`)

`Extract(ctx, item, opts)` saca el video de un wallpaper de tipo `video` sin tocar el motor.
**Camino rápido**: si el origen ya es `.mp4`, el formato pedido es `mp4` y el `CRF` es 0, se
copia byte a byte (0 GPU, ~1 s) — es la regla `copyable`. **Camino lento**: si no, se recodifica
con ffmpeg (`libx264` + `yuv420p` para mp4, `libvpx-vp9` para webm, siempre `-an` porque un
wallpaper no usa el audio, y `-preset veryfast`). **Nunca sobreescribe** sin `Overwrite`: si el
destino existe devuelve `Result{Skipped: true}` con el tamaño del existente. Escribe a un
temporal en el mismo directorio y recién ahí renombra, así el destino nunca queda a medias. Sólo
funciona para `type == "video"`; para `scene`/`web` el error sugiere el método `record`. `Probe`
(ffprobe) devuelve duración, ancho, alto y codec del primer stream de video, y `Run` ejecuta un
binario devolviendo, si falla, un error con las últimas 20 líneas de su stderr.

> **Gap conocido**: `--method` se parsea y se valida, pero `convert` siempre llama a `Extract`; el valor nunca se lee. El método `record` que anuncia el `--help` no está implementado en esta capa. `we deps` sí reporta si `record` sería viable (`grim` + motor).

## El manifest

`manifest.json` es el índice de lo generado: un `Entry` por wallpaper con `id`, `title`, `type`,
`status` (`ok | skipped | failed`), `file`, `source`, `method`, `bytes`, `duration`, `width`,
`height` y `error`. `SaveManifest` escribe de forma **atómica** (serializa a un temporal, lo
sincroniza y recién ahí lo renombra), así que un corte a mitad de escritura deja el manifest
anterior intacto. `LoadManifest` envuelve `os.ErrNotExist` si no está, para que el llamador
decida si arranca uno nuevo; un manifest vacío o truncado es error y nunca se ignora en
silencio. Una `version` que no sea la del contrato (`ErrVersionDesconocida`) también es error:
un manifiesto de una versión futura tiene una forma de `items` que este código no entiende, y
reescribirlo pisaría campos ajenos. Por eso `we convert` y `we poster` **no tocan** un
manifiesto así: fallan con un error en vez de rehacerlo. `Upsert` reemplaza el `Entry` con el mismo id o lo agrega al final. Los tags JSON del
manifest son **el contrato con el plugin de Noctalia**: no se tocan sin coordinar con el plugin.

## Decisiones técnicas (y por qué)

1. **El paquete no imprime** — la salida la arma `cli`, para que stdout sea parseable por `jq`.
2. **El catálogo es tolerante a fallos** — un item roto vuelve con `Err` en vez de abortar el
   scan.
3. **Ningún proceso del motor queda vivo** — el engine no termina tras capturar, así que el
   paquete lo mata y lo cosecha; sin ese kill un wallpaper que no renderiza cuelga el lote.
   Para los wallpapers aplicados la regla es la opuesta: el proceso **tiene** que sobrevivir al
   CLI, así que se desprende con `setsid` y se anota en un pidfile.
4. **El PNG se valida antes de aceptarlo** — `pngComplete` exige firma PNG y chunk `IEND`.
5. **ffmpeg nunca se asume en el PATH** — `Locate`/`LocateProbe` miran las copias portables.
6. **Todo comando externo tiene timeout** — 2 min por render, 3 s por sondeo de versión.
7. **Sólo biblioteca estándar** — cero dependencias externas de Go.
8. **La red de Wallhaven vive en Go, no en Luau** — el cliente HTTP estaba en el service del
   plugin; acá tiene timeout de 10 s, cliente inyectable y tests con `httptest`, y el panel deja
   de hacer red dentro de un callback. La forma del JSON es la del Luau; la coerción de tipos y la
   limpieza de `--query` son más tolerantes a propósito (un item raro no puede costar la página,
   y la puntuación separa palabras en vez de pegarlas).

## Archivos del módulo

Las filas anteriores a `cli/` son el paquete `we` (lógica); las de `cli/` son el subpaquete
`wecli` (comandos). Fuera del módulo: `cmd/b3l0w-we/main.go` (wiring) y `SPEC-we.md` (contrato con
el plugin, en la raíz del repo).

| Archivo | Qué hace |
|---|---|
| `doc.go` | documentación del paquete y sus invariantes |
| `catalog.go` | `DefaultRoot`, `NormalizeType`, `LoadProject`, `Scan`, `Filter`, `Find`, `ItemForID`, `Slug`, `OutputName` |
| `compat.go` | `ClassifyLog`, `CompatEntry`, `CompatStatus`, `Convert`, `CompatEnsure`, `CompatVideoFresh`, `Lock`, `ProbeDuration`, `CompatDir`, `CleanCompat`: escenas a MP4 y su reproducción |
| `deps.go` | `Deps`, `CheckDeps`, `MissingDeps`, `Summary`, `ToolOK`, `WorkshopOK`, `RecordOK` |
| `extract.go` | `Extract`, `ExtractOptions`, `Result`: copia o recodifica el video |
| `ffmpeg.go` | `Locate`, `LocateProbe`, `Run`, `Probe`: localización y ejecución de ffmpeg |
| `manifest.go` | `Manifest`, `Entry`, `LoadManifest`, `SaveManifest`, `Upsert` |
| `poster.go` | `Poster`, `Posters`: PNG por wallpaper vía `--screenshot` del motor |
| `process.go` | `EngineFields`, `OptionsArgv`, `PropertiesArgv`, `VideoArgv`, `CompatMpvArgv`, `StateDir`, `ApplyWaitDefault`, `Apply`, `Stop`, `Sweep`, `Status`: procesos del motor, de mpvpaper y del MP4 de compatibilidad |
| `wallhaven.go` | `WallhavenOptions`, `WallhavenItem`, `WallhavenResult` (con `Seed`), `HTTPDoer`, `BuildWallhavenURL`, `SearchWallhaven`, `ValidWallhavenSeed`: cliente de la API de Wallhaven |
| `cli/root.go` | dispatch, help y códigos de salida |
| `cli/list.go` | `we list` y `we info` |
| `cli/convert.go` | `we convert`: extrae y actualiza el manifest |
| `cli/poster.go` | `we poster`: renderiza PNGs y actualiza el manifest |
| `cli/still.go` | `we still`: un cuadro de un video |
| `cli/scan.go` | `we scan`: imágenes/videos de una carpeta + tope de `--max` |
| `cli/solid.go` | `we solid`: PNG de un color + tope de `--size` |
| `cli/thumbs.go` | `we scan --thumbs`: miniaturas JPEG en paralelo |
| `cli/deps.go` | `we deps`: tabla o JSON del estado del entorno |
| `cli/apply.go` | `we apply`: valida flags, arma el request y lanza el proceso |
| `cli/stop.go` | `we stop`: baja por salida o todo, con `stopped: []` |
| `cli/status.go` | `we status`: fila por proceso con `alive` y ruta del log |
| `cli/compat.go` | `we compat status\|ensure\|clean`: flags, conversión y limpieza |
| `cli/wallhaven.go` | `we wallhaven search`: flags, validación y tabla/JSON |
| `cli/*_test.go` | suite del subpaquete de comandos: parseo de flags, salida y códigos de exit |
| `cli/tests.md` | qué prueba cada test del subpaquete `wecli` |
| `cli/bugs.md` | bugs del subpaquete `wecli` y sus arreglos |
| `docs/performance.md` | medición del motor (CPU, RSS, frecuencia GT, vivo a 20 s) con el argv del plugin y su conclusión |
| `docs/compat.md` | compatibilidad de escenas: estados, índice, sidecar, carpeta, comandos y pipeline de conversión |
