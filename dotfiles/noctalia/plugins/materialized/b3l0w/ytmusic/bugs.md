# bugs.md — revisión de integridad del front (bloques B+C) de `b3l0w/ytmusic`

Revisor: subagente de integridad del front. Worktree
`/home/b3low-z3r0/Documents/Github/Plugins/branches/ytmusic`, rama
`rework/ytmusic-modular`, HEAD `55546a8`, árbol limpio salvo este archivo.

Método: lectura completa de `ytmusic/README.md` y contraste de **cada afirmación
factual** contra el código real (`archivo:línea`), barrido por dominio
(`service`, `lib/service/*`, `lib/screen/*`, `lib/screen/views/*`, `lib/*`,
`mini`, `widget`, entries), greps de las prohibiciones del UI CONTRACT
(`wrap`, `layout_mode`, `width = "fill"`, `flexGrow`+`height`, `panel.render`,
`noctalia.state.set`, hex, scroll horizontal), lectura del contrato de la
familia (`noctalia-plugin-development` §reglas 2/5/9/10, `ui-and-layout.md`
§13 y §Estados) y lectura de las tres capturas de `docs/plans/evidence/`.

Verificación corrida: `bash ytmusic/tests/run.sh` → **tests=0** (i18n 57,
compile OK, 33/33 puro, 43/43 service, 33/33 shell);
`verificar-readmes.py ytmusic` → **readme=0**;
`git status --short` → sólo `?? ytmusic/bugs.md`. El runner **no** falla: no
hay hallazgo de runner roto.

---

## 1. Afirmaciones del README contra el código

| # | Afirmación (README) | Real (archivo:línea) | Coincide |
|---|---|---|---|
| 1 | "Plugin de Noctalia (API 56)" | `plugin.toml:4` `plugin_api = 56` | Sí |
| 2 | "No usa `wrap`, scroll horizontal, `width = "fill"` ni `layout_mode`" | `wrap`: 0 coincidencias en producción (sólo `tests/spec_shell.luau`); `layout_mode`: 0; `width = "fill"`: 0 en `.luau` — **pero `plugin.toml:119` declara `width = "fill"`** | **No** (H-M9) |
| 3 | "Cuatro modos: compacto (740), flotante (1160), pantalla completa (fill) y mini (380)" | `plugin.toml:95,104,119,132`; `lib/panel_size.luau:20,23` | Sí |
| 4 | "Ocho vistas: Inicio, Rankings, Buscar, Cola, Descubrir, Sin conexión, Biblioteca y Ajustes" | `lib/screen/engine.luau:172-181` (8 tabs); sidebar dibuja las 8 (`lib/sidebar.luau:60`); en compacto/flotante sólo 4 (`engine.luau:424`, `chrome.luau:60`) | Parcial (H-M16) |
| 5 | "Radio automática desde cualquier tema" | `lib/service/actions.luau:40-47` (`play_item`/`radio` → `playback.startRadio`) | Sí |
| 6 | "autoplay al terminar la pista" | `lib/service/playback.luau:264-272` | Parcial (H-A4) |
| 7 | "Paginación real: 'cargar más' con `continuation` y páginas que no repiten filas" | `lib/screen/views/feed.luau:153-162`; `lib/service/feeds.luau:17-32` (dedupe por `videoId`), `:48-52` (`--continuation`) | Sí |
| 8 | "Portadas locales bajadas por el CLI (`--thumbs`)" | `lib/service/state.luau:90-105` | Sí |
| 9 | "i18n en/es con claves anidadas" | `translations/{en,es}.json` anidados, 57 hojas en paridad (`tests/check_i18n.py`) | Sí |
| 10 | "densidad compacta/cómoda/amplia" | `plugin.toml:49-57`; `lib/prefs.luau:36-42`; `lib/tokens.luau:14` | Sí |
| 11 | "animación con fin de tick" | `lib/screen/engine.luau:429-439` (`setNeedsFrameTick(false)` al llegar a 1) | Sí (H-M3) |
| 12 | "Teclado: `g` alterna Cola/Inicio, `Prior`/`Next` pagina, `Home` vuelve" | `lib/screen/engine.luau:476-502`; `capture_keys` en los 4 paneles (`plugin.toml:99,111,121,135`) | Sí (H-B3, H-B4) |
| 13 | "Widget de barra con título opcional" | `lib/prefs.luau:10-13`; `widget.luau:50-60` | Sí |
| 14 | "click para abrir el panel configurado" | `plugin.toml:88` `left = "panel-toggle b3l0w/ytmusic:mini"` (el host maneja el click); `widget.luau:75-77` queda sin efecto | **No** (H-A1) |
| 15 | Claves `home/_charts/_search/_queue/_player/_status/_request/_screen` | `lib/keys.luau:14` (8 únicas; `tests/spec_pure.luau:23`) | Sí |
| 16 | "Un request es `{ action, nonce, ... }`" | `lib/screen/engine.luau:187-191`; `lib/service/actions.luau:89-107` | Sí |
| 17 | "los nonces repetidos se descartan" | `lib/service/actions.luau:93-99` compara **sólo** con el nonce anterior | Parcial (H-M13, H-A2) |
| 18 | Acciones `home, charts, search, more, play_item, radio, next, prev, pause, stop, shuffle, seek, queue, status, screen` | `lib/service/actions.luau:18-87`: las 15 coinciden una a una | Sí |
| 19 | "Entries: `b3l0w/ytmusic:panel`, `:float`, `:full` y `:mini`" | `plugin.toml:93,102,116,125`; `lib/keys.luau:17,20-22` | Sí |
| 20 | "El CLI es `b3l0w ytmusic <comando> --json`" | `lib/cli.luau:18-24,28-43` | Sí |
| 21 | "`plugin.toml` \| 137 \| Manifest: settings, cuatro paneles, widget y `capture_keys`" | 137 líneas reales; `[[setting]]`×6, `[[panel]]`×4, `[[widget]]`×1, `capture_keys`×4 | Sí |
| 22 | Tabla `## Archivos`: línea por archivo | Las 37 filas coinciden con `wc -l` real (incluido `tests/` = 903) | Sí (H-B8) |
| 23 | "Una sola boca de estado. Sólo `state.luau` publica en `noctalia.state`" | `state.luau:116,160,171,185,193` **y además** `engine.luau:190`, `widget.luau:37`, `mini.luau:42` | **No** (H-M8) |
| 24 | "Una sola fuente de geometría… el resto no hardcodea 720/1120/660/820" | Esos 4 números no aparecen fuera de comentarios; pero el alto de fila (54/62/70) y el gap (6) están duplicados | Parcial (H-M4) |
| 25 | "`lib/theme.luau` \| 166 \| Colores por rol del tema, con derivación si el rol falta" | `lib/theme.luau:71,76,138,148,152,156` caen a **hex literal**, no a derivación | Parcial (H-M7) |
| 26 | "`lib/ui.luau` \| 180 \| Kit de header, card, chip, fila, estados, tabs y pager" | El módulo expone las 13 funciones, pero **sólo se usa 1** (`closeAction`) | Parcial (H-M2, H-M14) |
| 27 | "`lib/keys.luau` \| 24 \| Id del plugin, claves de estado e ids de entries" | `M.panel` (línea 17) no lo consume nadie | Parcial (H-A1, H-M14) |
| 28 | "`lib/sidebar.luau` \| 73 \| Menú lateral del full con las ocho vistas" | 73 líneas; 8 ítems desde `C.TABS` | Sí |
| 29 | "`lib/screen/views/queue.luau` \| 98 \| Cola con cursor y paginación que saltea filas" | 98 líneas; cursor `queue.luau:28`, paginación `:19-24` | Sí |
| 30 | "`lib/screen/views/discover.luau` \| 41 \| Puntos de partida reales: Rankings y Buscar" | 41 líneas; sólo Chart/Search (`:19-37`), sin acciones inexistentes | Sí |
| 31 | "`lib/screen/views/library.luau` \| 39 \| Estado vacío honesto de biblioteca" | 39 líneas; sin acciones inventadas | Sí |
| 32 | "`lib/screen/views/settings.luau` \| 35 \| Resumen de ajustes del plugin" | 35 líneas; muestra valores **hardcodeados**, no los reales | Parcial (H-M5) |
| 33 | "Sin acciones inventadas. Lo que el backend no expone se muestra como estado vacío" | `playerbar.luau` sin like/repeat/volumen ✓; pero `settings.luau:26` muestra "Máxima (bestaudio)" sin ajuste ni flag de calidad | Parcial (H-M5) |
| 34 | "Tests en el repo, no en el release" | `tests/` con `run.sh`, `inline.py`, `host_stub.luau`, 3 specs; `plugin.toml` no lista `tests/` | Sí |
| 35 | "`lib/screen/engine.luau` \| 591 \| … render, open/close y teclado" | 591 líneas; `panel.render` sólo en `engine.luau:327,366` | Sí (H-B10) |

