# bugs.md — b3l0w/wallpaper

Hallazgos verificados por revisión de integridad. Una fila = un hallazgo con línea,
escenario reproducible e impacto. La columna Estado dice si ya se cerró (con el commit
que lo arregla y lo prueba) o si está diferido a otra fase.

## F2 — Base del frontend (design system, store, panel_size, cli)

Revisión en contexto cero de `75abdee..f3c791a`. Sin hallazgos críticos ni altos.

Cierre de la revisión: **9 cerrados** en esta fase (un commit por ID, con su test puro nuevo)
y **2 diferidos a F3**. F2-05 se difiere porque las tres settings (`density`, `show_label`,
`panel_mode`) se declaran en el `plugin.toml` nuevo y F2-09 porque `cli.luau` se cablea en el
service nuevo: `plugin.toml` y `service.luau` no se tocan en F2.

### Store · `lib/store.luau`

| ID | Sev | Estado | archivo:línea | Escenario reproducible | Impacto | Fix |
|---|---|---|---|---|---|---|
| F2-01 | MEDIA | cerrado (a6e9902) | `lib/store.luau:145` (y `203`, `211-212`) | `local a = store.migrate({ view = { carousel = { slots = 5 } } })` → `local b = store.toggle_favorite(a, "w1")` → `b.view.carousel.slots = 3` → `print(a.view.carousel.slots)` imprime **3**. Igual con `wallhaven_filters`: mutar la copia cambia el original. | `copyState` copia el nivel superior pero deja `view.carousel`, `view.grid` y `wallhaven_filters` **por referencia**, mientras el comentario de `142-144` promete que "el llamador puede mutar el resultado sin tocar el original". Cualquier vista F3 que ajuste `slots`/`panel_w` sobre una copia "inmutable" corrompe el estado ya publicado en `wes_store` sin pasar por `save`. | Copiar también `carousel`, `grid` y los filtros en `copyState` (o quitar la promesa del comentario y documentar que son tablas compartidas). |
| F2-02 | BAJA | cerrado (512e673) | `lib/store.luau:345` | `store.defaults().view.grid.panel_w` → `nil` y `store.defaults().view.grid.slots` → `nil`, pero `store.migrate({}).view.grid.panel_w` → `0` y `slots` → `5`. | `LayoutState` declara `panel_w`/`slots` obligatorios y `defaults()` los omite: el `State` de una instalación nueva (sin `state.json`, `load()` devuelve `defaults()` **sin** migrar) no cumple su propio tipo. Hoy lo tapan `tonumber(...) or 0` en `panel.luau:915` y `service.luau:206`; el primer consumidor que compare `state.view.grid.panel_w < 800` explota con "attempt to compare nil". | Completar la grilla en `defaults()` (`slots = 5, panel_w = 0`), como ya hace `cleanLayout`. |

### Design system · `lib/theme.luau`, `lib/prefs.luau`, `lib/ui.luau`

| ID | Sev | Estado | archivo:línea | Escenario reproducible | Impacto | Fix |
|---|---|---|---|---|---|---|
| F2-03 | BAJA | cerrado (548d72e) | `lib/theme.luau:90` | Tema API 43+ que define `outline` y `outline_variant`: `getColor("outline")` gana siempre en `theme.dim()`. El estándar de la familia y `theme-and-colors.md` dicen `dim() = outline_variant`. | `outline` está retirado como nombre en API 43 (el host lo mapea con warning): el texto tenue y los glifos apagados salen con el color equivocado en shells nuevas. | Invertir el orden: `role("outline_variant") or role("outline")`. |
| F2-04 | BAJA | cerrado (d2e4627) | `lib/theme.luau:59` y `:64` | Tema donde `getColor("on_surface")` devuelve `nil` (host viejo o rol no definido): `theme.text()` → `"#FFFFFF"` y `theme.surface()` → `"#808080"`. | Contradice el encabezado del módulo ("el fallback se deriva MEZCLANDO `surface`/`on_surface`, no de un hex pensado para modo oscuro"): con superficie clara, texto blanco sobre blanco — exactamente el bug que el módulo dice evitar. | Antes del hex, derivar un polo por luminancia (`noctalia.isDarkMode()`) o caer a `on_surface_variant`/`surface_container`. |
| F2-05 | BAJA | **DIFERIDO a F3** | `lib/prefs.luau:22`, `:31`, `:36` | `noctalia.getConfig("density")`, `("show_label")` y `("panel_mode")` — esas tres claves **no existen** en `wallpaper/plugin.toml` (las settings declaradas son `grid_columns`, `wallhaven_*`, `images_dir`, `videos_dir`, `scan_depth`, `debug`, `animations`, `default_view`, `sync_colors`, `gpu_threshold`, `probe_*`, `video_*`, `download_dir`). | Los tres lectores devuelven siempre su default: `density() = "cozy"` → `ui.densityPadding()` siempre `tokens.space.md`; `show_label()` siempre `false`; `panel_mode()` siempre `"compact"`. `tokens.row.*` (48/56/64) no lo usa nadie: la densidad que la capa promete no es configurable. | Declarar las tres settings en `plugin.toml` o borrar los tres lectores y la tabla `tokens.row`. |
| F2-06 | BAJA | cerrado (29e4284) | `lib/ui.luau:41` (retorno `nil` en `:43`) | `ui.header(t, nil, { ui.closeAction(), ui.button({ text = "x" }) })` con `shell.show_close_buttons == false`: `ui.closeAction()` devuelve `nil`, la tabla queda con un hueco y `ipairs` corta en 1 (verificado: `#t = 3` pero `ipairs` recorre sólo el primer elemento). | El patrón natural de F3 (lista literal de acciones) **pierde silenciosamente** todos los botones que siguen al de cierre, justo cuando el shell oculta ese botón. | Documentar "nunca en lista literal; insertar con `if x then table.insert(...)`", o devolver un nodo invisible (`visible = false`) en vez de `nil`. |
| F2-07 | INFO | cerrado (85e323b) | `lib/ui.luau:209` | `grep -n 'fill = "' lib/ui.luau` → único literal de color del módulo: `fill = "surface_container"` en `imageCard`. | El encabezado dice "colores sólo por `theme.*`"; este punto queda fuera del módulo de tema y no sigue un cambio de rol. | `fill = theme.surface()`. |

### CLI · `lib/cli.luau`

| ID | Sev | Estado | archivo:línea | Escenario reproducible | Impacto | Fix |
|---|---|---|---|---|---|---|
| F2-08 | BAJA | cerrado (ba3ad69) | `lib/cli.luau:106-110` (y `113-117`) | `req.opts` con un valor que el encoder del host rechaza → `encode()` devuelve `nil` → el flag `--opts` se omite y el `apply` sigue igual. | El wallpaper se aplica con los defaults del engine y el usuario pierde `fps`/`scaling` **sin error, sin log y sin aviso**, cuando el resto del puente sí distingue éxito de fallo. | Abortar con `cb(nil, "no se pudo serializar --opts")` en vez de seguir. |
| F2-09 | INFO | **DIFERIDO a F3** | `lib/cli.luau:1` | `grep -rn "cli\." panel.luau service.luau widget.luau` → 0 resultados: sólo `tests/cli_spec.luau` lo ejercita, con `noctalia.runAsync` stubbeado. | El puente al backend no tiene consumidor ni prueba de integración real; el contrato (flags de `b3l0w we` en `feat/we-processes`) está validado a mano, no por un test. | Nada en F2: wirearlo en el service (donde corresponde) y dejar el stub como unidad. |

