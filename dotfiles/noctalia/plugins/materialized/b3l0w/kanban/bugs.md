# Bugs — service modular (back modular)

Fecha: 2026-12-02 · HEAD revisado: `5972596` · Rama: `rework/kanban` · Rango: `925593e..HEAD` (6 commits).
Alcance: `service.luau` + `lib/service/{state,board,meta,feeds,actions,requests}.luau`, contra la
tabla de paridad (`docs/plans/paridad.md`) y los 10 riesgos del encargo. No se modificó código.

| ID | Severidad | Archivo:línea | Qué pasa | Cómo se dispara |
|---|---|---|---|---|
| B1 | ALTO | `lib/service/board.luau:130-136` | Para ubicar la tarjeta en una columna el código lee **siempre** `item.status` / `item.Status` / `content.status`, sin usar `opts.statusField`. La columna se construye con las opciones del campo configurado (`:119-125`) pero la tarjeta se clasifica con otra clave: si el campo no se llama exactamente `Status`, `name` queda `""` y **todas** las tarjetas caen en `No status`. Las líneas 131-133 son un no-op (`item.status` ya se probó en `:130`) y `content.status` no existe en un issue de GitHub (es `content.state`). | Proyecto v2 con campo single-select llamado `Estado` (o `board_status_field = "Estado"`): se ven las columnas correctas con 0 tarjetas y una columna `No status` con el 100% de los items. El `pb.fieldId` sí es el correcto, por eso el spec no lo detecta (ver B7). |
| B2 | ALTO | `lib/service/feeds.luau:45-48` (guard en `service.luau:69`) | El camino de error de `refresh_notifications` publica `notificationsError` y retorna **sin** avanzar `S.lastNotifAt` (sólo se asigna en el éxito, `:72`). `update()` decide con `now - S.lastNotifAt >= notifSeconds` y `lastNotifAt` nace en 0 (`state.luau:27`), así que mientras el fallo persista lanza `gh api notifications` **en cada tick de 5 s**, sin backoff ni tope. Es el único dataset sin marca de intento. | `gh` sin scope `notifications`, token vencido o red caída: un proceso `gh` cada 5 s indefinidamente, compitiendo por el pool de `runAsync` (y alimentando B8). `refreshAll` no lo tapa porque el tick de notificaciones es independiente (`service.luau:68-71`). |
| B3 | MEDIO | `lib/service/state.luau:189-193` | `restore()` publica el `board.json` cacheado sin comprobar que corresponda al `view` restaurado (repo/source/project). Además `saveBoard` sólo escribe si hay columnas (`state.luau:142-146`) y `set_repo`/`set_source` publican un tablero vacío sin guardarlo ni invalidar el archivo (`requests.luau:39-41,47-49`): el cache queda con el repo anterior. | Elegir repo B (el tablero vacío no pisa el cache), reiniciar la shell: el panel y el widget pintan las tarjetas del repo A mientras `status.repo` ya dice B, hasta que `gh` responde. Con `source` cambiado, un tablero de issues se muestra como si fuera de proyecto. |
| B4 | MEDIO | `lib/service/feeds.luau:20-33` (consumidor `panel.luau:1541-1547`) | La clave de dedupe es `kind:repo#number`, sin `scope`. Un PR propio que además tiene review pedida entra por las dos búsquedas (`:89-106`, concurrentes) y **se descarta la segunda aparición**: la fila conserva el `scope` de la búsqueda que terminó primero. Como el panel filtra por `item.scope`, el PR desaparece del filtro "revisión pedida" (o de "creados por mí"), de forma no determinista. | PR abierto por el usuario con review request del mismo usuario: en Actividad › PRs, alternar entre "creados por mí" y "revisión pedida"; una de las dos pestañas no lo muestra, y cuál falla puede cambiar entre refrescos. |
| B5 | MEDIO | `lib/service/feeds.luau:256-268` | `refresh_feeds` incrementa `S.feedSeq` y al final sólo **loguea** si cambió; ningún callback de `refresh_*` recibe ni compara `seq`, así que una respuesta vieja sobrescribe el dataset nuevo. Contradice el comentario del propio archivo y el invariante 3 de `paridad.md` ("`S.feedSeq` descarta respuestas viejas"). El tablero sí lo hace bien (`board.luau:215,224`). | `refresh` desde el panel seguido del tick de feeds (o dos `refreshAll` seguidos): la respuesta lenta del primero llega después y publica `feed.prs/issues/notifications` desactualizados; sólo queda una línea `feed descartado por secuencia` en el log, que es falsa. |
| B6 | MEDIO | `service.luau:91` | `onConfigChanged` asigna `S.view.owner` desde el setting cuando el setting no está vacío, y **pisa** el owner guardado en `view.json`; invierte la precedencia que documenta `restore()` (`state.luau:185-187`: lo guardado pisa al setting). Tampoco llama a `saveView`, así que el valor vuelve a cambiar en el próximo arranque. Sólo re-aplica `owner`: cambios de `board_repo`, `board_source` o `board_project_number` no tienen efecto hasta reiniciar la shell, aunque el resto de la config sí se lee en vivo. | Elegir un proyecto de otra organización desde el selector (fija `view.owner`), suspender y reanudar la sesión: `onResume` → `onConfigChanged` restaura el owner del setting y el tablero se refresca contra el owner equivocado (`no_project`/proyecto ajeno), sin aviso. |
| B7 | BAJO | `tests/service_requests_spec.luau:76-134` · `tests/service_board_spec.luau:116-126` | Cobertura nominal, no real. El spec de requests ejerce 5 de las 11 acciones (`refresh`, `set_repo`, `view`, desconocida, `open`); `discover`, `set_source`, `set_project`, `move`, `create`, `mark_read` y `mark_all_read` no tienen ningún check. `check("payload que no es tabla se ignora", pcall(...))` sólo prueba que no lanza (tautológico respecto de su etiqueta). En board, el check de `board_status_field` verifica únicamente `fieldId`, nunca dónde caen las tarjetas: es exactamente lo que deja pasar B1. Tampoco hay caso de campo Status sin `options`. | Leer los specs: un refactor que rompa `set_project` (p. ej. dejar de fijar `source = "project"`) pasa los 87 checks en verde. |
| B8 | MEDIO | `lib/cli.luau:42-62` (víctima `lib/service/board.luau:192`) | `pump()` descarta la orden tras `MAX_ATTEMPTS = 20` con un `log` y **sin invocar el callback**. El llamador ya marcó `S.busy = true` antes de lanzar (`board.luau:192`) y sólo lo limpia en `finish()`, que corre dentro de ese callback: si la orden se descarta, `busy` queda en `true` y `update()` retorna en `service.luau:61` para siempre (no reintenta tablero ni feeds; el pump corre antes del `return`, pero ya no hay nada encolado). | Pool de `runAsync` rechazando de forma sostenida (~100 s, típico de un arranque de shell cargado con las ~10 órdenes del service): el tablero queda en el estado anterior/`no_repo` con el spinner y sólo se recupera reiniciando el plugin. |

