# tests.md — b3l0w/wallpaper

Inventario de specs. `tests/run.sh` cubre la pantalla nueva (260 checks en `spec`, 251 en `edge`, sin red);
`tests/pure.sh` cubre la base F2 (store, panel_size, engine, cli, tema, ui, prefs), los módulos de
F3a (sources, cycle, probe), las piezas del R3 (thumbs), la paleta por item (colors), la búsqueda por color (color) y la poda de la caché (cache) con módulos inlinados y stubs del host,
sin sesión gráfica ni procesos.

El service tiene spec propio desde la revisión de 2026-12-12: `tests/service_stub.luau` hace de
host (`runAsync` responde como `b3l0w we`, `state.set`/`state.watch` registran lo publicado y lo
que pide el panel) y `tests/service_spec.luau` maneja el service por el mismo canal que el
panel. Sus dominios en `lib/service/*` (thumbs y Wallhaven, con `deps` inyectadas) siguen sin spec
propio: necesitan el host completo. Su red se cubre con `luau-compile` sobre `service.luau` y los
módulos, y su lógica pura ya vive —y se prueba— en `lib/sources/wallhaven.luau` (filtros, página de
la API, merge, lote), en `lib/thumbs.luau` (hash de ruta, comando, enganche) y en
`lib/outputs.luau` (salidas reales, `jobs`, `last_jobs` y `prune` con gracia).

## Cómo correr

```bash
cd wallpaper

luau-compile tests/edge_*.luau     # sintaxis de los specs nuevos
luau-compile tests/panel_edge_spec.luau
./tests/pure.sh                    # 1926 checks (base + bordes + F3a + grilla + thumbs + service)
./tests/pure.sh store edge_cli     # un subconjunto
./tests/pure.sh service            # sólo el service (contra el stub del host)
./tests/run.sh                     # 252 checks de la pantalla (screen + views)
./tests/run.sh edge                # 251 checks de borde (tester F3b, verdes)
./tests/run.sh bench               # benchmark del render con 2400 items
```

`pure.sh` inlina cada módulo puro dentro de una función (`keys`, `engine`, `tokens`, `theme`,
`prefs`, `layout`, `ui` como `ui_lib`, `store`, `panel_size`, `grid`, `thumbs`, `cli`, `playback`,
`outputs`, `gpuprobe`, `cycle`, `probe`, `sources_engine`, `sources_local`, `sources_wh`) porque `luau` no resuelve los
`require("./x.luau")` del host desde un archivo temporal. Los specs incrustan sus fixtures
y reemplazan el global `noctalia`; nada toca disco real ni lanza procesos (`runAsync` se
intercepta). Los specs de fuentes reemplazan además `cli.we` por un stub síncrono.

Un caso rojo **no corta** la suite: se lista al final y `pure.sh` sale 1. Dentro de cada spec,
`check`/`eq` acumulan las fallas y las reportan todas juntas antes de fallar, así una falla no
esconde las siguientes.

## Specs