### Tests · `tests/pure.sh`, `tests/panel_size_spec.luau`

| ID | Sev | Estado | archivo:línea | Escenario reproducible | Impacto | Fix |
|---|---|---|---|---|---|---|
| F2-10 | BAJA | cerrado (7b28552) | `tests/pure.sh:63` | `casos=(store panel_size cli)`: no hay caso para `tokens`, `theme`, `prefs`, `layout` ni `ui`. | Los dos defectos de tema (F2-03 y F2-04) y el mapeo de densidad (F2-05) pasaron sin que nada los mirara; el design system es la única capa nueva con cero cobertura. | Agregar `tema` y `prefs` al preludio con un stub de `noctalia.getColor`/`getConfig` (son puros fuera del global). |
| F2-11 | INFO | cerrado (99cbe27) | `tests/panel_size_spec.luau:107` | `ok(odd_c > 0, "carousel: celda positiva con panel no alineado")` — el valor real es 254 (`carousel(5, 8, 0, 1350)`). | La única aserción de ese caso es casi vacía: pasaría igual con una celda de 1 px o con la fórmula rota en cualquier punto por encima de 80. | `eq(odd_c, 254, ...)`. |

### Bordes de la review-loop 2 · `store`, `panel_size`, `cli`, `ui`

Segunda pasada del tester (contexto cero). Cada fila nació de un spec que fallaba en rojo; el
arreglo va en producción y el spec que lo reproduce quedó intacto.

| ID | Sev | Estado | archivo:línea | Escenario reproducible | Impacto | Fix |
|---|---|---|---|---|---|---|
| edge-store-1 | BAJA | cerrado (ef7d814) | `lib/store.luau:415` | `store.migrate({ wallhaven_filters = { max = 0/0 } })` deja `max = NaN` (igual con `page = 1/0`): el saneo de filtros sólo mira `type(...) == "number"`. | `save()` escribe un `state.json` con NaN/Infinity que JSON no admite y no vuelve a leerse igual; el valor viaja al backend como `--page nan`. | Usar el mismo `asNumber` finito que el resto de la migración. |
| edge-size-1 | BAJA | cerrado (432969a) | `lib/panel_size.luau:73` (y `:77`, `:91`) | `size.maxCellIn(1500, 0, 8)` → `inf`; `maxCard(0, 8)` → `inf`; `carousel(0, 8, 0, 1200)` → `(1200, inf)`. | `available / slots` sin guarda: `panel.luau:925` pasa `carouselSlots()` y un `slots` 0 pone el ancho de tarjeta en infinito. | Sin conteo usable (0, negativo o no finito) devolver la celda mínima de 80 px; el resto de la cuenta queda igual. |
| edge-cli-1 | BAJA | cerrado (ed493c7) | `lib/cli.luau:193-196` | `cli.wallhaven({ page = 0/0 })` arma `--page nan` (ídem `inf`). | El backend recibe una página imposible y la búsqueda falla sin causa visible; encadenado con edge-store-1 el valor llega desde el propio `state.json`. | `page` se normaliza a entero finito `>= 1`; los demás numéricos no finitos se omiten. |
| edge-ui-1 | BAJA | cerrado (9a3bc39) | `lib/ui.luau:74` | Con `noctalia.getSetting` ausente (host viejo) `ui.closeAction()` propaga el error y tumba la cabecera. | Un host sin ese ajuste rompe el render completo. `theme` y `prefs` ya envuelven sus lecturas del host. | `pcall` alrededor de `getSetting`: sin ajuste vale el default (botón visible). |

### Ejes revisados sin hallazgos

- **store, contrato con `75abdee`**: comparación diferencial automatizada (viejo vs nuevo, mismo `engine`,
  `defaults()` + 18 entradas de `migrate` incl. `nil`, `{}`, basura, rangos, `slots` pares): **0
  diferencias** en 1015 checks. `block`/`unblock`/`toggle_favorite`/`replace_override`/
  `replace_defaults`/`drop_override_keys`/`is_blocked` conservan semántica y firma; ninguna muta la
  tabla recibida. `save`/`load` siguen escribiendo/leyendo `state.json` v1 (`VERSION = 1`, mismo
  `noctalia.json.encode(state, true)`, mismos campos). `M.key()` es aditivo.
- **panel_size, contrato con `75abdee`**: las 7 funciones y las 6 constantes comparadas sobre
  `tierFor`/`entryFor`/`grid` para todo ancho 0..2000 (paso 7) y `maxCellIn`/`maxCard`/`carousel`
  sobre 5 anchos × 2 slots × 4 gaps × 5 tarjetas: **idénticas**. `entryFor(1500)` →
  `b3l0w/wallpaper:panel`; el resto `b3l0w/wallpaper:panel_w<N>`, y esos ids coinciden con los 12
  entries de `plugin.toml`. Único agregado: `M.BASE_W`.
- **keys**: `status/catalog/store/nav/screen/request` valen lo mismo que los literales vivos de
  `panel.luau:15-19,3495`, `service.luau:22-25,1612,1754` y `widget.luau:5-9` (`wes_*`);
  `panel_entry = "panel_entry"` y `base_panel = "b3l0w/wallpaper:panel"` coinciden con
  `service.luau:192-215`.
- **cli contra el contrato real**: `internal/plugins/we/cli/{apply,stop,status,wallhaven}.go` de la
  rama `feat/we-processes` acepta exactamente `--kind|--id|--file|--output|--opts|--props|--json`,
  `--video-loop/--no-video-loop|--video-mute/--no-video-mute|--video-hwdec/--no-video-hwdec`,
  `--video-options` (con `value(true)`: sí acepta un valor que empieza con `-`, así que `--vo=gpu`
  viaja bien), `stop --output` repetible y `wallhaven search --page/--query/--purity/--categories/--sorting`.
  El citado con `'…'` + `'\''` es correcto y los callbacks reciben `(nil, "exit N: …")`.
- **UI contra API 56**: `ui.scroll(props, children)` sólo se invoca desde `layout.scroll(children, opts)`
  en el orden correcto (y el comentario lo advierte); no hay `wrap`, ni `width` en `ui.label`, ni
  `maxWidth` en `row/column`; `ui.box` se usa como hoja; colores por rol, sin literales (F2-07 cerrado).
- **`tests/run.sh`**: el runner viejo quedó intacto; el único cambio es inlinar `keys` antes de
  `panel_size`, sin tocar el spec de 117 checks.
