--!strict
-- Service: dueno del estado y de los procesos. El panel solo publica pedidos
-- por `noctalia.state`; el service valida el target contra la allowlist y es
-- el unico que ejecuta algo.
--
-- El backend B0 (`b3l0w settings doctor`) puede no estar instalado: en ese
-- caso se publica `{ available = false }` y la UI sigue funcionando.
--
-- B2: el schema y el snapshot de Umbriel se piden UNA vez por VM y se cachean;
-- el panel recibe el indice agrupado por dominio y no el schema completo.

local keys = require("./lib/keys.luau")
local store = require("./lib/store.luau")
local updates = require("./lib/updates.luau")
local umbSchema = require("./lib/umbriel/schema.luau")
local umbStructures = require("./lib/umbriel/structures.luau")
local presets = require("./lib/umbriel/presets.luau")
local backups = require("./lib/umbriel/backups.luau")
local actionList = require("./lib/umbriel/actions.luau")
local matchModel = require("./lib/umbriel/matches.luau")
local appsModel = require("./lib/umbriel/apps.luau")
local noctaliaModel = require("./lib/noctalia/model.luau")
local netModel = require("./lib/network_model.luau")
local audioModel = require("./lib/audio_model.luau")
local tailscaleModel = require("./lib/tailscale_model.luau")
local sunshineModel = require("./lib/sunshine_model.luau")

local T = noctalia.tr
local KEY = keys.snapshot
local UMB_KEY = keys.umbriel
local STRUCT_KEY = keys.structures
local KBD_KEY = keys.keybinds
local PR_KEY = keys.presets
local TRIAL_KEY = keys.trial
local BK_KEY = keys.backups
local NAV_KEY = keys.nav
local NOCT_KEY = keys.noctalia
local ACT_KEY = keys.actionPicker
-- B3d: picker de `match` (app_id/title/class/namespace) de las reglas.
local MATCH_KEY = keys.matchPicker
local REQUEST_KEY = keys.request
-- B4c: las acciones del picker salen del help de Umbriel, no del backend
 -- `b3l0w settings` (ese es el de escritura y no se toca).
local UMBRIEL_BIN = "umbriel"
local ACTIONS_TIMEOUT_MS = 5000
-- El callback de `runAsync` tiene ~1 ms de CPU (medido: 2,1 ms de parseo lo
-- revienta), asi que el help se parsea por tramos en los ticks de `update()`.
local ACTIONS_LINES_PER_TICK = 40
local ACTIONS_TICK_MS = 20
local BIN = "b3l0w"
local DOCTOR_TIMEOUT_MS = 15000
local OPEN_TIMEOUT_MS = 20000
local SCHEMA_TIMEOUT_MS = 30000
local WRITE_TIMEOUT_MS = 20000
local PRESET_TIMEOUT_MS = 30000
local REFRESH_MS = 120000
-- Trial de outputs (B3b): ventana de arrepentimiento con Keep / Go back.
-- No hay `setTimeout`: el host llama `update()` y el intervalo lo cambia
-- `noctalia.setUpdateInterval`.
local TRIAL_MS = 15000
local TRIAL_TICK_MS = 1000
-- Trial general (B6): `kind` es "structure" (una de las siete raices) o
-- "keybinds" (los dos mapas de atajos); `target` es la raiz o el mapa.
local TRIAL_KIND_STRUCTURE = "structure"
local TRIAL_KIND_KEYBINDS = "keybinds"
local TRIAL_TIMEOUT_MS = 10000
local BACKUP_TIMEOUT_MS = 20000
-- Lecturas del picker de `match` (B3d): `get` del backend y el JSON del
-- compositor son comandos cortos.
local MATCH_TIMEOUT_MS = 10000
-- Tienda y actualizaciones (016): catalogo/update con `b3l0w settings ...`,
-- argv separado y 30 s. El upgrade real NO se ejecuta: se abre en terminal.
local STORE_TIMEOUT_MS = 30000
-- Las terminales quedan abiertas hasta que el usuario las cierra: un timeout
-- corto mataria kitty a mitad de uso. Con `--hold` la ventana sobrevive al
-- comando, asi que el timeout tiene que ser largo.
local TERMINAL_TIMEOUT_MS = 600000

-- Allowlist de la home. Un target que no esta aca se descarta en silencio con
-- log: nada de lo que manda el panel llega a un comando armado dinamicamente.
-- `argv` va como tabla (API 24): el host ejecuta el binario sin pasar por sh.
local TARGETS = {
	kitty = { kind = "exec", argv = { "kitty" } },
	yazi = { kind = "exec", argv = { "kitty", "-e", "yazi" } },
	nvim = { kind = "exec", argv = { "kitty", "-e", "nvim" } },
	easyeffects = { kind = "exec", argv = { "easyeffects" } },
	shelly = { kind = "exec", argv = { "shelly" } },
	sunshine = { kind = "page", page = "sunshine" },
	tailscale = { kind = "page", page = "tailscale" },
	btop = { kind = "exec", argv = { "kitty", "-e", "btop" } },
	noctalia = { kind = "exec", argv = { "noctalia", "msg", "settings-open" } },
	umbriel = { kind = "page", page = "umbriel" },
	-- 11.ª tarjeta (016): la tienda b3l0w es una pagina propia del panel.
	store = { kind = "page", page = "store" },
	-- 12.ª tarjeta (P2): la pagina de Red es local (wifi/bluetooth/firewall).
	network = { kind = "page", page = "network" },
	-- 13.ª tarjeta (P3): la pagina de Audio (dispositivos, codecs y
	-- EasyEffects) es local: el service es el que llama a las herramientas.
	audio = { kind = "page", page = "audio" },
}

-- Secciones del Settings nativo a las que el panel puede ENLAZAR (G1-G4).
-- `settings-open` acepta el id de la seccion; el plugin no reimplementa
-- ninguna de ellas.
local NATIVE_SECTIONS = {
	appearance = true,
	wallpaper = true,
	templates = true,
	services = true,
	shell = true,
}

local S = {
	lastNonce = "",
	paused = false,
	-- cache del backend: schema, snapshot y sus derivados
	schema = nil :: any,
	snapshot = nil :: any,
	keyset = nil :: any,
	defaults = nil :: any,
	loading = false,
	-- editor de estructuras: raiz activa, forma y ultimo valor publicado
	structRoot = "",
	structKind = "array",
	structValue = nil :: any,
	-- ultimo valor publicado de cada raiz (B6): es el `previous` del trial.
	structPrev = {} :: any,
	-- raiz pedida antes de tener el schema: se abre al terminar `schema`
	pendingRoot = nil :: any,
	-- trial general (B6): { id, kind, target, previous, expiresAt } mientras
	-- dura la ventana de 15 s.
	trial = nil :: any,
	-- el trial persistido ya se busco (no se vuelve a preguntar en cada probe)
	trialChecked = false,
	-- el backend tiene el subcomando `trial`: se descubre al arrancar. Sin el
	-- (backend B0) el trial queda SOLO en memoria y no se lanzan procesos que
	-- van a fallar en cada escritura. `trialProbeDone` dice si el sondeo ya
	-- termino: mientras no, un trial nuevo espera en `trialPending` en vez de
	-- escribir a ciegas.
	trialSupported = false,
	trialProbeDone = false,
	-- el aviso de "no persistido" sale una vez por VM
	trialWarned = false,
	-- trial que se abrio antes de saber si el backend lo soporta
	trialPending = nil :: any,
	-- guarda contra el doble restore de un trial vencido con la VM caida
	trialRestored = false,
	-- restore de un trial vencido que se adopto sin schema cargado
	pendingRestore = nil :: any,
	-- backups (B6): lista publicada, seleccion y resultado del restore
	-- (campos agregados abajo por los bloques siguientes).
	-- P7: `tailscale up/down` piden root si el usuario no es operador;
	-- se recuerda el ultimo error de permisos para mostrar el aviso.
	tsRoot = false,
	bkLoading = false,
	bkList = nil :: any,
	bkID = nil :: any,
	bkError = nil :: any,
	bkResult = nil :: any,
	-- atajos (B4): ultimo mapa publicado y si hay una lectura en vuelo
	kbLoading = false,
	kbKeybinds = nil :: any,
	kbGlobal = nil :: any,
	-- acciones del picker (B4c): lista plana ya parseada del help y el tramo
	-- que se esta leyendo (`actText` crudo -> `actLines` -> acumulador).
	actLoading = false,
	actActions = nil :: any,
	actText = nil :: any,
	actLines = nil :: any,
	actIndex = 1,
	actCurrent = nil :: any,
	actParts = nil :: any,
	-- coincidencias para el picker de `match` (B3d): lista ya deduplicada y el
	-- flag de lectura en vuelo. Se cachea por VM como las acciones.
	mtLoading = false,
	mtEntries = nil :: any,
	-- P8c: nombres de `[[scratchpad]]` (para `default_scratchpad`) y apps
	-- `.desktop` para el picker de `spawn_when_empty`.
	structScratchpads = {} :: { string },
	appsLoading = false,
	appsEntries = nil :: any,
	-- presets (B5): lista publicada, preset en detalle y su diff contra el
	-- state actual. `stateDir` lo publica el doctor y es donde el backend lee
	-- los shipped (Paths.ShippedPresets).
	stateDir = "",
	prLoading = false,
	prList = nil :: any,
	prID = nil :: any,
	prShow = nil :: any,
	prDiff = nil :: any,
	prDiffError = nil :: any,
	prApplied = nil :: any,
	prError = nil :: any,
	prWanted = nil :: any,
	shippedError = nil :: any,
	-- diff pendiente: { id, toml, config } que resuelve el proximo `update()`.
	prPending = nil :: any,
	-- tienda (016): items cacheados por categoria, proceso en vuelo, resultado
	-- de la ultima mutacion y error visible.
	stLoading = false,
	stItems = {} :: any,
	stCategory = "apps",
	stBusy = nil :: any,
	stResult = nil :: any,
	stError = nil :: any,
	-- huecos de Noctalia (P1): valores efectivos, plantillas parseadas,
	-- valor anterior de cada clave (deshacer) y el error de la ultima
	-- lectura o escritura.
	ncLoading = false,
	ncValues = {} :: any,
	ncTemplates = {} :: any,
	ncPrevious = {} :: any,
	ncError = nil :: any,
	-- actualizaciones (016): ultima seccion pedida y el resultado de cada una.
	updLoading = false,
	updSection = "check",
	updCheck = nil :: any,
	updStatus = nil :: any,
	updDoctor = nil :: any,
	updChannel = nil :: any,
	updChannelResult = nil :: any,
	updError = nil :: any,
}

local probe: () -> ()
local openRequest: (any) -> ()
local loadSchema: (any) -> ()
local writeValue: (any, any) -> ()
local publishNav: (any) -> ()
local loadStructure: (string) -> ()
local writeStructure: (any) -> ()
local loadKeybinds: () -> ()
local loadActions: () -> ()
local loadMatches: () -> ()
local loadApps: () -> ()
local writeKeybindMap: (string, any) -> ()
local keepTrial: () -> ()
local revertTrial: (boolean) -> ()
-- Presets (B5): la lista se carga sola al abrir la pagina; el detalle trae el
-- diff. Las cinco acciones del contrato van aca para que ACTIONS las vea.
local loadPresets: () -> ()
local showPreset: (string) -> ()
-- Backups (B6): historial del backend y restore con backup previo.
local loadBackups: () -> ()
local restoreBackup: (string) -> ()
local applyPreset: (any) -> ()
local savePreset: (any) -> ()
local deletePreset: (any) -> ()
-- Tienda y actualizaciones (016): catalogo por categoria, mutacion con
-- confirmacion del panel, y check/status/doctor/channel.
local loadStore: (any) -> ()
local storeMutate: (string, any) -> ()
local updateAction: (string, any) -> ()
-- Huecos de Noctalia (P1): lectura, escritura y enlace al Settings nativo.
local loadNoctalia: () -> ()
local writeNoctalia: (any) -> ()
local openNative: (any) -> ()
-- Red (P2): estado (wifi/bluetooth/firewall) y acciones de cada seccion.
local loadNetwork: () -> ()
local wifiScan: () -> ()
local wifiConnect: (any) -> ()
local wifiDisconnect: (any) -> ()
local btScan: () -> ()
local btDevice: (string, any) -> ()
local firewallStatus: () -> ()
local firewallTerminal: (any) -> ()
-- Audio (P3): el service es el dueno de `wpctl`, `pactl`, `pw-dump` y
-- `easyeffects`. Las locales van adelante porque la tabla de acciones las
-- referencia.
local loadAudio: () -> ()
local audioSet: (any) -> ()
local eePreset: (any) -> ()
local eeBypass: (any) -> ()
local eeRefresh: () -> ()
-- Tailscale y Sunshine (P7): el service es el unico que llama a `tailscale`,
-- `sunshine`, `systemctl --user`, `kitty` y `xdg-open`; argv separado.
local loadTailscale: () -> ()
local loadTailscalePrefs: () -> ()
local tailscaleUp: (any) -> ()
local tailscaleDown: (any) -> ()
local tailscaleSet: (any) -> ()
local tailscaleNetcheck: () -> ()
local tailscalePing: (any) -> ()
local tailscaleOperatorTerminal: () -> ()
local tailscaleServeStatus: () -> ()
-- P8d-3/4: mutaciones en una tabla para no sumar locales al chunk del service
-- (el arnes tiene limite de 200 registros locales al inlinear los modulos).
local tsMutations: any = {}
local loadSunshine: (any) -> ()
local sunshineConfSet: (any) -> ()
local sunshineOpen: () -> ()
local sunshineAppAdd: (any) -> ()
local sunshineAppSave: (any) -> ()
local sunshineAppDelete: (any) -> ()
local sunshineLogs: (any) -> ()

local function cleanText(value: any, limit: number): string?
	if type(value) ~= "string" or value == "" then return nil end
	if string.len(value) > limit then return nil end
	return value
end

local ACTIONS = {
	open = function(request: any) openRequest(request) end,
	refresh = function(_request: any) probe() end,
	schema = function(request: any) loadSchema(request) end,
	-- Navegacion pedida por IPC (otro modulo o un script): el panel es el que
	-- dibuja; el service solo valida el destino y publica el pedido.
	nav = function(request: any)
		local page = tostring(request.page or "")
		if page ~= "umbriel" and page ~= "home" and page ~= "structure" and page ~= "keybinds" and page ~= "presets" and page ~= "backups" and page ~= "store" and page ~= "updates" and page ~= "noctalia" and page ~= "network" and page ~= "audio" and page ~= "tailscale" and page ~= "sunshine" then
			noctalia.log("settings: nav a pagina desconocida " .. page)
			return
		end
		publishNav({
			page = page,
			query = cleanText(request.query, 64),
			filter = cleanText(request.filter, 16),
			domain = cleanText(request.domain, 64),
			root = cleanText(request.root or request.domain, 64),
			tab = cleanText(request.tab, 24),
			section = cleanText(request.section, 24),
		})
	end,
	set = function(request: any) writeValue(request, request.value) end,
	-- Editor de estructuras: carga la raiz, guarda el bloque completo o el
	-- bloque sin un item. El panel nunca escribe: publica la intencion.
	structure = function(request: any)
		local root = tostring(request.root or "")
		if S.schema == nil then
			-- Sin schema no hay raices: se carga primero y la raiz pedida se
			-- abre cuando termina (una sola vez, sin procesos duplicados).
			S.pendingRoot = root
			loadSchema(request)
			return
		end
		loadStructure(root)
	end,
	["save-structure"] = function(request: any) writeStructure(request) end,
	["delete-item"] = function(request: any) writeStructure(request) end,
	-- Atajos (B4): leer los dos mapas y escribir el mapa completo.
	keybinds = function(_request: any) loadKeybinds() end,
	["save-keybinds"] = function(request: any) writeKeybindMap("keybinds", request.value) end,
	["save-global-shortcuts"] = function(request: any) writeKeybindMap("global_shortcuts", request.value) end,
	-- Picker de acciones (B4c): lee `umbriel msg --help` y publica la lista
	-- parseada. Es solo lectura: no toca el backend de escritura.
	actions = function(_request: any) loadActions() end,
	-- Picker de `match` (B3d): coincidencias de la config + ventanas y capas
	-- vivas del compositor. Solo lectura.
	matches = function(_request: any) loadMatches() end,
	-- Picker de apps (P8c): entradas `.desktop` de sistema y usuario. Solo
	-- lectura; el panel filtra y elige el comando.
	apps = function(_request: any) loadApps() end,
	-- Presets (B5): lista, detalle con diff, aplicar (replace o con
	-- `--keep-overrides`), guardar la config actual y borrar uno del usuario.
	presets = function(_request: any) loadPresets() end,
	["preset-show"] = function(request: any) showPreset(tostring(request.id or "")) end,
	["preset-apply"] = function(request: any) applyPreset(request) end,
	["preset-save"] = function(request: any) savePreset(request) end,
	["preset-delete"] = function(request: any) deletePreset(request) end,
	-- Trial general (B6): Keep deja el valor nuevo; Go back restaura el
	-- anterior (de estructuras o de atajos).
	["trial-keep"] = function(_request: any) keepTrial() end,
	["trial-revert"] = function(_request: any) revertTrial(false) end,
	-- Backups (B6): historial del backend y restore con backup previo.
	backups = function(_request: any) loadBackups() end,
	["backup-refresh"] = function(_request: any) loadBackups() end,
	["backup-restore"] = function(request: any) restoreBackup(tostring(request.id or "")) end,
	-- Tienda b3l0w (016): catalogo por categoria e instalacion/desinstalacion.
	-- El panel manda `terminal = true` para lo que necesita sudo: el service
	-- abre kitty con argv separado, nunca ejecuta `sudo`/`pacman`/`docker`.
	store = function(request: any) loadStore(request) end,
	["store-install"] = function(request: any) storeMutate("install", request) end,
	["store-uninstall"] = function(request: any) storeMutate("uninstall", request) end,
	-- Actualizaciones (016): check/status/doctor/channel. `update-check` con
	-- `upgrade = true` abre la terminal (el upgrade real no se ejecuta aca).
	["update-check"] = function(request: any) updateAction("check", request) end,
	["update-status"] = function(request: any) updateAction("status", request) end,
	["update-doctor"] = function(request: any) updateAction("doctor", request) end,
	["update-channel"] = function(request: any) updateAction("channel", request) end,
	-- Huecos de Noctalia (P1): leer las claves que el Settings nativo no
	-- expone, escribir una de a una (con confirmacion para G4) y abrir la
	-- seccion nativa equivalente.
	noctalia = function(_request: any) loadNoctalia() end,
	["noctalia-set"] = function(request: any) writeNoctalia(request) end,
	["noctalia-native"] = function(request: any) openNative(request) end,
	-- Red (P2): el service es el unico que llama a `nmcli`, `bluetoothctl` o
	-- `rfkill` (allowlist `NET_BINS`, argv separado, sin shell). El firewall
	-- se LEE con `systemctl is-active ufw` y se MODIFICA solo en terminal.
	network = function(_request: any) loadNetwork() end,
	["wifi-scan"] = function(_request: any) wifiScan() end,
	["wifi-connect"] = function(request: any) wifiConnect(request) end,
	["wifi-disconnect"] = function(request: any) wifiDisconnect(request) end,
	["bt-scan"] = function(_request: any) btScan() end,
	["bt-connect"] = function(request: any) btDevice("connect", request) end,
	["bt-disconnect"] = function(request: any) btDevice("disconnect", request) end,
	["bt-pair"] = function(request: any) btDevice("pair", request) end,
	["bt-forget"] = function(request: any) btDevice("forget", request) end,
	["firewall-status"] = function(_request: any) firewallStatus() end,
	["firewall-terminal"] = function(request: any) firewallTerminal(request) end,
	-- Audio (P3): el service es el unico que llama a `wpctl`, `pactl`,
	-- `pw-dump` y `easyeffects` (allowlist `AUDIO_BINS`, argv separado, sin
	-- shell). El panel publica la intencion y nunca ejecuta.
	audio = function(_request: any) loadAudio() end,
	["audio-set"] = function(request: any) audioSet(request) end,
	["ee-preset"] = function(request: any) eePreset(request) end,
	["ee-bypass"] = function(request: any) eeBypass(request) end,
	["ee-refresh"] = function(_request: any) eeRefresh() end,
	-- Tailscale y Sunshine (P7): el service es el unico que llama a
	-- `tailscale`, `sunshine` o `systemctl --user` (allowlist `P7_*`, argv
	-- separado, sin shell). Lo que pide root o login se abre en terminal.
	tailscale = function(_request: any) loadTailscale() end,
	["tailscale-up"] = function(request: any) tailscaleUp(request) end,
	["tailscale-down"] = function(request: any) tailscaleDown(request) end,
	["tailscale-prefs"] = function(_request: any) loadTailscalePrefs() end,
	["tailscale-set"] = function(request: any) tailscaleSet(request) end,
	["tailscale-netcheck"] = function(_request: any) tailscaleNetcheck() end,
	["tailscale-ping"] = function(request: any) tailscalePing(request) end,
	["tailscale-operator-terminal"] = function(_request: any) tailscaleOperatorTerminal() end,
	["tailscale-serve-status"] = function(_request: any) tailscaleServeStatus() end,
	["tailscale-serve-set"] = function(request: any) tsMutations.serveSet(request) end,
	["tailscale-serve-off"] = function(request: any) tsMutations.serveOff(request) end,
	["tailscale-set-adv"] = function(request: any) tsMutations.setAdv(request) end,
	sunshine = function(request: any) loadSunshine(request) end,
	["sunshine-conf-set"] = function(request: any) sunshineConfSet(request) end,
	["sunshine-open"] = function(_request: any) sunshineOpen() end,
	["sunshine-app-add"] = function(request: any) sunshineAppAdd(request) end,
	["sunshine-app-save"] = function(request: any) sunshineAppSave(request) end,
	["sunshine-app-delete"] = function(request: any) sunshineAppDelete(request) end,
	["sunshine-logs"] = function(request: any) sunshineLogs(request) end,
	reset = function(request: any)
		-- El default lo resuelve el service con su snapshot: el panel no puede
		-- inventar el valor al que se vuelve.
		local key = tostring(request.key or "")
		local defaults = S.defaults
		local value = nil
		if type(defaults) == "table" then value = defaults[key] end
		if value == nil then
			noctalia.log("settings: sin default para " .. key)
			return
		end
		writeValue(request, value)
	end,
}

