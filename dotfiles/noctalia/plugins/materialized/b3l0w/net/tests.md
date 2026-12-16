# tests.md — b3l0w/net

Inventario de los casos de borde del bloque back (`service.luau` + `lib/service/{probe,actions,handle}.luau`
+ `lib/{store,prefs,panel_size,tokens,theme,layout,ui}.luau`).

`tests/run.sh` corre sin red y sin sesión gráfica: el host (`noctalia.*`) es un stub, los procesos no se
ejecutan y el service es el de verdad (el runner lo inlinea como fábrica `net_service`). El `run` falso y el
`host_stub` son los de `tests/service_spec.luau`, extendidos en `tests/service_edge_spec.luau` con dos cosas:
los procesos quedan pendientes hasta que el spec los termina, y el decoder puede fallar como falla el host.

```bash
cd net
./tests/run.sh              # 1023 checks (todo)
./tests/run.sh screen       # 443 checks (render: pantalla + vistas)
./tests/run.sh pure         # 720 checks (sin host: geometría, store, i18n, tema)
./tests/run.sh service      # 245 checks (service + store con host falso + regresiones)
```

`service_regression_spec.luau` está enganchado en `all` y `service`: los 4 casos que el tester encontró
rojos quedaron como regresión (P1 watchdog, P2 ping, P3 `onIpc`, P4 probe).

## Specs

| Archivo | Modo | Qué cubre | Checks | Estado |
|---|---|---|---|---|
| `tests/design_spec.luau` | `all`, `pure` | `tokens`, `theme` (contraste por ratio, claro y oscuro), `layout`, `ui`, `prefs` | 270 | verde |
| `tests/panel_size_spec.luau` | `all`, `pure` | escalera de anchos/altos, `clampNumber`, `peerPageSize` | 77 | verde |
| `tests/store_spec.luau` | `all`, `pure` | `load`/`save`/`copy`, snapshot versionado, R01/R02 | 36 | verde |
| `tests/service_spec.luau` | `all`, `service` | el service real: 7 claves de state, 12 acciones, snapshot v1 | 97 | verde |
| `tests/service_edge_spec.luau` | `all`, `service` | **nuevo**: S1, S2, S3, S5, S6, S7, S8, S9, S10, S11, S12, S13, S14 | 132 | verde |
| `tests/service_regression_spec.luau` | `all`, `service` | **nuevo**: S4 (watchdog), S6 estricto, S1-v, S11 estricto | 16 | verde |
| `tests/screen_spec.luau` | `all`, `screen` | render de pantalla: compacto/flotante, pestañas, scroll, teclas, wrappers, fuente común de conteo | 58 | verde |
| `tests/views_spec.luau` | `screen` | render de las vistas: netcheck vencido, métrica y HTTP traducido | 49 | verde |

El chequeo de i18n (S15) vive en `tests/run.sh` (bloque `i18n`, 323 checks) y corre en `all`, `screen` y
`pure`:
aplana `translations/{en,es}.json` a dotted keys, compara contra las claves que pide el código
(`tr`/`trp`/`T` y las tablas de clave como `TABS`/`WARN_KEY`) y contra `label_key`/`description_key` del
manifest, y exige paridad exacta en/es. Es el `check-translations.py` que describe
`docs/research/noctalia-patterns.md:52`, con la lista `DYNAMIC` resuelta por el prefijo de clave.

El bloque `tema` (6 checks) corre en `all`, `screen` y `pure`: lee `lib/theme.luau` y falla si aparece un hex
que no sea uno de los seis fallbacks del módulo. `theme.luau` no puede traer paleta propia: los colores del
host llegan por rol y un hex nuevo ahí es una paleta inventada que se ve en cualquier tema.

## Casos

Severidad: **CRIT** (pérdida de datos o plugin muerto), **ALTA** (el service queda inutilizable), **MEDIA**
(un camino mal manejado), **BAJA** (contrato o higiene).

**Balance del tester: 16 casos (los 15 del encargo más la variante hostil de S1). 13 verdes, 3 rojos — 2
ALTA y 1 MEDIA.** Los 3 rojos y la variante hostil se corrigieron en el review-loop; la tabla de abajo
conserva el estado previo y el cierre está en la sección siguiente.