Leyenda de la columna "Coincide": **Sí** = afirmación respaldada por el código;
**Parcial** = el código la cumple sólo en parte o con una condición no dicha;
**No** = el código contradice la afirmación.

---

## 2. Hallazgos

### ALTO

#### H-A1 — El click del widget abre el **mini**, no "el panel configurado"; el ajuste `panel_mode` queda inerte
- **archivo:línea** — `ytmusic/plugin.toml:85-90`, `ytmusic/widget.luau:75-77`, `ytmusic/lib/prefs.luau:16-28`, `ytmusic/lib/keys.luau:17`
- **Consecuencia** — El manifest declara `[widget.actions] left = "panel-toggle b3l0w/ytmusic:mini"` y su propio comentario dice "El click izquierdo abre el mini player". Una acción de manifest **reemplaza** al callback del script (la familia exige `middle="none"` para que corra `onMiddleClick`: `references/ui-and-layout.md:281`). Por lo tanto `widget.luau:76` (`togglePanel(prefs.panel_id(PLUGIN))`) no se ejecuta: el widget siempre abre el mini. Consecuencias: (a) el README (línea 42) afirma un comportamiento que no ocurre; (b) el ajuste `panel_mode` del manifest (`plugin.toml:21-31`, opciones compact/float/full) no tiene **ningún** efecto observable — `prefs.panel_mode()` sólo alimenta `prefs.panel_id()`, que sólo se usaba en el `onClick` muerto; (c) `keys.M.panel` (`keys.luau:17`) es código muerto; (d) la vista de Ajustes muestra "Modo del panel" con el modo del **entry abierto** (`settings.luau:22-23,30`), no con el ajuste, así que el usuario ve un valor que no controla.
- **Fix** — Elegir una de las dos semánticas y dejarla explícita: (1) mantener el mini como único destino del click → borrar `prefs.panel_id`/`panel_mode`/`keys.M.panel`, sacar el ajuste `panel_mode` del manifest y corregir el README a "click abre el mini"; o (2) que el click respete `panel_mode` → poner `left = "none"` en `[widget.actions]`, dejar `onClick` vivo y usar `keys.M.panel` como única fuente de ids (`prefs.panel_id` debería derivar de `keys`, no de literales `":panel"/":float"/":full"`).

