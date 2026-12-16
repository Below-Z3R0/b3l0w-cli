# Bugs y límites conocidos — b3l0w/settings (B1 → B7)

<!-- markdownlint-disable MD013 MD060 -->

## P1 — huecos del Settings nativo

- **`[backdrop]` es inerte en Umbriel (medido, no inventado)**: el backdrop de
  Noctalia 5.7.0 sólo existe en Niri —
  `Backdrop::isSupportedForCurrentCompositor()` es
  `m_wayland != nullptr && compositors::isNiri()`
  (`src/shell/backdrop/backdrop.cpp:25`) y `shouldHaveInstances()` corta con
  `!isSupportedForCurrentCompositor()`. En la sesión `wayland-1` (Umbriel,
  `niri` no instalado) se forzó `backdrop.enabled = true` + `config-reload` y
  el log del host **no** registró ninguna instancia de backdrop: las líneas
  `[backdrop]` son todas `disabled in config` de arranques anteriores. La
  sección **Fondo / Backdrop** queda por eso **informativa** (muestra los tres
  valores, no los edita) con la nota a la vista. En un host Niri la clave sí
  aplica, pero el plugin no puede cambiar de compositor.
- **Un string necesita el literal TOML**: `b3l0w settings noctalia set` pasa
  el valor tal cual al `noctalia msg config-set`, que lo parsea como TOML. Un
  string sin comillas falla (`invalid TOML value`); el modelo lo envuelve en
  un literal TOML dentro de un JSON string (`model.encodeValue`). Si el
  backend cambia ese contrato, hay que tocar `model.encodeValue` y nada más.
- **`config-set` reescribe el bloque de la plantilla**: el estado de Noctalia
  guarda la plantilla con las claves **escritas** (medido: tras editar
  `input_path`, el bloque en `settings.toml` queda con `enabled` +
  `input_path`), no con el bloque entero. Las claves que el plugin no conoce
  (`compare_to`, `requires_path`, `colors_to_compare`) **no se borran**: viven
  en el archivo de *defaults* (`~/.config/noctalia/config.toml`) y el `get`
  efectivo las sigue devolviendo (medido). El plugin nunca reescribe el
  bloque entero por su cuenta: escribe **una clave por vez**.
- **El bloque de plantillas llega como texto TOML, no como tabla**: `config-get`
  imprime el subárbol (`[nvim]`, `[nvim.input_path_modes]`) y el backend lo
  devuelve como string. El modelo lo parsea; si Noctalia cambia el formato de
  `config-get`, hay que tocar `model.parseTemplates`.
- **Sin `noctalia msg config-reload` explícito**: el backend ya hace el
  `config-reload` después del `set` (medido: el valor se ve al instante en el
  `get` siguiente). El plugin no lo duplica.
- **Sin trial de 15 s para estas escrituras**: el trial general (B6) cubre
  estructuras y atajos de Umbriel. Las escrituras de esta página se deshacen
  con el botón de la fila (valor anterior guardado por el service), no con el
  banner de trial.
- **`bar.order` no tiene editor nativo** (verificado en el inventario: no
  aparece en ningún `settings_registry_bar.cpp`): el plugin lo edita como
  lista ordenada, con la misma confirmación que los otros flags de G4.
- **Click real en headless no verificable**: las capturas de las cuatro
  secciones se hacen por IPC (`nav {"page":"noctalia","section":"..."}`),
  igual que B6/B7.

## P8a — tienda, terminales y firewall

- **El catálogo del backend no tiene una clave única**: cada categoría trae la
  suya (`programs`, `plugins`, `services`, `profiles`). El plugin las conoce
  (`store.CATEGORY_KEY`) y el service pide una categoría por vez. Si el CLI
  cambia una clave, hay que tocar `store.luau` y nada más.
- **`system` es un catálogo de lectura**: los perfiles se aplican con
  `b3l0w install system`, no desde la tienda. El backend lo rechaza como
  conflicto (exit 2) y el plugin no ofrece Instalar ni Desinstalar.
- **La terminal queda abierta hasta que el usuario la cierra**: `kitty --hold`
  deja la ventana viva cuando el comando termina; el `runAsync` del host
  devuelve recién ahí, así que el timeout tiene que ser largo
  (`TERMINAL_TIMEOUT_MS = 600000`). Mientras la ventana está abierta, el
  plugin **no** puede saber que el comando terminó: el refresco del estado
  pasa por el callback.
- **`ufw status` pide root**: el estado se arma con `systemctl is-active ufw`
  (lectura) y `/etc/ufw/ufw.conf` (`ENABLED=yes|no`, legible por el usuario).
  `ufw.service` es `oneshot` y queda `active` con `SubState=exited`, así que
  la unidad sola no dice si las reglas están cargadas: sin el archivo el
  estado cae al de la unidad.

## P8b — UX de la pagina de Umbriel

- **El backend no expone los presets de efecto ni los beziers/springs custom**
  (medido 2026-12-14 con `b3l0w` del harness: `b3l0w settings umbriel get
  effects.preset` y `get animation.beziers` responden
  `{"error":"clave desconocida o sin valor: effects.preset","ok":false}` y
  `umbriel config get` no tiene socket fuera de la sesion). El select de
  `format: effect` queda con `(ninguno)` (`""`) + el valor actual, y el de
  `format: curve` con las curvas built-in + el valor actual. No se inventan
  nombres; cuando el backend publique los mapas se suman via `C.effectPresets`
  o la lista del schema.
- **La lista de curvas del encargo no coincide con su conteo**: el encargo
  decia "70 nombres" pero la lista transcripta tiene 52 tokens con
  `easeoutquint` repetido = **51 unicas**; no hay fuente local de Umbriel para
  medir 70 (`/usr/sbin/umbriel` se movio con `strings` sin tablas legibles). Se
  usan las 51 unicas de la lista del encargo, sin duplicados, y los tests
  verifican que no hay repetidas. Si aparece la lista completa se cambia solo
  `M.CURVES` en `controls.luau`.
- **`colorPicker` manda 6 u 8 digitos segun el picker**: medido contra el
  backend en un sandbox temporal (`B3L0W_SETTINGS_UMBRIEL_DIR`): `set
  colors.background '"#112233"'` y `'"#11223344"'` responden `ok` y el `get`
  devuelve el mismo formato. El control normaliza `#RGB`/`#RGBA` a
  `#RRGGBB`/`#RRGGBBAA` en mayuscula (el snapshot usa mayuscula en `value` y
  minuscula en `default`; Umbriel acepta las dos) y avisa `onInvalid` si no es
  hex.
- **El colorPicker inline ocupa el alto de la fila**: la API 56 no tiene un
  modo compacto; se usa `inputs = "full"` como pide el encargo dentro de
  `tokens.umbriel.controlW`. En la captura headless puede verse mas alto que
  un toggle; no se recorta ningun dato.
- **Picker de acciones de la pagina**: reusa la accion `actions` del service
  (la misma lista de B4c, cacheada en la VM) y el modulo `actions.luau`; la
  busqueda y el modo manual son locales. No ejecuta nada: elegir publica
  `set { key, value = <accion> }`. Las acciones con argumentos se completan en
  el modo manual (`Escribir a mano`), igual que en atajos.
- **Agrupacion y paginacion**: los encabezados de subgrupo consumen alto de la
  pagina (`tokens.umbriel.groupH`), asi que la pagina muestra menos filas que
  las 13 de B2 cuando hay grupos. El breadcrumb muestra el subgrupo de la
  primera fila visible, no una lista de todos.
- **Click real en headless no verificado** (mismo limite de B1-P7): la
  interaccion nueva (selects, colorPicker, picker) la cubren `controls_spec` y
  `page_spec` disparando los callbacks del arbol renderizado.
- **`isModifierOnly` de `chord.luau` estaba mal**: trataba `Ctrl+t` como
  "solo modificadores" porque no revisaba el ultimo token. Lo detecto el spec
  de chord de P8b y se corrigio (ahora un chord valido con modificador + tecla
  pasa). El arnes no tenia tests previos de esa funcion.


## P8c — keybinds, scratchpads y picker de apps