## Verificado sano

- **Watchdog de auth acotado (riesgo 3).** `service.luau:57` exige `authTries < 20` y `meta.luau:109-110` incrementa el contador y mueve `authAt` antes de lanzar `gh`: 20 intentos, uno cada 5 s, y para. No martilla para siempre; el martilleo real está en B2 (notificaciones), no en auth.
- **`onIpc` y `screen` (riesgo 4).** El decode va en `pcall` y un payload no-tabla termina en `{}` (`service.luau:99-111`). El panel consume `keys.screen` leyendo sólo `tab`/`url` (`panel.luau:2306-2318`): el formato del nonce (`requests.luau:73`, `actions.luau:55`) no le importa a nadie, así que no hay desajuste de formato ni doble navegación. El doble despacho watcher+IPC queda cubierto por `S.lastNonce` para pedidos con nonce (el caso sin nonce no lo produce el panel: `panel.luau:355-358` siempre lo agrega).
- **`project_board` no crashea (riesgo 6).** `gh.list(nil, "items")` y `asList` normalizan a `{}` (`github.luau:164-178`); sin campo con opciones devuelve `columns = {}`, todos los items en `No status` y `fieldId = ""`, y mover falla con error visible (`board.luau:353-357`), no con excepción. Tarjetas sin `fieldValues` no rompen porque el código nunca lee `fieldValues`.
- **`issues_board` filtra bien (riesgo 7).** `labels` no-tabla y `assignees` nil caen en `asList`/`labelList`/`loginList`; `state` ausente se normaliza a `open`; `gh issue list` no devuelve PRs, así que la ausencia de filtro por `pull_request` no ensucia el tablero. `pick_default_repo` (riesgo 8) está sano: `gh.repos` sí pide `issues` (`github.luau:68`), el empate conserva el primero, `repos = []` devuelve `("", "sin issues habilitadas")` y un repo con 0 abiertas nunca gana por `count > openCount`.
- **Arnés al día.** `bash tests/run.sh` corrido sobre el HEAD final: **197 ok, 0 fallidos**, 8 specs. La cobertura de B7 la cerró el tester; ver `tests.md`.