#### H-A2 — Los nonces se construyen con `os.clock()` (tiempo de CPU) y colisionan entre superficies: el service descarta requests
- **archivo:línea** — `ytmusic/lib/screen/engine.luau:183-190`, `ytmusic/mini.luau:31-43`, `ytmusic/widget.luau:35-41`, `ytmusic/lib/service/actions.luau:93-99`
- **Consecuencia** — La familia prohíbe explícitamente `os.clock()` para nonces/debounce: "`os.clock()` es tiempo de CPU, no de pared → usá `noctalia.nowMs()`" (`SKILL.md` §"Errores que no avisan", `references/ipc-and-services.md:197`). `os.clock()` **no avanza con el panel quieto**: entre dos clicks separados por segundos, el prefijo de ms puede ser idéntico. Dentro de una superficie el contador desempata (`S.requestCount`), pero **entre superficies** el formato no: `engine.luau` usa `"<ms>:<n>"` y `mini.luau`/`widget.luau` usan `"<ms>:m<n>"`/`"<ms>:w<n>"`. Si el host corre las entries en el mismo proceso (o comparte reloj de CPU), el compacto y el full arrancan su contador en 0 y pueden emitir el mismo nonce; `actions.luau:95-97` descarta el segundo como repetido ⇒ **se pierde un request** (p. ej. el play del full): "hago clic en reproducir y no suena", de forma intermitente. Además el nonce deja de ser un sello temporal real (dos requests con el mismo `ms` son indistinguibles en el log).
- **(verificar)** — Depende del modelo de procesos del host: si cada entry corre en un proceso/VM con reloj de CPU independiente, la colisión entre superficies no ocurre y el defecto queda en "nonce no monotónico + ts no real". El incumplimiento de la regla de la familia (`noctalia.nowMs()`) es cierto en los tres casos.
- **Fix** — `noctalia.nowMs()` (epoch ms, único con subsegundo) en las tres superficies y un sufijo por superficie (id de entry) para que dos VMs nunca colisionen: `payload.nonce = tostring(noctalia.nowMs()) .. ":" .. <entry-id> .. ":" .. contador`. Añadir en `tests/spec_service.luau` un caso con dos nonces iguales no consecutivos (ver H-M13).

#### H-A3 — `noctalia.state.get(nil)` en cada render de las vistas Discover/Offline/Biblioteca/Ajustes
- **archivo:línea** — `ytmusic/lib/screen/engine.luau:49` (`FEED_KEY` sólo tiene `home/charts/search`), `:202-208` (`feedTable` → `snapshot(kind, FEED_KEY[kind])`), `:289` (`render` calcula `feedItems(kind)` con `kind = S.screen`), `:277` (`selectView` → `#feedItems(id)`), `ytmusic/lib/screen/content.luau:38-43`
- **Consecuencia** — Con `S.screen` en `discover`, `offline`, `library` o `settings`, `FEED_KEY[kind]` es `nil` y el panel llama `noctalia.state.get(nil)`: clave nula, fuera del contrato de la API. Si el host no la tolera, el render lanza y **4 de las 8 vistas del sidebar quedan en blanco** (y con un error por frame). El arnés no lo ve: `tests/host_stub.luau:76` (`get = function(clave) return VALUES[clave] end`) devuelve `nil` sin quejarse — el mismo patrón de "el arnés estaba verde" que la familia documenta (`SKILL.md` §"Errores que no avisan": *"Una vista reventá al abrirla y el arnés estaba verde"*). Las capturas sólo muestran Home, así que el defecto nunca se vio.
- **Fix** — Que `feedTable` no consulte el store para kinds sin feed: `local key = FEED_KEY[kind]; if key == nil then return { items = {} } end`, y en `render`/`selectView` no llamar `feedItems` fuera de `home/charts/search`. Añadir al `host_stub` un `state.get` que **falle con clave no-string**, para que el arnés reproduzca la host real.

#### H-A4 — `S.advancing` no se limpia en la rama sin sesión: el autoplay queda muerto tras el primer tema
- **archivo:línea** — `ytmusic/lib/service/playback.luau:264-272` (pone `S.advancing = true`), `:122-130` (`step` retorna temprano si `S.session == ""`, sin limpiar la bandera), `:142` (único sitio que la limpia, dentro del callback del CLI)
- **Consecuencia** — El auto-avance se dispara cuando el track termina (`playback.luau:269`). Si no hay sesión —el caso real de una reproducción arrancada **fuera** del plugin (`b3l0w ytmusic play`), que el propio service describe en `service.luau:28-31`—, `step("next")` entra en la rama sin sesión, llama `startRadio` y **retorna sin limpiar `S.advancing`**. El `startRadio` posterior tampoco la limpia. A partir de ahí `refreshPlayer` corta en `playback.luau:266-268` en cada refresco ⇒ **la radio no avanza más**: la música se detiene al terminar el primer tema. Contradice el README (línea 34) y el ajuste `autoplay`.
- **Fix** — Poner `S.advancing = false` en `startRadio` (al publicar la sesión) y en la salida temprana de `step`, y añadir un caso en `tests/spec_service.luau` que simule: sin sesión → `ended` → `next` → `radio` → `ended` otra vez ⇒ debe haber **dos** avances.

### MEDIO

#### H-M1 — El estado vacío de la Cola muestra el feed "home" y su "Reintentar" recarga Inicio
- **archivo:línea** — `ytmusic/lib/screen/views/queue.luau:15-18` (`props.emptyState(C, "home")`), `ytmusic/lib/screen/content.luau:31` (le pasa `feed.emptyState`)
- **Consecuencia** — Con la cola vacía, el panel muestra el mensaje/loading/error del feed **home** y el botón "Reintentar" manda `action = "home"`: el usuario cree que reintenta la cola y en realidad recarga Inicio. Si el home está cargando, la Cola muestra "cargando…" aunque la cola sea vacía de verdad.
- **Fix** — Un `emptyState` propio de la cola (mensaje "la cola está vacía", acción `queue`) o, como mínimo, `props.emptyState(C, "queue")` con un `feedTable("queue")` que exista.