- **Causa medida del solapamiento y la falta de scroll en Keybinds**: el host
  no recorta los hijos de `ui.scroll` al alto declarado ni dibuja barra
  (`settings/types/noctalia.d.luau:866-887` no tiene prop de scrollbar; solo
  `onScroll` y `revealKey`). En `wayland-1` con la config real (126 atajos del
  mapa `keybinds`; el reporte hablaba de ~418 chords) la lista de
  `settings/lib/umbriel/keybinds_page.luau` se dibujaba completa más allá del
  viewport: las filas seguían de largo sobre el pie y fuera del panel
  (`/tmp/p8c-kb-before.png`) y los botones Agregar/Borrar quedaban debajo del
  borde inalcanzables. No era un `Height` chico del scroll sino que el host no
  lo recorta. Además las filas del formulario tenían `formRowH = 30`
  (`settings/lib/tokens.luau:114`) mientras el input del host mide ~44: las
  cajas de Chord/Acción se solapaban entre filas.
  Fix: paginación por alto medido (filas 26 + gap 2, encabezados 22) con
  `‹ Página X de Y ›` y `revealKey` en la fila seleccionada
  (`settings/lib/umbriel/keybinds_page.luau`), `formRowH = 44` y `listPage` en
  `screen.luau` que sigue a la selección. Captura posterior:
  `/tmp/p8c-kb-after2.png` (paginador 1/9, Agregar/Borrar visibles, sin
  solapamiento).
- **El picker de apps no tiene captura abierta en headless**: no hay click real
  inyectable en `wayland-1` (límite ya anotado). La página de scratchpad sí se
  capturó (`/tmp/p8c-scratch-after.png`): `spawn_when_empty` con input + botón
  y enums como select; el picker abierto lo cubren los checks de
  `spec_structure_page` disparando callbacks del árbol.
- **El service lee `scratchpad` después de `window_rule`**: si esa segunda
  lectura falla, `scratchpadNames` queda vacío y la página sigue con
  `(ninguno)`/`default` (no bloquea el formulario). Los nombres se deduplican y
  se ignoran vacíos (`structures.luau:395-412`).
- **`apps` limita a 400 entradas y 64 KiB por archivo** (`apps.luau:15-17`);
  si un `.desktop` no es `Application`, está `Hidden`/`NoDisplay` o no tiene
  `Exec`, se excluye. `Name[xx]` no reemplaza a `Name`. El comando guardado es
  el `Exec` sin códigos de campo, no la ruta del lanzador.

## P2 — Red (wifi, bluetooth, firewall)

- **La contraseña no puede ir por stdin: la API de procesos del host no
  expone stdin.** El encargo la pedía por stdin a `nmcli --ask`. Medido en el
  fuente del host: `lib/core/process/process.cpp:391-412` (el camino async)
  hace `fork`, redirige **stdout** y **stderr** a pipes y ejecuta `execvp`; el
  `RunOptions` (`lib/core/process/process.h`) no tiene ningún campo de
  entrada, y `attachStdioToDevNull` (`:52-62`) manda stdin a `/dev/null` en el
  camino de proceso suelto. No hay una API para escribirle al stdin de un hijo
  desde Luau, así que `nmcli --ask` no puede recibir la clave desde el plugin.
  **La forma real que sí funciona** es `nmcli connection up <perfil>
  passwd-file <archivo>` (medido en nmcli 1.58.1-3: acepta
  `802-11-wireless-security.psk:<secreto>` y rechaza el formato roto con
  `Error: invalid passwd-file '…' at line 1: missing dot for
  "<setting>.<property>:<secret>" format`). El service escribe ese archivo en
  el **data dir del plugin** con modo **0600** (`luau_writeFile`,
  `src/scripting/luau_host.cpp:1185-1205`, abre con `O_CREAT … 0600`) y lo
  borra al terminar (`luau_removeFile`, `:1252`). El secreto **no** va en argv,
  **no** se loguea y **no** se publica en el estado. Queda documentado como
  desviación del encargo, con la evidencia.
- **La contraseña pasa por el canal de pedidos del plugin.** El panel publica
  el pedido con `noctalia.state.set(b3l0w_settings_request, …)` y el service lo
  toma del watcher: ese canal es la **memoria del proceso**
  (`PluginStateStore`, `src/scripting/plugin_state_store.cpp:12-29`: un mapa
  en memoria, **sin escritura a disco**), o sea que el secreto no se persiste
  en ningún archivo del estado de Noctalia. Sigue siendo el mismo canal que
  usa el resto del plugin (y que el encargo no pidió cambiar); si algún día
  el store se persistiera, la contraseña quedaría en ese archivo: por eso el
  input se limpia al enviar y el service borra el archivo 0600.
- **`nmcli connection up` necesita un perfil para ese SSID.** Para una red con
  clave que no tiene perfil, el service lo crea **sin secreto**
  (`nmcli connection add type wifi … ssid <ssid>`) y lo activa con el
  `passwd-file`. El perfil queda en la config del sistema: es lo que hace
  NetworkManager cuando uno se conecta desde una GUI.
- **El bluetooth de la máquina estaba apagado.** Medido: `bluetoothctl show`
  devuelve `Powered: no` y `scan on` falla con
  `SetDiscoveryFilter failed: org.bluez.Error.NotReady` /
  `Failed to start discovery: org.bluez.Error.NotReady`. El service lo trata
  como un resultado con error (el bluetooth sigue siendo del usuario); para
  escanear de verdad hay que encender el radio.
- **El estado del bluetooth no sale de `systemctl is-active bluetooth`**: ese
  servicio puede estar `inactive` con el adaptador presente. La página usa
  `bluetoothctl devices` (los dispositivos conocidos) y `bluetoothctl info
  <MAC>` (el estado real de uno), que es lo que el bluetooth responde de
  verdad.
- **El firewall se lee, no se ejecuta.** `ufw status` como usuario responde
  `ERROR: You need to be root` (medido): por eso el estado sale de
  `systemctl is-active ufw` (no pide root) y los tres verbos (`status`,
  `enable`, `disable`) **abren una terminal** con el comando de `ufw`. El
  panel nunca corre `ufw` ni `sudo`: el `kitty` que abre el service es el
  único proceso que se ejecuta, y la elevación ocurre **dentro** de la
  terminal del usuario.
- **La elevación de la terminal es `sudo`, no `run0`.** Medido: `run0 id -u`
  sin agente de autenticación responde `Failed to start transient service
  unit: Access denied` (16 s). La terminal **tiene TTY**, así que `sudo` es la
  vía que siempre funciona (el usuario autoriza con su contraseña); `run0`
  queda de respaldo para cuando hay agente de polkit. `kitty -e <cmd> <args…>`
  reparte los argumentos al comando (medido).
- **El `signal` no es un glyph de la casa.** El plan de la barra de señal usaba
  `signal`, que **no existe** en la fuente (`assets/fonts/tabler.json`): el
  host tiraba `missing glyph: signal`. Ahora la fila usa el glyph `wifi`
  (coloreado por señal) más el número. El mismo paso detectó que `store`
  tampoco existía y la tarjeta de la tienda quedó sin icono: se cambió por
  `apps`.
- **La fila de la lista de wifi recorta el lado derecho.** En la captura de
  1280x720 los botones `Conectar` quedan pegados al borde del panel (el
  `ui.scroll` reparte el ancho como en la lista de items de B3). La red y la
  señal se leen bien; el botón se ve entero en 1920x1080.
- **La captura en headless no prueba click real** (mismo límite que B1–B7):
  las capturas de las tres secciones se hacen por IPC
  (`nav {"page":"network","section":"…"}`).
- **La red real del usuario: solo lectura, salvo la forma del comando.** Las
  **lecturas** que se midieron sobre la red real son
  `nmcli … device wifi list`, `nmcli … device status`,
  `bluetoothctl devices`, `rfkill list` y `systemctl is-active ufw`: ninguna
  cambia nada. Para verificar la **forma real** de `nmcli connection up …
  passwd-file` hubo que **crear y activar un perfil de prueba**
  (`b3l0w-p2probe`, con un SSID que no existe): al activarlo, NetworkManager
  **desactivó la conexión activa** (`wlan0` pasó a `deactivating:
  b3l0w-p2probe`) y **`Fides` volvió solo** al expirar la activación; el
  perfil se borró y la red quedó como estaba (`wlan0:wifi:connected:Fides`).
  El **connect/disconnect** del plugin, en sí, se verificó contra el **stub**
  del arnés, no contra la red real.

## 016 — tienda y actualizaciones

- **Backend 015 en paralelo**: si `b3l0w settings catalog|update` no está
  mergeado todavía, el service recibe error del backend y publica
  `store.error.list` / `updates.error.action`; la UI muestra el estado de error
  con Reintentar y no se rompe. El shape de `update status` se pinta como filas
  clave/valor genéricas; el cambio de canal invoca `b3l0w settings update
  channel <canal>` (si 015 usa otro flag se ajusta `service.luau` en una línea).
