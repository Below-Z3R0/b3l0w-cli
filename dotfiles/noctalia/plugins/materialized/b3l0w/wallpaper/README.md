# b3l0w/wallpaper — README del módulo

## Qué es y por qué existe

Administrador único de fondos de Noctalia: Wallpaper Engine (Steam Workshop), imágenes y videos
locales y búsqueda en Wallhaven. El **service es la única fuente de datos**: escanea, aplica,
detecta la carga de GPU y persiste `state.json`. El **panel no lanza procesos ni lee archivos**:
publica requests por `wes_request` y dibuja los snapshots que el service publica.

La pantalla (`lib/screen.luau` + `lib/views/*`) es compartida por el panel compacto, la ventana
flotante y la escalera de anchos. Los entries son wrappers de nueve líneas que pasan el modo y el
ancho **al montar**: el host es dueño del tamaño y no se puede redimensionar un panel abierto.

## Qué NO hace

- No ejecuta `linux-wallpaperengine`, `mpvpaper` ni `pkill`: eso es del service y del CLI Go.
- No habla con la API de Wallhaven: publica `set_wallhaven` y el service consulta.
- No escribe `state.json`: cada control manda un request (`set_view`, `set_options`, …).
- No cambia de ancho en runtime: el widget resuelve la entrada correcta **antes** de abrir.
- No usa `fill` en la raíz ni hex de superficie: colores por rol del tema.
- No captura Escape (lo consume el host) ni teclas fuera de `capture_keys`.

## Features

- **Carrusel** coverflow de anchos variables: la carta enfocada manda y las laterales encogen con
  la distancia (caída 0–100, piso de encogimiento 20–100) y se levantan en arco (lift 0–100).
  Se ven 3, 5, 7 o 9 cartas (siempre impar), separación 0–100, barra de progreso y contador
  en full; en minimal la tira queda sin contador ni footer. Con el look del overview de
  Umbriel, en full el contador va en una pill arriba y el título de la carta enfocada en
  otra pill centrada abajo (el texto usa el ancho de la tarjeta menos 24 px). Si la tira no
  entra en el panel abierto se recorta la ventana (se quita la carta más lejana de cada
  lado, mínimo 3 cartas), no se encogen todas. Teclado (←/→/↑/↓/Home/End/PgUp/PgDn), click
  y hover en los bordes.
- **Grilla** con columnas automáticas desde el ancho real y una tarjeta objetivo de 240 px
  (override manual 2–8), celdas que llenan el ancho exacto, ancho/alto de tarjeta, scroll con
  alto numérico y **ventana virtualizada** desde el offset (filas visibles + buffer, tope de 300
  celdas por render); `revealKey` sigue al foco del teclado.
- **Wallhaven**: chips de pureza y categorías, orden, proporción, paginador con salto de página,
  resolución mínima/exacta, tope de resultados y estados de carga/error. Buscar trae **una** página;
  el resto se pide por lotes de hasta 3 con `wallhaven_more` (botón “Cargar más” o al llegar al
  final de la grilla): la API rota el seed, así que el dedupe por id compensa los repetidos y
  `has_more` dice si queda algo.
- **Miniaturas de video**: cualquier item `type = "video"` recibe su frame con `we still`, también
  dentro de `images_dir` (antes sólo `videos`/`engine`); el frame queda cacheado por ruta.
- **Opciones**: los 11 campos del engine en bloques colapsables cerrados por defecto (Playback
  abierto; Playback/Image/Performance/Input/Wallhaven/Layout), scroll con viewport
  calculado (`min(820, max_height - chrome)`, rueda + PgUp/PgDn), herencia por wallpaper
  (`overrides`), API key marcada como secreto, tema, color sólido, orden local, debug y
  diagnóstico de GPU. El fps vive en Performance y su base es el ajuste `engine_fps` (15..60,
  default 30). La densidad, la forma del panel (`panel_mode`), `show_header`, las animaciones y
  `show_label` viven en los ajustes del plugin, no en Opciones (el panel no puede escribir settings).
- **Propiedades** del `project.json` por wallpaper, con `--set-property` y reset.
- **Ciclo** con selección múltiple, minutos y orden secuencial/aleatorio.
- **Pausa/reanudar** (`p` o el botón del header), favoritos (`f`, el botón ★ del header para el
  wallpaper en pantalla, o el botón del medio del widget).