#### H-M2 — El kit de UI está muerto y los estados loading/empty/error no cumplen el contrato
- **archivo:línea** — `ytmusic/lib/ui.luau:13-178` (13 funciones; **sólo** `closeAction` se usa: `lib/screen/chrome.luau:39`), `ytmusic/lib/screen/views/feed.luau:67-88` (estado vacío propio), `ytmusic/lib/screen/engine.luau:381` (`C.t = T`)
- **Consecuencia** — El UI CONTRACT §7 exige: loading = `kit.loadingState()` con copy "Cargando…"; error = `kit.errorState(mensaje)` + Reintentar; empty = icono + mensaje + Reintentar. El código real: (a) no usa `kit.loadingState`/`kit.errorState`; (b) el **error se dibuja igual que el vacío** —mismo glifo "music", mismo `theme.muted()` (`feed.luau:77-78`), sólo cambia el texto ⇒ el usuario no distingue "falló" de "no hay nada"; (c) el copy es `"cargando…"` en minúscula (`translations/es.json` `panel.loading`), no "Cargando…". Además 179 de las 180 líneas de `lib/ui.luau` son código muerto y el README las presenta como superficie en uso.
- **Fix** — Usar el kit en `feed.emptyState`: `kit.loadingState()` mientras `data.loading`, `kit.errorState(data.error)` cuando hay error (color `danger`), `kit.emptyState(...)` en el vacío, y `kit.retry` con la acción correcta. Subir el copy a "Cargando…" en `es.json`/`en.json`. Borrar del kit lo que no se use.

#### H-M3 — La animación no se rearma al cambiar de vista o de página: las filas quedan al 85 % de opacidad
- **archivo:línea** — `ytmusic/lib/screen/engine.luau:268` (`selectView` pone `S.anim.t = 0` y **no** llama `panel.setNeedsFrameTick(true)`), `:463` (el único `setNeedsFrameTick(true)`, en `open`), `:429-439` (`onFrameTick` lo apaga al llegar a 1), `ytmusic/lib/screen/views/feed.luau:14-17,133,149` (mismo patrón en el paginador)
- **Consecuencia** — Tras el primer render el tick queda apagado. Al cambiar de pestaña o de página, `S.anim.t` vuelve a 0 pero nadie pide ticks ⇒ `anim.stagger(index, ease_out(0), 0.04)` vale 0 y **toda la lista queda con `alpha = 0.85` de forma permanente** (filas lavadas) hasta que se reabra el panel. El ajuste "Animaciones" (fundido y escalonado) no se ve nunca en un cambio de vista.
- **Fix** — Un helper `C.restartAnim()` que haga `S.anim.t = 0; panel.setNeedsFrameTick(true)` y usarlo en `selectView`, en el paginador de feed/queue y en `onSubmit` de búsqueda.

#### H-M4 — Geometría duplicada: alto de fila, gap de feed, thumb y portada del mini
- **archivo:línea** — `ytmusic/lib/screen/engine.luau:83-88` (`THUMB = 42`, `ROW_H_BY_DENSITY = {54,62,70}`), `:131` (`rowHeight() + 6`), `ytmusic/lib/tokens.luau:14,22,28` (`row`, `thumb`, `miniCover`), `ytmusic/lib/panel_size.luau:30,104-106` (`FEED_GAP`, `rowHeight`), `ytmusic/mini.luau:70,73` (`160` literal)
- **Consecuencia** — El alto de fila existe en tres lugares (`tokens.row`, `ROW_H_BY_DENSITY`, `panel_size.rowHeight`) y el gap de feed en tres (`tokens`/`panel_size.FEED_GAP`, el `6` de `engine.luau:131`, los `gap = 6` de las vistas). `pageSize()` calcula con `tokens.row` mientras la fila que se dibuja usa `ROW_H_BY_DENSITY`: si uno cambia, el cálculo de páginas y el alto real de la fila se desincronizan (filas cortadas o huecos). `tokens.layout.thumb` y `tokens.layout.miniCover` no los usa nadie y sus valores están reescritos a mano. La regla 9 de la familia lo prohíbe: "Si la fórmula de alto/ancho aparece en dos lugares, ya hay dos fuentes de verdad".
- **Fix** — Una sola fuente: `panel_size.rowHeight(density)` y `panel_size.FEED_GAP` para todo; borrar `ROW_H_BY_DENSITY` y `THUMB` de `engine.luau` y usar `tokens.layout.thumb`/`miniCover` (o `panel_size`) en `mini.luau`.

#### H-M5 — La vista de Ajustes muestra valores inventados en vez de la configuración real
- **archivo:línea** — `ytmusic/lib/screen/views/settings.luau:26-27` (`panel.setting.quality.value` = "Máxima (bestaudio)", `panel.setting.region.value` = "Automática"), `ytmusic/plugin.toml:59-71` (sí existe un ajuste `region`), `ytmusic/lib/service/state.luau:78-84` (`region()` lee el ajuste real), `ytmusic/lib/service/feeds.luau:41-45` (el `--country` real)
- **Consecuencia** — "Región: Automática" se muestra **siempre**, aunque el usuario haya configurado `region = "AR"`: el panel afirma algo falso y esconde el valor con el que realmente se pide el ranking. Y "Calidad de audio: Máxima (bestaudio)" no corresponde a ningún ajuste del manifest ni a ningún flag que el plugin mande al CLI: es una capacidad inventada, contra la decisión del README "Sin acciones inventadas".
- **Fix** — Leer la config real en la vista (`noctalia.getConfig("region")`, con fallback a "Automática" sólo si está vacía) y **eliminar la fila de calidad** hasta que exista el ajuste y el flag; o agregar `[[setting]] quality` y pasarlo al CLI.