- **`tests/pure.sh`**: inlina `tokens`, `theme`, `prefs`, `layout` y `ui` además de `store`,
  `panel_size` y `cli`. Ojo: el módulo `ui` se inlina como `ui_lib` porque `ui` es un GLOBAL del
  host; un `local ui` dejaría al host sin UI dentro del spec.

### Observación (fuera del alcance F2, preexistente)

`types/noctalia.d.luau:1` documenta `luau-analyze --defs=types/noctalia.d.luau`, pero el
`luau-analyze` instalado no acepta `--defs` y rechaza `declare` como error de sintaxis si el archivo
se pasa como input: el chequeo de tipos que la cabecera promete no se puede correr con este
toolchain. No lo introduce este diff (`types/` no está en `75abdee..HEAD`). `luau-compile` de los 9
módulos revisados sí da limpio.

## F3a — Service orquestador (módulos de sources, playback, ciclo y probe)

Revisión en contexto cero de `39ab7ad..81d056d` (`service.luau` 1928→1671, `lib/sources/*`,
`lib/{playback,cycle,probe}.luau`, `lib/engine.luau` recortado, `catalog/local/wallhaven`
eliminados). Comparación contra `git show 39ab7ad:wallpaper/service.luau` como contrato.
`luau-compile --binary` limpio en `service.luau`, `lib/playback`, `lib/cycle`, `lib/probe` y los
tres `lib/sources/*`. No se corrieron `run.sh`/`pure.sh` (verificados por el orquestador).
Ojo: el worktree dejó de estar limpio **durante** esta revisión (F3b escribiendo en paralelo, ver
F3a-15); los archivos de F3a no aparecen modificados, y las lecturas de `panel.luau` (acciones
`send({…})`) son del panel de `81d056d`, que este diff no toca.

### Playback · `lib/playback.luau`, `service.luau`

| ID | Sev | Estado | archivo:línea | Escenario reproducible | Impacto | Fix |
|---|---|---|---|---|---|---|
| F3a-01 | ALTA | cerrado 5c64de0 | `lib/playback.luau:183-191` (y `:105-116`), `service.luau:782-802` | Con `linux-wallpaperengine` (o `mpvpaper`) corriendo en `eDP-1`, aplicar una imagen local o un resultado de Wallhaven: `apply` → `launch` → `playback.apply` → `set_image` → `repaint`. `grep -n "playback.stop" service.luau` → sólo `:834` (`stop`), `:979` (`probe_finish`) y `:1425` (`act_color`); el camino de imagen/wallhaven no pasa por ninguno. | El proceso anterior queda vivo: dos wallpapers compitiendo por la GPU y la imagen tapada por el motor. El viejo hacía `stop_on(target)` + `sweep_all(preserve)` antes del `repaint` (`39ab7ad:service.luau:1100-1106` y `:1063-1084`), con el comentario explícito de "un solo wallpaper vivo". | Llamar `playback.stop(target)` (o `we stop --output`) antes de `set_image`, como ya hace `act_color:1425`. |
| F3a-02 | ALTA | cerrado 6b51038 | `service.luau:865` (origen en `:885-894`) | Aplicar a todas las salidas (`output == "*"`): el loop deja `S.status.output = "*"` (`:891`). Después, cambiar `fps` en Opciones (`set_options` → `restart_running`) o una propiedad del wallpaper en pantalla (`act_property:1262`): `launch(item, S.status.output or ...)` recibe `"*"` y `cli.apply` manda `--output '*'` (`lib/cli.luau:99-102`); en imagen, `repaint("*", path)` → `setWallpaper("*", …)`. | El relanzamiento apunta a una salida inexistente: el motor no arranca (o arranca con un `--screen-root *` inválido) y el usuario cree que las opciones nuevas se aplicaron. `act_pause:1271` sí contempla `"*"`; `restart_running` no. | Expandir `"*"` con `noctalia.outputs()` dentro de `restart_running` (o no guardar `"*"` en `S.status.output`). |
| F3a-03 | MEDIA | cerrado a858724 | `lib/playback.luau:228-239` | Con un video local en pantalla (`mpvpaper`), tecla `p` del panel → `pause` → `act_pause` → `playback.signal(output, true)`, que hace `pgrep -f '--screen-root <output>'`. El argv de mpvpaper es `mpvpaper -l background -o '…' <output> <file>` (`39ab7ad:service.luau:982-983`): no contiene `--screen-root`. | El video sigue reproduciéndose mientras `wes_status.paused = true`; al segundo `p` el panel cree que reanuda. La pausa de videos se perdió respecto del viejo, que mandaba `SIGSTOP` al PID del pidfile (`39ab7ad:service.luau:1499-1507`). | Ampliar el patrón a `mpvpaper.*<output>` (o exponer `we pause --output` en el backend). |
| F3a-04 | MEDIA | cerrado e7467d8 | `service.luau:902-903` (callback en `:791-801`) | `b3l0w we apply` falla (exit ≠ 0: binario ausente, id inválido): `apply` ya ejecutó `mark_applied` → `S.state.last` persistido, `S.status.running = true`, `graceUntil = now + 4000`; la notificación de error llega después por el callback. | El panel muestra "aplicado" hasta 4 s y `state.json` guarda un `last` que no está en pantalla: al recargar el shell el arranque lo relanza y vuelve a fallar (notificación duplicada). El viejo sólo marcaba cuando `launch` devolvía `true` (`39ab7ad:service.luau:1119-1127`). | Mover `mark_applied` al `if ok` del callback de `launch` (y dejar el estado optimista sólo para el `graceUntil`). |

### Estado y publicación · `service.luau`

| ID | Sev | Estado | archivo:línea | Escenario reproducible | Impacto | Fix |
|---|---|---|---|---|---|---|
| F3a-05 | MEDIA | cerrado 576c4f0 | `service.luau:1059-1091` (`publish_status()` en `:1089`) | Con el servicio quieto (nada cambia), cada 2 s: `poll_status` lanza `b3l0w we status --json` (`playback.STATUS_MS = 2000`) y publica `wes_status` completo aunque todos los campos sean iguales. `grep -n "STATUS_MS" lib/playback.luau service.luau` → `:16` y `:44`. | Un `fork+exec` cada 2 s más un `state.set` que hace re-renderizar panel y widget cada 2 s. El viejo publicaba status sólo al cambiar algo (acciones, apply/stop, ciclo): no había sondeo ni publicación periódica (`39ab7ad:service.luau:144-181`, `:1862-1886`). | Publicar sólo si cambió la firma (p. ej. `id|paused|running|output|fps`) y, si el sondeo es imprescindible, espaciarlo a 5-10 s. |
| F3a-07 | BAJA | cerrado 6c8f789 | `service.luau:856-867` | Dos salidas aplicadas (`output = "*"` en `eDP-1` y `HDMI-A-1`). Cambiar `fps` en Opciones: `restart_running` sólo relanza `S.status.id` en `S.status.output` (la última salida). `grep -n "pairs(S.procs)" service.luau` → 0 resultados. | La segunda salida sigue con el fps/scaling viejos hasta que se la vuelva a aplicar; el viejo recorría `pairs(S.procs)` y relanzaba todas (`39ab7ad:service.luau:1335-1355`). | Iterar `S.procs` como antes y usar `S.status` sólo como fallback. |
| F3a-08 | BAJA | cerrado a8d48f1 | `service.luau:1003` (escritura en `:806`, limpieza en `:835`) | `mark_running` anota `S.procs[output]` también para imágenes; `stop` lo borra, pero `poll_status` limpia el status sin tocar `S.procs` (`:1079-1087`). Después de un apply que murió, `probe_start` lee `S.procs[output]` como "lo que está en pantalla" y `probe_finish:974-982` lo relanza. | La medición de GPU "restaura" un wallpaper que ya no está: reaparece un fondo que el usuario no eligió. | Podar `S.procs[output]` cuando `poll_status` limpia el status. |
| F3a-14 | BAJA | cerrado df38411 | `service.luau:1414-1418` | `apply_color` con `focusedOutputName()` vacío en el instante del click (el caso que el propio `current_output:742` documenta para callbacks asíncronos): aborta con `apply_failed`. El viejo resolvía `target` **dentro** del callback del CLI, cuando el host ya tenía foco (`39ab7ad:service.luau:1786-1790`). | Falla un `apply_color` que antes funcionaba, con salidas válidas disponibles. | Resolver `target = current_output()` dentro del callback de `playback.color`, como antes. |