- **Teclado**: ←/→/↑/↓ y `h/j/k/l`, Home/End, PgUp/PgDn, Enter (aplica el foco), `g` (vista),
  `f` (favorito), `p` (pausa).
- **Multi-monitor**: selector “Aplicar en” (todas o una salida).
- **Diagnóstico de GPU**: medición por wallpaper, progreso, bloqueados con “permitir” y reporte
  autocontenido (`report`).
- **Widget**: tooltip con lo que suena y ★, click abre el panel correcto, derecho abre Opciones,
  medio alterna favorito, rueda rota el ciclo o navega la vista.
- **Compatibilidad**: las escenas que el backend convirtió a MP4 (`compat.state` `partial` o
  `unsupported`) llevan borde `warn` y tooltip en grilla y carrusel; el toggle
  `show_compat_warning` de Ajustes lo apaga.

## Cómo lo consume otro módulo

- Entry del panel: el widget lee `panel_entry` (`wes_store`-style map `b3l0w/wallpaper:panel` →
  `b3l0w/wallpaper:panel_w<N>`) o `~/.local/state/noctalia/panel-entries.json`, y llama
  `noctalia.togglePanel(entry)`. El service es el dueño de ese mapa.
- Estado: `wes_status`, `wes_catalog`, `wes_store`, `wes_nav`, `wes_screen` y `wes_panel_open`
  (lo publica la pantalla al abrir/cerrar para que el widget no cierre el panel al pedir
  Opciones). `wes_screen` acepta `screen`/`name`/`tab` + `nonce`; el widget publica
  `tab = "options"` **antes** de abrir. Requests: `wes_request` con `action` + `nonce`.
- Acciones aceptadas: `apply`, `stop`, `refresh`, `cycle_start`, `cycle_stop`, `probe`,
  `probe_all`, `set_options`, `set_property`, `clear_properties`, `set_wh_max`, `set_debug`,
  `report` (`debug_dump`), `set_theme`, `favorite`, `pause`, `resume`, `unblock`,
  `open_screen`, `nav`, `set_wallhaven`, `wallhaven_more`, `set_source`, `set_local_sort`,
  `apply_color`, `set_view`, `set_compat_warning`.
- Otro entry/plugin puede abrir `b3l0w/wallpaper:panel` (compacto base), `:float` o cualquier
  `:panel_w<N>`.

## Archivos

