# Tests — b3l0w/settings (B1 → B6)

<!-- markdownlint-disable MD013 MD060 -->

## Cómo se corre

```bash
cd /home/b3low-z3r0/Documents/Github/Plugins/branches/settings
bash settings/tests/run.sh
```

Salida esperada: un `TOTAL` por chunk y el resumen `SUITE: 6247 ok, 0 fallas`
y exit 0.
**P8c**: la suite queda en **4566 ok, 0 fallas** (38 chunks): `spec_apps`
(132 checks de parseo `.desktop` y filtro), `spec_structure_page` (select de
`default_scratchpad`, enum select y picker de apps), `spec_keybinds_page`
(paginador: 80 filas recorridas sin repetirse, alto por página, `revealKey`),
`spec_controls` (enum con `values` aunque `schemaControls = false`) y
`spec_service` (IPC `apps` y `scratchpadNames` en la estructura).
**P8b**: la suite queda en **4430 ok, 0 fallas** (37 chunks) con
`spec_labels`, `spec_schema`, `spec_controls` y `spec_page` nuevos; todos usan
`tests/umbriel_fixture.luau` (entradas reales de `umbriel 1.0.0`).
**P2**: tres chunks nuevos (`spec_network_model`, `spec_network_page`,
`spec_service_network`) llevaron la suite de **2484 ok** a **3122 ok, 0 fallas**.
**P8a**: la suite queda en **4261 ok, 0 fallas**.
**B4c**: `spec_actions` (55 checks) cubre el parseo del fixture real del help
(8 acciones, 3 grupos, dos alineaciones, `Usage:`/prosa/pie descartados), el
filtro por nombre/grupo/argumento/descripción, `step`/`at`/`count`/`label` y el
parseo por tramos en tamaños 1/2/3/7/40, que tiene que dar exactamente lo mismo
que el parseo completo. `spec_keybinds_page` suma 40 checks del picker: abrir,
filtrar sin tocar el borrador, Enter sobre el resaltado, fila con argumentos
(deja `spawn ` y el aviso), Escape que cierra el picker y **no** el panel,
flechas + Enter por `onKey`, y el fallback con error del service + Reintentar.

Antes de los chunks el runner corre el gate de espaciado (`OK: spacing`). No hay
specs rojos: los cinco que el
tester pinneó en B3 se cerraron en B3c y sus checks viven en el verde.
El runner sale con código ≠ 0 si algún check falla, si un chunk no compila
o si algún spec no imprime su `TOTAL`. Un spec con fallas ahora imprime su
`TOTAL` y el `SUITE` rojo: antes el `set -e` mataba el runner en el `error()`
final del spec y el veredicto no se veía.

## Qué hace el runner

`tests/run.sh` arma los chunks verdes en `settings/.test/`
(se borra al salir):

| Chunk | Módulos inlineados | Spec |
|---|---|---|
| `spec_home` | `keys`, `tokens`, `theme`, `layout`, `ui` (`kit`), `prefs`, `home`, los cinco de `umbriel/`, `screen` + `targets.luau` generado de `local TARGETS` | `home_cards_spec.luau` |
| `spec_umbriel` | los mismos sin `targets` | `umbriel_page_spec.luau` |
| `spec_structures` | sólo `umbriel/structures` (módulo puro, sin host) | `structures_spec.luau` |
| `spec_b3_edge` | sólo `umbriel/structures` | `b3_edge_spec.luau` (bordes del tester) |
| `spec_structure_page` | los mismos de `spec_umbriel` | `structure_page_spec.luau` |
| `spec_service` | `keys`, `umbriel/schema`, `umbriel/structures` y `service.luau` inlineado como entry (globals `update`/`onIpc`/`onExit` y sus locales visibles al spec) | `service_spec.luau` |
| `spec_presets_page` | `tokens`, `theme`, `layout`, `ui` (`kit`), `umbriel/presets`, `presets_page` | `presets_page_spec.luau` |
| `spec_keybinds` | sólo `umbriel/keybinds` | `keybinds_spec.luau` |
| `spec_keybinds_page` | los de `spec_umbriel` + `umbriel/keybinds`, `umbriel/chord`, `umbriel/actions`, `umbriel/keybinds_page`, `screen` | `keybinds_page_spec.luau` (incluye el picker B4c) |
| `spec_actions` | sólo `umbriel/actions` (módulo puro) | `actions_spec.luau` (parseo del help real, filtro y parseo por tramos) |
| `spec_presets` | sólo `umbriel/presets` | `presets_spec.luau` |
| `spec_backups` | sólo `umbriel/backups` | `backups_spec.luau` |
| `spec_backups_page` | `tokens`, `theme`, `layout`, `ui` (`kit`), `umbriel/backups`, `backups_page` | `backups_page_spec.luau` |
| `spec_trial_banner` | los de `spec_umbriel` + `screen` | `trial_banner_spec.luau` (banner global) |
| `spec_spacing` | `tokens`, `theme`, `ui` (`kit`): design system sin páginas | `spacing_spec.luau` |
| `spec_network_model` | sólo `network_model` (módulo puro, sin host) | `network_model_spec.luau` (parseo de `nmcli`, `bluetoothctl`, `rfkill` y `systemctl` con las salidas reales medidas + validaciones) |
| `spec_network_page` | los de `spec_umbriel` + `network_model`, `network_page`, `screen` | `network_page_spec.luau` (pestañas, input enmascarado, pedidos y firewall read-only) |
| `spec_service_network` | `keys`, `network_model` y `service.luau` inlineado como entry | `service_network_spec.luau` (allowlist, argv, timeouts, contraseña por archivo, firewall por terminal) |

1. `tests/host_stub.luau`: host falso con `ui.*` genérico, `panel.render` que
   captura el árbol, `noctalia.state` con `values`/`config`/`sent`/`watch`,
   `fire(key, value)`, `noctalia.tr` con sustitución de `{placeholder}`, un
   reloj (`clock.now` para `nowMs()` y `intervals` para `setUpdateInterval`, que
   usa el trial) y un `runAsync` que registra cada comando en `commands` y
   devuelve la respuesta sembrada con `reply_run` / `reply_decode`. `encodedValues`
   guarda el último valor que pasó por `json.encode` (el stub no serializa de
   verdad: el texto de una tabla siempre es `{}`).
2. Cada módulo de `lib/` **inlineado** en una función: se le quitan los
   `require("./x.luau")` (el CLI de Luau no los resuelve) y se expone como global
   con el nombre que usa el código (`keys`, `tokens`, `theme`, `layout`, `kit`,
   `prefs`, `home`, `umbSchema`, `umbStructures`, `umbControls`, `umbPage`,
   `structPage`, `screen`).

Por qué no se `require`an los módulos: el host de Noctalia exige
`require("./x.luau")` con extensión y aísla las globales por VM; el arnés prueba
render y lógica, no la resolución de `require` del host (esa se prueba con la
captura real).

## P8a — tienda real, terminales con `--hold` y firewall veraz

- `spec_store` (`store_spec.luau`): el catálogo se lee por la clave real de
  cada categoría (`programs`, `plugins`, `services`, `profiles`), el `id` de
  un plugin es `autor/nombre`, la versión del plugin es la **instalada**, el
  estado de los servicios es el detalle y los perfiles de sistema no se
  instalan. También `validName` por tipo (`validNameFor`).
- `spec_service_store` (`service_store_spec.luau`): la mutación manda **tipo**
  e **id** con `--yes` (`catalog install <kind> <id> --yes`), un plugin se
  muta por su id con barra, `system` no se instala, la terminal abre
  `kitty --hold -e` y al cerrarse **se relee** el catálogo.
- `spec_service_network` (`service_network_spec.luau`): el firewall lee
  `/etc/ufw/ufw.conf` (`ENABLED=yes|no`) además de la unidad; con `ENABLED=no`
  el estado es `inactive` aunque la unidad diga `active`; la terminal abre
  `kitty --hold -e`.
- `spec_service_tailscale` / `spec_service_sunshine`: la terminal usa
  `kitty --hold -e` (con argv de 5 y 7 elementos).
- `spec_store_page`: un plugin se selecciona y se pide por su **id**, con el
  nombre visible aparte; `spec_network_page` muestra el chip de arranque.

## P8b — UX de la pagina de Umbriel

- `spec_labels` (29): label/group/full es/en con el diccionario, fallback
  humanizado, `[]` limpiado, `domainKey`, descripciones y que ninguna etiqueta
  principal tenga puntos.
- `spec_schema` (34): sobre el fixture REAL, `M.build` copia
  `format/values/default/type/group`, `animation.groups` preserva orden,
  `groupOf` y busqueda por etiqueta es/en, grupo, descripcion y clave.
- `spec_controls` (59): un check por control — select enum/`accel_profile`,
  colorPicker con `alpha`/`inputs=full`/normalizacion `#RGB/#RGBA/#RRGGBB(AA)`,
  curve select sin duplicados + actual, effect select con `(ninguno)` +
  actual, slider, input numerico/texto/regex/path/pci/output_mode, toggle,
  action (`Elegir…` + picker) y chord (normalizacion + rechazo), y que
  `schemaControls = false` conserve el input de estructuras.
- `spec_page` (47): render completo con el fixture real —labels, clave como
  detalle, encabezados de grupo, breadcrumb, selects/colorPicker/slider/toggle,
  busqueda por etiqueta en/es/grupo, picker de acciones (filtrar, elegir,
  escribir a mano) y volver a la home.
- `spec_umbriel` actualizado: color ahora dibuja `colorPicker` (normaliza al
  soltar) en vez del input de texto.

## Cobertura

### Home y shell (89 checks)

- `home.build` devuelve 11 tarjetas, ids únicos, iconos y textos traducidos.
- Todo `target` de la home existe en la allowlist del service y no hay
  duplicados; la allowlist tiene 10 entradas.
- Render con `doctor` sembrado (backend listo): raíz con `width=1076`,
  `height=676`, sin `fill`; 10 tarjetas dibujadas; cabecera, chip de versión y
  pie.
- Click de tarjeta: publica exactamente un pedido en `b3l0w_settings_request`
  con `action="open"`, `target` y `nonce`; el panel no lanza procesos.
- Tarjeta de Umbriel: abre la página, publica un pedido `schema`, muestra el
  estado de carga y el botón de volver repinta la home.
- `show_status = false` apaga el chip sin perder tarjetas.
- Backend ausente (`available=false`): se dibuja "Backend no instalado" y la
  home sigue completa.
- Compuerta: con el panel cerrado el watcher no repinta; al reabrir vuelve a la
  home.

### Página de Umbriel (105 checks)

- Índice puro: agrupación por primer segmento, orden alfabético de dominios y de
  claves, counts por dominio, tipo/valor/default/rango (min/max del schema),
  `domainOf`/`domainLabelKey`/`isTemplate`/`isModified`/`clampMode`.
- Formato de valores: bool, `nil` (`—`), entero, float recortado, string vacío.
- `keySet`/`defaults` (la base de la validación del service) y las 4 claves sin
  default del fixture.
- Búsqueda case-insensitive, filtros `modified`/`orphan`, índice vacío y
  snapshot ausente sin romper.
- Controles: `hasRange`, `step` (1 en int, 1/100 del rango en float), toggle
  (escribe al cambiar), slider (no escribe durante el arrastre y sí en
  `onDragEnd`), input (escribe en `onSubmit`), plantilla sin control, número
  inválido que avisa en lugar de escribir.