- **El upgrade real no se ejecuta**: "Actualizar" manda `update-check` con
  `upgrade = true` y el service abre `kitty -e b3l0w update` (necesita sudo/TTY).
- **Instalar/Desinstalar sin sudo corre en el service** (timeout 30 s); si el
  ítem necesita sudo la UI ofrece "Abrir en terminal" y el service abre kitty
  con argv separado. Nunca se invoca `pacman`, `docker`, `sudo` ni `sh -c`.
- **Escape en el host**: el panel rutea picker → ventana → confirmación/página
  → panel en `screen.onKey`, pero según lo medido en B4b el host puede cerrar el
  panel con su acción Cancel antes de entregar Escape; las páginas ofrecen
  botones Volver/Cancelar propios como respaldo.
- **Click real en headless no verificable**: las capturas de la tienda y de la
  ventana de actualizaciones se hacen por IPC (`nav`), igual que B6/B7.

## B4c — picker de acciones

- **Flechas y Enter no llegan por `onKey`**: `capture_keys` (`plugin.toml:73-491`)
  no declara `ArrowUp`, `ArrowDown` ni `Return` porque el panel los necesita para
  el cursor de sus campos de texto (medido en B4b). El picker mueve el resaltado
  con los botones `↑`/`↓` y elige con **Enter en el buscador** (`onSubmit` del
  input). El ruteo de `onKey` para esas teclas está escrito y probado en el spec,
  pero con el manifest actual es código inalcanzable hasta que el host cambie.
- **El callback de `runAsync` tiene ~1 ms de CPU**: el parseo completo del help
  (2,1 ms medidos) revienta con *exceeded its CPU budget* (log del host,
  2026-12-14). Se resuelve con parseo por tramos en `update()`: 40 líneas por
  tick, intervalo 20 ms, ~6 ticks para las 219 líneas. Mientras tanto el picker
  dice «Leyendo las acciones…».
- **Las descripciones largas se truncan** al ancho de la fila, igual que en la
  lista de atajos: el host no dibuja elipsis y `maxLines = 1` corta el texto.
- **`ui.scroll` no recorta**: la lista de atajos ya se sale del panel por abajo
  (medido en `wayland-1`, captura del picker); el picker pone sus botones en la
  cabecera para que sigan visibles aunque la última fila quede fuera.
- **Deep link `nav { page = "keybinds", query = "..." }`**: abre el picker ya
  filtrado. Es lo que usa la captura por IPC: el click inyectado en headless no
  llega al compositor.

## B4b — captura de teclas

- **La lista de `capture_keys` es estática en el manifest.** El host entrega a
  `onKey` sólo el literal declarado en `plugin.toml`, así que una tecla que no
  esté en la lista (F13–F24, media keys, símbolos con modificador, `Shift+<letra>`)
  **no se puede capturar**: queda el input de texto. No hay forma de pedirle al
  host "todas las teclas" por panel en la API 56; `ui.pixelStream`/`onKeyEvent`
  no entregó pulsaciones en la medición de `wayland-1`.
- **Escape no llega al panel.** Con `capture_keys = ["Escape"]` el host lo
  consume antes: cierra el panel y `onKey` no lo recibe. La salida real de la
  captura es el botón **Cancelar**; el ruteo de Escape en `screen.onKey` queda
  vivo por si el host cambia de comportamiento.
- **El chord capturado se escribe en el campo, no se valida contra Umbriel.**
  `chord.luau` normaliza la forma (`Ctrl+Shift+t`) y rechaza vacío /
  sólo-modificadores / modificadores desconocidos, pero no comprueba que el
  chord exista en el compositor: un chord sintácticamente válido que Umbriel no
  mapee se guarda igual (misma familia que el resto de B4: valida el backend).
- **Los modificadores con un solo nombre están en la lista.** `Ctrl+Alt+Shift+t`
  y sus variantes están declaradas, pero el host no entrega la tecla si el par
  exacto (modificadores + tecla, en ese orden) no coincide con el manifest: el
  panel declara `Ctrl+Alt+Shift+a` etc. para las letras, no para los dígitos ni
  las teclas de función con tres modificadores.
- **Sin click real en headless.** La captura visual de B4b
  (`/tmp/b4b-capture.png`) prueba el render del botón `Capture` al lado del
  campo `Chord`; **no** se pudo capturar el estado armado: en `wayland-1`
  `ydotool mousemove --absolute` mueve el puntero pero el click no llega al
  panel (mismo síntoma que B1–B7, reproducido dos veces con capturas idénticas).
  Armar la captura, apretar la combinación y cancelar se verifican en el spec,
  que dispara los `onClick`/`onKey` del árbol renderizado.

## Límites de B6

- **El trial persiste solo si el backend tiene el subcomando `trial`.** El
  backend instalado hoy es **B0** (`backup list|restore` sí, `trial` no). Al
  cargar la VM, el service lo descubre con `b3l0w settings trial get`: si el
  comando falla, marca `S.trialSupported = false` y el trial queda **solo en
  memoria** del service, con un log que lo dice. **No** se lanza
  `trial set`/`trial clear` en cada escritura si el backend no los soporta (serían
  procesos que siempre fallan) y **no** se inventó otra ruta de persistencia.
  Con el backend B6 el mismo código persiste, borra y adopta el trial al
  arrancar.
- **El aviso sale una vez por VM.** El sondeo del arranque ya dice que el
  backend no soporta `trial`; las escrituras siguientes no repiten el log.
  Un trial abierto **antes** de que el sondeo termine espera (`S.trialPending`)
  en vez de escribirse a ciegas; si el sondeo dice que el backend sí lo
  soporta, se persiste ahí; si dice que no, se descarta.
- **El soporte se sondea al cargar la VM, no solo con `onEnable`.** Con el
  sondeo solo en `onEnable`, una service recargada sin `onEnable` creía que el
  backend soportaba `trial` y lanzaba un `trial set` doomed en cada escritura
  (bug encontrado en la captura de B6, corregido antes de entregar).
- **Sin `pre_backup`, el restore no se puede deshacer.** El `backup restore`
  del backend B0 devuelve `{ok, id, restored}` y **no** deja un backup del
  estado anterior. La UI muestra el `pre_backup` solo cuando el backend lo
  manda; con B0 no promete un undo que no existe. El backend B6 agrega
  `pre_backup` al mismo contrato: el plugin ya lo consume.
- **El trial necesita un valor previo publicado.** `previous` es el último
  valor **publicado** de esa raíz o mapa (`S.structPrev[root]`, `S.kbKeybinds`,
  `S.kbGlobal`). Una raíz que el service nunca leyó no abre trial: no se puede
  volver a un valor que no se conoce. En la UI esto es invisible (la raíz se
  lee antes de editarla) pero es la regla real.
- **El trial del service vive 15 s, no 15 s de reloj de pared.** El tick es de
  1 s (`setUpdateInterval(1000)`) y el vencimiento se compara con
  `noctalia.nowMs()`. Si la VM del host se congela, el vencimiento se corre.
- **El banner del trial vive en el shell, no en una página.** Se ve en
  Estructuras, Atajos y Backups. En la página de Umbriel y en la home **no**
  sale, aunque haya un trial vivo: esas páginas no editan lo que el trial
  protects. Es una decisión de alcance, no un olvido.
- **El restore relee el snapshot, los atajos y los presets**, pero la página de
  estructuras se relee cuando el usuario vuelve a abrir la raíz: el service no
  fuerza la relectura de una raíz que el panel no está mostrando.
- **Sin captura real del click.** El click en headless no se verificó (mismo
  límite que B1–B5): la captura de B6 muestra el panel dibujado, no un click
  real sobre `Keep`/`Go back`/`Restore`.

## Cerrados (B5c)

- **Dos filas de acciones con espacios distintos.** La fila `Apply`/`Save
  current` de Presets se armaba a mano (`ui.row` con `gap = tokens.space.sm`) y
  quedaba distinta de las otras páginas; la confirmación de aplicar/borrar tenía
  otro `gap` más. Ahora las dos son `C.kit.toolbar` (`gap.row`) + `ui.spacer` +
  `C.kit.actions` (`gap.inline`), la misma primitiva en todas las páginas.