#### H-M6 — La fila de "Animaciones" reusa las claves del ajuste de portadas
- **archivo:línea** — `ytmusic/lib/screen/views/settings.luau:24` (`on_off` toma `panel.setting.covers.on/off`) y `:29` (lo usa para la fila `panel.setting.animations`)
- **Consecuencia** — El valor de Animaciones se pinta con el texto del ajuste "Descargar carátulas" ("Sí"/"No" en es, "On"/"Off" en en). Hoy se ve correcto por casualidad; si el copy de portadas pasa a "Activado/Desactivado", la fila de Animaciones dirá "Animaciones: Activado" sin que nadie lo haya pedido. `check_i18n` no lo detecta porque la clave existe.
- **Fix** — Claves propias `panel.setting.animations.on/off` en en/es y usarlas en `settings.luau:24`.

#### H-M7 — `theme` cae a hex literales (incluido texto blanco) en vez de derivar
- **archivo:línea** — `ytmusic/lib/theme.luau:76` (`on_surface` → `"#FFFFFF"`), `:71` (`surface` → `"#808080"`), `:138` (`accent` → `"#D7827E"`), `:148,152,156` (`warn/danger/info` → hex fijos); README línea 74
- **Consecuencia** — El README afirma "Colores por rol del tema, **con derivación si el rol falta**": la derivación existe sólo para `muted/dim/chip/raised/border` (`theme.luau:92,101,115,132`). Para texto, superficie, acento y semánticos el fallback es un hex fijo — exactamente el error que la cabecera del módulo dice haber corregido ("fallbacks oscuros asumiendo siempre modo oscuro"): con un tema claro que no defina `on_surface`, el texto sale **blanco sobre claro** (ilegible) y el acento queda en un salmon que no pertenece a la paleta. La familia lo prohíbe sin excepción: "ningún hex de superficie, texto o borde".
- **Fix** — Derivar también esos roles mezclando los roles que el tema sí define (como ya se hace en `muted`/`dim`), por ejemplo `onSurfaceBase()` = `rol("on_surface") or rol("background") or mix(rol("primary"), "#000000", 0.2)`, y dejar el hex literal como **último** recurso con un comentario que lo justifique.

#### H-M8 — La decisión "Una sola boca de estado" es falsa tal como está escrita
- **archivo:línea** — README líneas 110-111 y plan §3/§10 ("sólo `state.luau` publica en `noctalia.state`"); contra `ytmusic/lib/screen/engine.luau:190`, `ytmusic/widget.luau:37`, `ytmusic/mini.luau:42`
- **Consecuencia** — Tres archivos más escriben en `noctalia.state` (la clave `_request`). El invariante real es "sólo el **service** publica el estado del plugin; el front sólo publica la clave de request". Con la frase actual, cualquier revisor futuro que la tome literal concluye que el front no debe tocar `noctalia.state` y rompe los tres escritores de request.
- **Fix** — Reescribir la decisión: "Una sola boca de estado del service: `lib/service/state.luau` es el único que publica estado (`home/charts/search/queue/player/status/screen`). El front sólo publica la clave `_request`, que es un canal de ida".

#### H-M9 — El README afirma que no se usa `width = "fill"`, pero el manifest lo declara
- **archivo:línea** — README líneas 25-26 contra `ytmusic/plugin.toml:119` (`width = "fill"`, `height = "fill"` en `:120`)
- **Consecuencia** — La frase es una afirmación factual comprobable y es falsa: quien lea el README y greppee el repo encuentra `width = "fill"` en el manifest del panel full. Rompe la confianza en el resto de las afirmaciones negativas del README (que es justo lo que este review verifica).
- **Fix** — Reescribir: "No usa `wrap`, scroll horizontal ni `layout_mode`; la geometría del código es numérica y sale de `panel_size`. El manifest declara `fill` **sólo** para la entry `full`".

#### H-M10 — El tooltip del widget tiene literales en español fuera del i18n
- **archivo:línea** — `ytmusic/widget.luau:67-71` (`"en pausa"`, `"parado"`)
- **Consecuencia** — Con el shell en inglés, el tooltip del widget dice "parado" / "en pausa" en español dentro de una UI que el resto traduce. `tests/check_i18n.py` no lo detecta porque sólo busca claves `T("…")`/`C.t("…")`, no literales sueltos ⇒ el bug entra sin que la i18n esté en paridad.
- **Fix** — Claves `widget.paused` / `widget.stopped` en en/es y pasarlas por `noctalia.tr`; de paso, extender `check_i18n.py` para marcar literales no traducidos en `widget.luau`.

#### H-M11 — La consulta de búsqueda se reescribe con el `title` que devuelve el servidor
- **archivo:línea** — `ytmusic/lib/screen/engine.luau:526-535` (`S.query = value.title` en el watcher de `_search`), `ytmusic/lib/screen/views/search.luau:24-29` (`onSubmit` reenvía `C.S.query`)
- **Consecuencia** — El input de búsqueda **no** guarda lo que el usuario escribió: se lo reemplaza por el `title` que publica el service. Si el backend devuelve un título decorado (p. ej. "Resultados de «rock»"), el input muestra ese texto y la **búsqueda siguiente** consulta esa cadena literal. `tests/spec_shell.luau:178-180` fija ese comportamiento (input re-sembrado), así que no es un descuido del arnés: es una decisión que conviene revisar.
- **Fix** — El service debe publicar la consulta en un campo propio (`feed.query`, que ya existe en `lib/service/feeds.luau:75`) y el watcher debe leer `value.query`, no `value.title`; el input se siembra con `C.S.query` y no con el título del feed. **(verificar)** contra el JSON real del CLI: si `title` es exactamente la query, el riesgo es menor, pero la dependencia sigue siendo frágil.

