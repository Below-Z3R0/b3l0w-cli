--!nonstrict
-- Service de b3l0w/kanban: cablea los módulos de `lib/service/`.
--
-- Acá sólo se arma `deps` y se llama: el estado y la publicación viven en
-- `state.luau`, la lógica de `gh` en board/meta/feeds/actions y el despacho de
-- pedidos en requests. El panel nunca lanza procesos: publica en
-- `keys.request` y dibuja desde `noctalia.state`.
--
-- `onEnable()` no corre en un arranque normal de Noctalia: la inicialización
-- vive en el top-level de este archivo (ver README, Decisión 3).

local keys = require("./lib/keys.luau")
local cli = require("./lib/cli.luau")
local gh = require("./lib/github.luau")
local store = require("./lib/store.luau")
local prefs = require("./lib/prefs.luau")
local schema = require("./lib/settings_schema.luau")

local State = require("./lib/service/state.luau")
local Settings = require("./lib/service/settings.luau")
local Board = require("./lib/service/board.luau")
local Meta = require("./lib/service/meta.luau")
local Feeds = require("./lib/service/feeds.luau")
local Actions = require("./lib/service/actions.luau")
local Requests = require("./lib/service/requests.luau")

local host = {
	getConfig = noctalia.getConfig,
	log = noctalia.log,
	publish = function(key: string, value: any): ()
		noctalia.state.set(key, value)
	end,
	notify = noctalia.notify,
	notifyError = noctalia.notifyError,
	commandExists = noctalia.commandExists,
	pluginDataDir = noctalia.pluginDataDir,
	runAsync = noctalia.runAsync,
	tr = noctalia.tr,
}

-- `prefs` resuelve override > getConfig > default: el service lo usa para
-- leer los ajustes con el mismo valor efectivo que ve el panel.
local state = State.make({ host = host, gh = gh, store = store, keys = keys, prefs = prefs })
local S = state.S

local deps = {
	host = host, cli = cli, gh = gh, store = store, keys = keys, state = state,
	prefs = prefs, schema = schema,
}
-- Board y meta se referencian entre sí; todas las instancias existen antes del
-- primer arranque, así que las referencias cruzadas ya están resueltas.
deps.board = Board.make(deps)
deps.meta = Meta.make(deps)
deps.feeds = Feeds.make(deps)
deps.actions = Actions.make(deps)
deps.requests = Requests.make(deps)
deps.settings = Settings.make(deps)

function update(): ()
	-- Primero relanzar lo que el host rechazó (runAsync devolvió false).
	local relanzados = cli.pump()
	if relanzados > 0 then
		state.trace("pump", "relanzados=" .. tostring(relanzados))
	end
	-- "checking" es el estado inicial: si sigue ahí, el chequeo no llegó al host.
	if S.auth == "checking" and S.authTries < 20 and state.now() - S.authAt >= 5 then
		state.trace("auth-watchdog", "retry=" .. tostring(S.authTries + 1))
		deps.meta.checkAuth()
	end
	if S.busy or S.paused then
		return
	end
	local minutes = state.cfgInt("refresh_interval_minutes", 15, 1, 240)
	if state.now() - S.lastBoardAt >= minutes * 60 then
		deps.board.refresh()
	end
	local notifSeconds = state.cfgInt("notification_refresh_interval_seconds", 120, 30, 900)
	if state.cfgBool("show_notifications", true) and state.now() - S.lastNotifAt >= notifSeconds then
		deps.feeds.refreshNotifications()
	end
	local feedMinutes = math.max(5, minutes)
	if state.now() - S.lastFeedAt >= feedMinutes * 60 then
		deps.feeds.refreshAll()
	end
end

function onEnable(): ()
	state.restore()
	S.started = true
	S.auth = "checking"
	S.authAt = state.now()
	state.publishStatus()
	state.trace("enable", "source=" .. tostring(S.view.source) .. " repo=" .. tostring(S.view.repo))
	deps.meta.refresh(true)
	deps.board.refresh()
	deps.feeds.refreshNotifications()
end

function onConfigChanged(): ()
	-- El view guardado pisa al setting: el owner de Ajustes sólo rige si no hay uno guardado.
	if S.view.owner == "" then
		S.view.owner = state.cfgString("board_project_owner", "")
	end
	host.log("[b3l0w-kanban] settings recargados")
	state.publishStatus()
end

-- El payload llega como tabla o como JSON: un decode roto no debe llegar al host.
function onIpc(event: string, payload: any): ()
	local req: any = nil
	if type(payload) == "table" then
		req = payload
	elseif type(payload) == "string" and payload ~= "" then
		local ok, decoded = pcall(function()
			return noctalia.json.decode(payload)
		end)
		if ok and type(decoded) == "table" then
			req = decoded
		end
	end
	if req == nil then
		req = {}
	end
	local action = tostring(req.action or event)
	-- T2: un `onIpc` sin evento ni acción no es un error de usuario ni tiene
	-- que ensuciar el log de errores del host; se ignora.
	if action == "" then
		deps.host.log("[b3l0w-kanban] onIpc sin acción")
		return
	end
	req.action = action
	deps.requests.handle(req)
end

-- API 56: no refrescar mientras el sistema duerme.
function onSuspend(): ()
	S.paused = true
end

function onResume(): ()
	S.paused = false
	onConfigChanged()
	deps.meta.refresh(false)
	deps.board.refresh()
	deps.feeds.refreshAll()
end

function onOutputsChanged(): ()
	state.publishStatus()
end

function onExit(_signal: number, reason: string?): ()
	S.paused = true
	host.log("[b3l0w-kanban] exit " .. tostring(reason))
end

noctalia.state.watch(keys.request, function(req: any)
	deps.requests.handle(req)
end)

-- Arranque: el host puede cargar el service antes de que exista un panel.
-- Los overrides se cargan primero: `state.restore()` y el tablero leen los
-- ajustes con el valor efectivo (override > getConfig > default).
deps.settings.load()
state.restore()
state.publishStatus()
state.publishFeed()
state.publishMeta()
state.publishBoard()
state.trace("load", "init")
S.authAt = state.now()
deps.meta.refresh(true)
deps.board.refresh()
deps.feeds.refreshNotifications()

noctalia.setUpdateInterval(5000)
