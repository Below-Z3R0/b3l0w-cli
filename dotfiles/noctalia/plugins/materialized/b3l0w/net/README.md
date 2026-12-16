# b3l0w Net

## Qué es y por qué existe

Plugin de Noctalia (API 56) que muestra el estado de **Tailscale** y **Sunshine** en un panel y en un
widget de la barra, sin abrir una terminal. Nació para tener a mano el backend de Tailscale, los pares, el
exit node y las preferencias (MagicDNS, rutas, shields-up) junto con la unit de Sunshine, sus puertos, su
HTTP y la sesión activa.

## Qué NO hace

- **No inicia, detiene, reinicia ni deshabilita servicios.** El único write es `reset-failed` + `start` con
  la unit en `failed`, y la UI lo confirma en dos pasos.
- No conecta ni desconecta Tailscale, ni cambia `up`/`down`.
- No reimplementa `systemctl`, `tailscale` ni `ss`: lee lo que esas herramientas reportan.
- No lee ni muestra secretos (tokens, claves, contraseñas).
- No persiste preferencias propias más allá del `snapshot.json` de lectura.

## Features

- **Dos paneles**: `panel` (compacto, 560×720) y `float` (1180×880), ambos `attached` arriba a la
  derecha; el modo se elige desde el widget. Los dos entries son wrappers de 9 líneas sobre la misma
  pantalla (`lib/screen.luau`): el modo se pasa al montar.
- **Pestañas** Tailscale / Sunshine (`Left`/`Right`, click).
- **Tailscale**: backend y estado, self card (hostname, MagicDNS, IPv4/IPv6, camino directo/relay, salud),
  preferencias con toggles, exit node, netcheck, pares con ping y copia de diagnóstico.
- **Sunshine**: unit, puertos, HTTP (traducido con su sentido: `requires auth`, `no response`, `up`),
  sesión, encoder, captura, salida y warnings de configuración.
- **Widget**: glyph y color por estado, texto con `show_label`, tooltip con filas, click abre el panel,
  click derecho refresca.
- **i18n** en/es, `snapshot.json` v1 para abrir con datos, watchdog de 30 s para el poller.
- **Contraste con contrato, no con literales**: el texto normal mide ≥ 4.5:1 contra la superficie donde se
  dibuja y el terciario ≥ 3.5:1, en claro y en oscuro; las superficies devuelven el rol crudo del host. Un
  `running` de netcheck vencido se lee como el último reporte que sí terminó, así que no queda un skeleton
  eterno. La métrica de pares y el subtítulo del header leen la misma fuente de conteo.

## Cómo lo consume otro módulo

- **State** (in-memory, por plugin): `b3l0w_net_state`, `b3l0w_net_status`, `b3l0w_net_netcheck`,
  `b3l0w_net_ping`, `b3l0w_net_screen`, `b3l0w_net_exit_nodes` (claves de `lib/keys.luau`).
- **Requests**: `b3l0w_net_request` con `{ action, nonce, ... }`; 12 acciones (`refresh`, `netcheck`,
  `ping`, `set_pref`, `toggle_dns`, `toggle_routes`, `toggle_shields`, `toggle_exit_node`,
  `list_exit_nodes`, `reset_failed`, `open_web`, `refresh_sun`). El panel sólo publica; nunca ejecuta.
- **Entries**: `panel` (`panel.luau`) y `float` (`float.luau`) pasan el modo a `lib/screen.luau`
  (`open(context, "compact"|"float")`).
- **Vistas**: `lib/screen.luau` arma un contexto `C` y llama `M.build(C) -> { body }` en
  `lib/views/tailscale.luau` y `lib/views/sunshine.luau`. Las vistas no hacen `require` de hermanos:
  reciben `T/trp`, `theme`, `tokens`, `kit`, `layout`, `prefs`, `G`, `fmt`, `tail`, `state`, `keys`, `S`,
  `send` y los helpers `anim`/`copy`/`url`/`render` de la pantalla.
