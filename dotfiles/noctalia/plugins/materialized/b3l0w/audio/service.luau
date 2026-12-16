--!nonstrict
-- Service de b3l0w/audio: orquestador fino.
--
-- Qué queda acá: el estado compartido (`S`), la publicación, el despacho de las
-- 24 acciones, la cola y el ciclo de vida del host. La lectura vive en
-- `lib/service/collect.luau` (un comando por callback), los disparadores en
-- `lib/service/refresh.luau`, el snapshot en `lib/service/persist.luau` y las
-- acciones en `lib/service/actions/{device,profile,bluetooth}.luau`. El parseo
-- puro es `lib/domain/*`.
--
-- ESCRITURA: todo va por `pactl` y POR NOMBRE. En esta build `wpctl` numera con
-- `object.id` y `pactl` con `object.serial` (pactl 55 / node 32 / serial 11297)
-- y `wpctl set-default 55` responde "Node '55' not found"; un nombre sobrevive
-- a que el nodo se recree, cosa que pasa en cada cambio de perfil. Los CÓDECS
-- son perfiles de tarjeta (`a2dp-sink-<codec>`): se leen de `pactl -f json list
-- cards` y se escriben con `pactl set-card-profile` (`wpctl set-route` no
-- existe en esta build).
--
-- CPU: 25 ms por callback; cada etapa de `collect` es un `proc.run` y su parseo.

local audio = require("./lib/audio.luau")
local normalize = require("./lib/domain/normalize.luau")
local proc = require("./lib/proc.luau")
local store = require("./lib/store.luau")
local keys = require("./lib/keys.luau")

local collect = require("./lib/service/collect.luau")
local refresh = require("./lib/service/refresh.luau")
local persist = require("./lib/service/persist.luau")
local deviceActions = require("./lib/service/actions/device.luau")
local profileActions = require("./lib/service/actions/profile.luau")
local bluetoothActions = require("./lib/service/actions/bluetooth.luau")

local MAX_ERROR_CHARS = 180

local S = {
	phase = "idle", err = nil,
	sinks = {}, sources = {}, streams = {}, cards = {},
	defaultSinkName = nil, defaultSourceName = nil,
	pinned = nil, btConnected = false,
	btDevices = {}, battery = {}, nodeCodecs = {},
	-- Perfil activo: "music" | "telephony" | "hires" | nil. El rate pedido va
	-- en Hz y el real lo publica el backend.
	audioProfile = nil, rateRequested = nil, rateActual = 0,
	-- Módulos de filtro de WirePlumber (wpctl settings) y filtros vivos.
	modules = {}, filters = {},
	-- El texto crudo de `wpctl status` y su parseo: la caché del CPU budget.
	statusText = nil, wpStatus = nil,
	-- Dispositivos Bluetooth conocidos (bluetoothctl devices + info).
	btList = {},
	busy = false, queue = {},
	lastNonce = "", lastAction = nil,
	feedback = nil, feedbackError = false,
	cardsText = nil, signature = "",
	at = 0, lastRefreshAt = 0,
	pendingRefreshAt = nil, subscribed = false, seq = 0,
	-- Estados de mute previos a un mute-all, para poder restaurarlos.
	muteBackup = nil,
}

local function now(): number
	return os.time()
end

local function nowMs(): number
	local ok, value = pcall(function()
		return noctalia.nowMs()
	end)
	return if ok and type(value) == "number" then value else 0
end

local function tr(key: string, subst: any?): string
	return noctalia.tr(key, subst)
end

local function cfg(key: string): any
	return noctalia.getConfig(key)
end

local function has(binary: string): boolean
	return noctalia.commandExists(binary)
end

local function settingNumber(key: string, fallback: number, low: number, high: number): number
	local value = tonumber(cfg(key))
	if value == nil then
		return fallback
	end
	return math.max(low, math.min(high, value))
end

local function log(message: any): ()
	noctalia.log("[b3l0w-audio] " .. tostring(message))
end

-- ── publicación ──────────────────────────────────────────────────────

local function publish(): ()
	noctalia.state.set(keys.state, {
		phase = S.phase,
		err = S.err,
		at = S.at,
		busy = S.busy,
		sinks = S.sinks,
		sources = S.sources,
		cards = S.cards,
		streams = S.streams,
		streamCount = #S.streams,
		defaultSinkName = S.defaultSinkName,
		defaultSourceName = S.defaultSourceName,
		pinned = S.pinned,
		btConnected = S.btConnected,
		btDevices = S.btDevices,
		allMuted = normalize.allMuted(S.sinks),
		lastAction = S.lastAction,
		feedback = S.feedback,
		feedbackError = S.feedbackError,
		audioProfile = S.audioProfile,
		rateRequested = S.rateRequested,
		rateActual = S.rateActual,
		modules = S.modules,
		filters = S.filters,
		btList = S.btList,
	})
end

local function report(message: any, isError: boolean?): ()
	S.feedback = message
	S.feedbackError = isError == true
	if isError then
		log(message)
	end
end

local function notifySwitch(what: string, name: any): ()
	if cfg("notify_on_switch") == false then
		return
	end
	noctalia.notify(tr("plugin.title"), tr("service.switched", { what = what, name = tostring(name or "") }))
end

