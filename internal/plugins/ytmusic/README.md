# ytmusic — YouTube Music real para b3l0w

## Qué es y por qué existe

Backend embebido del plugin `b3l0w/ytmusic` (Noctalia). Habla con el innertube
de YouTube Music (cliente `WEB_REMIX`) y reproduce con `mpv`. Vive **fuera**
del service de Noctalia a propósito: parsear un JSON de 1 MB en el callback del
service reventa el presupuesto de 25 ms y el host deshabilita el plugin. El
service llama al binario y recibe JSON.

El módulo son dos paquetes: `ytmusic` (el dominio: innertube, sesión y mpv) y
`ytmusic/cli` (los comandos, con la salida y los códigos de exit).

```
home [--continuation TOK]   charts [--country XX]   search <texto>
radio <videoId>             next|prev|queue|shuffle --session ID
play <videoId>              pause | resume | stop | seek <seg>   status
```

Ver también: `tests.md` (qué prueba cada test) y `bugs.md` (los riesgos
abiertos).

## Qué NO hace

- No es la UI: el panel, la playerbar y las pestañas las hace el plugin de
  Luau `b3l0w/ytmusic`. Este módulo sólo produce el JSON que ese plugin
  publica.
- No reproduce dentro del service: el reproductor es un proceso detachado
  (`mpv`) que sobrevive a la recarga del service. El apagado lo pide el
  comando `stop`.
- No baja portadas por su cuenta: sin `--thumbs` la canción conserva la URL
  remota; el CLI baja la portada al directorio que le pasen.
- No expone un comando `enqueue`: la función `Enqueue` del paquete es pública
  y se usa desde Go, pero el binario no la expone como subcomando.
- No es un reproductor general: sólo reproduce el stream de YouTube Music con
  `yt-dlp` y `mpv`.

## Features

### La radio y su cursor

La radio es una **cola persistida en disco**, no memoria: `next` corre en otro
proceso y a veces minutos después del `radio` que la creó. Bajo el `dataDir`
viven `sessions/<id>.json` (cola + cursor), `current.json` (el puntero a la
sesión activa), `player.json` (PID y metadata) y `mpv.sock` (el IPC).

`Session` tiene `Queue []Song` y `Cursor int` (0-based). El `Cursor` es **el
índice de la canción que está sonando**, no el de la próxima.

- **`next`** — `Cursor++`. Si `Cursor+1` pasa el final de la cola, pide la
  siguiente tanda del automix (`continuation`). Si la radio se agotó, **siembra
  otra** desde la última canción y sigue: rendirse deja el botón "siguiente"
  muerto a los 50 temas.
- **`prev`** — `Cursor--`. Error si ya está en la primera.
- **`shuffle`** — Fisher-Yates con `crypto/rand` sobre la cola **ya traída**,
  dejando la actual primero: un shuffle que cambia lo que está sonando es una
  patada, no un shuffle. Deja `Cursor = 0`.
- **`enqueue`** — agrega al final, ignorando repetidos.
- **`queue`** — devuelve la cola y el cursor tal como están.

`LoadSession` **rechaza un cursor fuera de rango** (`< 0` o `>= len(Queue)`)
con un error limpio. El cursor viene de un JSON en disco: si quedó fuera de la
cola (sesión editada a mano o guardado interrumpido a mitad de escritura),
indexar revienta con un **panic**. Se valida una sola vez, en la carga, y
cubre las cinco operaciones.

### Modelo de datos

`Song` lleva `VideoID`, `Title`, `Artist`, `Album`, `Duration`, `Seconds` (la
duración en segundos), `ThumbURL` (la URL remota), `Thumb` (la **ruta local**
de la portada) y `ChartRank` (el puesto en el ranking). `Feed` lleva `Source`,
`Title`, `Items`, `Continuation` y `FetchedAt`.

`Continuation` evita el bug original: sin él la lista muere en la primera
página. `Thumb` es una **ruta local** a propósito: el CLI baja la portada antes
de publicar el feed, porque `ui.image` no acepta URLs.

Los otros contratos del dominio: `Session` (la cola viva), `PlayerState` (qué
suena ahora), `NextResult` (lo que devuelve `next`) y `QueueView` (la cola tal
como la muestra el panel).

### Cliente HTTP y timeouts

| Timeout | Dónde | Por qué |
|---|---|---|
| 25 s | `http.Client` de innertube | Un browse de charts puede tardar |
| 12 s | descarga de portadas | Son 5 a la vez, no puede colgar la pantalla |
| 1,2 s | `net.DialTimeout` al socket de mpv | mpv puede no existir |
| 1,5 s | deadline de la conexión IPC | Un comando de mpv no puede colgar el panel |
| 45 s / 40 s | contexto del CLI | feeds 45 s, radio/next 40 s |
| 45 s | contexto de `play` | Un `yt-dlp` colgado no puede colgar el panel |