| Archivo | Caso | Qué cubre | Checks | Estado |
|---|---|---|---|---|
| `tests/store_spec.luau` | `store` | defaults, migrate, block, favoritos, overrides, copias, disco, arco del carrusel (caída 0..100, piso 20..100, lift 0..100) | 142 | verde |
| `tests/panel_size_spec.luau` | `panel_size` | escalera, `tierFor`, `entryFor`, celdas, carrusel 2.0 (`carouselLayout`: ventana de 5 y 9 cartas, recorte de la ventana, caída 0 = plano, piso 100 = sin encogimiento, piso 20, `maxCentralIn`, lift del arco), tira completa (`strip`/`fitStrip`), alto de tarjeta (`fixed` manda en minimal acotado a 560, auto 40..560 con tope de 140 en minimal), alias `MINIMAL_CARD_MAX`, `gridCellIn` (2 celdas + gap = interior), grilla | 177 | verde |
| `tests/engine_spec.luau` | `engine` | FIELDS sin los flags de pausa retirados, `BASE` a 30 fps con mouse off, `base_fps` en 15..60, `resolve` descarta overrides inválidos y `fill_base` repone la base | 31 | verde |
| `tests/panel_spec.luau` | `spec` (`run.sh`) | escalera y `desired()`, compacto/flotante, carrusel 3/5/7/9 con anchos variables (ventana de 9 y recorte a 3, anchos decrecientes y simétricos, central pedida de 500, alto 560, caída 0 = planos, piso 100 = sin encogimiento, lift con la central más alta y la fila acotada, regresión de los defaults) y minimal (`show_header`, footer y tope de tarjeta), grilla con alto numérico y `revealKey`, click/teclas, selección y ciclo, Wallhaven (chips/pager/error/carga, botón y disparo de `wallhaven_more`, pager 1/1), banner y vacío por fuente, vacío de `tokens.layout.empty` y error de catálogo, alto de tarjeta compartido entre grilla y carrusel con la misma `h` (fixed manda en minimal), opciones colapsables (abrir/cerrar, viewport del scroll, topes reales de los sliders de ancho en carrusel y grilla, fps en Performance, debug, PgDn), propiedades, GPU, watchers y props inválidas | 252 | verde |
| `tests/grid_spec.luau` | `grid` | columnas desde 800/1000/1500, celdas que llenan el ancho exacto, cromo de `panel_size` (sin `PAD_H` local), tope del slider = celda real (800/1000/1500/1900 × gap 0/4/8), alto compartido con el carrusel, tarjeta objetivo y override manual | 102 | verde |
| `tests/panel_edge_spec.luau` | `edge` (`run.sh edge`) | apertura compacto/flotante con ancho y entry, tab inicial por `wes_screen`/`context` y replay de nonce, `close` sin repintar, teclas (Escape, release, j/k/h/l, flechas, Enter en Wallhaven), `frameTick` sin animación / en segundos / delta nil, carrusel 0/1/3/5 con slots 3/4/0/99, grilla 0 y 2400 (ventana ≤300 y final alcanzable), Wallhaven page 0 / last_page 1 / filtros inválidos / error / carga, opciones con defaults y overrides, propiedades vacías y sin item, teclado de Opciones, widget (`show_label`, `panel_mode` y alias `wide`, `panel_entry` del service y archivo ausente/corrupto/válido, títulos multibyte, derecho/medio/rueda con vuelta), manifest+`capture_keys`+`require` de los 13 entries, i18n en/es contra el código y acciones contra ACTIONS del service | 251 | verde |
| `tests/cli_spec.luau` | `cli` | citado, `apply`/`stop`/`status`/`wallhaven`, callbacks | 46 | verde |
| `tests/ui_spec.luau` | `ui` | tokens, layout, `closeAction`, primitivas, árboles | 60 | verde |
| `tests/theme_spec.luau` | `tema` | roles por nombre, tema claro/oscuro, alfa, fallbacks | 44 | verde |
| `tests/prefs_spec.luau` | `prefs` | defaults y valores válidos de la config | 18 | verde |
| `tests/sources_spec.luau` | `sources` | `args` de `list`/`scan`/`wallhaven search`, normalización de las tres fuentes (`list`/`scan` no emiten `kind`), `from_path`, miniaturas, `api_page`/`last_page`, whitelists de filtros, `resmode` sólo con `res`, `has_more`/`batch_size` y dedupe de páginas rotadas, `{ ok, items }`, `find_root` y propagación de errores con `cli` stubbeado y con `cli.json` real (exit 1) | 120 | verde |
| `tests/thumbs_spec.luau` | `thumbs` | ruta de origen de un `type = "video"` en `images`, preview del workshop, `path_for` estable, `still_command` citado, enganche desde el caché y `pending` | 21 | verde |
| `tests/cycle_spec.luau` | `cycle` | `sanitize_ids`, minutos, orden, secuencial con vuelta, aleatorio con `rng` inyectado, vencimiento y bloque `cycle` de `wes_status` | 36 | verde |
| `tests/probe_spec.luau` | `probe` | umbral con piso/techo/NaN, duraciones, veredicto `heavy`/`ok`, fases warmup→sample→finish, cola de `probe_all` | 28 | verde |
| `tests/playback_spec.luau` | `playback` | orden `stop` → `setWallpaper` en imagen/Wallhaven, descarga y caché, fallos de entrada, `pids`/`signal_pids`/`signal` para motor y mpvpaper (con la salida y el `dataDir` citados), `map_status` contra el shape real del backend (`alive`/`started`/`paused`), pausa que sobrevive a un sondeo sin el campo y `merge_paused` | 61 | verde |
| `tests/outputs_spec.luau` | `outputs` | `is_real`/`real`/`targets` (nunca `"*"`), `jobs` por salida con su id, `prune` de procesos muertos (con y sin ventana de gracia) y `last_jobs` (el `last` con `output="*"` se relanza en todas las salidas) | 43 | verde |
| `tests/compat_spec.luau` | `compat` | normalización de `compat` (`duration` numérico, `updated` ISO o numérico), `for_status` (el compat del item anterior no queda pegado al cambiar de item), precedencia catálogo/status y toggle del borde | 40 | verde |
| `tests/service_spec.luau` + `tests/service_stub.luau` | `service` | el service contra el stub del host: el comodín `*` se relanza en todas las salidas al arrancar y al aplicar, un color sólido deja `last` en tabla y no rompe las mutaciones del store, la pausa sobrevive a un sondeo sin `paused`, la ventana de gracia no poda el proceso recién lanzado, el `compat` del item anterior no queda pegado y el arco del carrusel se persiste y se recorta (`set_view` con slots/caída/piso/lift) | 35 | verde |
| `tests/edge_store.luau` | `edge_store` | entrada no-tabla, versión futura, campos extra, `blocklist`/`favorites`/`cycle.ids` con tipos raros, `wallhaven_filters`, `view` parcial, `defaults()` completo, aislamiento de las 6 mutaciones, `last = nil` (las 5 mutaciones no crashean) y `empty_last`, rangos de `engine.Opts`, idempotencia | 194 | verde |
| `tests/edge_panel_size.luau` | `edge_panel_size` | `tierFor` 0/1/799/800/1900/1901/100000/negativo/NaN, `entryFor` por escalón contra las 12 entries, `slots` 0/1/2/5/99, `gap` negativo, `card_w` 0/1/5000, matriz de 700 combinaciones, `grid`, `fixed` degenerado (NaN/negativo/bajo el piso), `fixed` acotado (561/900/2000/inf), matrices de alto fijo×ancho×modo, auto 40..560, ancho NaN/±inf y piso de 40, topes del carrusel 2.0 (slots 0..99, caída/piso/lift, matriz de 3600 combinaciones y tira que entra) | 319 | verde |
| `tests/edge_grid.luau` | `edge_grid` | anchos 0/negativos/100000, `target`/`gap` NaN e infinitos, celdas de al menos 1 px, columnas 2..8, `gridCellIn` con gap NaN/ancho inf/pad NaN y tope >= 80 en la escalera real | 55 | verde |
| `tests/edge_cli.luau` | `edge_cli` | `quote` con apóstrofos/comillas/saltos/tabs/unicode/metacaracteres, args vacíos, `--opts`/`--props` que no serializan (encoder que lanza, nil, tabla, vacío), toggles de video, `stop`/`status`, callbacks con resultado nil, `wallhaven` | 99 | verde |
| `tests/edge_ui.luau` | `edge_ui` | huecos en acciones de `header`/`banner`, acciones vacías o con claves no numéricas, `closeAction` con ajuste true/false/ausente/0, `card` con opts nil/{} y ceros explícitos, `section`/`layout.page`/`layout.scroll` en orden, `tabs`/`pager`/`imageCard` | 90 | verde |
| `tests/edge_theme.luau` | `edge_theme` | `getColor` nil/vacío/no-string/que lanza, `isDarkMode` nil/string/número/que lanza, alfa fuera de 0..1 (incluye NaN e infinitos), paleta parcial, hex derivados | 123 | verde |
| `tests/edge_prefs.luau` | `edge_prefs` | host sin `getConfig`, config que lanza, tipos equivocados, mayúsculas, defaults | 40 | verde |

