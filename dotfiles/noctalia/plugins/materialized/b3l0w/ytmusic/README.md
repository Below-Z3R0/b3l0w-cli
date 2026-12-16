# b3l0w YouTube Music

Plugin de [Noctalia](https://noctalia.dev) (API 56) para escuchar YouTube Music
real desde el shell: inicio, rankings, búsqueda, cola y radio infinita.

## Qué es y por qué existe

El plugin no habla con YouTube: el binario `b3l0w ytmusic` resuelve innertube y
`mpv` reproduce en un proceso detachado. El front sólo pide feeds, publica
estado y dibuja; parsear un JSON de ~5000 nodos dentro del callback del host
revienta el presupuesto de 25 ms y termina deshabilitando el plugin. Esta
separación es la razón de existir del módulo: UI barata, reproducción que
sobrevive al reload del plugin.

## Qué NO hace

- No escribe biblioteca, playlists, likes, repeat ni volumen: el backend no
  expone esas acciones. La vista de Biblioteca muestra un estado vacío honesto.
- No descarga audio ni mantiene una caché offline; "Sin conexión" es un estado
  vacío, no un reproductor local.
- No maneja cuentas ni playlists propias de YouTube.
- No escribe la configuración del shell: los ajustes se leen, no se persisten
  desde la UI.
- No reimplementa `mpv`/`yt-dlp`; los necesita instalados.
- No usa `wrap`, scroll horizontal ni `layout_mode`: la geometría del código
  es numérica y sale de `panel_size`. El manifest declara `fill` sólo en la
  entry `full`.

## Features

- Cuatro modos: compacto (740), flotante (1160), pantalla completa (fill) y
  mini (380).
- Ocho vistas: Inicio, Rankings, Buscar, Cola, Descubrir, Sin conexión,
  Biblioteca y Ajustes. En compacto y flotante hay cuatro tabs
  (Inicio/Rankings/Buscar/Cola); las ocho viven en el sidebar del full.
- Las seis sub-pantallas de Biblioteca (`playlists/songs/albums/artists/
  profiles/podcasts`) se alcanzan sólo por IPC (`action = "screen"`); el
  sidebar expone `library`.
- Radio automática desde cualquier tema y autoplay al terminar la pista.
- Paginación real: "cargar más" con `continuation` y páginas que no repiten
  filas.
- Portadas locales bajadas por el CLI (`--thumbs`), porque `ui.image` no acepta
  URLs.
- i18n en/es con claves anidadas, densidad compacta/cómoda/amplia y animación
  con fin de tick.
- Teclado en los paneles: `g` alterna Cola/Inicio, `Prior`/`Next` pagina,
  `Home` vuelve. El mini no captura teclas.
- Widget de barra con título opcional y click para abrir el panel configurado.

## Cómo lo consume otro módulo

El service es el único dueño del estado. Claves publicadas:

- `b3l0w_ytmusic_home`, `_charts`, `_search`: feeds.
- `b3l0w_ytmusic_queue`, `_player`, `_status`: reproducción y estado.
- `b3l0w_ytmusic_request`: requests de las superficies al service.
- `b3l0w_ytmusic_screen`: orden de pantalla por IPC.

Un request es `{ action, nonce, ... }`; los nonces repetidos (ventana de 32)
se descartan. Las acciones son `home`, `charts`, `search`, `more`, `play_item`,
`radio`, `next`, `prev`, `pause`, `stop`, `shuffle`, `seek`, `queue`, `status`
y `screen`. Otro módulo puede leer las claves y publicar un request, pero no
debe escribir el estado directamente.

Entries: `b3l0w/ytmusic:panel`, `:float`, `:full` y `:mini`. El CLI es
`b3l0w ytmusic <comando> --json`.

## Archivos

| Archivo | Líneas | Qué expone |
|---|---:|---|
| `plugin.toml` | 136 | Manifest: settings, cuatro paneles, widget y `capture_keys`. |
| `service.luau` | 85 | Cableado del service: watch de requests, ciclo de vida y polling de 3 s. |
| `lib/service/state.luau` | 247 | Tabla `S`, publishers de estado, dataDir/thumbs y cola de tareas. |
| `lib/service/feeds.luau` | 122 | `fetch(kind, query, continuation)`, merge de ítems y args de home/charts/search. |
| `lib/service/playback.luau` | 290 | play, radio, step, pause/resume, stop, shuffle, seek y status. |
| `lib/service/actions.luau` | 124 | Tabla `ACTIONS`, `handle` y dedupe por nonce. |
| `lib/keys.luau` | 24 | Id del plugin, claves de estado e ids de entries. |
| `lib/nonce.luau` | 14 | Nonce por superficie: reloj de pared + entry + contador. |
| `lib/tokens.luau` | 39 | Escala de espacio, radio, fuente, filas, iconos y alturas. |
| `lib/theme.luau` | 166 | Colores por rol del tema, con derivación si el rol falta. |
| `lib/layout.luau` | 104 | Celdas de ancho fijo, recorte de texto, merge y props de scroll. |
| `lib/ui.luau` | 66 | Kit mínimo: estados de carga/error/vacío y botón de cierre. |
| `lib/format.luau` | 68 | `clock`, `subtitle`, `count`, `ellipsis` y `plural`. |
| `lib/panel_size.luau` | 134 | Anchos, altos, cromo, margen/slack del full, página y ancho interno. |
| `lib/workarea.luau` | 48 | Salida enfocada de `noctalia.outputs()` con fallback marcado. |
| `lib/prefs.luau` | 64 | Lectura de ajustes y entry id según `panel_mode`. |
| `lib/anim.luau` | 61 | Curvas y escalonado de la animación. |
| `lib/cli.luau` | 66 | Puente a `b3l0w ytmusic` con JSON/texto y quoting. |
| `lib/sidebar.luau` | 74 | Menú lateral del full con las ocho vistas. |
| `lib/playerbar.luau` | 141 | Playerbar del full: pista, scrubber y transporte. |
| `lib/screen/engine.luau` | 596 | Estado de pantalla, snapshots, render, open/close y teclado. |
| `lib/screen/chrome.luau` | 184 | Header, tabs de 4 y controles del compacto/flotante. |
| `lib/screen/content.luau` | 48 | Router de `S.screen` a la vista. |
| `lib/screen/views/feed.luau` | 175 | Feed, fila, estados con el kit y paginación. |
| `lib/screen/views/search.luau` | 53 | Input re-sembrable y resultados. |
| `lib/screen/views/queue.luau` | 100 | Cola con cursor y paginación que saltea filas. |
| `lib/screen/views/settings.luau` | 36 | Resumen de ajustes del plugin. |
| `lib/screen/views/library.luau` | 39 | Estado vacío honesto de biblioteca. |
| `lib/screen/views/discover.luau` | 41 | Puntos de partida reales: Rankings y Buscar. |
| `panel_compact.luau` | 24 | Entry del panel compacto. |
| `float_panel.luau` | 23 | Entry del panel flotante. |
| `full.luau` | 22 | Entry del panel full. |
| `mini.luau` | 226 | Entry del mini player. |
| `widget.luau` | 94 | Widget de barra: icono, título, click y botones. |
| `translations/en.json` | 98 | 60 hojas en inglés, anidadas. |
| `translations/es.json` | 98 | 60 hojas en español, anidadas. |
| `tests/` | 1778 | check_i18n, specs puro/service/shell/entradas, host stub e inliner. No viaja al release. |
| `bugs.md` | 282 | Inventario del revisor de integridad (31 hallazgos). |
| `tests.md` | 52 | Matriz de la suite y hallazgos de la pasada adversarial. |
| `LICENSE` | 21 | Licencia MIT del plugin. |
| `thumbnail.webp` | — | Thumbnail del release (1280×720). |

## Decisiones

- **Por dominio, no por archivo.** `service` separa estado, feeds, reproducción
  y acciones; `screen` separa engine, chrome, content y vistas. Las vistas
  reciben un contexto `C` y no requieren el engine.
- **Una sola fuente de geometría.** `panel_size` deriva anchos, altos, cromo y
  página del manifest; el resto no hardcodea 720/1120/660/820.
- **Una sola boca de estado del service.** `lib/service/state.luau` es el
  único que publica el estado del plugin (`home/charts/search/queue/player/
  status/screen`). El front sólo publica la clave `_request`, que es el canal
  de ida.
- **i18n anidada.** Cada hoja es un segmento lowercase sin puntos; el código y
  el manifest usan paths con puntos. Plano con puntos se normaliza o se
  rechaza.
- **Sin acciones inventadas.** Lo que el backend no expone se muestra como
  estado vacío, no como botón muerto.
- **API reservada.** `format.count/plural`, `layout.text`, `cli.text/available`,
  `theme.raised/ok/isDark`, las curvas de `anim` sin uso y las entradas
  `icon/sectionGap/motion` de `tokens` quedan como helpers del kit; no se
  presentan como superficie en uso.
- **Tests en el repo, no en el release.** El runner inlina host stub y módulos
  para correr sin sesión gráfica; `b3l0w plugins release` poda `tests/`.
