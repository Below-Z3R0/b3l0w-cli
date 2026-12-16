--!nonstrict
-- Service de b3l0w/net: dueño del estado, del snapshot y del ciclo de vida.
--
-- Los comandos viven en `lib/service/probe.luau`, las acciones bajo demanda en
-- `lib/service/actions.luau` y el dispatch de IPC en `lib/service/handle.luau`.
-- Acá quedan el estado `S`, la publicación, la cola de trabajos y el arranque.
--
-- Regla dura: NINGUNA acción para, deshabilita ni reinicia un servicio. Lo
-- único que escribe es `reset-failed` + `start` en un unit ya en `failed`
-- (donde no hay sesión que cortar), y abrir el panel web.

local fmt = require("./lib/fmt.luau")
local sun = require("./lib/sun.luau")
local tail = require("./lib/tail.luau")
local keys = require("./lib/keys.luau")
local store = require("./lib/store.luau")
local probe_make = require("./lib/service/probe.luau")
local actions_make = require("./lib/service/actions.luau")
local handle_make = require("./lib/service/handle.luau")

local DEFAULT_REFRESH = 20
local MIN_REFRESH = 5
local FOLLOWUP_SECONDS = 6
-- Un trabajo que no termina en STUCK_SECONDS se considera trabado: el
-- watchdog lo libera para que el service no quede con el busy prendido.
local STUCK_SECONDS = 30

local S = {
	phase = "idle", at = 0, ts = nil, sun = nil, prefs = {}, local_ip = "",
	busy = false, busyWhat = nil, busyAt = 0, queue = {}, lastNonce = "",
	tsAt = 0, sunAt = 0, followupAt = nil, feedback = nil, suspended = false,
}

-- Generación del trabajo en vuelo: un callback tardío de un proceso viejo no
-- puede cerrar el trabajo nuevo.
local GEN = 0

local function now(): number return os.time() end

local function tr(key: string, subst: any): string return noctalia.tr(key, subst) end

-- ── publicación ──────────────────────────────────────────────────────

local function resolvePhase()
	if S.ts == nil and S.sun == nil then
		S.phase = if S.busy then "loading" else "idle"
	elseif S.ts ~= nil and S.ts.err ~= nil and S.sun == nil then
		S.phase = "error"
	else
		S.phase = "ready"
	end
end

local function publish()
	resolvePhase()
	noctalia.state.set(keys.state, {
		at = S.at,
		phase = S.phase,
		local_ip = S.local_ip,
		ts = S.ts,
		sun = S.sun,
		-- Las preferencias de Tailscale (MagicDNS, rutas, exit node,
		-- shields-up): sin esto el panel no las tenía.
		prefs = S.prefs,
	})

	local counts = (S.ts and S.ts.counts) or {}
	local backend = (S.ts and S.ts.backend) or "unknown"
	noctalia.state.set(keys.status, {
		busy = S.busy,
		what = S.busyWhat,
		phase = S.phase,
		at = S.at,
		tsOk = S.ts ~= nil and S.ts.ok == true,
		backend = backend,
		peersOnline = tonumber(counts.online) or 0,
		peersTotal = tonumber(counts.total) or 0,
		relayed = tonumber(counts.relayed) or 0,
		sunState = (S.sun and S.sun.state) or "unknown",
		sunOk = S.sun ~= nil and S.sun.active == true,
		-- Campo aditivo: el resultado de la última preferencia aplicada.
		feedback = S.feedback,
	})
end

-- ── persistencia ─────────────────────────────────────────────────────

local function saveSnapshot()
	local ok = store.saveSnapshot(keys.snapshot_file, keys.snapshot_version,
		{ at = S.at, ts = S.ts, sun = S.sun, local_ip = S.local_ip })
	if not ok then
		noctalia.log("[b3l0w-net] no se pudo guardar snapshot.json")
	end
end

-- Sembrar el último estado conocido hace que el panel abra con datos en vez de
-- esqueletos: el primer poll tarda lo que tarde `tailscale status`.
local function loadSnapshot()
	local data = store.loadSnapshot(keys.snapshot_file, keys.snapshot_version)
	if type(data) ~= "table" then
		return
	end
	if type(data.ts) == "table" then
		S.ts = data.ts
	end
	if type(data.sun) == "table" then
		S.sun = data.sun
	end
	S.at = tonumber(data.at) or 0
	if type(data.local_ip) == "string" then
		S.local_ip = data.local_ip
	end
end

-- ── procesos ─────────────────────────────────────────────────────────

local function run(command: string, cb: (number, string, string) -> ()): ()
	noctalia.runAsync(command, function(result: any)
		local code = result and result.exitCode or -1
		cb(code, (result and result.stdout) or "", (result and result.stderr) or "")
	end)
end

local probe = probe_make.make({
	fmt = fmt,
	tail = tail,
	sun = sun,
	tr = tr,
	run = run,
	commandExists = function(name: string): boolean return noctalia.commandExists(name) end,
})

local function state_set(key: string, value: any) noctalia.state.set(key, value) end

local function notify(title: string, body: string) noctalia.notify(title, body) end

local function notify_error(title: string, body: string) noctalia.notifyError(title, body) end
local function get_ts() return S.ts end
local function get_sun() return S.sun end
local function get_prefs() return S.prefs end

local function get_local_ip(): string return S.local_ip end

local function probeTs(cb)
	probe.tailscale(function(ts)
		S.ts = ts
		S.tsAt = now()
		publish()
		cb()
	end)
end