## Cierre del bloque back (57adabc, tests en ff68a14)

| ID | Fix | Evidencia |
|---|---|---|
| S4 | `STUCK_SECONDS = 30` + generación + `busyAt`; `update()` libera y drena la cola; `timeout 20` en `tailscale status` | `service_regression_spec` P1: a los 29 s sigue en vuelo, a los 30 s abre proceso nuevo y corre el encolado |
| S11 | `pcall` alrededor del decode del probe | P4: `ts.err`, `ok=false` y el busy se libera |
| S6 | IPv4 4 octetos 0-255, IPv6 con `:` y sólo hex, hostname con al menos una letra | P2: `1.2.3` y `999.999.999.999` no abren proceso y avisan |
| S1-v | `pcall` en `onIpc`; payload ilegible no despacha | P3: el handler no propaga el error |

Residual (BAJA): el callback viejo no cierra el trabajo nuevo (la generación lo descarta), pero puede
terminar su propia secuencia de probes; el próximo poll pisa el dato. `SUN_CMD` no lleva `timeout` de
proceso: lo cubre el watchdog.

| ID | Caso | Esperado | Obtenido | Severidad | Archivo:línea |
|---|---|---|---|---|---|
| S1 | `onIpc` con payload JSON roto | no lanza; acción desconocida con error visible | no lanza y avisa `panel.unknown_action`, deja log y no corre procesos | — verde | `service.luau:298` |
| S1-v | **variante hostil: el decoder del host lanza** | el handler no propaga el error | **el error sale del `onIpc`** (`noctalia.json.decode` sin `pcall`) | **MEDIA** | `service.luau:303` |
| S2 | mismo nonce dos veces | un solo dispatch | un dispatch; nonce distinto → dos; nonce vacío → sin dedupe | — verde | `lib/service/handle.luau` (dedupe) |
| S3 | dos acciones con el service busy | la segunda corre al terminar, nunca se descarta | la segunda corre al terminar; con tres encoladas sale la tercera y en orden | — verde | `service.luau:177` |
| **S4** | **`run` cuyo callback nunca llega** | **el busy se libera (generación + `STUCK_MS` 20 s, patrón `tailnet`)** | **el busy queda en `true` para siempre**: no hay generación ni `STUCK_MS`; a los 25 s el `update()` sigue sin pollar y la acción encolada nunca corre | **ALTA** | `service.luau:165` (`finish`), `service.luau:177` (`runBusy`), `service.luau:274` (`update` corta con `S.busy`) |
| S5 | paridad de las 12 acciones | las 12 llegan al camino correcto; desconocida = log + `notifyError` | las 12 correctas (refresh, netcheck, ping, reset_failed, open_web, open_settings, set_pref, toggle_exit_node, list_exit_nodes, toggle_dns, toggle_routes, screen); la desconocida avisa y no corre procesos | — verde | `lib/service/handle.luau:60` |
| **S6** | **destinos de ping inválidos** | **no se corre proceso y hay error** | **rechaza `""`, `-x`, `--help`, con espacios y `nas; rm -rf /`; pero acepta `1.2.3`, `999.999.999.999`, `256.1.1.1`, `1.2.3.4.5`, `deadbeef` y `a.b.c`**: el patrón IPv6 `^[%x:%.]+$` acepta cualquier cosa con dígitos y puntos, y el IPv4 no valida el rango de los octetos | **MEDIA** | `lib/service/actions.luau:110` (IPv4), `lib/service/actions.luau:111` (IPv6) |
| S7 | valores con comillas/espacios | van quotados en el comando | `fmt.quote` escapa la comilla simple y entrecomilla los espacios; `set_pref` y `ping` mandan el valor quotado | — verde | `lib/fmt.luau` (`quote`), `lib/service/actions.luau:128` |
| S8 | `reset_failed` | sólo con `state == "failed"`; el comando lleva `reset-failed` y `start` | con el unit activo no corre nada y avisa; con `failed` corre un proceso con los dos comandos | — verde | `lib/service/actions.luau:68` |
| S9 | `toggle_exit_node` | usa el id del peer; con exit node activo manda `exit-node=` vacío | manda el id (`exit-node=peer1`); con exit node activo manda `exit-node=''` | — verde | `lib/service/actions.luau:80` |
| S10 | `list_exit_nodes` | publica sólo peers online con id; no toca otros campos del state | publica 1 peer online (id y nombre); el state y las preferencias quedan intactos | — verde | `lib/service/actions.luau:92` |
| **S11** | **probe TS: JSON inválido / salida vacía / sin CLI** | **`ts.err` y `ok=false`, sin lanzar** | **la salida con error y la salida vacía dan `ts.err` y `ok=false`; sin CLI también. Pero si el decoder del host lanza, el probe aborta, `finish()` nunca llega y el busy queda prendido** | **ALTA** | `lib/service/probe.luau:122` (`noctalia.json.decode` sin `pcall`) |
| S12 | probe SUN: fixture completo y vacío | outputs por coma, prefs, `local_ip` sin máscara | 3 puertos, 2 outputs separados por coma, encoder del log, captura de la config, `192.168.1.18` sin máscara; con salida vacía: estado `unknown`, 0 puertos, 0 outputs, IP vacía | — verde | `lib/service/probe.luau:141` |
| S13 | store: decode que lanza, versión distinta, encode que lanza/nil, `writeFile` nil/false/true | `load` → `nil`, `save` → `false` salvo `writeFile == true` | `load` con decode que lanza → `nil`; `save` con encode que lanza o devuelve nil → `false`; `writeFile` nil/false → `false`, true → `true`; sin directorio → `false` | — verde | `lib/store.luau:27` (R01), `lib/store.luau:48` (R02) |
| S14 | shapes: state, status, `feedback`, fases | claves exactas; `feedback` aditivo; fase idle/loading/ready/error | state `{at, local_ip, phase, prefs}` y con probes `{at, local_ip, phase, prefs, sun, ts}`; status `{at, backend, busy, peersOnline, peersTotal, phase, relayed, sunOk, sunState, tsOk}`; las cuatro fases; `feedback` aditivo | — verde | `service.luau:39`, `service.luau:63` |
| S15 | i18n | toda clave del código y del manifest existe en en/es; paridad exacta | 157 hojas en cada idioma, mismos paths; 0 claves pedidas ausentes; 0 rutas desparejas | — verde | `translations/{en,es}.json`, `tests/run.sh` (bloque `i18n`) |