### Fuentes · `lib/sources/*`, `service.luau`

| ID | Sev | Estado | archivo:línea | Escenario reproducible | Impacto | Fix |
|---|---|---|---|---|---|---|
| F3a-06 | MEDIA | cerrado 263ebe6 | `lib/sources/wallhaven.luau:18-27` y `:64-80` | `src_wh.args` agrega `--order`, `--res`, `--resmode` y `--ratios` cuando los filtros vienen con valor (el panel manda `order` y `ratios` desde `S.wh`, `panel.luau:181-190,1313-1327`). El contrato del backend verificado en F2 (fila "cli contra el contrato real") enumera `wallhaven search --page/--query/--purity/--categories/--sorting`, sin esos cuatro flags. Además ya no se valida nada: la vieja `wh.build_url` traducía `sfw→100`, `all→111` y descartaba `ratios`/`res` inválidos (`39ab7ad:lib/wallhaven.luau:11-35,78-105`). | Con un ratio u orden elegido, la búsqueda puede volver `exit 2: unknown flag` → el panel muestra "búsqueda fallida" sin resultados; un filtro basura del store ahora viaja hasta la API en vez de descartarse. No verificable en este worktree (backend en otro repo). | Rutear por `cli.wallhaven` (que ya tiene la tabla y el saneo de `page`) o confirmar los flags en el backend y volver a validar contra tablas locales. |
| F3a-10 | BAJA | cerrado 73d2104 | `lib/sources/local.luau:163-175`, `lib/sources/engine.luau:59-71` | `we scan --json` / `we list --json` devuelven `{ ok = true, items = [...] }` (la forma que sí usa `we status`, `lib/playback.luau:70`): `normalize_all` hace `ipairs(decoded)` sobre un mapa y devuelve `{}` con `err = nil`. `src_wh.entries:84-95` sí desenvuelve `.items`/`.data`. Los specs alimentan arrays pelados (`tests/sources_spec.luau:123,177`). | Catálogo vacío sin error visible ("no hay wallpapers") si el backend envuelve la respuesta; el spec no lo detecta porque prueba la forma que el código asume. | Reusar un `entries()` común en las tres fuentes y agregar el caso "respuesta envuelta" al spec. |
| F3a-12 | BAJA | cerrado 5acd4aa | `lib/sources/engine.luau:74-82` (`service.luau:570` pasa `nil`) | `src_engine.fetch(nil, …)` siempre: `--root` nunca viaja. El viejo resolvía la instalación (`catalog.find_root()`) y pasaba `--root <ruta>` (`39ab7ad:service.luau:654,671`). | La fuente engine depende ahora de que el backend auto-detecte Steam; si no lo hace, catálogo vacío y sólo el error del CLI en el log. Cambio de dueño no verificado en este worktree. | Exponer el root (setting o `find_root` equivalente) o confirmar el auto-detecto del backend. |
| F3a-11 | BAJA | cerrado 60264a7 | `lib/cli.luau:196-225` | `grep -rn "cli.wallhaven" lib/ service.luau panel.luau widget.luau` → sólo la definición: `M.wallhaven` no tiene consumidor; `src_wh.args:18-27,64-80` reimplementa la misma tabla de flags. | Dos definiciones del mismo comando; la que tiene tests de saneo de `page` (`tests/edge_cli.luau:224-262`) no es la que corre en producción. | Borrar `M.wallhaven` o hacer que `src_wh` lo use. |

### Especificaciones · `tests/*_spec.luau`, `tests/pure.sh`

| ID | Sev | Estado | archivo:línea | Escenario reproducible | Impacto | Fix |
|---|---|---|---|---|---|---|
| F3a-09 | BAJA | aceptado (F4) | `service.luau:617-703` | El estado de paginación (`seq` monotónico, `append`, `pending`, `retries`, `wallhaven_cap()`, `nextAt`) quedó en el service. `tests/pure.sh` sólo inlina `lib/sources/wallhaven.luau` (merge/last_page/api_page); `grep -n "wallhaven_fetch" tests/` → 0 resultados. | El eje "gap de wallhaven / cap / monotonicidad" no tiene ninguna prueba: romper el descarte por `seq` o el tope de páginas deja los 1160 checks en verde. | Extraer el estado a un módulo puro con el `fetch` inyectado y cubrir `seq`, `pending`, tope y backoff. |
| F3a-13 | BAJA | cerrado 0843ebc | `lib/playback.luau:65-89`; `tests/sources_spec.luau:57-83,120-132` | `M.map_status` es puro (traduce `we status` a `wes_status`) y `tests.md` lo declara sin spec; `S.status.running/paused/id` dependen sólo de él. En los specs de fuentes, `cli.we` se reemplaza por un stub que entrega la tabla ya decodificada, así que `cli.json` (exit code, `pcall` del decode) nunca corre para `scan`/`list`/`wallhaven`. | Falso verde: un cambio de forma de `we status` (item anidado, `paused`) o un exit code que ahora hay que interpretar pasa la suite entera. | Agregar `map_status` a `pure.sh` con 3 fixtures (anidado, paused, vacío) y un caso de fuente con `{ exitCode = 1 }` real. |

### Tamaño, acoplamiento y árbol de trabajo

