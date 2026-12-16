# b3l0w/kanban

## Qué es y por qué existe

Plugin de Noctalia (`plugin_api = 56`) que muestra el trabajo de GitHub —issues o
un proyecto v2— como tablero de columnas, más cinco dashboards (overview,
notificaciones, actividad, feed, repositorios) y un widget de barra. En total son
seis tabs: tablero + cinco dashboards.

Existe porque mirar GitHub con `gh` en una terminal obliga a cambiar de ventana.
Acá el service corre `gh` y publica el resultado en `noctalia.state`; el panel y
el widget sólo dibujan. El service es el único que lanza procesos.

## Qué NO hace

- No tiene backend Go: el "back" es `service.luau`, que orquesta `lib/service/*`.
- No escribe en GitHub sin un pedido explícito del panel (crear, mover, marcar).
- No escribe el config del host: `getConfig` es de sólo lectura y los overrides
  viven en `pluginDataDir/settings.json`.
- No descarga nada más que el avatar (`curl` a `pluginDataDir/avatar.png`).
- No guarda tokens ni credenciales: usa la sesión de `gh` del usuario.
- No abre esquemas que no sean `http(s)` con `xdg-open`.
- No estima el alto de una fila de lista: el pitch real (66 px medidos en la
  captura) vive en `tokens.listPitch()` y las tres vistas con listas lo
  comparten. Es el fix de F7, cerrado en `bugs.md`.

## Features

- Tablero por issues: columnas Open/Closed desde `gh issue list --state all`;
  mover = cerrar/reabrir.
- Tablero por proyecto v2: columnas = opciones del campo Status (o el que diga
  `board_status_field`); mover = `gh project item-edit`.
- Tablero con `columnsFit` y paginación de columnas (‹ 1-3 de 5 ›); cada columna
  tiene scroll propio y pie `+N sin mostrar` cuando las tarjetas no entran.
- Tarjeta: número, tiempo/chip de estancamiento, título a dos líneas, labels
  (máx. 3), assignees y acciones (select de columna + abrir).
- Drag & drop entre columnas (`ui.dragSource`/`ui.dropZone`, `dragType = "card"`,
  payload = id); el select de columna queda como alternativa de teclado.
- Filtros: búsqueda, "mis issues", "sin asignar", label y sólo estancadas; el
  contador `N de M` no se recorta a 880.
- Header con repo actual (abre el selector), chip de fuente, badge de no leídas,
  refresh, ajustes y close condicionado a `shell.show_close_buttons`. Crear issue
  vive en el toolbar del tablero.
- Pie con `N tarjetas · M visibles`, `Actualizado hace X` / `Refrescando…` y el
  estado de `gh` + atajo `g`.
- Repo por defecto elegido por issues abiertas, no por orden de `gh repo list`.
- Overview con perfil, métricas de ancho calculado y heatmap con `heatmapFit`.
- Notificaciones con segmented Todo/No leídas/Leídas, fila con dot/glifo/repo/
  tiempo y marcar una/todas (deshabilitado sin no leídas).
- Actividad: PRs propios y en revisión, issues propios y asignados, runs de
  Actions; un PR que entra por dos búsquedas aparece en ambas pestañas.
- Feed: eventos públicos del viewer y releases de repos con estrella, filtros
  Todo/Personas/Repositorios.
- Repositorios: lista o grilla de dos columnas calculadas, privado/actualizado,
  "Elegir" por fila; language/stats sólo si los datos ya vienen.
- Listas largas paginadas al viewport: el host no recorta un scroll con más filas
  que su `height`, así que se pagina antes de empujar el pie fuera del panel.
- Widget de barra: tarjetas y no leídas, glifo y color por estado de auth.
- Historial configurable: las notificaciones, la actividad y el feed se cortan por
  días (`notification_history_days`, `activity_history_days`,
  `following_history_days`); una fila sin fecha nunca se descarta.
- Refresh y marcado al abrir: `notification_refresh_on_open` relee las
  notificaciones al abrir el panel y `notification_mark_read_on_open` marca la
  notificación leída antes de abrir su enlace.