- **Once `gap = 1/2` numéricos en páginas.** `umbriel/page.luau` (2),
  `umbriel/structure_page.luau` (3), `umbriel/keybinds_page.luau` (5) y
  `presets_page.luau` (1) fijaban el spacing a mano: dos stacks equivalentes
  quedaban a 1 px y a 2 px según la página. Pasan a `tokens.space.hairline`/`xxs`
  (mismos píxeles, ahora nombrados) y `check_spacing.py` corre en
  `tests/run.sh`, así un número nuevo falla el build.
- **La home escapaba de la escala.** `ui.homeCard` tenía un `gap = 2` literal en
  el stack de texto (el design system puede tener números, pero no uno que no
  esté en `tokens.space`); ahora usa `tokens.space.xxs`.

### Límite de B5c

- `check_spacing.py` recorre `settings/lib/` (páginas y controladores). Los
  entries (`float.luau`, `panel.luau`, `widget.luau`) no se escanean: hoy no
  pasan spacing. El design system (`tokens.luau`, `layout.luau`, `ui.luau`) queda
  excluido a propósito: es el único lugar con números.

## Cerrados (B3c)

- **`coerce` no aplicaba `min`/`max` del schema.** Un `output.scale=99` pasaba al
  backend, Umbriel lo clampeaba recién al cargar (`scale = 99 out of range,
  clamped to 4`) y el formulario mostraba un valor que no estaba en efecto.
  Ahora `structures.coerce` clampea `int`/`float` (el `int` a entero aunque el
  borde no lo sea, también el número ya tipado de un slider), rechaza `inf`,
  `-inf` y `nan`, y la página escribe y muestra el valor clampeado.
- **`coerce` no validaba `values` de un enum.** Cualquier texto se escribía y
  `umbriel config validate` marcaba la config inválida. Ahora un valor fuera de
  `field.values` es `nil, false` y el panel muestra el error de campo sin llamar
  al backend; un enum sin `values` sigue libre.
- **El banner del trial usaba `theme.alpha("warn", 0.4)`.** `warn` es un tono, no
  un rol: el host tiraba `alpha suffix requires a color role, got 'warn'` una vez
  por tick y no dibujaba el borde. El rol (`tertiary`) vive en
  `theme.warnRole()` y el banner usa `theme.alpha(theme.warnRole(), 0.4)`; `warn`
  y `tertiary` no se repiten en las vistas ni en los módulos.
- **`structures.luau` definía `base` dos veces.** Quedaba un global en la VM
  compartida del plugin (nombre genérico, colisión latente). Ahora hay una sola
  definición, `local`, arriba del módulo; un check fija que el módulo no filtra
  globals (`type(base) == "nil"`).
- **Volver a Umbriel con un borrador sucio no preguntaba.** `st:back` salía del
  editor sin mirar `dirty` y el borrador se perdía en silencio. `onBack`, el
  close del panel (`st:close`) y un `nav {page="home"}` con cambios pasan por el
  mismo pedido de descarte de B3b (`Descartar` navega, `Cancelar` conserva el
  borrador y no navega).

## Cerrados (B3b)

- **Borrar el último item de un array mandaba `{}` y el backend lo rechazaba.**
  Ahora `service.luau` encodea según la forma de la raíz: `[]` para un `array`
  vacío y `{}` para un `map` vacío (`encodeStructure`). Verificado con
  `umbriel config validate` sobre un archivo temporal: `window_rule = []` valida
  y `window_rule = {}` no (`expected [[window_rule]] array of tables`).
- **Cambiar de raíz o de ítem descartaba el borrador.** Con `Cambios sin
  guardar`, el cambio abre el pedido de descarte (`st:discard-view` con
  `Descartar`/`Cancelar`); no navega hasta confirmar y `Cancelar` conserva el
  borrador y el aviso.
- **El header decía `1 items`.** `countOne`/`count` eligen singular y plural.
- **Un evento IPC sin payload (`noctalia msg plugin … all trial-keep`) llegaba
  como cadena vacía y se descartaba.** `onIpc` lo trata como `{}`; verificado
  con `trial-keep`/`trial-revert` reales en `wayland-1`.

## Abiertos

### El remoto afirmaba que el binario no honra `B3L0W_SETTINGS_UMBRIEL_DIR`; sí lo honra

Medido el 2026-12-13 con `b3l0w` del harness: `get`, `set` y `snapshot` leen y
escriben bajo `$B3L0W_SETTINGS_UMBRIEL_DIR`; `set` responde
`file: <tmp>/b3l0w/general.toml` con `backup: <stamp>` y sin la variable
`get window_rule` responde `clave desconocida o sin valor`. El reporte de B3b
que afirmaba lo contrario **era un falso bloqueo**: la variable sí se honra y el
service escribe ahí dentro de la sesión de prueba. Reprobado por B3c sobre una
copia temporal (`b3c-probe.*`): el `general.toml` de la copia queda con
`scale = 99`, `~/.config/umbriel/config.toml` mantiene su md5 y
`umbriel config validate -c` avisa `scale = 99 out of range, clamped to 4` — por
eso el clamp tiene que hacerlo el panel (`coerce`), que es lo que hace B3c.

### Las plantillas de array no se editan como escalar

El snapshot publica las plantillas del schema (`window_rule[]`,
`layer_rule[]`, `scratchpad[]`, `workspace[]`, `input.device[]`, …) como
escalares con `value = null`. La página de B2 las muestra con un badge
`plantilla` y un botón **Abrir** que entra al editor de estructuras (B3a); el
`set` de la clave-plantilla sigue rechazado (`isTemplate`) porque el writer
crearía la tabla literal `["window_rule[]"]` en `b3l0w/general.toml`
(reproducido en una copia temporal). El editor escribe la raíz completa
(`window_rule`, no `window_rule[]`).

### Sin reordenar items

Los arrays se listan en el orden del índice y no hay drag/ordenar en este
bloque. Para cambiar el orden hay que editar el TOML por fuera del panel (el
editor respeta el orden que lee y conserva el resto del archivo).

### El renombre de clave de un mapa colisiona con error, no con merge

Renombrar `eDP-1` a una clave que ya existe falla con el mensaje del editor y no
escribe; no hay merge ni sufijo automático.

### La captura en headless no prueba click real

En la sesión `wayland-1` (headless, layer-shell, output escalado) `ydotool`
mueve el puntero pero el click no llegó al panel: ni las tarjetas ni los botones
reaccionaron. La captura sí prueba el render; la navegación y el editado están
cubiertos por los specs, que disparan los `onClick`/`onSubmit`/`onChange` del
árbol renderizado. Repetir con mouse real antes de dar la UI por cerrada al
100%.

### El trial de outputs vive en memoria del service

El `Go back` y el auto-revert de los 15 s los ejecuta la VM del service
(`S.trial`). Si el service se reinicia durante la ventana —`disable`/`enable`,
caída de la sesión o `config-reload` del plugin— el valor escrito **queda como se
guardó**: no hay archivo de trial. Es una limitación aceptada en B3b; la
persistencia del trial es B6. El panel sí muestra el banner segundo a segundo
mientras la VM vive.

### La lista de items no ocupa el alto del scroll

En la captura de `wayland-1` la columna de items dibuja `Agregar`, la lista y
`Borrar` pegados arriba: el `ui.scroll` con `height` numérico
(`layout.structureListH()`) colapsa al alto del contenido y el botón `Borrar`
queda debajo de la última fila en vez de al pie de la columna. No rompe ninguna
acción (los specs disparan los mismos `onClick`) y es previo a B3b; queda para el
bloque de UX que revise el layout del editor.

### `b3l0w plugins build --check` cae al registry por defecto (CLI 0.5.1)

El parser de flags del CLI instalado trata `--check` como flag con valor: en
`b3l0w plugins build --check --registry <ruta>` consume `--registry` como valor
y `<ruta>` queda libre, así que el build corre sobre
`~/Documents/Github/Plugins/b3l0w-plugins` (10 plugins) en vez del worktree y
**escribe** ese catálogo. Reproducido dos veces; el `git checkout -- catalog.toml`
del repo ajeno ya se hizo.

Mitigación: usar `b3l0w plugins build --registry "$PWD"` (idempotente; dos
corridas seguidas dan el mismo md5) y no confiar en `--check` hasta que el CLI
lo arregle. El gate de catálogo de este bloque es ese build idempotente.

### El input de texto no tiene submit al perder foco