| ID | Sev | Estado | archivo:línea | Escenario reproducible | Impacto | Fix |
|---|---|---|---|---|---|---|
| F3a-15 | ALTA | no aplica (coordinación) | árbol de trabajo (no hay archivo F3a) | Mientras corre esta revisión, **otro proceso escribe F3b en el mismo worktree**: `git status --short` pasa de limpio a `M panel.luau, panel_e800..e1900, plugin.toml, widget.luau`, `D panel_e1500.luau`, `?? float.luau, lib/screen.luau, lib/views/` (mtimes 10:58-11:00, en plena revisión). `panel.luau` quedó en **22 líneas** y `require("./lib/screen.luau")`, que no está trackeado; `plugin.toml` sube a `version = "0.5.0"` / `plugin_api = 56`. | Un `git add wallpaper/` para el commit de F3a se lleva media F3b: la rama quedaría con un panel que requiere un módulo ausente del commit (el plugin no carga) y con el manifiesto en API 56, contra el `.hermes.md` que declara 43/0.4.1. Los archivos de F3a sí están intactos (`git status` no muestra `service.luau` ni `lib/{cli,playback,cycle,probe,engine}` ni `lib/sources/*`), así que esta revisión es válida contra `81d056d`. | Commitear F3a por rutas explícitas (nunca `git add wallpaper/`) o esperar a que F3b cierre y commitee lo suyo en su propio worktree. |

**Cierre (fix-frontend-f3a):** 13 de las 15 filas quedaron cerradas, una por commit:
F3a-01 → 5c64de0 · F3a-02 → 6b51038 · F3a-03 → a858724 · F3a-04 → e7467d8 · F3a-05 → 576c4f0 ·
F3a-06 → 263ebe6 · F3a-07 → 6c8f789 · F3a-08 → a8d48f1 · F3a-10 → 73d2104 · F3a-11 → 60264a7 ·
F3a-12 → 5acd4aa · F3a-13 → 0843ebc · F3a-14 → df38411.
F3a-09 se acepta como deuda: la paginación de Wallhaven sigue en el service y su cobertura real
es la integración de F4 (`we wallhaven search` + `seq`/`pending`/tope contra el backend).
F3a-15 no era un bug del código: era coordinación con F3b, que ya commiteó en este worktree;
todos los fixes entraron por rutas explícitas de `service.luau`/`lib`/`tests`.

**Tamaño/acoplamiento (sin fila propia, es estructural):** `service.luau` sigue en 1671 líneas y
el service importa 11 módulos. Bloques que todavía se pueden extraer sin reescritura: publicación
(`:201-304`, ~100 líneas), sondeo de estado (`:1055-1091`), paginación de Wallhaven
(`:617-703`, ver F3a-09) y miniaturas (`:402-494`, `:593-615`). Dependencias cruzadas nuevas:
`probe → gpuprobe` y `service → gpuprobe` (dos lecturas del mismo host); `cli` es compartido por
`sources/*`, `playback` y el service (fan-in 5, sin ciclos). `lib/engine.luau` ya no arma argv:
devuelve opciones canónicas y el `--opts/--props` JSON se serializa en `cli.luau:108-125` — esa
serialización no tiene spec propio.

### Ejes revisados sin hallazgos

- **Acciones IPC**: comparación programática de las dos tablas `ACTIONS` (`39ab7ad` vs `81d056d`):
  **26/26 presentes**, más `report` como alias de `debug_dump`. Ninguna cambió de shape ni de
  efecto salvo lo anotado arriba. Las 19 acciones que manda `panel.luau` (`grep -o 'action =
  "[a-z_]*"'`) y las de `widget.luau` existen todas. `onIpc(event, payload)` sigue aceptando tabla
  **o** string JSON, con `pcall` agregado al decode (`service.luau:1579-1602`); `refresh` sigue
  cortocircuitando; el dedupe por `nonce` y el `handle` son idénticos.
- **Publish**: `wes_status` publica los mismos 10 campos (`running, paused, id, title, output,
  since, fps, cycle, wallhaven{…}, probe{…}`); `wes_catalog` es superset exacto del viejo
  (`items, ts, root, wallhaven`) + `source/error/loading/page/last_page`; `wes_store` sigue siendo
  `S.state`; `wes_nav` y `wes_screen` con el mismo shape y nonce. `panel_entry` conserva el mapa
  `b3l0w/wallpaper:panel` y **mejora** el archivo: ahora lee, mergea y reescribe
  (`service.luau:236-273`) en vez de pisar las entradas de otros plugins (`39ab7ad:193-220`). El
  único cambio de momento de publicación es el de F3a-05.
- **Throttles**: catálogo 1000 ms, `update` 500 ms, thumbs 5000 ms, gap de Wallhaven 400/1200 ms y
  debounce de save 1500 ms: los cinco valores son los mismos del viejo
  (`service.luau:36-42,1605-1623` vs `39ab7ad:1862-1886`).
- **Restore y `last = nil`**: `stop` deja `S.state.last = { id = nil, output = nil }` igual que el
  viejo (`:849` vs `39ab7ad:1147`); el arranque relanza con `resolve_item` (más robusto que el
  `find_item` del viejo) y exige `last.output` string. Sin pérdida de camino.
- **Ciclo**: mismo `index % #ids + 1`, `random` que no avanza el índice, `due(now, nextAt)` con
  `nextAt = 0` inicial, `ids` saneados sin duplicados y `cycle_set` que arranca con `cycle_tick()`.
  Diferencias intencionales: techo de 1440 min (el viejo no tenía) y truncado a entero.
- **Probe**: mismas fases (warmup 3000 → sample 4000, `elapsed` reiniciado al pasar de fase),
  umbral 85 con piso/techo, y `probe_all` que saltea bloqueados y ya medidos — `S.state.blocklist`
  es un mapa `id → entrada` (`lib/store.luau:61,592`), así que `probe.queue` funciona con el shape
  real.
- **`catalog/local/wallhaven` eliminados**: `grep -rn --include=*.luau "lib/catalog\|lib/wallhaven\|\./lib/local\.luau\|\./lib/wallhaven\.luau" wallpaper/`
  → 0; el único `--root` que sobrevive es un flag opcional sin llamador (F3a-12).

---

## F3b — Fix de la revisión (13/13 cerrados)

Contexto cero. Sujeto: `lib/screen.luau` (1306), `lib/views/{carousel 289, grid 192, wallhaven 276,
options 832, properties 79}`, 13 wrappers de 9 líneas, `widget.luau` (184), `plugin.toml` (API 56,
13 paneles / 1 widget), `translations/{en,es}.json` (238 claves) y `tests/panel_spec.luau` (93).
Paridad contra `git show 81d056d:wallpaper/panel.luau` y `references/ui-and-layout.md` /
`panels-and-modes.md`. `luau-compile` sobre los 12 archivos: limpio.

## F3b — Pantalla nueva (entries, vistas, widget, manifest)

