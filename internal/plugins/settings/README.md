# settings — backend de `b3l0w/settings`

Extensión privada de `b3l0w` que es **el único escritor** de configuración del
plugin `b3l0w/settings`. Cubre Umbriel (schema, lectura, escritura, validación e
`init` de includes) y Noctalia (lectura/escritura por IPC, export y presets con
copy-on-write), más backups y `doctor`.

Se invoca como `b3l0w settings <grupo> <comando>`: `b3l0w` despacha al binario
instalado `~/.local/lib/b3l0w/plugins/b3l0w-settings`, que sólo llama a
`settingscli.Run(os.Args[1:])`.

## Qué NO hace

- No implementa UI ni el plugin Luau (eso es B1+).
- No parsea tablas humanas del CLI: la tienda y las actualizaciones consumen
  `b3l0w ... --json` y las mutaciones invocan `b3l0w install|uninstall` con argv
  separado (`catalog`/`update`).
- No ejecuta `pacman`, `docker`, `sudo` ni shells: `exec.Command(bin, args...)`
  con allowlist `noctalia`/`umbriel`/`b3l0w`.
- No edita el Settings nativo de Noctalia ni su código C.
- No escribe opciones de hardware.

## Contrato

Todo comando escribe **JSON en stdout**; los diagnósticos van a stderr. Exit:
`0` ok, `1` uso/IO, `2` validación/conflicto. Ante error se emite
`{"ok":false,"error":"..."}` en stdout y el texto en stderr.

```text
b3l0w settings doctor
b3l0w settings umbriel schema [--refresh]
b3l0w settings umbriel get <key>
b3l0w settings umbriel snapshot
b3l0w settings umbriel set <key> <json-value> [--file=<dominio>]
b3l0w settings umbriel unset <key>
b3l0w settings umbriel validate
b3l0w settings umbriel init
b3l0w settings noctalia get <key>
b3l0w settings noctalia set <key> <json-value>
b3l0w settings noctalia export [--sanitized] [--json]
b3l0w settings preset list|show|apply|save|delete
b3l0w settings backup list|restore
b3l0w settings trial get|set|clear
b3l0w settings catalog apps|plugins|services|system
b3l0w settings catalog install|uninstall <name> [--yes]
b3l0w settings update check|status|doctor
b3l0w settings update channel [stable|edge]
```

`noctalia export` sin `--json` devuelve `{"toml":"..."}`; con `--json` devuelve
`{"config":{...}}` (el TOML parseado). `--sanitized` aplica la misma limpieza que
`preset save`.

## Paths

```text
~/.config/umbriel/config.toml                raíz; sólo se toca [include.optional]
~/.config/umbriel/b3l0w/*.toml               un archivo por dominio
~/.local/state/noctalia/settings.toml        state de Noctalia
~/.local/state/b3l0w/settings/presets/       shipped copiados
~/.local/state/b3l0w/settings/user/          copias del usuario
~/.local/state/b3l0w/settings/backups/       <timestamp>/<archivo> + manifest.json
~/.local/state/b3l0w/settings/schema-cache/  umbriel-<revision>.json
~/.local/state/b3l0w/settings/trial.json      trial general (auto-revert 15 s)
```

Overrides, pensados para tests (los tests nunca tocan la config real del usuario):

```text
B3L0W_SETTINGS_HOME              raíz de estado (~/.local/state/b3l0w/settings)
B3L0W_SETTINGS_UMBRIEL_DIR       ~/.config/umbriel
B3L0W_SETTINGS_NOCTALIA_STATE    archivo settings.toml de Noctalia
B3L0W_SETTINGS_NOCTALIA_BIN      binario noctalia
B3L0W_SETTINGS_UMBRIEL_BIN       binario umbriel
B3L0W_SETTINGS_PRESETS_DIR       presets shipped
B3L0W_SETTINGS_B3L0W_BIN         binario b3l0w (default `b3l0w` del PATH)
```

Mapa de dominios (`umbriel set` elige el archivo por prefijo; `--file` lo fuerza):

| Prefijo | Archivo |
|---|---|
| `appearance.`, `animation.`, `effects.`, `colors.` | `b3l0w/appearance.toml` |
| `window_rule`, `layer_rule` | `b3l0w/rules.toml` |
| `keybinds`, `global_shortcuts` | `b3l0w/keybinds.toml` |
| `input.` | `b3l0w/input.toml` |
| `layout.`, `workspace`, `scratchpad`, `overview.` | `b3l0w/windows.toml` |
| resto | `b3l0w/general.toml` |

