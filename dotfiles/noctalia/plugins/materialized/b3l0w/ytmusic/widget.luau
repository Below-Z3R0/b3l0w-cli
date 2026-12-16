--!strict
-- Widget de barra: icono de YouTube Music + (opcional) el título que suena.
-- Click abre el panel que corresponda a `panel_mode`; el medio pausa y el
-- derecho pasa de tema (el manifest libera los dos botones con "none").

local prefs = require("./lib/prefs.luau")
local keys = require("./lib/keys.luau")
local nonce = require("./lib/nonce.luau")

local PLAYER_KEY = keys.state.player
local PLUGIN = "b3l0w/ytmusic"
local REQUEST_KEY = keys.state.request

local SNAP = { player = nil :: any }
local counter = 0

local function playerTable(): { [string]: any }
	local cached = SNAP.player
	if type(cached) == "table" then
		return cached
	end
	local value = noctalia.state.get(PLAYER_KEY)
	return type(value) == "table" and value or {}
end

local function glyphName(): string
	local value = noctalia.getConfig("glyph")
	if type(value) == "string" and value ~= "" then
		return value
	end
	return "brand-youtube"
end

-- El widget no puede lanzar procesos: publica un request y el service hace el
-- trabajo. El nonce usa reloj de pared + entry + contador; `os.clock()` es
-- tiempo de CPU y dos superficies pueden colisionar con el panel quieto.
local function send(action: string): ()
	counter += 1
	noctalia.state.set(REQUEST_KEY, {
		action = action,
		nonce = nonce.next("w", counter),
	})
end

local function paint(): ()
	local player = playerTable()
	barWidget.setGlyph(glyphName())
	local title = tostring(player.title or "")
	local playing = player.playing == true
	local paused = player.paused == true

	if not prefs.show_label() then
		barWidget.setText("")
	elseif title ~= "" then
		local texto = title
		if #texto > 28 then
			texto = string.sub(texto, 1, 27) .. "…"
		end
		barWidget.setText((if paused then "⏸ " else "") .. texto)
	else
		barWidget.setText("")
	end

	local parts: { string } = { "YouTube Music" }
	if title ~= "" then
		local artist = tostring(player.artist or "")
		table.insert(parts, if artist ~= "" then title .. " — " .. artist else title)
	end
	if paused then
		table.insert(parts, noctalia.tr("widget.paused"))
	elseif not playing then
		table.insert(parts, noctalia.tr("widget.stopped"))
	end
	barWidget.setTooltip(table.concat(parts, " · "))
end

function onClick(): ()
	noctalia.openPanel(prefs.panel_id(PLUGIN))
end

function onMiddleClick(): ()
	send("pause")
end

function onRightClick(): ()
	send("next")
end

noctalia.state.watch(PLAYER_KEY, function(value: any)
	SNAP.player = value
	paint()
end)

paint()