local function publish(b: any): ()
	noctalia.state.set(KEY, {
		backend = b,
		updatedAt = noctalia.nowMs(),
	})
end

-- `/^https?:\/\/localhost|127\.0\.0\.1/`: una unica URL fija, pero se
-- valida igual antes de pasar por xdg-open.
local function allowedUrl(url: string): boolean
	local scheme, host = string.match(url, "^(https?)://([%w%.%-]+)")
	if scheme == nil or host == nil then return false end
	return host == "localhost" or host == "127.0.0.1"
end

probe = function(): ()
	if S.paused then return end
	if not noctalia.commandExists(BIN) then
		-- Ni siquiera esta el CLI: fallback explicito para la UI.
		publish({ available = false, reason = "not-installed" })
		return
	end
	local started = noctalia.runAsync({ BIN, "settings", "doctor" }, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			-- El CLI existe pero la extension no esta publicada (B0 en PR).
			publish({ available = false, reason = "extension-missing" })
			return
		end
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		if not ok or type(decoded) ~= "table" then
			publish({ available = false, reason = "bad-response" })
			return
		end
		local noctaliaComponent = type(decoded.noctalia) == "table" and decoded.noctalia or {}
		-- `state_dir` es donde el backend guarda presets/backups: los shipped
		-- se materializan ahi (installShipped), asi que se cachea.
		S.stateDir = tostring(decoded.state_dir or "")
		publish({
			available = decoded.ok ~= false,
			version = tostring(decoded.version or noctaliaComponent.version or ""),
			noctalia = decoded.noctalia,
			umbriel = decoded.umbriel,
			stateDir = decoded.state_dir,
		})
	end, DOCTOR_TIMEOUT_MS)
	if started == false then
		publish({ available = false, reason = "spawn-failed" })
	end
end

openRequest = function(request: any): ()
	local target = TARGETS[request.target]
	if target == nil then
		noctalia.log("settings: target desconocido " .. tostring(request.target))
		return
	end
	if target.kind == "page" then
		-- Destino dentro del panel: se publica la navegacion, no se lanza nada.
		publishNav({ page = target.page })
		return
	end
	if target.kind == "url" then
		if not allowedUrl(target.url) then
			noctalia.log("settings: url fuera de allowlist " .. tostring(target.url))
			return
		end
		noctalia.runAsync({ "xdg-open", target.url })
		return
	end
	noctalia.runAsync(target.argv, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			noctalia.log("settings: " .. tostring(request.target) .. " salio con " .. tostring(code))
		end
	end, OPEN_TIMEOUT_MS)
end

-- ── Umbriel ─────────────────────────────────────────────────────────────────

local function publishUmbriel(payload: any): ()
	noctalia.state.set(UMB_KEY, payload)
end

publishNav = function(nav: any): ()
	local payload: any = { updatedAt = noctalia.nowMs() }
	for name, value in pairs(nav) do payload[name] = value end
	noctalia.state.set(NAV_KEY, payload)
end

-- Republica el indice completo. `err` viaja aparte para no perder la lista
-- cuando una escritura falla: la fila tiene que mostrar el valor anterior.
local function publishReady(err: any): ()
	local index = umbSchema.build(S.snapshot, S.schema)
	publishUmbriel({
		status = "ready",
		revision = index.revision,
		total = index.total,
		order = index.order,
		domains = index.domains,
		error = err,
		updatedAt = noctalia.nowMs(),
	})
end

local function publishError(message: string): ()
	publishUmbriel({
		status = "error",
		message = message,
		updatedAt = noctalia.nowMs(),
	})
end

local function loadSnapshot(err: any): ()
	noctalia.runAsync({ BIN, "settings", "umbriel", "snapshot" }, function(result: any)
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		if not ok or type(decoded) ~= "table" or type(decoded.values) ~= "table" then
			publishError(T("umbriel.error.snapshot"))
			return
		end
		S.snapshot = decoded
		S.keyset = umbSchema.keySet(decoded)
		S.defaults = umbSchema.defaults(decoded)
		publishReady(err)
		local pending = S.pendingRoot
		if pending ~= nil then
			S.pendingRoot = nil
			loadStructure(pending)
		end
	end, SCHEMA_TIMEOUT_MS)
end

loadSchema = function(_request: any): ()
	if S.snapshot ~= nil then
		-- Cache de la VM: abrir la pagina dos veces no vuelve a lanzar procesos.
		publishReady(nil)
		local pending = S.pendingRoot
		if pending ~= nil then
			S.pendingRoot = nil
			loadStructure(pending)
		end
		return
	end
	if S.loading then return end
	if not noctalia.commandExists(BIN) then
		publishError(T("umbriel.error.backend"))
		return
	end
	S.loading = true
	publishUmbriel({ status = "loading", updatedAt = noctalia.nowMs() })
	noctalia.runAsync({ BIN, "settings", "umbriel", "schema" }, function(result: any)
		local code = result and result.exitCode or -1
		if code == 0 then
			local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
			if ok and type(decoded) == "table" then S.schema = decoded end
		else
			-- Sin schema se pierden rangos y enums: el snapshot sigue sirviendo
			-- y los controles caen a input de texto.
			noctalia.log("settings: schema fallo con " .. tostring(code))
			S.schema = nil
		end
		S.loading = false
		loadSnapshot(nil)
	end, SCHEMA_TIMEOUT_MS)
end

local function fail(key: string, message: string): ()
	publishReady({ key = key, message = message })
end

local function encode(value: any): string?
	local ok, text = pcall(noctalia.json.encode, value)
	if ok and type(text) == "string" and text ~= "" then return text end
	return nil
end

writeValue = function(request: any, value: any): ()
	local key = tostring(request.key or "")
	if key == "" or value == nil then
		noctalia.log("settings: set sin key o sin valor")
		return
	end
	-- Allowlist contra el snapshot: el panel no puede escribir una clave que el
	-- backend no publico (ni una plantilla de array).
	if type(S.keyset) ~= "table" or S.keyset[key] ~= true then
		fail(key, T("umbriel.error.unknown", { key = key }))
		return
	end
	if umbSchema.isTemplate(key) then
		fail(key, T("umbriel.error.template", { key = key }))
		return
	end
	local text = encode(value)
	if text == nil then
		fail(key, T("umbriel.error.encode"))
		return
	end
	-- argv separado: la clave y el JSON van como argumentos, nunca por sh.
	noctalia.runAsync({ BIN, "settings", "umbriel", "set", key, text }, function(result: any)
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		local message = ""
		if ok and type(decoded) == "table" then
			if decoded.ok == false then message = tostring(decoded.error or "") end
		end
		if code ~= 0 or message ~= "" then
			if message == "" then message = "exit " .. tostring(code) end
			noctalia.log("settings: set " .. key .. " fallo: " .. message)
			fail(key, message)
			return
		end
		-- Después de escribir se re-lee el snapshot: el panel muestra el valor
		-- efectivo y el `source` nuevo, no el que mandó.
		loadSnapshot(nil)
	end, WRITE_TIMEOUT_MS)
end

-- ── Estructuras (B3a) ───────────────────────────────────────────────────────

-- Estado del trial para la UI (B6): es GLOBAL (el banner vive en el shell y
-- se ve en Estructuras, Atajos y Backups). El valor anterior NO viaja al
-- panel: `Go back` lo resuelve el service.
local function publishTrial(): ()
	local trial = S.trial
	if trial == nil then
		noctalia.state.set(TRIAL_KEY, { active = false, updatedAt = noctalia.nowMs() })
		return
	end
	local left = trial.expiresAt - noctalia.nowMs()
	if left < 0 then left = 0 end
	noctalia.state.set(TRIAL_KEY, {
		active = true,
		id = trial.id,
		kind = trial.kind,
		target = trial.target,
		seconds = math.ceil(left / 1000),
		remainingMs = left,
		expiresAt = trial.expiresAt,
		updatedAt = noctalia.nowMs(),
	})
end

-- Publica raiz activa + campos del schema + valor completo. Los campos viajan
-- ya derivados para que el panel no necesite el schema entero.
local function publishStructure(root: string?, status: string, value: any, err: any): ()
	local roots = umbStructures.roots(S.schema)
	local info = umbStructures.rootById(roots, root)
	if info == nil then info = umbStructures.rootById(roots, S.structRoot) end
	local fields: { any } = {}
	if info ~= nil then fields = umbStructures.fields(S.schema, info) end
	noctalia.state.set(STRUCT_KEY, {
		status = status,
		root = info and info.id or (root or ""),
		kind = info and info.kind or S.structKind,
		roots = roots,
		fields = fields,
		value = value,
		-- P8c: nombres reales de scratchpads para el select de
		-- `window_rule[].default_scratchpad`; lista vacia si no se leyo.
		scratchpadNames = S.structScratchpads or {},
		error = err,
		updatedAt = noctalia.nowMs(),
	})
end

loadStructure = function(root: string): ()
	local roots = umbStructures.roots(S.schema)
	local info = umbStructures.rootById(roots, root)
	-- Sin raiz explicita (boton "Estructuras" sin estado previo) se abre la
	-- primera; una raiz desconocida NO cae a otra: se descarta con log.
	if info == nil and root == "" and #roots > 0 then info = roots[1] end
	if info == nil then
		if #roots == 0 then publishStructure(root, "error", nil, T("umbriel.structure.error.schema")) end
		noctalia.log("settings: raiz de estructura desconocida " .. root)
		return
	end
	local id = info.id
	S.structRoot = id
	S.structKind = info.kind
	publishStructure(id, "loading", nil, nil)
	noctalia.runAsync({ BIN, "settings", "umbriel", "get", id }, function(result: any)
		-- Si el usuario cambio de raiz mientras volaba el `get`, se descarta.
		if S.structRoot ~= id then return end
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		local value: any = nil
		local err: string? = nil
		if ok and type(decoded) == "table" then
			if decoded.value ~= nil then
				value = decoded.value
			else
				local message = tostring(decoded.error or "")
				-- `clave desconocida o sin valor` no es un error para el
				-- editor: la raiz no esta escrita y arranca vacia.
				if string.find(message, "clave desconocida", 1, true) ~= nil or string.find(message, "sin valor", 1, true) ~= nil then
					value = {}
				elseif decoded.ok == false then
					err = message ~= "" and message or ("exit " .. tostring(code))
				end
			end
		elseif code ~= 0 then
			err = "exit " .. tostring(code)
		end
		if value == nil and err == nil then value = {} end
		if err ~= nil then
			publishStructure(id, "error", nil, err)
			return
		end
		if type(value) ~= "table" then
			publishStructure(id, "error", nil, T("umbriel.structure.error.badValue"))
			return
		end
		S.structValue = value
		-- El ultimo valor publicado de la raiz es el `previous` del trial
		-- (B6): el que `Go back` reescribe.
		S.structPrev[id] = umbStructures.clone(value)
		publishStructure(id, "ready", value, nil)
		-- P8c: `window_rule` necesita los nombres reales de `[[scratchpad]]`
		-- para el select de `default_scratchpad`. Se lee DESPUES de publicar
		-- la raiz: si falla, la pagina sigue con la lista vacia.
		if id == "window_rule" then
			noctalia.runAsync({ BIN, "settings", "umbriel", "get", "scratchpad" }, function(sresult: any)
				if S.structRoot ~= "window_rule" then return end
				local sok, sdecoded = pcall(noctalia.json.decode, sresult and sresult.stdout or "")
				if sok and type(sdecoded) == "table" and type(sdecoded.value) == "table" then
					S.structScratchpads = umbStructures.scratchpadNames(sdecoded.value)
				else
					S.structScratchpads = {}
				end
				if S.structRoot == "window_rule" and S.structValue ~= nil then
					publishStructure("window_rule", "ready", S.structValue, nil)
				end
			end, WRITE_TIMEOUT_MS)
		end
	end, WRITE_TIMEOUT_MS)
end

-- ── Trial de outputs (B3b) ─────────────────────────────────────────────────

-- JSON del bloque con la forma de la raiz. Luau no distingue un array vacio de
-- una tabla vacia: `encode({})` da `{}` y el backend responde
-- `window_rule espera array, llegó map`. `[]` es el unico texto que devuelve
-- la forma correcta (verificado: `set window_rule '[]'` y `get` -> `[]`). Un
-- mapa vacio SI es `{}`.
local function encodeStructure(info: any, value: any): string?
	if type(value) ~= "table" then return nil end
	if info ~= nil and info.kind == "array" and #value == 0 then return "[]" end
	return encode(value)
end

local function clearTrial(): ()
	if S.trial == nil then return end
	S.trial = nil
	-- Vuelve el intervalo normal del doctor.
	noctalia.setUpdateInterval(REFRESH_MS)
	publishTrial()
end

-- ── Trial general (B6) ─────────────────────────────────────────────────────
--
-- El trial es la ventana de arrepentimiento de 15 s de CUALQUIER escritura:
-- las siete raices de estructuras y los dos mapas de atajos. `previous` es el
-- ultimo valor publicado de ESA raiz/mapa; si no hay previous no hay trial
-- (no se puede volver a un valor que no se conoce).
--
-- La persistencia es BEST-EFFORT: al abrir se intenta `settings trial set`; si
-- el backend todavia no lo tiene (o falla) el trial sigue EN MEMORIA y se
-- avisa con log. Al arrancar se lee `settings trial get`: un trial vivo se
-- adopta con su cuenta atras y uno vencido se restaura y se limpia.

local function jsonQuote(value: string): string
	return '"' .. string.gsub(value, '"', '\\"') .. '"'
end

-- JSON del trial con la forma del backend: id, kind, target, previous,
-- created_at y expires_at. `previous` se arma a mano (no con `json.encode`)
-- para respetar la forma del bloque: un array vacio es `[]` y un mapa vacio
-- es `{}`.
local function trialJSON(trial: any): string?
	if type(trial.previous) ~= "table" then return nil end
	local text = nil
	if trial.kind == TRIAL_KIND_STRUCTURE then
		local info = umbStructures.rootById(umbStructures.roots(S.schema), trial.target)
		text = encodeStructure(info, trial.previous)
	else
		text = encode(trial.previous)
	end
	if text == nil then return nil end
	return "{" ..
		"\"id\":" .. jsonQuote(trial.id) .. "," ..
		"\"kind\":" .. jsonQuote(trial.kind) .. "," ..
		"\"target\":" .. jsonQuote(trial.target) .. "," ..
		"\"previous\":" .. text .. "," ..
		"\"created_at\":" .. tostring(math.floor(noctalia.nowMs() / 1000)) .. "," ..
		"\"expires_at\":" .. tostring(trial.expiresAt) .. "}"
end

-- Persiste el trial. Si el backend no tiene el comando (B0) o falla, el trial
-- sigue en memoria: la escritura ya fue confirmada y no se pierde.
local function persistTrial(trial: any): ()
	if not S.trialSupported then
		if S.trialProbeDone then
			-- El backend no tiene `trial`: el trial queda en memoria y no se
			-- lanzan procesos que van a fallar en cada escritura. El aviso sale
			-- UNA vez por VM: en cada escritura seria ruido.
			if not S.trialWarned then
				S.trialWarned = true
				noctalia.log("settings: trial no persistido (el backend no tiene `trial`)")
			end
		else
			-- El sondeo todavia no termino: el trial espera en vez de
			-- escribirse a ciegas.
			S.trialPending = trial
		end
		return
	end
	local text = trialJSON(trial)
	if text == nil then
		noctalia.log("settings: trial no persistido (json)")
		return
	end
	noctalia.runAsync({ BIN, "settings", "trial", "set", text }, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			noctalia.log("settings: trial no persistido")
		end
	end, TRIAL_TIMEOUT_MS)
end

-- Borra el trial persistido. Best-effort: si el backend no lo tiene, el
-- archivo no existe y no hay nada que borrar.
local function clearPersistedTrial(): ()
	if not S.trialSupported then return end
	noctalia.runAsync({ BIN, "settings", "trial", "clear" }, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			noctalia.log("settings: no pude limpiar el trial persistido")
		end
	end, TRIAL_TIMEOUT_MS)
end

-- Arranca la ventana de arrepentimiento de una escritura.
local function startTrial(kind: string, target: string, previous: any): ()
	if type(previous) ~= "table" then return end
	local now = noctalia.nowMs()
	S.trial = {
		id = "trial-" .. tostring(now) .. "-" .. target,
		kind = kind,
		target = target,
		previous = umbStructures.clone(previous),
		expiresAt = now + TRIAL_MS,
	}
	-- Sin `setTimeout`: `update()` corre cada segundo mientras dura el trial.
	noctalia.setUpdateInterval(TRIAL_TICK_MS)
	publishTrial()
	persistTrial(S.trial)
end

keepTrial = function(): ()
	-- `Keep`: el valor nuevo se queda; solo se apaga el contador.
	if S.trial == nil then return end
	clearTrial()
	clearPersistedTrial()
end

