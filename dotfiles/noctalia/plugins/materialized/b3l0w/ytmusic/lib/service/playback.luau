--!strict
-- Dominio reproducción del service: play/radio/step/pause/stop/shuffle/seek y
-- el refresco del estado del player.
--
-- Movido de `service.luau` sin cambios de lógica: el cuerpo de cada función
-- es el mismo; sólo cambia el prefijo (`state.`).
--
-- Los callbacks del CLI que recibían el estado del player lo llaman `snapshot`
-- acá: `state` es el módulo de estado y no se puede dejar sombreado.

local cli = require("../cli.luau")
local state = require("./state.luau")

local M = {}

local S = state.S

-- ── reproducción ─────────────────────────────────────────────────────

local function playSong(song: any): ()
	if type(song) ~= "table" or tostring(song.videoId or "") == "" then
		return
	end
	local args: { string } = { "play", tostring(song.videoId), "--json" }
	if tostring(song.title or "") ~= "" then
		table.insert(args, "--title")
		table.insert(args, tostring(song.title))
	end
	if tostring(song.artist or "") ~= "" then
		table.insert(args, "--artist")
		table.insert(args, tostring(song.artist))
	end
	if tostring(song.duration or "") ~= "" then
		table.insert(args, "--duration")
		table.insert(args, tostring(song.duration))
	end
	if S.session ~= "" then
		table.insert(args, "--session")
		table.insert(args, S.session)
	end
	state.append(args, state.dataArgs(false))
	cli.json("ytmusic", args, function(snapshot: any, err: string?)
		if err then
			S.error = "play: " .. err
			state.publishStatus()
			noctalia.notifyError("YouTube Music", err)
			return
		end
		if type(snapshot) == "table" then
			noctalia.log(string.format(
				"[b3l0w-ytmusic] play=%s titulo=%s pid=%d",
				tostring(snapshot.videoId or ""),
				string.sub(tostring(snapshot.title or ""), 1, 32),
				tonumber(snapshot.pid) or 0
			))
			-- El título real viene del CLI cuando se clickeó un feed sin metadata.
			if tostring(snapshot.title or "") == "" then
				snapshot.title = tostring(song.title or "")
			end
			state.publishPlayer(snapshot)
		end
	end)
end

local function applySession(payload: any): ()
	if type(payload) ~= "table" then
		return
	end
	local items = type(payload.queue) == "table" and payload.queue or {}
	state.rememberThumbs(items)
	S.session = tostring(payload.id or "")
	S.queue = {
		session = S.session,
		seed = tostring(payload.seed or ""),
		items = items,
		cursor = tonumber(payload.cursor) or 0,
	}
	state.publishQueue()
end

-- Arranca una radio desde un videoId, publica la cola y reproduce la semilla.
-- Esta es la diferencia con el plugin original: la música no sale de un archivo
-- local con canciones ya agregadas, sale del automix de YouTube.
local function startRadio(videoId: string, song: any): ()
	if videoId == "" then
		return
	end
	if S.busy then
		state.enqueue(function()
			startRadio(videoId, song)
		end)
		return
	end
	state.ensureDataDir()
	state.beginWork("radio")
	local args: { string } = { "radio", videoId, "--json", "--limit", "18" }
	state.append(args, state.dataArgs(true))
	cli.json("ytmusic", args, function(payload: any, err: string?)
		if err then
			S.error = "radio: " .. err
			state.finishWork()
			noctalia.notifyError("YouTube Music", err)
			return
		end
		applySession(payload)
		S.advancing = false
		state.finishWork()
		-- Se reproduce la semilla: es la primera de la cola, pero se busca por id
		-- porque YouTube a veces devuelve otra versión primero.
		local seed = song
		if type(payload) == "table" and type(payload.queue) == "table" then
			for _, item in ipairs(payload.queue) do
				if tostring(item.videoId) == videoId then
					seed = item
					break
				end
			end
		end
		playSong(seed)
	end)
end