La API 56 declara `onChange` y `onSubmit` en `ui.input`, pero no `onBlur`. Los
`set` de `enum`/`string`/`color`/`int_or_string` (y de los numéricos sin rango)
salen con **Enter**; al cerrar el campo sin Enter el valor no se escribe. El
resto de los controles sí cumple el contrato (toggle en `onChange`, slider en
`onDragEnd`).

### La lista se pagina en vez de scrollear

Dentro de un `ui.scroll`, el host no reparte el ancho entre los hijos y las
columnas fijas de la fila (clave, badge, control, reset) se clipan: con controles
la fila queda a medias. La página usa una lista paginada de 13 filas con
`‹ n / m ›`; se pierde el scroll continuo, no la función. Probado también con
`ui.scroll` + columna interna y con `flexGrow`: ninguno dio columnas alineadas.

### La búsqueda pedida por IPC no se pinta en el campo

`ui.input` es no controlado: el buffer lo posee el host. Si la búsqueda llega por
`nav` (IPC), el filtro se aplica pero el campo sigue vacío hasta el próximo
remount; escribiendo a mano no pasa.

### El slider muestra el valor del snapshot, no el del arrastre

Durante el arrastre el `onChange` guarda el borrador y no dispara render (un
repintado por tick rearma 90 filas). El número de al lado se actualiza cuando
vuelve el snapshot después del `set`, no en vivo.

## B4 — atajos agregados

### Cambiar de fila descarta el formulario a medio tipear

`onSelect` reemplaza el borrador con la fila elegida y limpia `dirty`: lo
tipeado en el formulario se pierde (el mapa no se toca, así que no hay escritura
parcial). A diferencia de B3 no hay pedido de confirmación; queda para B4b junto
con el picker.

### El chord se tipea a mano

B4 no captura teclas ni valida el chord contra el parser de Umbriel: un typo
(`Mod+Shif+T`) entra en el mapa y lo rechaza el compositor al recargar. El
`set` sólo falla si el backend valida el mapa; si acepta el archivo con un chord
inválido, el error aparece recién en `umbriel config validate -c`.

**Cerrado en B4b** para las teclas declaradas en `capture_keys`: el botón
`Capturar` arma la espera y `chord.luau` normaliza el chord. Sigue abierto para
las teclas fuera de esa lista (ver la sección de B4b arriba).

### Una app con valor no-tabla no se lista

`global_shortcuts.<app>` que no es tabla (forma vieja o a mano) se preserva en
`opaque` y no aparece en la lista, así que no se puede editar desde el panel.
Lo mismo con un `keybinds.<chord>` que no sea string ni tabla.

### El `get` del mapa depende del directorio de Umbriel

Si el entorno del daemon trae `B3L0W_SETTINGS_UMBRIEL_DIR` apuntando a un
directorio sin `keybinds`, `get keybinds` responde `clave desconocida o sin
valor` y la página aparece vacía aunque `~/.config/umbriel/config.toml` tenga
atajos. En la sesión real (sin esa variable) el backend devuelve el mapa del
archivo. Verificado en los dos casos.

### Sin clics reales en la sesión aislada

La navegación y la captura se hicieron por IPC (`nav`) y el guardado se
verificó por el mismo camino del panel (`save-keybinds` → service → backend →
archivo `/tmp/kbt2/b3l0w/keybinds.toml` → relectura en pantalla). Un clic real
sobre `Guardar` en el formulario no se inyectó (misma limitación que B1); el
camino está cubierto por `keybinds_page_spec.luau`.

## Límites a propósito

- `panel.luau` no está declarado en el manifest (el entry montado es
  `float.luau`); existe como gemelo del mismo shell para un futuro modo adjunto.
- El panel no escribe nada: el único escritor es el service, y el service solo
  llama a `b3l0w settings umbriel {schema,snapshot,get,set}` con argv separado.
- `noctalia msg config-set` no se usa: los ajustes de Noctalia son del Settings
  nativo (B5 y presets lo retoman).
- El selector de tema de la sesión de prueba se cambió por IPC
  (`config-set theme.mode 'light'`); no hay control de tema en el panel.
- El contrato del plan listaba `domain` y `search` como acciones del service; se
  implementaron como estado de vista local del panel porque no necesitan backend
  (un round-trip por tecla no agrega nada y el service no debe recibir UI state).
  Las acciones reales del service son
  `open|refresh|schema|set|reset|nav|structure|save-structure|delete-item|trial-keep|trial-revert`,
  espejadas en `keys.actions`.

## B5 — presets (2026-12-13)

- **El callback de un comando no aguanta el diff de un state real.** El service
  calculaba el diff (parsear 715 líneas de TOML + aplanar ~1.300 hojas del
  export + recorrer 446 claves) dentro del callback de
  `settings noctalia export --json`. El host cortaba el callback con
  `script callback 'async command callback' exceeded its CPU budget`: sin
  excepción visible, la página quedaba con el detalle cargado y `CHANGES` en
  "Pick a preset" para siempre. Fix: el callback sólo decodifica y guarda el
  documento (`S.prPending`), deja el intervalo en 250 ms y el diff se calcula
  en el tick de `update()`, que tiene su propio presupuesto. Además el aplanado
  y el diff tienen caminos rápidos (escalares sin comillas ni espacios,
  `trim` con early-out) y el tope de 200 filas.
- **`string.find` con `plain = true` y un patrón escapado no matchea.** El
  camino rápido de `compact` usaba `find(text, "%[", 1, true)`: con `plain`
  el `%` es literal y la rama de arrays nunca corría (las listas quedaban con
  corchetes y comillas y el diff marcaba cambios falsos). Es
  `find(text, "[", 1, true)` o un patrón sin `plain`.
- **La regla de secretos no se puede escribir como regex.** Lua/Luau no tiene
  alternancia (`(^|[_.-])(secret|…)($|[_.-])` no matchea nunca; el primer
  intento de `isSecret` devolvía `false` siempre y los valores sensibles
  viajaban crudos al estado). Se resuelve con un set de segmentos y un
  recorrido de `gmatch`.
- **El preset shipped no vive en el plugin.** `b3l0w settings preset list`
  lee `Paths.ShippedPresets` (`<state_dir>/presets`), así que el archivo del
  plugin no aparece hasta que el service lo copia. Si `pluginDir()` o el
  `state_dir` del doctor no están disponibles, la página muestra
  `presets.error.shipped` y sigue listando los del usuario: no se inventa una
  ruta.
- Sin resolver en este bloque: el click real en headless sigue sin verificarse
  (mismo límite que B1-B4), y el `state_dir` que usa la sesión de prueba es el
  que hereda el daemon (por eso las capturas se hacen con `B3L0W_SETTINGS_*`
  apuntando a una copia temporal).
- **Las filas del diff se recortan antes del borde.** En la captura de
  `wayland-1` el `ui.scroll` del diff clipea sus filas a ~250 px aunque el nodo
  declara `width = presetsDetailW()` (766): los valores largos se cortan a media
  palabra. El valor completo viaja en el `tooltip` de la fila, así que no se
  pierde información. Misma familia que el picker y la altura de la lista que
  quedaron para B3d; no se toca en B5.
- **Tooltip fantasma en la captura headless.** El puntero del compositor
  headless queda sobre la primera fila de la lista y `grim` captura su tooltip
  (`b3low · shipped`). Es artefacto de la sesión de prueba, no del panel.

## B7 — auditoría final (tester, contexto cero)

### ALTO — `global_shortcuts` se escribe en `general.toml` y puede quedar tapado por `keybinds.toml`

El service escribe el mapa entero con la clave raíz `global_shortcuts`
(`settings/service.luau:195`, la acción `save-global-shortcuts` →
`writeKeybindMap("global_shortcuts", …)`, que arma
`umbriel set global_shortcuts <json>` en `settings/service.luau:860-881`). El
backend mapea prefijos a archivo de dominio
(`Cli/branches/settings-b6/internal/plugins/settings/umbriel.go:176-202`)
y la regla es `{"global_shortcuts.", "keybinds.toml"}`: con punto final, así
que sólo las claves **hijas** (`global_shortcuts.kitty`) caen en
`keybinds.toml`; la clave raíz cae en `general.toml` (regla "resto"). El
propio README del backend (`…/internal/plugins/settings/README.md:78`) anuncia
`keybinds, global_shortcuts. → b3l0w/keybinds.toml`, que no es lo que pasa con
la raíz.

Reproducido en un sandbox temporal (copia de `~/.config/umbriel`):