#### H-M12 — El botón "Actualizar" del header manda una acción inexistente en 4 de las 8 vistas
- **archivo:línea** — `ytmusic/lib/screen/chrome.luau:24-28` (`action = if C.S.screen == "queue" then "queue" else C.S.screen`) contra la tabla `ACTIONS` de `ytmusic/lib/service/actions.luau:18-87`
- **Consecuencia** — Con `S.screen` en `discover`, `offline`, `library` o `settings`, se manda `action = "discover"/"offline"/"library"/"settings"`, que **no existen** en `ACTIONS` ⇒ el service responde `noctalia.log("accion desconocida: …")` y no refresca nada. El botón queda muerto en media superficie y ensucia el log con errores.
- **Fix** — Un mapa explícito de vista → acción (`home→home`, `charts→charts`, `search→search`, `queue→queue`, resto → *sin acción*) y **deshabilitar** el botón (`enabled = false`) en las vistas locales, en vez de mandar una acción imposible.

#### H-M13 — El dedupe por nonce sólo recuerda el nonce anterior
- **archivo:línea** — `ytmusic/lib/service/actions.luau:93-99` (`S.lastNonce`), README línea 53 ("los nonces repetidos se descartan")
- **Consecuencia** — La deduplicación compara contra **un único** nonce: la secuencia `A, B, A` **no** descarta el segundo `A`. Con reintentos o con dos superficies que reenvían el mismo request fuera de orden, la acción se ejecuta dos veces (por ejemplo dos `play_item` → dos radios). El README promete un descarte general de nonces repetidos.
- **Fix** — Guardar los nonces vistos en una ventana corta (`S.seenNonces` con tope de, digamos, 32 entradas y poda por antigüedad) y comparar contra el conjunto; documentar en el README la ventana.

#### H-M14 — El design system expone una API que nadie usa (y el README la presenta en uso)
- **archivo:línea** — `ytmusic/lib/ui.luau` (180 líneas, 1 función usada), `ytmusic/lib/format.luau:43,55,64` (`count`, `ellipsis`, `plural` sólo en tests), `ytmusic/lib/layout.luau:22` (`M.text`), `ytmusic/lib/cli.luau:46,60` (`text`, `available`), `ytmusic/lib/theme.luau:119,128,143,159` (`raised`, `border`, `ok`, `isDark`), `ytmusic/lib/anim.luau:7-53` (`clamp`, `lerp`, `ease_in_out`, `step`, `value`, `restart`, `idle`), `ytmusic/lib/tokens.luau:15,21,32` (`icon`, `sectionGap`, `motion`), `ytmusic/lib/keys.luau:17` (`M.panel`)
- **Consecuencia** — Más de 300 líneas de API sin consumidor: el README las lista como superficie ("Kit de header, card, chip, fila, estados, tabs y pager", "Curvas y escalonado") y quien lo lea esperará encontrarlas en uso. Además `lib/ui.luau` es la pieza que el UI CONTRACT exige para los estados y es justo la que quedó sin conectar (H-M2): el kit muerto y el contrato incumplido son la misma causa.
- **Fix** — Conectar el kit (H-M2) y **borrar** el resto de lo no usado (`format.count/plural`, `layout.text`, `cli.text/available`, `theme.raised/border/ok/isDark`, `anim.*` sobrantes, `tokens.icon/sectionGap/motion`, `keys.M.panel`), o marcar explícitamente en el README qué es API reservada.

#### H-M15 — La acción `more` no valida `kind`: un request externo provoca `state.set(nil, …)`
- **archivo:línea** — `ytmusic/lib/service/actions.luau:37-39` (`feeds.fetch(tostring(req.kind or "home"), …)`), `ytmusic/lib/service/state.luau:185` (`noctalia.state.set(FEED_KEY[kind], feed)`), `ytmusic/lib/service/feeds.luau:81`
- **Consecuencia** — `FEED_KEY` sólo tiene `home/charts/search`. Un `more` con `kind = "library"` (el README, línea 56, declara la clave `_request` comoAPI pública para otros módulos) llega a `publishFeed("library", …)` ⇒ `noctalia.state.set(nil, feed)` ⇒ error en el service y, además, `feedArgs` arma un argv con un subcomando inexistente para el CLI.
- **Fix** — Validar en `actions.more`: `local kind = req.kind; if kind ~= "home" and kind ~= "charts" and kind ~= "search" then return end`, y hacer `publishFeed` defensivo (`if FEED_KEY[kind] == nil then return end`).

#### H-M16 — "Ocho vistas" sin decir que en compacto/flotante sólo hay cuatro
- **archivo:línea** — README línea 32-33; `ytmusic/lib/screen/engine.luau:424` (`C.primaryTabs = {TABS[1..4]}`), `ytmusic/lib/screen/chrome.luau:60` (`C.primaryTabs or C.TABS`)
- **Consecuencia** — El usuario del compacto o del flotante ve 4 tabs (Inicio/Rankings/Buscar/Cola) y no tiene forma de llegar a Descubrir, Sin conexión, Biblioteca ni Ajustes: sólo desde el sidebar del full. El README anuncia 8 vistas sin la condición, igual que la decisión del plan §4/§7 ("sidebar de 7 + biblioteca") que ya no refleja el árbol final.
- **Fix** — Aclarar en el README: "Ocho vistas; cuatro (Inicio/Rankings/Buscar/Cola) como tabs en compacto y flotante, las ocho en el sidebar del panel full".

