# Revisión de integridad del backend de `b3l0w/ytmusic` (contexto cero)

Fecha: 2026-12-13 · Repo: `/home/b3low-z3r0/Documents/Github/Cli/b3l0w-cli`
Rama: `main` · HEAD: `c2e8f0f` (el encargo decía `c64e9b9`; el rework de ytmusic
`37d43ee` está mergeado, confirmado en `git log -- internal/plugins/ytmusic/`).

## Resumen

Se revisaron los 16 archivos Go del paquete `ytmusic`, los 6 del subpaquete
`cli/`, los 21 archivos de test y los tres documentos (`README.md`, `bugs.md`,
`tests.md`), más el contrato real con el front (los `.luau` de
`Plugins/branches/ytmusic/ytmusic/`, que es quien consume el JSON).

La base ya está fuerte: `bugs.md` cierra Y1–Y20 y T1–T12 con tests que
verifican cada arreglo, y el README declara la cobertura real con un test que
la mide. Las afirmaciones del README que se pudieron verificar **se sostienen**
(detalle al final). No hay hallazgos ALTO: **el contrato de JSON con el front
se sostiene** (campos, tipos, `null` vs ausente, paginación y `ok/error`
coinciden con lo que consume `service.luau`).

Lo que queda son huecos de robustez y de contrato en la capa CLI y en el ciclo
de vida de la cola: 11 MEDIO y 12 BAJO. Los más graves son que **`next --play`
avanza el cursor en disco aunque la reproducción falle**, que **`Play` mata lo
que sonaba antes de saber si puede reemplazarlo**, y que **el parser de flags
ignora en silencio los flags desconocidos y rompe con los valores que empiezan
con `--`** (que es justo lo que manda el front).

Verificación ejecutada en este repo:

```console
$ go build ./... && go vet ./internal/plugins/ytmusic/...
BUILD OK
VET OK
$ go test ./internal/plugins/ytmusic/... -count=1 -cover
ok  github.com/Below-Z3R0/b3l0w-cli/internal/plugins/ytmusic        36.384s  coverage: 88.1% of statements
ok  github.com/Below-Z3R0/b3l0w-cli/internal/plugins/ytmusic/cli     2.537s  coverage: 77.9% of statements
```

Las cifras del README (88,1 % / 77,9 %) coinciden con la medida de hoy, y
`TestElREADMEDeclaraLaCoberturaReal` lo fija.

## Hallazgos

