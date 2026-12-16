# Tests — b3l0w/kanban

## Cómo se corre

```bash
cd kanban && bash tests/run.sh
```

El runner compila todos los `.luau` (sin `tests/`), inlinea los módulos y corre
los 13 specs de Luau más el check de ajustes (shell). Imprime el detalle
de cada check y una línea final `TOTAL: <ok> ok, <fallidos> fallidos`; sale con
1 si alguno falla.

El `luau` de esta máquina no resuelve `require`: el runner arma un bundle por
spec. Los módulos del front entran como `local mod_<nombre> = (function() ...
end)()` y cada `require("./x.luau")` se reescribe al alias ya inlineado
(`mod_x`), así el orden de dependencia queda explícito. Los specs del service
conservan su inliner (`inline_modulo`), que además embebe `lib/github.luau`
como `gh_mod`.

Para `service_service_spec.luau` el runner inlinea los doce módulos (incluye
`prefs`, `settings_schema` y `service/settings`) y `service.luau` (con sus
`require` reemplazados por los locales ya inlineados) después de
`tests/service_prelude.luau`, un host de Noctalia observable. Así el spec entra
por `onIpc`, el punto real de IPC, y no por una copia de la lógica.
El reloj del spec de `state` se stubea con un `local os` que el módulo resuelve
léxicamente (`os` es readonly en Luau); no se usa `os.time` real.

## Matriz de la fase 5a (overrides de ajustes)

La fase 5a dejó el backend del panel de ajustes: `getConfig` es de sólo lectura,
así que los cambios del usuario viven en `pluginDataDir/settings.json`; `prefs`
resuelve `override > getConfig > default`; `settings` valida contra el esquema
generado de los 88 ajustes y publica `keys.prefs`. El panel visual es la 5b.

| Spec | Módulo / superficie | Checks | Qué cubre en la fase 5a |
|---|---|---:|---|
| `tests/prefs_spec.luau` | `lib/prefs.luau` | 26 | precedencia override > host > default, `set_overrides` copia, `bool`/`int`/`string`, `is_overridden` y `overrides()` |
| `tests/service_settings_spec.luau` | `lib/service/settings.luau` + esquema | 38 | `set`/`reset`/`reset_all`, rechazo de clave/tipo/rango/opción, no guardar un valor igual al host, load de JSON roto, publicación de `keys.prefs` y 88 claves / 11 secciones |
| `tests/service_service_spec.luau` | `service.luau` por `onIpc` | 34 | además de las acciones: `set_pref` publica el override y `reset_pref` lo quita |
| `tests/settings_check.sh` | `plugin.toml` vs `kanban/**.luau` | 85 | 84 lectores + el esquema generado contra el manifiesto (`tools/gen_settings_schema.py --check`) |

**Total actual: 508 checks** (441 de las fases 1-4 + 26 de `prefs` + 38 de
`settings` + 2 de integración en `service` + 1 del esquema). Estado real:
`TOTAL: 508 ok, 0 fallidos`, exit 0.

## Matriz de la fase 5b1 (panel de ajustes)

El panel visual abre desde el gear (y desde el estado vacío), recorre las 11
secciones y los 88 ajustes del esquema, pagina al viewport y manda
`set_pref`/`reset_pref`/`reset_all_prefs`. Los 4 knobs P1–P4 siguen `PENDIENTE`
hasta 5b2.

| Spec | Módulo / superficie | Checks | Qué cubre en la fase 5b1 |
|---|---|---:|---|
| `tests/screen_spec.luau` | `lib/screen.luau` + `lib/views/settings.luau` | 105 | gear/back, 11 secciones y 83 ajustes visibles en el recorrido, `visible_when`, bool/select/int/string/lista, reset por clave y total con confirmación, host, paginación del compacto y del flotante |

**Total actual: 536 checks** (508 + 28 del panel). Estado real:
`TOTAL: 536 ok, 0 fallidos`, exit 0. Captura del panel compacto en
`/tmp/kanban-5b-settings-compact.png` (wayland-1): pie libre, sin solapamiento;
la página 1 trae General + el comienzo de Paneles.