| Archivo | Líneas | Qué expone |
|---|---:|---|
| `panel.luau` | 9 | Wrapper del entry compacto base (1500 px): `onOpen/onClose/onKey/onFrameTick`. |
| `float.luau` | 9 | Wrapper del entry flotante (1500×820, `layer="follow"`). |
| `panel_e800.luau` … `panel_e1900.luau` | 9 c/u | 11 wrappers de la escalera (sin el escalón 1500, que es `panel`). |
| `widget.luau` | 209 | Bar widget: tooltip, texto según `show_label`, click/derecho/medio/rueda y resolución de entrada. |
| `plugin.toml` | 363 | Manifest API 56: settings (incl. `engine_fps` 15..60), widget, 11 escalones + base + flotante, service. |
| `translations/en.json`, `es.json` | 233 | i18n **plana** (`"panel.title": …`), 228 claves con paridad exacta y sin claves muertas. |
| `lib/screen.luau` | 1183 | Estado, modo/ancho, pestañas, `context()`, `render`, footer, teclas, watchers, animación, `desired()` y `loadMore`; delega el cromo en `lib/screen/chrome.luau`. |
| `lib/screen/chrome.luau` | 431 | Cromo (`M.fn(ctx)`): `outputRow`, `nowPlaying`, `iconButton`, `sourceSelect`, `searchInput`, `toolbar`, `headerActions`, `compactHeader`, `headerOptions`, `minutesControl`, `orderControl`, `cycleBar` y `emptyState`. |
| `lib/views/carousel.luau` | 434 | Tira coverflow ajustada al ancho, geometría, firma de animación, celdas, pill del contador (arriba), pill del título (abajo) y borde de compatibilidad. |
| `lib/views/grid.luau` | 349 | Columnas automáticas por ancho, celdas que llenan la fila, scroll virtualizado, huecos, `revealKey`, disparo de lotes al final, borde de compatibilidad y la barra de chips de color (32 segmentos + grises). |
| `lib/views/wallhaven.luau` | 304 | Barra de filtros, chips, paginador (1/1 sin resultados), “Cargar más” y banner de la fuente activa. |
| `lib/views/options.luau` | 946 | Engine (FIELDS) en bloques colapsables, fps en Performance, viewport del scroll, wallhaven, disposición, ajustes (incl. aviso de compatibilidad) y GPU. |
| `lib/views/properties.luau` | 79 | Tarjeta de propiedades del proyecto. |
| `lib/compat.luau` | 111 | Normaliza `compat` (`state`/`video`/`duration`/`updated`, con `updated` numérico o ISO), precedencia catálogo/status, `for_status` (el compat del item en pantalla) y decisión del borde. |
| `lib/{keys,tokens,theme,prefs,layout,ui,engine,cli}.luau` | — | Base F2: identidad, escala, roles, ajustes, layout, primitivas, campos y CLI. |
| `lib/panel_size.luau` | 376 | Geometría pura: escalera de anchos, `cardHeight` (40..560), `maxCellIn`/`fitStrip` (grilla) y el carrusel 2.0 (`carouselLayout`, `carouselScale`, `carouselLift`, `maxCentralIn`). |
| `lib/store.luau` | 656 | Estado persistente: defaults, `migrate`, `cleanLayout` (slots 3..9 impar, arco y lift) y copias defensivas. |
| `lib/{sources,playback,cycle,probe,gpuprobe}*.luau` | — | F3a: service, fuentes y medición (no los toca el panel). |
| `lib/outputs.luau` | 116 | Salidas reales: `real`/`targets`/`jobs` (un trabajo por salida), `last_jobs` (expande el comodín `*` del `last` guardado) y `prune` (con ventana de gracia: un apply recién lanzado no se poda). |
| `lib/thumbs.luau` | 89 | Miniaturas de video: ruta de origen, caché por hash, comando `we still` y enganche. |
| `lib/service/thumbs.luau` | 128 | Dominio thumbs del service (`M.make(deps)`): `thumbs_dir`, `video_thumb_path`, `apply_cached_thumbs` (caché del listado 15 s) y `video_thumbs` (frames de a cuatro). |
| `lib/colors.luau` | 103 | Paleta por item: hash/`cache_path`, comando de matugen (`--dry-run --json hex`), `parse` de las formas de salida y `accent_for` por modo del tema. |
| `lib/color.luau` | 181 | Búsqueda por color: HSL del hex, bucket de 32 segmentos, diff circular, grises aparte, hex del segmento y `matches` por item (Wallhaven o acento del bloque 3). |
| `lib/cache.luau` | 247 | Poda de la caché de miniaturas de Wallhaven: `parse_ls`, `thumbs`, `keep_names`/`protect_names`, `evictions` (300 MB, histéresis 80 %, huérfanos primero) y los comandos `ls`/`rm -f`. |
| `lib/service/colors.luau` | 140 | Dominio colors del service (`M.make(deps)`): `source_path`, `apply_cached_colors` y `generate_colors` (máximo 3 por tick, sin reintento por sesión). |
| `lib/service/wallhaven.luau` | 221 | Dominio Wallhaven del service (`M.make(deps)`): `cap`, `thumbs` (baja a disco + poda de la caché), `has_more` y `fetch` (secuencia, error+reintento, merge, lote y publicación). |
| `service.luau` | 1708 | Orquestador: catálogo, aplicación (incluido el comodín `*` sobre todas las salidas), ciclo, probe, publicación (incl. `compat` en `wes_status`) e IPC; arma los dominios `lib/service/*` con `deps` y les delega thumbs y Wallhaven. |
| `tests/panel_spec.luau` | 1090 | 252 checks: modos, teclas, vistas, minimal/`show_header`, estados y vacío por fuente, alto de tarjeta compartido (grilla y carrusel con la misma `h`), opciones colapsables (topes reales de los sliders), Wallhaven con lotes, wrappers vs manifest, widget, warm, ventana, caption y compat. |
| `tests/{sources,thumbs,engine}_spec.luau` | 309, 91, 87 | Puros: filtros y lotes de Wallhaven, miniaturas de video y defaults del motor (114, 21 y 31 checks). |
| `tests/grid_spec.luau`, `tests/edge_grid.luau` | 153, 94 | Geometría pura de la grilla: columnas, celdas que llenan el ancho, cromo y tope del slider de `panel_size` (sin cuenta paralela) y anchos degenerados. |
| `tests/compat_spec.luau` | 93 | 40 checks: normalización de `compat` (`updated` numérico o ISO, `duration`), `for_status` (el compat anterior no queda pegado al cambiar de item), precedencia catálogo/status y toggle del borde. |
| `tests/service_spec.luau` | 145 | 24 checks del service contra el stub del host: el comodín `*` se relanza en todas las salidas (arranque y `apply`), un color sólido no rompe el store, la pausa sobrevive a un sondeo sin `paused`, la gracia no poda el proceso recién lanzado y el `compat` del item anterior no queda pegado. |
| `tests/service_stub.luau` | 202 | Stub del host para el spec del service: `runAsync` responde como `b3l0w we`, `state.set`/`state.watch` registran lo publicado y lo que pide el panel. |
| `tests/panel_bench.luau` | 78 | Bench de 2400 items (grilla, grilla al final y Opciones); `./tests/run.sh bench`. |
| `tests/run.sh` | 194 | Inlina los módulos, carga los 13 wrappers reales y corre spec, edge o bench. |
| `tests/pure.sh` | 246 | Inlina los módulos puros y corre las 23 suites (1926 checks); el caso `service` carga el orquestador con el stub. |