### Hallazgos del tester (estado previo al review-loop)

Tres casos no pasaban. Sus reproducciones quedaron **enganchadas** en `tests/service_regression_spec.luau`
(ver «Cierre del bloque back»); acá queda la evidencia del fallo original.

#### S4 — ALTA — el service queda busy para siempre si un callback no llega

| | |
|---|---|
| Contrato | Un `run` cuyo callback nunca llega no puede dejar el poller trabado. El patrón de la familia (`tailnet`, `docs/research/noctalia-patterns.md:45`) es generación + `STUCK_MS = 20000`: pasado ese tiempo el service libera el busy y vuelve a pollar. |
| Obtenido | `S.busy` queda en `true` para siempre. `runBusy` (`service.luau:177`) pone `S.busy = true` y sólo `finish()` (`service.luau:165`) lo baja, y `finish()` llega únicamente por el callback del proceso. `update()` (`service.luau:274`) corta con `if S.busy then return end`, así que el poller nunca vuelve a disparar. |
| Reproducción | `tests/service_regression_spec.luau`, bloque `P1`: se abre un poll, el callback no llega, se manda una acción encolada, pasan 30 s y se llama `update()`. El busy sigue en `true`, no se abre ningún proceso nuevo y la acción encolada nunca corre. |
| Evidencia | `FALLA: P1: a los 20 s el service libera el busy: esperaba false, obtuve true` · `FALLA: P1: a los 20 s el service vuelve a pollar` · `FALLA: P1: el request encolado se ejecuta después de recuperar: esperaba 1, obtuve 0` |
| Nota | No hay `STUCK_MS` ni contador de generación en `net/` (`grep -rn "STUCK\|generacion" net/` sólo encuentra el spec pendiente). El plan ya lo tenía anotado como hardening pendiente: `docs/plans/plan.md:276` y `docs/research/noctalia-patterns.md:67`. |
| Agravante | Los dos comandos del poll (`TS_CMD` en `lib/service/probe.luau:16` y `SUN_CMD` en `lib/service/probe.luau:20`) **no** llevan `timeout`, al revés que las acciones (`timeout 25`, `timeout 10`, `timeout 30` en `lib/service/actions.luau:69,90,128`). Un `tailscale status` colgado es el camino real para que el callback no llegue. |

