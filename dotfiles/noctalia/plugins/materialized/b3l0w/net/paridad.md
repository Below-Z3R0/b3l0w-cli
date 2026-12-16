# Paridad — b3l0w/net

> Contrato de la migración. **Sin fila acá no se borra una línea de código.**
> Estado inicial: inventario del código API 43 (2026-12-01). Cada PR actualiza la columna
> `estado` de las filas que toca y el body de la PR declara qué NO cierra.
>
> Estados: `vigente` (se conserva tal cual), `migra` (se reescribe con el mismo
> comportamiento), `elimina` (decisión documentada con motivo), `abierto` (pendiente).

## Settings del manifest

| Clave | Tipo | Default | Consumidor | Destino | Estado |
|---|---|---|---|---|---|
| `refresh_seconds` | int 5..300 | 20 | `service.update` / `onConfigChanged` | igual | migra |
| `show_label` | bool | false | widget | igual | migra |
| `hide_when_offline` | bool | false | `widget.setVisible` | igual | migra |
| `glyph` | glyph | `wifi` | widget y cabecera del panel | igual | migra |
| `panel_mode` | select compact/float | compact | widget (`panel_id`) | igual | migra |
| `animations` | bool | true | stagger de cards + frameTick | igual | migra |
| `density` | select compact/cozy/comfortable | cozy | alto de fila de peer | igual | migra |
| `layout_mode` | select auto/fixed | auto | `layout.is_auto()`: scroll vs paginado | **se elimina** | elimina |

Motivo de `layout_mode`: era un workaround del layout viejo (el host mide). Con entries de ancho fijo el
modo lo define el entry, no un setting. El default actual (`auto` = scroll) es el comportamiento que se
conserva; nadie que no lo haya cambiado ve diferencia. Se documenta en el PR de back.

## Paneles y entries

| Entry | id | Ancho | Alto | Placement | capture_keys | Estado |
|---|---|---|---|---|---|---|
| `panel_compact.luau` | `b3l0w/net:panel` | 560 | content, max 1000 | attached top_right, open_near_click | Left, Right, Prior, Next | migra |
| `float.luau` | `b3l0w/net:float` | 1180 | content, max 1100 | attached top_right | Left, Right, Prior, Next | migra |
| `widget.luau` | — | — | — | barra | — | migra |
| `service.luau` | `service` | — | — | — | — | migra |

Los dos entries comparten pantalla: el modo se pasa al montar (`open(ctx, mode, width, entry)`).
`panel_mode` sólo decide qué entry abre el widget. Un panel abierto desde el launcher usa el entry abierto.

## Claves de state publicadas

| Clave | Payload | Consumidor | Estado |
|---|---|---|---|
| `b3l0w_net_state` | `{at, phase, local_ip, ts, sun, prefs}` | panel, widget | migra (shape idéntico) |
| `b3l0w_net_status` | `{busy, what, phase, at, tsOk, backend, peersOnline, peersTotal, relayed, sunState, sunOk}` | widget, panel | migra (shape idéntico) |
| `b3l0w_net_request` | `{action, nonce, ...}` | service | migra |
| `b3l0w_net_screen` | `{tab, nonce}` | panel (IPC de pestaña) | migra |
| `b3l0w_net_netcheck` | `{running, at, ok, udp, ipv4, ipv6, mapping, portmap, nearest, captive, derps, err}` | panel | migra |
| `b3l0w_net_ping` | `{ip, state, at, ok, direct, relay, via, latency, detail}` | panel | migra |
| `b3l0w_net_exit_nodes` | `[{id, name}]` | panel (selector) | migra |

`phase`: `idle` \| `loading` \| `ready` \| `error` (misma semántica).

## Acciones IPC