```text
set global_shortcuts '{"kitty":{"terminal":"Mod+Shift+Return"}}'
→ {"ok":true,"key":"global_shortcuts","file":"<tmp>/b3l0w/general.toml"}

grep -A1 include.optional <tmp>/config.toml
→ files = […, "b3l0w/general.toml", "b3l0w/keybinds.toml"]
```

Como el include es *último gana* y el orden de los includes lo determina el
**orden de escritura**, el mapa guardado por el panel puede quedar invisible:
agregando a mano `[global_shortcuts.foot]` en `b3l0w/keybinds.toml` (un archivo
que el usuario puede tener, y que el backend documenta como el destino de los
global shortcuts), la lectura efectiva pasa a devolver **sólo** `foot` y el atajo
que el panel acababa de guardar desaparece de la vista:

```text
get global_shortcuts  → {"value":{"foot":{"terminal":"Mod+Alt+F"}}, …}
```

Es decir: el panel escribe, el backend responde `ok`, y el valor guardado no
es el que queda en efecto. Dos arreglos posibles: (a) en el backend, agregar la
raíz `global_shortcuts` a la regla de `keybinds.toml` (y al README); (b) en el
plugin, escribir cada clave hija (`global_shortcuts.<id>`) en vez de la raíz.
El defecto está en el backend; el plugin es quien lo dispara.

### MEDIO — El diff de presets muestra los floats con la precisión cruda

`settings/lib/umbriel/presets.luau:157-164` (`M.short`) convierte el valor con
`tostring` sin recortar decimales, mientras la página de Umbriel (B2) sí
recorta los floats. En la captura de 1280x720 (`/tmp/b7audit-pr.png`) el diff
muestra `bar.barcapsule_thickness 0.75999999046325684` y
`dock.background_opacity 0.87999999523162842`. Ruido visual en una columna que
compara valores; el valor real viaja en el tooltip de la fila.

### MEDIO — La sección "Estado" del README quedó en B4

`settings/README.md:443-451` sigue diciendo que B4 "está implementado sobre
`plugin/settings-b4`" y que quedan pendientes "presets (B5) y trial general
(B6)". Los dos bloques existen y están mergeados (página de presets y trial
general, con sus specs). El lector que llegue por el README conclude que el
plugin no tiene presets ni trial.

### BAJO — El bloque "Verificación" del README anuncia la suite de B5c

`settings/README.md:425` documenta `bash settings/tests/run.sh  # 11 chunks
verdes: 1569 checks, spacing 0`. La suite real es de **14 chunks y 1732 checks**
(medido: `SUITE: 1732 ok, 0 fallas`). Drift de documentación, no del código.

### BAJO — El README cuenta mal los módulos de `lib/umbriel/`

`settings/README.md:343` dice "Los **cinco** módulos de `lib/umbriel/` no
requieren nada". En el árbol hay nueve archivos en `lib/umbriel/` y **los
nueve** están sin `require` (comprobado archivo por archivo): seis puros
(`schema`, `controls`, `structures`, `keybinds`, `presets`, `backups`) y tres
páginas que también reciben todo por el contexto `C` (`page`,
`structure_page`, `keybinds_page`).

### BAJO — La lista de backups se dibuja debajo del pie del panel

En 1280x720 las últimas filas de la lista de backups quedan **encima** del pie
(`v0.1.0 · b3l0w settings`): `/tmp/b7audit-bk.png` y el recorte del borde
inferior izquierdo muestran `20261213-225826` dibujado sobre el texto del pie.
La lista es un `ui.scroll` con `height = layout.backupsListH()`
(`settings/lib/backups_page.luau`, `settings/lib/layout.luau:182-184`) y el
host no recorta el alto: la columna se pasa del área del cuerpo. **Es
preexistente**, no lo introdujo el fix de B7: la captura de referencia
`/tmp/b7-1280-backups.png` del bloque anterior muestra el mismo solapamiento.
Misma familia que el límite ya anotado de "la lista de items no ocupa el alto
del scroll".

### BAJO — El panel no maneja el teclado

**Actualizado en B4b**: el panel ya declara `capture_keys` y cablea `onKey`
(`float.luau`, `panel.luau` → `screen.onKey`) para la captura de chords. Lo que
sigue sin existir es navegación general por teclado (tab/flechas entre
controles) y un `Escape` propio garantizado: el host consume Escape antes de
entregarlo (medido en B4b), así que el cierre por teclado es del host, no del
plugin.

### Límite de procedimiento — El daemon de la sesión de prueba no trae los overrides del sandbox

El service es el único escritor y escribe con el backend; el backend resuelve
sus rutas con `B3L0W_SETTINGS_HOME`, `B3L0W_SETTINGS_UMBRIEL_DIR`,
`B3L0W_SETTINGS_NOCTALIA_STATE` y `B3L0W_SETTINGS_PRESETS_DIR`
(`Cli/branches/settings-b6/internal/plugins/settings/backend.go:89-116`). El
daemon de `wayland-1` que levanta el helper **no hereda esas variables**
(comprobado en `/proc/<pid>/environ` del proceso `noctalia` de la sesión: sólo
`HOME`, `XDG_*`, `WAYLAND_DISPLAY` y `UMBRIEL_SOCKET`). Consecuencia: si se
envía `save-structure`, `save-keybinds`, `preset-apply`, `preset-save` o
`backup-restore` por IPC contra esa sesión **sin** arrancar el daemon con esas
variables, la escritura cae en `~/.config/umbriel/`,
`~/.local/state/noctalia/settings.toml` y `~/.local/state/b3l0w/settings/` del
usuario real. El plugin no decide esto (el backend sí), pero el procedimiento
de prueba tiene que arrancar la sesión con los overrides; la prueba de B7 lo
hizo así y verificó que la config real quedó intacta (md5 igual antes y
después).

## B3d — límites medidos del picker de `match`

- **`b3l0w list --json` no existe (CLI 0.5.1).** Medido: `b3l0w list --json`
  sale con exit 0 pero imprime la **tabla humana** y no falla por el flag; parsear
  esa tabla está prohibido por el encargo. Por eso el grupo "Del catálogo" queda
  en el modelo (`matches.collect` acepta `catalog`) pero el service **no lo
  alimenta**: hoy las fuentes reales son la config y el compositor. Cuando el CLI
  tenga `--json` se agrega una lectura más en `loadMatches`.
- **`umbriel windows --json` no trae `class`.** Campos medidos de una ventana:
  `app_id`, `title`, `id`, `pid`, `workspace`, `output`, geometría y flags.
  `match.class` se puede elegir de la config (reglas existentes) pero no de las
  ventanas vivas.
- **`umbriel layers --json` trae `namespace`** (no `app_id`): las capas solo
  alimentan `match.namespace`. El `detail` de la fila es la capa (`overlay`,
  `background`, …).
- **Solo reglas escritas dan coincidencias.** Con `window_rule` vacío la lista
  arranca sin el grupo "En tu config"; el picker no inventa valores y el input
  sigue siendo el camino.
- **Click inyectado en headless no verificado.** `ydotool mousemove` funciona,
  pero `ydotool click 1` devuelve `1 111` y no mueve la página del formulario, así
  que la captura del picker **abierto** quedó pendiente: la verificación visual
  es la de la página de estructuras (`/tmp/b3d-structure.png`), con el plugin
  cargado desde este worktree, y la del picker abierto la cubren los 142 checks
  del arnés (sección 15), que dibujan `pickerView` con la lista sembrada.
- **El picker reemplaza la columna del formulario.** No se dibuja encima: con el
  picker abierto el nombre del item (raíces mapa) tampoco se ve hasta cerrarlo.

## P7 — Tailscale y Sunshine (2026-12-14)

- **`tailscale up/down` pide root en este equipo (medido).** `tailscale status
  --json` funciona como usuario (`BackendState = Running`, 1.106.5,
  `TailscaleIPs`/`Self`/`Peer`) y `tailscale debug prefs` también, pero las
  prefs **no traen `OperatorUser`** y el socket `/run/tailscale/tailscaled.sock`
  es `srw-rw-rw- root:root`; la API local de tailscaled exige root u operador
  para las escrituras. No se ejecutó `tailscale up/down` contra la red real
  (para no cambiar el estado); el service llama al comando, detecta el error de
  permisos con `tailscale_model.rootRequired` y publica `rootRequired = true`,
  y la página ofrece **Abrir en terminal** (`kitty -e tailscale up|down`, sin
  `sudo` desde el panel). Si el usuario configura `--operator`, el mismo botón
  Conectar/Desconectar funciona directo sin cambios.
