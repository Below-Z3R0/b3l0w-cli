--!strict
-- Bar widget: glyph fijo + tooltip con el estado del backend. El click abre el
-- panel; el derecho abre los ajustes del plugin.

local keys = require("./lib/keys.luau")
local prefs = require("./lib/prefs.luau")

local T = noctalia.tr
local PLUGIN = keys.id
local KEY = keys.snapshot
local S = { snapshot = nil :: any }

local function data(): { [string]: any }
	local cached = S.snapshot
	if type(cached) == "table" then return cached end
	local value = noctalia.state.get(KEY)
	return type(value) == "table" and value or {}
end

local function paint(): ()
	local backend = data().backend
	local ready = type(backend) == "table" and backend.available == true
	barWidget.setGlyph("settings")
	barWidget.setText("")
	if prefs.showStatus() then
		local state = if ready then "home.status.ready" else "home.status.missing"
		barWidget.setTooltip(T("widget.tooltip") .. " · " .. T(state))
	else
		barWidget.setTooltip(T("widget.tooltip"))
	end
end

function onClick(): ()
	noctalia.togglePanel(PLUGIN .. ":panel")
end

function onRightClick(): ()
	noctalia.openSettings()
end

-- El host reinicia el widget ante un cambio de setting: repintar sin esperar
-- el proximo publish.
function onConfigChanged(): ()
	paint()
end

noctalia.state.watch(KEY, function(value: any)
	S.snapshot = value
	paint()
end)

paint()