Consecuencia: el panel queda con el botón de refresh y todas las acciones encoladas para siempre, hasta que
se recargue el plugin.

#### S11 — ALTA — el decode del probe sin `pcall` deja el busy prendido

| | |
|---|---|
| Contrato | Un JSON inválido deja `ts.err` y `ok=false`, sin lanzar. |
| Obtenido | Si el decoder del host lanza, `noctalia.json.decode(body)` en `lib/service/probe.luau:122` aborta el callback antes de llamar a `cb(...)`: `finish()` no llega, `S.busy` queda en `true` y nunca se libera. Es el mismo wedge de S4 por otro camino, y éste **sí** es alcanzable con un `tailscale status --json` corrupto. |
| Reproducción | `tests/service_regression_spec.luau`, bloque `P4`: un decoder que lanza, con el poll ya en vuelo. |
| Evidencia | `FALLA: P4: el probe con un decode que lanza no propaga el error: esperaba true, obtuve false` · `FALLA: P4: el poll que lanzó igual termina y libera el busy: esperaba false, obtuve true` · `FALLA: P4: el probe publica ts.err en vez de lanzar` |
| Contexto | El store ya quedó endurecido con `pcall` (R01, `lib/store.luau:27`) y el revisor lo cerró. El mismo patrón quedó sin proteger en `lib/service/probe.luau:122` y en `service.luau:303` (S1-v, bloque `P3`). La familia se protege en los dos sentidos: `wallpaper/lib/cli.luau:59` usa `pcall` y `wallpaper/lib/store.luau:509` lee el segundo retorno. |

El caso S11 "tolerante" (JSON inválido que el decoder devuelve como `nil` en vez de lanzar) **sí** pasa: la
salida con error y la salida vacía dan `ts.err` y `ok=false` sin lanzar. Lo que falla es la variante hostil.

#### S1-v — MEDIA — el decode del `onIpc` sin `pcall` propaga el error

| | |
|---|---|
| Contrato | `onIpc` con un payload roto no lanza: cae en la acción desconocida con error visible. |
| Obtenido | Con un decoder que devuelve `nil` (el caso normal) el `onIpc` no lanza y avisa `panel.unknown_action`. Con un decoder que **lanza**, `noctalia.json.decode(payload)` en `service.luau:303` deja el error salir del handler de IPC: el panel nunca ve la respuesta y el error lo reporta el host, no el plugin. |
| Reproducción | `tests/service_regression_spec.luau`, bloque `P3`: `pcall(service.onIpc, "evento-desconocido", "{esto no es json")` con un decoder que lanza. |
| Evidencia | `FALLA: P3: onIpc con un decode que lanza no propaga el error: esperaba true, obtuve false` |
| Diferencia con S11 | El mismo patrón sin `pcall`, pero acá el daño no es el wedge: el `onIpc` ya corrió el decode **antes** de tocar el service, así que no queda el `busy` prendido. Por eso es MEDIA y no ALTA. |
| Contexto | Mismo R01 que el store ya tiene cerrado (`lib/store.luau:27`). |

#### S6 — MEDIA — el validador de destino de ping acepta IP que no son IP

| | |
|---|---|
| Contrato | Destinos inválidos (`""`, `-x`, `--help`, `1.2.3`, con espacios) no corren proceso y avisan error. |
| Obtenido | Se rechaza lo obvio (`""`, `-x`, `--help`, con espacios, `nas; rm -rf /`), pero `1.2.3` pasa como IPv6 (`^[%x:%.]+$` acepta cualquier combinación de dígitos y puntos) y `999.999.999.999`, `256.1.1.1` y `1.2.3.4.5` pasan como IPv4, porque el patrón IPv4 no mira el rango de los octetos. |
| Reproducción | `tests/service_regression_spec.luau`, bloque `P2`. |
| Evidencia | `FALLA: P2: '1.2.3' no corre proceso: esperaba 0, obtuve 1` · `FALLA: P2: '1.2.3' avisa el error de destino: esperaba 1, obtuve 0` · (idem para `999.999.999.999`) |
| Mitigación | No hay inyección de shell: `fmt.quote` entrecomilla el valor (`lib/service/actions.luau:128`) y el `-` inicial se rechaza aparte (`lib/service/actions.luau:119`). El daño es un ping inútil a una dirección imposible y un error del host en vez del error del plugin, no ejecución arbitraria. |