## Carrusel 2.0 (anchos variables, slots 3..9, arco)

El bloque 2 del plan cambia el contrato del carrusel: la tira ya no reparte el ancho en
partes iguales. La geometría vive en `lib/panel_size.luau` (`carouselLayout`,
`carouselScale`, `carouselLift`, `maxCentralIn`) y la usan los cuatro llamadores (el panel,
`desired()`, el widget y el service), así que todos calculan lo mismo.

- `panel_size` (177): la ventana de 5 y 9 cartas, el recorte de la ventana cuando la tira
  no entra (mínimo 3 cartas y la central **no** se encoge), la central pedida, la caída 0
  (planos), el piso 100 (sin encogimiento), el piso 20 como piso real, el tope
  `maxCentralIn` y el lift del arco.
- `edge_panel_size` (319): los topes de los controles (slots 0..99, caída, piso, lift), la
  matriz de 5400 combinaciones de `carouselLayout` (panel y central sanos, ventana
  coherente) y que la tira dibujada entra en el panel.
- `panel_spec` (252): 9 cartas dibujadas en 1900 px, la ventana recortada a 3 en 1000 px,
  los anchos decrecientes y simétricos, la central de 500, el alto de 560, la caída 0 y el
  piso 100 en la vista, el lift (la central más alta y la fila acotada al alto disponible)
  y la regresión de los defaults (la central sigue en 268 y las laterales quedan a menos
  de un 10 % de las del layout anterior).