- Render con el fixture: 4 dominios en la sidebar con label fallback al id,
  contador, búsqueda y los tres filtros en la cabecera, filas del dominio
  activo (paginadas de a 13), badge del archivo de origen, reset solo cuando hay default, set de
  toggle/slider/reset publicados con la clave correcta, búsqueda, filtros,
  plantilla con badge y sin controles, error del backend en franja, estados
  `loading`/`error`/vacío, reintento y compuerta de panel cerrado.

### Estructuras (98 checks)

- Raíces: las siete del bloque en orden, cuatro `array` y tres `map`; una raíz
  ausente del schema se omite, `keybinds`/`input.device`/`animation.springs`
  quedan afuera y `rootById` ignora ids desconocidos.
- Clave-plantilla → raíz: `window_rule`, `window_rule[]`,
  `window_rule[].match.app_id`, `output.<name>.scale`, `effects.pool.<name>.kind`;
  `workspaces.foo` no abre `workspace` y una clave suelta no abre nada.
- Campos: path relativo, tipos, `values`, `min`/`max`, `default`, `format`,
  grupo por primer segmento, orden del schema, clave `base + path`, base
  `root[]`/`root.<name>`, tablas intermedias excluidas, sin schema = sin campos.
- Valor efectivo: default cuando el campo falta, valor del item cuando existe,
  anidado con default, `getPath`/`setPath` (crear intermedios y borrar con nil).
- Coerción: int (recorta decimales, rechaza texto), float, bool, `int_or_string`,
  `string_or_string_array` (escalar vs lista), `string_array`, vacío = desmarcar.
- Rangos y enum (B3c): un `float`/`int` fuera de `min`/`max` se clampea al borde
  (también el número ya tipado que llega del slider), un `int` se clampea a
  entero aunque el borde no lo sea, sin rango el número queda tal cual, `inf`,
  `-inf` y `nan` se rechazan, y un `enum` acepta solo sus `values` (fuera de la
  lista es `nil, false`); sin `values` el texto pasa libre. Un check fija que el
  módulo **no filtra globals** a la VM compartida (`type(base) == "nil"`).
- Items: array por índice y mapa por clave ordenada (ignora valores no-tabla),
  labels `name` → `match.app_id` → índice, count, `itemAt`, defaults al crear,
  agregar (array y mapa con claves únicas `item`, `item2`) sin mutar el original,
  `put`/`remove`/`rename` (misma clave, duplicada, vacía, array).
- Preservación: editar un item conserva la clave desconocida; el borrador es
  copia profunda y `format` de listas/bool/nil es el seed del input.

### Editor de estructuras (109 checks)

- Entrada desde B2: la fila plantilla de Umbriel tiene el botón `Abrir`,
  publica `{ action = "structure", root }` con la raíz correcta y muestra el
  estado de carga antes de la respuesta.
- Cabecera y columnas: título, contador de items, selector con las siete raíces,
  raíz activa, lista por `name`/`match.app_id`, formulario con la clave del
  campo, grupos por tabla y `general`, defaults visibles (toggle marcado, enum
  con `center`), arrays como input de texto, sin aviso de cambios al abrir.
- Borrador: editar un input no publica nada, aparece `Cambios sin guardar` y
  `Guardar` se habilita; un número inválido avisa en la cabecera y no rompe.
- Guardar: publica `save-structure` con la raíz y el bloque completo (2 items),
  aplica el campo editado y el número válido, preserva la clave desconocida y
  no toca el otro item.
- Agregar/borrar: agregar suma un item local con defaults y marca cambios sin
  escribir; borrar pide confirmación (primer click no escribe) y el segundo
  publica `delete-item` con el bloque sin el item; la relectura deja la lista
  en 2.
- Raíz de mapa: lista por claves ordenadas, campo `Nombre` con la clave,
  renombrar marca cambios y el guardado escribe la clave nueva sin la vieja y
  conserva el otro item.
- Error del backend en la cabecera, estado `error` con reintento que vuelve a
  pedir la raíz, volver a Umbriel, botón `Estructuras` de la cabecera, `nav`
  por IPC a `structure`, y compuerta de panel cerrado.
- Trial (B3b): el banner `st:trial` aparece sólo en `output`, trae `Keep`/`Go back`
  y no tapa `Guardar`/`Borrar`; su alto se descuenta del formulario
  (`trialH + gap`); un trial de otra raíz no se dibuja; `Keep` publica
  `trial-keep` y `Go back` publica `trial-revert`; el borde del banner es
  `theme.alpha(theme.warnRole(), 0.4)` — un rol de color, no el tono `warn`
  (B3c).
- Descarte (B3b): con el borrador sucio, cambiar de raíz no navega y abre
  `st:discard-view`; `Cancelar` conserva el valor editado y el aviso;
  `Descartar` publica `structure` con la raíz nueva y limpia el aviso; el mismo
  flujo al cambiar de item deja el borrador del item elegido.
- Salir con cambios (B3c): con el borrador sucio, `st:back` abre el pedido de
  descarte y no repinta Umbriel hasta confirmar; `Cancelar` sigue en el editor
  con el valor editado y el aviso; `Descartar` vuelve a Umbriel reusando el
  índice cacheado (`schema`, sin pedir la estructura de nuevo). El close del
  panel (`st:close`) pregunta igual y `Cancelar` no cierra.
- Contador: `1 item` usa `countOne` y dos items usan `count`.

### Service (157 checks)

- `keys.actions` y la tabla `ACTIONS` tienen las mismas 11 acciones (incluye
  `trial-keep` y `trial-revert`).
- Ningún `argv` usa `sh`/`bash`; el arranque sondea `b3l0w settings doctor`.
- `schema` lanza `schema` + `snapshot`, publica `status="ready"`, `total`, el
  orden de dominios y los groups; con la VM cacheada no relanza procesos.
- `set` manda `{ bin, settings, umbriel, set, key, json }` con el valor
  codificado y después re-lee el snapshot; una clave fuera del snapshot y una
  plantilla no se escriben; un `set` rechazado publica el mensaje sin vaciar la
  lista.
- `reset` escribe el `default` del schema tomado del snapshot del service; una
  clave sin default no dispara nada.
- Nonce repetido, acción desconocida, `open` con target válido e inválido.
- `nav` por IPC: valida la página, recorta la búsqueda a 64 caracteres y
  publica `b3l0w_settings_nav`; `open {"target":"umbriel"}` navega sin lanzar
  procesos.
- Estructuras: `structure` lanza `get <root>` como argv separado y publica
  raíz, forma, raíces y campos; una raíz sin escribir (`clave desconocida o sin
  valor`) publica la raíz vacía, no un error; una raíz desconocida no lanza
  procesos; `save-structure` hace `set <root> <json>` y después re-lee;
  `delete-item` escribe el bloque sin el item; un `set` rechazado no re-lee y
  publica el mensaje; ninguna estructura usa `sh`/`bash`.
- Array vacío (B3b): borrar el último item de una raíz `array` manda `[]` sin
  pasar por `json.encode`; un mapa vacío manda `{}`.
- Trial (B3b): guardar `window_rule` no abre trial y deja el tick largo; guardar
  `output` publica `trial = { root, seconds = 15 }` y pide
  `setUpdateInterval(1000)`; el tick republica el restante (`9` a los 6 s) sin
  lanzar procesos; `Keep` no escribe y vuelve al tick largo; `Go back` hace
  `set output` con el bloque previo (`encodedValues`) y re-lee; al vencer
  `update()` restaura solo; un `set` fallido no abre trial; `trial-keep` por IPC
  con payload vacío (`""`) también funciona.

## Gates del runner (además de los specs)

- `plugin.toml`: `plugin_api = 56`, panel `width = 1100` y `height = 700`.
- i18n: paridad exacta en/es, las 20 claves de tarjeta, al menos 12 labels de
  `umbriel.domain.*`, las claves de la página (`filter.*`, `badge.*`,
  `loading.title`, `empty.title`, `error.*`), las claves del editor
  (`structure.title/save/add/delete/deleteConfirm/dirty/count/countOne/open`,
  `structure.trial.*`, `structure.discard.*`) y los siete labels
  `umbriel.structure.label.*`.
- Ningún literal citado con claves de Umbriel hardcodeadas en
  `lib/umbriel/*.luau` (`"appearance.`, `"window_rule`, `"layer_rule`,
  `"input.device`, `"scratchpad`). `structures.luau` queda fuera del gate: es el
  módulo de alcance (raíces), no una página, y sus campos salen del schema.
- `local TARGETS` de `service.luau` parseable (si desaparece, el runner corta).
- **Espaciado**: `check_spacing.py` de la skill corre antes de los chunks y falla
  (`FAIL <archivo>:<línea>: gap = N`) si una página de `lib/` fija `gap`,
  `padding`, `margin` o una variante con número. El design system
  (`tokens.luau`, `layout.luau`, `ui.luau`) queda excluido: ahí viven los
  números. Probado inyectando un `gap = 2` en una copia: el gate sale con 1 y
  nombra el archivo y la línea.

El `WARN` de claves no usadas de `check_i18n.py` es un falso positivo: el código
llama `T(...)` por alias y las claves dinámicas no se ven. El exit es 0.

## Verificación manual (wayland-1)

- Home (B1): 5 aperturas/cierres + 45 s abierto, plugin `enabled`, 0 errores
  nuevos en el log, captura oscura y clara revisadas.
- Página de Umbriel (B2): home → Umbriel → dominio → búsqueda → filtro →
  volver, 5 aperturas/cierres + 45 s con el panel abierto, log sin errores
  nuevos y captura `/tmp/settings-umbriel-final2.png` revisada con
  `vision_analyze`.
- Editor de estructuras (B3a): home → Umbriel → plantilla → editor, cambio de
  raíz, edición de un campo, alta y baja de un item y guardado contra una copia
  temporal de la config (`B3L0W_SETTINGS_UMBRIEL_DIR`/XDG de la sesión), con
  captura `/tmp/settings-structures.png` revisada y log sin errores nuevos.
  Como en B1/B2, el click real en headless no está verificado (ver `bugs.md`).
- Trial de outputs (B3b): con el plugin servido desde el worktree (`source path`)
  y `HOME` apuntando a una copia temporal de `~/.config/umbriel`, se guardó la
  raíz `output` por IPC (`save-structure` con `scale` 2.5), se vio el banner
  "Trial: 15 s · 14 s left" con `Keep`/`Go back` (captura
  `/tmp/settings-trial.png`), `Keep` dejó el valor, un segundo guardado (3.5) con
  `Go back` lo restauró a 2.5 y el vencimiento de 15 s restauró solo
  (`trial de output vencido, se restaura`). La config real del usuario quedó
  intacta (md5 del `config.toml` igual antes y después).



## P8c — scratchpads con picker y keybinds paginados

- `spec_apps` (`apps_spec.luau`, 132 checks): `Name` (sin variantes locales),
  `Exec` sin códigos de campo (incluido `%%`), exclusiones
  `Hidden`/`NoDisplay`/`Type != Application`, sin `Exec`, `Name` ausente usa
  id, secciones ajenas, dedupe por comando, orden por nombre, tope 400, archivo
  largo, filtro multi-término, `at`/`step`/`label`.
- `spec_structure_page` (+36 checks): select de `default_scratchpad` con
  `(ninguno)`, `default`, `terminal`, `notes`; valor desconocido `ghost` se
  agrega y queda seleccionado; `(ninguno)` limpia; enums `layout.mode` y
  `default_position.anchor` son select; `spawn_when_empty` tiene input+botón
  Elegir, picker con carga, buscar, vacío, elegir escribe el comando y guardar
  lo publica, Escape/Enter.