## Matriz de la fase 5b2 (knobs y bajos)

La 5b2 conectó los 4 knobs que seguían `PENDIENTE` y cerró T1/T2/pluralización:

| Superficie | Checks | Qué cubre |
|---|---:|---|
| `screen_spec` P3 | 6 | `appearance_hover_effect` = none/background/border en `tokens.cardBorder`/`hoverFill` |
| `screen_spec` P1/P2 | 4 | `following_card_max_height` 140/500 cambia la capacidad de la página; `following_event_spacing` 5/12 cambia el gap del scroll; el pager no se monta |
| `screen_spec` P4 | 3 | `overview_stats_layout` = grid/compact/columns4 (keys `overview-stats-*`) |
| `screen_spec` footer | 2 | singular “1 tarjeta” con total 1 y plural con 2; `gh ok` |
| `service_service_spec` T1/T2 | 2+1 | `HTTP://` se abre (esquema sin mayúsculas); `onIpc("", "")` no ensucia el log |
| `settings_check` | 89 | 88 settings con lector + esquema; sin `PENDIENTE` |

**Total actual: 554 checks** (536 + 14 del front + 4 del check de ajustes).
Estado real: `TOTAL: 554 ok, 0 fallidos`, exit 0.


## Matriz de la fase 4 (settings de datos)

La fase 4 conectó los ajustes que estaban muertos y borró los duplicados. Los
specs del service grewieron (historial, acción nueva, `mark_read`); los del front
sumaron los checks de los chips de repos y del refresh al abrir. Se suma un
check nuevo de ajustes muertos (shell).

| Spec | Módulo / superficie | Checks | Qué cubre en la fase 4 |
|---|---:|---:|---|
| `tests/settings_check.sh` | `plugin.toml` vs `kanban/**.luau` | 84 | un check por ajuste: tiene lector literal, o lector por concatenación (clave dinámica), o queda como `PENDIENTE` (knob de diseño). Falla si aparece un ajuste muerto nuevo |
| `tests/service_feeds_spec.luau` | `lib/service/feeds.luau` | 43 | cutoff ISO UTC (`os.date` con `!`), `is_recent` (fila sin fecha no se descarta, offset no comparable), `filter_recent`, y el filtrado real de notificaciones, actividad, eventos y releases por días |
| `tests/service_requests_spec.luau` | `lib/service/requests.luau` | 25 | `refresh_notifications` despacha; `open` con `mark_read` marca leída **antes** de abrir; sin la marca sólo abre; `mark_read` sin id no marca nada |
| `tests/service_service_spec.luau` | `service.luau` por `onIpc` | 32 | la acción nueva encola la lectura de notificaciones; `open` con `mark_read` emite el PATCH del hilo y después el `xdg-open` |
| `tests/service_meta_spec.luau` | `lib/service/meta.luau` + `lib/github.luau` | 20 | `G.repos` pide `primaryLanguage`/`stargazerCount`/`forkCount` y sigue pidiendo los viejos; el mapper conserva los tres campos |
| `tests/screen_spec.luau` | `lib/screen.luau` + `lib/views/*` | 77 | `animations` (canónico) manda sobre la clave vieja; al abrir se pide `refresh_notifications` (y con el ajuste apagado no); los chips de lenguaje/stars/forks se dibujan sólo si el ajuste y el dato están |

## Matriz de la fase 3 (UI)

La fase 3 rediseñó el shell (alto fijo por entry, cromo nuevo, tablero con
columnas paginadas, drag & drop) y los dashboards con listas paginadas al
viewport. Los specs del front grewieron; los del service no cambiaron.