- `store` (142) y `service` (35): el arco se persiste, se recorta y los slots se normalizan
  a un impar entre 3 y 9.

Contratos que cambiaron (el assert se actualizó con el porqué; no se aflojó ninguno):

- `size.carousel` devuelve la **central** (no una celda igual para todas) y el panel es el
  que pide la tira: con los defaults el carrusel abre el escalón de 1300 px, no el base.
- `CARD_MAX_H` pasó de 420 a 560 (el slider de alto llega hasta 560).
- El slider de ancho del carrusel se topa con `maxCentralIn` (la central que entra con
  toda la ventana), no con `maxCellIn` (el reparto de celdas iguales).

## Bordes cerrados (review-loop 2)

Los cuatro specs quedaron como los dejó el tester: el arreglo fue en producción y no se aflojó
una sola aserción.

| ID | Sev | archivo:línea | Escenario | Impacto | Fix sugerido |
|---|---|---|---|---|---|
| edge-store-1 | BAJA | `lib/store.luau:415` | `store.migrate({ wallhaven_filters = { max = 0/0 } })` → `wallhaven_filters.max` sigue siendo NaN (igual con `page = 1/0`). Todo el resto del archivo pasa números por `asNumber()` (finito); los filtros sólo miran `type(...) == "number"`. | `save()` serializa un estado con NaN/Infinity, que JSON no admite: el `state.json` no vuelve a leerse igual y el tópico de Wallhaven viaja con basura al backend (ver edge-cli-1). | Validar con `asNumber(raw_value)` en el mismo `if`, como `cleanBlocklist`/`cycle.minutes`. |
| edge-cli-1 | BAJA | `lib/cli.luau:193-196` | `cli.wallhaven({ page = 0/0 })` arma `b3l0w we 'wallhaven' 'search' '--page' 'nan' '--json'` (ídem `'inf'`). | El backend recibe una página imposible y falla la búsqueda; el usuario ve "respuesta inválida" sin causa. Encadenado con edge-store-1, el valor puede venir del propio `state.json`. | En la rama numérica: `if value == value and value ~= math.huge and value ~= -math.huge then` antes de `math.floor`. |
| edge-size-1 | BAJA | `lib/panel_size.luau:73` (y `:77`, `:91`) | `size.maxCellIn(1500, 0, 8)` → `inf`; `size.maxCard(0, 8)` → `inf`; `size.carousel(0, 8, 0, 1200)` → `(1200, inf)`. `available / slots` sin guarda. | El panel usa `maxCellIn` directo (`panel.luau:925`, con `carouselSlots()` sin normalizar): un `slots` 0 pone el ancho de tarjeta en infinito y rompe el layout del host. Hoy `store` normaliza 3/5, pero la función es API pública y F3 agrega el control de slots. | Normalizar `slots` al piso 1 antes de dividir (`local n = math.max(1, slots)`) o devolver 80 cuando `slots < 1`. |
| edge-ui-1 | BAJA | `lib/ui.luau:74` | Con `noctalia.getSetting` ausente (host viejo) o lanzando: `ui.closeAction()` propaga el error. | Un host sin ese ajuste tumba el render completo de la cabecera; `theme.luau` y `prefs.luau` ya envuelven sus lecturas del host en `pcall` por la misma razón (API 43 vs. hosts viejos). | `local ok, value = pcall(noctalia.getSetting, "shell.show_close_buttons"); if ok and value == false then return nil end`. |