- `spec_keybinds_page` (+20 checks): paginador con 80 atajos, Anterior/Siguiente
  según página, alto de cada página <= viewport, sin encabezados huérfanos,
  `revealKey` sigue a la selección, todas las filas alcanzables y sin repetir.
- `spec_controls`: `schemaControls = false` usa select para enum con `values`,
  conserva input para string/action.
- `spec_service`: `structure` de `window_rule` lee además `get scratchpad` y
  publica `scratchpadNames`; acción `apps` lista `.desktop` de sistema y
  usuario, ordena, quita `%u`/`%F` y excluye `NoDisplay`.
- `host_stub` agrega `listDir` derivado de los archivos sembrados.

## P2 — Red (wifi, bluetooth, firewall)

Tres chunks nuevos; la suite pasa de **2484 ok** a **3122 ok, 0 fallas**
(medido: `SUITE: 3122 ok, 0 fallas`).

### Qué cubren

- **`spec_network_model` (57 checks)**: modelo puro, sin host.
  - El parseo de la salida **real** de `nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY
    device wifi list` (`" :Fides:85:WPA2 WPA3"`, `"*:Fides:57:WPA2 WPA3"`,
    `"::69:"`): una red por SSID, la activa marcada, la mejor señal, el SSID
    oculto descartado y el SSID con dos puntos desarmado (`Cafe\: Sur`).
  - `nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device status`: el dispositivo
    wifi conectado y su conexión (`wlan0` / `Fides`).
  - `bluetoothctl devices` y `bluetoothctl info <MAC>` (los pares con sangria
    y los flags `yes`/`no`).
  - `rfkill list`: los ids, el bloqueo soft/hard y `rfkillBlocked`.
  - `systemctl is-active ufw`: `active` / `inactive` / `failed` y el estado
    del firewall; los tres verbos y cuáles piden root.
  - Las validaciones que el service aplica **antes** de armar un argv: SSID
    (largo, con salto, con NUL), MAC (formato y dígitos), device (punto y
    coma), el `key-mgmt` de cada tipo de cifrado y las barras de señal.
- **`spec_network_page` (50 checks)**: la página dibujada en el arnés.
  - La tarjeta **Red** de la home abre la página y publica `network` (sin
    lanzar procesos desde el panel).
  - Las tres pestañas (Wifi / Bluetooth / Firewall) y el cambio de sección.
  - La red activa, la red abierta (chip "Abierta") y la red con clave.
  - **La contraseña**: el input va `password = true` y arranca vacío; al
    enviar, el pedido lleva `ssid` y `password` **una sola vez**, el input se
    **recrea** (nonce nuevo) y queda **vacío**; una red abierta se conecta sin
    pedir contraseña.
  - El firewall: los tres botones publican `firewall-terminal` con el verbo, y
    **ningún** pedido lleva `sudo`, `ufw` ni un argv.
  - Las acciones de bluetooth (`bt-connect`, `bt-forget`, `bt-scan`) con la
    dirección; el estado de carga y el de error.
- **`spec_service_network` (485 checks)**: el service con el stub de host.
  - El contrato de acciones: las once de Red están en `keys.actions` y en la
    tabla `ACTIONS` del service, y `TARGETS.network` es una página local.
  - La lectura del estado: **cinco** comandos (los cinco medidos) con timeout
    de **5 s**, y el estado publicado (redes, dispositivo, dispositivos
    bluetooth, firewall) **sin contraseña**.
  - La **allowlist**: ningún comando de red puede ser `sh`/`bash` ni llevar
    `sudo`/`pacman`/`docker`; el binario tiene que estar en `NET_BINS`.
  - `wifi-scan`: el rescan y la relectura, con timeout de 15 s.
  - `wifi-connect` **abierta**: `nmcli device wifi connect <ssid>`, con el SSID
    como argumento y sin contraseña.
  - `wifi-connect` **con clave**: se escribe un archivo (0600, en el data dir)
    con el formato de `nmcli` (`802-11-wireless-security.psk:<secreto>`), el
    comando es `nmcli connection up <perfil> passwd-file <archivo>` y **la
    contraseña no aparece en ningún argv**; el archivo se borra al terminar.
    Un SSID o una contraseña inválidos no lanzan ningún proceso.
  - `wifi-disconnect`: `nmcli device disconnect <ifname>`.
  - Bluetooth: `scan on` + `scan off`, `connect`/`pair`/`forget` con la MAC
    validada, `info` del dispositivo, y una MAC inválida que no lanza nada.
  - Firewall: `firewall-status` lee `systemctl is-active ufw` y **no** ejecuta
    `ufw`; `firewall-terminal` abre kitty y **no** ejecuta `ufw` ni `sudo`; un
    verbo fuera de la allowlist no abre nada.

### Verificación manual (wayland-1, sesión aislada)

- El plugin se sirvió desde el worktree (`plugins source add p2 path
  <worktree>`) y se abrió por IPC (`nav {"page":"network","section":"…"}`).
- **Wifi**: se ven las redes reales (`Fides` activa con `WPA2 WPA3` y el botón
  **Desconectar**; las demás con `WPA2` y **Conectar**), el dispositivo
  (`wlan0`) y el botón **Escanear**; captura `/tmp/p2-red.png` revisada.
- **Bluetooth**: los tres dispositivos reales (`Cubitt Headphones`,
  `HP H23C Earbuds`, `T09`) con su MAC y los botones Conectar / Desconectar /
  Emparejar / Olvidar; captura `/tmp/p2-red-bt.png` revisada.
- **Firewall**: el chip **Active**, el aviso de que las reglas necesitan root y
  los tres botones de terminal; captura `/tmp/p2-red-fw.png` revisada.
- A **1280x720** (`/tmp/p2-red-720.png`) el panel entra con las filas y los
  botones visibles; a 1920x1080 se ve entero.
- **La red real quedó intacta**: `wlan0:wifi:connected:Fides` antes y después
  de la sesión, y ningún perfil de prueba quedó en NetworkManager.
- Click real en headless: no verificado (mismo límite que B1–B7).

## P1 — huecos del Settings nativo

Dos chunks nuevos; la suite pasa de **2349 ok** a **2484 ok, 0 fallas**.

- `noctalia_spec.luau` (82 checks, verde): modelo puro. Cuatro secciones y su
  orden; `keysFor` por sección (backdrop 3, brillo 1, shell 4, plantillas 0);
  allowlist de escritura (`backdrop.*` de solo lectura,
  `brightness.ignore_mmids` y `shell.*` editables, `theme.templates.user.*`
  editable y un campo de plantilla desconocido **no**); G4 pide confirmación y
  el resto no; `kindOf` por clave fija y por campo de plantilla;
  `splitTemplateKey`; `parseList` con tabla JSON y con texto TOML
  (`[ 'top', 'bottom' ]`); `splitList`/`joinList`; `parseTemplates` con el
  bloque real de `b3l0w settings noctalia get theme.templates.user` (dos
  plantillas, `enabled`, `input_path`, `output_path` como lista, las claves
  desconocidas en `extra`), con headers absolutos y con la subtabla
  `input_path_modes`; `encodeValue` (bool, float, lista, string con el literal
  TOML); `exportValue` de un documento anidado; `displayValue`.
- `noctalia_page_spec.luau` (50 checks, verde): la página. Estados cargando,
  error con reintento y ready; cabecera con las cuatro secciones, volver y
  recargar; sección de plantillas (una tarjeta por plantilla, toggle de
  `enabled`, input de `input_path` y de `output_path`, la clave editada viaja
  como `theme.templates.user.<id>.<campo>`); sección de backdrop **sin**
  controles editables y con su nota; sección de brillo con el input de la
  lista y el enlace nativo a *Servicios*; sección de shell con los tres
  toggles, la barra de confirmación **Aplicar / Cancelar** (un flag de G4 pide
  confirmación y no escribe solo) y `bar.order` como lista; botón de deshacer
  sólo cuando hay valor anterior.

### Verificación manual (wayland-1, sesión aislada)

- El plugin se sirvió desde el worktree (`plugins source add p1 path
  <worktree>`) y se abrió por IPC (`nav {"page":"noctalia"}`).
- **Plantillas**: se ven `nvim`, `seanime` (y las que hubiera) con su toggle
  de `enabled`, sus inputs de `input_path`, `output_path` y
  `output_path_dynamic`; captura `/tmp/p1-plantillas.png` revisada.
- **Backdrop**: las tres filas con su valor y **sin** control editable, más la
  nota del límite; captura `/tmp/p1-backdrop.png` revisada.
- **Brillo**: `brightness.ignore_mmids` con su input y el enlace "Abrir en
  Noctalia"; captura `/tmp/p1-brillo.png` revisada.
- **Shell avanzado**: los tres flags con toggle, `bar.order` con su input, la
  nota de los flags y el enlace nativo; captura `/tmp/p1-shell.png` revisada.
- **Escrituras por IPC contra el service** (session `wayland-1`, estado
  temporal): `noctalia-set` de `brightness.ignore_mmids` escribió
  `["eDP-1","DP-2"]`; `noctalia-set` de `shell.disable_mipmaps` **sin**
  `confirm` **no** escribió (el valor quedó como estaba) y **con**
  `confirm: true` escribió; `noctalia-set` de `wallpaper.enabled` (fuera de la
  allowlist) **no** escribió.
- **Escritura de una plantilla**: editar `theme.templates.user.nvim.input_path`
  deja el resto del bloque intacto en el `get` efectivo (`compare_to`,
  `requires_path`, `output_path` siguen ahí).
- **La config del usuario no se tocó**: el md5 de
  `~/.local/state/noctalia/settings.toml` fue el mismo antes y después de
  todas las pruebas; los cambios cayeron en el estado temporal de la sesión
  (`/tmp/noc-test/state/noctalia/settings.toml`).

## Auditoría de B3 en contexto cero (tester)

Specs agregados por el tester; no tocan código de producción.

- `b3_edge_spec.luau` (45 checks, verde): raíces repetidas o declaradas como
  `table`, `options` que no son tabla, `fields` con root sin id, una option con
  `<` fuera de la base, `int` con hexadecimal/`1e3`/coma decimal/vacío, listas
  con segmentos vacíos, `int_or_string_array`, paths con segmentos vacíos
  (`a..b`, `.a.b`), `setPath` pisando un escalar, `count` vs `items` con datos
  con forma de TOML, basura no-tabla en un mapa que sobrevive a add/remove/
  rename, `put`/`remove` con clave no numérica o fuera de rango, labels con
  `name` no string o `match.app_id` vacío, `format` de números grandes.
- `service_spec.luau` §13 (23 checks nuevos): borrar un item de `output` abre
  trial y `Go back` reescribe el item; dos guardados seguidos dejan el trial
  apuntando al guardado inmediatamente anterior; el trial sobrevive a que el
  editor mire otra raíz (viaja con `trial.root`); tras `onExit` (reinicio del
  service) no queda ninguna restauración pendiente.
- **Rojos documentados: ninguno.** Los cinco de B3 (`min`/`max`, `values` de
  enum, `inf`, `base` global, volver con borrador sucio) se cerraron en B3c:
  `b3_red_spec.luau` se borró y sus checks pasaron a `structures_spec.luau`
  (rangos, no finitos, enum, sin globals) y `structure_page_spec.luau` (volver y
  close con `dirty`). `run.sh` ya no tiene el chunk rojo ni imprime
  `ROJOS DOCUMENTADOS`.