### BAJO

#### H-B1 — El UI CONTRACT §7 contradice la regla de la familia y el código sobre el `width` de la raíz
- **archivo:línea** — `docs/plans/plan.md:243` ("La raíz no declara `width`, `height` ni `fill`") y `:263` (prohibición "width en raíz") contra `ytmusic/lib/screen/engine.luau:369` (`width = panelWidth()` en la raíz del compacto/flotante, afirmado por `tests/spec_shell.luau:127,138`) y `references/ui-and-layout.md` §regla 2 ("la **raíz** declara `width = inner(mode)`… sin ese `width` el host mide por contenido y recorta la fila de chips")
- **Consecuencia** — El contrato escrito prohíbe algo que la familia exige y que el código hace bien (y el spec afirma). Un revisor que aplique el §7 al pie de la letra marcaría como bug código correcto.
- **Fix** — Corregir el contrato del plan (no el código): "La raíz del **full** no declara `width` (el manifest declara `fill`); en compacto/flotante declara `width = inner(mode)` porque el host mide por contenido".

#### H-B2 — `titleWidth()` es código muerto
- **archivo:línea** — `ytmusic/lib/screen/engine.luau:138-140` y `:397` (`C.titleWidth`); ninguna vista lo usa
- **Consecuencia** — La función que calcularía el ancho de la celda de título (con un `- 60` hardcodeado) no se aplica; las filas de feed calculan el layout con `flexGrow` (H-M17) en vez de un ancho numérico.
- **Fix** — Usarla en `views/feed.luau:26` como `width` numérico de la columna de texto (mismo criterio que `layout.colProps`), o borrarla.

#### H-B3 — El mini decide "no hay pista" comparando el título con la cadena traducida
- **archivo:línea** — `ytmusic/mini.luau:142` (`enabled = title ~= T("panel.nothing_playing") and duration > 0`)
- **Consecuencia** — Si una pista se titula literalmente "Nada sonando"/"Nothing playing", el scrubber se deshabilita con una pista reproduciéndose; y cada render vuelve a traducir la clave.
- **Fix** — Usar `player.playing == true` / `player.starting == true` (o `player.videoId`) como señal de "hay pista", no el texto.

#### H-B4 — El mini declara `capture_keys` y los descarta
- **archivo:línea** — `ytmusic/plugin.toml:135` (`capture_keys = ["Prior","Next","Home","g"]`) contra `ytmusic/mini.luau:210-212` (`onKey` vacío)
- **Consecuencia** — El mini captura Prior/Next/Home/g (teclas globales del shell) y no hace nada con ellas: el usuario no puede paginar ni alternar Cola/Inicio con el mini abierto, y esas teclas dejan de llegar al resto del sistema. El README promete "Teclado: `g` alterna Cola/Inicio, `Prior`/`Next` pagina, `Home` vuelve" sin excluir el mini.
- **Fix** — Quitar `capture_keys` del entry `mini` (o implementar `Prior/Next` para saltar de pista y `g` para abrir el panel completo).

#### H-B5 — Los errores de `seek` y `stop` no se publican
- **archivo:línea** — `ytmusic/lib/service/playback.luau:240-242` (`seekTo`: `S.error = …` sin `publishStatus`), `:201-203` (`stopPlayback`: ídem)
- **Consecuencia** — `S.error` queda seteado pero el front nunca lo ve: el usuario no recibe ningún aviso de que el salto falló. `publishStatus` sí publica `error` (`state.luau:119`), pero nadie lo invoca en esas dos rutas.
- **Fix** — Llamar `state.publishStatus()` tras setear `S.error` en ambas rutas.

#### H-B6 — El sidebar del full va sin `border`
- **archivo:línea** — `ytmusic/lib/sidebar.luau:63-70` (sin `border`) contra `references/ui-and-layout.md` §regla 5 ("La **sidebar** va sin `fill`… con `border = theme.border()`, `radius` y el inset") y `b3l0w-plugins/containers/lib/desktop.luau:339` (`border = theme.border()`)
- **Consecuencia** — La sidebar se pierde contra el fondo: en la captura se distingue sólo por el blur del fondo, sin borde que la separe.
- **Fix** — `border = theme.border()` en la columna de la sidebar.

#### H-B7 — Seis de las siete sub-pantallas de Biblioteca son inalcanzables
- **archivo:línea** — `ytmusic/lib/screen/content.luau:18-26` (`LIBRARY_SCREENS`: `library, playlists, songs, albums, artists, profiles, podcasts`), `ytmusic/lib/sidebar.luau:60` (el sidebar sólo ofrece `library`)
- **Consecuencia** — `playlists/songs/albums/artists/profiles/podcasts` sólo se alcanzan por IPC (`action = "screen"`); la decisión del plan §4 ("sidebar … 7 vistas + tipos de biblioteca") no está implementada en la superficie.
- **Fix** — Decidir: exponer los tipos como sub-entradas del ítem "Biblioteca" del sidebar, o sacar las entradas no alcanzables de `LIBRARY_SCREENS` y documentarlo.

#### H-B8 — El README omite `LICENSE` de la tabla `## Archivos`
- **archivo:línea** — `ytmusic/LICENSE` (21 líneas) vs README §Archivos (37 filas)
- **Consecuencia** — La convención del proyecto pide "una fila por archivo"; falta una. Menor, pero es la clase de omisión que el README pretende cerrar.
- **Fix** — Agregar la fila `| LICENSE | 21 | Licencia MIT del plugin. |`.