- Repositorios con lenguaje y estadísticas: `G.repos` pide `primaryLanguage`,
  `stargazerCount` y `forkCount`, y `repositories_show_language` /
  `repositories_show_stats` deciden si los chips se dibujan.
- Panel de ajustes propio: 11 secciones y los 88 ajustes del manifiesto, con
  controles por tipo, `visible_when`, reset por clave y reset total con
  confirmación. Se abre desde el gear del header (y desde el estado vacío), pagina
  al viewport para no montarse sobre el pie y tiene un botón a los ajustes del
  host. Los overrides se guardan en `settings.json` y se publican en `keys.prefs`.
- Hover configurable: `appearance_hover_effect` elige `none`, `background` o
  `border`; `tokens.cardBorder`/`hoverFill` lo aplican a todas las cards sin
  tocar cada vista.
- Feed con alto y spacing propios: `following_card_max_height` y
  `following_event_spacing` deciden la capacidad de la página (alto/rowHeight) y
  el gap del scroll; el pager no se monta sobre el pie.
- Overview con tres layouts: `overview_stats_layout` = `columns4` (default),
  `grid` (2×2, con scroll si no entra) o `compact` (fila baja).
- Links: el allowlist de `open_url` acepta `HTTP://`/`HtTpS://` (compara el
  esquema sin mayúsculas y abre la URL original). Un `onIpc` vacío se ignora sin
  ensuciar el log de errores. El footer usa singular “1 tarjeta” con una card.

## Cómo lo consume otro módulo

`service.luau` es el dueño del estado: todo viaja por `noctalia.state` con las
claves de `lib/keys.luau`.

| Clave | Productor | Consumidor | Forma |
|---|---|---|---|
| `keys.status` | service | panel, widget | `busy, phase, error, auth, at, source, repo, project, owner, columns, cards, unread, login` |
| `keys.board` | service | panel | `source, repo, project, owner, projectId, fieldId, options, total, at, note, empty, error, columns[]` |
| `keys.meta` | service | panel | `viewer, repos, projects, reposError, projectsError` |
| `keys.feed` | service | panel | `notifications, unread, prs, issues, runs, events, releases, calendar, *Error` |
| `keys.request` | panel | service | `{action, ...}` + `nonce` |
| `keys.prefs` | service | panel, widget | overrides de `settings.json` (`clave = valor`), sólo los que difieren del host |
| `keys.screen` | service | panel | `{tab, url, nonce}` |

Para pedir una acción, el panel publica en `keys.request`; el service responde
publicando `keys.board`/`keys.status`/`keys.feed` o `keys.screen`. Otro plugin
puede leer `b3l0w_kanban_status` (`cards`, `unread`, `auth`, `repo`) sin tocar el
service.

## Archivos