Cierre: `edge-store-1` → ef7d814 · `edge-size-1` → 432969a · `edge-cli-1` → ed493c7 ·
`edge-ui-1` → 9a3bc39. `./tests/pure.sh` sale 0 y `./tests/run.sh` sigue 117/117.

## Ejes cubiertos fuera de los specs

- `lib/layout.luau` se prueba dentro del caso `ui` (`merge`, `page`, `fixed`, `row`, `scroll`, `spacer`).
- `lib/engine.luau` tiene caso propio (`engine`): `FIELDS`, `is_valid`, `resolve`, `BASE` y `fill_base`. Desde F3a no arma argv (`resolve` devuelve opciones canónicas y descarta el sentinel `default`), y ese camino lo ejerce `set_options` del service.
- `lib/playback.luau` se prueba con el CLI y el host stubbeados: el orden de las llamadas (`stop` antes de pintar), la pausa por PID y `map_status`. Lo que queda sin cubrir es el proceso real del backend (F4).
- La pantalla (`lib/screen.luau` + `lib/views/*`) la cubre `tests/panel_spec.luau` vía `tests/run.sh`:
  los módulos se inlinan, el host se stubea y `panel.render` se intercepta para mirar el árbol.
  Los entries reales son wrappers; el shim monta compacto o flotante y dispara los watchers.

## Bordes cerrados (tester F3b, review-loop 2)

`tests/run.sh edge` salió 1 con 7 checks rojos mientras estos tres hallazgos siguieron abiertos.
Ningún check se borró ni se skipeó: el arreglo fue en producción y el spec quedó igual.

| ID | Sev | archivo:línea | Escenario | Impacto | Fix aplicado |
|---|---|---|---|---|---|
| edge-f3b-1 | MEDIA | `widget.luau:41-43` (registro en `:200-203`) | `paint(status)` se registra para `wes_status` **y** `wes_store`; cuando dispara el store, el valor del watcher (la tienda) entra como `status`, no tiene `running` y la barra se repinta como idle. | Al marcar favorito (el service publica sólo `wes_store`, `service.luau:1393`) la barra borra el título y muestra el tooltip de idle hasta el próximo `wes_status`; lo mismo con cualquier cambio de vista/opciones. El ★ que el comentario dice arreglar nunca llega. | Ignorar el valor del watcher en el canal del store (`paint(nil)` vía wrapper `function() paint() end`) o distinguir el canal. |
| edge-f3b-2 | BAJA | `lib/screen/chrome.luau:409-427` | `emptyState()` decide el mensaje sólo por `type(catalog.items) ~= "table"`: ignora `catalog.loading` y `catalog.error`. | Con `items = {}` y `loading = true` el panel afirma "No se encontraron fondos"; un error de escaneo (`itemsError`) no se muestra fuera de Wallhaven: el usuario ve "no hay nada" en vez de la causa y tiene que adivinar. | Consultar `loading` (mensaje/loader) y `error` (banner con el texto) antes del mensaje de vacío. |
| edge-f3b-3 | BAJA | `lib/views/wallhaven.luau:54-56` y `:70-72` | `purity_code`/`categories_code` aceptan cualquier string de 3 caracteres como código (`"abc"` → `"abc"`, `"zzz"` → `"zzz"`). | Con un `wallhaven_filters` viejo o editado a mano, ningún chip de pureza queda activo y el toggle publica un código imposible (`"1bc"`); `sources/wallhaven.luau:66-67` lo rechaza después, así que el click no cambia nada visible. | Validar `^[01][01][01]$` antes de aceptar el código y caer al default en otro caso. |