-- `Go back` (o vencimiento): se reescribe el bloque anterior con el mismo
-- camino que un guardado y se re-lee la pagina afectada. Un fallo del backend
-- se publica como error conservando lo que hay en pantalla.
revertTrial = function(expired: boolean): ()
	local trial = S.trial
	if trial == nil then return end
	local kind = trial.kind
	local target = trial.target
	local previous = trial.previous
	clearTrial()
	clearPersistedTrial()
	local text = nil
	if kind == TRIAL_KIND_STRUCTURE then
		local info = umbStructures.rootById(umbStructures.roots(S.schema), target)
		text = encodeStructure(info, previous)
	else
		text = encode(previous)
	end
	if text == nil then
		noctalia.log("settings: no se pudo restaurar " .. target)
		return
	end
	if expired then noctalia.log("settings: trial de " .. target .. " vencido, se restaura") end
	noctalia.runAsync({ BIN, "settings", "umbriel", "set", target, text }, function(result: any)
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		local message = ""
		if ok and type(decoded) == "table" and decoded.ok == false then
			message = tostring(decoded.error or "")
		end
		if code ~= 0 or message ~= "" then
			if message == "" then message = "exit " .. tostring(code) end
			noctalia.log("settings: no se pudo restaurar " .. target .. ": " .. message)
			return
		end
		-- Se re-lee la pagina afectada por el restore.
		if kind == TRIAL_KIND_STRUCTURE then
			loadStructure(target)
		else
			loadKeybinds()
		end
	end, WRITE_TIMEOUT_MS)
end

-- Escritura del bloque completo (guardar o borrar un item). Valida la raiz
-- contra el schema, encodea el valor y usa argv separado; despues re-lee.
writeStructure = function(request: any): ()
	local root = tostring(request.root or "")
	local info = umbStructures.rootById(umbStructures.roots(S.schema), root)
	if info == nil then
		noctalia.log("settings: raiz de estructura desconocida " .. root)
		return
	end
	local value = request.value
	if type(value) ~= "table" then
		publishStructure(root, "ready", S.structValue, T("umbriel.structure.error.badValue"))
		return
	end
	-- `previous` es el ultimo valor publicado ANTES de esta escritura: es a lo
	-- que vuelve `Go back`. Se toma aca porque `loadStructure` lo reemplaza, y
	-- solo vale si el valor publicado es de ESTA raiz.
	-- `previous` es el ultimo valor publicado de ESTA raiz (no de otra): sin
	-- el no hay trial, porque no se puede volver a un valor desconocido.
	local previous = S.structPrev[root]
	local text = encodeStructure(info, value)
	if text == nil then
		publishStructure(root, "ready", S.structValue, T("umbriel.error.encode"))
		return
	end
	noctalia.runAsync({ BIN, "settings", "umbriel", "set", root, text }, function(result: any)
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		local message = ""
		if ok and type(decoded) == "table" and decoded.ok == false then
			message = tostring(decoded.error or "")
		end
		if code ~= 0 or message ~= "" then
			if message == "" then message = "exit " .. tostring(code) end
			noctalia.log("settings: estructura " .. root .. " fallo: " .. message)
			publishStructure(root, "ready", S.structValue, message)
			return
		end
		-- Escritura confirmada: CUALQUIER raiz abre la ventana de 15 s (B6).
		-- Si el set fallo no hay trial (el contrato ya volvio con error).
		startTrial(TRIAL_KIND_STRUCTURE, root, previous)
		loadStructure(root)
	end, WRITE_TIMEOUT_MS)
end

-- ── Atajos de Umbriel (B4) ─────────────────────────────────────────────────

local function publishKeybinds(status: string, kb: any, gs: any, err: any): ()
	noctalia.state.set(KBD_KEY, {
		status = status,
		keybinds = kb,
		global = gs,
		error = err,
		updatedAt = noctalia.nowMs(),
	})
end

-- ── Acciones del picker (B4c) ──────────────────────────────────────────────
-- `umbriel msg --help` es la unica fuente: lista las acciones agrupadas y con
-- sus argumentos, y es lo mismo que muestra el cheatsheet del compositor. Se
-- parsea en el service (modulo puro `actions`) y la pagina solo filtra.

local function publishActions(status: string, list: any, err: any): ()
	local groups: any = {}
	local actions: any = {}
	if type(list) == "table" then
		groups = actionList.groups(list)
		actions = list
	end
	noctalia.state.set(ACT_KEY, {
		status = status,
		groups = groups,
		actions = actions,
		error = err,
		updatedAt = noctalia.nowMs(),
	})
end

-- Un tramo por tick: parte lineas, lee ACTIONS_LINES_PER_TICK y publica el
-- resultado al llegar al final. Es la unica forma de parsear 219 lineas sin
-- pasarse del presupuesto de CPU de un callback.
local function advanceActions(): ()
	if S.actLines == nil then
		S.actLines = actionList.lines(S.actText)
		S.actIndex = 1
		S.actParts = { groups = {}, actions = {} }
		S.actCurrent = nil
	end
	local lines = S.actLines
	local last = S.actIndex + ACTIONS_LINES_PER_TICK - 1
	if last > #lines then last = #lines end
	if last >= S.actIndex then
		local part = actionList.chunk(lines, S.actIndex, last, S.actCurrent)
		S.actCurrent = part.current
		actionList.merge(S.actParts, part)
		S.actIndex = last + 1
	end
	if S.actIndex <= #lines then return end
	-- Fin del help: se publica una sola vez y se restaura el intervalo.
	local list = S.actParts.actions
	S.actText = nil
	S.actLines = nil
	S.actIndex = 1
	S.actCurrent = nil
	S.actParts = nil
	S.actLoading = false
	if type(list) ~= "table" or #list == 0 then
		-- Un help legible pero sin acciones NO se inventa: la pagina cae al
		-- input de texto (fallback del encargo).
		publishActions("error", nil, T("umbriel.actions.error.parse"))
	else
		S.actActions = list
		publishActions("ready", list, nil)
	end
	noctalia.setUpdateInterval(if S.trial ~= nil then TRIAL_TICK_MS else REFRESH_MS)
end

loadActions = function(): ()
	if S.actLoading then return end
	-- La lista ya parseada se reusa: abrir el picker no gasta un proceso.
	local cached = S.actActions
	if type(cached) == "table" and #cached > 0 then
		publishActions("ready", cached, nil)
		return
	end
	if not noctalia.commandExists(UMBRIEL_BIN) then
		publishActions("error", nil, T("umbriel.actions.error.backend"))
		return
	end
	S.actLoading = true
	publishActions("loading", nil, nil)
	-- argv separado, sin shell: el binario y dos palabras fijas.
	noctalia.runAsync({ UMBRIEL_BIN, "msg", "--help" }, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			S.actLoading = false
			publishActions("error", nil, "exit " .. tostring(code))
			return
		end
		-- El callback solo guarda el texto: parsearlo aca revienta el budget.
		S.actText = tostring(result and result.stdout or "")
		noctalia.setUpdateInterval(ACTIONS_TICK_MS)
	end, ACTIONS_TIMEOUT_MS)
end

-- ── Coincidencias para el picker de `match` (B3d) ──────────────────────────
-- Cuatro lecturas en serie, todas de solo lectura: `get window_rule` y
-- `get layer_rule` (backend B0) y `umbriel windows --json` / `umbriel layers
-- --json` (compositor). El resultado se deduplica y ordena en el modulo puro
-- `matches`; la pagina solo filtra y elige.
--
-- El catalogo (`b3l0w list --json`) NO se lee: el flag no existe en el CLI
-- 0.5.1 (imprime la tabla humana e ignora `--json`), asi que hoy no hay fuente
-- de `app_id` por catalogo. Ver `bugs.md`.

local function publishMatches(status: string, entries: any, err: any): ()
	local list = if type(entries) == "table" then entries else {}
	noctalia.state.set(MATCH_KEY, {
		status = status,
		entries = list,
		-- Los grupos viajan listos: la pagina dibuja secciones, no los arma.
		groups = matchModel.groups(list),
		error = err,
		updatedAt = noctalia.nowMs(),
	})
end

-- Lectura que tolera un JSON vacio o invalido: el picker sigue con lo que haya
-- (una raiz sin escribir es el caso normal, no un error).
local function readJSON(argv: any, onDone: (any) -> ()): ()
	noctalia.runAsync(argv, function(result: any)
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		if code ~= 0 or not ok or type(decoded) ~= "table" then
			onDone(nil)
			return
		end
		onDone(decoded)
	end, MATCH_TIMEOUT_MS)
end

loadMatches = function(): ()
	if S.mtLoading then return end
	-- La lista ya leida se reusa: abrir el picker dos veces no gasta procesos.
	local cached = S.mtEntries
	if type(cached) == "table" and #cached > 0 then
		publishMatches("ready", cached, nil)
		return
	end
	local haveBackend = noctalia.commandExists(BIN)
	local haveCompositor = noctalia.commandExists(UMBRIEL_BIN)
	if not haveBackend and not haveCompositor then
		publishMatches("error", {}, T("umbriel.match.error.backend"))
		return
	end
	S.mtLoading = true
	publishMatches("loading", {}, nil)
	local config: any = {}
	local live: any = {}
	local function finish(): ()
		S.mtLoading = false
		local entries = matchModel.collect({ config = config, live = live })
		S.mtEntries = entries
		publishMatches("ready", entries, nil)
	end
	local function readLayers(): ()
		if not haveCompositor then
			finish()
			return
		end
		readJSON({ UMBRIEL_BIN, "layers", "--json" }, function(decoded: any)
			live.layers = decoded
			finish()
		end)
	end
	local function readWindows(): ()
		if not haveCompositor then
			readLayers()
			return
		end
		-- `windows --json` trae `app_id` y `title` por ventana; `class` no
		-- existe en el contrato del compositor (medido con la salida real).
		readJSON({ UMBRIEL_BIN, "windows", "--json" }, function(decoded: any)
			live.windows = decoded
			readLayers()
		end)
	end
	local function readLayerRule(): ()
		if not haveBackend then
			readWindows()
			return
		end
		readJSON({ BIN, "settings", "umbriel", "get", "layer_rule" }, function(decoded: any)
			if type(decoded) == "table" and type(decoded.value) == "table" then config.layer_rule = decoded.value end
			readWindows()
		end)
	end
	if not haveBackend then
		readWindows()
		return
	end
	readJSON({ BIN, "settings", "umbriel", "get", "window_rule" }, function(decoded: any)
		if type(decoded) == "table" and type(decoded.value) == "table" then config.window_rule = decoded.value end
		readLayerRule()
	end)
end

-- ── Apps `.desktop` para el picker de `spawn_when_empty` (P8c) ──────────────
local function publishApps(status: string, entries: any, err: any): ()
	noctalia.state.set(keys.appPicker, {
		status = status,
		entries = if type(entries) == "table" then entries else {},
		error = err,
		updatedAt = noctalia.nowMs(),
	})
end

loadApps = function(): ()
	if S.appsLoading then return end
	local cached = S.appsEntries
	if type(cached) == "table" and #cached > 0 then
		publishApps("ready", cached, nil)
		return
	end
	S.appsLoading = true
	publishApps("loading", {}, nil)
	local dirs: { string } = { "/usr/share/applications" }
	local home = noctalia.getenv("HOME")
	if type(home) == "string" and home ~= "" then
		table.insert(dirs, home .. "/.local/share/applications")
	end
	local inputs: { any } = {}
	local seenFiles: { [string]: boolean } = {}
	local failed = 0
	for _, dir in ipairs(dirs) do
		local ok, names = pcall(noctalia.listDir, dir)
		if not ok or type(names) ~= "table" then
			failed += 1
		else
			for _, raw in ipairs(names) do
				local name = tostring(raw)
				if string.sub(name, -8) == ".desktop" and #inputs < appsModel.MAX_ENTRIES then
					local path = name
					if string.find(name, "/", 1, true) == nil then path = dir .. "/" .. name end
					if not seenFiles[path] then
						seenFiles[path] = true
						local okRead, text = pcall(noctalia.readFile, path)
						if okRead and type(text) == "string" then
							table.insert(inputs, { id = name, text = text })
						end
					end
				end
			end
		end
	end
	local entries = appsModel.collect(inputs)
	S.appsLoading = false
	if #inputs == 0 and failed >= #dirs then
		publishApps("error", {}, T("umbriel.apps.error.backend"))
		return
	end
	S.appsEntries = entries
	publishApps("ready", entries, nil)
end

-- `get <mapa>` con la regla del editor: una clave no escrita NO es un error
-- (el backend responde `clave desconocida o sin valor` y el mapa arranca en
-- `{}`); cualquier otro fallo si se publica.
local function readMap(name: string, onDone: (any?, string?) -> ()): ()
	noctalia.runAsync({ BIN, "settings", "umbriel", "get", name }, function(result: any)
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		if not ok or type(decoded) ~= "table" then
			onDone(nil, T("umbriel.keybinds.error.backend"))
			return
		end
		if type(decoded.value) == "table" then
			onDone(decoded.value, nil)
			return
		end
		local message = tostring(decoded.error or "")
		local missing = string.find(message, "clave desconocida", 1, true) ~= nil
			or string.find(message, "sin valor", 1, true) ~= nil
		if missing then
			-- Sin valor en el TOML: mapa vacio, no error (mapa `{}` es valido).
			onDone({}, nil)
			return
		end
		if code ~= 0 or decoded.ok == false then
			onDone(nil, message ~= "" and message or ("exit " .. tostring(code)))
			return
		end
		onDone({}, nil)
	end, WRITE_TIMEOUT_MS)
end

-- Lee los dos mapas en serie (dos `get`, nunca un shell) y publica el estado
-- listo. `kbLoading` evita dos lecturas encimadas por clicks seguidos.
loadKeybinds = function(): ()
	if S.kbLoading then return end
	if not noctalia.commandExists(BIN) then
		publishKeybinds("error", nil, nil, T("umbriel.error.backend"))
		return
	end
	S.kbLoading = true
	publishKeybinds("loading", nil, nil, nil)
	readMap("keybinds", function(kb: any?, err: string?)
		if err ~= nil then
			S.kbLoading = false
			publishKeybinds("error", nil, nil, err)
			return
		end
		readMap("global_shortcuts", function(gs: any?, err2: string?)
			S.kbLoading = false
			if err2 ~= nil then
				publishKeybinds("error", nil, nil, err2)
				return
			end
			S.kbKeybinds = kb or {}
			S.kbGlobal = gs or {}
			publishKeybinds("ready", S.kbKeybinds, S.kbGlobal, nil)
		end)
	end)
end

-- Un mapa con forma invalida no se manda: el panel solo puede publicar
-- `keybinds -> string|table` y `global_shortcuts -> app -> id -> string`.
local function validKeybindMap(value: any): boolean
	if type(value) ~= "table" then return false end
	for chord, entry in pairs(value) do
		if type(chord) ~= "string" or chord == "" then return false end
		local kind = type(entry)
		if kind ~= "string" and kind ~= "table" then return false end
	end
	return true
end

local function validGlobalMap(value: any): boolean
	if type(value) ~= "table" then return false end
	for app, bucket in pairs(value) do
		if type(app) ~= "string" or app == "" then return false end
		if type(bucket) ~= "table" then return false end
		for id, chord in pairs(bucket) do
			if type(id) ~= "string" or id == "" then return false end
			if type(chord) ~= "string" or chord == "" then return false end
		end
	end
	return true
end

-- Escritura del mapa COMPLETO (`set keybinds <json>`), con la clave como
-- argumento y el JSON como argumento separado; despues se re-lee. Un mapa
-- vacio viaja como `{}` (lo acepta el backend).
writeKeybindMap = function(name: string, value: any): ()
	-- El mapa publicado hasta ahora es el `previous` del trial (B6): lo que
	-- `Go back` reescribe.
	local previous = nil
	if name == "global_shortcuts" then previous = S.kbGlobal else previous = S.kbKeybinds end
	local valid = false
	if name == "global_shortcuts" then
		valid = validGlobalMap(value)
	else
		valid = validKeybindMap(value)
	end
	if not valid then
		noctalia.log("settings: mapa de atajos invalido para " .. name)
		publishKeybinds("ready", S.kbKeybinds or {}, S.kbGlobal or {}, T("umbriel.keybinds.error.badMap"))
		return
	end
	local text = encode(value)
	if text == nil then
		publishKeybinds("ready", S.kbKeybinds or {}, S.kbGlobal or {}, T("umbriel.error.encode"))
		return
	end
	noctalia.runAsync({ BIN, "settings", "umbriel", "set", name, text }, function(result: any)
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		local message = ""
		if ok and type(decoded) == "table" and decoded.ok == false then
			message = tostring(decoded.error or "")
		end
		if code ~= 0 or message ~= "" then
			if message == "" then message = "exit " .. tostring(code) end
			noctalia.log("settings: atajos " .. name .. " fallo: " .. message)
			publishKeybinds("ready", S.kbKeybinds or {}, S.kbGlobal or {}, message)
			return
		end
		-- Escritura confirmada: el mapa tambien abre la ventana de 15 s.
		startTrial(TRIAL_KIND_KEYBINDS, name, previous)
		loadKeybinds()
	end, WRITE_TIMEOUT_MS)
end

-- ── Presets de Noctalia (B5) ───────────────────────────────────────────────
--
-- `b3l0w settings preset` ya existe (B0): el service solo lo llama con argv
-- separado y consume JSON. Dos particularidades del backend:
--   1. los shipped se leen de `<state_dir>/presets` (Paths.ShippedPresets en
--      b3l0w-cli), que NO es el directorio del plugin: el preset que viaja en
--      `presets/noctalia/b3l0w.toml` se materializa ahi, comparando el texto
--      para no reescribirlo en cada apertura;
--   2. `preset apply` reescribe `settings.toml` y hace `config-reload`: el
--      estado que devuelve el backend es la unica confirmacion, y el diff se
--      recalcula despues porque el state cambio.

local SHIPPED_ID = "b3l0w"
local INSTALL_TIMEOUT_MS = 5000
-- Un tick corto alcanza para el diff pendiente: `update()` lo calcula en un
-- callback propio y vuelve al intervalo normal del doctor.
local PR_DIFF_TICK_MS = 250

local function publishPresets(status: string, extra: any?): ()
	local out: any = {
		status = status,
		list = S.prList or {},
		id = S.prID,
		show = S.prShow,
		diff = S.prDiff,
		diffError = S.prDiffError,
		error = S.prError,
		applied = S.prApplied,
		updatedAt = noctalia.nowMs(),
	}
	if type(extra) == "table" then
		for name, value in pairs(extra) do out[name] = value end
	end
	noctalia.state.set(PR_KEY, out)
end

-- Un error del backend viaja como `{"ok":false,"error":"..."}` en stdout y el
-- texto en stderr; el panel tiene que ver ese mensaje y no un exit pelado. El
-- valor YA decodificado se pasa como argumento: decodificar otra vez consumiria
-- una respuesta mas del host y el mensaje se perderia.
local function backendMessage(decoded: any, result: any, code: number): string
	if type(decoded) == "table" then
		local message = decoded.error
		if type(message) == "string" and message ~= "" then return message end
	end
	local stderr = result and result.stderr or ""
	if type(stderr) == "string" and stderr ~= "" then
		local line = string.match(stderr, "([^\n]+)")
		if line ~= nil then return line end
	end
	return "exit " .. tostring(code)
end