## Lectura efectiva

`umbriel get` no lee un solo archivo: arma la lista real que Umbriel carga —
`config.toml` primero, después `[include].files` y `[include.optional].files`
en ese orden— y aplica **último gana**. Los includes se resuelven relativos a
`~/.config/umbriel`, con `~` y `$VAR` expandidos; un include ausente se saltea
sin error (optional). `source` es la ruta relativa del archivo que aportó el
valor (`config.toml`, `noctalia.toml`, `b3l0w/appearance.toml`) o `default`.

Una clave que está en un archivo pero no en el schema devuelve su valor: las
claves huérfanas se leen y se preservan, no se borran.

## Snapshot

`umbriel snapshot` devuelve **todos los escalares efectivos en una sola
corrida**: el schema se lee una vez y cada TOML se parsea una vez. Es lo que
usa el panel B2 para pintar cientos de controles sin un `get` por clave.

```json
{"revision":"v1.0.0-45-g...","count":501,"values":{
  "appearance.blur.enabled":{"value":true,"type":"bool","default":true,"source":"default"},
  "animation.border.duration_ms":{"value":null,"type":"int","source":"default"},
  "window_rule[].blur":{"value":true,"type":"bool","default":true,"source":"default"},
  "b3l0w.example":{"value":7,"type":"int","source":"config.toml","orphan":true}
}}
```

- `values` trae los tipos escalares del schema: `bool`, `enum`, `int`, `float`,
  `string`, `color`, `int_or_string` y los **arrays simples** `string_array` y
  `float_array` (el valor va como array JSON). Las tablas, arrays de tablas,
  mapas, uniones de tipo (`string_or_table`, `float_or_table`, …) y los
  patterns `<name>` quedan para B3: no aparecen. Las **plantillas escalares**
  (`ventana[].blur`) sí aparecen: el panel las muestra en solo lectura bajo
  «Reglas y plantillas» (P11). Las plantillas de **array**
  (`ventana[].tags`) no: no son una lista editable, son la forma de un item.
  Todo el subárbol `include.` queda afuera: es la mecánica del include, no un
  ajuste del usuario.
- La precedencia es la de `get` (`config.toml` + `[include].files` +
  `[include.optional].files`, último gana). `source` es el archivo relativo que
  aportó el valor o `default`.
- `default` es el del schema y se omite si no existe; en ese caso `value` puede
  venir `null` (clave válida sin valor en disco).
- `orphan:true` marca un escalar escrito en un TOML que el schema ya no
  declara, con `type` inferido y `source` real. No se borra.
- `count` es `len(values)` y `revision` la del schema. No lleva argumentos ni
  flags y **no escribe** ningún archivo de configuración.

## Escritura TOML

El escritor es propio (`toml.go`); sólo se usa `github.com/pelletier/go-toml/v2`
para **parsear** y para serializar bloques de tabla/array.

- **Escalar:** se localiza la tabla y la clave y se reemplaza **sólo esa línea**.
  Comentarios (de línea y de fin de línea), orden, indentación, el token citado
  original (`"Mod+Return"`) y claves desconocidas quedan intactos. Test de
  round-trip byte-idéntico salvo la línea.
- **Claves citadas:** la ruta se compara por segmentos TOML, así que
  `keybinds."Mod+Return"` y `[output."eDP-1"]` se reconocen; al insertar, un
  segmento que no es bare key se cita con `strconv.Quote`.
- **Arrays de escalares** (`position = [0, 0]`) se escriben en una línea. Sólo
  tablas y arrays de tablas (`window_rule`, `layer_rule`, `keybinds`,
  `scratchpad`, `workspace`) se serializan como bloque completo; los comentarios
  internos de ese bloque se pierden (avisado en el panel).
- **Cambio de forma:** pasar un valor inline a tabla (o al revés) borra la forma
  anterior —el bloque `[keybinds."Mod+T"]` o la línea `"Mod+T" = ...`— antes de
  escribir la nueva. Sin eso TOML falla con `cannot redefine existing table`. Si
  el padre ya existe no se repite su header; el bloque hijo se inserta al final
  de su sección. Los comentarios internos del bloque borrado se pierden.

- Escritura atómica (temporal en el mismo directorio + `rename`) y backup
  `<archivo>.bak-<timestamp>` más una copia en `backups/<timestamp>/`.
- Antes de escribir, `umbriel set` **asegura el include**: si
  `b3l0w/<dominio>.toml` no está en `[include.optional].files`, lo agrega
  (idempotente, con backup de `config.toml`). Sin eso `validate` pasaba y el
  valor no tenía efecto.