## Fixes (fase 1b)

| ID | Commit | Qué se hizo |
|---|---|---|
| B1 | `d0ea770` | `project_board` arma la clave camelCase del `status_field` resuelto (`Estado` → `estado`) y la lee del item; los fallbacks (`status`/`Status`/`content.state`) quedan para cuando la clave falta. Test: tarjeta con `estado = "In progress"` cae en esa columna y `No status` queda vacía. |
| B2 | `8836233` | `refresh_notifications` asigna `S.lastNotifAt` al empezar: un error persistente reintenta cada `notification_refresh_interval_seconds`, no cada tick de 5 s. |
| B3 | `2fdfb41` | `restore()` sólo publica `board.json` si coincide con el view (source, repo en issues, project+owner en project); si no, deja `S.board` vacío. |
| B4 | `36bef49` | `merge_search` guarda la fila en `seen` y acumula `scopes` en vez de descartar la segunda búsqueda; `panel.luau:1547` acepta `item.scopes[wanted]`. |
| B5 | `8836233` | `refresh_*` reciben `seq` y cada callback corta si `seq ~= S.feedSeq`; se borró el `log` final de `refresh_feeds`, que era falso. |
| B6 | `6beea20` | `onConfigChanged` sólo aplica `board_project_owner` si `S.view.owner == ""`: el view guardado pisa al setting. |
| B8 | `6ba987c` | `pump` llama `item.cb(nil, ...)` al descartar por `MAX_ATTEMPTS` y `launch` avisa cuando la cola está llena; los wrappers de `cli` propagan ese `err` al llamador. |
| B7 | `03e7310` | Tester: 197 checks, las 11 acciones IPC, los bordes de board/feeds/state/cli y el service completo por `onIpc`; matriz en `tests.md`. |

## Pendientes BAJOS (no bloquean la fase)

- T1: el allowlist de `open_url` es case-sensitive (`HTTP://` se rechaza). Falla del lado
  seguro; se corrige si el rework de UI toca `actions.luau`.
- T2: un `onIpc` con event vacío termina en `notifyError("acción desconocida: ")`.
  Ruido, sin crash; se corrige junto con el manejo de errores de la Fase 2/3.

## Fase 2 (front modular)

Fecha: 2026-12-02 · HEAD revisado: `8f3becd` · Rama: `rework/kanban` · Rango:
`d0d257a..HEAD` (4 commits). Alcance: `lib/screen.luau`, `lib/views/*`,
`lib/{tokens,format,panel_size,selectors,ui}.luau`, wrappers y specs del front,
contra D1-D4/D14, paridad con `panel.luau` y `docs/plans/paridad.md`. No se
modificó código.

