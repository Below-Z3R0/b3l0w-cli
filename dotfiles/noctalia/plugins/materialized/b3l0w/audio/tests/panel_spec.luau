--!nonstrict
-- Specs del PANEL modular de b3l0w/audio.
--
-- El panel es un MÓDULO (`lib/screen.luau`) que los entries publican como
-- globals. El runner lo carga con `require` sobre una copia del árbol `lib/`
-- y un stub del host: acá se prueba el árbol que `panel.render` recibe, no
-- una copia del código.
--
--   luau tests/panel_spec.luau

local fixture = require("./fixture")
local TR = require("./tr")
local screen = require("./lib/screen")

local passed, failed = 0, 0

local function check(ok, label, detail)
	if ok then
		passed += 1
		print("ok   " .. label)
	else
		failed += 1
		local extra = ""
		if detail ~= nil then
			extra = "  -> " .. tostring(detail)
		end
		print("FAIL " .. label .. extra)
	end
end

local function walk(node, fn)
	if type(node) ~= "table" then
		return
	end
	fn(node)
	for _, child in ipairs(node.children or {}) do
		walk(child, fn)
	end
end

local function find(key)
	local found
	walk(fixture.tree, function(node)
		if found == nil and node.props ~= nil and node.props.key == key then
			found = node
		end
	end)
	return found
end

local function findText(text)
	local found
	walk(fixture.tree, function(node)
		if found == nil and node.props ~= nil and node.props.text == text then
			found = node
		end
	end)
	return found
end

local function findContains(needle)
	local found
	walk(fixture.tree, function(node)
		if found == nil and node.props ~= nil and type(node.props.text) == "string"
			and string.find(node.props.text, needle, 1, true) ~= nil then
			found = node
		end
	end)
	return found
end

local function findGlyph(glyph)
	local found
	walk(fixture.tree, function(node)
		if found == nil and node.props ~= nil and node.props.glyph == glyph then
			found = node
		end
	end)
	return found
end

local function click(key)
	local node = find(key)
	check(node ~= nil, "existe " .. key)
	if node ~= nil and type(node.props.onClick) == "function" then
		node.props.onClick()
	end
	return node
end

