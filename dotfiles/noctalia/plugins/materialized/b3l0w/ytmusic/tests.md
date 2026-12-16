# tests.md — suite del front de `b3l0w/ytmusic`

## Cómo correr

```bash
bash ytmusic/tests/run.sh
```

Un solo comando: i18n, compilación de los `.luau` y los cuatro chunks. La
última línea es el veredicto; el exit es 0 sólo si todos pasan.

## Chunks

| Chunk | Checks | Qué cubre |
|---|---:|---|
| `pure` | 33 | `panel_size` (anchos, cromo, página), claves, `format`, `workarea`, nonce. |
| `service` | 43 | argv exactos del CLI, publicación de estado, dedupe de nonces, cola de tareas, `onIpc`, `onExit`, polling. |
| `shell` | 34 | Geometría del contrato (root/body/header/tabs/controls), 4 tabs, sidebar de 8, cola página 2, biblioteca, discover, input por `query`. |
| `entries` | 145 | Superficies `mini`/`widget`, estados del kit, nonces, `state.get`, autoplay sin sesión, búsqueda, refresco y geometría. |

## Matriz adversarial (`tests/spec_adversarial.luau`)

| Área | Casos | Contrato |
|---|---|---|
| Mini | nonce `m` + contador, título/artista, "Nada sonando", portada real/placeholder, scrubber por `playing/starting`, expandir con `openPanel`, reloj. | El mini no lanza procesos y no depende del texto del título para decidir si hay pista. |
| Widget | nonce `w`, `panel_mode` → `prefs.panel_id`, tooltip i18n, `show_label`, glyph. | El click abre el entry configurado, no el mini fijo. |
| Estados | carga, error (glyph `alert-circle`, danger), vacío, vacío de cola (`queue_empty`, reintento `queue`). | El error se distingue del vacío y el reintento apunta a la acción correcta. |
| Nonces | contador por superficie, prefijos distintos, dedupe `A, B, A` con ventana de 32. | Dos superficies no se pisan; un nonce repetido no ejecuta dos veces. |
| `state.get` | discover/offline/library/settings sin clave nil; `feedTable` devuelve `{ items = {} }`. | Ninguna vista llama `state.get(nil)`. |
| Autoplay | sin sesión: `ended` → `next` → `radio` → `ended` produce dos avances. | La bandera `S.advancing` no queda pegada. |
| Búsqueda | watcher por `value.query`; el título decorado no reescribe el input. | El input conserva lo tipeado. |
| Refresco | mapa por vista; `enabled = false` en biblioteca/ajustes/discover/offline. | No se manda una acción inexistente. |
| Geometría | `rowHeight` de `panel_size`, `feedGap`, `tokens.layout.miniCover`. | Una sola fuente para alto de fila, gap y portada. |

## Hallazgos de la pasada adversarial (2026-12-07)

| ID | Hallazgo | Fix | Estado |
|---|---|---|---|
| T1 | `prefs.panel_id` leía `keys.M.panel`; el módulo `keys` devuelve `M` directo, así que `keys.M` es nil y el click del widget reventaba en el host. | `keys.panel[mode]` | ARREGLADO (`lib/prefs.luau`) |
| T2 | El reloj del mini era propio: 3723 s mostraba `62:03` en vez de `1:02:03`. | El mini usa `format.clock`, el mismo del panel. | ARREGLADO (`mini.luau`) |
| T3 | El test del nonce del mini usaba el patrón `":%d+:(%a+):%d+$"`, que nunca matchea `<ms>:m:<n>`. | `"^%d+:(%a+):%d+$"` | TEST CORREGIDO |
| T4 | Ídem para el widget (dos ocurrencias). | `"^%d+:(%a+):%d+$"` | TEST CORREGIDO |

T1 y T2 son bugs de producción que la suite base no veía: el click del widget no
se ejercitaba y el reloj del mini no tenía test de pistas largas.

## Cobertura que falta

- El host real sigue sin test automatizado: las capturas de
  `docs/plans/evidence/` son la verificación visual.
- `service.luau` (el cableado) sólo se cubre indirectamente por el chunk
  `service`; no hay test de su ciclo `onOpen/onClose`.