Cierre: `edge-f3b-1` → `widget.luau` registra el store con `function() paint() end` (lee el
`wes_status` fresco; el ★ y el título sobreviven); `edge-f3b-2` → el body consulta
`catalog.loading` (`kit.loadingState`) y `catalog.error` (`kit.errorState`) antes del vacío;
`edge-f3b-3` → `is_code` valida `^[01][01][01]$` y cae a `100`/`111`.

`./tests/run.sh` 185/185 · `./tests/run.sh edge` 242/242 · `bench` verde · `pure.sh` 1371/1371.

## Bloque 3 — paleta por item (colors)

`tests/colors_spec.luau` (23 checks, puro): parseo de las tres formas de
matugen (`colors.<modo>.primary`, `colors.primary.<modo>` string u objeto y
`colors.primary` plano), rechazo de basura y de hex corto, `cache_path`
estable y distinto por ruta, `command` con quoting y redirección, y
`accent_for` por modo del tema.

`run.sh` 254/254 y `run.sh edge` 251/251: grilla y carrusel pintan el borde
base con `item.colors` y caen al borde del tema sin paleta; el foco, la
selección y los estados (aplicado, pureza, compat) conservan sus roles.

## Bloque 4 — búsqueda por color (sólo grilla)

`tests/color_spec.luau` (28 checks, puro): `hue_key` de rojo/verde/azul y
grises, diff circular con wrap, cromático vs gris (999), `matches` por
segmento, lista de Wallhaven (elige el más saturado), acento del bloque 3
(dark/light) y `segment_hex`.

`run.sh` 260/260: la grilla full dibuja 32 chips + grises + "todos"; el click
en un segmento filtra (sólo quedan los azules), "×" limpia y el carrusel no
muestra chips ni filtra. `run.sh edge` 251/251.

## Carrusel con pills (look del overview)

El carrusel adopta el patrón del overview de Umbriel (MIT, C++: se copian las
medidas, el código es Luau nuevo): contador en pill arriba, título de la carta
enfocada en pill centrada abajo y la barra fina entre la tira y el título. Sólo
el carrusel: la grilla no se toca.

`tests/panel_spec.luau` suma 2 checks (262 en total):

- full compacto: existen las rows con `key = "carousel-count"` y
  `key = "carousel-caption"` (un check con las dos condiciones).
- minimal: ninguna de las dos keys aparece (sin pills, sin contador, sin
  caption).

Los checks anteriores siguen intactos: el label `N/total` se sigue encontrando
dentro de la pill del contador, las 5 celdas se siguen contando (las pills son
`row`, no `column`) y minimal sigue sin barra ni contador.

`run.sh` 262/262 · `run.sh edge` 251/251 · `pure.sh` verde (1977 checks) ·
`bench` verde (peor 0.33 ms/render).

## Bloque 5 — poda de la caché de Wallhaven

`tests/cache_spec.luau` (35 checks, puro): parse de `ls -l --time-style=+%s`,
filtro `thumb-*.jpg`, nombres seguros, `keep`/`protect` (la miniatura del
wallpaper aplicado no se borra nunca), `evictions` (entra en el tope, límite
inválido, huérfanos primero, fase B sin dejar el set vacío ni el último keep,
empate determinista) y los comandos `ls`/`rm -f` con quoting y descarte de
rutas con `/` o `..`.

El service llama `podar()` al final de `thumbs()`: como mucho una vez por
minuto, no corre durante una búsqueda y no toca el thumb del aplicado.
`run.sh` 260/260 · `run.sh edge` 251/251 · `pure.sh` verde.