local function last()
	return fixture.requests[#fixture.requests]
end

local function open(mode)
	fixture.requests = {}
	fixture.tree = nil
	fixture.closed = false
	screen.open({}, mode)
	return fixture.tree
end

local function interpolated(key, values)
	local text = TR[key]
	if text == nil then
		return key
	end
	for name, value in pairs(values) do
		-- El reemplazo va como función: un `%` del valor ("80%") se
		-- interpretaría como una referencia si fuera una cadena.
		text = string.gsub(text, "{" .. name .. "}", function()
			return tostring(value)
		end)
	end
	return text
end

local first = fixture.state.sinks[1]
local second = fixture.state.sinks[2]
local bt = fixture.state.sinks[3]
local source = fixture.state.sources[1]
local stream = fixture.state.streams[1]

-- ── 1. Compacto: la pantalla y la raíz ───────────────────────────────

local tree = open("compact")
check(tree ~= nil and tree.__name == "column", "el compacto entrega un árbol")
check(tree ~= nil and tree.props.width == nil and tree.props.padding == nil and tree.props.fill == nil,
	"la raíz no lleva width/padding/fill (el host inseta la superficie)")
check(findText(TR["panel.title"]) ~= nil, "el header usa el título traducido")
check(find("master-mute-sink") ~= nil, "la fila maestra dibuja la salida")
check(find("master-mute-source") ~= nil, "la fila maestra dibuja la entrada")
check(last() ~= nil and last().action == "refresh", "abrir pide un refresh")

for _, tab in ipairs({ "outputs", "inputs", "streams", "filters", "bluetooth" }) do
	check(find("tab-" .. tab) ~= nil, "existe la pestaña " .. tab)
end
local filtersTab = find("tab-filters")
check(filtersTab ~= nil and filtersTab.props.tooltip == TR["panel.filters"] .. " (3)",
	"la pestaña de filtros lleva el conteo de módulos", filtersTab ~= nil and filtersTab.props.tooltip or "sin tab")
local btTab = find("tab-bluetooth")
check(btTab ~= nil and btTab.props.tooltip == TR["panel.bt_tab"] .. " (2)",
	"la pestaña de bluetooth lleva el conteo de equipos", btTab ~= nil and btTab.props.tooltip or "sin tab")

-- ── 2. La fila maestra manda al service ──────────────────────────────

local masterSlider = find("master:sink:" .. first.name)
check(masterSlider ~= nil, "la salida maestra tiene slider")
if masterSlider ~= nil then
	masterSlider.props.onChange(0.55)
	masterSlider.props.onDragEnd()
end
check(last() ~= nil and last().action == "set_volume" and last().kind == "sink" and last().value == 55,
	"el slider maestro manda set_volume al soltar")
click("master-mute-sink")
check(last() ~= nil and last().action == "toggle_mute" and last().kind == "sink",
	"el mute maestro manda toggle_mute")

local inputSlider = find("master:source:" .. source.name)
check(inputSlider ~= nil, "la entrada maestra tiene slider")
if inputSlider ~= nil then
	inputSlider.props.onChange(0.6)
	inputSlider.props.onDragEnd()
end
check(last() ~= nil and last().action == "set_volume" and last().kind == "source" and last().value == 60,
	"el slider maestro de entrada manda set_volume")
click("master-mute-source")
check(last() ~= nil and last().action == "toggle_mute" and last().kind == "source",
	"el mute maestro de entrada manda toggle_mute")

-- ── 3. Las cards de dispositivos ─────────────────────────────────────

check(find("dev-" .. first.name) ~= nil, "Salidas dibuja la card del default")
check(find("dev-" .. second.name) ~= nil, "Salidas dibuja la segunda salida")
check(find("dev-" .. bt.name) ~= nil, "Salidas dibuja la salida bluetooth")
check(find("dev-" .. source.name) == nil, "Salidas no mezcla entradas")

click("use-" .. second.name)
check(last() ~= nil and last().action == "set_default" and last().name == second.name,
	"Use manda set_default")
click("pin-" .. first.name)
check(last() ~= nil and last().action == "pin_default" and last().name == first.name,
	"el pin manda pin_default")
click("move-" .. second.name)
check(last() ~= nil and last().action == "move_streams" and last().sink == second.name,
	"mover streams manda move_streams")

click("mute-" .. first.name)
check(last() ~= nil and last().action == "toggle_mute" and last().name == first.name,
	"el mute de la card manda toggle_mute")
local volume = find("vol:" .. first.name)
check(volume ~= nil, "la card tiene slider de volumen")
if volume ~= nil then
	volume.props.onChange(0.4)
	volume.props.onDragEnd()
end
check(last() ~= nil and last().action == "set_volume" and last().value == 40,
	"el volumen de la card manda set_volume")

local profileSelect = find("profile-" .. first.name)
check(profileSelect ~= nil, "la card tiene selector de perfil")
if profileSelect ~= nil then
	profileSelect.props.onChange(1)
end
check(last() ~= nil and last().action == "set_profile" and last().profile == first.profiles[2].name
	and last().card == first.cardName, "el selector de perfil manda set_profile")

local codecSelect = find("codec-" .. bt.name)
check(codecSelect ~= nil, "la card bluetooth tiene selector de códec")
if codecSelect ~= nil then
	codecSelect.props.onChange(1)
end
check(last() ~= nil and last().action == "set_codec" and last().profile == bt.codecs[2].name
	and last().card == bt.cardName, "el selector de códec manda set_codec")

check(findText(interpolated("panel.rate", { rate = "48000" })) ~= nil,
	"la card muestra el sample rate real")
check(findContains(interpolated("panel.battery", { percent = "80%" })) ~= nil,
	"la card bluetooth muestra la batería")

-- ── 4. La barra de perfiles de audio ─────────────────────────────────

check(find("profile-music") ~= nil and find("profile-telephony") ~= nil and find("profile-hires") ~= nil,
	"la barra tiene los tres perfiles")
click("profile-hires")
check(last() ~= nil and last().action == "apply_profile" and last().profile == "hires",
	"el perfil Hi-Res manda apply_profile")

-- ── 5. Las cinco vistas ──────────────────────────────────────────────

click("tab-inputs")
check(find("dev-" .. source.name) ~= nil, "Entradas lista la card del default")

click("tab-streams")
check(find("stream-" .. stream.id) ~= nil, "Streams lista lo que está sonando")
local streamSink = find("stream-sink-" .. stream.id)
check(streamSink ~= nil, "el stream tiene selector de salida")
if streamSink ~= nil then
	streamSink.props.onChange(1)
end
check(last() ~= nil and last().action == "move_stream" and last().stream == stream.id
	and last().sink == second.name, "mover el stream manda move_stream")
local streamVolume = find("stream-vol-" .. stream.id)
check(streamVolume ~= nil, "el stream tiene slider de volumen")
if streamVolume ~= nil then
	streamVolume.props.onChange(0.4)
	streamVolume.props.onDragEnd()
end
check(last() ~= nil and last().action == "set_stream_volume" and last().value == 40,
	"el volumen del stream manda set_stream_volume")

click("tab-filters")
check(find("mod-" .. fixture.state.modules[1].id) ~= nil, "Filtros lista el módulo")
click("mod-" .. fixture.state.modules[1].id)
check(last() ~= nil and last().action == "set_module" and last().id == fixture.state.modules[1].id
	and last().value == true, "el módulo manda set_module con el valor nuevo")

click("tab-bluetooth")
check(find("bt-" .. fixture.state.btList[1].mac) ~= nil, "Bluetooth lista el equipo conectado")
click("bt-" .. fixture.state.btList[1].mac)
check(last() ~= nil and last().action == "bt_disconnect" and last().mac == fixture.state.btList[1].mac,
	"el equipo conectado manda bt_disconnect")
click("bt-" .. fixture.state.btList[2].mac)
check(last() ~= nil and last().action == "bt_connect" and last().mac == fixture.state.btList[2].mac,
	"el equipo pareado manda bt_connect")

-- ── 6. Acciones globales ─────────────────────────────────────────────

click("tab-outputs")
click("mute-all")
check(last() ~= nil and last().action == "mute_all" and last().muted == true,
	"mute-all manda mute_all")
click("cycle")
check(last() ~= nil and last().action == "cycle_output", "cycle manda cycle_output")
click("tab-inputs")
click("cycle")
check(last() ~= nil and last().action == "cycle_input", "cycle en Entradas manda cycle_input")

-- ── 7. Vista avanzada: canales y balance ─────────────────────────────

fixture.config.show_advanced = true
open("compact")
local channel = find("ch:" .. first.name .. ":1")
check(channel ~= nil, "con show_advanced aparece el canal 1")
if channel ~= nil then
	channel.props.onChange(0.5)
	channel.props.onDragEnd()
end
check(last() ~= nil and last().action == "set_channel_volume" and last().channel == 1
	and last().value == 50, "el canal manda set_channel_volume en porcentaje")
local balance = find("bal:" .. first.name)
check(balance ~= nil, "con show_advanced aparece el balance")
if balance ~= nil then
	balance.props.onChange(0.3)
	balance.props.onDragEnd()
end
check(last() ~= nil and last().action == "set_balance" and math.abs(last().value - 0.3) < 0.001,
	"el balance manda set_balance")
fixture.config.show_advanced = false

-- ── 8. El flotante ───────────────────────────────────────────────────

open("float")
local floatTab = find("tab-outputs")
check(floatTab ~= nil and floatTab.props.text == TR["panel.outputs"] .. " (3)",
	"en el flotante el tab muestra nombre y conteo", floatTab ~= nil and floatTab.props.text or "sin tab")
check(find("master-mute-sink") ~= nil and find("master-mute-source") ~= nil,
	"el flotante conserva la fila maestra")
check(find("profile-hires") ~= nil, "el flotante conserva la barra de perfiles")
check(findText(interpolated("panel.rate", { rate = "48000" })) ~= nil,
	"el flotante conserva el sample rate")

-- ── 9. Props del host y glifos ───────────────────────────────────────

local CONOCIDAS = {
	column = { width = true, height = true, flexGrow = true, opacity = true, visible = true, gap = true,
		padding = true, paddingH = true, paddingV = true, align = true, justify = true, fill = true,
		radius = true, border = true, borderWidth = true, minWidth = true, minHeight = true,
		onClick = true, onHover = true, tooltip = true, key = true },
	row = { width = true, height = true, flexGrow = true, opacity = true, visible = true, gap = true,
		padding = true, paddingH = true, paddingV = true, align = true, justify = true, fill = true,
		radius = true, border = true, borderWidth = true, minWidth = true, minHeight = true,
		onClick = true, onHover = true, tooltip = true, key = true },
	label = { width = true, height = true, flexGrow = true, opacity = true, visible = true, text = true,
		fontSize = true, color = true, fontWeight = true, maxWidth = true, maxLines = true,
		textAlign = true, fontFamily = true, baseline = true },
	button = { width = true, height = true, flexGrow = true, opacity = true, visible = true, text = true,
		glyph = true, variant = true, enabled = true, tooltip = true, onClick = true, controlSize = true,
		selected = true, key = true },
	select = { width = true, height = true, flexGrow = true, opacity = true, visible = true,
		options = true, selectedIndex = true, enabled = true, placeholder = true, onChange = true,
		controlSize = true, key = true },
	slider = { width = true, height = true, flexGrow = true, opacity = true, visible = true, min = true,
		max = true, step = true, value = true, onChange = true, onDragEnd = true, enabled = true, key = true },
	scroll = { width = true, height = true, flexGrow = true, opacity = true, visible = true, fill = true,
		radius = true, border = true, borderWidth = true, gap = true, padding = true, paddingH = true,
		paddingV = true, align = true, justify = true, stickToBottom = true, onScroll = true,
		scrollToBottomRev = true, revealKey = true, key = true },
	glyph = { width = true, height = true, flexGrow = true, opacity = true, visible = true, name = true,
		size = true, color = true },
}

local desconocidas = {}
for _, node in ipairs((function()
	local out = {}
	walk(fixture.tree, function(n) table.insert(out, n) end)
	return out
end)()) do
	local permitidas = CONOCIDAS[node.__name]
	if permitidas ~= nil then
		for prop in pairs(node.props) do
			if permitidas[prop] ~= true then
				desconocidas[#desconocidas + 1] = node.__name .. "." .. prop
			end
		end
	end
end
check(#desconocidas == 0, "ningún nodo usa una prop que el host no tiene",
	table.concat(desconocidas, ", "))

local GLIFOS_OK = {
	volume2 = true, volumex = true, microphone = true, music = true, headphones = true,
	bluetooth = true, bluetoothoff = true, refresh = true, settings = true, close = true,
	chevronleft = true, chevronright = true, cornerdownright = true, info = true,
	alerttriangle = true, alertcircle = true, arrowsshuffle = true, pinnedoff = true,
	pin = true, filter = true, loader = true, inbox = true,
}
local glifosInvalidos = {}
for _, node in ipairs((function()
	local out = {}
	walk(fixture.tree, function(n) table.insert(out, n) end)
	return out
end)()) do
	local glyph = node.props.glyph or (node.__name == "glyph" and node.props.name or nil)
	if type(glyph) == "string" then
		local limpio = string.gsub(glyph, "-", "")
		if not GLIFOS_OK[limpio] then
			glifosInvalidos[#glifosInvalidos + 1] = glyph
		end
	end
end
check(#glifosInvalidos == 0, "todos los glifos existen en Tabler",
	table.concat(glifosInvalidos, ", "))

local scroll = find("body-outputs") or find("body-outputs")
check(scroll ~= nil, "el cuerpo tiene scroll")
if scroll ~= nil then
	check(scroll.props.flexGrow == 1, "el scroll se lleva el alto restante (flexGrow)")
	check(scroll.props.height == nil, "el scroll no fija alto numérico")
end

-- ── 10. Cerrar, error y vacío ────────────────────────────────────────

fixture.settings["shell.show_close_buttons"] = true
open("float")
local closeButton = findGlyph("close")
check(closeButton ~= nil, "el botón de cerrar está visible")
if closeButton ~= nil then
	closeButton.props.onClick()
end
check(fixture.closed == true, "cerrar llama a panel.close")

fixture.settings["shell.show_close_buttons"] = false
open("compact")
check(findGlyph("close") == nil, "show_close_buttons=false oculta el cerrar")

fixture.state.err = "boom"
fixture.handler(fixture.state)
check(findText("boom") ~= nil, "el error del backend se ve en el header")
fixture.state.err = nil

fixture.state.sinks = {}
fixture.handler(fixture.state)
check(findText(TR["panel.no_outputs"]) ~= nil, "Salidas muestra el estado vacío")

print(("\n%d ok, %d fallos"):format(passed, failed))
if failed > 0 then
	error("faltan checks")
end