| ID | Severidad | Archivo:línea | Qué pasa | Cómo se dispara |
|---|---|---|---|---|
| F1 | ALTO | `lib/ui.luau:93-104` · `lib/screen.luau:179-180` | `scrollList` (notificaciones, actividad, following y repositorios) arma el `ui.scroll` con `flexGrow = 1` y sin `height`. El monolito podía hacerlo porque la raíz declaraba `height = panelHeight()` (640/860); la Fase 2 quitó el alto de la raíz (D2) y el manifest usa `height = "content"`. En un padre de alto automático el scroll crece con su contenido: no scrollea y el panel se recorta en `max_height`. El propio `lib/layout.luau:116-137` documenta que en panel "content" el scroll debe llevar SÓLO `height`; el tablero sí lo hace (`lib/views/board.luau:140-145`), los dashboards no. | Abrir Notificaciones/Actividad/Following/Repositorios con más filas que el viewport (p. ej. 30 notificaciones en el compacto): las filas de abajo no se alcanzan con la rueda y el borde del panel las corta. No lo detecta el host stub porque no hay layout real; confirmar en la captura de Fase 3. |
| F2 | MEDIO | `lib/views/activity.luau:79` · `lib/ui.luau:85` vs `lib/screen.luau:214,257` | Quedaron dos ajustes de animación desconectados: el núcleo y el cromo usan `prefs.animations()` (setting `animations`), pero la sub-pestaña de Actividad y el hover usan `tokens.animations()` (`appearance_animations`). El monolito usaba `prefs.animations()` en todos lados. Con `animations = false`, pulsar una sub-pestaña de Actividad deja `S.anim.t = 0` y `frameTick` retorna sin avanzarlo (`screen.luau:257`): las filas quedan al 85% de opacidad de forma permanente. Además el hover sigue re-renderizando aunque el usuario haya apagado `animations`. | Ajustes › `animations = false`; abrir Actividad y tocar "Issues"/"Actions": las filas se ven translúcidas y no se recuperan hasta cerrar/reabrir el panel o cambiar de tab principal. `appearance_animations` y `animations` se comportan como dos interruptores a medias. |
| F3 | BAJO | `README.md:6` | Dice "más seis dashboards (overview, notificaciones, actividad, following, repositorios)": hay **cinco** dashboards y el tablero; en total seis tabs, no siete. | Leer la introducción del README contra `TABS` en `lib/views/chrome.luau:7-14`. |
| F4 | BAJO | `README.md:103,112` · `tests.md:33` | Drift documental: (a) `selectors_spec` no contiene "los 21 checks del panel migrados": 3 de esos 21 (traza y los dos de reset de label) viven en `screen_spec`; sus 30 checks son 18 migrados + 12 nuevos; la cobertura total está, la atribución no. (b) La fila de `bugs.md` dice 36 líneas; el archivo tiene 44 desde antes de esta fase (no cambió en el rango). | Comparar `git show d0d257a:kanban/tests/panel_spec.luau` (21 checks) con `tests/selectors_spec.luau` y `tests/screen_spec.luau:83-96`; `wc -l kanban/bugs.md`. |
| F5 | BAJO | `tests/screen_spec.luau:44-103` | Los 27 checks cubren las 6 tabs y el tablero, pero no renderizan las pantallas `screen == "repos"` ni `screen == "create"` (`lib/views/repo_picker.luau` 177 líneas y `lib/views/create.luau` 89 sin ningún check de render), ni ejercitan `screen.key`/`onKey`. Tampoco verifican que los wrappers publiquen las 5 globales: sólo se afirma la ausencia de `render`/`onFrameTick` en el núcleo. Un typo en `panel_compact.luau`/`float.luau` (p. ej. perder `onKey`) pasa los 270. | Abrir el panel y pulsar el botón de repo o "+": ningún spec abre esas vistas; buscar `screen == "repos"` en `tests/` no devuelve checks. |
| F6 | BAJO | `tests/selectors_spec.luau:55,123` | Checks flojos: la línea 55 repite la llamada de la 54 con una aserción más débil (`> 0`) y no puede fallar si la 54 pasa. En la 123, `string.find(view_stats(...), "|", 1, true) == nil` es tautológico: `view_stats` nunca concatena `"|"`; sólo la segunda mitad (empieza con `notif=`) prueba algo. | Leer los checks; el `|` se agrega recién en `screen.luau:162`, fuera de `view_stats`. |

## Verificado sano (fase 2)

- **D1/D2/D3/D4/D14.** `open` sólo acepta `compact`/`float` y un `mode` nil conserva el anterior (`open(nil,"float")` cambia a 1300; el `nil` posterior lo conserva); la raíz es un `column` con `padding = 6`, `gap = 4` y sin `width`/`height`/`fill`; no hay `minWidth`/`maxWidth` ni `width`/`flexGrow` en ningún `ui.label`; `lib/screen.luau` no publica `onOpen/onClose/onKey/onFrameTick` y los dos wrappers de 9 líneas sí (además ahora `onKey` llega al host, cosa que los wrappers viejos no hacían).
- **Paridad de textos, acciones y estado.** Las 6 tabs conservan id, orden, glifo y setting; los 10 `action = "..."` son idénticos al monolito; todas las claves `T(...)` del viejo panel siguen presentes (las que no están en `screen`/`views` viven en `selectors`, `ui`, `format` o en el mapa `NOTE`), con los mismos placeholders (`board.stale {count}`, `panel.visible {shown,total}`, etc.) y traducción en `es.json`. Las claves de `S` son las mismas salvo `itemsCache`/`cacheStamp`, que sólo cacheaban `all_labels`.
- **Contratos de views.** Las 10 vistas reciben `C` y devuelven `{ render }`; ninguna hace `require`, ninguna lee una `S` global (todas desestructuran `C.S`) y ninguna toca `noctalia.state`. `lib/screen.luau` compone cromo + cuerpo y no importa módulos del service.
- **Los 270 checks corren y pasan.** `bash tests/run.sh` → `TOTAL: 270 ok, 0 fallidos`, exit 0. `selectors_spec` sí cubre B4 con casos reales (`scope`/`scopes`, una fila sin duplicar) y `screen_spec` prueba contra host stub la raíz, los dos anchos (426/636), el reset de label y el gating de watchers con el panel cerrado.
- **Sin cambios colaterales.** `plugin.toml` y `service.luau` no aparecen en `d0d257a..HEAD`; `b3l0w plugins build --check --registry="$PWD"` no deja diff; los conteos de líneas del README coinciden con los archivos (screen 300, chrome 231, board 168, ui 146, entries 9, etc.).