| Acción | Payload | Efecto | Estado |
|---|---|---|---|
| `refresh` | — | poll completo (TS + SUN) | migra |
| `netcheck` | — | `tailscale netcheck` (timeout 25) → `netcheck` key | migra |
| `ping` | `{ip}` | valida IPv4/IPv6/hostname sin `-` inicial; `tailscale ping -c 3` (timeout 10) → `ping` key | migra |
| `reset_failed` | — | sólo con unit `failed`: `reset-failed` + `start`; follow-up a 6 s | migra |
| `open_web` | — | `xdg-open https://<local_ip>:47990` | migra |
| `open_settings` | — | `noctalia.openSettings()` | migra |
| `set_pref` | `{key, value}` | `sudo -n tailscale set -- key=value` (timeout 30) + re-probe | migra |
| `toggle_exit_node` | `{node?}` | set/clear exit-node por **id** del peer | migra |
| `list_exit_nodes` | — | publica peers online en `exit_nodes` | migra |
| `toggle_dns` | — | invierte `accept-dns` | migra |
| `toggle_routes` | — | invierte `accept-routes` | migra |
| `screen` | `{tab}` | IPC de pestaña (`tailscale` \| `sunshine`) | migra |
| desconocida | — | log + `notifyError` (nunca silencio) | migra |

`onIpc(event, payload)` acepta `payload` tabla o string JSON y usa `event` como `action` si falta.
Nonce: se descarta un request con el mismo nonce (contador monotónico por superficie).

## Features — Tailscale

| # | Feature | Fuente | Estado |
|---|---|---|---|
| T1 | backend state (`Running`, `Stopped`, …) | `status --json.BackendState` | migra |
| T2 | self: hostname, MagicDNS sin punto final, IPv4, IPv6, online | `status --json.Self` + `ip -4` | migra |
| T3 | camino del nodo local: directo / relay DERP / desconocido | `Self.CurAddr`/`Self.Relay` | migra |
| T4 | avisos de salud del nodo local | `Self.Health` | migra |
| T5 | copiar IP y copiar MagicDNS | clipboard local del panel | migra |
| T6 | netcheck bajo demanda: UDP, IPv4, IPv6, mapping, portmap, DERP más cercano, captive portal, lista DERP | `tailscale netcheck` | migra |
| T7 | estados de netcheck: corriendo / error / reporte; un `running` vencido cae al último reporte | `netcheck` key | migra (frescura con `tokens.time.netcheckFresh`) |
| T8 | pares ordenados online primero, luego por nombre | `Peer` map | migra |
| T9 | fila de peer: nombre, OS, IPv4, visto, relay/directo/sin camino, online, ping, copiar IP | `Peer.*` | migra |
| T10 | resultado de ping inline (pong ms vía / pinging / fail detail) | `ping` key | migra |
| T11 | banner de relay con conteo y explicación | `counts.relayed` | migra |
| T12 | cabecera de pares con conteo y fuente (`status --json`); el conteo online/total es el mismo que el de la métrica | snapshot + `screen.peerCounts` | migra (una sola fuente) |
| T13 | paginación de pares en modo fijo; scroll en auto | `layout_mode` | migra (por modo, no por setting) |
| T14 | vacío: tailnet sin pares | snapshot | migra |
| T15 | preferencias: accept-dns, accept-routes, shields-up (toggle), exit-node (set/clear), advertised routes (sólo lectura) | `tailscale get --json` | migra |
| T16 | selector de exit node con peers online | snapshot peers | migra |
| T17 | copiar diagnóstico completo | panel | migra |
| T18 | nota de sólo lectura | panel | migra |

## Features — Sunshine

| # | Feature | Fuente | Estado |
|---|---|---|---|
| S1 | unit, substate, NRestarts | `systemctl --user` | migra |
| S2 | puertos 47984/47989/47990/48010: conteo y lista | `ss -tln` | migra |
| S3 | HTTP del panel web (401/307 = sano), traducido con su sentido y nunca crudo | `curl` | migra (texto, no código) |
| S4 | abrir panel web (única acción que abre un proceso, vía service) | `xdg-open` | migra |
| S5 | copiar URL del panel | panel | migra |
| S6 | fix `reset-failed` + `start` sólo en `failed`, confirmación en dos pasos | service | migra |
| S7 | encoder detectado H.264/HEVC + kind; encoder de conf; aviso nvenc/vulkan | log + conf | migra |
| S8 | última sesión: conectado, terminada, cerrada por, edad; cruce con conexiones ESTABLISHED | log + `ss -tn state established` | migra |
| S9 | config: capture, output_name, outputs; avisos capture/output/encoder/ports/http/state | conf + `umbriel outputs` | migra |
| S10 | nota de no-touch | panel | migra |

## Widget