- Regresión de B3c verificada revirtiendo **sólo** los hunks de producción: con
  `coerce` sin clamp el chunk rojo volvía a `4 fallas` (`un float fuera de max
  se acepta tal cual — 4`, el `int` en `0`, el enum `nope` aceptado y `inf`
  aceptado); con el fix, los mismos 5 checks pasan y la suite queda en
  `603 ok, 0 fallas`.
- Regresión del fix `[]` verificada revirtiendo **sólo** el hunk de producción
  (`service.luau:453`): la suite pasa a `576 ok, 2 fallas` con
  `FALLA: un array vacio se escribe como [] — {}`; restaurado, verde.

## B4 — keybinds y global shortcuts

Dos chunks nuevos y una sección más en el del service. La suite pasa de
`603 ok` (B3) a **`860 ok, 0 fallas`** en ocho chunks.

| Chunk | Checks | Qué cubre |
|---|---|---|
| `spec_keybinds.luau` | 76 | modelo puro: normalización del mapa, submapas, conflictos, flags, preservación, global shortcuts |
| `spec_keybinds_page.luau` | 92 | página: entrada desde Umbriel, lista agrupada, formulario, conflicto visible, guardado del mapa completo, borrado, global, mapa vacío, error, salida y compuerta `S.open` |
| `spec_service.luau` §15 | +86 (246 en total) | `get keybinds` + `get global_shortcuts` en serie, `set` del mapa completo, `{}`, mapas inválidos, error del backend, `nav` a `keybinds` y argv sin shell |

Qué fija cada uno:

- **Modelo**: forma corta (`"Mod+T" = "action"`) normalizada a tabla; el campo
  desconocido del item y el valor top-level raro sobreviven a `toMap`; conflicto
  sólo dentro del mismo submapa, ignorando mayúsculas, y sin contar el chord que
  se está editando; renombrar borra la clave vieja; los flags en su default no
  se escriben (`repeat` default `true`, `cooldown_ms` 0, `release` vacío) y una
  entrada sin `repeat` hereda `true`; `global_shortcuts` anidado, app opaca
  preservada y conflicto `app.id`.
- **Página**: el primer render siembra el formulario desde la primera fila del
  `default`; `Guardar` está deshabilitado sin cambios; tipear no escribe; el
  conflicto aparece como banner y bloquea el `set`; se guarda el mapa completo
  con la entrada nueva y sin perder submapas, `repeat = false`, `cooldown_ms` ni
  `release`; borrar pide confirmación en dos pasos; el chip de submapa mueve el
  atajo al `default`; pestaña global con `app.id` repetido rechazado y mapa
  anidado en el pedido; mapa vacío → lista vacía y guardado desde cero; error de
  carga con `Reintentar`; `volver` repinta Umbriel reusando el índice cacheado;
  `nav {page="keybinds"}` abre la página; cerrado el panel, el watcher no
  repinta.
- **Service**: `keybinds` lanza exactamente dos `get` (keybinds y después
  global_shortcuts) y publica `ready` con mapas vacíos cuando el backend
  responde `clave desconocida o sin valor`; `save-keybinds` hace `set` con la
  raíz y el JSON como argumentos separados y re-lee; un mapa vacío viaja como
  `{}`; un mapa con forma inválida no lanza procesos y publica error; un `set`
  rechazado no re-lee y conserva el mapa publicado; `save-global-shortcuts` usa
  `global_shortcuts` como raíz; `nav` valida `keybinds`; ningún argv pasa por
  shell.

Verificación en `wayland-1` (backend real, directorio temporal):

```bash
export B3L0W_SETTINGS_UMBRIEL_DIR=/tmp/kbt2   # nunca ~/.config/umbriel
b3l0w settings umbriel set keybinds '{"Mod+T":{"action":"spawn kitty","repeat":false}}'
b3l0w settings umbriel get keybinds            # devuelve el mapa, source b3l0w/keybinds.toml
b3l0w settings umbriel set keybinds '{}'       # mapa vacío aceptado
b3l0w settings umbriel set global_shortcuts '{"kitty":{"terminal":"Mod+Shift+Return"}}'
umbriel config validate -c /tmp/kbt2/config.toml   # config: ok
```

El `set` desde el panel (por IPC `save-keybinds`) escribió
`/tmp/kbt2/b3l0w/keybinds.toml` con `Mod+E` en forma corta, `repeat = false`,
`submap = "resize"`, `cooldown_ms = 250` y `release`; la captura
`/tmp/settings-keybinds.png` muestra 5 atajos y el chip `5 bindings` después de
la relectura. El `config.toml` real del usuario quedó intacto
(`md5 c1fc546e480bcc911648a7a898e05075` antes y después).

- **Rojos documentados: ninguno.** No hay chunks rojos en B4 y `run.sh` sigue
  sin imprimir `ROJOS DOCUMENTADOS`.

## B4b — captura física de teclas

La suite pasa de `1732` a **`1773 ok, 0 fallas`**; el único chunk que crece es
`spec_keybinds_page` (`92 → 133`) con la sección §10. El runner inlina además
`umbriel/chord` y el gate de i18n exige las tres claves nuevas
(`capture`, `captureCancel`, `capturing`).

| Check | Qué fija |
|---|---|
| botón y estado | `kb:capture:chord` / `kb:capture:gchord` existen, el texto pasa de `Capturar` a `Cancelar`, y armado aparece `kb:capture-state` con `umbriel.keybinds.capturing` |
| input sellado | con la captura armada el input queda `enabled = false`, vacío, y `typed()` no toca el borrador (si tocara, `Mod+Z` entraría al mapa guardado) |
| chord normalizado | `screen.onKey("Ctrl+Shift+t", true)` deja `draft.chord = "Ctrl+Shift+t"`, repinta, marca `dirty` y apaga la captura |
| guardado explícito | capturar **no** publica `save-keybinds`; recién el click en `Guardar` escribe, con el chord capturado y la acción intacta, y sin `Mod+Z` |
| Escape | con captura armada la cancela y **no** cierra el panel; un chord que no normaliza (`Hyper+k`) la deja armada |
| botón Cancelar | el segundo click desarma la captura sin escribir (es la salida real: el host se queda con Escape) |
| pestaña global | `gchord` captura `F5` y el `set` publica `{kitty:{terminal="F5"}}` |
| cancelación implícita | elegir otra fila desarma la captura (un chord no cae en otro formulario) |
| B7 intacto | sin captura, una tecla no repinta y `Escape` llama a `panel.close()` una vez (el stub lo intercepta) |

Medición real de los límites de la vía de teclas en `wayland-1`
(`plugin.toml` con `capture_keys` estático):

- `capture_keys = ["Ctrl+Shift+t"]` → `onKey` recibe el **literal**
  `"Ctrl+Shift+t"`; una combinación no declarada no llega nunca.
- `capture_keys = ["Escape"]` **no** entrega Escape: el host lo consume antes y
  cierra el panel. Por eso el botón Cancelar.
- `ui.pixelStream` con `onKeyEvent` no entregó pulsaciones en la misma sesión.
- `Shift+<letra>` no se captura (el host entrega la letra en minúscula y el par
  de la lista no coincide).

Captura visual: `/tmp/b4b-capture.png` (1280x720, panel abierto en Keybinds con
el botón `Capture` al lado del campo `Chord`, sin clipping). **No** hay captura
del estado armado: en la sesión `wayland-1` el puntero de `ydotool` se mueve pero
el click no llega al panel (se reprodujo de nuevo: dos capturas idénticas con el
botón en `Capture`, ver `bugs.md`), así que la captura del estado
(`kb:capture-state` + `Cancel`) queda cubierta sólo por el spec, que dispara el
`onClick` del árbol renderizado.

## Presets (B5)

`bash settings/tests/run.sh` — **1519 ok, 0 fallas** (10 chunks).

- `presets_spec.luau` (66 checks, módulo puro `lib/umbriel/presets.luau`):
  orden shipped-usuario, dedupe por id, entradas inválidas, `kindKey`,
  `deletable`, slug y validación de nombre (vacío / sin caracteres / >40),
  `validID` con `/`, `..` y basura, secretos por segmento (`client_secret`,
  `api_key`, `password`, `token` sí; `keybinds`, `keyboard_layout`, `monkey`
  no), enmascarado y recorte de valores, TOML aplanado (secciones, arrays
  inline y multilínea, tablas inline, comentarios), JSON aplanado, diff
  (agregadas / cambiadas / perdidas, orden por path, state igual) y el tope de
  200 filas con `truncated`.
- `presets_page_spec.luau` (49 checks): cargando, error con reintento, lista
  vacía, cabecera (contador singular/plural, aviso de aplicado con y sin
  overrides), filas shipped/usuario, shipped sin Borrar, aplicar → pregunta
  reemplazar/mantener overrides → callbacks con `keep`, `busy` deshabilita,
  borrar con segundo click, guardar con nombre, filas del diff con valor nuevo
  y anterior en tooltip, secreto enmascarado, "sin cambios", error de export y
  aviso de filas truncadas.
- `service_spec.luau` (+26 checks, sección 16): el doctor cachea `state_dir`,
  el preset shipped se materializa en `<state_dir>/presets` con `mkdir -p` +
  `writeFile`, la segunda lectura no reescribe ni recrea el directorio, la
  lista pide `preset list`, el detalle `preset show <id>` y el export
  `--sanitized`, el diff se resuelve en `update()`, `preset apply` con
  `--keep-overrides` como argumento, id inválido y nombre inválido no lanzan
  procesos, un shipped no se borra (sin proceso), borrar un preset del usuario
  re-lee, guardar manda el slug y el error del backend llega a la UI.
- Gates estáticos del runner: el preset `b3l0w` es TOML válido, tiene ≥300
  hojas, no trae `[wallpaper]` / `[plugin_settings]` / `[calendar.account]`,
  ninguna clave sensible y ninguna ruta `/home/`; `presets_page.luau` no usa
  `noctalia.*`, no arma procesos ni tiene colores literales; las cinco acciones
  están en `keys.luau` y en el service; ninguna línea de `preset` pasa por
  shell.
- Backend real en copia temporal (`B3L0W_SETTINGS_HOME`,
  `B3L0W_SETTINGS_NOCTALIA_STATE` y un `noctalia` falso): `preset list` ve
  `b3l0w` (428 hojas), `show` devuelve el TOML, `save` crea `mi-rice`, aplicar
  escribe la copia y crea backup, `--keep-overrides` informa
  `overrides_kept: true` cuando el state tenía un cambio propio, `delete`
  borra el del usuario y el shipped responde conflicto (exit 2). El
  `settings.toml` real quedó con el mismo md5 antes y después.

## B6 — trial general, banner global y backups (1719 checks)