El panel nunca manda un destino inválido: el botón de ping usa `peer.ip4` (`panel.luau:687`) y no hay
campo de texto libre. El hueco es alcanzable por otro módulo que hable el mismo IPC.

## Cierre de la fase 3 — contraste, netcheck, métrica y HTTP

| Defecto | Qué se midió antes | Qué se midió ahora | Evidencia |
|---|---|---|---|
| Contraste del tema claro | 6 asserts de hex exacto (`muted #6E6A86`, `dim #9893A5`, …) que el WIP ya no cumplía | ratios: texto ≥ 4.5, terciario ≥ 3.5, contra la superficie real, en claro y en oscuro | `design_spec` (270 checks) + bloque `tema` del runner |
| Mezcla del `muted` | paso fijo del 4 %: se estancaba en `#635E85` (4.39:1) por redondeo entero | barrido de 64 pasos: `#615D7F` (4.506:1) | `theme.solveMix` |
| Netcheck trabado | `running` para siempre → skeleton eterno | `running` vencido → último reporte, o botón para medir | `views_spec` |
| Métrica vs subtítulo | "2/2" arriba y "0/2" abajo: dos fuentes | una sola (`peerCounts`), verificado en vivo: "0/2" en los dos | `screen_spec` + `views_spec` + captura |
| HTTP crudo | "401" en la UI | "requires auth"; 000 → "no response"; 2xx → "up" | `views_spec` + captura |

Lo que **no** cierra: el contraste se mide contra la paleta fixture (Rosé Pine), no contra la paleta viva del
host (ADW); y el render sigue sin comprobación automática: las capturas son evidencia manual de una sesión,
no una aserción.

### Capturas de la fase 3

Materializadas en el host real (HEAD local copiado al clon del source, `plugins disable`/`enable`) y tomadas
con `grim -o eDP-1`. Tema del host: Rosé Pine, modo claro.

| Captura | Qué prueba |
|---|---|
| `phase3-compact-ts.png` | compacto, pestaña Tailscale: header "0/2 peers online" y métrica "0/2" — la misma fuente |
| `phase3-compact-sun.png` | compacto, pestaña Sunshine: el web dice "requires auth", no "401"; puertos 4/4 |
| `phase3-float.png` | flotante en dos columnas (Tailscale \| Sunshine) con el footer visible |
| `phase3-density-cozy.png` | densidad `cozy` |
| `phase3-density-comfortable.png` | densidad `comfortable` |

Geometría de las capas (umbriel): compacto 612×736, flotante 1232×896.

## Cobertura

| Superficie | Cómo se probó | Estado |
|---|---|---|
| 7 claves de state y sus shapes | `service_spec` + `service_edge_spec` (S14) | verde |
| 12 acciones IPC + la desconocida | `service_spec` + `service_edge_spec` (S5) | verde |
| Cola y busy | `service_edge_spec` (S3) | verde |
| Dedupe por nonce | `service_edge_spec` (S2) | verde |
| Poll trabado / recuperación | `service_regression_spec` (P1) | verde (fix 57adabc) |
| `onIpc` con payload roto | `service_edge_spec` (S1) + `service_regression_spec` (P3) | verde |
| Validación y quoting de ping | `service_edge_spec` (S7) + `service_regression_spec` (P2) | verde (fix 57adabc) |
| `set_pref`, `toggle_*`, `list_exit_nodes`, `reset_failed`, `open_web` | `service_edge_spec` (S5, S8, S9, S10) | verde |
| Probe Tailscale | `service_edge_spec` (S11) + `service_regression_spec` (P4) | verde (fix 57adabc) |
| Probe Sunshine | `service_edge_spec` (S12) | verde |
| Store (R01, R02) | `store_spec` + `service_edge_spec` (S13) | verde |
| Geometría y design system | `design_spec`, `panel_size_spec` | verde |
| Contraste de los roles de texto (≥ 4.5 y ≥ 3.5, claro y oscuro) | `design_spec` (ratios) | verde |
| Superficies crudas y matiz de los roles semánticos | `design_spec` (hex y hue) | verde |
| `theme.luau` sin hex nuevos | bloque `tema` del runner | verde |
| Netcheck vencido: el `running` viejo no deja skeleton | `views_spec` | verde |
| Métrica y subtítulo con la misma fuente de conteo | `screen_spec` + `views_spec` | verde |
| HTTP de Sunshine traducido (401/000/2xx) | `views_spec` | verde |
| i18n: claves del código, del manifest y paridad en/es | chequeo `i18n` del runner (S15) | verde |
| Findings del revisor R01, R02, R04, R05 | leídos y reproducidos: `lib/store.luau:27` y `:48` tienen el `pcall` y el `== true`; `lib/ui.luau:67` ya no menciona `shell.hide` y no quedan bloques de comentario de varias líneas | verde (cerrados) |