| # | Feature | Estado |
|---|---|---|
| W1 | glyph según estado: offline / failed / relayed / active / idle | migra |
| W2 | color de glyph por rol | migra |
| W3 | texto = pares online con `show_label`; `off` si offline | migra |
| W4 | `hide_when_offline` → `setVisible(false)` | migra |
| W5 | tooltip por filas: ts, sun, relay, relay local, salud, sin cliente, busy, hint | migra |
| W6 | click izq abre el entry de `panel_mode`; click der = refresh | migra |
| W7 | `update()` + intervalo de 60 s como red de seguridad | migra |

## Service (back)

| # | Feature | Estado |
|---|---|---|
| B1 | TS en un proceso (`status --json` + `ip -4`) | migra (comando verbatim) |
| B2 | SUN en un proceso (unit, puertos, established, http, conf, outputs, localip, prefs, serve, log filtrado) | migra (comando verbatim) |
| B3 | prefs de Tailscale via `tailscale get --json` dentro del probe SUN | migra |
| B4 | snapshot `snapshot.json` v1 al arrancar (panel abre con datos) | migra |
| B5 | cola de trabajos: nunca descarta un pedido con el service ocupado | migra |
| B6 | nonce dedupe | migra |
| B7 | follow-up de Sunshine a 6 s tras `reset-failed` (ExecStartPre duerme 5) | migra |
| B8 | `setUpdateInterval(1000)` + poll por `refresh_seconds` | migra |
| B9 | `onEnable` publica y poll; `onConfigChanged` publica | migra |
| B10 | guard `commandExists("tailscale")` → error visible | migra |
| B11 | validación de destino de ping (IPv4, IPv6, hostname sin `-`) | migra |
| B12 | `quote` de argumentos de shell y `clampDetail` 160 | migra |
| B13 | `local_ip` desde `ip -4` para la URL del panel | migra |
| B14 | `onSuspend`/`onResume` (API 48) | **nuevo** → mejora |
| B15 | log de una línea por poll | migra |

## Persistencia

| Archivo | Shape | Estado |
|---|---|---|
| `snapshot.json` | `{version:1, at, ts, sun, local_ip}` en `pluginDataDir()` | migra (mismo shape/versión) |

Sin secretos: el plugin no lee ni escribe credenciales. `tailscale set` usa `sudo -n` (NOPASSWD), no guarda nada.

## i18n

Hoy: `translations/{en,es}.json` anidados (~150 hojas), con claves duplicadas
(`panel.ts.conn_direct` y `panel.conn_direct`). Destino: **objetos planos** con claves completas y paridad
exacta en/es. Los strings se conservan; se eliminan sólo las claves duplicadas/muertas.

## Invariantes de producto (no negociables)

1. **Ninguna acción para, deshabilita ni reinicia un servicio.** Se muestra como texto.
2. El único write sobre un unit es `reset-failed` + `start` con el unit en `failed` (no hay sesión que cortar).
3. El panel no lanza procesos: copiar, cerrar, abrir settings van por state/service.
4. El service es el único dueño de procesos, snapshot y publicación.
5. La raíz del panel no lleva `fill` ni `width` (el host dibuja la superficie).
6. El service publica aunque el panel esté cerrado; cada superficie tiene su `state.watch`.

## Código muerto detectado (se elimina en el bloque que lo toca)

| Hallazgo | Evidencia | Bloque |
|---|---|---|
| `onFrameTick` global en `panel.luau` (además de `M.frameTick`) | el entry llama `app.frameTick`; el global nunca se invoca | 2 |
| `serve=` en `SUN_CMD` | `sun.parse` no lee `kv.serve` | 2 (o 3) |
| `S.feedback` en `service.luau` | se escribe en `setPref`, `publish()` no lo incluye | 1 (se publica en status) |
| `EXIT_NODES_KEY` publicado | el panel arma el selector desde `ts.peers` | se conserva (fila arriba) |
| `glyphName()` duplicado en panel y widget | misma lógica | 2 |

## Notas de migración

- `theme.dim()` usa `outline` (retirado en API 43): pasa a `outline_variant` en el bloque 3; en el bloque 1
  se conserva el comportamiento para que la captura de paridad sea idéntica.
- `lib/layout.luau` expone `M.row(number)`; el helper de fila del template se llamará `M.hrow` para no
  colisionar. `M.scroll` mantiene el orden `(children, opts)` del template.
- La API sube a 56 en el bloque 1 porque `onSuspend/onResume` requieren ≥48 y la familia apunta a 56.