local function step(direction: string): ()
	if S.session == "" then
		-- Sin cola: se siembra una radio desde lo que está sonando.
		S.advancing = false
		local playing = S.player or {}
		if tostring(playing.videoId or "") ~= "" then
			startRadio(tostring(playing.videoId), playing)
		end
		return
	end
	if S.busy then
		state.enqueue(function()
			step(direction)
		end)
		return
	end
	state.ensureDataDir()
	state.beginWork(direction)
	local args: { string } = { direction, "--session", S.session, "--play", "--json" }
	state.append(args, state.dataArgs(true))
	cli.json("ytmusic", args, function(payload: any, err: string?)
		S.advancing = false
		if err then
			S.error = direction .. ": " .. err
			state.finishWork()
			return
		end
		if type(payload) ~= "table" then
			state.finishWork()
			return
		end
		local queue = S.queue or { items = {}, cursor = 0 }
		queue.cursor = tonumber(payload.cursor) or queue.cursor
		queue.session = tostring(payload.session or S.session)
		state.rememberThumbs({ payload.song })
		state.publishQueue()
		if type(payload.player) == "table" then
			state.publishPlayer(payload.player)
		end
		noctalia.log(string.format(
			"[b3l0w-ytmusic] step=%s cancion=%s (%d/%d) pid=%d",
			direction,
			string.sub(tostring((payload.song or {}).title or ""), 1, 32),
			tonumber(payload.cursor) or 0,
			tonumber(payload.queueLength) or 0,
			tonumber(((payload.player or {}).pid)) or 0
		))
		state.finishWork()
	end)
end

local function togglePause(): ()
	if S.busy then
		state.enqueue(togglePause)
		return
	end
	state.ensureDataDir()
	-- El backend tiene `pause` y `resume`; el panel manda el mismo request y
	-- el service elige según el estado vivo. Sin esto, reanudar reiniciaba.
	local action = if S.player ~= nil and S.player.paused == true then "resume" else "pause"
	state.beginWork(action)
	cli.json("ytmusic", (function()
		local args: { string } = { action, "--json" }
		state.append(args, state.dataArgs(false))
		return args
	end)(), function(snapshot: any, err: string?)
		if err then
			S.error = action .. ": " .. err
		elseif type(snapshot) == "table" then
			state.publishPlayer(snapshot)
		end
		state.finishWork()
	end)
end

local function stopPlayback(): ()
	state.ensureDataDir()
	local args: { string } = { "stop", "--json" }
	state.append(args, state.dataArgs(false))
	cli.json("ytmusic", args, function(_state: any, err: string?)
		if err then
			S.error = "stop: " .. err
			state.publishStatus()
		end
		state.publishPlayer({ playing = false })
	end)
end

local function shuffleQueue(): ()
	if S.session == "" then
		return
	end
	if S.busy then
		state.enqueue(shuffleQueue)
		return
	end
	state.ensureDataDir()
	state.beginWork("shuffle")
	local args: { string } = { "shuffle", "--session", S.session, "--json" }
	state.append(args, state.dataArgs(false))
	cli.json("ytmusic", args, function(payload: any, err: string?)
		if err then
			S.error = "shuffle: " .. err
			state.finishWork()
			return
		end
		if type(payload) == "table" and S.queue ~= nil then
			S.queue.items = payload.items or S.queue.items
			S.queue.cursor = tonumber(payload.cursor) or 0
			state.publishQueue()
		end
		state.finishWork()
	end)
end

local function seekTo(seconds: number): ()
	state.ensureDataDir()
	local args: { string } = { "seek", tostring(math.max(0, math.floor(seconds))), "--json" }
	state.append(args, state.dataArgs(false))
	cli.json("ytmusic", args, function(snapshot: any, err: string?)
		if err then
			S.error = "seek: " .. err
			state.publishStatus()
			return
		end
		if type(snapshot) == "table" then
			state.publishPlayer(snapshot)
		end
	end)
end

local function refreshPlayer(): ()
	if S.dataDir == "" then
		return
	end
	local args: { string } = { "status", "--json" }
	state.append(args, state.dataArgs(false))
	cli.json("ytmusic", args, function(snapshot: any, err: string?)
		if err or type(snapshot) ~= "table" then
			return
		end
		state.publishPlayer(snapshot)
		-- Auto-avance real: cuando mpv llega al final (eof-reached) o está a un
		-- segundo del final, se pide la siguiente de la cola. Sin esto la radio
		-- se queda muda al terminar cada tema.
		local position = tonumber(snapshot.position) or 0
		local duration = tonumber(snapshot.duration) or 0
		if S.advancing then
			return
		end
		if snapshot.ended == true or (duration > 5 and position >= duration - 1 and snapshot.paused ~= true) then
			S.advancing = true
			step("next")
		end
	end)
end

M.playSong = playSong
M.applySession = applySession
M.startRadio = startRadio
M.step = step
M.togglePause = togglePause
M.stopPlayback = stopPlayback
M.shuffleQueue = shuffleQueue
M.seekTo = seekTo
M.refreshPlayer = refreshPlayer

return M