-- Copia el preset shipped del plugin al directorio que lee el backend si falta
-- o cambio. `onDone` corre siempre: un fallo se publica como aviso y la lista
-- sigue funcionando (puede tener presets del usuario).
local function installShipped(onDone: () -> ()): ()
	local dir = S.stateDir
	local pluginDir = noctalia.pluginDir()
	if type(dir) ~= "string" or dir == "" or type(pluginDir) ~= "string" or pluginDir == "" then
		S.shippedError = T("presets.error.shipped")
		onDone()
		return
	end
	local source = pluginDir .. "/presets/noctalia/" .. SHIPPED_ID .. ".toml"
	local raw = noctalia.readFile(source)
	if type(raw) ~= "string" or raw == "" then
		S.shippedError = T("presets.error.shipped")
		noctalia.log("settings: no pude leer el preset shipped en " .. source)
		onDone()
		return
	end
	local targetDir = dir .. "/presets"
	local target = targetDir .. "/" .. SHIPPED_ID .. ".toml"
	local current = noctalia.readFile(target)
	if type(current) == "string" and current == raw then
		S.shippedError = nil
		onDone()
		return
	end
	-- El directorio puede no existir todavia: `mkdir -p` es un argv separado
	-- (nada de shell) y despues se escribe el archivo.
	noctalia.runAsync({ "mkdir", "-p", targetDir }, function(_result: any)
		local ok, err = noctalia.writeFile(target, raw)
		if ok then
			S.shippedError = nil
		else
			S.shippedError = T("presets.error.shipped")
			noctalia.log("settings: no pude materializar el preset shipped: " .. tostring(err))
		end
		onDone()
	end, INSTALL_TIMEOUT_MS)
end

loadPresets = function(): ()
	if S.prLoading then return end
	if S.paused then return end
	S.prLoading = true
	publishPresets("loading")
	installShipped(function()
		if not noctalia.commandExists(BIN) then
			S.prLoading = false
			S.prError = T("umbriel.error.backend")
			publishPresets("error", { message = S.prError })
			return
		end
		noctalia.runAsync({ BIN, "settings", "preset", "list" }, function(result: any)
			S.prLoading = false
			local code = result and result.exitCode or -1
			local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
			if code ~= 0 or not ok or type(decoded) ~= "table" then
				local message = backendMessage(ok and decoded or nil, result, code)
				S.prError = message
				publishPresets("error", { message = message })
				return
			end
			S.prList = presets.list(decoded)
			-- La seleccion sobrevive un refresh solo si el preset sigue
			-- existiendo: uno borrado no puede quedar en el detalle.
			if presets.find(S.prList, S.prID) == nil then
				S.prID = nil
				S.prShow = nil
				S.prDiff = nil
				S.prDiffError = nil
			end
			S.prError = S.shippedError
			publishPresets("ready", { shippedError = S.shippedError })
			if S.prWanted ~= nil then
				local wanted = S.prWanted
				S.prWanted = nil
				showPreset(wanted)
			elseif S.prID ~= nil then
				showPreset(S.prID)
			elseif #(S.prList or {}) > 0 then
				showPreset(S.prList[1].id)
			end
		end, PRESET_TIMEOUT_MS)
	end)
end

-- `show` y el diff son DOS lecturas: el TOML del preset y el state efectivo.
-- El diff se calcula aca y no en el panel para que el service siga siendo el
-- unico que conoce el contrato del backend.
showPreset = function(id: string): ()
	if not presets.validID(id) then
		S.prError = T("presets.error.id")
		publishPresets(S.prShow ~= nil and "ready" or "error", { message = S.prError })
		return
	end
	S.prID = id
	S.prShow = nil
	S.prDiff = nil
	S.prDiffError = nil
	S.prPending = nil
	publishPresets("loading")
	noctalia.runAsync({ BIN, "settings", "preset", "show", id }, function(result: any)
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		local show = nil
		if code == 0 and ok and type(decoded) == "table" then show = presets.show(decoded) end
		if show == nil then
			local message = backendMessage(ok and decoded or nil, result, code)
			S.prError = message
			publishPresets("error", { id = id, message = message })
			return
		end
		S.prShow = show
		S.prError = nil
		publishPresets("ready")
		noctalia.runAsync({ BIN, "settings", "noctalia", "export", "--json", "--sanitized" }, function(export: any)
			local ecode = export and export.exitCode or -1
			local eok, edoc = pcall(noctalia.json.decode, export and export.stdout or "")
			if ecode ~= 0 or not eok or type(edoc) ~= "table" or type(edoc.config) ~= "table" then
				S.prPending = nil
				S.prDiff = nil
				S.prDiffError = T("presets.error.export")
				publishPresets("ready")
				return
			end
			-- El diff se calcula en el proximo tick de `update()` y no aca: el
			-- callback de un comando tiene un presupuesto de CPU chico y, con
			-- cientos de claves, parsear el TOML del preset y aplanar el state
			-- en el mismo callback lo revienta (medido: el host corta el
			-- callback; no hay excepcion, la UI se queda sin diff).
			S.prPending = { id = show.id, toml = show.toml, config = edoc.config }
			S.prDiff = nil
			S.prDiffError = nil
			noctalia.setUpdateInterval(PR_DIFF_TICK_MS)
			publishPresets("ready")
		end, PRESET_TIMEOUT_MS)
	end, PRESET_TIMEOUT_MS)
end

applyPreset = function(request: any): ()
	local id = tostring(request.id or "")
	if not presets.validID(id) then
		S.prError = T("presets.error.id")
		publishPresets(S.prShow ~= nil and "ready" or "error", { message = S.prError })
		return
	end
	local keep = request.keep == true
	local argv: { string } = { BIN, "settings", "preset", "apply", id }
	if keep then table.insert(argv, "--keep-overrides") end
	S.prApplied = nil
	S.prError = nil
	publishPresets("applying", { id = id })
	noctalia.runAsync(argv, function(result: any)
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		if code ~= 0 or not ok or type(decoded) ~= "table" or decoded.ok == false then
			local message = backendMessage(ok and decoded or nil, result, code)
			noctalia.log("settings: preset " .. id .. " fallo: " .. message)
			S.prError = message
			publishPresets(S.prShow ~= nil and "ready" or "error", { message = message })
			return
		end
		S.prError = nil
		S.prApplied = {
			id = id,
			backup = tostring(decoded.backup or ""),
			overridesKept = decoded.overrides_kept == true,
		}
		S.prID = id
		S.prWanted = id
		loadPresets()
	end, PRESET_TIMEOUT_MS)
end

savePreset = function(request: any): ()
	local slug, errKey = presets.validName(request.name)
	if slug == nil then
		S.prError = T(errKey or "presets.error.nameInvalid")
		publishPresets(S.prShow ~= nil and "ready" or "error", { message = S.prError })
		return
	end
	S.prError = nil
	publishPresets("saving")
	noctalia.runAsync({ BIN, "settings", "preset", "save", slug }, function(result: any)
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		if code ~= 0 or not ok or type(decoded) ~= "table" or decoded.ok == false then
			local message = backendMessage(ok and decoded or nil, result, code)
			noctalia.log("settings: no pude guardar el preset " .. slug .. ": " .. message)
			S.prError = message
			publishPresets(S.prShow ~= nil and "ready" or "error", { message = message })
			return
		end
		S.prError = nil
		S.prApplied = nil
		local saved = tostring(decoded.id or slug)
		S.prID = saved
		S.prWanted = saved
		loadPresets()
	end, WRITE_TIMEOUT_MS)
end

deletePreset = function(request: any): ()
	local id = tostring(request.id or "")
	if not presets.validID(id) then
		S.prError = T("presets.error.id")
		publishPresets(S.prShow ~= nil and "ready" or "error", { message = S.prError })
		return
	end
	-- El shipped es inmutable: se corta aca y no se gasta un proceso, aunque
	-- el backend tambien lo rechace.
	if not presets.deletable(presets.find(S.prList or {}, id)) then
		S.prError = T("presets.error.shippedDelete")
		publishPresets("ready", { message = S.prError })
		return
	end
	S.prError = nil
	publishPresets("deleting", { id = id })
	noctalia.runAsync({ BIN, "settings", "preset", "delete", id }, function(result: any)
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		if code ~= 0 or not ok or type(decoded) ~= "table" or decoded.ok == false then
			local message = backendMessage(ok and decoded or nil, result, code)
			noctalia.log("settings: no pude borrar el preset " .. id .. ": " .. message)
			S.prError = message
			publishPresets("ready", { message = message })
			return
		end
		S.prError = nil
		S.prApplied = nil
		if S.prID == id then
			S.prID = nil
			S.prShow = nil
			S.prDiff = nil
			S.prDiffError = nil
		end
		loadPresets()
	end, WRITE_TIMEOUT_MS)
end

-- ── Trial persistido (B6) ──────────────────────────────────────────────────
--
-- `b3l0w settings trial get` devuelve `{"trial": null}` si no hay archivo y el
-- trial vivo si lo hay. Un trial que vencio con la VM caida se restaura y se
-- borra; uno que sigue vivo se adopta (banner + tick de 1 s).
--
-- El backend B0 todavia NO tiene el subcomando `trial`: la llamada falla y el
-- plugin sigue con el trial solo en memoria (best-effort, sin bloquear).

local function adoptTrial(payload: any): ()
	if type(payload) ~= "table" then return end
	local id = tostring(payload.id or "")
	local kind = tostring(payload.kind or "")
	local target = tostring(payload.target or "")
	local expiresAt = tonumber(payload.expires_at) or 0
	local previous = payload.previous
	if id == "" or expiresAt <= 0 or type(previous) ~= "table" then
		noctalia.log("settings: trial persistido invalido")
		return
	end
	if kind ~= TRIAL_KIND_STRUCTURE and kind ~= TRIAL_KIND_KEYBINDS then
		noctalia.log("settings: trial persistido de kind desconocido")
		return
	end
	-- Guard contra doble restore: si el trial ya se restoreo, no se vuelve a
	-- tocar el archivo.
	if S.trialRestored then return end
	if expiresAt <= noctalia.nowMs() then
		-- Vencio con la VM caida: se restaura el valor anterior y se limpia.
		S.trialRestored = true
		S.trial = {
			id = id,
			kind = kind,
			target = target,
			previous = previous,
			expiresAt = expiresAt,
		}
		noctalia.log("settings: el trial persistido vencio, se restaura")
		revertTrial(true)
		return
	end
	-- Sigue vivo: se adopta con su cuenta regresiva.
	S.trial = {
		id = id,
		kind = kind,
		target = target,
		previous = previous,
		expiresAt = expiresAt,
	}
	noctalia.setUpdateInterval(TRIAL_TICK_MS)
	publishTrial()
end

local function loadTrial(): ()
	S.trialChecked = true
	S.trialProbeDone = true
	if not noctalia.commandExists(BIN) then
		S.trialSupported = false
		return
	end
	noctalia.runAsync({ BIN, "settings", "trial", "get" }, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			-- El backend B0 no tiene el subcomando `trial`: el plugin sigue en
			-- memoria y no vuelve a preguntar (ni a lanzar procesos inútiles).
			S.trialSupported = false
			S.trialPending = nil
			-- El aviso sale aca: en las escrituras siguientes ya se sabe que
			-- el backend no lo soporta y no se repite.
			S.trialWarned = true
			noctalia.log("settings: el backend no tiene `trial`: el trial queda en memoria")
			return
		end
		-- El backend soporta `trial`: el que abrio antes del sondeo se
		-- persiste ahora.
		S.trialSupported = true
		local pending = S.trialPending
		S.trialPending = nil
		if pending ~= nil then persistTrial(pending) end
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		if not ok or type(decoded) ~= "table" then
			noctalia.log("settings: trial persistido ilegible")
			return
		end
		adoptTrial(decoded.trial)
	end, TRIAL_TIMEOUT_MS)
end

-- ── Backups (B6) ───────────────────────────────────────────────────────────
--
-- `b3l0w settings backup list` devuelve `{"backups":[{id, created_at,
-- files}]}`. `backup restore <id>` devuelve `{"ok":true,"id":...,"restored":
-- [...]}` y, con el backend B6, tambien `pre_backup` (el backup del estado
-- anterior, para deshacer). El backend B0 restaura SIN red de seguridad: el
-- plugin lo avisa y no promete un undo que no existe.

local function publishBackups(status: string, extra: any?): ()
	local out: any = {
		status = status,
		list = S.bkList or {},
		id = S.bkID,
		error = S.bkError,
		restored = S.bkRestored,
		updatedAt = noctalia.nowMs(),
	}
	if type(extra) == "table" then
		for name, value in pairs(extra) do out[name] = value end
	end
	noctalia.state.set(BK_KEY, out)
end

loadBackups = function(): ()
	if S.bkLoading then return end
	if S.paused then return end
	if not noctalia.commandExists(BIN) then
		S.bkError = T("umbriel.error.backend")
		publishBackups("error", { message = S.bkError })
		return
	end
	S.bkLoading = true
	publishBackups("loading")
	noctalia.runAsync({ BIN, "settings", "backup", "list" }, function(result: any)
		S.bkLoading = false
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		if code ~= 0 or not ok or type(decoded) ~= "table" then
			S.bkError = T("backups.error.list")
			publishBackups("error", { message = S.bkError })
			return
		end
		S.bkList = backups.list(decoded)
		S.bkError = nil
		-- La seleccion sobrevive al refresh solo si el backup sigue existiendo.
		if backups.find(S.bkList, S.bkID) == nil then
			S.bkID = nil
			S.bkRestored = nil
		end
		publishBackups("ready")
	end, BACKUP_TIMEOUT_MS)
end

restoreBackup = function(id: string): ()
	if not backups.validID(id) then
		S.bkError = T("backups.error.id")
		publishBackups("ready", { message = S.bkError })
		return
	end
	S.bkError = nil
	S.bkRestored = nil
	publishBackups("restoring", { id = id })
	noctalia.runAsync({ BIN, "settings", "backup", "restore", id }, function(result: any)
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		if code ~= 0 or not ok or type(decoded) ~= "table" or decoded.ok == false then
			local message = ""
			if ok and type(decoded) == "table" then message = tostring(decoded.error or "") end
			if message == "" then message = "exit " .. tostring(code) end
			S.bkError = message
			noctalia.log("settings: no pude restaurar el backup " .. id .. ": " .. message)
			publishBackups("ready", { message = message })
			return
		end
		S.bkError = nil
		S.bkRestored = {
			id = tostring(decoded.id or id),
			restored = type(decoded.restored) == "table" and decoded.restored or {},
			-- Con el backend B6 el restore deja un backup del estado anterior.
			-- Con el B0 no viene: la UI avisa que no hay como deshacer.
			preBackup = tostring(decoded.pre_backup or ""),
		}
		publishBackups("ready")
		-- El restore pisa archivos: el schema, las estructuras, los atajos y
		-- los presets se releen para que la UI muestre el estado nuevo.
		loadSnapshot(nil)
		loadKeybinds()
		loadPresets()
	end, BACKUP_TIMEOUT_MS)
end

-- ── Tienda b3l0w (016) ──────────────────────────────────────────────────────
--
-- Contrato 015: `b3l0w settings catalog apps|plugins|services|system` devuelve
-- `{"ok":true,"items":[...]}` y `catalog install|uninstall <name>` muta con la
-- confirmacion que ya pidio el panel. Argv SIEMPRE separado: nunca `sh -c`,
-- nunca `pacman`/`docker`/`sudo` desde el plugin. El timeout es de 30 s.

local function publishStore(status: string, extra: any?): ()
	local out: any = {
		status = status,
		items = S.stItems,
		category = S.stCategory,
		busy = S.stBusy,
		result = S.stResult,
		error = S.stError,
		updatedAt = noctalia.nowMs(),
	}
	if type(extra) == "table" then
		for name, value in pairs(extra) do out[name] = value end
	end
	noctalia.state.set(keys.store, out)
end

loadStore = function(request: any): ()
	local category = S.stCategory or "apps"
	if type(request) == "table" and request.category ~= nil then category = tostring(request.category) end
	if not store.validCategory(category) then category = "apps" end
	if S.stLoading then return end
	if S.paused then return end
	S.stCategory = category
	S.stError = nil
	if not noctalia.commandExists(BIN) then
		S.stError = T("store.error.backend")
		publishStore("error", { message = S.stError })
		return
	end
	S.stLoading = true
	publishStore("loading")
	noctalia.runAsync({ BIN, "settings", "catalog", category }, function(result: any)
		S.stLoading = false
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		if code ~= 0 or not ok or type(decoded) ~= "table" or decoded.ok == false then
			S.stError = backendMessage(ok and decoded or nil, result, code)
			if S.stError == "" then S.stError = T("store.error.list") end
			noctalia.log("settings: no pude leer el catalogo " .. category .. ": " .. S.stError)
			-- H-03: una falla de lectura publica `error` (la vista con
			-- Reintentar existe); antes quedaba `ready` con lista vacia.
			publishStore("error", { message = S.stError })
			return
		end
		S.stItems[category] = store.items(decoded, category)
		S.stError = nil
		publishStore("ready")
	end, STORE_TIMEOUT_MS)
end

-- Abre la terminal para lo que necesita sudo: el panel nunca ejecuta sudo.
-- `kitty --hold -e b3l0w settings catalog <verbo> <tipo> <id> --yes` con argv
-- separado. `--hold` deja la ventana abierta cuando el comando termina: sin
-- eso kitty se cierra al instante y la salida no se lee.
local function openStoreTerminal(verb: string, kind: string, id: string): ()
	if not noctalia.commandExists("kitty") then
		S.stError = T("store.error.backend")
		publishStore("ready", { message = S.stError })
		return
	end
	S.stResult = T("store.terminalOpened", { name = id })
	publishStore("ready")
	noctalia.runAsync({ "kitty", "--hold", "-e", BIN, "settings", "catalog", verb, kind, id, "--yes" }, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			noctalia.log("settings: la terminal de la tienda salio con " .. tostring(code))
		end
		-- Al cerrar la terminal el catalogo puede haber cambiado: se relee.
		loadStore({ category = kind })
	end, TERMINAL_TIMEOUT_MS)
end

storeMutate = function(verb: string, request: any): ()
	if verb ~= "install" and verb ~= "uninstall" then return end
	-- El id es la identidad para mutar (`b3l0w/anilist` en los plugins); el
	-- nombre es la etiqueta visible. El tipo dice que comando del CLI va.
	local id = tostring(request.id or request.name or "")
	local label = tostring(request.name or id)
	local kind = tostring(request.kind or request.category or "")
	-- Sin tipo explicito: se busca el item en el catalogo ya leido.
	if not store.installable(kind) then
		for _, cat in ipairs(store.CATEGORIES) do
			local list = S.stItems[cat]
			if type(list) == "table" and store.find(list, id) ~= nil and store.installable(cat) then
				kind = cat
				break
			end
		end
	end
	if not store.installable(kind) then
		S.stError = T("store.error.kind")
		publishStore("ready", { message = S.stError })
		return
	end
	if not store.validNameFor(kind, id) then
		S.stError = T("store.error.name")
		publishStore("ready", { message = S.stError })
		return
	end
	if request.terminal == true then
		openStoreTerminal(verb, kind, id)
		return
	end
	if S.paused then return end
	if S.stBusy ~= nil then return end
	if not noctalia.commandExists(BIN) then
		S.stError = T("store.error.backend")
		publishStore("error", { message = S.stError })
		return
	end
	S.stBusy = id
	S.stResult = nil
	S.stError = nil
	publishStore("ready")
	noctalia.runAsync({ BIN, "settings", "catalog", verb, kind, id, "--yes" }, function(result: any)
		S.stBusy = nil
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		if code ~= 0 or not ok or type(decoded) ~= "table" or decoded.ok == false then
			local message = backendMessage(ok and decoded or nil, result, code)
			if message == "" then message = T("store.error.list") end
			S.stError = message
			noctalia.log("settings: no pude " .. verb .. " " .. id .. ": " .. message)
			publishStore("ready", { message = message })
			return
		end
		local resultKey = if verb == "install" then "store.installedOk" else "store.uninstalledOk"
		S.stResult = T(resultKey, { name = label })
		S.stError = nil
		publishStore("ready")
		-- El catalogo de esa categoria cambio: se relee.
		S.stCategory = kind
		loadStore({ category = kind })
	end, STORE_TIMEOUT_MS)
