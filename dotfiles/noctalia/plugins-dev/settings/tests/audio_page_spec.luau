--!nocheck
-- Spec de la pagina de Audio (P3): la 13.ª tarjeta de la home, las tres
-- secciones (Dispositivos, Codecs, EasyEffects) y los pedidos que publica.
--
-- El panel NO lanza procesos: cada control publica un pedido por
-- `keys.request` y el service es el que los ejecuta.

local ok = 0
local fallas = 0

local function check(nombre, cond, detalle)
	if cond then
		ok += 1
		return
	end
	fallas += 1
	print("FALLA: " .. nombre .. (detalle ~= nil and (" — " .. tostring(detalle)) or ""))
end

local function walk(node, visit)
	if type(node) ~= "table" then return end
	visit(node)
	for _, child in ipairs(node.children or {}) do
		walk(child, visit)
	end
end

local function nodesWhere(pred)
	local out = {}
	walk(captured.tree, function(node)
		if pred(node) then table.insert(out, node) end
	end)
	return out
end

local function hasText(text)
	return #nodesWhere(function(node) return node.props and node.props.text == text end) > 0
end

local function hasTextContaining(fragment)
	return #nodesWhere(function(node)
		local text = node.props and node.props.text
		return type(text) == "string" and string.find(text, fragment, 1, true) ~= nil
	end) > 0
end

local function byKey(key)
	return nodesWhere(function(node) return node.props and node.props.key == key end)
end

local function cards()
	return nodesWhere(function(node)
		local key = node.props and node.props.key
		return type(key) == "string" and string.sub(key, 1, 5) == "card:"
	end)
end

local function lastRequest()
	local out = nil
	for _, item in ipairs(sent) do
		if item.key == keys.request then out = item.value end
	end
	return out
end

local function requestsOf(action)
	local out = {}
	for _, item in ipairs(sent) do
		if item.key == keys.request and item.value.action == action then
			table.insert(out, item.value)
		end
	end
	return out
end

-- ── 1. el estado sembrado ───────────────────────────────────────────────────

values[keys.snapshot] = {
	backend = { available = true, version = "0.1.0", noctalia = { available = true }, umbriel = { available = true } },
	updatedAt = 0,
}

values[keys.audio] = {
	status = "ready",
	devices = {
		sinks = {
			{ id = 59, node = "alsa_output.pci-0000_00_1f.3.analog-stereo", name = "Built-in Audio Analog Stereo", volume = 1.2, muted = false, default = true },
		},
		sources = {
			{ id = 60, node = "alsa_input.pci-0000_00_1f.3.analog-stereo", name = "Built-in Audio Analog Stereo", volume = 0.28, muted = true, default = true },
		},
		cards = {
			{ id = 48, name = "Built-in Audio", driver = "alsa" },
		},
	},
	codecs = {
		sinks = {
			{ id = 59, node = "alsa_output.pci-0000_00_1f.3.analog-stereo", name = "Built-in Audio Analog Stereo", format = "s32le", channels = 2, rate = 48000, state = "RUNNING" },
		},
		sources = {
			{ id = 60, node = "alsa_input.pci-0000_00_1f.3.analog-stereo", name = "Built-in Audio Analog Stereo", format = "s32le", channels = 2, rate = 48000, state = "SUSPENDED" },
		},
		bluetooth = nil,
		wireplumber = { found = false, value = "", file = "", path = "/home/usuario/.config/wireplumber/wireplumber.conf.d" },
	},
	ee = {
		active = false,
		presets = { output = {}, input = {} },
		loaded = { input = "", output = "" },
		bypass = "unknown",
	},
	updatedAt = 0,
}

-- ── 2. la 13.ª tarjeta ──────────────────────────────────────────────────────