| Spec | Módulo / superficie | Checks | Qué cubre en la fase 3 |
|---|---:|---:|---|
| `tests/screen_spec.luau` | `lib/screen.luau` + `lib/views/*` | 77 | raíz `column` sin `width`/`height`/`fill`; columnas a 426 (compacto) y 636 (flotante); `open(nil, nil)` conserva el modo; las 6 tabs renderizan; label que existe se conserva y el que desaparece vuelve a `all`; traza `\| notif=`; sin `render`/`onFrameTick` globales; watcher con panel cerrado no renderiza; **F1** (30 notificaciones se paginan, la columna corta por alto y avisa); **F5** (repos abre el picker, create abre el formulario y publica la acción, teclado Right/Left, las 5 globales de los wrappers y `onKey` al núcleo); paginación de columnas (3 de 5, pager visible, página 2, Prior); **F2** (`appearance_animations` manda, fallback a `animations`, `animations=false` no deja la fila translúcida); drag & drop (`dropZone` acepta `card`, la tarjeta arrastra, select de respaldo); **F7** (el pitch medido son 66 px, el flotante renderiza 9 de 10 filas, la fila 10 no está en la página 1, el pager ofrece la página 2, la página 2 trae la fila 10, el compacto sigue con 6 filas y también pagina) |
| `tests/panel_size_spec.luau` | `lib/panel_size.luau` | 28 | ancho/alto por modo, `chromeH` por partes, `bodyHeight`, `innerWidth`, reparto y mínimo de columnas, `columnsFit` (compacto y flotante), viewport del tablero, `titleLines`, `cardHeight` con/sin labels y assignees, alto de columna vacía/con gap/`+N`, viewport de repos y `heatmapFit` |
| `tests/selectors_spec.luau` | `lib/selectors.luau` | 30 | los 18 checks del panel migrados: actividad por `scope` y `scopes` (B4, una fila sin duplicar), default de Ajustes, acciones, filtros de tarjeta (login sin mayúsculas, sin asignar, label, buscador, stale), labels, columnas y eventos; más 12 nuevos, entre ellos **F6** (`view_stats` empieza con `notif=` y cuenta `prs`/`issues`) |
| `tests/format_spec.luau` | `lib/format.luau` | 12 | ISO con `Z`/offset/fracciones, ISO inválido, `days_since`, `display_time` relativo/local/iso y `ellipsis` |

Los specs del service quedaron igual que en la fase 1 y siguen siendo la
cobertura del back:

| Spec | Checks | Sin cambios en la fase 3 |
|---|---:|---|
| `tests/service_board_spec.luau` | 44 | `issues_board`, `project_board` (campo status custom), `sort_cards`, `labelList`, `loginList`, `move` |
| `tests/service_meta_spec.luau` | 20 | `pick_default_repo`, `classify_issue_error` |
| `tests/service_feeds_spec.luau` | 43 | `merge_search` con `scopes`, secuencia `feedSeq`, marca de intento de notificaciones |
| `tests/service_requests_spec.luau` | 25 | nonce, `set_repo`, `view`, acción desconocida, `open_url`, `restore` contra el cache |
| `tests/service_state_spec.luau` | 23 | `cfg*`, `publish*`, `finish`, `restore` |
| `tests/service_service_spec.luau` | 32 | las 11 acciones por `onIpc` |
| `tests/cli_spec.luau` | 23 | cola de reintento, `quote`, `json`/`text` |

**Total: 441 checks** (44 + 20 + 43 + 25 + 23 + 32 + 23 + 28 + 12 + 30 + 77 + 84).
Estado real de la última corrida: `TOTAL: 441 ok, 0 fallidos`, exit 0.

Los 12 runners son: 10 specs de Luau + el check de ajustes muertos
(`tests/settings_check.sh`, shell). Los 126 checks de la fase 4 son: 17 de
historial en el service, 5 de la acción nueva y el `mark_read`, 7 del mapper
de repos, 8 de los chips y del refresh en el front, y 84 del check de ajustes
muertos.

## Host stub