end

-- ── Actualizaciones (016) ───────────────────────────────────────────────────
--
-- `b3l0w settings update check|status|doctor|channel` -> `{"ok":true,...}`.
-- `channel` con `channel = "stable"|"edge"` cambia de canal (el panel ya pidio
-- confirmacion); sin `channel` lee el canal actual. El upgrade NO se ejecuta:
-- se abre `kitty -e b3l0w update`.

local function publishUpdates(status: string, extra: any?): ()
	local out: any = {
		status = status,
		section = S.updSection,
		check = S.updCheck,
		statusInfo = S.updStatus,
		doctor = S.updDoctor,
		channel = S.updChannel,
		channelResult = S.updChannelResult,
		error = S.updError,
		updatedAt = noctalia.nowMs(),
	}
	if type(extra) == "table" then
		for name, value in pairs(extra) do out[name] = value end
	end
	noctalia.state.set(keys.updates, out)
end

local function openUpgradeTerminal(): ()
	if not noctalia.commandExists("kitty") then
		S.updError = T("updates.error.upgrade")
		publishUpdates("ready", { message = S.updError })
		return
	end
	S.updError = nil
	publishUpdates("ready")
	noctalia.runAsync({ "kitty", "--hold", "-e", BIN, "update" }, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			noctalia.log("settings: la terminal de upgrade salio con " .. tostring(code))
		end
		-- Al cerrar la terminal puede haber cambios: se relee el check.
		updateAction("check", {})
	end, TERMINAL_TIMEOUT_MS)
end

updateAction = function(section: string, request: any): ()
	if not updates.validSection(section) then section = "check" end
	if section == "check" and request.upgrade == true then
		openUpgradeTerminal()
		return
	end
	local channelArg = nil
	if section == "channel" and type(request.channel) == "string" and request.channel ~= "" then
		if not updates.validChannel(request.channel) then
			S.updError = T("updates.error.channel")
			publishUpdates("ready", { message = S.updError })
			return
		end
		channelArg = request.channel
	end
	if S.updLoading or S.paused then return end
	S.updSection = section
	S.updError = nil
	if not noctalia.commandExists(BIN) then
		S.updError = T("store.error.backend")
		publishUpdates("error", { message = S.updError })
		return
	end
	S.updLoading = true
	publishUpdates("loading")
	local argv: { string } = { BIN, "settings", "update", section }
	if channelArg ~= nil then table.insert(argv, channelArg) end
	noctalia.runAsync(argv, function(result: any)
		S.updLoading = false
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		if code ~= 0 or not ok or type(decoded) ~= "table" or decoded.ok == false then
			local message = backendMessage(ok and decoded or nil, result, code)
			if message == "" then message = T("updates.error.action") end
			S.updError = message
			noctalia.log("settings: no pude leer update " .. section .. ": " .. message)
			publishUpdates("error", { message = message })
			return
		end
		S.updError = nil
		if section == "check" then
			S.updCheck = decoded
		elseif section == "status" then
			S.updStatus = decoded
			local channel = updates.channelOf(decoded)
			if channel ~= "" then S.updChannel = channel end
		elseif section == "doctor" then
			S.updDoctor = decoded
		elseif section == "channel" then
			if channelArg ~= nil then
				S.updChannelResult = decoded
				local applied = updates.channelOf(decoded)
				if applied ~= "" then S.updChannel = applied else S.updChannel = channelArg end
			else
				S.updChannel = updates.channelOf(decoded)
			end
		end
		publishUpdates("ready")
	end, STORE_TIMEOUT_MS)
end

-- ── Huecos de Noctalia (P1) ─────────────────────────────────────────────────
--
-- Lectura: `b3l0w settings noctalia export --json` trae el config efectivo
-- (backdrop, brightness.ignore_mmids, shell.*, bar.order) y
-- `b3l0w settings noctalia get theme.templates.user` trae el bloque de
-- plantillas (que `config-get` imprime como TOML: el modelo lo parsea).
-- Escritura: `b3l0w settings noctalia set <clave> <json>`; el backend escribe
-- el archivo de estado de Noctalia y despues hace `config-reload`.
--
-- Reglas: una clave por vez (nunca se reescribe el bloque completo), el
-- service es el unico que escribe, y las claves de G4 (flags de render)
-- exigen `confirm = true` en el pedido.

local NC_TIMEOUT_MS = 20000

local function publishNoctalia(status: string, extra: any?): ()
	local out: any = {
		status = status,
		values = S.ncValues,
		templates = S.ncTemplates,
		previous = S.ncPrevious,
		error = S.ncError,
		updatedAt = noctalia.nowMs(),
	}
	if type(extra) == "table" then
		for name, value in pairs(extra) do out[name] = value end
	end
	noctalia.state.set(NOCT_KEY, out)
end

loadNoctalia = function(): ()
	if S.ncLoading then return end
	if S.paused then return end
	if not noctalia.commandExists(BIN) then
		S.ncError = T("noctalia.error.backend")
		publishNoctalia("error", { message = S.ncError })
		return
	end
	S.ncLoading = true
	S.ncError = nil
	publishNoctalia("loading")
	noctalia.runAsync({ BIN, "settings", "noctalia", "export", "--json" }, function(result: any)
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		if code ~= 0 or not ok or type(decoded) ~= "table" or type(decoded.config) ~= "table" then
			S.ncLoading = false
			S.ncError = T("noctalia.error.read")
			noctalia.log("settings: no pude leer la config de Noctalia (exit " .. tostring(code) .. ")")
			publishNoctalia("error", { message = S.ncError })
			return
		end
		local values: any = {}
		for _, key in ipairs(noctaliaModel.fixedKeys()) do
			values[key] = noctaliaModel.exportValue(decoded.config, key)
		end
		-- Las plantillas de usuario no vienen completas en el export: se leen
		-- con `get`, que devuelve el bloque TOML.
		noctalia.runAsync({ BIN, "settings", "noctalia", "get", "theme.templates.user" }, function(tpl: any)
			S.ncLoading = false
			local tcode = tpl and tpl.exitCode or -1
			local tok, tdecoded = pcall(noctalia.json.decode, tpl and tpl.stdout or "")
			local templates: { any } = {}
			if tcode == 0 and tok and type(tdecoded) == "table" and tdecoded.value ~= nil then
				templates = noctaliaModel.parseTemplates(tdecoded.value)
			end
			S.ncValues = values
			S.ncTemplates = templates
			S.ncError = nil
			publishNoctalia("ready")
		end, NC_TIMEOUT_MS)
	end, NC_TIMEOUT_MS)
end

writeNoctalia = function(request: any): ()
	local key = tostring(request.key or "")
	if not noctaliaModel.isWritableKey(key) then
		-- Allowlist del modelo: el panel no puede escribir una clave que el
		-- plugin no expone.
		S.ncError = T("noctalia.error.key")
		publishNoctalia("ready", { message = S.ncError })
		return
	end
	-- G4 (flags de render): el service exige confirmacion explicita.
	if noctaliaModel.requiresConfirm(key) and request.confirm ~= true then
		S.ncError = T("noctalia.error.confirm")
		publishNoctalia("ready", { message = S.ncError })
		return
	end
	local kind = noctaliaModel.kindOf(key) or "string"
	local value = request.value
	if kind == "list" and type(value) == "string" then
		value = noctaliaModel.splitList(value)
	end
	local text = noctaliaModel.encodeValue(kind, value)
	if text == nil then
		S.ncError = T("noctalia.error.encode")
		publishNoctalia("ready", { message = S.ncError })
		return
	end
	-- El valor anterior se guarda antes de escribir: es el `deshacer`.
	local previous = S.ncPrevious
	local current = S.ncValues
	local oldValue = nil
	if type(current) == "table" then oldValue = current[key] end
	if type(previous) == "table" then previous[key] = oldValue end
	S.ncError = nil
	publishNoctalia("writing")
	noctalia.runAsync({ BIN, "settings", "noctalia", "set", key, text }, function(result: any)
		local code = result and result.exitCode or -1
		local ok, decoded = pcall(noctalia.json.decode, result and result.stdout or "")
		local message = ""
		if ok and type(decoded) == "table" and decoded.ok == false then
			message = tostring(decoded.error or "")
		end
		if code ~= 0 or message ~= "" then
			if message == "" then message = "exit " .. tostring(code) end
			S.ncError = message
			noctalia.log("settings: noctalia set " .. key .. " fallo: " .. message)
			publishNoctalia("ready", { message = message })
			return
		end
		S.ncError = nil
		-- Se relee el estado efectivo: la pantalla muestra el valor real.
		loadNoctalia()
	end, NC_TIMEOUT_MS)
end

-- Enlace al Settings nativo: el plugin NO reimplementa esas secciones.
openNative = function(request: any): ()
	local section = tostring(request.section or "")
	if not NATIVE_SECTIONS[section] then
		noctalia.log("settings: seccion nativa desconocida " .. section)
		return
	end
	if not noctalia.commandExists("noctalia") then
		S.ncError = T("noctalia.error.backend")
		publishNoctalia("ready", { message = S.ncError })
		return
	end
	noctalia.runAsync({ "noctalia", "msg", "settings-open", section }, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			noctalia.log("settings: settings-open " .. section .. " salio con " .. tostring(code))
		end
	end, OPEN_TIMEOUT_MS)
end

-- ── Red (P2) ───────────────────────────────────────────────────────────────
--
-- Wifi, bluetooth y firewall. El service es el UNICO que lanza estos
-- comandos: el panel publica el pedido y lee el estado.
--
-- Allowlist de binarios: nada fuera de esta tabla llega a un argv. Los
-- argumentos van SIEMPRE separados (nunca `sh -c`) y los timeouts son
-- cortos: 5 s para leer el estado y 15 s para conectar o escanear.
--
-- La CONTRASENA de una red con clave nunca va en argv ni en un log: el
-- service la escribe en un archivo 0600 de `pluginDataDir` y se la pasa a
-- `nmcli connection up ... passwd-file <archivo>` (la forma real que
-- soporta nmcli 1.58; ver `bugs.md`). El archivo se borra al terminar.
--
-- El FIREWALL se lee con `systemctl is-active ufw` (no pide root) y se
-- MODIFICA solo en una terminal: el panel nunca corre `ufw` ni `sudo`.

local NET_BINS = {
	nmcli = true,
	bluetoothctl = true,
	rfkill = true,
	systemctl = true,
	kitty = true,
}
local NET_STATUS_TIMEOUT_MS = 5000
local NET_ACTION_TIMEOUT_MS = 15000
-- Archivo de la contrasena: vive en el data dir del plugin (0600) y se
-- borra en cuanto `nmcli` termino.
local NET_PASS_FILE = "wifi-passwd"
-- El estado real del firewall: lo dice el archivo de configuracion de ufw
-- (`ENABLED=yes|no`), que el usuario puede leer sin root.
local UFW_CONF = "/etc/ufw/ufw.conf"

-- Lee `ENABLED=yes|no` de /etc/ufw/ufw.conf. `nil` si el archivo no se puede
-- leer o no trae la linea: en ese caso manda el estado de la unidad.
local function readUfwEnabled(): boolean?
	local okRead, text = pcall(noctalia.readFile, UFW_CONF)
	if not okRead or type(text) ~= "string" then return nil end
	return netModel.parseUfwConf(text)
end

-- Estado publicado de la pagina de Red.
local netData: any = {
	wifi = { list = {}, device = "", connected = "" },
	bluetooth = { devices = {}, info = {} },
	rfkill = { list = {}, blocked = nil },
	firewall = { state = "unknown", enabledAtBoot = nil },
}

local function publishNet(status: string, extra: any?): ()
	local out: any = {
		status = status,
		wifi = netData.wifi,
		bluetooth = netData.bluetooth,
		rfkill = netData.rfkill,
		firewall = netData.firewall,
		updatedAt = noctalia.nowMs(),
	}
	if type(extra) == "table" then
		for name, value in pairs(extra) do out[name] = value end
	end
	noctalia.state.set(keys.network, out)
end

-- Corre un comando de red: el binario tiene que estar en la allowlist y el
-- argv va separado (el host lo ejecuta sin shell).
local function netExec(argv: { string }, timeoutMs: number, onDone: (any) -> ()): ()
	if not NET_BINS[argv[1]] then
		noctalia.log("settings: binario de red fuera de la allowlist: " .. tostring(argv[1]))
		onDone(nil)
		return
	end
	noctalia.runAsync(argv, onDone, timeoutMs)
end

-- Ejecuta una lista de pasos en cadena y entrega el resultado de cada uno.
-- Cada paso es { argv = {...}, parse = function(stdout) -> any }.
local function netChain(steps: { any }, index: number, results: any, done: (any) -> ()): ()
	if index > #steps then
		done(results)
		return
	end
	local step = steps[index]
	netExec(step.argv, NET_STATUS_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		local stdout = tostring(result and result.stdout or "")
		local value = nil
		if code == 0 and step.parse ~= nil then
			local ok, parsed = pcall(step.parse, stdout)
			if ok then value = parsed end
		end
		results[step.key] = value
		netChain(steps, index + 1, results, done)
	end)
end

