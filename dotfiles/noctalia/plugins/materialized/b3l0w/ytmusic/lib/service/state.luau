--!strict
-- Estado compartido del service: la tabla S, los publishers, la cola de
-- tareas y las rutas de datos.
--
-- Este es el ÚNICO módulo que escribe en `noctalia.state`: todo lo demás
-- publica a través de estas funciones. El `watch` de los requests sigue en
-- `service.luau`, que es el cableado.
--
-- Movido de `service.luau` sin cambios de lógica: los bodies son los
-- mismos, sólo cambia el prefijo (`state.`).

local keys = require("../keys.luau")

local M = {}

local HOME_KEY = keys.state.home
local CHARTS_KEY = keys.state.charts
local SEARCH_KEY = keys.state.search
local QUEUE_KEY = keys.state.queue
local PLAYER_KEY = keys.state.player
local STATUS_KEY = keys.state.status
local SCREEN_KEY = keys.state.screen

local FEED_KEY = { home = HOME_KEY, charts = CHARTS_KEY, search = SEARCH_KEY }
local THUMB_LIMIT = 24

local S = {
	dataDir = "",
	thumbsDir = "",
	feeds = {} :: { [string]: any },
	queue = nil :: any,
	player = { playing = false } :: any,
	thumbs = {} :: { [string]: string },
	session = "" :: string,
	busy = false,
	phase = "idle" :: string,
	error = nil :: string?,
	lastNonce = "" :: string,
	playerAt = 0,
	playerActive = false,
	advancing = false,
	tasks = {} :: { () -> () },
}

-- La tabla viva: los otros módulos la leen y la escriben por acá.
M.S = S
M.FEED_KEY = FEED_KEY

local function now(): number
	return os.time()
end

M.now = now

-- ── infraestructura ──────────────────────────────────────────────────

local function ensureDataDir(): ()
	if S.dataDir ~= "" then
		return
	end
	local dir = noctalia.pluginDataDir()
	if type(dir) == "string" and dir ~= "" then
		S.dataDir = dir
		S.thumbsDir = dir .. "/thumbs"
	end
end

M.ensureDataDir = ensureDataDir

-- Las dos banderas de ajustes se leen acá y no en el panel: el service es el
-- dueño del argv del CLI.
local function coversEnabled(): boolean
	return noctalia.getConfig("covers") ~= false
end

M.coversEnabled = coversEnabled

local function region(): string
	local value = noctalia.getConfig("region")
	if type(value) == "string" then
		return noctalia.string.trim(value)
	end
	return ""
end

M.region = region

-- Argumentos comunes. Las portadas se bajan acá porque ui.image no acepta
-- URLs: sin `--thumbs` las filas quedan con el rectángulo de color.
local function dataArgs(thumbs: boolean?): { string }
	local args: { string } = {}
	if S.dataDir ~= "" then
		table.insert(args, "--data-dir")
		table.insert(args, S.dataDir)
	end
	if thumbs and coversEnabled() and S.thumbsDir ~= "" then
		table.insert(args, "--thumbs")
		table.insert(args, S.thumbsDir)
		table.insert(args, "--limit")
		table.insert(args, tostring(THUMB_LIMIT))
	end
	return args
end

M.dataArgs = dataArgs

local function append(target: { string }, extra: { string }): ()
	for _, value in ipairs(extra) do
		table.insert(target, value)
	end
end

M.append = append

local function publishStatus(): ()
	noctalia.state.set(STATUS_KEY, {
		busy = S.busy,
		phase = S.phase,
		error = S.error,
		session = S.session,
		playing = S.player ~= nil and S.player.playing == true,
		homeCount = #(((S.feeds.home or {}).items) or {}),
		chartsCount = #(((S.feeds.charts or {}).items) or {}),
		searchCount = #(((S.feeds.search or {}).items) or {}),
		queueCount = #((S.queue or {}).items or {}),
	})
end

M.publishStatus = publishStatus

local function rememberThumbs(items: any): ()
	if type(items) ~= "table" then
		return
	end
	for _, item in ipairs(items) do
		if type(item) == "table" then
			local path = item.thumb
			if type(path) == "string" and path ~= "" then
				S.thumbs[tostring(item.videoId or "")] = path
			end
		end
	end
end

M.rememberThumbs = rememberThumbs

local function publishPlayer(state: any): ()
	if type(state) ~= "table" then
		state = { playing = false }
	end
	-- Copia: el snapshot del CLI no se muta ni queda compartido con S.player.
	local copy: { [string]: any } = {}
	for key, value in pairs(state) do
		copy[key] = value
	end
	local thumb = S.thumbs[tostring(copy.videoId or "")]
	if thumb ~= nil then
		copy.thumb = thumb
	end
	S.player = copy
	S.playerAt = now()
	-- Se sigue consultando mientras haya proceso: `starting` (yt-dlp
	-- resolviendo) y `ended` (mpv en idle esperando la siguiente) también.
	S.playerActive = copy.playing == true or copy.starting == true or copy.ended == true
	noctalia.state.set(PLAYER_KEY, copy)
	publishStatus()
end

M.publishPlayer = publishPlayer

local function publishQueue(): ()
	local queue = S.queue
	if type(queue) ~= "table" then
		queue = { session = S.session, items = {}, cursor = 0 }
	end
	noctalia.state.set(QUEUE_KEY, {
		session = tostring(queue.session or S.session),
		seed = tostring(queue.seed or ""),
		items = queue.items or {},
		cursor = tonumber(queue.cursor) or 0,
		at = now(),
	})
	publishStatus()
end

M.publishQueue = publishQueue

local function publishFeed(kind: string, feed: any): ()
	S.feeds[kind] = feed
	noctalia.state.set(FEED_KEY[kind], feed)
	publishStatus()
end

M.publishFeed = publishFeed

-- Permite abrir una pantalla por IPC y así probar el panel sin clickear.
local function publishScreen(req: any): ()
	noctalia.state.set(SCREEN_KEY, {
		screen = tostring(req.screen or "home"),
		tab = tostring(req.tab or ""),
		nonce = tostring(now()) .. ":" .. tostring(req.nonce or ""),
	})
end

M.publishScreen = publishScreen

-- ── cola de tareas ───────────────────────────────────────────────────
-- Una acción durante un fetch no puede perderse: el usuario clickea, no pasa
-- nada y no hay error. Se encola y se drena al terminar.

local function enqueue(task: () -> ()): ()
	table.insert(S.tasks, task)
end

M.enqueue = enqueue

local function drain(): ()
	if S.busy or #S.tasks == 0 then
		return
	end
	local task = table.remove(S.tasks, 1)
	if task ~= nil then
		task()
	end
end

M.drain = drain

local function beginWork(phase: string): ()
	S.busy = true
	S.phase = phase
	S.error = nil
	publishStatus()
end

M.beginWork = beginWork

local function finishWork(): ()
	S.busy = false
	S.phase = "idle"
	publishStatus()
	drain()
end

M.finishWork = finishWork

return M