| ID | Sev | Estado | archivo:línea | Escenario reproducible | Impacto | Fix |
|---|---|---|---|---|---|---|
| F3b-01 | MEDIA | cerrado | `widget.luau:146-149`, `lib/screen.luau:1102`, `:1131-1134`, `:1289-1304` | Click derecho en el widget con el panel cerrado: `onRightClick` hace `send({action="open_screen", screen="options"})` (→ `wes_request`) y recién después `noctalia.togglePanel(panelEntry())`. El service convierte eso en `wes_screen` (`service.luau:1326-1332`). Si el service publica antes de `onOpen` (despacho síncrono del `state.set`, o panel residente con el watcher ya registrado), el watcher deja `S.tab="options"` y `M.open` lo pisa con `S.tab="browse"` en `:1102`; `open` sólo honra el modo options si `context` es la cadena `"options"` (`:1131`), cosa que `togglePanel(entry)` no puede mandar. Con el panel ya abierto, `togglePanel` lo cierra, así que tampoco entra a Opciones. | El atajo "derecho abre Opciones" que anuncia el README (`README.md:40`) abre la galería o cierra el panel según el orden de despacho; no hay camino determinista al panel de Opciones desde el widget. | Leer `noctalia.state.get(keys.screen)` en `M.open` (aceptando `screen`/`name` y el `nonce`) antes de fijar `S.tab`, o pasar la pantalla como argumento de `togglePanel`. |
| F3b-02 | MEDIA | cerrado | `lib/views/grid.luau:146`, `:184-187`, `lib/screen.luau:375-380` | Con 1200 resultados de Wallhaven, bajar hasta el final dos veces (`onScroll` → `S.gridWindow = window + 120` → `240` → `360`…). Cambiar de fuente con el selector (`setSource`), filtrar por favoritos o buscar: `gridWindow` sólo se resetea en `M.open` (`screen.luau:1110`), no en `setSource`/`focusTo`/búsqueda. | Cada render dibuja `min(#items, gridWindow)` celdas (hasta 2400): el costo por repintado crece con el uso y no vuelve atrás; con el presupuesto de 25 ms del host el scroll y el `frameTick` se abortan a mitad. El panel viejo dibujaba una ventana de viewport con `S.offset`/`maxOffset` (`81d056d:panel.luau:1923-1984`). | Resetear `S.gridWindow` en `setSource`, en el cambio de búsqueda/favoritos y en `refresh`, y acotar la ventana dibujada a las filas visibles ± una pantalla. |
| F3b-03 | MEDIA | cerrado | `plugin.toml:40-45`, `lib/prefs.luau:31-32` | Apagar "show_label" en los ajustes del plugin y abrir el panel: `prefs.show_label()` no tiene ningún consumidor (`grep -rn "show_label" --include=*.luau wallpaper/` → sólo `plugin.toml` y la definición en `prefs.luau`). | Ajuste visible en Noctalia que no hace nada: el carrusel sigue mostrando el caption (`carousel.luau:280-285`) y la grilla sus marcas (`grid.luau:114-116`). También `prefs.panel_mode()` queda sin uso (el widget lee la config directo). | Usar `prefs.show_label()` en el caption del carrusel y en `grid marks`, o sacar el setting del manifest. |
| F3b-04 | MEDIA | cerrado | `lib/screen.luau:78`, `:1181-1185`, `lib/views/carousel.luau:223-227` | Abrir el panel: el viejo `open()` hacía `S.warm = true` (`81d056d:panel.luau`, bloque `S.anim = 0; S.warm = true; panel.setNeedsFrameTick(true)`), el nuevo nunca lo pone en `true` (sólo `warm = false` en `S` y `S.warm = false` al consumirlo). | La rama de calentamiento del carrusel es código muerto: el primer render decodifica cada miniatura al tamaño escalado del vecino y cada cambio de foco vuelve a decodificar a tamaño mayor — el tirón que el viejo evitaba dibujando un frame invisible a tamaño máximo. | `S.warm = true` en `M.open` antes del primer `render()` (y de paso `S.lastFirm = nil`). |
| F3b-05 | BAJA | cerrado | `plugin.toml:226` (y los 12 `capture_keys` iguales), `lib/screen.luau:1042-1053` | Con el panel abierto, pulsar `j`, `k`, `h` o `l`: el host sólo entrega los chords de `capture_keys` (`Left, Right, Up, Down, Prior, Next, Home, End, Return, g, f, p`), así que `key == "j"/"k"/"h"/"l"` nunca se alcanza. | Las ramas vim del handler (y la navegación `j/k` por filas de la grilla en `:1042-1047`) son inalcanzables; el README tampoco las documenta. Código muerto que parece una feature. | Agregar `"j","k","h","l"` a los `capture_keys` o borrar las ramas. |
| F3b-06 | BAJA | cerrado | `tests/panel_entry_shim.luau:13-35`, `tests/run.sh:48`, `tests/panel_spec.luau:84` | El runner no carga `panel.luau`, `float.luau` ni ningún `panel_e*.luau`: el shim replica `onOpen` con `SCREEN_MODE/SCREEN_WIDTH/SCREEN_ENTRY` propios. Cambiar `panel_e800.luau:6` a `screen.open(context, "compact", 900, "panel_w800")` (o borrar una `[[panel]]` del manifest) deja el suite en 93/93; `check(#tiers == 12)` (`panel_spec.luau:84`) mira `panel_size`, no el manifest. `grep -rln widget tests/` → vacío: el widget no tiene ninguna cobertura. | El eje "escalera" (13 entries con ids del manifest, `panel_entry` resuelto antes de abrir) y el widget completo (click/right/middle/scroll/tooltip) no están verificados por ningún test. | Agregar al runner un check que lea cada wrapper y compare `(modo, ancho, id)` con `plugin.toml`, y un spec mínimo del widget con `barWidget` stubbeado. |
| F3b-07 | BAJA | cerrado | `tests/run.sh:1-59` (sin rama `bench`), commit `6347ad0` | `git show --stat 6347ad0` borra `tests/panel_bench.luau` (78 líneas, medía ms/render con 2400 items y las opciones abiertas) y `run.sh` perdió el `if [ "$caso" = "bench" ]`. Hoy `./tests/run.sh bench` corre el spec e ignora el argumento, y `.hermes.md` sigue documentando el bench. | No queda forma de medir el presupuesto de 25 ms/callback: el commit de perf `038d9a5` ("firma del carrusel sin reconstruir el contexto por frame") no tiene medición y la ventana creciente de F3b-02 tampoco se puede acotar con datos. | Restaurar un modo `bench` sobre el harness actual (mismo `host_stub`, catálogo de 2400 y opciones abiertas). |
| F3b-08 | BAJA | cerrado | `lib/views/carousel.luau:152-158` | Catálogo de Workshop con un título largo (p. ej. 60 caracteres): el caption es `ui.label({text = ctx.itemTitle(item), maxLines = 1, flexGrow = 1})` sin `maxWidth` ni corte. El viejo truncaba por codepoints con `truncate(itemTitle(item), math.min(TITLE_MAX=22, max_chars))` (`81d056d:panel.luau:788-821`); la grilla nueva sí trunca (`grid.luau:92-99`). | El texto desborda el ancho de la tira (el host no recorta solo) y desplaza las marcas ★/✓/⚠ del caption; con títulos del Workshop es el caso normal, no el borde. | Truncar por codepoints en `caption` como ya hace `grid.marks`, o `maxWidth = width` de la celda. |
| F3b-09 | BAJA | cerrado | `README.md:36`, `lib/screen.luau:771-806` | Leer el README y buscar los controles: "Pausa/reanudar (`p` o el header), favoritos (`f`, botón o botón del medio del widget)". `headerActions` sólo tiene refresh, favoritos-filtro, selección, gauge, settings y Stop; no hay botón de pausa ni de marcar favorito (el `star` es `onlyFav`, un filtro). | El README promete dos controles del header que no existen; el usuario que no usa el teclado no puede pausar ni marcar favorito desde el panel. | Agregar el botón de pausa/favorito o corregir la fila del README. |
| F3b-10 | BAJA | cerrado | `README.md:33`, `lib/views/options.luau:786-817`, `README.md:68` | "Opciones: los 13 campos del engine…, tema, color sólido, orden local, debug, densidad y forma del panel": `M.body` arma engine, wallhaven, layout y settings; no hay control de `density` ni de `panel_mode` (viven sólo en el manifest). Además la tabla Archivos dice `lib/screen.luau | 1299` y el archivo tiene 1306. | Dos afirmaciones del README no se corresponden con el código; la fila de líneas quedó stale con `038d9a5`. | Sacar densidad/forma del panel de la lista de Opciones (o agregar los toggles) y actualizar el conteo. |
| F3b-11 | BAJA | cerrado | `translations/en.json`, `translations/es.json` | `grep` de las 238 claves contra todo el Luau: 18 no las referencia nadie — `panel.pause`, `panel.resume`, `panel.favorite`, `panel.properties`, `panel.no_properties`, `panel.missing_project_json`, `panel.count`, `panel.range`, `panel.unlabeled`, `panel.defaults_tooltip`, `panel.apply_options`, `panel.cycle_started`, `screen.next_open`, `settings.debug.on`, `settings.debug.off`, `settings.carousel_spacing.description`, `plugin_name`, `plugin_description`. | La paridad 238/238 pasa (misma basura en los dos idiomas) y esconde que no hay mensaje para "sin propiedades"/"falta project.json" (`properties.card` devuelve `nil` y no dice nada). Se arrastran del panel viejo, donde también estaban muertas. | Podar las 18 o cablear las que faltan (pausa en el header, mensaje de propiedades vacías). |
| F3b-12 | BAJA | cerrado | `lib/views/wallhaven.luau:14`, `:108-125`, `lib/views/options.luau:249-252`, `:285`, `lib/views/carousel.luau:135`, `lib/views/grid.luau:77`, `lib/views/options.luau:513`, `:548` | Cadenas de UI en Luau: `"Top"` como opción de orden (el resto usa `panel.wh_sort_*`), chips y select con `"SFW"/"Sketchy"/"NSFW"/"General"/"Anime"/"People"`. Y hex literales: `fill = "#00000000"` en las dos tarjetas y `"#1e1e2e"` como color por defecto del input. | Contradice "ninguna cadena de UI vive en Luau salvo glifos" (`README.md`) y "colores sólo por rol" (`lib/ui.luau:4-6`); "Top" queda sin traducir y el hex fijo no sigue al tema. | `panel.wh_sort_top` + claves de chips; `theme.alpha("surface", 0)` para el transparente. |
| F3b-13 | BAJA | cerrado | `tests/panel_spec.luau:308`, `:343-345`, `:434` | Aserciones de conteo: `check(#sliders > 2)`, `check(#toggles >= 2)` y `toggles[#toggles].props.onChange(false)` (asume que el último toggle del árbol es el de debug; hoy lo es por el orden layout→settings). `check(geometry().desired_entry ~= nil)` es siempre verdadera si `size.entryFor` no explota. | Reordenar las tarjetas de Opciones o borrar un slider deja el suite verde apuntando al control equivocado; el check de `desired_entry` no afirma qué entrada se espera. | Localizar los controles por etiqueta (`engine.debug`/`engine.fps`) y afirmar el valor exacto de `desired_entry`. |