| Archivo | Líneas | Qué expone |
|---|---:|---|
| `service.luau` | 176 | ciclo de vida: arma `deps`, crea los 7 módulos (incluye `settings`), carga los overrides, registra el watcher de requests y define `update/onEnable/onConfigChanged/onIpc` (ignora event vacío)/`onSuspend/onResume/onOutputsChanged/onExit` |
| `lib/screen.luau` | 411 | estado `S`/`SNAP`, `send`, `applyPrefs`, `render`, `open/close/key/frameTick/configChanged`; compone cromo + vista, calcula `bodyH`, rutea `settings` y pide el refresco de notificaciones al abrir |
| `lib/views/chrome.luau` | 371 | `build(C)` → `header`, `tabBar`, `toolbar`, `pager`, `footer`, `tabs`, `enabledTabs`; el gear alterna el panel de ajustes y el footer usa singular con 1 card |
| `lib/views/board.luau` | 275 | tablero: columnas paginadas, tarjetas, drag & drop, select de respaldo, labels/assignees/stale |
| `lib/views/following.luau` | 157 | Feed: eventos públicos y releases, paginado; capacidad por `following_card_max_height`/`following_event_spacing` |
| `lib/views/overview.luau` | 215 | perfil, métricas (`columns4`/`grid`/`compact`) y heatmap; colores custom por `prefs` |
| `lib/views/notifications.luau` | 150 | notificaciones con segmented, marcado y paginación; el clic manda `id` y `mark_read` |
| `lib/views/activity.luau` | 145 | PRs, issues y runs de Actions con filtros y paginación |
| `lib/views/repositories.luau` | 131 | repositorios en lista o grilla calculada, paginados; chips de lenguaje/stats gated por los ajustes |
| `lib/views/repo_picker.luau` | 218 | selector de repo, proyecto, fuente y búsqueda |
| `lib/views/create.luau` | 105 | formulario de issue con busy/error visibles |
| `lib/views/state.luau` | 60 | estados de carga/error/auth con acciones; el botón de ajustes abre el panel |
| `lib/views/settings.luau` | 511 | panel de ajustes: 11 secciones, 88 controles, `visible_when`, reset por clave/total y botón al host; pagina al viewport |
| `lib/tokens.luau` | 287 | escala (`space`, `radius`, `font`, `icon`, `card`, `board`, `panel`, `list`) y lectores de `appearance_*`; hover por `appearance_hover_effect`; paletas del heatmap; `listPitch`/`listPerPage` con el pitch medido de fila; `density`/`animations` leen la clave canónica con fallback a la vieja |
| `lib/format.luau` | 82 | `parse_iso`, `days_since`, `display_time`, `ellipsis` |
| `lib/panel_size.luau` | 125 | `width/height`, `chromeH`, `bodyHeight`, `innerWidth`, `columnMin/columnWidth/columnsFit`, altos de tarjeta/columna/repos y `heatmapFit` |
| `lib/selectors.luau` | 239 | filtros de tarjetas y actividad (`scope`/`scopes`), labels, columnas, eventos y `view_stats` |
| `lib/ui.luau` | 193 | `chip`, `dot`, `labelChips`, `emptyState`, `rowCard`, `cardHover`, `scrollList` (gap opcional), `pageBounds`, `pager`, `errorBanner`, `metric` (compact opcional) |
| `panel_compact.luau` | 9 | entry del panel compacto: `screen.open(context, "compact")` |
| `float.luau` | 9 | entry del panel flotante: `screen.open(context, "float")` |
| `widget.luau` | 94 | widget de barra; `onClick`, `onRightClick`; aplica los overrides de `keys.prefs` |
| `plugin.toml` | 863 | manifiesto: 88 ajustes (todos con lector), entries con alto fijo 640/860, traducciones y `plugin_api = 56` |
| `lib/keys.luau` | 22 | ids de entrada y las 7 claves de `noctalia.state` (incluye `prefs`) |
| `lib/cli.luau` | 231 | `json`, `text`, `jsonBin`, `textBin`, `available`, `pump`, `quote` (runAsync + cola de reintento) |
| `lib/github.luau` | 182 | argv de `gh` (`issueList`, `projectFields`, `notifications`, `searchPrs`, `repos` con `primaryLanguage`/`stargazerCount`/`forkCount`, …) y `asList`/`list`; no ejecuta |
| `lib/layout.luau` | 134 | helpers de props (`text`, `celdaProps`, `scrollExtra`, `merge`) |
| `lib/theme.luau` | 166 | roles de color |
| `lib/anim.luau` | 61 | `stagger`, `ease_out` |
| `lib/store.luau` | 52 | `load`, `save`, `copy` (JSON en `pluginDataDir`) |
| `lib/prefs.luau` | 139 | valor efectivo de cada ajuste: `override > getConfig > default`; `set_overrides`, `get/bool/int/string`, `is_overridden`, `animations`/`density` con fallback legacy |
| `lib/settings_schema.luau` | 1021 | esquema generado de los 88 ajustes (sección, tipo, default, opciones, rango, `visible_when`); `get/bySection/validate` |
| `lib/service/state.luau` | 251 | `make({host, gh, store, keys, prefs})` → `S`, `now`, `trace`, `cfg*`, `feedT/metaT`, `publish*` (incluye `publishPrefs`), `saveBoard/saveView`, `finish`, `restore` |
| `lib/service/board.luau` | 416 | `make(deps)` → `refresh`, `move`, `find`; puras `labelList`, `loginList`, `sort_cards`, `issues_board`, `project_board` |
| `lib/service/meta.luau` | 218 | `make(deps)` → `refresh(reload)`, `checkAuth`, `loadProjects`; puras `classify_issue_error`, `pick_default_repo` |
| `lib/service/feeds.luau` | 366 | `make(deps)` → `refreshAll`, `refreshNotifications`; puras `merge_search`, `cutoff` (ISO UTC), `is_recent` y `filter_recent` (historial por días) |
| `lib/service/actions.luau` | 112 | `make(deps)` → `create`, `openUrl` (allowlist case-insensitive), `markRead` |
| `lib/service/settings.luau` | 167 | overrides en `pluginDataDir/settings.json`: `load/set/reset/reset_all/current`; valida con el esquema y publica `keys.prefs` |
| `lib/service/requests.luau` | 113 | `make(deps)` → `handle(req)`: despacho de las 15 acciones (`refresh_notifications`, `set_pref`, `reset_pref`, `reset_all_prefs`; `open` marca leída si `mark_read`) |
| `tests/run.sh` | 232 | compila todo, inlinea los módulos y corre los 13 specs + el check de ajustes; imprime el total |
| `tests/settings_check.sh` | 104 | un check por ajuste del manifiesto (lector literal, concatenación o `PENDIENTE`) y el esquema de 88 vs `plugin.toml` |
| `tests/host_stub.luau` | 114 | host mínimo (`ui`, `panel`, `noctalia`) y helpers `captured`, `renders`, `values`, `fire`, `walk` |
| `tests/panel_size_spec.luau` | 57 | 28 checks de geometría, altos estimados, `columnsFit` y topes |
| `tests/format_spec.luau` | 41 | 12 checks de ISO, relativo/local y elipsis |
| `tests/prefs_spec.luau` | 110 | 26 checks de precedencia override > host > default, copia de overrides, bool/int/string y `is_overridden` |
| `tests/service_settings_spec.luau` | 176 | 38 checks de `settings`: set/reset/reset_all, validación contra esquema (clave/tipo/rango/opciones), load roto y publicación |
| `tests/selectors_spec.luau` | 129 | 30 checks de actividad `scope`/`scopes`, filtros, labels, columnas y `view_stats` |
| `tests/screen_spec.luau` | 618 | 119 checks: raíz, modos, tabs, dashboards, repos/create, teclado, DnD, paginación, F2, F7, wrappers, panel de ajustes, P1–P4 y pluralización |
| `tests/service_board_spec.luau` | 280 | 44 checks de `issues_board`, `project_board` (incluye campo status custom), `sort_cards`, `labelList`, `loginList` |
| `tests/service_meta_spec.luau` | 94 | 13 checks de `pick_default_repo` y `classify_issue_error` |
| `tests/service_feeds_spec.luau` | 291 | 26 checks de `merge_search` con `scopes`, secuencia `feedSeq` y marca de intento de notificaciones |
| `tests/service_requests_spec.luau` | 222 | 20 checks de nonce, `set_repo`, `view`, acción desconocida, `open_url` y `restore` contra el cache |
| `tests/service_state_spec.luau` | 170 | 23 checks de `cfg*`, `publish*`, `finish` y `restore` |
| `tests/service_service_spec.luau` | 239 | 34 checks por `onIpc`: `view`, nonce, las 15 acciones, `set_pref`/`reset_pref`, T1 (`HTTP://`) y T2 (event vacío) |
| `tests/cli_spec.luau` | 155 | 23 checks de la cola de reintento, `quote` y `json`/`text` |
| `tests/service_prelude.luau` | 73 | host de Noctalia observable que el runner inlinea antes de `service.luau` en el spec del service |
| `bugs.md` | 251 | hallazgos de los reviews de fase 1b, fase 2, fase 3, fase 5a, fase 5b1 y fase 5b2 |
| `README.md` | 273 | este archivo |
| `tests.md` | 252 | matriz de las fases, total de checks y verificación visual |
| `translations/es.json` | 555 | textos en español (incluye las 11 secciones de ajustes) |
| `translations/en.json` | 555 | textos en inglés (incluye las 11 secciones de ajustes) |