| ID | Sev | Archivo:línea | Consecuencia | Fix |
|---|---|---|---|---|
| R01 | MEDIO | `cli/radio.go:51` + `cli/radio.go:76-80` | `next --play` avanza y **persiste** el cursor dentro de `Next` (`radio.go:201` → `SaveSession`) y sólo después reproduce. Si `Play` falla (yt-dlp roto, mpv que no arranca), el comando sale con 1 pero la sesión en disco ya tiene el cursor avanzado. El front sólo actualiza su cursor en el camino de éxito (`playback.luau:154-156`), así que el panel queda un tema atrás del disco: el siguiente "next" salta una canción que el usuario nunca oyó. | Reproducir antes de persistir: que `Next` acepte un callback o devuelva la sesión sin guardar y que el CLI guarde el cursor sólo después de un `Play` exitoso. Mínimo: si `Play` falla, volver a guardar la sesión con el cursor anterior (rollback). |
| R02 | MEDIO | `player.go:105` | `Play` llama `Stop(dataDir)` **antes** de resolver la metadata (`player.go:112-139`) y antes de lanzar el reproductor. Si la metadata no se puede resolver (yt-dlp ausente o roto, red caída) o el proceso nuevo no arranca, el error se devuelve pero **la música que sonaba ya está muerta**: el panel queda en silencio y con un error. Contradice el propio comentario del comando ("matar y relanzar van en la misma operación", `player.go:93-94`). | Matar el reproductor viejo al final: resolver la metadata, lanzar el nuevo, esperar el socket y recién entonces `Stop` del anterior (o conservar el PID viejo en `player.json` hasta que el nuevo esté listo). |
| R03 | MEDIO | `cli/flags.go:19-56` | Un flag **desconocido con valor** se ignora en silencio. Comprobado: `b3l0w ytmusic status --bogus value` sale con 0 y ejecuta el comando normal. Un typo en el front (`--continuiton`, `--countr`) produce la primera página en vez de la siguiente, sin ningún error. Y el caso hermano es confuso: un flag desconocido **sin** valor da "falta el valor de --bogus" (exit 1), como si fuera un flag válido. | Una lista blanca de flags por comando, en un solo lugar (el parser), y todo flag desconocido sale con 2 y el nombre del flag. Que el mismo parser sirva a los tres casos: conocido con valor, conocido sin valor, desconocido. |
| R04 | MEDIO | `cli/flags.go:44` | Un valor que empieza con `--` no se puede pasar: el parser lo toma por el flag siguiente. Comprobado: `b3l0w ytmusic play ABC --title "-- Woah" --json` → `{"error":"falta el valor de -- Woah"}`, exit 1. Consecuencia: una canción cuyo **título o artista** empieza con `--` no se puede reproducir, y una búsqueda de "--2024" falla. El front manda `--title`/`--artist`/`--duration` con el texto crudo (`playback.luau:26-36`). | Aceptar la forma `--flag=valor` (el parser ya la soporta, `cli/flags.go:36-39`) y que el front la use para los textos; o en el parser, tratar el token siguiente como valor si no es el nombre de un flag conocido. |
| R05 | MEDIO | `cli/flags.go:27-29` | `--` no corta el parseo: se lo salta y sigue interpretando el resto como flags. Comprobado: `b3l0w ytmusic search -- --json` → el `--json` se aplicó como flag y la consulta quedó vacía ("search: falta la consulta"). Consecuencia: cualquier posicional que empiece con `--` se come. | Al ver `--`, empujar todos los tokens restantes a `pos` tal cual y terminar el bucle. |
| R06 | MEDIO | `radio.go:97-108` | Cada `radio` escribe una sesión nueva en `sessions/` y **nada las borra**: `Radio` → `SaveSession` → `sessions/<id>.json`; `LoadSession`, `Next`, `Queue` y `Shuffle` nunca borran una sesión vieja. El front abre una radio en cada click sobre una canción (`playback.luau:96` llama `radio <id>` sin `--session`, así que cada vez genera un id nuevo). Consecuencia: el state dir crece sin límite, con un JSON de cola completa (~20-50 canciones) por click. | Podar en `SaveSession`: conservar sólo las N sesiones más recientes (y la de `current.json`). Alternativa: que `radio` reutilice la sesión activa cuando el seed no cambió. |
| R07 | MEDIO | `radio.go:236-243` | `fetchMore` se come el error: `if err != nil { return nil, "" }`. Si la red falla al pedir la tanda siguiente, `Next` sigue al camino del rebase y termina diciendo "la radio se agotó y no se pudo sembrar otra desde X: ...". El usuario ve "se agotó" cuando lo que pasó fue un fallo de red, y el error real (timeout, 403, playability) se pierde. | Devolver el error desde `fetchMore` y envolverlo en el mensaje de `Next`: "no se pudo pedir la tanda siguiente: %w" vs "la radio se agotó". |
| R08 | MEDIO | `parse_songs.go:235-253` | `songsFromRenderers` hace **dos pasadas**: todos los `musicResponsiveListItemRenderer` primero y todos los `playlistPanelVideoRenderer` después. La cola de la radio se arma con `songsFromRenderers` (`radio.go:78`), y el watch-next trae la estantería secundaria (type "más de ...") en la forma responsive. Si el payload real trae las dos formas, la cola empieza por la estantería secundaria y el automix queda al final: la semilla no es la primera canción y el orden de `next` no es el de YouTube. Los fixtures del repo (`radioPayload`) sólo cubren la forma de panel, así que esto no está probado. **No verificado contra la API real.** | Recorrer el árbol **una sola vez** y recolectar las dos formas en el orden del documento, en vez de concatenar dos listas. |
| R09 | MEDIO | `thumbs.go:104-144` + `thumbs.go:63` | La descarga no valida que lo que baja sea una imagen: guarda el cuerpo como `.jpg` si tiene ≥ 512 bytes (`thumbs.go:136`). Y el chequeo de caché acepta **cualquier** archivo con `Size() > 0` (`thumbs.go:63`). Consecuencia: una página de error HTML (o una imagen truncada) se escribe en la ruta de la portada y queda **cacheada para siempre**: el panel muestra una imagen rota hasta que se borre el directorio a mano. | Validar `Content-Type: image/*` (o los bytes mágicos) antes de renombrar, y usar el mismo umbral de 512 bytes en el chequeo de caché; si el contenido no es una imagen, no se cachea. |
| R10 | MEDIO | `cli/radio.go:99-101` | El comando `queue` baja las portadas con `context.Background()`: sin deadline ni cancelación. Los otros comandos tienen 40-45 s (`cli/feed.go:22`, `cli/radio.go:22,45`). Con `--limit 20` y 5 a la vez (`thumbs.go:71`) son 4 tanda de hasta 12 s cada una: casi 50 s sin poder cortarse. | Usar un `context.WithTimeout` como en los demás handlers (40 s) y pasarlo a `Thumbs`. |
| R11 | MEDIO | `player.go:265-286` | Cuando el estado no se puede validar (`ours()` es falso: un `player.json` de una versión anterior sin `startTime`, o un PID reciclado), `Stop` **no mata** nada pero igual borra el socket (`player.go:285`). El mpv sigue sonando sin canal de control y el siguiente `Play` arranca un **segundo** mpv: dos reproductores peleando por el dispositivo de audio, que es justo lo que el comentario del comando evita ("matar y relanzar van en la misma operación para que no queden dos mpv peleando por el dispositivo de audio", `player.go:93-94`). Es el trade-off fail-closed de Y1, pero borrar el socket lo convierte en irrecuperable. | Si el estado no es validable, **no** borrar el socket (así el mpv sigue siendo controlable) y reportar el huérfano en el error; o validar por `argv[0]`+`starttime` del grupo. Como mínimo, dejar el socket si el proceso sigue vivo. |
| R12 | BAJO | `cli/flags.go:68-79` | `number` ignora el error de `fmt.Sscanf` (`cli/flags.go:74`). `--limit abc` cae al default 24 y `--seconds abc` cae a 0, en silencio. Es el mismo patrón que Y16 arregló para el posicional de `seek`, pero el camino del flag quedó sin arreglar: `seek abc` falla y `seek --seconds abc` salta a 0. | Mirar el error de `Sscanf` y fallar con "no es un número", como hace el posicional. |
| R13 | BAJO | `cli/flags.go:36-39` | Una bandera booleana con `=` no se parsea como bandera: `--json=false` deja `values["json"]="false"` y `bools["json"]` en false. Comprobado: `b3l0w ytmusic status --json=false` imprime texto humano, no JSON. Si el front llegara a mandar esa forma, el plugin recibiría texto donde espera JSON. | Si el flag es booleano y trae `=`, parsear el valor ("true"/"false"/"1"/"0") o rechazarlo con un error de uso. |
| R14 | BAJO | `client.go:128-131` | El reintento tras un error de lectura del cuerpo hace `continue` sin pasar por `waitBeforeRetry` ni por la comprobación de `ctx.Err()`. El README promete "400 ms de espera entre ellos" y el centro de T11 es "con el contexto cancelado no se espera": las dos reglas se cumplen en el fallo de red y en el 5xx, pero no en la lectura. | Reutilizar la misma rama que el fallo de red: mirar `ctx.Err()` y llamar a `waitBeforeRetry(attempt)` antes de `continue`. |
| R15 | BAJO | `player.go:163` | Si `processStartTime(pid)` falla, el estado se escribe **sin** `startTime` (`player_state.go:29`, `omitempty`). Como `ours()` exige `StartTime != 0` (`player_state.go:103`), ese reproductor queda sin control: `Stop` no lo mata y `Status` lo declara parado y borra el estado. Consecuencia: un mpv que este mismo código arrancó puede quedar huérfano e imparable. | Tratar el arranque como fallido cuando `started == 0`: matar el grupo con `killStarted` (el mismo camino que el fallo de `writeJSON`, `player.go:176-182`) y devolver error. |
| R16 | BAJO | `durations.go:110` | `videoSeconds` no aplica el techo de `maxDurationSeconds`, al contrario que `parseSeconds` (`player.go:86`) y `durationToSeconds` (`durations.go:38`). Un `lengthSeconds` raro de la red (p. ej. "5000000000") entra entero y el panel muestra un reloj de 58 años ("6944444:04"). Contradice la decisión del README ("Los números que llegan de la red se recortan"). | Aplicar el mismo techo: si `seconds > maxDurationSeconds`, devolver 0 (o un error). |
| R17 | BAJO | `store.go:14-35` | `DataDir` mira `NOCTALIA_STATE_HOME` y después `HOME/.local/state`, pero **no** `XDG_STATE_HOME`, que sí mira el módulo hermano (`internal/plugins/anilist/token.go:26`). Con `XDG_STATE_HOME` puesto, el data dir por defecto del CLI es distinto del que usa el host → un comando manual lee o escribe el estado de otra instalación. | Igualar la precedencia al de `anilist`: `NOCTALIA_STATE_HOME` → `XDG_STATE_HOME` → `HOME/.local/state`. |
| R18 | BAJO | `player.go:46-49` | `resolveMetadata` no captura la stderr de `yt-dlp`: el error es "play: no se pudo resolver la metadata: exit status 1", sin una pista de qué dijo yt-dlp (que es justo lo que el usuario necesita para arreglarlo). | Poner un buffer limitado en `cmd.Stderr` y agregar la última línea al error. |
| R19 | BAJO | `home.go:55-72` | `expandFirstPlaylist` abre **todas** las tarjetas de playlist hasta que una traiga canciones: en el peor caso, N peticiones HTTP (25 s cada una como máximo) contra un presupuesto de 45 s del CLI. Con la red lenta, `home` falla entero en vez de devolver una lista. | Probar las primeras 2-3 tarjetas y cortar en el deadline del contexto; con la red normal la primera tarjeta es la buena. |
| R20 | BAJO | `cli/player.go:27-32` | El flag `--duration` llena `Song.Duration` pero no `Song.Seconds`, así que `playerFile.Seconds` queda en 0 (`player.go:170`) y el estado "starting" muestra duración 0 en vez de la del catálogo (`player.go:350`). El front sí manda `--duration` (`playback.luau:33-36`). | Exportar el parser del reloj (`SecondsFromClock`, junto a `Clock`) y usarlo en el CLI para llenar `Seconds`. |
| R21 | BAJO | `radio.go:104-107` | `SaveSession` escribe la sesión y **después** `current.json`. Si el segundo write falla, la sesión nueva queda guardada pero el puntero sigue apuntando a la anterior: `next`/`queue` sin `--session` avanzan la sesión vieja. | Escribir el puntero con control de error y, si falla, avisar que la sesión activa no cambió (o revertir el primer write). |
| R22 | BAJO | `cli/flags.go:37,45` + `playback.luau:96,99-100` | Un flag repetido se queda con el **último** valor, en silencio. El front manda `--limit 18` y después `--limit 24` en el mismo `radio` (`playback.luau:96` + `state.dataArgs(true)`), así que la intención de "18 para la cola" se pierde y quedan 24. | El backend debería rechazar un flag repetido con valores distintos; o el front debería usar nombres distintos (`--queue-limit` / `--thumbs-limit`). |
| R23 | BAJO | `cli/usage.go:20-24` | El texto de uso no documenta los flags que el front usa (`--session`, `--play`, `--title`, `--artist`, `--duration`, `--query`) ni dice que `--limit` limita **también** la completado de duraciones (`cli/feed.go:19,43`), no sólo las portadas. Además el "default 24" no es el de todos los comandos: `radio` usa 18 (`cli/radio.go:29`) y `queue` usa 20 (`cli/radio.go:100`). Y los errores de uso (videoId faltante, consulta faltante, flag sin valor) salen con **1**, no con el 2 que el README reserva para "uso inválido". | Completar el `usage` con los flags reales y su alcance, unificar el default de `--limit` y decidir la taxonomía de códigos (2 para todo error de uso, 1 para los de negocio) o corregir el README. |