- `spec_service.luau` (**879 checks**, +84 de B6):
  - **El trial es general**: guardar cualquiera de las **siete raíces** abre la
    ventana de 15 s (`kind = "structure"`, `target = <raíz>`), y los dos mapas
    de atajos también (`kind = "keybinds"`, `target = "keybinds"` /
    `"global_shortcuts"`). El fixture del schema declara las siete raíces.
  - **Sin valor previo no hay trial**: una raíz que el service nunca leyó no
    abre ventana (no se puede volver a un valor desconocido).
  - **Persistencia best-effort**: con el backend B0 (`trialSupported = false`)
    el trial queda en memoria y **no** se lanzan `trial set`/`trial clear`; con
    soporte, `trial set` va con argv separado (5 campos, sin shell) y lleva
    `id`, `kind`, `target`, `previous` y `expires_at`; `Keep` lanza
    `trial clear`.
  - **Adopción al arrancar**: un trial vivo en `trial get` se adopta (conserva
    `id` y `target`); uno vencido reescribe el valor anterior. Un flag evita el
    doble restore.
  - **El soporte se sondea al cargar la VM**: un trial abierto antes de que el
    sondeo termine **espera** (`S.trialPending`) en vez de escribirse a ciegas;
    si el sondeo dice que el backend no lo soporta, se descarta. Un sondeo
    fallido marca `trialSupported = false` y deja el trial en memoria.
  - **Backups**: `backup list` publica la lista normalizada (orden por fecha
    descendente, `files`, `targets`, `createdAt`); una lista fallida publica el
    error; `backup restore <id>` publica el resultado con el `pre_backup`; un
    id inválido **no** lanza el proceso y publica el error.