- **Login por terminal.** Con `AuthURL` no vacía o `BackendState = NeedsLogin`
  la página no intenta `tailscale up` directo (podría quedar esperando el
  login hasta el timeout de 15 s): muestra el aviso y el botón que abre
  `tailscale up` en kitty.
- **`tailscale status --json` puede salir con código ≠ 0** (p. ej. `Stopped`) y
  aun traer JSON válido: el service decodifica el stdout y acepta el resultado
  si tiene `BackendState`; si el decode falla o no hay JSON publica error en
  vez de un estado inventado.
- **Sunshine no expone las credenciales y el plugin no las toca.** El service
  solo lee `~/.config/sunshine/sunshine.conf` y `~/.config/sunshine/apps.json`
  (vía `HOME` de `noctalia.getenv`); el spec siembra un archivo `credentials`
  falso y el check de `run.sh` prohíbe la palabra `credentials` en
  `service.luau`. La página muestra config y apps en solo lectura.
- **`sunshine --version` mezcla logs en stdout/stderr** (medido: líneas
  `[...] [info] ...`, `config: ...` y la real `[...]: Info: Sunshine version:
  2026.1127.15710 commit: ...`). El modelo parsea `Sunshine version: <token>`;
  si el formato cambia, se toca solo `sunshine_model.parseVersion`.
- **El estado del servicio Sunshine se lee aunque `systemctl is-active` salga
  con código 3** (`inactive`): el service parsea el stdout sin exigir exit 0.
- **Iniciar/detener Sunshine es seguro como usuario (medido parcialmente).**
  `systemd --user` está activo y `systemctl --user is-active sunshine`
  responde `active`; la unidad es de usuario (no pide root). En las pruebas se
  usaron mocks (`reply_run`) y **no** se ejecutó start/stop contra el servicio
  real. El argv está validado: solo `systemctl --user
  is-active|start|stop sunshine|tailscaled`; cualquier otra forma se rechaza.
- **El manager web abre por `xdg-open` con URL fija.** `sunshine-open` corre
  `xdg-open http://localhost:47990` (allowlist `xdg-open`, URL validada por
  `allowedUrl`); en las pruebas se mockeó, no se abrió el navegador real.
- **Click real en headless no verificado** (mismo límite que B1–P3): las
  capturas de las dos páginas se hicieron por IPC (`nav`) con el plugin cargado
  desde `branches/settings-p7`; cubren el render real con Tailscale/Sunshine
  del equipo. La interacción (Conectar/Desconectar, Iniciar/Detener, terminal,
  Escape) la cubren los specs disparando los callbacks del árbol.
- **La sesión de prueba `wayland-1` guarda las fuentes de plugins en el state**
  (`/tmp/noc-test/state/noctalia/settings.toml`): apuntar el `config.toml` a
  este worktree no alcanza si el state todavía lista la rama vieja; se
  reemplazó `branches/settings-p3` por `branches/settings-p7` en el state de
  la sesión aislada y quedó registrado
  `loaded plugin 'b3l0w/settings' ... from .../branches/settings-p7/settings`.

## P8d-1 — Tailscale y Sunshine (2026-12-15)

- **`tailscale set` pide root sin operator (medido en P7/P8d).** `tailscale get`
  trae `operator` vacío y `tailscale set --help` confirma la sintaxis
  `--flag=valor`; el service arma una bandera por llamada, valida contra la
  whitelist pura y, si el error es de permisos, publica `rootRequired = true` sin
  reintentar. El panel **no ejecuta sudo**: la tarjeta operator muestra el
  comando copiable `sudo tailscale set --operator=$USER` y el botón de terminal
  corre `kitty --hold -e {sudo|run0} tailscale set --operator=<usuario>` (mismo
  patrón y mismo límite que `firewallTerminal` de P2: el usuario escribe su
  contraseña en la terminal). No se ejecutó el desbloqueo real durante el
  bloque; los tests cubren el argv y el camino `rootRequired`.
- **`tailscale get` es una tabla humana de 2 columnas.** El parser corta por el
  primer espacio en bloque (nombre `%S+`, valor resto con trim) y salta la
  cabecera `NAME`; `advertise-routes` y demás vacíos quedan en `""`. Si una
  versión futura cambia el formato, `parsePrefs` es el único punto a tocar.
- **`netcheck --format json` no trae `NearestDERP` (medido).** Trae
  `PreferredDERP` numérico y latencias por región; el nombre legible
  (`Nearest DERP: Miami (mia 70.7ms)`) sólo está en la salida humana. El service
  corre ambas variantes (10 s cada una) y `parseNetcheck` usa el humano como
  respaldo; si falta, cae a `DERP <n>`. `netcheck` tarda ~5 s: el botón no
  bloquea el panel porque el service publica `loading` hasta terminar.
- **`editConf` normaliza comillas.** Un valor con espacios (`sunshine_name`)
  se escribe entre comillas dobles; los simples (`wlr`, `eDP-1`, `47989`) van
  desnudos. Un comentario al final de la línea original se conserva. Las claves
  prohibidas (`credentials_file`, `pkey`, `cert`, `file_state`, `log_path`) no
  están en `CONF_SCHEMA` y `editConf` devuelve el texto intacto si se intentan.
- **`noctalia.writeFile` no es atómico.** Para `sunshine.conf` se escribe
  `sunshine.conf.tmp` y se renombra con `noctalia.renameFile` (API 56); el
  backup previo va a `~/.local/state/b3l0w/settings/backups/sunshine.conf.<ts>`
  (con `mkdirAll`). Si el restart falla, se reescribe el contenido original con
  el mismo mecanismo y se reintenta el restart. Los tests usan el `host_stub`
  (que ahora implementa `mkdirAll`/`renameFile` y `failWrites`) y no tocaron el
  `sunshine.conf` real.
- **`sunshine.conf` y `apps.json` siguen separados de las credenciales.** El
  service no nombra `credentials/` ni `sunshine_state.json`; el gate de
  `tests/run.sh` sigue prohibiendo la palabra `credentials` en `service.luau`.
- **URL del manager corregida a `https://localhost:47990`.** Medido en P8d:
  `curl -sk https://localhost:47990/` devuelve 401 (TLS self-signed). La página
  avisa del certificado y de que el pairing se hace en el manager, no en el
  panel.
- **`ui.select` del host es 0-based (medido en captura).** Con
  `selectedIndex = 1` (1-based, como lo asume `umbriel/controls.luau`) el host
  pintaba la **segunda** opción: `capture` mostraba `kwin` y `encoder` `nvenc`
  con el conf real en `wlr`/`vaapi`. Las páginas de P8d-1 pasan
  `selectedIndex = indice - 1` y resuelven el `onChange` por el `text` (label)
  antes que por el índice; capturas nuevas muestran `wlr`/`vaapi`. Si se toca
  `controls.luau` de Umbriel, revisar el mismo off-by-one.
- **Claves ausentes del conf muestran su default documentado.** Para selects
  (`origin_web_ui_allowed` → `lan`, `address_family` → `ipv4`,
  `min_log_level` → `info`) `CONF_SCHEMA.default` fija lo que se ve cuando el
  archivo no trae la clave; antes el select caía en la primera opción (`pc`,
  que es más restrictiva que el default real `lan`).
- **Click real en headless sigue sin verificarse** (mismo límite que P7). Las
  capturas de `wayland-1` se hicieron por IPC (`nav`) con el plugin cargado
  desde `branches/settings-p8d1`: `/tmp/p8d1-tailscale.png` y
  `/tmp/p8d1-sunshine.png` (1280x720). Se revisaron con visión: Tailscale con
  estado real (`Connected`, `1.106.5`, DNSName/MagicDNS, IPs con copiar,
  `Key expiry 2027-03-15`, tarjeta operator con comando y botón completo,
  toggles `Accept DNS`/`Accept routes`/`Advertise as exit node`), Sunshine
  (`Active`, versión, Stop/Restart, selects `wlr`/`vaapi`/`lan`/`ipv4`,
  inputs `eDP-1`/`parrallel-cachyos`). El click real sobre toggles/botones lo
  cubren los specs del árbol.

## P8f — fixes de la revisión y glyphs (2026-12-15)

- **Sin captura en `wayland-1` en este bloque.** No se levantó la sesión
  aislada para no chocar con los otros worktrees; H-01 (labels), H-02/M
  (Estado/Doctor), H-03 (tienda error), H-04 (pagers) y glyphs se verifican con
  `settings/tests/run.sh` (5315 checks) y los gates. Queda pendiente la captura
  visual cuando la sesión esté libre.