#### H-B9 — El "expand" del mini usa `togglePanel`: el segundo clic **cierra** el full
- **archivo:línea** — `ytmusic/mini.luau:107-111` (`noctalia.togglePanel(keys.entry("full"))`)
- **Consecuencia** — El botón se llama "expandir" (`glyph = "maximize"`), pero `togglePanel` alterna: con el full ya abierto, el clic lo cierra. La familia advierte de que `panel-toggle` además "responde `ok` sin cambiar el estado" (`SKILL.md` §"Errores que no avisan") y recomienda `panel-open`/`panel-close` con el id exacto.
- **Fix** — `noctalia.openPanel(keys.entry("full"))` (o `panel-open`) para una acción que se lee como "expandir". **(verificar)** contra la API 56 disponible en el host.

#### H-B10 — La regla "el engine es el único que llama `panel.render`" es falsa
- **archivo:línea** — `ytmusic/lib/screen/engine.luau:6` (comentario) y `:8` (`chrome.luau` "el engine es el único que llama a `panel.render`") contra `ytmusic/mini.luau:196` (`panel.render(build())`)
- **Consecuencia** — El mini es otra entry y llama `panel.render` por su cuenta; el invariante real es "el engine es el único que llama `panel.render` **dentro del panel**".
- **Fix** — Ajustar el comentario a "el único dentro de la pantalla" (el mini es un entry aparte, con su propio ciclo de vida).

#### H-B11 — `publishPlayer` muta la tabla del snapshot que le pasan
- **archivo:línea** — `ytmusic/lib/service/state.luau:147-155` (`state.thumb = thumb` sobre la tabla recibida; `S.player = state`)
- **Consecuencia** — La tabla que el CLI devolvió se modifica in situ y se guarda como estado; el mismo objeto queda referenciado por el snapshot del CLI y por `S.player`. Con el polling de 3 s, cada refresco reescribe el mismo objeto → el `watch` de `_player` puede disparar con una referencia mutada.
- **Fix** — Copiar la tabla (`state = { ...state, thumb = thumb }`) antes de enrichirla.

---

## 3. Lo que se revisó y **no** tiene hallazgo

- **Prohibiciones del UI CONTRACT**: `wrap` (0 en producción), `layout_mode` (0),
  `width = "fill"` en `.luau` (0), scroll horizontal (0), `flexGrow` + `height`
  en el mismo scroll (el scroll del full lleva `height` sin `flexGrow`,
  `engine.luau:345-350`; el de feed usa `layout.scrollExtra`, que devuelve
  `height` o `flexGrow`, nunca ambos), opacidad en la raíz (0; la opacidad vive
  en filas), hex fuera de `theme` (sólo en `theme.luau`, ver H-M7),
  tick perpetuo (el tick se apaga al llegar a 1, `engine.luau:436-438`).
- **Jerarquía**: header y tabs fuera del scroll; el scroll es el único cuerpo;
  playerbar y controls son **hermanos** del scroll, nunca hijos
  (`engine.luau:335-362` para el full, `:366-376` para compacto/flotante).
- **Entrada por fila** = `play_item` (radio): `views/feed.luau:60-62`,
  `views/queue.luau:43-45`.
- **Estados**: existen loading/empty/error con reintento en el feed
  (`feed.luau:67-88`) — el defecto es de *estilo* y de *contrato* (H-M2), no de
  ausencia.
- **i18n**: 57 hojas, anidadas, en/es en paridad, sin claves planas con punto;
  toda clave usada por código o manifest resuelve (`tests/check_i18n.py` OK).
  El único défaut es el texto **fuera** del JSON (H-M10).
- **Acoplamiento vistas/engine**: las vistas no requieren el engine (reciben
  `C`), no llaman `panel.render` y no mutan estado global salvo `C.S`
  (páginas/animación/query), como documenta `engine.luau:379-380`.
- **Bucle service**: `noctalia.state.watch` de `_request` sólo en
  `service.luau:22`; `noctalia.state.set` de estado sólo en
  `lib/service/state.luau` (salvo la clave `_request`, H-M8).
- **Geometría del contrato**: `panel_size` reproduce exactamente el manifest
  (740/680, 1160/840, 380/460) y el spec lo afirma
  (`tests/spec_pure.luau:43-57`, `tests/spec_shell.luau:124-153`): root 716 /
  1136, body 452 / 612, header 56, tabs 40, controls 96, scroll full 870,
  main-row full 964, 8 ítems de sidebar, playerbar sin volumen/like/repeat.
- **Capturas**: `ytmusic-full.png` — la playerbar **no** está cortada: el botón
  play rosa termina en `y = 1072` sobre una imagen de 1080 px (7 px de aire,
  `PANEL_MARGIN = 10` previsto); los 8 ítems del sidebar y el paginador
  ("page 1/2 · 20 songs") están completos. `ytmusic-compact.png` — 4 tabs,
  paginador "page 1/15 · 85 songs" y "Load more" coherentes con
  `pageSize = 6`. `ytmusic-mini.png` — portada 160 con placeholder y controles
  enteros. Ninguna captura contradice el README.
- **Tests**: cubren i18n, compilación de los 30 `.luau`, geometría pura
  (33 checks), contrato del service (43 checks: argv exactos, claves
  publicadas, dedupe, acción desconocida, cola de tareas, onIpc, onExit,
  polling) y shell (33 checks: root/body/header/tabs/controls, 4 tabs, close
  visible, sin `wrap`, 6 filas por página, sidebar de 8, cola página 2, library,
  discover, input re-sembrado). **No cubren**: `mini.luau` y `widget.luau`
  (cero checks), los estados loading/error en render, el dedupe de nonces no
  consecutivos, la colisión de nonces entre superficies (H-A2), el
  `state.get(nil)` (H-A3) ni la rama sin sesión del autoplay (H-A4).