### Ejes revisados sin hallazgos

- **Wrappers (13).** `panel.luau` (compact/1500/`panel`), `float.luau` (float/1500/`float`) y los 11
  `panel_e800..panel_e1900` pasan exactamente el ancho y el id de su `[[panel]]` en `plugin.toml`
  (verificado con `for f in panel*.luau; grep -o 'screen.open(...)'`). Ninguno guarda el modo en una
  variable de módulo: `S.mode` se fija desde el argumento en `M.open:1095` y ningún `open(context)`
  puede pisarlo con `nil`. `close/key/frameTick` existen y las vistas no definen globales
  (`grep -rn "^function [a-zA-Z]" lib/` → sólo `function M.*`).
- **Layout API 56.** Raíz `page.page({flexGrow=1})` sin `fill` ni `width` (`screen.luau:1003`,
  `layout.luau:26-31`); scroll con `height` numérico en compacto y `flexGrow` en flotante en grilla
  (`grid.luau:168-174`) y opciones (`options.luau:779-784`); sin `wrap`, sin `width` en label, sin
  `maxWidth` en `ui.row`/`ui.column` (`grep` vacío); `ui.box` siempre hoja; colores por rol salvo
  F3b-12. `height="content"` + `max_height` y `density`/`show_label`/`panel_mode` declarados.
- **Escalera.** `size.entryFor`/`tierFor` producen los 12 ids compactos + `:float`; el widget resuelve
  `panel_entry` (estado, después archivo, después `view.<modo>.panel_w`) antes de `togglePanel` y el
  service MERGEA `panel-entries.json` en vez de pisarlo (`service.luau:237-278`). No hay cierre +
  reapertura para cambiar de ancho.
- **i18n.** Todas las claves literales y dinámicas de `screen`/vistas/widget existen en `en` y `es`
  (paridad exacta, 238/238); lo que falta es poda (F3b-11) y literales (F3b-12), no claves rotas.
- **Widget.** `onClick`, `onMiddleClick`, `onScroll` (con `startsGesture`), tooltip con ciclo/★,
  truncado por codepoints a 20 y fallback de entrada están implementados y coherentes con
  `[widget.actions] middle/right = "none"`; el único defecto es el camino a Opciones (F3b-01).
- **Constantes de chrome.** `56/92/48/44` (`grid.luau:129-142`) y `OPTIONS_H = 820`
  (`options.luau:12`) son idénticas a las del panel viejo (`81d056d:panel.luau:1909-1921` y
  `:107`), así que no las reporto como regresión; quedan como riesgo si cambia el alto real del
  header/footer.

### Cierre (fix F3b-01..F3b-13)

Cada fila se cerró en `plugin/wallpaper`; el suite quedó en **146 checks del panel** (antes 93),
**1161 puros** y **i18n 217/217 sin claves muertas**. Commits: F3b-01 `ae09011`+`5596170`,
F3b-02 `ae09011`+`c5f9a61`, F3b-03 `5596170`, F3b-04 `ae09011`, F3b-05 `9eb7e92`,
F3b-06/07/13 `d5ddb33`, F3b-08 `6f95f9b`, F3b-09 `ae09011`+`5d5a1a2`, F3b-10 `5d5a1a2`,
F3b-11 `6f95f9b`+`fb9a5a0`, F3b-12 `6f95f9b`+`fb9a5a0`.