- **Widget**: `widget.luau` lee el state por `lib/state` y manda `refresh`/`open` según el modo.

## Archivos

| Archivo | Líneas | Qué expone |
|---|---:|---|
| `plugin.toml` | 131 | manifest: API 56, entries `panel`/`float` con altos fijos 720/880, 7 settings, dependencias |
| `service.luau` | 373 | service: `S`, `publish`, snapshot, `runBusy`/`finish` + watchdog, `update`, lifecycle |
| `lib/service/probe.luau` | 162 | `TS_CMD`/`SUN_CMD` y parseo → `probe.ts`/`probe.sun` |
| `lib/service/actions.luau` | 244 | ejecución de las 12 acciones (ping, netcheck, set_pref, …) |
| `lib/service/handle.luau` | 128 | dispatch por `req.action` + dedupe por nonce |
| `panel.luau` | 9 | wrapper del entry compacto: `onOpen`/`onClose`/`onKey`/`onFrameTick` → `screen` modo `compact` |
| `float.luau` | 9 | wrapper del entry flotante: los mismos callbacks con modo `float` |
| `widget.luau` | 148 | widget de barra: glyph, texto, tooltip, clicks; lee `lib/state` |
| `lib/keys.luau` | 29 | claves de state, requests, panel y snapshot |
| `lib/tokens.luau` | 64 | espacios, radios, tipografía y plazos (`time.netcheckFresh`) |
| `lib/theme.luau` | 366 | colores por rol sobre la paleta del host, alfa, contraste y mezcla que respeta el umbral |
| `lib/layout.luau` | 200 | `page`, `column`, `row`, `scroll`, `fixed`, `spacer`, saneo |
| `lib/ui.luau` | 375 | kit: header, chips, `card` (gap/padding/width/height/key/opacity), section, settingRow, estados, metric, listRow, footer, tabs |
| `lib/prefs.luau` | 103 | preferencias del plugin (animaciones, densidad, widget) |
| `lib/panel_size.luau` | 276 | geometría pura: anchos, altos, viewport de peers |
| `lib/store.luau` | 92 | `load`/`save` JSON con `pcall` y fail-closed, copia profunda |
| `lib/state.luau` | 63 | cache por superficie: `get`/`seed`/`watch` + `send` con nonce |
| `lib/screen.luau` | 489 | pantalla: `S`, `open`/`close`/`key`/`frameTick`/`configChanged`, header/tabs/footer, `C`, `peerCounts`, memoria del netcheck, watchers |
| `lib/views/tailscale.luau` | 748 | `M.build(C)`: self, prefs, acciones, netcheck (frescura del `running`), banner relay, pares en scroll (`revealKey`) |
| `lib/views/sunshine.luau` | 470 | `M.build(C)`: unit, fix en dos pasos, HTTP traducido, encoder, sesión, config y warnings |
| `lib/fmt.luau` | 142 | formato: bytes, tiempos, `kv`, `quote`, `trim`, detalle acotado |
| `lib/tail.luau` | 314 | parseo de `tailscale status --json`, pares, exit nodes, ping |
| `lib/sun.luau` | 192 | parseo de Sunshine (kv, log, puertos, sesión) |
| `lib/anim.luau` | 61 | stagger de entrada con `prefs.animations()` |
| `translations/en.json` | 183 | textos en inglés, plano (sólo los plurales son objeto) |
| `translations/es.json` | 183 | textos en español, misma paridad exacta |
| `tests/run.sh` | 445 | runner: `all`, `pure`, `service`, `screen`; inlina módulos y corre i18n/settings/tema |
| `tests/screen_spec.luau` | 301 | render compacto/flotante, 2 pestañas, scroll, cierre, teclas, wrappers, fuente común de conteo |
| `tests/service_spec.luau` | 545 | service real: state, 12 acciones, snapshot |
| `tests/service_edge_spec.luau` | 699 | bordes: nonce, cola, ping, probes, store, shapes |
| `tests/service_regression_spec.luau` | 242 | regresiones: watchdog, ping estricto, `onIpc`, probe |
| `tests/design_spec.luau` | 436 | tokens, theme (contraste por ratio), layout, ui, prefs |
| `tests/panel_size_spec.luau` | 181 | escalera de anchos/altos |
| `tests/store_spec.luau` | 156 | store: pcall, versión, fail-closed |
| `tests/views_spec.luau` | 411 | render de las vistas: netcheck vencido, métrica y HTTP traducido |
| `tests/host_stub.luau` | 64 | host falso compartido |
| `paridad.md` | — | inventario de paridad (state, acciones, features) |
| `tests.md` | — | matriz de casos, cobertura y lo no probado |
| `bugs.md` | — | hallazgos y estado del bloque back |