## Fase 3 (UI)

Fecha: 2026-12-04 · HEAD revisado: `8e9d934` · Rama: `rework/kanban` · Rango:
`8f3becd..HEAD` (4 commits) + el commit de docs de esta fase. Alcance: el
rediseño del shell y del tablero (`lib/screen.luau`, `lib/views/*`,
`lib/panel_size.luau`, `lib/ui.luau`, `lib/prefs.luau`), `plugin.toml` y los
specs del front. No se modificó código de producción en esta fase.

### Cierre F1-F6 (heredados de la fase 2)

| ID | Sev. original | Commit | Qué se hizo | Check |
|---|---|---|---|---|
| F1 | ALTO | `30dbf54` · `6bdb20c` · `3154168` | Alto fijo por entry: `plugin.toml` pasa de `height = "content"` + `max_height` a `height = 640` (compacto) y `860` (flotante). `scrollList` recibe un `height` numérico y `pageBounds`/`pager` paginan las listas al viewport antes de empujar el pie. | `screen_spec`: `F1: 30 notificaciones se paginan` y `F1: la columna corta por alto y avisa`; `panel_size_spec`: 28 checks de geometría (`bodyHeight`, `columnsFit`, viewport de repos). |
| F2 | MEDIO | `30dbf54` | Una sola fuente de animación: `prefs.animations()` lee `appearance_animations` y cae a `animations` sólo si el primero no está definido; el hover de `lib/ui.luau` deja de usar `tokens.animations()`. | `screen_spec`: `F2: appearance_animations manda`, `F2: cae al ajuste viejo animations`, `F2: appearance_animations=true gana`, `F2: con animations=false la fila no queda translúcida`. |
| F3 | BAJO | este commit (`docs(kanban): cierre de la fase 3 y capturas`) | El README dice "cinco dashboards (overview, notificaciones, actividad, feed, repositorios)" y aclara que son seis tabs (tablero + cinco dashboards), contra `TABS` en `lib/views/chrome.luau:7-14`. | Conteo manual contra `TABS`; `bugs.md` §Fase 2 → F3 y `tests.md` §Matriz de la fase 3. |
| F4 | BAJO | este commit (`docs(kanban): cierre de la fase 3 y capturas`) | Drift documental cerrado: `tests.md` pasa de 270 a 308 con la matriz de la fase 3; la tabla de archivos del README se recalcula con `wc -l` (incluye la fila que faltaba de `tests/service_prelude.luau`); la atribución de los 30 checks de `selectors_spec` es 18 migrados + 12 nuevos. | `wc -l` contra la tabla del README; `bash tests/run.sh` → `TOTAL: 308 ok, 0 fallidos`. |
| F5 | BAJO | `8e9d934` | `screen_spec` renderiza `screen == "repos"` (el botón de repo abre el picker, búsqueda y fuentes, estado vacío, volver al tablero) y `screen == "create"` (el toolbar abre el formulario, submit deshabilitado sin título y habilitado con título, y publica la acción); ejercita el teclado (Right/Left) y verifica las 5 globales de los wrappers (`onOpen`, `onClose`, `onConfigChanged`, `onFrameTick`, `onKey`). | `screen_spec`: `repos: el botón de repo abre el picker`, `create: publica la acción`, `teclado: Right cambia de tab`, `wrappers: onKey llega al núcleo` (62 checks en total). |
| F6 | BAJO | `8e9d934` | Se borra el check flojo de `selectors_spec` (repetía la línea anterior con `> 0`) y el tautológico del `\|`; la cobertura de `view_stats` se parte en dos checks con contenido real. | `selectors_spec`: `view_stats empieza con notif=` y `view_stats cuenta prs e issues` (30 checks). |

### Hallazgo de la captura de cierre (F7) — CORREGIDO