-- Todas las escrituras: `pactl` por nombre. Devuelve ok y el detalle para que
-- el panel muestre "no soportado" en vez de un éxito inventado.
local function write(command: string, cb: (boolean, string) -> ()): ()
	proc.exit_code(command, function(code: number, stdout: string, stderr: string)
		local detail = audio.trim(stderr)
		if detail == "" then
			detail = audio.trim(stdout)
		end
		if code ~= 0 then
			report(tr("service.error.command", { detail = detail:sub(1, MAX_ERROR_CHARS) }), true)
		end
		cb(code == 0, detail)
	end)
end

-- ── contexto de los módulos ──────────────────────────────────────────

local ctx: any = {
	S = S,
	dom = audio,
	normalize = normalize,
	json = noctalia.json,
	proc = proc,
	store = store,
	publish = publish,
	report = report,
	tr = tr,
	cfg = cfg,
	has = has,
	now = now,
	nowMs = nowMs,
	log = log,
	write = write,
	notifySwitch = notifySwitch,
	settingNumber = settingNumber,
	runStream = function(command: string, cb: (any) -> ()): any
		return noctalia.runStream(command, cb)
	end,
}

ctx.refresh = function(cb: (() -> ())?): ()
	collect.refresh(ctx, cb)
end

ctx.save = function(): ()
	persist.save(ctx)
end

local device, profile, bluetooth = deviceActions.build(ctx), profileActions.build(ctx), bluetoothActions.build(ctx)
ctx.applyProfile = profile.apply
ctx.configuredProfile = function(): string
	return profileActions.configured(ctx)
end

-- ── cola de acciones ─────────────────────────────────────────────────

local function finish(): ()
	S.busy = false
	publish()
	local nextWork = table.remove(S.queue, 1)
	if nextWork ~= nil then
		nextWork()
	end
end

local function runAction(work: (any) -> ()): ()
	if S.busy then
		table.insert(S.queue, function()
			runAction(work)
		end)
		return
	end
	S.busy = true
	publish()
	work(finish)
end

-- ── despacho ─────────────────────────────────────────────────────────
--
-- Tabla con claves literales: el contrato entre panel y service queda en un
-- solo bloque y el auditor compara cada `action =` del panel contra estas
-- claves. Las 24 claves son las de `lib/keys.luau` (`keys.actions`).

local ACTIONS = {
	["refresh"] = function(_req: any, done: () -> ()): ()
		ctx.refresh(done)
	end,

	["set_default"] = device.setDefault,
	["set_volume"] = device.setVolume,
	["toggle_mute"] = device.toggleMute,
	["mute_all"] = device.muteAll,
	["set_codec"] = profile.setCodec,
	["set_profile"] = profile.setProfile,
	["apply_profile"] = function(req: any, done: () -> ()): ()
		ctx.applyProfile(tostring(req.profile or ""), done)
	end,
	["apply_profile_codec"] = profile.applyProfileCodec,
	["set_channel_volume"] = device.setChannelVolume,
	["set_balance"] = device.setBalance,
	["set_module"] = device.setModule,

	["bt_connect"] = bluetooth.connect,
	["bt_disconnect"] = bluetooth.disconnect,

	["set_stream_volume"] = device.setStreamVolume,
	["move_stream"] = device.moveStream,
	["move_streams"] = device.moveStreams,
	["pin_default"] = device.pinDefault,
	["unpin_default"] = device.unpinDefault,
	["cycle_output"] = device.cycleOutput,
	["cycle_input"] = device.cycleInput,
	["volume_up"] = device.volumeUp,
	["volume_down"] = device.volumeDown,

	["open_settings"] = function(_req: any, done: () -> ()): ()
		noctalia.openSettings()
		done()
	end,
}

local function handle(req: any): ()
	if type(req) ~= "table" then
		return
	end

	local nonce = tostring(req.nonce or "")
	if nonce ~= "" then
		if nonce == S.lastNonce then
			return
		end
		S.lastNonce = nonce
	end

	local action = tostring(req.action or "")
	local handler = ACTIONS[action]
	if handler == nil then
		log("accion desconocida: " .. action)
		noctalia.notifyError(tr("plugin.title"), tr("panel.unknown_action", { action = action }))
		return
	end

	S.lastAction = action
	report(nil, false)
	runAction(function(done)
		handler(req, done)
	end)
end

-- ── ciclo de vida ────────────────────────────────────────────────────

function update(): ()
	refresh.update(ctx)
end

function onEnable(): ()
	if not has("pactl") then
		S.phase = "error"
		S.err = tr("service.error.needs_pactl")
		publish()
		return
	end
	S.phase = "loading"
	publish()
	refresh.subscribe(ctx)
	ctx.refresh(ctx.save)
end

function onConfigChanged(): ()
	publish()
end

function onIpc(event: any, payload: any): ()
	local req = nil
	if type(payload) == "table" then
		req = payload
	elseif type(payload) == "string" and payload ~= "" then
		local decoded = noctalia.json.decode(payload)
		if type(decoded) == "table" then
			req = decoded
		end
	end
	if req == nil then
		req = {}
	end
	req.action = req.action or event
	handle(req)
end

-- El host avisa antes de suspender: se descarta el debounce pendiente para no
-- despertar con un refresco viejo encolado.
function onSuspend(): ()
	S.pendingRefreshAt = nil
end

function onResume(): ()
	S.pendingRefreshAt = nil
	ctx.refresh(ctx.save)
end

-- Sin `onExit` el snapshot podía perder el último cambio de acción.
function onExit(): ()
	persist.save(ctx)
end

noctalia.state.watch(keys.request, handle)
persist.load(ctx)
publish()
noctalia.setUpdateInterval(1000)