## Contrato con el front

Se leyó el service de Luau (`service.luau`, `lib/service/{state,feeds,playback,actions}.luau`,
`lib/cli.luau`) y se comparó campo por campo con lo que emite el binario.

**Se sostiene (verificado):**

| Lo que consume el front | Lo que emite el backend | Veredicto |
|---|---|---|
| `item.videoId`, `item.title`, `item.album`, `item.duration` (`lib/format.luau`, `lib/screen/views/feed.luau`) | `Song` → `videoId`, `title`, `album`, `duration` | coincide |
| `item.rank` (`lib/screen/views/feed.luau:20`) | `Song.ChartRank` → `rank` | coincide |
| `item.thumb` (ruta local, `lib/service/state.luau:139`) | `Song.Thumb` → `thumb` | coincide |
| `payload.items`, `payload.title`, `payload.continuation` (`lib/service/feeds.luau:92-102`) | `Feed` → `items`, `title`, `continuation` | coincide |
| `payload.id`, `payload.seed`, `payload.queue`, `payload.cursor` (`lib/service/playback.luau:69-77`) | `Session` → `id`, `seed`, `queue`, `cursor` | coincide |
| `payload.session`, `payload.song`, `payload.cursor`, `payload.queueLength`, `payload.player` (`lib/service/playback.luau:154-160`) | el mapa de `cli/radio.go:62-69` + `PlayerState` | coincide |
| `snapshot.playing`, `.paused`, `.position`, `.duration`, `.ended`, `.starting`, `.videoId`, `.pid` (`lib/playerbar.luau`, `lib/screen/chrome.luau`, `lib/mini.luau`) | `PlayerState` (los `omitempty` de `ended`/`starting` valen `false` en Lua) | coincide |
| `{"error": ...}` + exit ≠ 0 → el front lee stderr (`lib/cli.luau:30-34`) | `app.fail` escribe el error en stderr y devuelve 1 (`cli/app.go:102-110`) | coincide |
| Paginación: el front fusiona páginas con `mergeItems` y reenvía `--continuation` (`lib/service/feeds.luau:100-102`) | `Feed.Continuation` + `Home`/`Charts`/`Search` con continuación | coincide |
| El front siempre manda `--data-dir` (`lib/service/state.luau:92-95`) | `DataDir` + `--data-dir` explícito | coincide |