| ID | Severidad | Archivo:línea | Qué pasa | Cómo se dispara |
|---|---|---|---|---|
| F7 | MEDIO | `lib/views/notifications.luau:29-30` (y `:136-137`) | El alto de fila **estimado** (`rowH = pad*2 + font.label*2 + font.small + space.sm` = 63 px) es menor que el pitch **real** que dibuja el host (66 px: tarjeta de 58 px + 8 de separación). `perPage` se calcula con la estimación, así que en el flotante entra una fila de más: 10 filas × 66 px = 660 px contra un `scrollH` de 640 px. Como el host no recorta el `ui.scroll`, la décima fila se dibuja **encima del pie** y el borde inferior de la tarjeta corta la línea del pie (`N tarjetas · M visibles`, `Actualizado hace X`). En el compacto no pasa: `perPage` da 6 y 6 × 66 = 396 px < 420 px de viewport. | Captura: `/tmp/kanban-f3-notifications.png` (flotante, 1920×1080 lógico, 25 no leídas). La décima notificación (`uny: portfolio del D12 solo con PDF`) se solapa con el pie: su borde inferior queda en la misma fila de píxeles (871-873) que el texto del pie. El arnés no lo ve: `tests/host_stub.luau` no mide píxeles ni el alto real de una fila. El mismo cálculo en `lib/views/activity.luau:113-114` y `lib/views/following.luau:121-122` usa estimadores holgados (68 px) y no desbordan. |

**Cerrado** con un pitch **medido** y compartido:

| ID | Commit | Qué se hizo | Check |
|---|---|---|---|
| F7 | este commit (`fix(kanban): mide el pitch de fila y pagina notificaciones (F7)`) | `lib/tokens.luau` gana `M.list = { CARD_H = 58, PAD = 10, REPO_CARD_H = 114 }` y dos funciones: `listPitch()` (el pitch real = tarjeta + gap del scroll) y `listPerPage(alto)` (`floor(alto / pitch)`). Las tres vistas con listas (Notificaciones, Actividad, Feed) usan `tokens.listPerPage(...)` y borran su estimador propio: Notificaciones deja de estimar 63 px y pasa a 66. Repositorios conserva su geometría (tarjeta de repo, otra forma) pero su 114 sale de `tokens.list.REPO_CARD_H` en vez de un literal. | `screen_spec`: `F7: el pitch medido de la fila son 66 px`, `F7: el flotante renderiza 9 de 10 filas`, `F7: la fila 10 no está en la página 1`, `F7: el pager ofrece la página 2`, `F7: la página 2 trae la fila 10`, `F7: el compacto sigue con 6 filas`, `F7: el compacto también pagina` (69 checks en total). Capturas: `/tmp/kanban-f3-notif-fix.png` (flotante, 9 filas, pager `1-9 of 25`), `/tmp/kanban-f3-notif-compact-fix.png` (compacto, 6 filas). |

El pitch se **midió** en la captura, no se estimo: los bordes superiores de las
tarjetas en `/tmp/kanban-f3-notifications.png` están en y = 225, 290, 356, 422,
489, 555, 621, 687, 752, 818 → deltas de 65-67 px (media 65.9). La tarjeta mide
51-53 px de relleno + borde y el gap es `tokens.spacing()` (8 px por default).

Lo que cambia y lo que no:

- **Notificaciones en el flotante**: `perPage` pasa de 10 a 9. La fila 10 va a
  la página 2 y el pager dice `1-9 of 25`. El pie se lee completo.
- **Notificaciones en el compacto**: 6 filas antes y 6 después (420 px de
  viewport / 66 = 6). Sin cambio.
- **Actividad y Feed**: 9 filas antes y 9 después en el flotante (640 / 68 = 9 y
  640 / 66 = 9), 6 y 6 en el compacto. El estimador era holgado pero daba el
  mismo número: se reemplaza igual por el pitch medido para que no se repita
  F7 con otro estimador.
- **Repositorios**: sin cambios (5 filas por página en el flotante). Su tarjeta
  es otra geometría (~105 px medidos, 114 estimados) y no comparte pitch con la
  fila de lista.

Lo que queda: el pitch está medido a **densidad cozy** (padding 10) con
`card_spacing` 8. `listPitch()` ajusta por el padding (2 px por lado) y por
`tokens.spacing()`, así que sigue si el usuario cambia la densidad o el
espaciado; si el host cambia la métrica de la fuente, hay que volver a medirlo.

## Fase 4 (settings de datos y limpieza)

Fecha: 2026-12-05 · Rama: `rework/kanban` · HEAD `3d1b920`.
Alcance: settings de datos (historial, refresh/marcar al abrir, lenguaje y
stats de repos) + limpieza de los ajustes sin efecto. Sin cambios de diseño.

### Ajustes cerrados (los 9 de `paridad.md` + los 5 duplicados)