Los `types/` no se versionan en este worktree; `luau-compile` no typechequea.

## Decisiones

1. **Un módulo por responsabilidad, con `deps` explícitas.** El monolito de 1207
   líneas no se podía testear: cada módulo recibe `host/cli/gh/store/keys/state`
   por parámetro y no toca globals, así que el runner lo carga sin host. Las
   referencias cruzadas (`board` ↔ `meta`, `actions` → `board`/`feeds`) se
   resuelven asignando las seis instancias antes de la primera llamada.
2. **Las claves viven en `lib/keys.luau`.** Estaban repetidas en panel, service y
   widget; cambiar una obligaba a tocar tres archivos y un typo dejaba el panel
   mudo sin error.
3. **La inicialización de arranque está en el top-level de `service.luau`.**
   `onEnable()` sólo corre ante una acción explícita del plugin manager: en un
   arranque normal de Noctalia no se llama. Con todo dentro de `onEnable`, el
   auth se quedaba en `checking` para siempre y el avatar no se descargaba.
4. **El nonce deduplica los pedidos.** El panel publica el mismo request dos
   veces si el usuario hace clic antes de que el service responda; sin nonce, se
   duplicaban los procesos de `gh`.
5. **`onIpc` decodifica con `pcall`.** Un payload roto no debe llegar al host
   como error del service: se ignora y se sigue.