`tests/host_stub.luau` se pega al principio de los bundles del front. Define
`ui` (constructor genérico `{ __name, props, children }`), `panel` (captura el
árbol en `captured.tree` y cuenta en `renders.n`) y `noctalia` con `state` real
y `getConfig` sobre una tabla `CONFIG` que el spec puede editar. Los helpers
`walk`, `find_key`, `find_text`, `collect_texts` y `fire` dejan aseverar props,
textos y el camino de los watchers sin sesión gráfica.

El stub no mide píxeles: el alto real de una fila y el recorte del host sólo se
ven en la captura. Por eso la fase 3 se cerró con captura en Noctalia (sección
siguiente) y no sólo con el arnés.

## Matriz de acciones IPC

| Acción | Spec / checks |
|---|---|
| `refresh` | `service` (nonce repetido despacha una vez y traza `action=refresh`) |
| `discover` | `service` (`{}` sin `action` usa el event y relanza meta) |
| `set_repo` | `requests` + `service` (repo en status, tablero vacío antes de `gh`) |
| `set_source` | `service` (valor inválido → `issues`; `project` se acepta) |
| `set_project` | `service` (project, owner y `source = "project"`) |
| `move` | `service` (tarjeta inexistente deja error) + `board` (metadatos e issues) |
| `create` | `service` (sin título deja error; con título encola `gh issue create --title`) |
| `open` | `requests` + `service` (`file://`, `javascript:`, `HTTP://`, `https`) |
| `mark_read` | `service` (PATCH `notifications/threads/<id>`) |
| `mark_all_read` | `service` (PUT `notifications`) |
| `view` | `service` (tab + nonce; payload roto/no-tabla; watcher) |
| `refresh_notifications` | `requests` (despacha el refresco) + `service` (encola la lectura de notificaciones) |
| `open` con `mark_read` | `requests` (marca antes de abrir) + `service` (PATCH del hilo y después el `xdg-open`) |
| `set_pref` | `settings` (valida y guarda) + `service` (publica `keys.prefs`) |
| `reset_pref` | `settings` (quita el override) + `service` |
| `reset_all_prefs` | `settings` (vacía `settings.json` y publica) |

## Verificación visual (fase 3)

La captura de cierre se hizo en una sesión aislada (`wayland-1`, compositor
headless) con el plugin materialized desde el worktree:

```bash
H=~/.hermes/profiles/coding/skills/noctalia-plugin-development/scripts/noctalia-test-session.sh
$H start
$H run noctalia msg plugins source add kanban-test path <worktree>
$H run noctalia msg plugins enable b3l0w/kanban
$H run noctalia msg panel-open b3l0w/kanban:panel
WAYLAND_DISPLAY=wayland-1 $H run grim /tmp/kanban-f3-panel.png
$H run noctalia msg panel-close b3l0w/kanban:panel
$H run noctalia msg panel-open b3l0w/kanban:float
WAYLAND_DISPLAY=wayland-1 $H run grim /tmp/kanban-f3-float.png
```

El output headless es 1280×720: el entry flotante (1300×860) no entra, así que
se escaló el output (`wlr-randr --output HEADLESS-1 --scale 0.6666` → 1920
lógico) para capturar el flotante completo. Para cambiar de tab sin tocar el
host: `noctalia msg plugin b3l0w/kanban:start all onIpc
'{"action":"view","tab":"notifications"}'`.

Lo que la captura_verificó:

- **Tablero (compacto y flotante).** Header, tab bar, toolbar con buscador y
  filtros, columnas con su scroll propio, tarjeta con chip de estancamiento,
  select de columna y botón de abrir, y pie con `N tarjetas · M visibles`,
  `Actualizado hace X`, estado de `gh` y el atajo `g`. Nada recorta.
- **Notificaciones.** 25 no leídas: el listado pagina al viewport, el pager
  (`‹ 1-10 of 25 ›`) está visible y el pie se lee.
- **Defecto encontrado y cerrado (F7).** En el flotante la última fila de
  Notificaciones se superponía con el pie (`bugs.md`, sección "Fase 3 (UI)",
  F7). El arnés no lo puede ver porque el stub no mide píxeles.