### Observaciones que no son falla del bloque

- **Claves de traducción muertas (7).** `settings.settings.layout_mode.*` (4) y
  `panel.ts.panel.ts.conn_*` (3) existen en `en.json` y `es.json` con el prefijo duplicado y nadie las pide:
  son las duplicadas que anticipa `net/paridad.md:154-156`. El destino declarado es aplanar a objetos planos
  y borrar las claves duplicadas; el checker nuevo las detecta pero no las borra (traducciones están fuera de
  alcance).
- **`layout_mode` está para eliminar.** `net/paridad.md:21` lo marca como **se elimina**, pero sigue en
  `plugin.toml` (`label_key` + 2 opciones) y con sus 4 claves en las traducciones.
- **`plugin.description` es la única clave que pide el manifest y no el código**, como corresponde.

## Lo que no se pudo probar

Sin sesión gráfica ni host real, esto queda afuera:

- **Render del panel, widget y float.** Los specs afirman sobre el árbol de state y las claves publicadas, no
  sobre píxeles. La fase 3 sí abrió las superficies en el host real y las miró con capturas (`grim -o eDP-1`),
  pero eso no es una prueba automática: sigue sin validarse el árbol contra el reconciler ni el layout real
  contra `panel_size`. La geometría se prueba con las fórmulas, no con el layout real.
- **El contraste medido es contra la paleta fixture, no contra la del host.** `design_spec` mide los ratios
  sobre la paleta Rosé Pine que el spec usa de fixture; la paleta viva del host (ADW) no está cubierta por un
  ratio, y su luz de fondo real puede mover los números.
- **El host real.** `noctalia.runAsync`, `noctalia.json.decode`, `noctalia.state.set`, `noctalia.notify`,
  `noctalia.notifyError` y `noctalia.openSettings` son stubs. En particular **no se verificó si el
  `json.decode` del host devuelve `nil, error` o lanza**: el contrato no está documentado
  (`references/runtime-api.md:89` sólo dice "no inventes un parser"), y de esa condición dependen tanto S11
  como P3. La familia se cubre en los dos sentidos (`wallpaper/lib/cli.luau:59` con `pcall`,
  `wallpaper/lib/store.luau:509` con el segundo retorno), pero el host real es uno solo.
- **Procesos reales.** Ningún `tailscale`, `systemctl`, `ss`, `curl` ni `xdg-open` se ejecutó: los comandos se
  comparan como texto. No se comprobó que `tailscale status --json` emita el shape del fixture ni que el
  `sudo -n tailscale set` tenga NOPASSWD.
- **El reloj del host.** El S4 se midió con un reloj falso (`os.time` reemplazado) para poder simular los 30 s
  de `STUCK_SECONDS`: en el host real el timer de `update()` depende del scheduler de Noctalia.
- **Los warnings de Sunshine.** El fixture cubre `capture`, `encoder`, `http`, `output`, `ports` y `state`;
  los otros códigos de `WARN_KEY` (`panel.sun.warn_*`) se verifican sólo contra `en.json`/`es.json`.
- **La persistencia del snapshot entre sesiones.** `store_spec` prueba `save`/`load` con el host falso; no se
  verificó que un snapshot escrito por el service real sobreviva a un reinicio del host.