| ID | Ajuste | Qué pasaba | Cómo se cerró |
|---|---|---|---|
| D1 | `notification_history_days` | declarado, sin lector: las notificaciones viejas nunca se iban | `lib/service/feeds.luau` corta el dataset por fecha (cutoff ISO UTC) |
| D2 | `activity_history_days` | declarado, sin lector: PRs/issues de cualquier fecha | idem, sobre las cuatro búsquedas de actividad |
| D3 | `following_history_days` | declarado, sin lector: el feed traía eventos de cualquier fecha | idem, sobre eventos (`created_at`) y releases (`publishedAt`) |
| D4 | `notification_refresh_on_open` | declarado, sin lector: abrir el panel no releía las notificaciones | acción nueva `refresh_notifications`; `lib/screen.luau` la pide al abrir |
| D5 | `notification_mark_read_on_open` | declarado, sin lector: abrir una notificación no la marcaba leída | la vista manda `mark_read` + `id`; `requests.luau` marca antes de abrir |
| D6 | `repositories_show_language` | declarado, sin lector: el chip de lenguaje se dibujaba siempre (y sin dato) | la vista gatea el chip por el ajuste y por la presencia del dato |
| D7 | `repositories_show_stats` | ídem para stars/forks | ídem |
| D8 | `notification_sync_mode` | selector sin efecto: el code siempre refrescaba aparte | borrado del manifiesto y de la i18n; sus dependientes quedan visibles con `show_notifications` |
| D9 | `layout_mode` | knob confuso: sólo alteraba `layout.row` y la raíz ya no lo usaba | borrado; `lib/layout.luau` pierde `mode`/`is_auto`/`row` y el scroll toma su ancho directo |
| D10 | `following_user_limit` | declarado, sin lector: el feed es del viewer, no de los seguidos | borrado; queda `following_events_per_user` |
| D11 | `appearance_density` | duplicado de `density` (y `standard` ≠ `cozy`) | borrado; `density` manda y la clave vieja queda como fallback |
| D12 | `appearance_animations` | duplicado de `animations` | borrado; `animations` manda y la clave vieja queda como fallback |

### Pendientes (fuera del alcance de la fase 4)

| ID | Severidad | Ajuste | Qué pasa | Por qué no se cierra acá |
|---|---|---|---|---|
| P1 | BAJO | `following_card_max_height` | declarado, sin lector | knob de diseño: conectarlo cambia el alto de las tarjetas del feed |
| P2 | BAJO | `following_event_spacing` | declarado, sin lector | knob de diseño: cambia el spacing entre eventos |
| P3 | BAJO | `appearance_hover_effect` | declarado, sin lector | knob de diseño: cambia el efecto de hover de las cards |
| P4 | BAJO | `overview_stats_layout` | declarado, sin lector | knob de diseño: cambia el layout de las métricas del overview |

Los cuatro quedan listados como `PENDIENTE` por `tests/settings_check.sh`, que
falla si aparece un ajuste muerto nuevo. Conectarlos exige tocar el render, así
que van a la Fase 5 con el panel de ajustes.

### Verificado sano (fase 4)

- **El manifiesto carga sin warnings.** El plugin se materializó en la sesión
  aislada (`wayland-1`) y el log no muestra ajustes desconocidos ni errores de
  manifiesto; el panel abre con header, tabs, toolbar, banner de auth y pie.
- **La i18n quedó consistente.** `check_i18n.py` → `i18n OK: 324 claves, en/es
  en paridad`. De paso se fue el `FAIL` previo por las claves planas
  `settings.layout_mode.*` (dotted keys), que quedaron sin lector con el ajuste.
- **El arnés sigue verde.** `bash tests/run.sh` → `TOTAL: 441 ok, 0 fallidos`,
  exit 0. Los 126 checks nuevos cubren el historial, la acción nueva, el
  `mark_read` y los chips de repos; el check de ajustes muertos suma 84.

## Fase 5a — overrides de ajustes

- **`getConfig` es de sólo lectura.** Los cambios del usuario se guardan en
  `pluginDataDir/settings.json`; `lib/prefs.luau` resuelve
  `override > getConfig > default`, y el service publica los overrides en
  `keys.prefs`. El panel los aplica en su propia copia antes de renderizar.
- **El esquema no se escribe a mano.** `lib/settings_schema.luau` sale de
  `plugin.toml` con `tools/gen_settings_schema.py`; `tests/settings_check.sh`
  corre `--check` y falla si las 88 claves se desincronizan. Las 4 knobs de
  diseño (P1–P4) siguen `PENDIENTE` hasta la 5b.
- **Acciones nuevas:** `set_pref`, `reset_pref`, `reset_all_prefs`; validan
  clave/tipo/rango/opciones antes de escribir y no guardan un valor igual al
  host. `service_service_spec` lo verifica por `onIpc`.