6. **`onSuspend`/`onResume` (API 56).** Durante la suspensión `update()` corta
   antes de lanzar `gh`; al volver se relanza config, meta, tablero y feeds.
7. **`open_url` sólo acepta `http(s)`.** `xdg-open` abre lo que le pasen; una URL
   con `file://` no es un enlace del panel. La validación vive en `actions.luau`.
8. **`pick_default_repo` cuenta las issues abiertas de verdad.** Antes usaba un
   global (`withCount`) y nunca actualizaba el contador, así que elegía el último
   repo con issues y reportaba "0 abiertas".
9. **El tablero se persiste (`board.json`) y se publica al instante.** Sin eso,
   cada reinicio de la shell dejaba el panel vacío hasta que `gh` respondía.
10. **Watchdog de auth y `cli.pump()` en `update()`.** `runAsync` devuelve
    `false` cuando el pool está lleno; sin relanzar, ese callback no llega nunca
    y el estado se queda en el inicial.
11. **`board_repo`/`board_source`/`board_project_number` rigen al reiniciar.** El
    `view.json` guardado por el selector pisa al setting: `onConfigChanged` sólo
    aplica el owner cuando no hay uno guardado y no toca los demás campos.
12. **El modo lo fija el entry (D1).** `screen.open(context, mode)` sólo acepta
    `compact`/`float`; un `mode` nil conserva el anterior. Antes `MODE` era una
    constante que nadie asignaba y el flotante dibujaba con medidas de 880.
13. **Alto fijo por entry (F1).** `plugin.toml` declara 640 (compacto) y 860
    (flotante): el cuerpo se calcula con `panel_size.bodyHeight` (alto − cromo −
    inset del host) y los scrolls llevan `height` numérico. El host no recorta un
    scroll con más filas que su `height`, así que las listas y las columnas se
    paginan al viewport antes de empujar el pie.
14. **La raíz no declara medidas (D2/D3/D4/D17).** La raíz va sin
    `width`/`height`/`fill`/`padding`; no hay `minWidth`/`maxWidth`, ni `width`
    en labels, ni `flexGrow` para repartir textos/cards (sólo en `ui.spacer`).
15. **El núcleo no define globales (D14).** `lib/screen.luau` no publica
    `onOpen/onClose/onKey/onFrameTick`: los entries de 9 líneas los exponen y el
    panel no dibuja hasta `open`, así un panel cerrado no gasta renders.
16. **Actividad consulta `scope` y `scopes` (B4).** Un PR que entró por dos
    búsquedas se lista una vez y aparece en ambas pestañas; el test lo cubre en
    `selectors_spec` y no se puede perder al mover el filtro de archivo.