**Discrepancias (las del parser, R03/R04/R05/R22/R23):** el front manda
`--title`/`--artist`/`--duration` con texto crudo y `--limit` dos veces; el
parser del backend no tiene forma de expresar eso sin ambigüedad.

## README / bugs.md / tests.md contra el código

**Se sostiene** (abrí cada afirmación en el código):

- Los timeouts del README: 25 s (`client.go:55`), 12 s (`thumbs.go:70`), 1,2 s
  (`mpv.go:15`), 1,5 s (`mpv.go:20`), 45 s de feeds (`cli/feed.go:22`), 40 s de
  radio/next (`cli/radio.go:22,45`), 45 s de play (`cli/player.go:36`).
- Los headers del cliente WEB_REMIX (`client.go:107-113`), el `playabilityStatus`
  traducido a error legible (`client.go:165-179`), el cuerpo limitado a 32 MB
  (`client.go:126`) y los errores recortados a 160 caracteres (`client.go:189-198`).
- `durationToSeconds`/`clockOf`/`Clock` con las horas (`durations.go:23,120,133`).
- `bestThumb` con el fallback de las portadas grandes (`parse_songs.go:58-82`).
- La preferencia de charts y el chart vacío como error (`charts.go:49-81`).
- `LoadSession` validando el cursor una sola vez y las cinco operaciones
  (`radio.go:142`; la usan `Next`, `Previous`, `Shuffle`, `Enqueue`, `Queue`).