## Compatibilidad (escenas convertidas a MP4)

Algunas escenas del Workshop no compilan sus shaders o scripts en Linux. El backend
(`b3l0w we`) las renderiza una vez en Xvfb y deja el clip en
`$XDG_VIDEOS/wallpaper-compat/<id>.mp4` (por defecto `~/Videos/wallpaper-compat`), con un
sidecar `<id>.json`. La conversión, la caché y la limpieza son del backend: el plugin no
lanza ffmpeg ni recorre esa carpeta, sólo lee lo que publica el contrato.

- `list --json` y `status --json` agregan por item
  `"compat": { "state": "full|partial|unsupported|unknown", "video": …, "duration": …, "updated": … }`.
  Un item sin `compat` (catálogo viejo) es `unknown`, nunca `full`. `duration` son segundos y
  `updated` es una fecha ISO (el front también acepta `updated` numérico).
- `status --json` publica por proceso `{output, pid, id, kind, alive, started, paused, log, compat}`;
  `alive` es lo que dice si corre y `started` es el_epoch de arranque. `list --json` **no** trae
  `kind`: el panel no puede basarse en él.
- `full` = escena original; `partial`/`unsupported` = convertida a MP4: **se reproduce el
  video, se perdió la interactividad** (clic, paralaje, partículas).
- Grilla y carrusel pintan el marco con `theme.warn()` y ancho 2 en las cards
  `partial`/`unsupported`, con tooltip `panel.compat_badge`; `nsfw` (danger) sigue mandando.
- El toggle **`show_compat_warning`** (Ajustes → “Aviso de compatibilidad en las cards”,
  encendido por defecto) apaga el borde; se persiste en `state.json` y el panel lo cambia con
  el request `set_compat_warning`.
- Si el item del catálogo no trae `compat` pero es el que está en pantalla, vale la de
  `wes_status` (el service publica el `compat` de `we status --json`).

## Decisiones

- **Escalera antes de abrir.** El host no redimensiona: el widget resuelve `panel_entry` (o
  `view.<modo>.panel_w` con `lib/panel_size`) y abre la entrada correcta. Un panel abierto nunca
  cambia de ancho; la opción de ancho avisa “aplica al reabrir”.
- **Carrusel 2.0: manda la central.** La tira ya no reparte el ancho en partes iguales:
  `k = 0.08 + caída/100 * 0.72` y `escala(d) = max(piso/100, 1/(1 + k*|d|))`, así que la carta
  enfocada conserva su ancho y las laterales encogen con la distancia (con `caída = 0` no hay
  arco: todas miden igual que la central). Si la tira no entra en el panel, **se recorta la
  ventana** (se quita la carta más lejana de cada lado, mínimo 3 cartas) en vez de encoger todo:
  la central no se achica. El centrado es con un *spacer* delante de la fila (manda el foco, no
  el reparto) y el lift levanta la central hasta 80 px, con la fila acotada al alto disponible.
  La geometría vive en `panel_size.carouselLayout` y la usan los cuatro llamadores (el panel,
  `desired()`, el widget y el service), así que todos calculan lo mismo. `spacing` ya no altera
  el encogimiento: es sólo el gap entre cartas. Con los defaults (5 cartas, caída 15, piso 50)
  la tira entra en 1300 px: el carrusel abre el escalón de 1300, no el base.
