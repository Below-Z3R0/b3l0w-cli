--!strict
-- Requests del panel: la tabla de acciones, el dispatch con dedupe por nonce
-- y la apertura de pantallas por IPC.
--
-- Movido de `service.luau` sin cambios de lógica: el cuerpo de cada función
-- es el mismo; sólo cambia el prefijo (`state.`, `feeds.`, `playback.`).

local state = require("./state.luau")
local feeds = require("./feeds.luau")
local playback = require("./playback.luau")

local M = {}

local S = state.S

-- ── requests del panel ───────────────────────────────────────────────

local ACTIONS: { [string]: (any) -> () } = {
	home = function()
		feeds.fetch("home")
	end,
	charts = function()
		feeds.fetch("charts")
	end,
	search = function(req: any)
		-- Sin texto nuevo se reusa la última consulta: el botón de refrescar del
		-- panel no manda query y un "falta la consulta" sería un error falso.
		local query = tostring(req.query or "")
		if query == "" and type(S.feeds.search) == "table" then
			query = tostring(S.feeds.search.query or "")
		end
		if query == "" then
			return
		end
		feeds.fetch("search", query)
	end,
	more = function(req: any)
		local kind = tostring(req.kind or "home")
		if kind ~= "home" and kind ~= "charts" and kind ~= "search" then
			return
		end
		feeds.fetch(kind, tostring(req.query or ""), tostring(req.continuation or ""))
	end,
	play_item = function(req: any)
		if type(req.item) == "table" and tostring(req.item.videoId or "") ~= "" then
			playback.startRadio(tostring(req.item.videoId), req.item)
		end
	end,
	radio = function(req: any)
		playback.startRadio(tostring(req.videoId or ""), req.item)
	end,
	next = function()
		playback.step("next")
	end,
	prev = function()
		playback.step("prev")
	end,
	pause = function()
		playback.togglePause()
	end,
	stop = function()
		playback.stopPlayback()
	end,
	shuffle = function()
		playback.shuffleQueue()
	end,
	seek = function(req: any)
		playback.seekTo(tonumber(req.seconds) or 0)
	end,
	queue = function()
		state.publishQueue()
	end,
	status = function()
		state.publishStatus()
		state.publishPlayer(S.player)
		state.publishQueue()
		if type(S.feeds.home) == "table" then
			state.publishFeed("home", S.feeds.home)
		end
		if type(S.feeds.charts) == "table" then
			state.publishFeed("charts", S.feeds.charts)
		end
		if type(S.feeds.search) == "table" then
			state.publishFeed("search", S.feeds.search)
		end
	end,
	screen = function(req: any)
		-- Permite abrir una pantalla por IPC y así probar el panel sin clickear.
		state.publishScreen(req)
	end,
}

local function handle(req: any): ()
	if type(req) ~= "table" then
		return
	end
	local nonce = tostring(req.nonce or "")
	if nonce ~= "" then
		if S.seenNonces == nil then
			S.seenNonces = {}
			S.seenNonceOrder = {}
		end
		if S.seenNonces[nonce] then
			return
		end
		S.seenNonces[nonce] = true
		table.insert(S.seenNonceOrder, nonce)
		if #S.seenNonceOrder > 32 then
			S.seenNonces[table.remove(S.seenNonceOrder, 1)] = nil
		end
	end
	local action = tostring(req.action or "")
	local handler = ACTIONS[action]
	if handler == nil then
		noctalia.log("[b3l0w-ytmusic] accion desconocida: " .. action)
		return
	end
	handler(req)
end

M.ACTIONS = ACTIONS
M.handle = handle

return M