- `limit <= 0` significa "ninguna" en las dos funciones (`thumbs.go:49`,
  `durations.go:62`).
- El player Unix-only con el paquete compilando en cualquier plataforma
  (`player_unix.go` / `player_other.go`); `GOOS=windows` compila (test Y20).
- La cobertura declarada (88,1 % / 77,9 %) coincide con la medida de hoy, y el
  `README` dice "21 archivos de test" de forma coherente con `tests.md`.
- `bugs.md`: los 20 hallazgos Y y los 12 T están efectivamente arreglados en el
  código que leí (revisé Y1/Y5/Y9/Y11/Y12/Y13/Y14/Y16/Y18/Y20 y T1–T12 uno por
  uno contra el código y los tests).

**No se sostiene o está desactualizado:**

- `README.md:99` ("Reintentos: 2 intentos, con 400 ms de espera entre ellos"):
  el camino de error de lectura del cuerpo no espera (R14).
- `player.go:93-94` ("matar y relanzar van en la misma operación para que no
  queden dos mpv peleando por el dispositivo de audio"): el camino fail-closed
  de `Stop` deja el mpv viejo vivo y sin socket (R11).
- `README.md:341-343` ("Los números que llegan de la red se recortan"):
  `videoSeconds` no aplica el techo (R16).
- `README.md:334-337` ("El `dataDir` nunca es una ruta vacía"): se sostiene, pero
  el criterio no coincide con el del módulo hermano (R17).
- `bugs.md:153` ("**Sigue abierto:** nada. Los 20 hallazgos de este reporte están
  cerrados") y `bugs.md:784-795` ("Hipótesis (no reproducidas)"): la hipótesis
  de `player.go:97` (el socket viejo que no se puede borrar) ya está cubierta
  por T10 (`Play` falla si el proceso no está vivo), así que la lista de
  hipótesis queda desactualizada.

## Lo que no se pudo revisar

- **La API real de innertube.** Ningún test sale a la red. No pude verificar
  que `ClientVersion = "1.20250101.00.00"` siga siendo aceptada, ni los
  `params` por país de charts, ni `searchSongsParams`, ni el prefijo `RDAMVM`.
  En particular, R08 (el orden de la cola) depende de la forma real del
  watch-next y **no está verificado**.
- **El `lengthSeconds` real** y la forma del `playabilityStatus` con la sesión
  real.
- **`yt-dlp` y `mpv` de verdad.** Los tests usan dobles en el PATH. No pude
  comprobar el formato exacto de la salida de `yt-dlp` (R18), ni cuánto tarda
  `mpv` en levantar el socket en el arranque en frío, ni el comportamiento con
  un `yt-dlp` real y sus versiones viejas.
- **La concurrencia entre procesos.** R06 (las sesiones que se acumulan) y la
  carrera de lectura-modificación-escritura de la sesión (que `bugs.md` ya
  había medido con dos `next` en paralelo, Y5) se deducen del código; no medí
  la tasa de crecimiento real del state dir ni una ventana de pérdida de
  actualización con dos `next` concurrentes hoy.
- **El router de `b3l0w`** que despacha `b3l0w ytmusic ...` y el cableado de
  `cmd/b3l0w-ytmusic/main.go` (12 líneas): no los revisé (quedaban fuera del
  encargo).
- **Los tests**: leí su contenido para contrastar las afirmaciones de
  `tests.md` (conteos y cobertura por archivo: coinciden), pero no los reescribí
  ni busqué casos sin cubrir más allá de los huecos que apuntan los hallazgos.
- **El lado Luau**: los hallazgos R03/R04/R05/R22/R23 tocan el parser del CLI,
  pero no modifiqué ni propuse cambios en el front; el front queda como
  referencia en el reporte.

## Propuesta de cierre (no aplicada)

Los tres que más conviene cerrar primero, por impacto en el usuario:

1. **R01** — `next --play` no debe persistir el cursor si la reproducción falla.
2. **R02** — `Play` no debe matar el reproductor anterior hasta saber que el
   nuevo arrancó.
3. **R03/R04** — el parser de flags necesita una lista blanca y una forma
   inequívoca para los valores que empiezan con `--`.

Los MEDIO R06 a R11 pueden agruparse en una sola PR de robustez (podado de
sesiones, error de `fetchMore`, deadline de `queue`, validación de la imagen de
la portada, orden de los renderers, fail-closed del socket). Los BAJO son
independientes y de una línea cada uno.