-- La lista de redes Wifi, el estado del bluetooth, el bloqueo por rfkill y el
-- estado del firewall. Todo sale de lecturas (`nmcli`, `bluetoothctl`,
-- `rfkill`, `systemctl is-active ufw`): ninguna de estas necesita root.
local NET_READS = {
	{
		key = "wifiList",
		argv = { "nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "device", "wifi", "list" },
		parse = netModel.parseWifiList,
	},
	{
		key = "wifiDevice",
		argv = { "nmcli", "-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device", "status" },
		parse = netModel.parseWifiDevice,
	},
	{
		key = "btDevices",
		argv = { "bluetoothctl", "devices" },
		parse = netModel.parseBtDevices,
	},
	{
		key = "rfkill",
		argv = { "rfkill", "list" },
		parse = netModel.parseRfkill,
	},
	{
		key = "firewall",
		argv = { "systemctl", "is-active", "ufw" },
		parse = netModel.parseUnitState,
	},
}

loadNetwork = function(): ()
	if S.paused then return end
	publishNet("loading")
	netChain(NET_READS, 1, {}, function(results: any)
		local wifi = results.wifiList
		local device = results.wifiDevice
		local bt = results.btDevices
		local rf = results.rfkill
		local fw = results.firewall
		if type(wifi) == "table" then netData.wifi.list = wifi end
		if type(device) == "table" then
			netData.wifi.device = tostring(device.device or "")
			netData.wifi.connected = tostring(device.connection or "")
		end
		if type(bt) == "table" then netData.bluetooth.devices = bt end
		if type(rf) == "table" then
			netData.rfkill.list = rf
			-- La fila del radio bloqueado (o nada): el panel muestra su id.
			netData.rfkill.blocked = netModel.rfkillBlocked(rf)
		end
		if type(fw) == "string" then
			local enabled = readUfwEnabled()
			netData.firewall.state = netModel.firewallStatus(fw, enabled)
			netData.firewall.enabledAtBoot = enabled
		end
		publishNet("ready")
	end)
end

-- Escaneo de wifi: `nmcli device wifi rescan` (no cambia la conexion) y
-- despues se relee la lista.
wifiScan = function(): ()
	if S.paused then return end
	publishNet("loading")
	netExec({ "nmcli", "device", "wifi", "rescan" }, NET_ACTION_TIMEOUT_MS, function(_result: any)
		loadNetwork()
	end)
end

-- Borra el archivo de la contrasena: existe para que un fallo no deje el
-- secreto en disco.
local function clearPassFile(): ()
	local path = noctalia.pluginDataDir() .. "/" .. NET_PASS_FILE
	noctalia.removeFile(path)
end

-- Conecta a una red.
--
-- Red ABIERTA (sin clave): `nmcli device wifi connect <ssid>`. El SSID va
-- como argumento y no hay ningun secreto de por medio.
--
-- Red CON CLAVE: el secreto va a un archivo 0600 del data dir del plugin y
-- se lo pasa `nmcli connection up <perfil> passwd-file <archivo>`. La
-- contrasena NO va en argv, NO se loguea y el archivo se borra al terminar
-- (tambien si el comando falla).
wifiConnect = function(request: any): ()
	local ssid = tostring(request.ssid or "")
	if not netModel.validSSID(ssid) then
		publishNet("ready", { error = T("network.error.ssid") })
		return
	end
	local password = request.password
	local hasPassword = type(password) == "string" and password ~= ""
	if hasPassword and (#password > 128 or string.find(password, "[\r\n]") ~= nil) then
		publishNet("ready", { error = T("network.error.password") })
		return
	end
	if S.paused then return end
	-- La seguridad sale de la lista ya leida: si la red pide clave y el
	-- usuario no la mando, se avisa (no se intenta una conexion a ciegas).
	local row = netModel.findNetwork(netData.wifi.list, ssid)
	local security = if type(row) == "table" then tostring(row.security or "") else ""
	if not hasPassword then
		if netModel.needsPassword(security) then
			publishNet("ready", { error = T("network.error.password") })
			return
		end
		publishNet("loading")
		netExec({ "nmcli", "device", "wifi", "connect", ssid }, NET_ACTION_TIMEOUT_MS, function(result: any)
			local code = result and result.exitCode or -1
			if code ~= 0 then
				publishNet("ready", { error = T("network.error.connect") })
				return
			end
			loadNetwork()
		end)
		return
	end
	-- Red con clave: el perfil puede no existir. Se busca uno con el mismo
	-- nombre (los que crea NetworkManager usan el SSID) y, si no hay, se crea
	-- SIN secreto (el SSID va como argumento).
	local path = noctalia.pluginDataDir() .. "/" .. NET_PASS_FILE
	local body = "802-11-wireless-security.psk:" .. password .. "\n"
	local ok = noctalia.writeFile(path, body)
	if ok ~= true then
		publishNet("ready", { error = T("network.error.write") })
		return
	end
	publishNet("loading")
	local function activate(profile: string): ()
		netExec({ "nmcli", "connection", "up", profile, "passwd-file", path }, NET_ACTION_TIMEOUT_MS, function(result: any)
			local code = result and result.exitCode or -1
			clearPassFile()
			if code ~= 0 then
				publishNet("ready", { error = T("network.error.connect") })
				return
			end
			loadNetwork()
		end)
	end
	netExec({ "nmcli", "-t", "-f", "NAME,TYPE", "connection", "show" }, NET_STATUS_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		local stdout = tostring(result and result.stdout or "")
		local found = false
		if code == 0 then
			for line in string.gmatch(stdout .. "\n", "([^\n]*)\n") do
				local name, kind = string.match(line, "^([^:]+):(%S+)$")
				if name == ssid and kind == "802-11-wireless" then found = true end
			end
		end
		if found then
			activate(ssid)
			return
		end
		-- No hay perfil: se crea uno con el SSID y el tipo de cifrado de la
		-- red (la clave va al archivo, nunca al argv).
		local device = netData.wifi.device
		local argv = { "nmcli", "connection", "add", "type", "wifi" }
		if netModel.validDevice(device) then
			table.insert(argv, "ifname")
			table.insert(argv, device)
		end
		table.insert(argv, "con-name")
		table.insert(argv, ssid)
		table.insert(argv, "ssid")
		table.insert(argv, ssid)
		local mgmt = netModel.keyMgmt(security)
		if mgmt ~= "none" and mgmt ~= "owe" then
			table.insert(argv, "wifi-sec.key-mgmt")
			table.insert(argv, mgmt)
		end
		netExec(argv, NET_STATUS_TIMEOUT_MS, function(_added: any)
			activate(ssid)
		end)
	end)
end

-- Desconecta de la red activa: `nmcli device disconnect <ifname>`.
wifiDisconnect = function(request: any): ()
	local device = tostring(request.device or netData.wifi.device or "")
	if not netModel.validDevice(device) then
		publishNet("ready", { error = T("network.error.device") })
		return
	end
	if S.paused then return end
	publishNet("loading")
	netExec({ "nmcli", "device", "disconnect", device }, NET_ACTION_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			publishNet("ready", { error = T("network.error.disconnect") })
			return
		end
		loadNetwork()
	end)
end

-- Escaneo de bluetooth: `bluetoothctl --timeout N scan on` y despues
-- `scan off`. El timeout del comando es corto: el service no se queda
-- esperando un escaneo largo.
btScan = function(): ()
	if S.paused then return end
	publishNet("loading")
	netExec({ "bluetoothctl", "--timeout", "8", "scan", "on" }, NET_ACTION_TIMEOUT_MS, function(_result: any)
		netExec({ "bluetoothctl", "scan", "off" }, NET_ACTION_TIMEOUT_MS, function(_done: any)
			loadNetwork()
		end)
	end)
end

-- Accion de bluetooth sobre un dispositivo: connect, disconnect, pair o
-- forget. La MAC se valida antes de armar el argv (nada de lo que llega del
-- panel entra crudo).
btDevice = function(action: string, request: any): ()
	if action ~= "connect" and action ~= "disconnect" and action ~= "pair" and action ~= "forget" then
		return
	end
	local address = tostring(request.address or "")
	if not netModel.validAddress(address) then
		publishNet("ready", { error = T("network.error.address") })
		return
	end
	if S.paused then return end
	publishNet("loading")
	local argv = { "bluetoothctl", "--timeout", "10", action, address }
	netExec(argv, NET_ACTION_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			publishNet("ready", { error = T("network.error.bt") })
			return
		end
		-- `bluetoothctl info <mac>` deja el estado real del dispositivo.
		netExec({ "bluetoothctl", "info", address }, NET_STATUS_TIMEOUT_MS, function(info: any)
			local icode = info and info.exitCode or -1
			if icode == 0 then
				netData.bluetooth.info = netModel.parseBtInfo(tostring(info.stdout or ""))
			end
			loadNetwork()
		end)
	end)
end

-- Estado del firewall. `ufw.service` es `oneshot`: queda `active` con
-- `SubState=exited`, asi que la unidad NO dice si las reglas estan cargadas.
-- `/etc/ufw/ufw.conf` (`ENABLED=yes|no`) si lo dice. Sin ese archivo se cae
-- al estado de la unidad.
firewallStatus = function(): ()
	if S.paused then return end
	local enabled = readUfwEnabled()
	netExec({ "systemctl", "is-active", "ufw" }, NET_STATUS_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		local stdout = tostring(result and result.stdout or "")
		if code == 0 or stdout ~= "" then
			netData.firewall.state = netModel.firewallStatus(netModel.parseUnitState(stdout), enabled)
		end
		netData.firewall.enabledAtBoot = enabled
		publishNet("ready")
	end)
end

-- Los cambios del firewall se ABREN en una terminal: el panel nunca corre
-- `ufw` ni `sudo`. El verbo esta en la allowlist y el comando se arma con
-- argv separado dentro de kitty.
firewallTerminal = function(request: any): ()
	local verb = tostring(request.verb or "")
	local known = false
	for _, item in ipairs(netModel.FIREWALL_VERBS) do
		if item.id == verb then known = true end
	end
	if not known then
		publishNet("ready", { error = T("network.error.verb") })
		return
	end
	if not noctalia.commandExists("kitty") then
		publishNet("ready", { error = T("network.error.terminal") })
		return
	end
	-- La elevacion corre DENTRO de la terminal del usuario, que tiene TTY:
	-- `sudo` (el usuario autoriza con su contrasena) es la via que funciona
	-- sin agente de autenticacion; `run0` (systemd/polkit) queda como
	-- respaldo para cuando hay agente. Medido: `run0 id -u` sin agente
	-- responde `Failed to start transient service unit: Access denied`.
	local elevator = "sudo"
	if not noctalia.commandExists("sudo") then elevator = "run0" end
	local argv = { "kitty", "--hold", "-e", elevator, "ufw", verb }
	noctalia.runAsync(argv, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			noctalia.log("settings: la terminal del firewall salio con " .. tostring(code))
		end
		-- Al cerrar la terminal el firewall puede haber cambiado: se relee.
		firewallStatus()
	end, TERMINAL_TIMEOUT_MS)
	publishNet("ready", { result = T("network.firewall.opened") })
end

-- ── Audio (P3) ──────────────────────────────────────────────────────────────
--
-- El service es el UNICO que llama a `wpctl`, `pactl`, `pw-dump` y
-- `easyeffects`. La allowlist es por binario y el argv va separado: no hay
-- `sh -c`, ni `sudo`, ni nada que pida root.
--
-- El VOLUMEN es el factor lineal de wpctl (1.00 = 100 %). Medido contra
-- `pactl`: `wpctl status` muestra `[vol: 1.20]` y `wpctl set-volume 59 1.20`
-- deja el sink real en 120 %.
--
-- EasyEffects: el CLI se CUELGA si el daemon esta apagado (medido: imprime
-- la lista y sigue esperando; con `timeout 6` sale con 124 y la salida ya
-- escrita). Por eso el service solo lo llama cuando la grafica de EasyEffects
-- esta presente en `wpctl status` (filtros `easyeffects_sink`), y el panel
-- ofrece "Abrir EasyEffects" cuando esta apagado.
--
-- La preferencia de codecs de WirePlumber es de SOLO LECTURA: el service
-- lista y lee los `.conf` del usuario y publica el valor con su ruta. El
-- panel nunca escribe esa config ni reinicia WirePlumber.

local AUDIO_BINS = {
	wpctl = true,
	pactl = true,
	["pw-dump"] = true,
	easyeffects = true,
}
local AUDIO_READ_TIMEOUT_MS = 5000
local AUDIO_ACTION_TIMEOUT_MS = 15000

-- Estado publicado de la pagina de Audio.
local audioData: any = {
	devices = { sinks = {}, sources = {}, cards = {} },
	codecs = {
		sinks = {},
		sources = {},
		bluetooth = nil,
		wireplumber = { found = false, value = "", file = "", path = "" },
	},
	ee = {
		active = false,
		presets = { output = {}, input = {} },
		loaded = { input = "", output = "" },
		bypass = "unknown",
	},
}

local function publishAudio(status: string, extra: any?): ()
	local out: any = {
		status = status,
		devices = audioData.devices,
		codecs = audioData.codecs,
		ee = audioData.ee,
		updatedAt = noctalia.nowMs(),
	}
	if type(extra) == "table" then
		for name, value in pairs(extra) do out[name] = value end
	end
	noctalia.state.set(keys.audio, out)
end

-- Corre un comando de audio: el binario tiene que estar en la allowlist y el
-- argv va separado (el host lo ejecuta sin shell).
local function audioExec(argv: { string }, timeoutMs: number, onDone: (any) -> ()): ()
	if not AUDIO_BINS[argv[1]] then
		noctalia.log("settings: binario de audio fuera de la allowlist: " .. tostring(argv[1]))
		onDone(nil)
		return
	end
	noctalia.runAsync(argv, onDone, timeoutMs)
end

-- Corre una lista de pasos de lectura y entrega el resultado de cada uno.
-- Cada paso es { key, argv, parse, when? }: `when` se evalua con los
-- resultados que ya hay, asi una lectura condicional (el `pw-dump` de
-- bluetooth) no se lanza si no hace falta.
local function audioChain(steps: { any }, index: number, results: any, done: (any) -> ()): ()
	if index > #steps then
		done(results)
		return
	end
	local step = steps[index]
	if step.when ~= nil and step.when(results) ~= true then
		audioChain(steps, index + 1, results, done)
		return
	end
	audioExec(step.argv, AUDIO_READ_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		local stdout = tostring(result and result.stdout or "")
		local value = nil
		if code == 0 and step.parse ~= nil then
			local ok, parsed = pcall(step.parse, stdout)
			if ok then value = parsed end
		end
		results[step.key] = value
		-- El texto crudo se guarda: hay pasos que lo necesitan (la presencia
		-- de la grafica de EasyEffects en `wpctl status`).
		results[step.key .. "Raw"] = stdout
		audioChain(steps, index + 1, results, done)
	end)
end

-- Las lecturas de audio. Todas de solo lectura y sin root.
local AUDIO_STEPS = {
	{
		key = "status",
		argv = { "wpctl", "status" },
		parse = audioModel.parseStatus,
	},
	{
		key = "listSinks",
		argv = { "wpctl", "list", "audio", "sinks" },
		parse = audioModel.parseWpctlList,
	},
	{
		key = "listSources",
		argv = { "wpctl", "list", "audio", "sources" },
		parse = audioModel.parseWpctlList,
	},
	{
		key = "pactlSinks",
		argv = { "pactl", "list", "sinks", "short" },
		parse = audioModel.parsePactlShort,
	},
	{
		key = "pactlSources",
		argv = { "pactl", "list", "sources", "short" },
		parse = audioModel.parsePactlShort,
	},
}

-- Las lecturas de EasyEffects: SOLO con el daemon vivo (si no, el CLI
-- cuelga y el callback nunca llega).
local AUDIO_EE_STEPS = {
	{
		key = "presets",
		argv = { "easyeffects", "-p" },
		parse = audioModel.parsePresets,
	},
	{
		key = "loaded",
		argv = { "easyeffects", "-s" },
		parse = audioModel.parseLastPresets,
	},
	{
		key = "bypass",
		argv = { "easyeffects", "-b", "3" },
		parse = audioModel.parseBypass,
	},
}

-- La preferencia de codecs de WirePlumber (SOLO LECTURA).
local function readWireplumberCodecs(): any
	local out: any = { found = false, value = "", file = "", path = "" }
	local ok, home = pcall(noctalia.getenv, "HOME")
	if not ok or type(home) ~= "string" or home == "" then return out end
	local dir = home .. "/.config/wireplumber/wireplumber.conf.d"
	out.path = dir
	local okList, entries = pcall(noctalia.listDir, dir)
	if not okList or type(entries) ~= "table" then return out end
	local files: { string } = {}
	for _, entry in ipairs(entries) do
		local name = tostring(entry)
		-- `listDir` puede devolver la ruta completa: el nombre es la ultima
		-- parte.
		name = string.match(name, "([^/]+)$") or name
		if string.match(name, "%.conf$") ~= nil then table.insert(files, name) end
	end
	table.sort(files)
	local contents: { any } = {}
	for _, name in ipairs(files) do
		local okRead, text = pcall(noctalia.readFile, dir .. "/" .. name)
		if okRead and type(text) == "string" then
			table.insert(contents, { name = name, text = text })
		end
	end
	local pref = audioModel.parseCodecPreference(contents)
	out.found = pref.found
	out.value = pref.value
	out.file = pref.file
	return out
end

-- El estado completo de la pagina: dispositivos, codecs y EasyEffects.
loadAudio = function(): ()
	if S.paused then return end
	publishAudio("loading")
	audioChain(AUDIO_STEPS, 1, {}, function(results: any)
		local status = results.status
		local built = audioModel.buildDevices(
			status,
			results.listSinks,
			results.listSources,
			results.pactlSinks,
			results.pactlSources
		)
		audioData.devices = built.devices
		audioData.codecs.sinks = built.codecs.sinks
		audioData.codecs.sources = built.codecs.sources
		audioData.codecs.wireplumber = readWireplumberCodecs()
		-- EasyEffects esta vivo si su grafica aparece en `wpctl status`.
		audioData.ee.active = audioModel.hasEasyEffects(results.statusRaw)
		-- El codec de bluetooth solo se pide si hay un nodo bluez (el
		-- `pw-dump` pesa 200 KB: no se lanza sin motivo).
		local wantsBluetooth = audioModel.hasBluetoothNode(built.devices.sinks)
			or audioModel.hasBluetoothNode(built.devices.sources)
		local function finish(): ()
			if audioData.ee.active then
				audioChain(AUDIO_EE_STEPS, 1, {}, function(eeResults: any)
					local presets = eeResults.presets
					if type(presets) == "table" then audioData.ee.presets = presets end
					local loaded = eeResults.loaded
					if type(loaded) == "table" then audioData.ee.loaded = loaded end
					local bypass = eeResults.bypass
					if type(bypass) == "string" then audioData.ee.bypass = bypass end
					publishAudio("ready")
				end)
				return
			end
			publishAudio("ready")
		end
		if not wantsBluetooth then
			finish()
			return
		end
		audioExec({ "pw-dump" }, AUDIO_READ_TIMEOUT_MS, function(result: any)
			local code = result and result.exitCode or -1
			if code == 0 then
				local codec = audioModel.parseBluezCodec(tostring(result and result.stdout or ""))
				if codec ~= nil then audioData.codecs.bluetooth = codec end
			end
			finish()
		end)
	end)
end

-- El volumen, el mute y el default de un dispositivo. El id y el valor se
-- validan ANTES de armar el argv: lo que llega del panel nunca se interpola
-- en una linea de comando.
audioSet = function(request: any): ()
	if S.paused then return end
	local id = request.id
	if not audioModel.validDeviceId(id) then
		publishAudio("ready", { error = T("audio.error.device") })
		return
	end
	local op = tostring(request.op or "")
	local argv: { string } = { "wpctl" }
	if op == "volume" then
		local value = tonumber(request.value)
		if not audioModel.validVolume(value) then
			publishAudio("ready", { error = T("audio.error.volume") })
			return
		end
		argv = { "wpctl", "set-volume", tostring(id), string.format("%.2f", value) }
	elseif op == "mute" then
		local muted = request.value == true
		argv = { "wpctl", "set-mute", tostring(id), if muted then "1" else "0" }
	elseif op == "default" then
		argv = { "wpctl", "set-default", tostring(id) }
	else
		publishAudio("ready", { error = T("audio.error.op") })
		return
	end
	audioExec(argv, AUDIO_ACTION_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			noctalia.log("settings: el cambio de audio salio con " .. tostring(code))
			publishAudio("ready", { error = T("audio.error.apply") })
			return
		end
		publishAudio("ready", { result = T("audio.applied") })
		loadAudio()
	end)
end

-- El argv para cargar un preset de EasyEffects. La forma medida es solo el
-- nombre: `easyeffects -l BAD` (con el daemon vivo, rc 0). La forma
-- `nombre:output` NO existe (medido: "Specified preset does not exist."), asi
-- que el tipo va por separado y el service lo registra.
local function eePresetArgv(kind: string, name: string): { string }
	return { "easyeffects", "-l", name }
end

-- Cargar un preset de EasyEffects. Con el daemon apagado el CLI cuelga: la
-- accion se rechaza antes de llegar ahi.
eePreset = function(request: any): ()
	if S.paused then return end
	local kind = tostring(request.kind or "output")
	local name = tostring(request.name or "")
	if not audioModel.validPresetKind(kind) or not audioModel.validPresetName(name) then
		publishAudio("ready", { error = T("audio.error.preset") })
		return
	end
	if audioData.ee.active ~= true then
		publishAudio("ready", { error = T("audio.error.inactive") })
		return
	end
	audioExec(eePresetArgv(kind, name), AUDIO_ACTION_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			noctalia.log("settings: easyeffects -l salio con " .. tostring(code))
			publishAudio("ready", { error = T("audio.error.preset") })
			return
		end
		publishAudio("ready", { result = T("audio.ee.applied") })
		loadAudio()
	end)
end

-- El bypass global de EasyEffects. Con el daemon apagado el CLI cuelga: la
-- accion se rechaza antes.
eeBypass = function(request: any): ()
	if S.paused then return end
	local state = request.state
	if not audioModel.validBypass(state) then
		publishAudio("ready", { error = T("audio.error.bypass") })
		return
	end
	if audioData.ee.active ~= true then
		publishAudio("ready", { error = T("audio.error.inactive") })
		return
	end
	local argv: { string }
	if state == "toggle" then
		argv = { "easyeffects", "--bypass-toggle" }
	else
		argv = { "easyeffects", "-b", tostring(state) }
	end
	audioExec(argv, AUDIO_ACTION_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			noctalia.log("settings: easyeffects bypass salio con " .. tostring(code))
			publishAudio("ready", { error = T("audio.error.bypass") })
			return
		end
		publishAudio("ready", { result = T("audio.ee.applied") })
		loadAudio()
	end)
end

-- Refresca solo la parte de EasyEffects (la pagina ya esta abierta).
eeRefresh = function(): ()
	if S.paused then return end
	if audioData.ee.active ~= true then
		publishAudio("ready", { error = T("audio.error.inactive") })
		return
	end
	audioChain(AUDIO_EE_STEPS, 1, {}, function(eeResults: any)
		local presets = eeResults.presets
		if type(presets) == "table" then audioData.ee.presets = presets end
		local loaded = eeResults.loaded
		if type(loaded) == "table" then audioData.ee.loaded = loaded end
		local bypass = eeResults.bypass
		if type(bypass) == "string" then audioData.ee.bypass = bypass end
		publishAudio("ready")
	end)
end

-- ── Tailscale y Sunshine (P7) ──────────────────────────────────────────────
--
-- El service es el UNICO que lanza `tailscale`, `sunshine`, `systemctl
-- --user`, `kitty` y `xdg-open`. Allowlist por binario, argv separado y sin
-- `sh -c`; timeouts de 5 s para leer y 15 s para up/down/start/stop.
--
-- Tailscale: `tailscale status --json` funciona como usuario (medido:
-- 1.106.5, BackendState Running). `tailscale up/down` escriben en la API
-- local, que exige root u `OperatorUser` (medido: `tailscale debug prefs`
-- no trae `OperatorUser` y el socket es root:root). Si el comando falla con
-- un error de permisos, se publica `rootRequired = true` y la pagina ofrece
-- "Abrir en terminal" (`kitty -e tailscale up|down`); nunca `sudo`.
--
-- Sunshine: el estado sale de `systemctl --user is-active sunshine` y la
-- version de `sunshine --version` (la salida mezcla logs; el modelo parsea
-- la linea `Sunshine version:`). La config (`sunshine.conf`) y las apps
-- (`apps.json`) se LEEN de `~/.config/sunshine/` en solo lectura. Las
-- credenciales de Sunshine NO se abren ni se publican nunca. Iniciar y
-- detener usan la unidad de USUARIO (`systemctl --user start|stop sunshine`),
-- que no pide root; si el argv no es exactamente ese, no se ejecuta.

local TS_BINS = {
	tailscale = true,
	kitty = true,
}
local SUN_BINS = {
	sunshine = true,
	systemctl = true,
	kitty = true,
	["xdg-open"] = true,
}
local P7_READ_TIMEOUT_MS = 5000
local P7_ACTION_TIMEOUT_MS = 15000
local P7_NETCHECK_TIMEOUT_MS = 10000
local P7_PING_TIMEOUT_MS = 5000
local SUNSHINE_URL = "https://localhost:47990"

-- Allowlist de `systemctl`: solo `--user` con verbo fijo y unidad fija. No
-- llega ningun argumento del panel a este argv: se arma en el service.
local function validSystemctlUser(argv: any): boolean
	if type(argv) ~= "table" then return false end
	if #argv ~= 4 then return false end
	if argv[1] ~= "systemctl" or argv[2] ~= "--user" then return false end
	local verb, unit = argv[3], argv[4]
	if verb ~= "is-active" and verb ~= "start" and verb ~= "stop" and verb ~= "restart" then return false end
	if unit ~= "sunshine" and unit ~= "tailscaled" then return false end
	if verb == "restart" and unit ~= "sunshine" then return false end
	return true
end

-- Subcomandos de `tailscale` permitidos (P8d-1). Quedan afuera `logout`,
-- `login`, `switch`, `update`, `debug`, y `serve reset`/`funnel reset`.
local TS_SUBCOMMANDS = {
	status = true, version = true, get = true, ip = true, netcheck = true,
	whoami = true, ["exit-node"] = true, ping = true, serve = true, funnel = true,
	set = true, up = true, down = true,
}
local TS_SET_FLAGS = {
	["accept-dns"] = true, ["accept-routes"] = true,
	["advertise-exit-node"] = true, ["ssh"] = true, ["shields-up"] = true,
	["auto-update"] = true, ["update-check"] = true,
	["exit-node-allow-lan-access"] = true,
	["exit-node"] = true, ["hostname"] = true,
	-- P8d-4: avanzadas (validacion estricta de valor en el modelo).
	["advertise-routes"] = true, ["netfilter-mode"] = true,
	["snat-subnet-routes"] = true, ["stateful-filtering"] = true,
}

local function validTailscaleArgv(argv: any): boolean
	if type(argv) ~= "table" or argv[1] ~= "tailscale" then return false end
	local sub = argv[2]
	if type(sub) ~= "string" or TS_SUBCOMMANDS[sub] ~= true then return false end
	local n = #argv
	if sub == "up" or sub == "down" or sub == "version" or sub == "get" or sub == "ip" or sub == "whoami" then
		return n == 2
	end
	if sub == "status" then
		return n == 2 or (n == 3 and argv[3] == "--json")
	end
	if sub == "netcheck" then
		return n == 2 or (n == 4 and argv[3] == "--format" and argv[4] == "json")
	end
	if sub == "exit-node" then
		return n == 3 and argv[3] == "list"
	end
	if sub == "serve" or sub == "funnel" then
		if n == 3 and argv[3] == "status" then return true end
		if sub == "serve" and n == 4 and argv[3] == "status" and argv[4] == "--json" then return true end
		-- P8d-3: agregar/apagar SOLO puertos loopback HTTP con patron exacto.
		-- Rechaza reset, archivos/dirs, unix:, --webclient y flags extra.
		if n == 4 then
			local portText = type(argv[3]) == "string" and string.match(argv[3], "^%-%-https=(%d+)$") or nil
			if portText == nil or argv[4] ~= "off" then return false end
			local off = tailscaleModel.serveOffArgs(sub, portText)
			return off ~= nil
		end
		if n == 5 then
			if argv[3] ~= "--bg" then return false end
			local portText = type(argv[4]) == "string" and string.match(argv[4], "^%-%-https=(%d+)$") or nil
			if portText == nil then return false end
			local target = argv[5]
			if type(target) ~= "string" then return false end
			local add = tailscaleModel.serveArgs(sub, portText, target)
			return add ~= nil
		end
		return false
	end
	if sub == "ping" then
		if n ~= 7 then return false end
				if argv[3] ~= "--c" or argv[4] ~= "1" or argv[5] ~= "--timeout" or argv[6] ~= "2s" then return false end
				local target = tostring(argv[7] or "")
				if target == "" then return false end
				if string.find(target, "\\n", 1, true) ~= nil or string.find(target, "\\r", 1, true) ~= nil then return false end
				return string.match(target, "^[%w%._%-:]+$") ~= nil
	end
	if sub == "set" then
		if n ~= 3 then return false end
		local arg = tostring(argv[3] or "")
		local flag, value = string.match(arg, "^%-%-([%w%-]+)=(.*)$")
		if flag == nil or TS_SET_FLAGS[flag] ~= true then return false end
		if string.find(arg, "\n", 1, true) ~= nil or string.find(arg, "\r", 1, true) ~= nil then return false end
		if tailscaleModel.prefArgAdvanced(flag, value) ~= nil then
			return tailscaleModel.prefArgAdvanced(flag, value) == arg
		end
		local canonical = tailscaleModel.setArg(flag, value)
		return canonical ~= nil and canonical == arg
	end
	return false
end

-- Un binario de la allowlist P7 y, si es systemctl/tailscale, argv fijo validado.
local function p7Allowed(bins: any, argv: any): boolean
	if type(argv) ~= "table" then return false end
	local bin = argv[1]
	if bins == TS_BINS and bin == "tailscale" then
		return validTailscaleArgv(argv)
	end
	if bins == SUN_BINS and bin == "systemctl" then
		return validSystemctlUser(argv)
	end
	return bins[bin] == true
end

local function p7Exec(bins: any, label: string, argv: { string }, timeoutMs: number, onDone: (any) -> ()): ()
	if not p7Allowed(bins, argv) then
		noctalia.log("settings: argv de " .. label .. " fuera de la allowlist: " .. tostring(argv[1]))
		onDone(nil)
		return
	end
	noctalia.runAsync(argv, onDone, timeoutMs)
end

-- ── Tailscale ──────────────────────────────────────────────────────────────

local tsData: any = {
	backendState = "NoState",
	version = "",
	ips = {},
	self = {},
	peers = {},
	health = {},
	onlineCount = 0,
	prefs = {},
	selfExpiry = nil,
	netcheck = nil,
	ping = nil,
	serve = nil,
}

local function publishTailscale(status: string, extra: any?): ()
	local out: any = {
		status = status,
		data = tsData,
		rootRequired = S.tsRoot == true,
		updatedAt = noctalia.nowMs(),
	}
	if type(extra) == "table" then
		for name, value in pairs(extra) do out[name] = value end
	end
	noctalia.state.set(keys.tailscale, out)
end

local TS_LOAD_TIMEOUT_MS = P7_READ_TIMEOUT_MS

loadTailscale = function(): ()
	if S.paused then return end
	publishTailscale("loading")
	if not noctalia.commandExists("tailscale") then
		publishTailscale("error", { message = T("tailscale.error.missing") })
		return
	end
	p7Exec(TS_BINS, "tailscale", { "tailscale", "status", "--json" }, P7_READ_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		local stdout = tostring(result and result.stdout or "")
		local parsed = nil
		if result ~= nil and stdout ~= "" then
			local okDecode, decoded = pcall(noctalia.json.decode, stdout)
			if okDecode and type(decoded) == "table" then
				parsed = tailscaleModel.parseStatus(decoded)
			end
		end
		if parsed == nil then
			publishTailscale("error", {
				message = if code == 0 then T("tailscale.error.read") else T("tailscale.error.read"),
			})
			return
		end
		local keptPrefs = tsData.prefs
		local keptNetcheck = tsData.netcheck
		local keptPing = tsData.ping
		local keptServe = tsData.serve
		tsData = parsed
		tsData.prefs = keptPrefs
		tsData.netcheck = keptNetcheck
		tsData.ping = keptPing
		tsData.serve = keptServe
		publishTailscale("ready")
	end)
end

loadTailscalePrefs = function(): ()
	if S.paused then return end
	if not noctalia.commandExists("tailscale") then
		publishTailscale("error", { message = T("tailscale.error.missing") })
		return
	end
	p7Exec(TS_BINS, "tailscale", { "tailscale", "get" }, P7_READ_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		local stdout = tostring(result and result.stdout or "")
		local prefs = tailscaleModel.parsePrefs(stdout)
		if (code ~= 0 and stdout == "") or next(prefs) == nil then
			publishTailscale("ready", { error = T("tailscale.error.prefs") })
			return
		end
		tsData.prefs = prefs
		publishTailscale("ready")
	end)
end

-- `up`/`down`: directo si el usuario puede; si pide root o si se pide
-- `terminal = true`, abre `kitty -e tailscale <verbo>` (argv separado, sin
-- sudo). El verbo es fijo por accion (`tailscale-up` / `tailscale-down`).
local function tailscaleAction(verb: string, request: any): ()
	if not tailscaleModel.validVerb(verb) then return end
	if type(request) == "table" and request.terminal == true then
		if not noctalia.commandExists("kitty") then
			publishTailscale("ready", { error = T("tailscale.error.terminal") })
			return
		end
		p7Exec(TS_BINS, "tailscale", { "kitty", "--hold", "-e", "tailscale", verb }, TERMINAL_TIMEOUT_MS, function(result: any)
			local code = result and result.exitCode or -1
			if code ~= 0 then
				noctalia.log("settings: la terminal de tailscale salio con " .. tostring(code))
			end
			-- Al cerrar la terminal el estado puede haber cambiado: se relee.
			loadTailscale()
		end)
		publishTailscale("ready", { result = T("tailscale.opened") })
		return
	end
	if S.paused then return end
	publishTailscale("loading")
	p7Exec(TS_BINS, "tailscale", { "tailscale", verb }, P7_ACTION_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		local stdout = tostring(result and result.stdout or "")
		local stderr = tostring(result and result.stderr or "")
		if code ~= 0 then
			if tailscaleModel.rootRequired(code, stdout, stderr) then
				S.tsRoot = true
				publishTailscale("ready", { error = T("tailscale.error.root") })
				return
			end
			publishTailscale("ready", { error = T("tailscale.error.action") })
			return
		end
		S.tsRoot = false
		loadTailscale()
	end)
end

tailscaleUp = function(request: any): () tailscaleAction("up", request) end
tailscaleDown = function(request: any): () tailscaleAction("down", request) end

-- `tailscale set --<flag>=<valor>`: una bandera por llamada, validada con el
-- modelo puro (whitelist de claves y de valores). Si pide root no insiste:
-- publica `rootRequired` y la pagina muestra la tarjeta de desbloqueo.
tailscaleSet = function(request: any): ()
	if type(request) ~= "table" then return end
	local arg = tailscaleModel.setArg(request.key, request.value)
	if arg == nil then
		publishTailscale("ready", { error = T("tailscale.error.pref") })
		return
	end
	if S.paused then return end
	publishTailscale("loading")
	p7Exec(TS_BINS, "tailscale", { "tailscale", "set", arg }, P7_ACTION_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		local stdout = tostring(result and result.stdout or "")
		local stderr = tostring(result and result.stderr or "")
		if code ~= 0 then
			if tailscaleModel.rootRequired(code, stdout, stderr) then
				S.tsRoot = true
				publishTailscale("ready", { error = T("tailscale.error.root") })
				return
			end
			publishTailscale("ready", { error = T("tailscale.error.action") })
			return
		end
		S.tsRoot = false
		p7Exec(TS_BINS, "tailscale", { "tailscale", "get" }, P7_READ_TIMEOUT_MS, function(prefResult: any)
			local prefText = tostring(prefResult and prefResult.stdout or "")
			local prefs = tailscaleModel.parsePrefs(prefText)
			if next(prefs) ~= nil then tsData.prefs = prefs end
			loadTailscale()
		end)
	end)
end

-- `tailscale netcheck --format json` (10 s) y la salida humana para el nombre
-- del DERP mas cercano (el JSON no lo trae: medido, trae PreferredDERP).
tailscaleNetcheck = function(): ()
	if S.paused then return end
	publishTailscale("loading")
	local function finish(decoded: any, human: string): ()
		local parsed = tailscaleModel.parseNetcheck(decoded, human)
		if parsed == nil then
			publishTailscale("ready", { error = T("tailscale.error.netcheck") })
			return
		end
		tsData.netcheck = parsed
		publishTailscale("ready")
	end
	p7Exec(TS_BINS, "tailscale", { "tailscale", "netcheck", "--format", "json" }, P7_NETCHECK_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		local stdout = tostring(result and result.stdout or "")
		local decoded = nil
		if code == 0 and stdout ~= "" then
			local okDecode, value = pcall(noctalia.json.decode, stdout)
			if okDecode and type(value) == "table" then decoded = value end
		end
		p7Exec(TS_BINS, "tailscale", { "tailscale", "netcheck" }, P7_NETCHECK_TIMEOUT_MS, function(humanResult: any)
			finish(decoded, tostring(humanResult and humanResult.stdout or ""))
		end)
	end)
end

-- `tailscale ping --c 1 --timeout 2s <target>` (5 s). El target se valida
-- contra la lista de peers o contra 100.x.y.z.
tailscalePing = function(request: any): ()
	if type(request) ~= "table" then return end
	local target = tostring(request.target or "")
	if not tailscaleModel.validTarget(target, tsData.peers) then
		publishTailscale("ready", { error = T("tailscale.error.target") })
		return
	end
	if S.paused then return end
	publishTailscale("loading")
	p7Exec(TS_BINS, "tailscale", { "tailscale", "ping", "--c", "1", "--timeout", "2s", target }, P7_PING_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		local stdout = tostring(result and result.stdout or "")
		local stderr = tostring(result and result.stderr or "")
		local text = tailscaleModel.pingResult(stdout)
		if text == "" then text = tailscaleModel.pingResult(stderr) end
		tsData.ping = { target = target, ok = code == 0, text = text }
		if code ~= 0 then
			publishTailscale("ready", { error = T("tailscale.error.ping") })
			return
		end
		publishTailscale("ready")
	end)
end

-- Desbloqueo de `operator`: el panel NO ejecuta sudo. Abre kitty y adentro
-- corre `{ sudo|run0 } tailscale set --operator=<usuario>` (mismo patron que
-- `firewallTerminal` de P2); al cerrar la terminal se releen prefs y estado.
tailscaleOperatorTerminal = function(): ()
	local okUser, rawUser = pcall(noctalia.getenv, "USER")
	local user = if okUser and type(rawUser) == "string" then rawUser else ""
	if user == "" or string.match(user, "^[A-Za-z_][A-Za-z0-9_.-]*$") == nil then
		publishTailscale("ready", { error = T("tailscale.error.action") })
		return
	end
	if not noctalia.commandExists("kitty") then
		publishTailscale("ready", { error = T("tailscale.error.terminal") })
		return
	end
	local elevator = "sudo"
	if not noctalia.commandExists("sudo") then elevator = "run0" end
	local argv = { "kitty", "--hold", "-e", elevator, "tailscale", "set", "--operator=" .. user }
	p7Exec(TS_BINS, "tailscale", argv, TERMINAL_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			noctalia.log("settings: la terminal de operator de tailscale salio con " .. tostring(code))
		end
		loadTailscalePrefs()
		loadTailscale()
	end)
	publishTailscale("ready", { result = T("tailscale.opened") })
end

-- `tailscale serve status --json` + `tailscale funnel status` (solo lectura,
-- 5 s cada uno). Publica `serve` en el estado de Tailscale.
tailscaleServeStatus = function(): ()
	if S.paused then return end
	if not noctalia.commandExists("tailscale") then
		publishTailscale("error", { message = T("tailscale.error.missing") })
		return
	end
	publishTailscale("loading")
	p7Exec(TS_BINS, "tailscale", { "tailscale", "serve", "status", "--json" }, TS_LOAD_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		local stdout = tostring(result and result.stdout or "")
		local decoded = nil
		if stdout ~= "" then
			local okDecode, value = pcall(noctalia.json.decode, stdout)
			if okDecode and type(value) == "table" then decoded = value end
		end
		p7Exec(TS_BINS, "tailscale", { "tailscale", "funnel", "status" }, TS_LOAD_TIMEOUT_MS, function(funnelResult: any)
			local funnelCode = funnelResult and funnelResult.exitCode or -1
			local funnelText = tostring(funnelResult and funnelResult.stdout or "")
			if decoded == nil and (code ~= 0 or funnelCode ~= 0) then
				publishTailscale("ready", { error = T("tailscale.error.serve") })
				return
			end
			tsData.serve = tailscaleModel.parseServe(decoded or {}, funnelText)
			publishTailscale("ready")
		end)
	end)
end

-- Usuario actual (para el gate de operator) y si las prefs cargadas lo
-- habilitan. Sin prefs cargadas o con `operator` vacio/ajeno: no hay permiso.
local function tsOperatorAllowed(): boolean
	local okUser, rawUser = pcall(noctalia.getenv, "USER")
	local user = if okUser and type(rawUser) == "string" then rawUser else ""
	if user == "" then return false end
	return tailscaleModel.isOperator(tsData.prefs, user)
end

-- P8d-3: agregar un puerto loopback a Serve o Funnel
-- (`tailscale serve|funnel --bg --https=<puerto> http://127.0.0.1:<local>`).
-- Gate: operator obligatorio (sin el no se ejecuta nada), destino loopback
-- validado por el modelo y `confirm=true` obligatorio para Funnel (expone a
-- Internet). Tras exito se relee serve/funnel status.
tsMutations.serveSet = function(request: any): ()
	if type(request) ~= "table" then return end
	local kind = request.kind
	local okPort, port = tailscaleModel.validPort(request.port)
	if not tailscaleModel.validServeKind(kind) or not okPort or port == nil then
		publishTailscale("ready", { error = T("tailscale.error.serveArgs") })
		return
	end
	local target = request.target
	if type(target) ~= "string" or not tailscaleModel.validServeTarget(target) then
		publishTailscale("ready", { error = T("tailscale.error.serveArgs") })
		return
	end
	local args = tailscaleModel.serveArgs(kind, port, target)
	if args == nil then
		publishTailscale("ready", { error = T("tailscale.error.serveArgs") })
		return
	end
	if not tsOperatorAllowed() then
		publishTailscale("ready", { error = T("tailscale.error.operator") })
		return
	end
	if kind == "funnel" and request.confirm ~= true then
		publishTailscale("ready", { error = T("tailscale.error.confirm") })
		return
	end
	if S.paused then return end
	publishTailscale("loading")
	local argv: { string } = { "tailscale" }
	for _, arg in ipairs(args) do table.insert(argv, arg) end
	p7Exec(TS_BINS, "tailscale", argv, P7_ACTION_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		local stdout = tostring(result and result.stdout or "")
		local stderr = tostring(result and result.stderr or "")
		if code ~= 0 then
			if tailscaleModel.rootRequired(code, stdout, stderr) then
				S.tsRoot = true
				publishTailscale("ready", { error = T("tailscale.error.root") })
				return
			end
			publishTailscale("ready", { error = T("tailscale.error.serveAction") })
			return
		end
		S.tsRoot = false
		tailscaleServeStatus()
	end)
end

-- Apagar un puerto puntual (`serve|funnel --https=<p> off`) sin tocar el
-- resto. Gate de operator; nunca `reset`. Relee el estado al terminar.
tsMutations.serveOff = function(request: any): ()
	if type(request) ~= "table" then return end
	local kind = request.kind
	local okPort, port = tailscaleModel.validPort(request.port)
	if not tailscaleModel.validServeKind(kind) or not okPort or port == nil then
		publishTailscale("ready", { error = T("tailscale.error.serveArgs") })
		return
	end
	local args = tailscaleModel.serveOffArgs(kind, port)
	if args == nil then
		publishTailscale("ready", { error = T("tailscale.error.serveArgs") })
		return
	end
	if not tsOperatorAllowed() then
		publishTailscale("ready", { error = T("tailscale.error.operator") })
		return
	end
	if S.paused then return end
	publishTailscale("loading")
	local argv: { string } = { "tailscale" }
	for _, arg in ipairs(args) do table.insert(argv, arg) end
	p7Exec(TS_BINS, "tailscale", argv, P7_ACTION_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		local stdout = tostring(result and result.stdout or "")
		local stderr = tostring(result and result.stderr or "")
		if code ~= 0 then
			if tailscaleModel.rootRequired(code, stdout, stderr) then
				S.tsRoot = true
				publishTailscale("ready", { error = T("tailscale.error.root") })
				return
			end
			publishTailscale("ready", { error = T("tailscale.error.serveAction") })
			return
		end
		S.tsRoot = false
		tailscaleServeStatus()
	end)
end

-- P8d-4: preferencias avanzadas (`advertise-routes`, `netfilter-mode`,
-- `snat-subnet-routes`, `stateful-filtering`). Gate de operator; reusa el
-- mismo releer (get + status) que tailscale-set.
tsMutations.setAdv = function(request: any): ()
	if type(request) ~= "table" then return end
	local arg = tailscaleModel.prefArgAdvanced(request.key, request.value)
	if arg == nil then
		publishTailscale("ready", { error = T("tailscale.error.pref") })
		return
	end
	if not tsOperatorAllowed() then
		publishTailscale("ready", { error = T("tailscale.error.operator") })
		return
	end
	if S.paused then return end
	publishTailscale("loading")
	p7Exec(TS_BINS, "tailscale", { "tailscale", "set", arg }, P7_ACTION_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		local stdout = tostring(result and result.stdout or "")
		local stderr = tostring(result and result.stderr or "")
		if code ~= 0 then
			if tailscaleModel.rootRequired(code, stdout, stderr) then
				S.tsRoot = true
				publishTailscale("ready", { error = T("tailscale.error.root") })
				return
			end
			publishTailscale("ready", { error = T("tailscale.error.action") })
			return
		end
		S.tsRoot = false
		p7Exec(TS_BINS, "tailscale", { "tailscale", "get" }, P7_READ_TIMEOUT_MS, function(prefResult: any)
			local prefText = tostring(prefResult and prefResult.stdout or "")
			local prefs = tailscaleModel.parsePrefs(prefText)
			if next(prefs) ~= nil then tsData.prefs = prefs end
			loadTailscale()
		end)
	end)
end

-- ── Sunshine ───────────────────────────────────────────────────────────────

-- Estado publicado de la pagina de Sunshine (solo lectura de config/apps).
local sunData: any = {
	serviceState = "unknown",
	version = "",
	conf = {},
	apps = { env = {}, apps = {}, envCount = 0, appCount = 0 },
	lastBackup = "",
	logs = nil,
}

local function publishSunshine(status: string, extra: any?): ()
	local out: any = {
		status = status,
		data = sunData,
		updatedAt = noctalia.nowMs(),
	}
	if type(extra) == "table" then
		for name, value in pairs(extra) do out[name] = value end
	end
	noctalia.state.set(keys.sunshine, out)
end

-- Lee `sunshine.conf`, `apps.json` y las ultimas lineas de `sunshine.log` del
-- HOME del usuario. Son los UNICOS archivos del directorio que el plugin abre;
-- la carpeta de credenciales no se toca.
local function sunshineConfigDir(): string
	local okHome, home = pcall(noctalia.getenv, "HOME")
	if not okHome or type(home) ~= "string" or home == "" then return "" end
	return home .. "/.config/sunshine/"
end

local function readSunshineLogs(requested: any): any
	local dir = sunshineConfigDir()
	if dir == "" then return sunshineModel.parseLogs(nil, requested) end
	local okLog, logText = pcall(noctalia.readFile, dir .. "sunshine.log")
	if not okLog or type(logText) ~= "string" then
		return sunshineModel.parseLogs(nil, requested)
	end
	return sunshineModel.parseLogs(logText, requested)
end

local function readSunshineFiles(): (any, any)
	local conf: any = {}
	local apps: any = sunshineModel.parseApps(nil)
	local base = sunshineConfigDir()
	if base == "" then return conf, apps end
	local okConf, confText = pcall(noctalia.readFile, base .. "sunshine.conf")
	if okConf and type(confText) == "string" then
		conf = sunshineModel.parseConf(confText)
	end
	local okApps, appsText = pcall(noctalia.readFile, base .. "apps.json")
	if okApps and type(appsText) == "string" and appsText ~= "" then
		local okDecode, decoded = pcall(noctalia.json.decode, appsText)
		if okDecode and type(decoded) == "table" then
			apps = sunshineModel.parseApps(decoded)
		end
	end
	return conf, apps
end

local function sunshineRead(done: (any?) -> ()): ()
	local steps = {
		{
			key = "service",
			argv = { "systemctl", "--user", "is-active", "sunshine" },
		},
		{
			key = "version",
			argv = { "sunshine", "--version" },
		},
	}
	local results: any = {}
	local function step(index: number): ()
		if index > #steps then
			done(results)
			return
		end
		local item = steps[index]
		p7Exec(SUN_BINS, "sunshine", item.argv, P7_READ_TIMEOUT_MS, function(result: any)
			local stdout = tostring(result and result.stdout or "")
			results[item.key] = stdout
			step(index + 1)
		end)
	end
	step(1)
end

-- `request.op` = start|stop: `systemctl --user <op> sunshine` (sin root).
-- `request.terminal` = true: `kitty -e systemctl --user <op> sunshine`.
loadSunshine = function(request: any): ()
	if type(request) ~= "table" then request = {} end
	local op = request.op
	if op ~= nil then
		if not sunshineModel.validUnitOp(op) then
			publishSunshine("ready", { error = T("sunshine.error.action") })
			return
		end
		if request.terminal == true then
			if not noctalia.commandExists("kitty") then
				publishSunshine("ready", { error = T("sunshine.error.terminal") })
				return
			end
			p7Exec(SUN_BINS, "sunshine", { "kitty", "--hold", "-e", "systemctl", "--user", op, "sunshine" }, TERMINAL_TIMEOUT_MS, function(result: any)
				local code = result and result.exitCode or -1
				if code ~= 0 then
					noctalia.log("settings: la terminal de sunshine salio con " .. tostring(code))
				end
				-- Al cerrar la terminal el estado puede haber cambiado: se relee.
				loadSunshine({})
			end)
			publishSunshine("ready", { result = T("sunshine.result.terminal") })
			return
		end
		if S.paused then return end
		publishSunshine("loading")
		p7Exec(SUN_BINS, "sunshine", { "systemctl", "--user", op, "sunshine" }, P7_ACTION_TIMEOUT_MS, function(result: any)
			local code = result and result.exitCode or -1
			if code ~= 0 then
				publishSunshine("ready", { error = T("sunshine.error.action") })
				return
			end
			loadSunshine({ result = T("sunshine.result." .. op) })
		end)
		return
	end
	if S.paused then return end
	publishSunshine("loading")
	sunshineRead(function(results: any)
		local serviceText = tostring(results.service or "")
		local state = sunshineModel.serviceState(serviceText)
		local version = sunshineModel.parseVersion(tostring(results.version or ""))
		local conf, apps = readSunshineFiles()
		local logs = sunData.logs
		if type(logs) ~= "table" then logs = readSunshineLogs(200) end
		sunData = {
			serviceState = state,
			version = version,
			conf = conf,
			apps = apps,
			lastBackup = tostring(sunData.lastBackup or ""),
			logs = logs,
		}
		local extra: any = {}
		if type(request.result) == "string" and request.result ~= "" then extra.result = request.result end
		if type(request.error) == "string" and request.error ~= "" then extra.error = request.error end
		publishSunshine("ready", extra)
	end)
end

-- Edicion de `sunshine.conf` linea a linea (P8d-1): valida contra el schema
-- puro, guarda backup en `~/.local/state/b3l0w/settings/backups/`, escribe con
-- tmp + rename y reinicia la unidad de usuario. Si el restart falla hace
-- rollback al contenido previo y reporta. Nunca toca las credenciales.
local function sunshineConfPath(): string
	local dir = sunshineConfigDir()
	if dir == "" then return "" end
	return dir .. "sunshine.conf"
end

local function sunshineAppsPath(): string
	local dir = sunshineConfigDir()
	if dir == "" then return "" end
	return dir .. "apps.json"
end

local function sunshineBackupDir(): string
	local okHome, home = pcall(noctalia.getenv, "HOME")
	if not okHome or type(home) ~= "string" or home == "" then return "" end
	return home .. "/.local/state/b3l0w/settings/backups"
end

local function writeFileAtomic(path: string, text: string): (boolean, string?)
	local tmp = path .. ".tmp"
	local ok, err = noctalia.writeFile(tmp, text)
	if ok ~= true then return false, tostring(err or "write failed") end
	local callOk, moved, moveErr = pcall(noctalia.renameFile, tmp, path)
	if not callOk or moved ~= true then
		pcall(noctalia.removeFile, tmp)
		return false, tostring(moveErr or "rename failed")
	end
	return true, nil
end

sunshineConfSet = function(request: any): ()
	if type(request) ~= "table" then return end
	local key = request.key
	local okValue, _errKey, normalized = sunshineModel.validateConf(key, request.value)
	if not okValue then
		publishSunshine("ready", { error = T("sunshine.error.value") })
		return
	end
	if S.paused then return end
	local path = sunshineConfPath()
	if path == "" then
		publishSunshine("ready", { error = T("sunshine.error.conf") })
		return
	end
	local current = noctalia.readFile(path)
	if type(current) ~= "string" then
		publishSunshine("ready", { error = T("sunshine.error.conf") })
		return
	end
	local updated = sunshineModel.editConf(current, key, normalized)
	if updated == current then
		publishSunshine("ready", { result = T("sunshine.result.confSet") })
		return
	end
	publishSunshine("loading")
	local backupDir = sunshineBackupDir()
	local backupPath = ""
	if backupDir ~= "" then
		if type(noctalia.mkdirAll) == "function" then pcall(noctalia.mkdirAll, backupDir) end
		backupPath = backupDir .. "/sunshine.conf." .. tostring(math.floor(noctalia.nowMs()))
		local okBackup = noctalia.writeFile(backupPath, current)
		if okBackup ~= true then
			publishSunshine("ready", { error = T("sunshine.error.write") })
			return
		end
	end
	local wrote, werr = writeFileAtomic(path, updated)
	if not wrote then
		noctalia.log("settings: no pude escribir sunshine.conf: " .. tostring(werr))
		publishSunshine("ready", { error = T("sunshine.error.write") })
		return
	end
	sunData.lastBackup = backupPath
	p7Exec(SUN_BINS, "sunshine", { "systemctl", "--user", "restart", "sunshine" }, P7_ACTION_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			local restored = writeFileAtomic(path, current)
			if not restored then
				noctalia.log("settings: rollback de sunshine.conf fallo")
			end
			p7Exec(SUN_BINS, "sunshine", { "systemctl", "--user", "restart", "sunshine" }, P7_ACTION_TIMEOUT_MS, function(_again: any)
				loadSunshine({ error = T("sunshine.error.restart") })
			end)
			return
		end
		loadSunshine({ result = T("sunshine.result.confSet") })
	end)
end

-- CRUD de `apps.json` (P8d-2): valida con el modelo puro, guarda backup
-- timestamp, escribe tmp+rename, reinicia la unidad de usuario y hace
-- rollback al contenido previo si el restart falla. Nunca toca credenciales.
local function sunshineApplyApps(request: any, mode: string): ()
	if type(request) ~= "table" then return end
	local path = sunshineAppsPath()
	if path == "" then
		publishSunshine("ready", { error = T("sunshine.error.apps") })
		return
	end
	local current = noctalia.readFile(path)
	if type(current) ~= "string" then
		publishSunshine("ready", { error = T("sunshine.error.apps") })
		return
	end
	local okDecode, decoded = pcall(noctalia.json.decode, current)
	if not okDecode or type(decoded) ~= "table" then
		publishSunshine("ready", { error = T("sunshine.error.apps") })
		return
	end
	local doc = sunshineModel.parseApps(decoded)
	if not doc.ok then
		publishSunshine("ready", { error = T("sunshine.error.apps") })
		return
	end
	local newDoc = doc
	local resultKey = "sunshine.result.appSaved"
	local index = nil
	if mode == "delete" then
		index = tonumber(request.index)
		if index == nil or index ~= math.floor(index) or index < 1 or index > doc.appCount then
			publishSunshine("ready", { error = T("sunshine.error.appIndex") })
			return
		end
		local deletedOk = false
		newDoc, deletedOk = sunshineModel.deleteApp(doc, index)
		if not deletedOk then
			publishSunshine("ready", { error = T("sunshine.error.appIndex") })
			return
		end
		resultKey = "sunshine.result.appDeleted"
	else
		local app = request.app
		if type(app) ~= "table" then
			publishSunshine("ready", { error = T("sunshine.error.appInvalid") })
			return
		end
		if mode == "save" then
			index = tonumber(request.index)
			if index == nil or index ~= math.floor(index) or index < 1 or index > doc.appCount then
				publishSunshine("ready", { error = T("sunshine.error.appIndex") })
				return
			end
		end
		local okApp, errors = sunshineModel.validateApp(app, doc, index)
		if not okApp then
			local key = if type(errors) == "table" and errors.name == "duplicate"
				then "sunshine.error.appDuplicate"
				else "sunshine.error.appInvalid"
			publishSunshine("ready", { error = T(key) })
			return
		end
		local applied = false
		newDoc, applied = sunshineModel.upsertApp(doc, index, app)
		if not applied then
			publishSunshine("ready", { error = T("sunshine.error.appInvalid") })
			return
		end
		resultKey = if mode == "add" then "sunshine.result.appAdded" else "sunshine.result.appSaved"
	end
	local updated = sunshineModel.serializeApps(newDoc)
	if S.paused then return end
	publishSunshine("loading")
	local backupDir = sunshineBackupDir()
	local backupPath = ""
	if backupDir ~= "" then
		if type(noctalia.mkdirAll) == "function" then pcall(noctalia.mkdirAll, backupDir) end
		backupPath = backupDir .. "/apps.json." .. tostring(math.floor(noctalia.nowMs()))
		local okBackup = noctalia.writeFile(backupPath, current)
		if okBackup ~= true then
			publishSunshine("ready", { error = T("sunshine.error.write") })
			return
		end
	end
	local wrote, werr = writeFileAtomic(path, updated)
	if not wrote then
		noctalia.log("settings: no pude escribir apps.json: " .. tostring(werr))
		publishSunshine("ready", { error = T("sunshine.error.write") })
		return
	end
	sunData.lastBackup = backupPath
	p7Exec(SUN_BINS, "sunshine", { "systemctl", "--user", "restart", "sunshine" }, P7_ACTION_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			local restored = writeFileAtomic(path, current)
			if not restored then
				noctalia.log("settings: rollback de apps.json fallo")
			end
			p7Exec(SUN_BINS, "sunshine", { "systemctl", "--user", "restart", "sunshine" }, P7_ACTION_TIMEOUT_MS, function(_again: any)
				loadSunshine({ error = T("sunshine.error.restart") })
			end)
			return
		end
		loadSunshine({ result = T(resultKey) })
	end)
end

sunshineAppAdd = function(request: any): () sunshineApplyApps(request, "add") end
sunshineAppSave = function(request: any): () sunshineApplyApps(request, "save") end
sunshineAppDelete = function(request: any): () sunshineApplyApps(request, "delete") end

-- `sunshine-logs`: ultimas N lineas (default 50, tope 300) de `sunshine.log`.
sunshineLogs = function(request: any): ()
	if S.paused then return end
	local requested = if type(request) == "table" then request.lines else nil
	local dir = sunshineConfigDir()
	if dir == "" then
		sunData.logs = sunshineModel.parseLogs(nil, requested)
		publishSunshine("ready", { error = T("sunshine.error.logs") })
		return
	end
	local okLog, logText = pcall(noctalia.readFile, dir .. "sunshine.log")
	if not okLog or type(logText) ~= "string" then
		sunData.logs = sunshineModel.parseLogs(nil, requested)
		publishSunshine("ready", { error = T("sunshine.error.logs") })
		return
	end
	sunData.logs = sunshineModel.parseLogs(logText, requested)
	publishSunshine("ready")
end

-- Abre `https://localhost:47990` con xdg-open (URL fija que pasa allowedUrl).
sunshineOpen = function(): ()
	if not allowedUrl(SUNSHINE_URL) then
		publishSunshine("ready", { error = T("sunshine.error.action") })
		return
	end
	p7Exec(SUN_BINS, "sunshine", { "xdg-open", SUNSHINE_URL }, P7_READ_TIMEOUT_MS, function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			noctalia.log("settings: el manager web de sunshine salio con " .. tostring(code))
		end
	end)
	publishSunshine("ready", { result = T("sunshine.result.opened") })
end

local function handle(request: any): ()
	if type(request) ~= "table" then return end
	local nonce = tostring(request.nonce or "")
	if nonce ~= "" and nonce == S.lastNonce then return end
	if nonce ~= "" then S.lastNonce = nonce end
	local action = ACTIONS[tostring(request.action or "")]
	if action == nil then
		noctalia.log("settings: accion desconocida " .. tostring(request.action))
		return
	end
	action(request)
end

function update(): ()
	-- Parseo por tramos de las acciones (B4c): un tramo por tick y se vuelve al
	-- intervalo normal al terminar. Va primero para que el trial no lo frene.
	if S.actText ~= nil then
		advanceActions()
		return
	end
	-- Diff pendiente de un preset: se calcula aca, con el presupuesto de este
	-- callback, y se vuelve al intervalo normal.
	if S.prPending ~= nil then
		local pending = S.prPending
		S.prPending = nil
		noctalia.setUpdateInterval(REFRESH_MS)
		if S.prID == pending.id then
			S.prDiff = presets.diff(pending.toml, pending.config)
			S.prDiffError = nil
			publishPresets(S.prShow ~= nil and "ready" or "error")
		end
		return
	end
	-- Durante el trial el intervalo es de 1 s: se republica el restante sin
	-- gastar un proceso por segundo, y al vencer se restaura el valor previo.
	if S.trial ~= nil then
		if noctalia.nowMs() >= S.trial.expiresAt then
			revertTrial(true)
		else
			-- El contador del banner vive en el estado global del trial.
			publishTrial()
		end
		return
	end
	probe()
end

function onIpc(event: string, payload: string?): ()
	-- Cualquier accion del contrato se puede pedir por IPC; las desconocidas
	-- se descartan con log (no hay tabla de eventos aparte).
	if ACTIONS[event] == nil then
		noctalia.log("settings: evento desconocido " .. tostring(event))
		return
	end
	local ok, args = pcall(noctalia.json.decode, payload or "{}")
	-- `noctalia msg plugin … <event>` sin payload llega como cadena vacia:
	-- se trata como `{}` y la accion corre igual (Keep / Go back por IPC).
	if not ok or type(args) ~= "table" then
		ok, args = pcall(noctalia.json.decode, "{}")
	end
	args.action = event
	handle(args)
end

function onConfigChanged(): ()
	-- `show_status` no cambia el doctor, pero si un setting futuro lo hace, el
	-- repintado sale del proximo probe sin reiniciar el service.
	probe()
end

function onEnable(): ()
	probe()
	-- B6: el trial de la VM anterior se adopta al arrancar (o se restaura si
	-- vencio mientras la VM estaba caida). El sondeo ya corrio al cargar la
	-- VM: solo se repite si esta instance es nueva.
	if not S.trialChecked then loadTrial() end
end

function onSuspend(): ()
	S.paused = true
end

function onResume(): ()
	S.paused = false
	probe()
	-- El trial pudo vencer durante la suspension: se vuelve a mirar.
	if not S.trialChecked then loadTrial() end
end

function onOutputsChanged(): ()
	-- El estado del backend no depende de los monitores; no se re-sondea para
	-- no gastar un proceso por hotplug.
end

function onExit(_signal: number, reason: string?): ()
	S.paused = true
	-- El trial persistido (B6) NO se borra al salir: el proximo arranque lo
	-- adopta y, si vencio, restaura el valor anterior.
	S.trial = nil
	S.prPending = nil
	noctalia.log("settings: exit " .. tostring(reason))
end

noctalia.state.watch(REQUEST_KEY, handle)

noctalia.setUpdateInterval(REFRESH_MS)
publish({ available = false, reason = "checking" })
probe()
-- El soporte de `trial` se sondea al arrancar la VM: una service recargada
-- sin `onEnable` igual lo sabe y no lanza procesos a ciegas.
loadTrial()