- **Gate de glyphs depende de la fuente del host.** Si
  `/usr/share/noctalia/assets/fonts/tabler.json` no existe, el gate imprime
  `AVISO` y no falla (otro host puede traer otra fuente). En este equipo
  (5958 glyphs) `store`, `refresh-cw`, `undo-2` y `close` no existían y se
  reemplazaron por `apps`, `refresh`, `arrow-back-up` y `x`; `circle-alert`
  tampoco está en la fuente y el tono warn de Doctor usa `alert-triangle`.
- **Pager de pickers sigue al resaltado.** El estado de los pickers guarda un
  índice (no una página): los botones del paginador mueven el índice al primer
  elemento de la página destino y la página visible se deriva del índice. Las
  flechas/Enter siguen funcionando y todas las filas son alcanzables; si en el
  futuro se quiere recordar una página distinta de la del resaltado, hay que
  agregar `listPage` al estado del picker.
- **`statusRows` conserva el fallback de escalares viejos.** Un payload sin
  `base`/`plugins` sigue mostrando sus escalares top-level como antes (el test
  legacy de `store_spec` lo cubre); las filas nuevas usan claves i18n
  `updates.status.*`, `updates.common.*`.
- **Error de tienda: doble guardia.** El service ahora publica
  `status="error"` cuando falla `catalog`; `store_page` además muestra la vista
  de error si recibe un payload viejo con `status="ready"`, mensaje de error y
  lista vacía. Un error de mutación sigue mostrando el chip de error en la
  cabecera con la lista existente (no se convierte en vista de error).


## P8g — fixes MEDIO de la revisión (2026-12-15)

- **Sin captura en `wayland-1` en este bloque.** La sesión aislada quedó fuera
  del presupuesto (se priorizó cerrar los 10 frentes con tests y gates); los
  cambios visuales (tarjeta de contraseña con Conectar, chips de submapa `+N`,
  pagers de red/audio/tailscale/sunshine) se verifican por árbol renderizado en
  los specs. Queda pendiente capturar red/audio cuando la sesión esté libre.
- **`release` con argumentos.** El flag `release` ahora es un `ui.select` con
  las acciones del inventario (`umbriel msg --help` + fallback del picker). Las
  acciones que necesitan argumentos (p. ej. `spawn notify-send ...`) no tienen
  input de argumentos en ese select: se escriben por TOML o se cambia el campo
  Acción y se guarda el mapa. Es el mismo límite del picker cuando se elige
  `spawn` sin completar el argumento.
- **Inventario de `bar.order` acotado.** El modelo valida contra
  `bar|top|bottom|left|right` (las barras que use la config real más
  `bar`/posiciones estándar). Si una versión futura de Noctalia agrega otra
  barra, hay que ampliar `noctalia/model.luau: BAR_ORDER_INVENTORY`.
- **Paginación de cuerpos por alto estimado.** Audio/Noctalia usan
  `pager.nodeHeight` con alturas explícitas o suma de tipografía; es una
  estimación conservadora (no un layout real del host) y puede dejar una
  sección sola al pie en casos extremos, pero nunca corta un nodo por la mitad
  en la aritmética del pager. Los nodos de Tailscale/Sunshine se paginan con
  stride fijo (`rowH` + gap).
- **`backups.filesMore` acota a 6 filas.** Archivos y destinos comparten el
  mismo tope; el resto se resume en una fila `+N` sin tooltip individual (los
  nombres completos siguen en el backend/TOML).

## P8d-2 — Sunshine apps/logs y Tailscale Serve/Funnel (2026-12-15)

- **`noctalia.writeFile` no es atómico (API 56).** Para `apps.json` se escribe
  `apps.json.tmp` y se renombra con `noctalia.renameFile`, igual que el conf de
  P8d-1; antes se guarda una copia en
  `~/.local/state/b3l0w/settings/backups/apps.json.<ts>`. Si el rename o el
  restart fallan, se restaura el texto original por el mismo camino y se
  reintenta `systemctl --user restart sunshine`; el error publicado es
  `sunshine.error.restart` y la UI lo muestra en la cabecera.
- **`env` no se edita desde el panel.** `parseApps` conserva el objeto `env`
  crudo (`envRaw`) y `serializeApps` lo reescribe; las claves desconocidas de
  cada app también se preservan (`appsRaw`) al editar, pero el formulario sólo
  expone los 10 campos del schema confirmado. Un cambio de `env` requiere
  editar el archivo a mano.
- **Tope de logs de 300 líneas.** `sunshine-logs` acepta `{lines}` con default
  50 y lo recorta a 1..300 (`parseLogs`); el servicio lee
  `~/.config/sunshine/sunshine.log` sin root y nunca la carpeta de credenciales
  ni `sunshine_state.json`. La página muestra el conteo “mostrando N de M” y
  pagina las líneas con el pager común; el refresco no hace seguimiento en vivo.
- **Índices 1-based en el contrato de apps.** `sunshine-app-save`/`delete`
  reciben `index` 1-based (el mismo de la lista que dibuja la página); fuera de
  rango responde `sunshine.error.appIndex` sin escribir. El service valida
  también el `name` duplicado (`sunshine.error.appDuplicate`) aunque el panel ya
  lo haya chequeado con el modelo puro.
- **Serve/Funnel es sólo lectura.** `tailscale-serve-status` corre `serve status
  --json` + `funnel status` con la allowlist vigente (rechaza `reset` y flags);
  el modelo arma `{port, target, mode, funnel}` desde `Web`/`Handlers` o `TCP`,
  usa `AllowFunnel` y el texto de funnel, y ordena por puerto. En este equipo la
  salida real es `{}` + `No serve config`, así que la página muestra “Sin
  configurar”. Las mutaciones quedan para P8d-3.
- **Captura en `wayland-1` pendiente.** La sesión aislada estaba libre
  (detenida) al cerrar el bloque y no se levantó para no chocar con otros
  worktrees ni exceder el presupuesto; el render queda cubierto por
  `spec_sunshine_page` y `spec_tailscale_page` disparando callbacks del árbol
  (el click real en headless sigue sin poder verificarse). No se tocó el
  `apps.json` real: todos los tests de escritura usan `files`/`writes` del
  `host_stub` y el `sunshine.conf`/`apps.json` del HOME simulado.

## P8d-3/4 — Serve/Funnel por puertos y avanzadas (2026-12-15)

- **No se muto Tailscale real**: los tests usan el host simulado (replies /
  fixtures); `serve`/`funnel` add/off y `tailscale set` avanzado no se
  corrieron contra tailscaled real (no hay operator habilitado en el equipo).
  La sintaxis se midio en seco con `tailscale serve|funnel|set --help` 1.106.5.
- **Funnel pide `confirm=true` en el payload del service**: la pagina lo manda
  tras el dialogo; un llamador IPC directo sin `confirm` recibe
  `tailscale.error.confirm` sin ejecutar nada.
- **Gate de operator depende de prefs cargadas**: `tailscale-serve-set`,
  `tailscale-serve-off` y `tailscale-set-adv` leen `data.prefs.operator` ya
  publicado por `tailscale-prefs`; si las prefs no se cargaron todavia se
  rechaza con `tailscale.error.operator` aunque el usuario sea operator (la
  pagina las pide al abrir).
- **Solo loopback HTTP**: el destino se arma como `http://127.0.0.1:<local>`;
  archivos, directorios, `unix:`, `https`, otros hosts, `reset`, `--webclient`,
  `--accept-risk` y `--force-reauth` quedan fuera de la allowlist y del modelo.
- **Sin `reset` global**: Apagar usa `--https=<puerto> off` y no toca otros
  puertos; no hay boton para borrar toda la config de Serve/Funnel.
- **Sunshine `audio_sink`**: patron `^[A-Za-z0-9._:%-]+$` (nombres PipeWire /
  PulseAudio); no se listan sinks dinamicamente ni se valida que existan.
- **Captura `wayland-1`**: la sesión estaba libre; se capturó `/tmp/p8d34-tailscale.png`
  (estado real + tarjeta operator + preferencias, sin clipping). Como no hay
  operator en el equipo, Serve/Funnel se ve solo lectura y Avanzado con el aviso
  de operator; el formulario editable y Avanzado no entraron en el viewport y
  no se pudo hacer scroll en headless (sin `wtype`), así que quedan cubiertos
  por specs y pendientes de captura con operator real.