- **Incidente:** MiniMax cortó a las 73 llamadas (HTTP 429); el parcial se
  rescató de `stash@{0}`, se arreglaron dos stubs del arnés (captura de
  `publishPrefs` y orden de `prefs` en el bundle) y se cerró localmente.
- **El arnés quedó verde.** `bash tests/run.sh` → **TOTAL: 508 ok, 0 fallidos**,
  exit 0; el check de ajustes quedó en 85 (84 lectores + esquema) y los 4
  pendientes de diseño no bloquean.

## Fase 5b1 — panel de ajustes

- **El panel visual existe.** Se abre desde el gear y desde el estado vacío;
  recorre 11 secciones, 88 ajustes (83 visibles con los `visible_when` actuales),
  controles por tipo, reset por clave y reset total con confirmación, botón al
  host y back al tablero. Los overrides siguen yendo al service; el panel no
  escribe `getConfig`.
- **Pagina al viewport.** El host no recorta un scroll con más filas que su
  alto: la vista arma entradas con alto medido, pagina y el encabezado de
  sección que cae al pie pasa a la página siguiente. Bug encontrado en la
  verificación visual: el encabezado se descartaba y el flotante mostraba 10 de
  11 secciones; corregido en `773b71a` y cubierto por el test.
- **El pager vive fuera del scroll** y cuenta sólo ajustes (no encabezados); la
  página está en `S.settingsPage`. El reset total no manda nada en el primer
  click.
- **El arnés quedó verde.** `bash tests/run.sh` → **TOTAL: 536 ok, 0 fallidos**,
  exit 0. `settings_check` sigue en 85 (los 4 P1–P4 son 5b2). Captura:
  `/tmp/kanban-5b-settings-compact.png` (wayland-1), sin solapamiento al pie.

## Fase 5b2 — knobs P1–P4 y bajos

- **P3 hover:** `tokens.cardBorder`/`hoverFill` leen `appearance_hover_effect`:
  `none` no cambia nada, `background` sube el fill, `border` pinta el borde. Las
  cards no se tocaron una por una.
- **P1/P2 feed:** la capacidad de la página sale de
  `following_card_max_height / (pad*2 + fuentes + spacing)` (mínimo 3) y
  `following_event_spacing` se usa como gap del scroll. El pager no se monta
  sobre el pie; antes el feed usaba el pitch 66 fijo.
- **P4 overview:** `columns4` (default) queda igual; `grid` arma 2×2 con scroll
  si no entra; `compact` usa una fila más baja. El default no cambió.
- **T1:** `open_url` compara el esquema en minúsculas y abre `HTTP://`/`HtTpS://`
  sin tocar el resto de la URL. **T2:** `onIpc("", "")` se ignora y no llama
  `notifyError`. **Pluralización:** el footer usa “1 tarjeta” con una card.
- **El check de ajustes quedó sin PENDIENTE:** 89/89 (88 settings + esquema).
- **El arnés quedó verde.** `bash tests/run.sh` → **TOTAL: 554 ok, 0 fallidos**,
  exit 0.

### Verificado sano (fase 3)

- **El tablero (compacto y flotante) no recorta.** Columnas con su scroll
  propio, `columnsFit` respetado, chip de estancamiento, select de columna como
  alternativa de teclado y pie con `N tarjetas · M visibles`, `Actualizado hace
  X`, estado de `gh` y el atajo `g`. Capturas `/tmp/kanban-f3-panel.png` y
  `/tmp/kanban-f3-float.png`.
- **Drag & drop presente.** `ui.dragSource` (`lib/views/board.luau:69-71`,
  `dragType = "card"`) y `ui.dropZone` (`lib/views/board.luau:201`); el select de
  columna queda como respaldo de teclado.
- **Los cinco dashboards renderizan y su pie se lee.** Overview (perfil,
  métricas y heatmap), Notificaciones (segmented + marcado + pager), Actividad
  (PRs/issues/runs con filtros), Feed (personas/repositorios) y Repositorios
  (lista con "Elegir" por fila). Ninguno recorta: F7 está cerrado.
- **El `view` por IPC cambia de tab.** `noctalia msg plugin b3l0w/kanban:start
  all onIpc '{"action":"view","tab":"notifications"}'` → el service publica
  `keys.screen` y el panel cambia de vista. (El payload va como **argumento**;
  por stdin el service recibe un evento vacío y responde `acción desconocida`.)
- **El arnés sigue verde.** `bash tests/run.sh` → `TOTAL: 315 ok, 0 fallidos`,
  exit 0 (11 specs). El rediseño no tocó los specs del service: siguen 176
  checks con los mismos nombres.