- Después de escribir se corre `umbriel config validate --json`; si falla se
  restaura el backup y se sale con exit 2. Si valida, se recarga con
  `umbriel msg config-reload`.
- `umbriel init` hace backup de `config.toml` antes de tocar los includes.
- Una clave que el schema ya no conoce se preserva: nunca se borra.

## Borrar una clave (`umbriel unset`)

`umbriel unset <key>` borra la clave del **archivo de dominio del plugin**
(`b3l0w/*.toml`). Es lo que usa el reset del panel: escribir el default en
vez de borrar dejaba el default *fijado* en el archivo del usuario y la fila
nunca volvía a `source: default`.

```json
{"ok":true,"key":"appearance.blur.enabled","file":"…/b3l0w/appearance.toml","backup":"20261231-024458-4","removed":true,"reloaded":true}
```

- Borra **sólo** la línea de la clave: comentarios, orden, claves desconocidas
  y las secciones que quedan vacías quedan intactos. Si la clave nombra una
  tabla, se borra el bloque entero con su cuerpo.
- Si el archivo de dominio queda **sin claves**, se borra el archivo y se saca
  su entrada de `[include].files` / `[include.optional].files` (un include de
  un archivo vacío no sirve).
- Backup + escritura atómica, `umbriel config validate` y
  `umbriel msg config-reload`, igual que `set`. Si la validación falla se
  restauran los archivos y el `config.toml` byte a byte y se sale con exit 2.
- Si la clave **no está** en ningún archivo del plugin: `{"ok":true,…,"removed":false}`
  con **exit 0**. Es idempotente: el reset se puede repetir sin efecto.
- Si la clave es una **plantilla** del schema (`ventana[].clave`): exit 2 con
  un error claro; no es una clave concreta y no se puede borrar.

## Presets

- `preset list` lee los shipped (`B3L0W_SETTINGS_PRESETS_DIR`) y los del usuario.
- `preset apply` hace backup de `settings.toml`, escribe el preset de forma
  atómica y recarga Noctalia. Con `--keep-overrides` mergea las claves que el
  usuario ya tenía distintas, comparando el state actual contra el snapshot del
  último preset aplicado (`preset-state.json`). Si no hay snapshot previo no se
  pueden detectar overrides: se aplica el preset y se informa
  `overrides_kept:false` por stderr.
- `preset save` guarda una copia **saneada** en `user/<slug>.toml`.
- `preset delete` sólo borra `kind=user`; los shipped dan exit 2.
- **Validación propia antes de escribir** (`preset_validate.go`):
  `noctalia config validate` es necesario pero no suficiente — avisa de tipos,
  enums conocidos y claves desconocidas, pero **no** de un widget que no
  existe ni de un `bar.<nombre>.position` fuera de enum. `preset apply`
  valida el preset (también los del usuario) y, si algo falla, sale con
  **exit 2 sin escribir `settings.toml` y sin crear backup**:
  - `position` tiene que ser `top|bottom|left|right`;
  - cada entrada de `start`/`center`/`end` tiene que ser un texto;
  - `group:<id>` tiene que existir en los `capsule_group` de **esa** barra;
  - el resto tiene que ser uno de los **32 widgets integrados** (con o sin
    sufijo `_N`), un `plugin:<id>` o una instancia definida en
    `[widget.<nombre>]` del mismo preset;
  - `[bar]` con sub-tablas de barra tiene que traer `bar.order`.
- Sanitización: fuera `[wallpaper]`, `[calendar.account.*]`, `[plugin_settings.*]`,
  segmentos de clave explícitos `secret|token|password|api_key|access_key|
  private_key|client_secret` (con límites `^`, `_`, `-`, `.`) y cualquier valor
  con una ruta `/home/...`. `keybinds` y `keyboard_layout` **no** se tocan.

## Noctalia

- `noctalia get` parsea la respuesta: JSON primero y, si viene `'light'` (TOML
  con comillas simples), saca una capa y desescapa.
- `noctalia set` **escribe el `settings.toml` del state** (backup + escritura
  atómica, el patrón de `preset apply`) y además manda `config-set` +
  `msg config-reload` por IPC. La persistencia la garantiza el backend: el
  IPC sólo garantiza el runtime.

```json
{"ok":true,"key":"bar.position","value":"bottom","file":"…/noctalia/settings.toml","backup":"20261231-024458-5","persisted":true,"reloaded":true}
```