El cliente manda `X-YouTube-Client-Name: 67`, `X-YouTube-Client-Version`,
`Origin`, `Referer` y un `User-Agent` de Chrome. Si YouTube rechaza la versión
del cliente, la respuesta viene **vacía, no con un 4xx**: por eso `Post` mira
`playabilityStatus` y lo traduce a un error legible ("YouTube rechazó el
pedido (LOGIN_REQUIRED): ..."). Sin eso el llamador ve "0 canciones".

Reintentos: **2 intentos**, con 400 ms de espera **entre ellos** (después del
último no se espera: ese resultado ya no se usa). Un 5xx o un fallo de red se
reintenta; un 4xx no. Con el contexto ya cancelado no se espera: el error del
contexto se devuelve de una. El cuerpo se lee con un límite de 32 MB y los errores se
recortan a 160 caracteres: el service muestra ese texto en el panel, no puede
ser un volcado de 1 MB.

### Formato de duraciones

Dos funciones, dos sentidos, y conviene no confundirlas:

- **`durationToSeconds("3:45")` → `225`** — parseo tolerante. Da `0` si
  el texto no es puramente numérico con `:` (`"abc"`, `"3:4x"`, `":"`,
  `"3:45:"`). Acepta `"1:02:03"` → `3723`. Una duración absurda (más larga
  que un año) también da `0`: no hay overflow ni segundos negativos.
- **`clockOf(225)` → `"3:45"`** — formato para el panel. `""` para 0 o
  negativos. Con horas: `"1:02:03"`. `Clock` es el mismo reloj, exportado:
  el CLI lo usa y así una hora se muestra como `"1:00:00"`, no como
  `"60:00"`.

Las estanterías de home ("Quick picks") traen título, artista y portada pero
**no duración**. `EnrichDurations` la pide al endpoint `player` (que sí la
trae en `videoDetails.lengthSeconds`), en paralelo, hasta 6 a la vez, y corta
en `limit` para no hacer 50 llamadas por pantalla. Si el player falla, la
canción queda sin duración pero la lista sigue en pie.

### Tests

```
go test ./internal/plugins/ytmusic/...
```

**Ninguna prueba sale a la red.** Las URLs de innertube son constantes del
paquete, así que lo que se intercepta es el **transporte HTTP**: un
`httptest.Server` local con un `http.RoundTripper` que reescribe el host. El
cliente real (headers, reintentos, límite de 32 MB, `playability`) se ejercita
tal cual. Para mpv hay un **socket unix falso** que habla el protocolo IPC.
Para `yt-dlp` hay un **binario falso en el PATH** que se cuelga a propósito.

Cobertura medida con `go test ./internal/plugins/ytmusic/... -cover`:

- Cobertura del paquete `ytmusic`: **88,1 %**.
- Cobertura del paquete `ytmusic/cli`: **77,9 %**.

El test `TestElREADMEDeclaraLaCoberturaReal` mide la cobertura de verdad en un
subproceso y falla si el README deja de coincidir con ella.

Los archivos: `fakeserver_test.go` es la infra (servidor innertube falso y
fixtures); `durations_test.go` las duraciones; `parse_test.go` el parseo de
innertube sobre fixtures reales; `parse_edge_test.go` los helpers de JSON y
los feeders; `radio_test.go` la máquina de estados y el
cursor inválido; `charts_test.go` el ranking; `home_search_test.go` el
fallback de home y la búsqueda; `client_test.go` los headers, los 4xx/5xx y
el `playabilityStatus`; `thumbs_test.go` la descarga y la caché;
`model_test.go` el `DataDir` y la persistencia; `player_test.go` el parseo de
segundos, el `shellQuote`, el `Status` sin player y el `alive`;
`player_ipc_test.go` el IPC de mpv; `player_stop_test.go` el `Stop`;
`fixes_test.go` los hallazgos Y1–Y5;
`resto_test.go` los hallazgos Y6–Y14, Y18 y Y20; `coverage_test.go` la
cobertura que declara el README; `cli/root_test.go` las flags;
`cli/resto_test.go` los hallazgos Y14–Y17 del CLI; `cli/app_test.go` el
despacho con buffers; `tester_edge_test.go` los 22 tests hostiles del tester
adversarial del bloque A; `cli/tester_edge_test.go` los 30 del CLI.

**Lo que NO se testea (y por qué).** `Play` y `resolveMetadata` lanzan `yt-dlp`
y `mpv` reales contra la red: los tests los cubren con dobles en el PATH
(`resto_test.go`), pero no contra YouTube de verdad. Los fixtures son recortes
de respuestas reales: si YouTube cambia la forma, estos tests fallan antes que
el panel muestre una lista vacía, pero no detectan un cambio fuera del recorte.
Y `b3l0w plugin-exec` no aplica: el backend es embebido.

**Lo que hay que verificar contra la API real.** Que `WEB_REMIX` con
`ClientVersion = "1.20250101.00.00"` siga siendo aceptado (si YouTube la
rechaza, la respuesta viene vacía y lo detecta `playabilityError`). Los
valores de `searchSongsParams` y del prefijo `RDAMVM` **(verificar)**: son
estables, pero innertube no publica contrato. El `params` por país de charts
es **(verificar)**: hoy el país se manda en el `GL` del cliente. Los shards
(`FEmusic_home`, `FEmusic_charts`, `VL*`) son internos de YouTube y pueden
cambiar, y el `plugin_api` del registry (56) tiene que ser el que espera el
plugin.

## Cómo lo consume otro módulo

El único consumidor en Go es el binario del comando:

```go
// cmd/b3l0w-ytmusic/main.go
package main

import (
	"os"

	ytmusiccli "github.com/Below-Z3R0/b3l0w-cli/internal/plugins/ytmusic/cli"
)

func main() { os.Exit(ytmusiccli.Run(os.Args[1:])) }
```

- `Run(args []string) int` devuelve el código de exit: `0` success, `1` error
  de negocio o de red, `2` uso inválido (sin comando, o comando desconocido).
- Con `--json` el resultado va a stdout como JSON (el panel lo lee); sin
  `--json` va texto legible. Un error sale **siempre** en stderr, y con
  `--json` además como `{"error": "..."}` en stdout.
- `Run` arma el `App` en cada llamada leyendo `os.Stdout`/`os.Stderr` en ese
  momento: por eso los tests pueden reemplazar los streams.
- El subpaquete `ytmusic` se usa igual desde Go: `Radio`, `Next`, `Previous`,
  `Shuffle`, `Queue`, `LoadSession`, `SaveSession`, `Enqueue`, `Play`, `Pause`,
  `Resume`, `Seek`, `Stop`, `Status`, `Home`, `Charts`, `Search`, `Thumbs`,
  `EnrichDurations`, `DataDir`, `EnsureDir` y `Clock`.
- El cliente HTTP es `Client` (lo arma `NewClient`): `Browse`,
  `BrowseContinuation`, `Search`, `Radio`, `RadioContinuation` son las cinco
  consultas de innertube; `Post` y `PostRaw` son el envío crudo con sus
  reintentos; `Body` arma el sobre con el contexto.
- El estado propio vive en el `dataDir`: sesiones (`sessions/`, `current.json`),
  estado del reproductor (`player.json`) y su socket (`mpv.sock`). Nada de eso
  está en memoria: los comandos corren en procesos distintos.

## Archivos

Paquete `ytmusic` (el dominio), en el orden en que se lee:

| Archivo | Líneas | Qué hace | Expone | Depende de |
|---|---|---|---|---|
| `model.go` | 80 | Los contratos del módulo: canción, feed, sesión, estado del player, resultado de `next` y vista de cola | `Song`, `Feed`, `Session`, `PlayerState`, `NextResult`, `QueueView` | — |
| `store.go` | 120 | El `dataDir`, sus permisos y la persistencia atómica de la sesión y del estado del player | `DataDir`, `EnsureDir` | — |
| `client.go` | 255 | El sobre de innertube: headers del cliente WEB_REMIX, reintentos, límite de cuerpo y traducción de `playabilityStatus` | `Client`, `NewClient`, `ClientVersion`, `Body`, `Post`, `PostRaw`, `Browse`, `BrowseContinuation`, `Search`, `Radio`, `RadioContinuation` | — |
| `parse_json.go` | 140 | Los helpers de JSON sin esquema: leer mapas, listas y las tres formas de un texto, y buscar renderers en profundidad | — | — |
| `parse_songs.go` | 297 | Del JSON a canciones: portadas, continuación, la canción de una estantería, la de la cola y el feed armado | — | — |
| `home.go` | 106 | La página de inicio, con el fallback a la primera playlist cuando no trae canciones | `Home` | — |
| `charts.go` | 114 | El ranking: preferencias de tarjeta, el país y la numeración del chart | `Charts` | — |
| `search.go` | 33 | La búsqueda con el filtro de canciones y la paginación por continuación | `Search` | — |
| `thumbs.go` | 145 | La descarga de portadas al directorio local, con nombre saneado y caché por `videoId` | `Thumbs` | — |
| `durations.go` | 143 | El parseo de duraciones, el reloj del panel y el completado de las que no traen duración | `EnrichDurations`, `Clock` | — |
| `radio.go` | 324 | La sesión: crearla, cargarla, avanzar, retroceder, mezclar, encolar y guardar | `Radio`, `SaveSession`, `LoadSession`, `Next`, `Previous`, `Shuffle`, `Enqueue`, `Queue` | — |
| `player.go` | 366 | La reproducción: la metadata con `yt-dlp`, el proceso detachado y el control (pausar, seguir, saltar, parar, estado) | `Play`, `Pause`, `Resume`, `Seek`, `Stop`, `Status` | — |
| `player_state.go` | 111 | La identidad del proceso: `player.json`, las rutas del `dataDir` y el PID con su `startTime` | — | — |
| `mpv.go` | 79 | El IPC con el socket de mpv: comando, número y booleano | — | — |
| `player_unix.go` | 44 | Lo que es de Unix: `setsid`, grupos de procesos y señales (con build tag) | — | — |
| `player_other.go` | 35 | El equivalente fuera de Unix: el paquete compila y el reproductor lo dice | — | — |

### El subpaquete `cli`

Los comandos viven en `ytmusic/cli` (el paquete `ytmusiccli`), que se apoya en
el dominio anterior.

| Archivo | Líneas | Qué hace | Expone | Depende de |
|---|---|---|---|---|
| `cli/app.go` | 110 | La app con sus dos streams, el despacho de los subcomandos y la salida (`emit`/`fail`) | `Run` | — |
| `cli/flags.go` | 94 | El parseo de banderas en cualquier posición, la lectura de valores y el error cuando a una bandera le falta el valor | — | — |
| `cli/usage.go` | 28 | El texto de uso del binario | — | — |
| `cli/feed.go` | 56 | `home`, `charts` y `search`: las tres pantallas de canciones | — | `internal/plugins/ytmusic` |
| `cli/radio.go` | 122 | `radio`, `next`, `prev`, `queue` y `shuffle`: la sesión | — | `internal/plugins/ytmusic` |
| `cli/player.go` | 113 | `play`, `pause`, `resume`, `stop`, `seek` y `status`: la reproducción | — | `internal/plugins/ytmusic` |

### Bloques de `player.go`

| Bloque | Qué resuelve |
|---|---|
| `resolveMetadata` | La metadata real de la pista con `yt-dlp`, con el contexto mandando (Y6) |
| `Play` | Reemplaza lo que sonaba, resuelve la metadata, lanza el proceso detachado y guarda la identidad |
| `Pause`, `Resume`, `Seek` | El control del reproductor por el socket de mpv |
| `Stop` | Mata el grupo entero, validando antes que el PID siga siendo nuestro (Y1) |
| `Status` | El estado vivo: la posición sale de mpv, no de un reloj nuestro |

### Bloques de `radio.go`

| Bloque | Qué resuelve |
|---|---|
| `sessionPath`, `sessionIDValido` | Un id de sesión no puede sacar la escritura de `sessions/` (Y10) |
| `Radio`, `buildRadio` | La sesión de automix: la cola, la continuación y el rebase sin truncar la cola en disco (Y4) |
| `SaveSession`, `LoadSession` | La persistencia atómica y la validación del cursor al cargar |
| `Next`, `Previous` | El avance y el retroceso: `next` pide más y siembra otra radio si se agotó |
| `Shuffle`, `Enqueue` | La mezcla con `crypto/rand` (dejando la actual primero) y el agregado al final |
| `Queue` | La cola y el cursor tal como están |

## Decisiones

- **Sin structs fijos para innertube.** La forma cambia entre shelves y un
  struct roto se rompe en silencio (campos en cero). Se camina el árbol y se
  extraen los renderers conocidos; `collectRenderers` ordena las claves al
  recorrer un map, porque el orden de un map de Go no es estable.
- **`bestThumb` descarta las portadas de más de 400 px.** 544 px de carátula
  para una fila de 46 px es ancho de banda tirado. Pero si la página **sólo**
  trae portadas grandes, se queda con la más chica de ésas: mejor una
  portada grande que ninguna.
- **Charts prefiere "Top 100" > "Top 50" > "Top" > "Trending"**, y suma +10 a
  las de "songs" y +5 a las "global". Las estanterías de videos vienen
  primero: quedarse con la primera tarjeta devuelve el chart equivocado.
- **Un chart vacío es un error, no un chart.** Igual que un feed sin canciones:
  exit 0 con lista vacía es el bug que hay que evitar.
- **Home tiene fallback a la primera playlist.** Una página de inicio anónima
  trae pocas estanterías de canciones y muchas de playlists; si no hay ni una
  canción, se abre la primera tarjeta con `browseEndpoint`.
- **`search` manda el filtro de canciones** (`EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D`):
  sin él vienen "todos los resultados" y la mitad son videos de gente
  hablando.
- **El player es un proceso detachado (`setsid`)**, no un runAsync del service:
  si el service se recarga, la música no se corta. Se mata por **grupo**
  (`-pid`), porque el grupo es `yt-dlp | mpv` y matar sólo a mpv deja a
  yt-dlp escribiendo a un pipe sin lector.
- **La posición sale de mpv, no de un reloj nuestro**: una pausa o un buffer
  lento no mienten. Si mpv todavía no tiene `time-pos` se informa `starting`
  y la duración del catálogo sirve de referencia (antes daba "0:00 / 0:00").
- **EOF es la señal de "pasa a la siguiente"** y llega **antes** de que el
  proceso muera. Es lo que rompía el autoplay.
- **El estado se escribe de forma atómica** (temporal + `rename`): un `next`
  puede leer la sesión mientras otra llamada la reescribe. Cada escritor tiene
  su temporal, así que dos escritores concurrentes no se pisan. `DataDir` usa
  el flag explícito o el state dir de Noctalia, con permisos `0700`: ahí vive
  el socket de mpv. Los permisos se ajustan aunque el directorio ya exista.
- **Lo que llega de la red se sanea antes de tocar el filesystem.** El
  `videoId` de una portada y el id de sesión van a nombres de archivo: un id
  con `/` o `..` se descarta en vez de escribir fuera del directorio.
- **`limit <= 0` significa "ninguna"** en las dos funciones que lo usan
  (`Thumbs` y `EnrichDurations`). Un límite no positivo no baja portadas ni
  consulta duraciones.
- **El player es Unix-only**, pero el paquete no: `setsid`, los grupos de
  procesos y las señales viven en `player_unix.go` con su build tag. Fuera de
  Unix el paquete compila y el reproductor lo dice.
- **El CLI es un `App` con dos streams, no prints sueltos.** `out io.Writer`
  habilita tests de texto: con `fmt.Printf` directo los tests sólo pueden mirar
  el error, no lo que el usuario ve. El `App` se arma en cada llamada a `Run`,
  porque los tests reemplazan `os.Stdout`/`os.Stderr` y después llaman `Run`.
- **Un archivo por familia de subcomandos, no por subcomando.** El `cli/` se
  parte por familia (feed, radio, player) con `app.go` de despacho y
  `flags.go`/`usage.go` compartidos; los tests van en archivos espejo.
- **El dominio se parte por responsabilidad, no por subpaquete.** `ytmusic` es
  un paquete: sus archivos se separan por cliente, parseo, sesión y
  reproductor, pero no se crean subpaquetes por feature: el plugin no tiene
  consumidores externos que justifiquen una API entre paquetes.
- **Un flag sin valor es un error de uso, no una bandera.** `--data-dir` sin
  valor quedaba como bandera y el comando caía al state dir REAL del
  usuario: el panel leía el estado de otra instalación. `parseArgs` marca el
  flag como faltante y cada comando sale con 1 y "falta el valor de
  --<flag>".
- **El `dataDir` nunca es una ruta vacía.** Sin HOME (ni
  `NOCTALIA_STATE_HOME`) el state dir cae al temporal del sistema, y
  `LoadSession` con un `dataDir` vacío falla en vez de leer el directorio de
  trabajo del proceso.
- **Un reproductor que no arrancó es un error.** Si el `yt-dlp` está roto o
  no está instalado, o si el socket de mpv no aparece y el proceso ya no
  está vivo, `Play` falla: el panel no puede mostrar una pista que no suena.
- **Los números que llegan de la red se recortan.** `parseSeconds` y
  `asInt` descartan lo que no es finito y lo que no entra en el rango del
  `int`: una duración o un ancho desbordado no pueden volverse negativos.

### Dependencias

`yt-dlp` está en `internal/systemdef/system.json` (el instalador del sistema lo
resuelve desde ahí). `mpv` no: se declara como dependencia del plugin de
Noctalia en su `plugin.toml` (en `system.json` el token parecido es
`mpvpaper`, un paquete distinto). `mpv` además necesita
`--audio-client-name=b3l0w-ytmusic` para que YouTube no corte el stream.