screen.open({}, "float")
check("la home dibuja 13 tarjetas", #cards() == 13, #cards())

local audioCard
for _, node in ipairs(cards()) do
	if node.props.key == "card:audio" then audioCard = node end
end
check("la home tiene la tarjeta de Audio", audioCard ~= nil)
local function glyphsIn(node, out)
	if type(node) ~= "table" then return end
	if node.__name == "glyph" and node.props and node.props.name == "headset" then
		table.insert(out, node)
	end
	for _, child in ipairs(node.children or {}) do glyphsIn(child, out) end
end
local iconos = {}
if audioCard ~= nil then glyphsIn(audioCard, iconos) end
check("la tarjeta de Audio tiene su icono", #iconos == 1, #iconos)

-- El click abre la pagina local: publica un pedido, no lanza procesos.
local antes = #sent
audioCard.props.onClick()
check("el click de Audio publica un pedido", #sent == antes + 1, #sent - antes)
local pedido = lastRequest()
check("el pedido es audio", pedido ~= nil and pedido.action == "audio", pedido and pedido.action)
check("el pedido lleva nonce", pedido ~= nil and type(pedido.nonce) == "string" and pedido.nonce ~= "")
check("la pagina de Audio se dibuja", hasText("audio.title"))
check("la pagina tiene las tres pestanas", hasText("audio.tab.devices") and hasText("audio.tab.codecs")
	and hasText("audio.tab.easyeffects"))

-- ── 3. la seccion de dispositivos ───────────────────────────────────────────

check("la seccion de dispositivos muestra el sink", hasText("Built-in Audio Analog Stereo"))
check("la seccion muestra el volumen", hasText("audio.devices.volume"))
check("la seccion marca el default", hasText("audio.devices.default"))
check("la seccion marca el mute", hasText("audio.devices.muted"))
check("la seccion muestra el hardware", hasText("alsa"))

-- El boton de volumen sube 5 %: el pedido lleva el valor absoluto.
local up = byKey("aud:vol:up:sinks:59")
check("hay un boton de volumen", #up == 1, #up)
up[1].props.onClick()
local volReqs = requestsOf("audio-set")
local volReq = volReqs[#volReqs]
check("el volumen se pide por audio-set", volReq ~= nil and volReq.op == "volume", volReq and volReq.op)
check("el volumen que se pide es 1.25", volReq ~= nil and volReq.value == 1.25, volReq and volReq.value)
check("el volumen lleva el id del dispositivo", volReq ~= nil and volReq.id == 59, volReq and volReq.id)

local down = byKey("aud:vol:down:sources:60")
check("hay un boton de bajar volumen", #down == 1, #down)
down[1].props.onClick()
volReqs = requestsOf("audio-set")
volReq = volReqs[#volReqs]
check("bajar el volumen pide 0.23", volReq ~= nil and volReq.value == 0.23, volReq and volReq.value)

-- El mute publica el estado pedido (el source esta muteado: se desmutea).
local mute = byKey("aud:mute:sources:60")
check("hay un boton de mute", #mute == 1, #mute)
mute[1].props.onClick()
volReqs = requestsOf("audio-set")
volReq = volReqs[#volReqs]
check("el mute se pide por audio-set", volReq ~= nil and volReq.op == "mute", volReq and volReq.op)
check("el mute pide desmutear", volReq ~= nil and volReq.value == false, volReq and volReq.value)

-- ── 4. la seccion de codecs ─────────────────────────────────────────────────

-- Se cambia de pestana.
local tabCodecs = byKey("aud:tab:codecs")
check("hay una pestana de codecs", #tabCodecs == 1, #tabCodecs)
tabCodecs[1].props.onClick()
check("la seccion de codecs se dibuja", hasText("audio.codecs.title"))
check("la seccion muestra el formato", hasText("s32le"))
check("la seccion muestra el rate", hasTextContaining("48000"))
check("la seccion muestra el estado del codec mapeado a i18n", hasText("audio.codec.state.running"))
check("la pagina de audio tiene paginador del cuerpo", byKey("aud:pager")[1] ~= nil)
check("sin bluetooth se avisa", hasText("audio.codecs.btNone"))
check("la preferencia de WirePlumber se muestra", hasText("audio.codecs.wp"))
check("la preferencia se marca como solo lectura", hasText("audio.codecs.wpReadOnly"))
check("la ruta de la config se muestra", hasText("audio.codecs.wpPath"))

-- ── 5. la seccion de easyeffects ───────────────────────────────────────────

local tabEE = byKey("aud:tab:easyeffects")
check("hay una pestana de easyeffects", #tabEE == 1, #tabEE)
tabEE[1].props.onClick()
check("la seccion de easyeffects se dibuja", hasText("audio.ee.title"))
check("con EasyEffects apagado se avisa", hasText("audio.ee.hint"))
check("se muestra el estado apagado", hasText("audio.ee.state.off"))
check("se muestra el bypass", hasText("audio.ee.bypassLabel"))

-- Con EasyEffects apagado el bypass esta deshabilitado y no se pide: el CLI cuelga.
local bypass = byKey("aud:ee:bypass")
check("hay un boton de bypass", #bypass == 1, #bypass)
check("el bypass se deshabilita con EasyEffects apagado", bypass[1].props.enabled == false)
check("el bypass apagado explica que hay que encender EasyEffects", bypass[1].props.tooltip == "audio.ee.disabledHint", bypass[1].props.tooltip)
local antesBypass = #requestsOf("ee-bypass")
bypass[1].props.onClick()
check("con EasyEffects apagado el bypass no se pide", #requestsOf("ee-bypass") == antesBypass,
	#requestsOf("ee-bypass") - antesBypass)

-- ── 6. EasyEffects vivo ────────────────────────────────────────────────────

values[keys.audio].ee = {
	active = true,
	presets = { output = { "BAD" }, input = { "Voice" } },
	loaded = { input = "Voice", output = "BAD" },
	bypass = "off",
}
fire(keys.audio, values[keys.audio])
check("con EasyEffects vivo se ve el preset cargado", hasTextContaining("BAD"))
check("se ve el preset de salida", hasText("audio.ee.output"))
check("se ve el preset de entrada", hasText("audio.ee.input"))
check("se ve el boton de cargar", #byKey("aud:ee:load:output:BAD") == 1)
check("el bypass desactivado se ve", hasText("audio.ee.bypass.off"))
check("con EasyEffects vivo el boton de carga se habilita", byKey("aud:ee:load:output:BAD")[1].props.enabled == true)
local liveBypass = byKey("aud:ee:bypass")[1]
local liveBefore = #requestsOf("ee-bypass")
liveBypass.props.onClick()
check("con EasyEffects vivo el bypass se pide", #requestsOf("ee-bypass") == liveBefore + 1)

local load = byKey("aud:ee:load:output:BAD")
load[1].props.onClick()
local presetReqs = requestsOf("ee-preset")
local presetReq = presetReqs[#presetReqs]
check("cargar un preset se pide por ee-preset", presetReq ~= nil, presetReq)
check("el preset que se pide es BAD", presetReq ~= nil and presetReq.name == "BAD", presetReq and presetReq.name)
check("el tipo de preset se pide", presetReq ~= nil and presetReq.kind == "output", presetReq and presetReq.kind)

-- ── 7. la navegacion y el Escape ────────────────────────────────────────────

-- El Escape (el boton de volver) vuelve a la home.
local back = byKey("aud:back")
check("la pagina tiene volver", #back == 1, #back)
back[1].props.onClick()
check("volver repinta la home", hasText("home.card.kitty.title"))

-- ── 8. el error se muestra ──────────────────────────────────────────────────

-- El service publica el error: el panel lo muestra como chip. La pagina
-- tiene que estar abierta (el watcher solo repinta si lo esta).
local audioCard2
for _, node in ipairs(cards()) do
	if node.props.key == "card:audio" then audioCard2 = node end
end
audioCard2.props.onClick()
fire(keys.audio, { status = "ready", error = "audio.error.inactive", updatedAt = 1 })
check("el error se dibuja como chip", hasText("audio.error.inactive"))

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