- La escritura preserva el resto del archivo (comentarios, orden y claves
  ajenas): se edita la línea de la clave, no se reescribe el TOML entero.
- Si el IPC falla pero el archivo quedó escrito: **exit 0** con `ok:true`,
  `persisted:true`, `reloaded:false` y un `warning` que explica que el valor
  persiste pero el runtime no lo tomó (se aplica en el próximo arranque). Si
  la escritura del archivo falla, no se toca el IPC y se sale con error.


## Trial

El trial es el auto-revert: el panel guarda un cambio, avisa y lo revierte a
los 15 s si el usuario no dice "Keep". Para que sobreviva a que la VM del
panel se caiga, el estado del trial se persiste en el backend.

```text
b3l0w settings trial get
b3l0w settings trial set <json>
b3l0w settings trial clear
```

- `trial.json` vive en `~/.local/state/b3l0w/settings/trial.json` (en el
  estado, no en la config: es un estado del panel, no un ajuste del usuario).
  La escritura es atómica (temporal + rename) y tiene un timeout de 5 s.
- `previous` se guarda como **JSON crudo** (`json.RawMessage`): el backend no
  lo reinterpreta ni lo reordena. El valor vuelve idéntico (mismas claves,
  mismos tipos, mismos números); sólo se le normaliza el espacio en blanco.
  La serialización **no escapa el HTML** (`<`, `>` y `&`): con el escape
  default un `previous` con `&` volvería como `\u0026` y el panel dejaría de
  reconocer su propio valor.

```json
{
  "id": "trial-<ms>-<target>",
  "kind": "structure",
  "target": "output",
  "previous": {},
  "created_at": 1760000000,
  "expires_at": 1760000015000
}
```

- `get` sin archivo devuelve `{"trial":null}` con exit 0: no hay trial y el
  panel sigue normal. Un `trial.json` ilegible o incompleto sale con **exit 2**
  (`trial.json ilegible: ...`): el panel no puede auto-revertir algo que no
  entiende, y un exit 1 (IO) lo haría pensar que es un problema de escritura.
- `set` exige `id`, `kind` (`structure` o `keybinds`), `target`, `previous` y
  `expires_at > 0`. JSON inválido, kind desconocido o un campo faltante salen
  con **exit 2** y no dejan archivo escrito. `created_at` es opcional: si el
  panel no lo manda, lo completa el reloj del backend.
- `clear` borra el archivo y **no falla** si no existe: el panel limpia el
  estado best-effort y no debe frenar por eso.
- El JSON viaja como **un único argumento** (argv separado, sin shell): un
  `previous` con comillas o saltos de línea no se rompe.

## Backups y restore

- `backup list` devuelve `id`, `created_at`, `files` y **`targets`**: los
  destinos reales de cada archivo del backup. Sin `targets` la UI no puede
  mostrar a dónde restaura.
- El orden de `backup list` es por creación, más nuevo primero: `created_at`
  y, si dos backups caen en el mismo segundo, `seq` (la secuencia del sufijo
  del id: `-2`, `-3`, … comparada como número, no como texto). `seq` viaja en
  el JSON; los ids viejos no cambian (el backup sin sufijo es `seq` 1).
- `backup restore <id>` **antes de escribir** valida todos los targets del
  manifest (target no vacío, legible si existe) y lee los bytes actuales de
  los que existen. Después crea un **backup previo** del estado actual
  (`pre_backup`) y recién entonces escribe. Si la validación o el backup
  previo fallan, no se escribe un solo archivo: un restore a medias es peor
  que un restore que no ocurre.

```json
{"ok":true,"id":"20260113-101500","restored":["appearance.toml"],
 "targets":["/home/u/.config/umbriel/b3l0w/appearance.toml"],
 "pre_backup":"20260113-101500-2"}
```

- `pre_backup` es un id de backup más: con él el restore se deshace (volver a
  restaurar ese backup devuelve el estado previo al restore).
- Si una escritura falla a mitad, el backend revierte los targets ya
  escritos con los bytes que había leído y borra los que el restore creó. Si
  el rollback también falla, el error original manda y el `pre_backup` queda
  en disco para deshacer a mano.
- El pre-backup se crea aunque no haya archivos que preservar: siempre hay un
  id al que volver.

## Tienda y actualizaciones (`catalog` / `update`)