- `spec_backups.luau` (**37 checks**): el módulo puro parsea la lista del
  backend, ordena (más nuevo primero, desempate por `id`), deduplica ids,
  cuenta, busca por id, formatea la fecha, elige el plural (`1 backup` /
  `N backups`) y valida el id (rechaza `..`, `/`, `\` y espacios).
- `spec_backups_page_spec.luau` (**29 checks**): la página dibuja los estados
  (cargando, error con reintentar, lista vacía), la lista con su contador, el
  detalle con archivos y destinos, la **confirmación** antes de restaurar (con
  el aviso del backup previo) y el **resultado** con el `pre_backup` y el hint
  para deshacer. Además verifica que la página **no** habla con el host
  (`noctalia.run`, `noctalia.state`, `runAsync`, `sh -c`, `bash -c`), no tiene
  colores literales y no fija spacing numérico.
- `spec_trial_banner_spec.luau` (**16 checks**): el banner es del **shell**:
  se ve en Estructuras, Atajos y Backups, **una sola vez** en cada una, con
  `Keep` y `Go back` que publican `trial-keep` / `trial-revert`; **no** sale en
  Umbriel; sin trial no hay banner; el borde usa el **rol** del tema
  (`theme.alpha(theme.warnRole(), 0.4)`) y no un color literal.
- `structure_page_spec.luau` (**458 checks**): la página de estructuras ya
  **no** dibuja el banner (si lo hiciera se verían dos): el caso B3b "el
  banner del trial se ve en la raíz output" se reemplazó por "la página no
  dibuja el banner del trial" y "la página sigue mostrando Guardar/Borrar".
- Gates del runner: las claves i18n del trial y de backups existen en en/es y
  están en el idioma correcto; las tres acciones de backups están espejadas en
  `keys.luau` y en el service; `backups_page.luau` no habla con el host, no
  tiene colores literales y no pasa por un shell.
- **Lo que NO se verificó**: el click real en headless (mismo límite que
  B1–B5) y la persistencia real contra un backend B6 (el instalado es B0): el
  contrato se probó contra el stub, con el argv y el JSON del trial verificados
  en el spec del service.

### Captura de B6 (sesión `wayland-1`)

- Sesión aislada del helper (`noctalia-test-session.sh`), con
  `B3L0W_SETTINGS_HOME`, `B3L0W_SETTINGS_UMBRIEL_DIR` y
  `B3L0W_SETTINGS_NOCTALIA_STATE` apuntando a copias temporales
  (`/tmp/noc-test/...`): **la config real no se tocó** (el md5 de
  `~/.config/umbriel/config.toml` quedó igual antes y después, y
  `~/.config/umbriel/b3l0w/` nunca se creó).
- **El trial se ve y funciona en runtime**: guardando `window_rule` por IPC el
  banner global aparece en Estructuras (`Trial: structure · window_rule · 14 s
  left` + `Keep` + `Go back`) sin tapar el contenido; a los 15 s el valor
  anterior quedó restaurado (se comprobó el TOML antes y después) y con `Keep`
  el valor nuevo se quedó.
- **La página de Backups** muestra la lista (19 backups con id y fecha), el
  detalle con el `Restore`, el chip `1 file` y la sección `FILES AND TARGETS`.
  El banner global aparece **también** ahí, una sola vez.
- **La degradación se verificó en runtime**: con el backend B0 (sin `trial`)
  el log dice una sola vez `settings: el backend no tiene 'trial': el trial
  queda en memoria` y no se lanzan `trial set`/`trial clear`.
- **Un bug se encontró en la captura y se corrigió**: el sondeo del soporte
  estaba solo en `onEnable`, así que una service recargada sin `onEnable`
  creía que el backend soportaba `trial` y lanzaba un `trial set` doomed en
  cada escritura. Ahora el sondeo corre al cargar la VM.
- Límite: el click real en headless sigue sin verificarse (mismo límite que
  B1–B5); las acciones se dispararon por IPC.

## B5c — escala de espacio (1569 checks)

El bug del usuario (la fila `Apply`/`Save current` de Presets con espacios
distintos de Keybinds/Estructuras) era de sistema: cada página armaba sus filas
con números propios. B5c lo cierra con la escala de la skill, sin features
nuevas.

- `spec_spacing.luau` (**44 checks**): la escala (`none/hairline/xxs/xs/sm/md/lg/
  xl/xxl`, creciente), los cinco atajos de `tokens.gap` derivados de `space`
  (sin números nuevos), y el spacing de las seis primitivas: `toolbar` (fila,
  `gap.row`, `align=center`, props de geometría pero no de gap), `actions`
  (`gap.inline`, más ajustada que `toolbar`), `field` (columna, `gap.field`,
  label + control), `section` (columna, `gap.section`, título opcional), `listRow`
  (fila, `gap.row`, `paddingH=space.md`, `paddingV=space.sm`, `radius.sm`) y
  `card` (columna, `gap.field`, `padding=space.md`, `radius.md`, fill sin hex).
  Cierra con la tarjeta de la home: su stack de texto usa `space.xxs` (antes un
  `gap = 2` literal dentro del design system).
- `presets_page_spec.luau` (**55 checks**, 5 nuevos): la fila `pr:actions` es una
  `toolbar` (`gap.row`, centrada) con un `spacer` y un bloque `actions`
  (`gap.inline`); aplicar queda a la izquierda y guardar/borrar a la derecha;
  `pr:confirm` usa la misma `toolbar`.
- Migración: los 11 `gap = 1/2` de `umbriel/page.luau` (2),
  `umbriel/structure_page.luau` (3), `umbriel/keybinds_page.luau` (5) y
  `presets_page.luau` (1) pasaron a `tokens.space.hairline`/`xxs`; la fila
  `Apply`/`Save current` y la confirmación de Presets pasaron a
  `C.kit.toolbar`/`C.kit.actions`.
- Gate: `python3 …/check_spacing.py settings/` corre primero en `tests/run.sh`.
  Con los 11 gaps daba `SPACING: 11 valores numéricos` y exit 1; ahora imprime
  `OK: spacing`. Se probó el gate inyectando un `gap = 2` en una copia del
  plugin: exit 1 con `FAIL lib/home.luau:40`.

## B7 — auditoría final en contexto cero (tester)

Auditoría del plugin completo (B1 → B7) como tester externo: docs contra
código, matriz funcional por IPC en la sesión `wayland-1`, seguridad y
regresiones. **No se corrigió código ni se commiteó nada**: los hallazgos
quedaron en `bugs.md`.

### Suite y gates (reproducible)

```bash
cd /home/b3low-z3r0/Documents/Github/Plugins/branches/settings
bash settings/tests/run.sh
python3 ~/.hermes/profiles/coding/skills/noctalia-plugin-development/scripts/check_spacing.py settings/
python3 ~/.hermes/profiles/coding/skills/noctalia-plugin-development/scripts/check_i18n.py settings/
python3 ~/.hermes/profiles/coding/skills/noctalia-plugin-development/scripts/check_readme_table.py settings/
noctalia plugins lint settings/
```

Salida real medida:

| Gate | Resultado |
|---|---|
| `tests/run.sh` | `SUITE: 1773 ok, 0 fallas` — 14 chunks, todos con `TOTAL` |
| `check_spacing.py` | `OK: spacing` (exit 0) |
| `check_i18n.py` | `i18n OK: 260 claves, en/es en paridad` (exit 0; 215 claves "no usadas" es el falso positivo ya documentado) |
| `check_readme_table.py` | `OK: 43 filas coinciden con wc -l` (exit 0) |
| `noctalia plugins lint settings/` | `0 errores, 0 advertencias` (exit 0) |
| `luau-compile` de `settings/*.luau` y `settings/lib/*.luau` | exit 0 |

El 1773 es real: el runner imprime un `TOTAL` por chunk (89/105/98/45/101/879/
76/133/66/55/37/29/16/44) y `exit ≠ 0` ante cualquier check rojo, chunk que no
compila o spec sin `TOTAL`. La tabla de líneas del README se verificó
archivo por archivo contra `wc -l`: **las 43 entradas coinciden**.

### Matriz funcional por IPC (`wayland-1`, backend real)

La sesión se armó con el helper y **con overrides del sandbox** para que
ninguna escritura cayera en la config del usuario:

```bash
S=~/.hermes/profiles/coding/skills/noctalia-plugin-development/scripts/noctalia-test-session.sh
export B3L0W_SETTINGS_HOME=/tmp/b7sbx/state \
       B3L0W_SETTINGS_UMBRIEL_DIR=/tmp/b7sbx/umbriel \
       B3L0W_SETTINGS_NOCTALIA_STATE=/tmp/b7sbx/noctalia/settings.toml \
       B3L0W_SETTINGS_PRESETS_DIR=/tmp/b7sbx/state/presets
bash $S stop && bash $S start
```

Se verificó en `/proc/<pid>/environ` del daemon `noctalia` de la sesión que las
cuatro variables están presentes (sin esto las escrituras van a la config real:
ver el límite de procedimiento en `bugs.md`).

| Caso | Comando | Resultado verificado |
|---|---|---|
| Allowlist: acción desconocida | `… all no-such-action '{}'` | descartada con log `settings: evento desconocido no-such-action` |
| Allowlist: target desconocido | `… all open '{"target":"rm -rf /; curl evil"}'` | descartada con log `settings: target desconocido …`; **no** se ejecutó nada |
| Allowlist: página desconocida | `… all nav '{"page":"../../etc"}'` | log `settings: nav a pagina desconocida ../../etc` |
| Allowlist: raíz desconocida | `… all structure '{"root":"passwd"}'` | log `settings: raiz de estructura desconocida passwd`; no lanzó proceso |
| `set` de clave fuera del snapshot | `… all set '{"key":"b3l0w.inventada","value":1}'` | no escribió nada (grep del sandbox: vacío) |
| `set` de clave-plantilla | `… all set '{"key":"window_rule[]","value":[]}'` | rechazada (`isTemplate`) |
| `reset` sin default | `… all reset '{"key":"b3l0w.inventada"}'` | log `settings: sin default para b3l0w.inventada`; no escribió |
| `set`/`reset` de escalar (ida y vuelta) | `… all set '{"key":"appearance.blur.enabled","value":false}'` → `… all reset …` | `appearance.toml` quedó `enabled = false` y tras el reset `enabled = true` |
| `save-structure` (escritura) | `… all save-structure '{"root":"window_rule","value":[{"match":{"app_id":"kitty"}}]}'` | escribió `b3l0w/rules.toml` **en el sandbox** |
| Trial: `Go back` | `… all trial-revert` | restauró el valor anterior (`b7probe` volvió al archivo) |
| Trial: auto-revert a los 15 s | se esperó 16 s | restauró solo; log `settings: trial de window_rule vencido, se restaura` |
| Trial: `Keep` | `… all trial-keep` | el valor nuevo se quedó |
| Trial de atajos | `… all save-keybinds '{"value":{"Mod+Z":{…}}}'` | el trial se abrió con destino `keybinds`: al vencer (15 s) el log dice `settings: trial de keybinds vencido, se restaura` y el archivo volvió al valor anterior (`Mod+X`) |
| `save-keybinds` | `… all save-keybinds '{"value":{"Mod+B7":{"action":"spawn kitty","repeat":false}}}'` | `b3l0w/keybinds.toml` con `Mod+B7` y `repeat = false` |
| `save-global-shortcuts` | `… all save-global-shortcuts '{"value":{"kitty":{"terminal":"Mod+Shift+Return"}}}'` | escribió, **pero en `general.toml`** y no en `keybinds.toml` → hallazgo ALTO en `bugs.md` |
| Mapa de atajos inválido | `… all save-keybinds '{"Mod+B7":{…}}'` (sin envoltorio `value`) | log `settings: mapa de atajos invalido para keybinds`; no escribió |
| `backup-restore` con id con traversal | `… all backup-restore '{"id":"../../etc/passwd"}'` | rechazado (`backups.validID`); no lanzó proceso |
| `backup-restore` con id válido | `… all backup-restore '{"id":"20261213-230207"}'` | restauró `rules.toml` al estado previo |
| `preset-save` | `… all preset-save '{"name":"b7probe"}'` | creó `<state>/user/b7probe.toml` (saneado) |
| `preset-apply` | `… all preset-apply '{"id":"b3l0w","keep":true}'` | `{"ok":true,…,"overrides_kept":false}`; el `settings.toml` real **no** cambió (md5 igual) |
| `preset-delete` de un preset de usuario | `… all preset-delete '{"id":"b7probe"}'` | borró el archivo del usuario |
| `preset-delete` del shipped | `… all preset-delete '{"id":"b3l0w"}'` | **no** borra (`presets.deletable`); el archivo sigue |
| `preset-apply` con id con traversal | `… all preset-apply '{"id":"../../etc/passwd"}'` | rechazado (`presets.validID`); no lanzó proceso |
| Materialización del preset shipped | automática al abrir Presets | `<state>/presets/b3l0w.toml` (428 hojas), idempotente |

### Config real intacta

Comprobado antes y después de toda la matriz:

```text
c1fc546e480bcc911648a7a898e05075  ~/.config/umbriel/config.toml      (sin cambios)
929a10eeb01516339616efdb2b44a374  ~/.local/state/noctalia/settings.toml (sin cambios)
ls ~/.config/umbriel/b3l0w → No such file or directory                (nunca se creó)
```

### Capturas (1280x720, la resolución que motivó el fix de B7)

| Captura | Qué muestra | Veredicto |
|---|---|---|
| `/tmp/b7audit-home.png` | home de 10 tarjetas en grilla 2×5 | entra completo; sin clipping |
| `/tmp/b7audit-umbriel.png` | navegador de escalares | entra completo |
| `/tmp/b7audit-struct.png` | editor de estructuras (selector de raíz, lista de items, formulario con paginación `1 / 6`) | entra completo |
| `/tmp/b7audit-kb.png` | atajos (pestañas, lista por submapa, formulario con flags) | entra completo |
| `/tmp/b7audit-pr.png` | presets (1 preset shipped, diff con `236 keys change · 67 new · 105 lost`) | entra completo; los floats con precisión cruda (hallazgo MEDIO) |
| `/tmp/b7audit-bk.png` | backups (16 backups, detalle con `FILES AND TARGETS`) | entra completo, pero las últimas filas de la lista quedan **encima del pie** (hallazgo BAJO, preexistente) |
| `/tmp/b7audit-trial.png` | banner del trial con `Keep`/`Go back` | el banner **no** tapa el contenido; el cuerpo se recalcula con `layout.setBanner` |

El panel mide 1100×700 (`settings/plugin.toml`) y entra en 1280×720 sin
recorte: confirmado en las seis capturas.

### Seguridad (revisión estática + runtime)

- **Sin shell en ningún lado.** `settings/lib/**` no contiene ni una llamada a
  `noctalia.run`/`runAsync`; el service usa `noctalia.runAsync` siempre con
  argv como tabla. No hay `os.execute`, `io.popen`, `loadstring` ni `dofile` en
  el plugin. El backend, por su lado, usa `exec.Command(bin, args...)` con
  allowlist `{"noctalia","umbriel"}` (`backend.go:145-170`).
- **Allowlist de la home** (`service.luau:50-61`): diez entradas fijas, argv
  literal; un target desconocido se descarta con log (verificado).
- **URLs**: sólo `http://localhost:47990`, revalidada por `allowedUrl` antes de
  `xdg-open` (`service.luau:235-239, 288-294`).
- **Ids de backup y de preset**: validados antes de armar el argv
  (`backups.validID`, `presets.validID`: sin `/`, `\`, `.`, `..`, espacios ni
  nombres largos). Verificado en runtime: el id con traversal no lanzó proceso.
- **Id del trial**: lo genera el service (`trial-<ms>-<objetivo>`), no lo
  acepta del panel.
- **Secretos**: `presets.isSecret` enmascara con `***` por segmento
  (`secret`, `token`, `password`, `api_key`, `access_key`, `private_key`,
  `client_secret`); los presets se guardan saneados. El preset shipped del
  plugin no trae `[wallpaper]`, `[plugin_settings.*]`, `[calendar.account.*]`
  ni rutas `/home/` (gate del runner).
- **Escrituras fuera de la config del usuario**: la única es materializar el
  preset shipped en `<state_dir>/presets/` (`mkdir -p` + `writeFile`, con
  comparación de texto para no reescribir), que es idempotente y está
  documentado en el README.
- **Persistencia**: `noctalia msg config-set` y `umbriel msg config set` son
  runtime; la persistencia la garantiza el backend escribiendo el archivo.
  Verificado: el valor quedó en el archivo del sandbox y se releyó.

### Límites honestos de esta auditoría

- **El click real en headless no funciona** (ya declarado en `bugs.md`): toda la
  matriz se disparó por IPC (`noctalia msg plugin b3l0w/settings:service all …`).
  Las capturas prueban el render, no el click. No se cuenta como fallo del
  plugin.
- **La extensión instalada es B0** (`b3l0w settings trial get` → `comando
  desconocido: trial`): el trial queda **sólo en memoria** del service y se
  avisa con **un** log por VM (`settings: el backend no tiene 'trial': el trial
  queda en memoria`, verificado en el log). La persistencia del trial, su
  adopción al arrancar y el `pre_backup` del restore se verificaron **contra el
  contrato y el stub**, no contra un backend B6 instalado: el binario B6 no se
  instaló (por instrucción) y no se probó.
- **El `pre_backup` no se vio en runtime**: con B0 el `backup restore` no lo
  devuelve, así que la UI no promete un undo que no existe. El camino del
  plugin que lo consume está cubierto por el spec.
- **Sin teclado**: no hay `onKeyEvent`/`onKey` en el plugin; no se probó si el
  host cierra el panel con `Escape` por su cuenta.
- **El diff de presets se midió sobre un preset real** (236 cambios) pero el
  preset del usuario no tenía overrides: `overrides_kept` salió `false` en
  runtime; el camino `true` está cubierto por el spec del service.
- **No se verificó el picker visual de ventana/capa (B3d) ni la captura física
  de teclas (B4c)**: no existen en el código.
- La sesión de prueba quedó **parada** al terminar (el helper `stop`); el
  sandbox `/tmp/b7sbx*` es temporal y se puede borrar.

## B3d — picker de `match`

| Spec | Checks | Qué cubre |
|---|---|---|
| `tests/matches_spec.luau` | 217 | campos elegibles, colecta de las tres fuentes, dedupe (config gana), orden (config en el orden del archivo, vivas y catálogo alfabéticos), vacíos y basura, filtro multi-término, grupos por fuente, índice/paso, valor del borrador |
| `tests/structure_page_spec.luau` | 838 | sección 15: botón Elegir… en `match.app_id` y no en otros campos, abrir pide `matches`, carga, lista de 4 filas en 2 grupos, buscador que filtra sin elegir, "sin coincidencias", elegir escribe el borrador y no guarda, Escape cierra el picker y no el panel, flechas + Enter, "Escribir a mano", error + Reintentar, botón Volver |

Suite completa: **2007 ok / 0 fallas** (base B4c: 1895). Gates: `check_spacing`,
`check_i18n` (295 claves, paridad en/es, bloque `umbriel.match.*` en su idioma),
`luau-compile` y `noctalia plugins lint` verdes.


## Tienda b3l0w y actualizaciones (016)

| Spec | Checks | Qué cubre |
|---|---|---|
| `tests/store_spec.luau` | 243 | modelo puro: categorías, validación de nombres (sin espacios/barras/shell), normalización/orden/dedupe de items, `needsSudo` por `source`, búsqueda en memoria por nombre/descripción/versión, `canInstall`/`canUninstall`; `check`/`availableCount`/`doctor`/`channelOf`/`statusRows` de updates |
| `tests/store_page_spec.luau` | 474 | home 11 tarjetas + tarjeta `store` + botón `home:updates`; tienda: pedido `store`, carga, 4 pestañas, buscador, selección, Instalar/Desinstalar con confirmación, Escape cancela confirmación, `terminal = true` para sudo, error/reintentar, volver; ventana de actualizaciones: 4 secciones, `check` con versiones, `upgrade` pide terminal, `doctor` ok/fail, canal con confirmación, Escape; ruteo Escape ventana → página → panel; chip de novedades en la home; deep link `nav store|updates`; compuerta de panel cerrado |
| `tests/service_store_spec.luau` | 280 | contrato espejado (`keys.actions` ↔ `ACTIONS`), allowlist 11 targets con `store` como página local; `b3l0w settings catalog <cat>` con argv separado y timeout 30 s; install/uninstall; rechazo de nombre inválido antes de lanzar proceso; `terminal = true` → `kitty -e b3l0w settings catalog <verbo> <name>`; `update check|status|doctor|channel` (lectura y cambio); canal inválido; `upgrade` → `kitty -e b3l0w update`; errores del backend; nav store/updates; ningún argv con `sh`/`bash`/`-c`/`pacman`/`docker`/`sudo` |

Suite completa: **2349 ok / 0 fallas** (base B3d: 2007; +342). Gates:
`check_spacing`, `check_i18n` (370 claves, paridad en/es, bloques `store.*` y
`updates.*` en su idioma), `luau-compile` y `noctalia plugins lint` verdes.

### Capturas de 016 (sesión `wayland-1` por IPC)

Se combinó el deep link por IPC del service (`nav { page = "store", tab = "apps" }`
y `nav { page = "updates", section = "check" }`) con `grim`. Las capturas
`/tmp/store.png` y `/tmp/updates.png` se revisaron a 1920x1080 (sin clipping;
el detalle de la tienda y la ventana centrada entran en 1076x676 internos).
El click real sigue sin poder verificarse en headless (ver `bugs.md`).

## Audio (P3)

| Spec | Checks | Qué cubre |
|---|---|---|
| `tests/audio_model_spec.luau` | 291 | modelo puro: parseo de `wpctl status` (sinks, sources, hardware, default configurado, `MUTED`, `*` de default), detección de la gráfica de EasyEffects, `wpctl list audio` (id + nodo + `*`), `pactl list short` (formato, canales, rate, estado, spec con espacios), cruce por **nombre de nodo** entre `wpctl` y `pactl`, códec de bluetooth del `pw-dump`, `easyeffects -p`/`-s`/`-b 3` (con y sin daemon), preferencia de códecs de WirePlumber (solo lectura), y todas las validaciones que el service aplica antes de armar el argv (id, volumen, paso de 5 %, nombre de preset, bypass, tipo de preset) |
| `tests/audio_page_spec.luau` | 268 | home con 13 tarjetas + tarjeta `card:audio` con su icono; la página de Audio se abre localmente (publica `audio`, no ejecuta); sección de dispositivos (nombre, volumen, default, mute, hardware, botones ±5 %, silenciar); el pedido `audio-set` lleva el **valor absoluto** (1.25) y el id del dispositivo; sección de códecs (formato, rate, estado, aviso de bluetooth, preferencia de WirePlumber y su ruta); sección de EasyEffects (estado, aviso de daemon apagado, bypass, presets, botón Cargar → `ee-preset`); el error del service se dibuja como chip; volver repinta la home |
| `tests/service_audio_spec.luau` | 271 | contrato espejado (`keys.actions` ↔ `ACTIONS`), `TARGETS.audio` como página local; la lectura lanza los cinco comandos (`wpctl status`, `wpctl list audio sinks|sources`, `pactl list sinks|sources short`) con timeout de 5 s; el estado publicado (volumen, mute, default, hardware, formato, rate, EasyEffects apagado, sin códec de bluetooth); allowlist de binarios (`wpctl`/`pactl`/`pw-dump`/`easyeffects`, sin shell ni `sudo`/`pacman`/`docker`); `audio-set` para volumen (2 decimales), mute (`1`/`0`) y default (`wpctl set-default`); **rechazo antes de lanzar proceso** de un id con shell, un volumen fuera de rango y una operación desconocida; con EasyEffects vivo se leen presets, preset cargado y bypass, y `ee-preset`/`ee-bypass` llegan al CLI; un nombre de preset con control no llega al argv |

Suite completa: **3443 ok / 0 fallas** (base P2: 3122; **+321**). Gates:
`check_spacing`, `check_i18n` (523 claves, paridad en/es, bloque `audio.*` en su
idioma), `luau-compile` y `noctalia plugins lint` verdes.

### Capturas de P3 (sesión `wayland-1` por IPC)

La página de Audio se abre por el deep link del service
(`nav { page = "audio", section = "devices" }`) y se capturó con `grim`. Las
capturas se revisaron a 1920x1080 y a 1280x720: sin clipping, con el panel
completo dentro del área interna de 1076x676.

## Tailscale y Sunshine (P7)

Seis chunks nuevos; la suite pasa de **3443 ok** a **4056 ok, 0 fallas**
(medido: `SUITE: 4056 ok, 0 fallas`, 33 chunks).

| Spec | Checks | Qué cubre |
|---|---|---|
| `tests/tailscale_model_spec.luau` | 301 | parseo de `tailscale status --json` con la forma real medida (Running, 1.106.5, dos IPs, Self, dos peers android offline, tailnet/MagicDNS); orden de peers (online primero y por nombre); `NeedsLogin` + `AuthURL`; rechazo de `{}`/sin `BackendState`; claves y tonos de estado; `formatLastSeen` (ISO, fecha cero, vacío); `rootRequired` con mensajes reales de tailscaled; `validVerb`; `ipSummary` |
| `tests/tailscale_page_spec.luau` | 378 | home conserva 13 tarjetas; `card:tailscale` abre la página local y publica `tailscale`; render de estado Running, versión, hostname, IPs, tailnet, nodos (nombre, IP, SO, online/offline, última vez); Desconectar → `tailscale-down` sin terminal; Conectar en Stopped → `tailscale-up`; `rootRequired` muestra aviso y el botón de terminal publica `tailscale-up` con `terminal = true`; `AuthURL` muestra aviso de login y `ts:login` → `tailscale-up terminal`; Escape vuelve a la home; carga/error; ningún pedido lleva argv/comando/sudo |
| `tests/service_tailscale_spec.luau` | 346 | contrato `keys.actions` ↔ `ACTIONS`; `TARGETS.tailscale` es página; `tailscale` corre `tailscale status --json` con timeout 5 s y publica `data` normalizada; status inválido publica error; `tailscale-up`/`down` con timeout 15 s y relectura; fallo con mensaje de root publica `rootRequired = true` + error; `terminal = true` abre `kitty -e tailscale up|down` con argv separado; allowlist (`tailscale`/`kitty`), sin shell/sudo/`;` |
| `tests/sunshine_model_spec.luau` | 202 | `sunshine.conf` real (`capture`, `encoder`, `output_name`, `sunshine_name`), comentarios/comillas/`=` interno; `apps.json` real (Desktop sin comando, Steam Big Picture con `detached`, `env`); `sunshine --version` real mezclado con logs → `2026.1127.15710`; `systemctl is-active` active/inactive/failed/unknown y tonos; `validUnitOp`; el modelo no inventa campo de credenciales |
| `tests/sunshine_page_spec.luau` | 304 | `card:sunshine` abre la página local y publica `sunshine`; render servicio activo/versión/config en solo lectura/apps/con comando y sin comando; Abrir manager web → `sunshine-open`; Detener → `sunshine` `op = "stop"`; Inactivo → Iniciar `op = "start"` y ya no ofrece Detener; terminal `op = "start"` `terminal = true`; Escape; carga/error; no muestra credenciales ni manda argv/comando/sudo |
| `tests/service_sunshine_spec.luau` | 302 | contrato de acciones; `validSystemctlUser` acepta solo `systemctl --user is-active/start/stop sunshine|tailscaled` (rechaza sin `--user`, `restart`, unidad ajena, args extra, argv corto); `sunshine` lee `systemctl --user is-active sunshine` (5 s) + `sunshine --version` (5 s) y publica servicio, versión, conf (desde `files[HOME]`) y apps (decode); inactivo con exit 3; `op = start|stop` corre `systemctl --user <op> sunshine` (15 s) y relee; op inválida no ejecuta; terminal `kitty -e systemctl --user start sunshine` (6 args); `sunshine-open` → `xdg-open http://localhost:47990` (5 s); allowlist, sin shell/sudo y ningún argumento con `credentials` |

Gates: `check_spacing` (`OK: spacing`), `check_i18n` (601 claves, paridad
en/es, bloques `tailscale.*` y `sunshine.*` en su idioma), `luau-compile` y
`noctalia plugins lint` (`ok`, 0 errors/0 warnings).

### Capturas de P7 (sesión `wayland-1` por IPC)

Plugin cargado desde este worktree
(`loaded plugin 'b3l0w/settings' (3 entries) from .../branches/settings-p7/settings`).
Se abrieron las páginas con
`noctalia msg plugin b3l0w/settings:service all nav '{"page":"tailscale"}'` y
`... nav '{"page":"sunshine"}'`, y se capturó con `grim` a 1280x720 y 1920x1080
(`wlr-randr --output HEADLESS-1 --custom-mode 1920x1080`). Archivos:
`/tmp/p7-tailscale.png`, `/tmp/p7-tailscale-1920.png`, `/tmp/p7-sunshine.png`,
`/tmp/p7-sunshine-1920.png`. Las cuatro se revisaron con visión: estado real
de Tailscale (`Connected`, `1.106.5`, `100.120.59.1`, `below-z3r0.github`, dos
nodos offline con `Last seen`), Sunshine (`Active`, `2026.1127.15710`, `wlr`,
`vaapi`, `eDP-1`, `parallel-cachyos`, `Desktop` y `Steam Big Picture`), botones
visibles y footer sin solaparse; sin clipping.

## P8d-1 — Tailscale y Sunshine con administración real

Se extienden los seis specs de P7 (mismos chunks). Suite: **5240 ok / 0 fallas**.
Gates: `check_spacing`, `check_i18n` (720 claves, paridad en/es), `luau-compile`
y `noctalia plugins lint`.

| Spec | Checks | Qué cubre |
|---|---|---|
| `tests/tailscale_model_spec.luau` | 301 | P8d-1: `parsePrefs` con la salida real de `tailscale get` (incluye `operator` vacío), `prefFlags`, `setArg` (booleanas, exit-node, hostname, claves prohibidas/newline), `validHostname`, `permissionDenied`, `exitNodes` (`ExitNodeOption`), peers con `curAddr`/`KeyExpiry`/`ExitNodeOption`, `expiryDays`/`formatDate`/`KeyExpiry`, `validTarget`, `pingResult`, `parseNetcheck` JSON + humano (DERP), `operatorCommand`/`isOperator` |
| `tests/tailscale_page_spec.luau` | 378 | P8d-1: al abrir publica `tailscale` + `tailscale-prefs`; aviso de KeyExpiry <15 días, `Health[]`, DNSName/MagicDNS, netcheck con DERP y ping; confirmación al desconectar; toggles → `tailscale-set` booleana; select exit node con peers/`Ninguno` y deshabilitado sin exit nodes; hostname válido/inválido; fila y tarjeta operator (copiar comando + terminal); botones copiar IP/DNSName, toggles y textos; netcheck/ping publican su pedido; sin exit nodes muestra aviso |
| `tests/service_tailscale_spec.luau` | 346 | P8d-1: allowlist negativa (`logout`, `login`, `switch`, `update`, `debug`, `serve reset`, `funnel reset`, `--webclient`, `--advertise-routes`, `--accept-risk`, args extra) y positiva; `tailscale-prefs` (`get`, 5 s, publica `prefs`); `tailscale-set` argv exacto de una bandera, 15 s, relee `get`+`status`, `rootRequired` sin reintentar, clave/valor inválidos sin lanzar; `tailscale-netcheck` JSON+humano 10 s con DERP; `tailscale-ping` argv exacto 5 s, target inválido rechazado; `tailscale-operator-terminal` arma `kitty --hold -e sudo tailscale set --operator=<user>` (argv separado, relee prefs+estado) |
| `tests/sunshine_model_spec.luau` | 202 | P8d-1: `CONF_SCHEMA` (15 claves, prohibits fuera: `credentials_file`/`pkey`/`cert`/`file_state`/`log_path`), `validateConf` (selects, toggles, port 1029..65514, longitudes/patrones, locale opcional, prohibidas/desconocidas), `editConf` (reemplazo, alta al final, texto vacío, comillas para espacios, comentario final, preserva comentarios/orden/claves desconocidas, no toca prohibidas ni valores inválidos) |
| `tests/sunshine_page_spec.luau` | 304 | P8d-1: config editable (select capture/encoder, inputs output_name/sunshine_name/port, toggle upnp, sin claves prohibidas), confirmación en Detener y Reiniciar, cambiar select/toggle/input publica `sunshine-conf-set` (valor inválido no publica), aviso de backup y de self-signed/pairing, manager https |
| `tests/service_sunshine_spec.luau` | 302 | P8d-1: `systemctl --user restart sunshine` válido (restart tailscaled rechazado), `op = restart` 15 s y relectura; `sunshine-open` usa `https://localhost:47990`; `sunshine-conf-set` rechaza prohibidas/valores inválidos sin escribir ni lanzar procesos; cambio válido guarda backup con timestamp y contenido original, escribe tmp+rename preservando comentario/clave desconocida, reinicia y relee; rollback si el restart falla; fallo de escritura no reinicia ni cambia el conf |

### Capturas de P8d-1 (sesión `wayland-1` por IPC)

Sesión `wayland-1` activa; se apuntó el state/config temporal
(`/tmp/noc-test/{state,config}`) a `branches/settings-p8d1`, `config-reload`
registró `loaded plugin 'b3l0w/settings' ... from .../branches/settings-p8d1/settings`
y se navegó con `noctalia msg plugin b3l0w/settings:service all nav`. Capturas
`/tmp/p8d1-tailscale.png` y `/tmp/p8d1-sunshine.png` (1280x720, `grim`),
revisadas con visión: sin clipping del panel; Tailscale muestra estado real,
Key expiry, tarjeta operator completa (comando copiable + Open terminal) y
toggles de preferencias; Sunshine muestra servicio activo, Stop/Restart y los
controles editables con los valores reales `wlr`/`vaapi` y defaults `lan`/`ipv4`.
Limitación de click real en headless en `bugs.md`.

## P8f — fixes de la revisión y glyphs (2026-12-15)

Suite **5315 ok / 0 fallas** (39 chunks; se agrega `spec_pager`). Gates:
`check_spacing` (`OK: spacing`), `check_i18n` (736 claves, paridad es/en),
`check_readme_table` (todas las filas coinciden), `luau-compile` y
`noctalia plugins lint` (0 errores/0 warnings).

| Spec | Qué suma P8f |
|---|---|
| `tests/pager_spec.luau` | `paginateRows` por alto sin encabezados huérfanos, `pagesOf`/`pageOfRange`, `clamp` y fila `< n / m >` con botones habilitados/deshabilitados |
| `tests/store_spec.luau` | JSON real de `update check` (`kind`, `count`, `latest`, sin `current`), `status` real (`base` + resumen de `plugins`), `doctor` con `level:"warn"` y checks repetidos, `store.normalize` con `catalogVersion`/`installedVersion`/`catalogBehind`/`updateAvailable` |
| `tests/store_page_spec.luau` | Estado real de Actualizaciones, Disponibles con `count`/`kind` y sin `?`, botón Actualizar deshabilitado sin novedades, doctor warn con `alert-triangle` y keys indexadas, paginación de 40 checks, chips y versiones de tienda, error con `status="ready"` + lista vacía y Reintentar, paginación de 30 apps |
| `tests/service_store_spec.luau` | error de `catalog` publica `status="error"` (H-03) |
| `tests/structure_page_spec.luau` | H-01: `match.app_id` y `default_floating_size` con label descriptivo (no path crudo), path como micro texto, labels es/en; H-04: picker `match` (40+1 con borrador) y apps (40) paginados, todas las filas alcanzables y alto por página dentro del scroll |
| `tests/keybinds_page_spec.luau` | picker de acciones con 194 acciones: paginado, 194 filas alcanzables sin repetir y alto por página |
| `tests/page_spec.luau` | picker de acciones de Umbriel con 194 acciones: paginado, 194 filas alcanzables y alto por página |
| `tests/run.sh` | gate de glyphs contra `/usr/share/noctalia/assets/fonts/tabler.json` (saltea con aviso si no existe), claves i18n nuevas, `pager` en los chunks y `spec_pager` en la lista |


## P8g — fixes MEDIO de la revisión (2026-12-15)

- `spec_network_page` (+17 checks): contraseña con botón Conectar y borrador,
  vacío con `network.error.passwordEmpty`, red activa sin tarjeta, `bt.info`
  en `btRow`, paginadores wifi/bt y tono `warn` de `boot.no`.
- `spec_audio_page`: codec mapeado a i18n, `aud:pager`, Bypass/Cargar
  deshabilitados con EasyEffects apagado (sin pedido) y habilitados con EE vivo.
- `spec_presets_page` / `spec_backups_page`: alto del diff con la fila de
  nombre, paginadores `pr:list:pager`/`bk:list:pager` y `undoHint` ausente sin
  `pre_backup`.
- `spec_keybinds_page`: `release` es select sobre el inventario de acciones;
  chips de submapa con resumen `+N` y tooltip.
- `spec_noctalia` (+5): `validateBarOrder` acepta el inventario, rechaza barra
  desconocida, duplicados y lista vacía.
- `spec_structures` / `spec_structure_page`: `clearPath` borra la clave (plano y
  anidado) y elegir «(ninguno)» guarda el item sin `default_scratchpad`; la
  lista de items tiene pager.
- `spec_page`: `umb:no-results` cuando la query deja vacío el dominio activo.
- `spec_tailscale_page` / `spec_sunshine_page`: sin Conectar directo con
  `rootRequired`; paginadores de nodos y apps.
- `spec_pager` (+2): `splitBlocks` y `nodeHeight` reparten secciones por alto.


## P8d-2 — Sunshine apps CRUD/logs y Tailscale Serve/Funnel (2026-12-15)

Suite **5753 ok / 0 fallas** (39 chunks). Gates: `check_spacing` (`OK:
spacing`), `check_i18n` (802 claves, paridad es/en), `check_readme_table`,
`luau-compile` y `noctalia plugins lint`.

| Spec | Checks nuevos / qué cubre |
|---|---|
| `tests/sunshine_model_spec.luau` (+50) | `APPS_SCHEMA` (10 campos), `parseApps` ok/envRaw/appsRaw/claves desconocidas, `validateApp` por campo (`required`, `length`, `newline`, `duplicate`, `int`, `range`, `bool`, `prep`, name duplicado permitido al editarse a sí mismo), borrador `newAppDraft`/`draftFromApp`/`draftToApp`, `upsertApp` (alta/edición preservando env, apps previas y claves desconocidas), `deleteApp` (borrado e índice inválido), `serializeApps` (indent 2, env, clave desconocida, cmd, newline final), `parseLogs` (default 50, pedido 10, tope 300, nil/vacío) |
| `tests/sunshine_page_spec.luau` (+44) | botón Agregar y Editar/Eliminar por fila; formulario con name/cmd/working-dir/image-path/detached multilínea/prep do-undo/toggles/timeout; validación visible por campo (`required`, `duplicate`), guardar válido publica `sunshine-app-add`, editar precarga y publica `sunshine-app-save` con índice, eliminar pide confirmación y publica `sunshine-app-delete`; sección Logs con líneas, conteo, pager y Refrescar (`sunshine-logs`) |
| `tests/service_sunshine_spec.luau` (+41) | contrato de acciones; `sunshine-app-add` con backup `apps.json.<ts>`, tmp+rename sin residuos, restart y relectura; duplicado e índice inválido no escriben ni lanzan procesos; `sunshine-app-save` edita preservando env/apps; `sunshine-app-delete` quita la app; rollback si el restart falla (restaura archivo, error `sunshine.error.restart`, reintenta restart); escritura fallida no reinicia; `sunshine-logs` con fixture de 120 líneas (pide 10, tope 300) sin procesos |
| `tests/tailscale_model_spec.luau` (+13) | `parseServe({}, "No serve config")` vacío; JSON con `TCP`/`Web`/`Handlers`/`AllowFunnel` + texto funnel; sin funnel; nil; orden por puerto y modo http/https |
| `tests/tailscale_page_spec.luau` (+29) | al abrir publica `tailscale` + `tailscale-prefs` + `tailscale-serve-status`; sección Serve/Funnel con “sin configurar”, aviso de sólo lectura, botón Refrescar; con entradas muestra filas puerto→destino, chip `Funnel público`, sin vacío y sin botones de mutación |
| `tests/service_tailscale_spec.luau` (+20) | contrato de `tailscale-serve-status`; allowlist acepta `serve status --json` y `funnel status` (las negativas reset ya estaban); corre ambos comandos con 5 s y publica `data.serve` vacío/configurado |
| `tests/run.sh` | claves i18n de P8d-2 en paridad, acciones espejadas en `keys.luau`/`service.luau` |

## P8d-3/4 — Serve/Funnel por puertos y avanzadas (2026-12-15)

Suite **6247 ok / 0 fallas** (39 chunks). Gates: `check_spacing` (`OK:
spacing`), `check_i18n` (832 claves, paridad es/en), `check_readme_table`,
`luau-compile` y `noctalia plugins lint`.

| Spec | Checks nuevos / qué cubre |
|---|---|
| `tests/tailscale_model_spec.luau` (+71) | `validPort` (1..65535, normalizacion, invalidos), `validServeTarget` (solo `http://127.0.0.1:<p>`; rechaza localhost/0.0.0.0/https/unix/archivo/puerto 0), `serveArgs`/`serveOffArgs` contra la sintaxis real, `validCidrList` (vacios/octetos/prefijo/espacios/basura), `NETFILTER_MODES`, `prefArgAdvanced` (rutas vacias, netfilter enum, toggles, claves prohibidas) |
| `tests/service_tailscale_spec.luau` (+172) | allowlist negativa/positiva de serve/funnel add/off y flags avanzadas; gate de operator (sin operator → error sin ejecutar); Funnel sin `confirm=true` rechazado; target no loopback rechazado; argv exacto y 15 s de `serve-set`, `funnel-set`, `serve-off`, `funnel-off`; relectura de status; `set-adv` argv exacto, relee get+status; invalido no ejecuta; root publica `rootRequired` |
| `tests/tailscale_page_spec.luau` (+105) | sin operator: solo lectura + aviso `adv.operatorNeeded`; con operator: form de alta, Apagar por fila, avanzadas; Agregar pide confirmacion (Funnel con aviso y `confirm=true`); puerto invalido no abre confirmacion; Apagar con confirmar/cancelar; rutas CIDR invalidas no confirman, validas publican `tailscale-set-adv`; netfilter y toggles con confirmacion |
| `tests/sunshine_model_spec.luau` (+7) | `audio_sink` en `CONF_SCHEMA` (texto opcional), vacio valido, nombres PipeWire validos, espacios/`;` rechazados |
| `tests/sunshine_page_spec.luau` (+23) | inputs de `audio_sink` y `locale`; valores invalidos no publican, validos publican `sunshine-conf-set` |
| `tests/run.sh` | claves i18n de P8d-3/4 en paridad y acciones espejadas en `keys.luau`/`service.luau` |

### Captura de P8d-3/4 (sesión `wayland-1`)

Sesión `wayland-1` libre: se arrancó con `XDG_STATE_HOME=/tmp/noc-test/state`
apuntando la fuente `b3l0w-dev` a
`branches/settings-p8d34` (sin tocar `settings-dev`), `config-reload` cargó
`b3l0w/settings` desde `.../settings-p8d34/settings` y se navegó por IPC
(`nav {"page":"tailscale"}`). Captura `/tmp/p8d34-tailscale.png` (1280x720,
`grim`) revisada con visión: se ve estado real (BackendState, versión 1.106.5,
IPs, Key expiry), tarjeta operator y preferencias sin clipping. Sin operator
habilitado en el equipo, la sección Serve/Funnel queda en solo lectura y
Avanzado pide operator más abajo; el scroll de la vista no se pudo accionar en
la sesión headless (sin `wtype`), así que la captura del formulario editable y
de Avanzado queda pendiente y se cubre por specs (ver `bugs.md`). Al terminar
se cerró el panel y se detuvo la sesión.