- **Escalón base visible.** `panel` (1500 px) es la única entrada visible en el launcher. Las
  otras once son la misma vista con otro ancho y se ocultan con:

  ```toml
  [shell.launcher.panels]
  ignored = [
    "b3l0w/wallpaper:panel_w800", "b3l0w/wallpaper:panel_w900",
    "b3l0w/wallpaper:panel_w1000", "b3l0w/wallpaper:panel_w1100",
    "b3l0w/wallpaper:panel_w1200", "b3l0w/wallpaper:panel_w1300",
    "b3l0w/wallpaper:panel_w1400", "b3l0w/wallpaper:panel_w1600",
    "b3l0w/wallpaper:panel_w1700", "b3l0w/wallpaper:panel_w1800",
    "b3l0w/wallpaper:panel_w1900"
  ]
  ```

- **Compacto vs flotante.** Compacto: `attached`, `height="content"` + `max_height=920`, scroll
  con alto numérico. Flotante: `floating`, `1500×820`, `layer="follow"`, scroll con `flexGrow`.
  `persistent` no se usa con `content`.
- **Motor suave por defecto.** `fps = 30` y `disable_mouse = true` son la base (el ajuste
  `engine_fps` la mueve entre 15 y 60); `--no-fullscreen-pause` y
  `--fullscreen-pause-only-active` se retiraron porque anulaban la pausa por pantalla completa.
  Un override inválido no deja al motor sin base: `engine.fill_base` repone fps y mouse.
- **API 56** y `wallhaven_api_key` con `secret = true`: la credencial no sale en
  `noctalia config export --credentials`.
- **Vistas sin estado propio.** `lib/views/*` recibe un `ctx` (S, snapshots, primitivas, requests)
  y no define callbacks globales; sólo los entries publican `onOpen/onClose/onKey/onFrameTick`.
- **i18n plana** para que el service viejo (`noctalia.tr("panel.apply_failed")`) y el panel nuevo
  resuelvan las mismas claves; ninguna cadena de UI vive en Luau salvo glifos, y los chips de
  Wallhaven usan `panel.wh_*` en vez de literales.
- **Ventana del grid por offset.** Se dibujan las filas visibles ± buffer con huecos arriba/abajo
  (el scroll tiene rango real); al cambiar fuente, búsqueda, favoritos, columnas o refrescar, el
  offset se reinicia y la ventana nunca pasa de 300 celdas.
- **Minimal real.** En `minimal` el header completo (título + subtítulo) sólo se dibuja con
  `show_header = true`; por defecto queda una fila con fuente, toolbar e iconos. Sin contador ni
  footer: la imagen manda (el vacío mide `tokens.layout.empty`, 180 px).
- **Una sola fórmula de alto.** `panel_size.cardHeight` es la única fuente: si el usuario fija
  `h`, se respeta **siempre**, también en minimal, acotado al rango del control
  (`CARD_MIN_H` 40..`CARD_MAX_H` 560, aunque el store acepte hasta 900); el recorte a
  `MINIMAL_AUTO_H` (140) aplica sólo al alto automático (9:16 del ancho), que tiene piso
  `CARD_MIN_H` y también tope `CARD_MAX_H` (así el alto dibujado siempre es representable por el
  slider). La grilla y el carrusel miden lo mismo con la misma `h`; el tope del slider de ancho es
  la celda real (`maxCellIn` del carrusel, `gridCellIn` de la grilla).
- **Grilla por ancho.** `grid_columns = 0` (default) deriva las columnas del ancho real y una
  tarjeta objetivo de 240 px (o `view.grid.w` si es >= 80); un valor 2–8 es override manual. El
  resto de la división se reparte de a 1 px para que la fila llene el panel.
- **Viewport de Opciones.** El scroll usa `min(820, max_height - 132)`; el chrome (header, footer
  y padding) se descuenta de 920. Los bloques largos arrancan cerrados y el primero (Playback)
  abierto, para que el final sea alcanzable con rueda o PgUp/PgDn.