local function probeSun(cb)
	probe.sunshine(function(result)
		S.sun = result.sun
		-- Un probe sin `tailscale get` válido devuelve {}: se conserva lo que
		-- había en vez de borrar las preferencias del panel.
		if next(result.prefs) ~= nil then
			S.prefs = result.prefs
		end
		S.sunAt = now()
		if result.local_ip ~= "" then
			S.local_ip = result.local_ip
		end
		publish()
		cb()
	end)
end

-- ── despacho ─────────────────────────────────────────────────────────

-- Cierra el trabajo en vuelo y drena la cola. La generación sube siempre: un
-- callback tardío de un proceso viejo no puede cerrar el trabajo nuevo.
local function finish()
	GEN = GEN + 1
	S.busy = false
	S.busyWhat = nil
	S.busyAt = 0
	publish()
	local nextTask = table.remove(S.queue, 1)
	if nextTask ~= nil then
		nextTask()
	end
end

-- Un trabajo pedido con el service ocupado se encola, nunca se descarta: un
-- `if busy then return end` deja el botón muerto sin ningún error visible.
-- Cada trabajo lleva su generación: el callback de un proceso perdido no
-- cierra el trabajo siguiente.
local function runBusy(what: string, work: (any) -> ())
	if S.busy then
		table.insert(S.queue, function()
			runBusy(what, work)
		end)
		return
	end
	GEN = GEN + 1
	local gen = GEN
	S.busy = true
	S.busyWhat = what
	S.busyAt = now()
	publish()
	work(function()
		if gen ~= GEN then
			return
		end
		finish()
	end)
end

local actions = actions_make.make({
	tr = tr,
	fmt = fmt,
	tail = tail,
	sun = sun,
	run = run,
	notify = notify,
	notify_error = notify_error,
	state_set = state_set,
	keys = keys,
	get_sun = get_sun,
	get_local_ip = get_local_ip,
	probe_ts = probeTs,
	probe_sun = probeSun,
	publish = publish,
	schedule_followup = function(seconds: number?)
		S.followupAt = now() + (seconds or FOLLOWUP_SECONDS)
	end,
	set_feedback = function(text: string)
		S.feedback = text
	end,
})

local function poll()
	runBusy("poll", function(done)
		probeTs(function()
			probeSun(function()
				S.at = now()
				saveSnapshot()
				-- Una línea por poll: es la evidencia de que el service leyó
				-- datos reales sin necesidad de mirar la pantalla.
				local counts = (S.ts and S.ts.counts) or {}
				local ports = (S.sun and S.sun.ports) or {}
				noctalia.log(
					"[b3l0w-net] poll ts=" .. tostring(S.ts and S.ts.backend)
						.. " peers=" .. tostring(tonumber(counts.online) or 0) .. "/" .. tostring(tonumber(counts.total) or 0)
						.. " relayed=" .. tostring(tonumber(counts.relayed) or 0)
						.. " sun=" .. tostring(S.sun and S.sun.state)
						.. " ports=" .. tostring(tonumber(ports.count) or 0)
						.. " http=" .. tostring(S.sun and S.sun.http)
						.. " enc=" .. tostring(S.sun and S.sun.encoder and S.sun.encoder.kind)
				)
				done()
			end)
		end)
	end)
end

local handle = handle_make.make({
	tr = tr,
	log = function(message: string)
		noctalia.log(message)
	end,
	notify_error = notify_error,
	open_settings = function()
		noctalia.openSettings()
	end,
	run_busy = runBusy,
	poll = poll,
	actions = actions,
	state_set = state_set,
	keys = keys,
	tail = tail,
	get_ts = get_ts,
	get_prefs = get_prefs,
	publish = publish,
})

noctalia.state.watch(keys.request, handle)

-- ── ciclo de vida ────────────────────────────────────────────────────

function update()
	if S.suspended then
		return
	end

	local t = now()

	if S.followupAt ~= nil and t >= S.followupAt then
		S.followupAt = nil
		probeSun(function() end)
	end

	-- Watchdog: un trabajo que no terminó en STUCK_SECONDS se libera y la
	-- cola se drena. Sin esto, un callback perdido deja el service trabado.
	if S.busy and t - S.busyAt >= STUCK_SECONDS then
		noctalia.log("[b3l0w-net] watchdog: trabajo trabado, se libera")
		finish()
	end

	if S.busy then
		return
	end

	local seconds = tonumber(noctalia.getConfig("refresh_seconds")) or DEFAULT_REFRESH
	if seconds < MIN_REFRESH then
		seconds = DEFAULT_REFRESH
	end
	if S.at == 0 or t - S.at >= seconds then
		poll()
	end
end

function onEnable()
	publish()
	if not S.busy then
		poll()
	end
end

function onConfigChanged()
	publish()
end

function onIpc(event, payload)
	local req = nil
	if type(payload) == "table" then
		req = payload
	elseif type(payload) == "string" and payload ~= "" then
		-- El decoder del host puede lanzar: sin pcall el error sale del
		-- handler de IPC y la acción nunca se despacha.
		local ok, decoded = pcall(noctalia.json.decode, payload)
		if not ok then
			noctalia.log("[b3l0w-net] onIpc: payload ilegible, no se despacha")
			return
		end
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

-- El host puede suspender el proceso: con la máquina dormida no tiene sentido
-- despertar cada segundo a correr `tailscale status`.
function onSuspend()
	S.suspended = true
end

function onResume()
	S.suspended = false
	publish()
	if not S.busy then
		poll()
	end
end

loadSnapshot()

if not noctalia.commandExists("tailscale") then
	if S.ts == nil then
		S.ts = probe.empty_ts(tr("service.error.ts_missing"))
	end
end

publish()

noctalia.setUpdateInterval(1000)