- **F3b-01.** `screen.open` consume `wes_screen` (`tab`/`screen`/`name` + nonce) antes de fijar la
  pestaña; el widget publica `tab = "options"` antes de abrir y usa `wes_panel_open` para no
  cerrar un panel ya abierto. Tests: widget derecho cerrado → Opciones; abierto → cambia de tab.
- **F3b-02.** La grilla dibuja filas visibles ± buffer desde `S.gridOffset` con huecos arriba y
  abajo, tope de 300 celdas; `resetGrid()` en fuente, vista, búsqueda, favoritos, columnas y
  refresh. Test: 50 scrolls al final no agrandan la ventana y `g1200` es alcanzable.
- **F3b-03.** `prefs.show_label()` pinta el título corto en la barra (`setText`); `panel_mode()`
  acepta `float`/`wide`. Tests del widget en ambos estados y de prefs.
- **F3b-04.** `S.warm = true` al abrir y `false` en el primer `frameTick`; test de opacidad 0 y
  limpieza.
- **F3b-05.** `j/k/h/l` en los 13 `capture_keys`; verificado desde el manifest.
- **F3b-06.** El runner carga los 13 wrappers reales y los compara contra `plugin.toml`; el widget
  se ejercita con `barWidget` stubbeado (click/derecho/medio/rueda/tooltip/etiqueta).
- **F3b-07.** `./tests/run.sh bench` renderiza 2400 items (grilla, final y Opciones) e imprime
  ms/render; falla a 4× el presupuesto de 25 ms.
- **F3b-08.** Caption truncado a 22 codepoints y `maxWidth`; test con multibyte.
- **F3b-09.** El header suma pausa/reanudar y favorito del wallpaper en pantalla (y el README lo
  refleja).
- **F3b-10.** README: densidad/`panel_mode` ya no figuran en Opciones; conteos al día (screen 1384,
  spec 598, etc.).
- **F3b-11.** 28 claves muertas podadas (217 restantes), `panel.no_properties` cableada como
  mensaje cuando el wallpaper no expone propiedades.
- **F3b-12.** Chips y orden “Top” por clave (`panel.wh_*`); transparente con
  `theme.alpha("surface", 0)` y color por defecto del input desde el tema.
- **F3b-13.** Aserciones exactas: 10 sliders, 12 toggles, debug localizado por etiqueta
  (`enabled = true`) y `desired_entry` exacta.

## Review 2026-12-12 — Front del plugin (10 hallazgos)

Informe completo en `docs/reviews/revision-2026-12-12.md` (front + back). Acá están los diez
hallazgos del front con su estado. Todos cerrados en la rama `fix/wallpaper-review` (sin commit:
los committea el principal) y cada uno con su test.

| ID | Sev | Estado | archivo:línea | Escenario reproducible | Impacto | Fix |
|---|---|---|---|---|---|---|
| F-review-01 | **CRÍTICA** | cerrado | `service.luau:1435` (`act_color`) y `lib/store.luau:228` (`copyState`) | Aplicar un color sólido y después marcar un favorito: `S.state.last = nil` y `copyState` indexaba `state.last.id` sin guarda. | Reventaba **toda** mutación del store (favoritos, opciones, block/unblock) tras un color sólido. | `last` nunca es nil: `store.empty_last()` en `act_color` y `stop()`; guarda de tipo en `copyState`. |
| F-review-02 | ALTA | cerrado | `service.luau:781` (`apply "*"`) y `service.luau:1678` (arranque) | Aplicar en todas las salidas y recargar el shell: se guardaba la última salida que respondió y los demás monitores quedaban sin wallpaper. | Al reiniciar el shell, un monitor se quedaba sin fondo. | Se persiste `last = { id, output = "*" }` y el arranque expande con `outputs.last_jobs` (una salida real por trabajo). |
| F-review-03 | ALTA | cerrado | `service.luau:1028` (`poll_status`) y `lib/playback.luau:96` | Pausar y esperar un sondeo: `poll_status` pisaba `paused = false` cada 2 s porque el backend no manda el campo. | La pausa se apagaba sola: no había forma de reanudar. | `playback.merge_paused`: la pausa vigente se conserva si el backend no manda `paused`. |
| F-review-04 | ALTA | cerrado | `tests/playback_spec.luau:193` | El spec fijaba `{ running, title, fps, since }`, que el backend nunca emite. | Un contrato ficticio en los tests esconde los bugs de contrato. | El spec usa el shape real `{ output, pid, id, kind, alive, started, paused, log, compat }`; `alive` → corriendo y `started` → `since`. |
| F-review-05 | MEDIA | cerrado | `lib/compat.luau:18` y `:29` | `updated` llegaba como época en segundos (número) y el front exigía texto; `duration` no existía. | El compat perdía la fecha y la duración: nunca se veían. | `normalize_updated` (número → ISO) y `normalize_duration` (número o texto numérico). |
| F-review-06 | MEDIA | cerrado | `lib/sources/engine.luau:91` y `lib/sources/local.luau:157` | `list --json` y `scan --json` no emiten `kind`, pero el normalizador y el README lo prometían. | El panel podía basarse en un campo que nunca llega. | `kind` fuera del normalizador y del README. |
| F-review-07 | MEDIA | cerrado | `service.luau:1022` (`poll_status`) y `lib/outputs.luau:97` (`prune`) | Aplicar y cambiar las opciones antes de que el proceso figurara en `we status`: la poda corría antes de la ventana de gracia. | El proceso recién lanzado se perdía y las opciones no lo relanzaban. | `prune` no poda dentro de `graceUntil`. |
| F-review-08 | MEDIA | cerrado | `lib/playback.luau:330` (`signal`) y `:338` (`color`) | Una salida con apóstrofo (`DP-1's`) o un `dataDir` con espacio rompía la comilla del comando. | El comando entero se comía el resto de la línea. | `cli.quote` para el patrón y para el `dataDir`. |
| F-review-09 | BAJA | cerrado | `service.luau:1032` (`poll_status`) y `lib/compat.luau:49` (`for_status`) | Cambiar de wallpaper sin que el backend resolviera el índice: el `compat` del item anterior quedaba pegado. | El item nuevo aparecía como `partial`/`unsupported` sin serlo. | `compat.for_status`: si el item cambió y no vino `compat`, vuelve a `unknown`. |

Tests: `tests/service_spec.luau` (24 checks, el service contra el stub del host) cubre los fixes
del orquestador (01, 02, 03, 07, 09); `tests/edge_store.luau` (01), `tests/outputs_spec.luau`
(02, 07), `tests/playback_spec.luau` (03, 04, 08), `tests/compat_spec.luau` (05, 09) y
`tests/sources_spec.luau` (06) cubren los módulos puros. `./tests/run.sh` 225/0 y
`./tests/pure.sh` 1828/0.