Los comandos nuevos ejecutan el CLI con `exec.Command(bin, args...)` (argv
separado, sin shell) y le agregan `--json` a las lecturas. Devuelven **el mismo
objeto JSON del CLI**, sin reescribirlo; si el CLI falla o devuelve algo que no
es un objeto JSON, sale `{"ok":false,"error":"..."}` y exit 1 (uso/IO). Las
mutaciones exigen `--yes` (sin él: exit 2, conflicto) y validan el nombre
(`^[a-z0-9][a-z0-9._-]*$`, `system` reservado).

| Comando settings | Invoca | Shape (claves) |
|---|---|---|
| `catalog apps` | `b3l0w list --json` | `{"ok":true,"programs":[{"name","version","path","installed","error"?}]}` |
| `catalog plugins` | `b3l0w plugins list --json` | `{"ok":true,"plugins":[{"id","name","version","plugin_api","repo"?,"installed","installed_version"?,"origin"?,"enabled","update_available","catalog_behind"?}]}` |
| `catalog services` | `b3l0w services list --json` | `{"ok":true,"services":[{"id","name","repo","image"?,"description"?,"state","status","installed","installed_variant"?,"health"?,"provider"?,"variants"?,"available"?,"gpu"?,"ports"?}]}` |
| `catalog system` | `b3l0w system --json` | `{"ok":true,"profiles":[{"name","packages","aur","flatpak","own","services","groups","files"}]}` |
| `catalog install\|uninstall <n> --yes` | `b3l0w install\|uninstall <n>` | `{"ok":true,"action":"install\|uninstall","name":"<n>","output":"..."}` |
| `update check` | `b3l0w update --check --json` | `{"ok","version","available":[{"kind":"system\|plugin\|desktop","name","count"?,"installed_version"?,"latest"?}],"system":{"updater"?,"available","repo","aur","error"?},"programs":[...],"plugins":[...],"desktop":{"channel","ok","packages":[{"name","installed"?,"remote"?,"update_available","catalog_behind"?}],"error"?},"releases":[{"name","repo"?,"tag"?,"signed","error"?}]}` |
| `update status` | `b3l0w status --json` | `{"ok":true,"version","base":{...},"programs":[...],"plugins":[...]}` |
| `update doctor` | `b3l0w doctor --json` | `{"ok","checks":[{"name","ok","level":"ok\|warn\|error","detail"}]}` |
| `update channel [stable\|edge]` | `b3l0w channel [canal] --json` | `{"ok":true,"channel":"stable\|edge"}` |

`update check` sale con exit 1 cuando `ok:false` (AUR del escritorio sin
consultar, sistema sin actualizador, plugins ilegibles). `update channel` valida
`stable|edge` antes de invocar al CLI (inválido: exit 2).

`update_available` es true solo si `latest` es semver mayor que la instalada
(o si difieren sin ser semver); `latest < installed` da `update_available:false`
y `catalog_behind:true` ("catálogo atrasado"), y no aparece en `available[]`.

### Flags `--json` del CLI

`b3l0w list`, `b3l0w plugins list` (o `b3l0w plugins`), `b3l0w services list`
(o `b3l0w services`), `b3l0w system` (o `system list`), `b3l0w status`,
`b3l0w doctor`, `b3l0w update --check` y `b3l0w channel [stable|edge]` aceptan
`--json`. `system diff --json` devuelve `{"ok":true,"equal":bool,
"builtin_bytes":N,"remote_bytes":N}` con exit 1 si difieren.

## Dependencia

`github.com/pelletier/go-toml/v2` — sólo parseo y serialización de bloques. El
patcher de líneas es propio. Es la única dependencia nueva de este módulo.

## Claves del módulo

| Archivo | Contenido |
|---|---|
| `backend.go` | paths y env, runner con allowlist/timeouts, errores y códigos, trial (get/set/clear), backups, restore con pre-backup, `doctor` |
| `toml.go` | lectura/parseo, patcher de línea, reemplazo de bloque, borrado de una clave, escritura atómica |
| `umbriel.go` | schema cacheado, `get`/`set`/`unset`/`validate`/`init`, mapa de dominios, snapshot con arrays simples |
| `noctalia.go` | `get`/`set` (escribe el state + IPC)/`export` por IPC y sanitización compartida |
| `presets.go` | list/show/apply (COW y overrides)/save/delete |
| `preset_validate.go` | validación propia del preset: 32 widgets integrados, enum `position`, grupos `capsule_group` por barra y `bar.order` |
| `store.go` | `catalog` y `update`: invoca `b3l0w --json` y `install|uninstall` con argv separado, allowlist sin shell |
| `cli/` | parseo de argumentos, dispatch y shapes JSON (`store.go` despacha `catalog`/`update`) |