17. **Una sola fuente de animación (F2/F4).** `lib/prefs.luau` y
    `lib/tokens.luau` leen `animations` (el canónico) y caen a
    `appearance_animations` sólo si el primero no está definido; el núcleo,
    Actividad y el hover usan `prefs.animations()`. `appearance_animations` ya
    no está en el manifiesto: el fallback sirve para las configs viejas.
18. **El historial se corta por texto ISO UTC (F4).** `lib/service/feeds.luau`
    calcula el cutoff con `os.date("!%Y-%m-%dT%H:%M:%SZ", now - días*86400)` y
    lo compara lexicográficamente contra las fechas de GitHub: no hace falta
    parsearlas ni convertirlas a epoch. Una fila **sin** fecha (o con offset, que
    no es comparable) no se descarta: es mejor mostrarla que perderla. Si el
    host no expone `os.date`, no se filtra nada.
19. **El ajuste canónico manda y el viejo queda como fallback (F4).**
    `animations` y `density` son las claves del manifiesto; `appearance_*` se leen
    sólo si el canónico no está, así una config vieja sigue mandando. Los
    5 ajustes sin efecto (`notification_sync_mode`, `layout_mode`,
    `following_user_limit`, `appearance_density`, `appearance_animations`)
    salen del manifiesto y de la i18n: el manifiesto declares 88 ajustes y
    todos tienen lector.
20. **Un ajuste sin lector es un bug (F4).** `tests/settings_check.sh` recorre
    `plugin.toml` y falla si algún `key` no tiene lector literal en el código
    (o es una clave dinámica con su prefijo). Es shell y no Luau porque el CLI
    de Luau de esta máquina no tiene `io`: no puede leer el manifiesto. Los 4
    knobs de diseño se conectaron en 5b2 (`appearance_hover_effect` en
    `tokens`, `following_card_max_height`/`following_event_spacing` en el feed,
    `overview_stats_layout` en el overview): el check queda en 89/89 (88
    settings + esquema), sin `PENDIENTE`.
21. **El alto de fila se mide, no se estima (F7).** El host no expone el alto
    real de un label y el arnés no mide píxeles, así que el pitch de una fila
    se **midió** en la captura (66 px: tarjeta de 58 + gap de 8) y vive en un
    solo lugar, `tokens.listPitch()`; `tokens.listPerPage(alto)` reparte las
    filas. Las tres vistas con listas lo usan: Notificaciones, Actividad y
    Feed. Antes cada una estimaba su alto (63, 68 y 68 px) y en el flotante la
    estimación de Notificaciones metía una fila de más, que se dibujaba sobre
    el pie. Con el pitch medido entran 9 filas y la décima va a la página 2.
22. **El panel de ajustes pagina por fila (5b1).** El host no recorta un scroll
    con más contenido que su `height`, así que la vista arma entradas de sección
    y de ajuste con alto medido, pagina al viewport y mueve el encabezado de
    sección que cae al pie a la página siguiente (no lo pierde). El pager cuenta
    sólo ajustes y la página vive en `S.settingsPage`, no en `S.page` (que es del
    tablero). El reset total pide un segundo clic.
23. **El override no toca el config del host (5a/5b1).** `getConfig` es de sólo
    lectura: `settings.json` guarda sólo las claves que difieren, `prefs` resuelve
    `override > getConfig > default` y el panel manda `set_pref`/`reset_pref` al
    service. El esquema de 88 se genera desde `plugin.toml`; el diálogo del host
    sigue disponible para los defaults.
24. **Los 4 knobs P1–P4 se aplican en tokens/vistas (5b2).** El hover se resuelve
    en `tokens.cardBorder`/`hoverFill` (sin tocar las cards); el feed calcula la
    capacidad con `following_card_max_height / (pad*2 + fuentes + spacing)` y usa
    el spacing en el scroll; el overview elige `columns4` (default), `grid` 2×2
    con scroll o `compact`; T1 compara el esquema de la URL en minúsculas sin
    tocar el resto de la URL.
