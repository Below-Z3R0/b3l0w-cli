# bugs.md — b3l0w/net

Estado de los hallazgos del bloque back (design system + service) tras el review-loop. Fuentes:
`docs/reviews/bugs-01a.md` (revisor de 01a), `net/tests.md` y `tests/service_regression_spec.luau` (tester
del bloque back). Un hallazgo sin evidencia en un spec no se considera cerrado.

| ID | Dónde | Hallazgo | Sev | Estado | Evidencia |
|---|---|---|---|---|---|
| R01 | `lib/store.luau` (`load`) | `json.decode` sin `pcall`: un `snapshot.json` corrupto tiraba el service | MEDIA | corregido `9d46111` | `store_spec`: decode que lanza → `nil` |
| R02 | `lib/store.luau` (`save`) | `writeFile` devolviendo `nil` se reportaba como guardado | MEDIA | corregido `9d46111` | `store_spec`: nil/false → `false`, true → `true` |
| R03 | `lib/ui.luau` | literales `paddingV = 2` / `gap = 1` | BAJA | aceptado | la plantilla de la familia hace lo mismo; no se inventan tokens para 1-2 px |
| R04 | `lib/ui.luau` | comentarios de bloque multilínea | BAJA | corregido `9d46111` | cada bloque, una línea; el diff sólo toca `--` |
| R05 | `lib/ui.luau` (`closeAction`) | el comentario nombraba `shell.hide buttons`, que no existe | BAJA | corregido `9d46111` | dice `shell.show_close_buttons` |
| S4 | `service.luau` (`runBusy`/`finish`/`update`) | un callback de `runAsync` que nunca llega dejaba `S.busy = true` para siempre y la cola no corría | ALTA | corregido `57adabc` | P1: a los 29 s sigue en vuelo; a los 30 s abre proceso nuevo y corre el encolado |
| S11 | `lib/service/probe.luau` | `json.decode` sin `pcall` en el probe de Tailscale: si el decoder lanzaba, `finish()` no llegaba y se wedgeaba | ALTA | corregido `57adabc` | P4: `ts.err`, `ok = false`, busy liberado |
| S6 | `lib/service/actions.luau` | el validador de ping aceptaba `1.2.3` (IPv6 con puntos) y `999.999.999.999` (octetos sin rango) | MEDIA | corregido `57adabc` | P2: no abre proceso y avisa el error |
| S1-v | `service.luau` (`onIpc`) | payload string ilegible: `json.decode` sin `pcall` propagaba el error fuera del handler | MEDIA | corregido `57adabc` | P3: el handler no propaga; log y no despacha |
| S2 | `service.luau` / `handle.luau` | dedupe por nonce | — | verde | `service_edge_spec` |
| S3 | `service.luau` | cola con busy: nada se descarta | — | verde | `service_edge_spec` |
| S5 | `lib/service/handle.luau` | 12 acciones + desconocida al camino correcto | — | verde | `service_spec` + `service_edge_spec` |
| S7 | `lib/service/actions.luau` | quoting de ping / set_pref | — | verde | `service_edge_spec` |
| S8 | `lib/service/actions.luau` | `reset_failed` sólo con la unit en `failed` | — | verde | `service_edge_spec` |
| S9 | `lib/service/handle.luau` | `toggle_exit_node` usa el id del peer y limpia con `exit-node=` | — | verde | `service_edge_spec` |
| S10 | `lib/service/actions.luau` | `list_exit_nodes` publica sólo online con id | — | verde | `service_edge_spec` |
| S12 | `lib/service/probe.luau` | parseo de Sunshine (kv + `@@LOG`, outputs por coma, prefs, local_ip) | — | verde | `service_edge_spec` con fixture |
| S13 | `lib/store.luau` | decode que lanza, versión distinta, encode nil, writeFile nil | — | verde | `store_spec` |
| S14 | `service.luau` | shapes de `state`/`status` con las claves exactas | — | verde | `service_spec` + `service_edge_spec` |
| S15 | `translations/{en,es}.json` | cobertura de claves (`tr`, `trp`, manifest) con paridad en/es | — | verde | bloque `i18n` de `tests/run.sh` (307 checks) |

## Riesgos residuales (documentados, no bloquean)

- **Callback viejo (BAJA).** La generación impide que cierre el trabajo nuevo, pero el callback tardío
  puede terminar su propia secuencia de probes (abre el de Sunshine); el próximo poll pisa el dato.
- **`SUN_CMD` sin `timeout` de proceso (BAJA).** El watchdog de 30 s cubre el service; el proceso puede
  quedar vivo hasta que el host lo cierre. `TS_CMD` sí lleva `timeout 20` en `tailscale status`.
- **Contrato de `json.decode` (BAJA).** El host no documenta si devuelve `nil, err` o lanza; los dos
  caminos están cubiertos con `pcall`, pero cuál ocurre en producción no se verificó.
- **Claves i18n muertas (BAJA).** El checker detecta 7 claves con prefijo duplicado
  (`settings.settings.layout_mode.*`, `panel.ts.panel.ts.conn_*`); se limpian al aplanar en la fase 2.
- **`R03` (BAJA).** Literales de 1-2 px en `ui`; deuda aceptada.

## Invariantes que no se negocian

- Ningún botón detiene, reinicia ni deshabilita servicios. El único write es `reset-failed` + `start` con
  la unit en `failed` (y la UI lo confirma en dos pasos).
- Ningún secreto se lee ni se publica: el state sólo lleva estado de Tailscale/Sunshine y preferencias.
- El state es in-memory por plugin; `snapshot.json` v1 es la única persistencia y se relee al arrancar.
