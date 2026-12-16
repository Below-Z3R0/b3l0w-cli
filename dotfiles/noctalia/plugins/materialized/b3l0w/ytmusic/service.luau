--!strict
-- Service de b3l0w/ytmusic: cableado y ciclo de vida.
--
-- El fetch real (innertube) y la reproducción (mpv) viven en el binario
-- `b3l0w ytmusic`: acá sólo se piden feeds y se publican. Parsear el JSON de
-- YouTube en este callback (1 MB, ~5000 nodos) revienta el presupuesto de
-- 25 ms y el host deshabilita el plugin a los tres timeouts.
--
-- Este archivo sólo cablea: el estado y los publishers viven en
-- `lib/service/state.luau`, los feeds en `lib/service/feeds.luau`, la
-- reproducción en `lib/service/playback.luau` y los requests del panel en
-- `lib/service/actions.luau`.

local keys = require("./lib/keys.luau")
local state = require("./lib/service/state.luau")
local feeds = require("./lib/service/feeds.luau")
local playback = require("./lib/service/playback.luau")
local actions = require("./lib/service/actions.luau")

local REQUEST_KEY = keys.state.request

noctalia.state.watch(REQUEST_KEY, actions.handle)

-- ── ciclo de vida ────────────────────────────────────────────────────


function update(): ()
	-- El polling sigue siempre, no sólo cuando `playerActive` lo dice: la
	-- reproducción puede venir de un `b3l0w ytmusic play` externo (o de otra
	-- sesión) y el service tiene que enterarse o la playerbar queda en
	-- "Nothing playing" con la música sonando.
	--
	-- Cada 3 s: el `status` del backend es local (lee un JSON y consulta el
	-- socket de mpv), pero el proceso de Go tiene coste. Con 1 s el service
	-- lanzaba un binario por segundo sin motivo.
	if state.now() - state.S.playerAt < 3 then
		return
	end
	playback.refreshPlayer()
end

function onEnable(): ()
	state.ensureDataDir()
	state.publishStatus()
	state.publishQueue()
	state.publishPlayer({ playing = false })
	feeds.fetch("home")
end

function onIpc(event: string, payload: any): ()
	local req: any = nil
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
	actions.handle(req)
end

function onExit(_signal: number, reason: string?): ()
	-- Sólo se corta la música cuando el plugin se apaga de verdad: en un reload
	-- (editar un .luau) el proceso está detachado y debe seguir sonando.
	if reason == "disable" or reason == "uninstall" then
		local command = "b3l0w ytmusic stop --json"
		if state.S.dataDir ~= "" then
			command = command .. " --data-dir '" .. state.S.dataDir .. "'"
		end
		noctalia.runAsync(command)
	end
end

-- ── arranque ─────────────────────────────────────────────────────────

noctalia.setUpdateInterval(1000)
state.ensureDataDir()
state.publishStatus()
state.publishQueue()
state.publishPlayer({ playing = false })