## Verificación visual de F7 (pitch medido)

El fix de F7 se verificó en la misma sesión aislada (`wayland-1`, source `path`
al worktree), con el output escalado a 1920 lógico:

```bash
H=~/.hermes/profiles/coding/skills/noctalia-plugin-development/scripts/noctalia-test-session.sh
$H start
$H run wlr-randr --output HEADLESS-1 --scale 0.6666
$H run noctalia msg plugins source add kanban-test path <worktree>
$H run noctalia msg panel-open b3l0w/kanban:float
# el payload del IPC va como ARGUMENTO, no por stdin
$H run noctalia msg plugin b3l0w/kanban:start all onIpc '{"action":"view","tab":"notifications"}'
WAYLAND_DISPLAY=wayland-1 $H run grim /tmp/kanban-f3-notif-fix.png
```

Lo que la captura verificó:

- **El pitch medido es 66 px.** Los bordes superiores de las tarjetas en
  `/tmp/kanban-f3-notifications.png` están en y = 225, 290, 356, 422, 489, 555,
  621, 687, 752, 818: deltas de 65-67 px (media 65.9). La tarjeta de fila
  ocupa 51-53 px de relleno y el gap es `tokens.spacing()` (8 px).
- **El flotante ya no superpone.** En `/tmp/kanban-f3-notif-fix.png` hay **9**
  tarjetas (y = 225 … 804, con los mismos deltas de 66) y **nada** dibujado
  debajo de la última: el pager dice `‹ 1-9 of 25 ›` y el pie (`1 cards ·
  1 visible`, `Updated 2m ago`) se lee completo.
- **El compacto no cambia.** `/tmp/kanban-f3-notif-compact-fix.png` muestra 6
  filas, igual que antes del fix (420 px de viewport ÷ 66 = 6).
- **Actividad no cambia.** `/tmp/kanban-f3-act-fix.png` muestra 9 filas en el
  flotante, como antes (640 ÷ 68 = 9 y 640 ÷ 66 = 9).

Lo que el arnés **no** puede verificar: el alto real de una fila (el stub no
mide píxeles). Por eso el pitch va medido en la captura, no estimado en el
código, y por eso hay un check de regresión que lo fija en 66 px.

## Hallazgos del tester (B7)

Ningún check falla. Estos dos bordes no rompen nada y se cubren afirmando el
comportamiento actual; quedan como limitación conocida, no como bug abierto.

| ID | Severidad | Archivo:línea | Qué pasa | Repro mínima |
|---|---|---|---|---|
| T1 | BAJO | `lib/service/actions.luau:77` | El allowlist compara `^https?://` con case-sensitive: `HTTP://Example.com` se rechaza aunque un esquema URI es case-insensitive. No afecta enlaces reales (la API de GitHub los devuelve en minúsculas) y falla del lado seguro (no abre). | `onIpc("open", { url = "HTTP://Example.com/x" })` → log `esquema no permitido`, sin `xdg-open`. Check: `open: HTTP:// en mayúsculas no se abre`. |
| T2 | BAJO | `service.luau:112-116` · `lib/service/requests.luau:75-77` | Un evento sin payload (`onIpc("", "")`) o un JSON roto con event vacío termina en `notifyError("Kanban", "acción desconocida: ")` con la acción en blanco: ruido visible si el host emite un evento sin `action`. Sin crash ni cambio de estado. | `onIpc("", "")` → `NOCT_ERRORS` recibe `acción desconocida: `. Check: `onIpc: payload vacío termina en acción desconocida`. |

## Cobertura

Los specs ejercitan funciones puras, el despacho de requests, el service completo
por `onIpc` y el render del front con host stub. Fuera del alcance del runner: el
ciclo de vida del host (`update`, `onEnable`, `onSuspend`, `onResume`), los
comandos reales de `gh` y la medición visual. La captura de la fase 3 cubrió el
render en el host real; la fila por píxel (alto de fila, recorte del scroll) sigue
sin cobertura automática y depende de una sesión gráfica.