## Decisiones

- **API 56** (host 5.6.0), igual que `wallpaper` y `containers`; el resto de la familia está en 43.
- **Read-only** por invariante: el plugin informa; el único write es el `reset-failed` + `start` de una
  unit en `failed`, confirmado en dos pasos.
- **State in-memory + `snapshot.json` v1**: el host limpia el state al parar; el snapshot siembra el panel
  para que abra con datos.
- **Watchdog de 30 s** (`STUCK_SECONDS`) + generación: un callback de `runAsync` que se pierde no deja el
  service trabado; `TS_CMD` lleva `timeout 20`.
- **Altos fijos** 720/880: el cuerpo se presupuesta con `panel_size` y no cambia de alto al cambiar de
  pestaña. Sin `max_height`: el host no recorta.
- **Peers con scroll** (`ui.scroll` + viewport de `panel_size`), sin paginación: `Prior`/`Next` mueven la
  fila enfocada y `revealKey` la revela.
- **Pantalla única**: los dos entries son wrappers que pasan el modo al montar; no hay `MODE` de módulo
  pisado por `open`.
- **i18n plano** (claves completas `panel.ts.…`) con paridad exacta en/es; sólo los plurales
  (`count.*`, `time.*_ago`) son objeto `one/other`. Se borraron `settings.layout_mode.*` y las claves
  duplicadas `panel.conn_*`; el código usa `panel.ts.conn_*`.
- **Design system** (`tokens`/`theme`/`layout`/`ui`) con cero literales en las vistas; los porqués están en
  `docs/plans/plan.md` y `docs/research/noctalia-patterns.md`.
- **El contraste se mide, no se declara**: `theme.luau` mezcla el color del host hacia la tinta del rol hasta
  pasar el umbral (barrido de 64 pasos, no un paso fijo: un 4 % fijo se estanca con el redondeo entero y deja
  el `muted` en 4.39:1). Un rol que ya cumple se queda crudo. El spec mide ratios en claro y en oscuro, y un
  chequeo estático del runner vigila que `theme.luau` no invente hex fuera de sus fallbacks.
- **Una sola fuente de conteo**: `screen.luau` calcula `peerCounts` (online, total, relayed) y lo pasa en el
  contexto; la vista lo consume tal cual. La lista de pares cuenta los pares listados con su propia clave, para
  no decir "2 pares online" cuando ninguno lo está.
- **Un `running` viejo no es una medición**: el service publica `{running = true}` al arrancar el comando y el
  reporte cuando termina; si el comando no vuelve, el panel muestra el último reporte (o el botón para medir)
  en vez de "midiendo…" para siempre. El plazo vive en `tokens.time.netcheckFresh` (60 s), más que el timeout
  del comando (25 s) y más que dos veces el refresco por defecto.
- **El código HTTP no sale crudo**: el 401 es una respuesta sana (el panel pide credenciales) y el 000 es que
  no hubo respuesta; ambos se traducen. Los dos idiomas tienen las mismas claves.
