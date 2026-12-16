--!strict
-- Modelo puro de la pagina de Audio (P3): dispositivos, codecs y EasyEffects.
--
-- Modulo sin host: no llama al sistema ni publica nada. Aca vive el parseo
-- de lo que miden las herramientas y las validaciones que el service aplica
-- ANTES de armar un argv:
--
--   wpctl status                    -> sinks, sources, devices y default
--   pactl list sinks short          -> formato, rate y estado
--   pactl list sources short        -> idem para las entradas
--   pw-dump                         -> api.bluez5.codec (solo si hay BT)
--   easyeffects -p / -s / -b 3      -> presets, preset cargado, bypass
--
-- Formato medido (wayland-1, 2026-12-14, pipewire 1.6.12, wireplumber 0.5):
--
--   wpctl status
--     " |  *   59. Built-in Audio Analog Stereo        [vol: 1.20]"
--     " |  *   60. Built-in Audio Analog Stereo        [vol: 0.28 MUTED]"
--     " |      48. Built-in Audio                      [alsa]"
--     Settings: "0. Audio/Sink    bluez_output.27_CB_CF_69_29_1E.1"
--   wpctl list audio sinks
--     "59\talsa_output.pci-0000_00_1f.3.analog-stereo\taudio/sink\t*"
--   pactl list sinks short
--     "59\talsa_output...\tPipeWire\ts32le 2ch 48000Hz\tRUNNING"
--   easyeffects -p
--     "Output presets:" / "1\tBAD" / "No input presets."
--   easyeffects -s
--     "input: " / "output: BAD"   (con daemon)  |  "Input: " / "Output: BAD"
--   easyeffects -b 3
--     "2"   (1 = bypass activo, 2 = desactivado, 3 = preguntar)
--
-- El VOLUMEN de wpctl es un factor lineal (1.00 = 100 %). El panel lo muestra
-- como porcentaje: vol 1.20 es 120 %.
--
-- El CLI de easyeffects IMPRIME su salida y despues se queda esperando al
-- daemon: con el daemon apagado cuelga (medido, `timeout 6 easyeffects -p`
-- sale con 124 y la lista ya escrita). Por eso el service SOLO lo llama
-- cuando la grafica de EasyEffects esta presente en `wpctl status`, y nunca
-- para una accion que dependa del daemon apagado.

local M = {}

-- Las tres secciones de la pagina.
M.SECTIONS = {
	{ id = "devices", titleKey = "audio.tab.devices" },
	{ id = "codecs", titleKey = "audio.tab.codecs" },
	{ id = "easyeffects", titleKey = "audio.tab.easyeffects" },
}

-- La seccion del panel por id (para el deep link por IPC).
function M.section(id: any): any?
	if type(id) ~= "string" then return nil end
	for _, item in ipairs(M.SECTIONS) do
		if item.id == id then return item end
	end
	return nil
end

-- ── wpctl status ────────────────────────────────────────────────────────────

-- El bloque "Audio" del `wpctl status`. Cada bloque arranca en una linea sin
-- sangria ("Audio", "Video", "Settings"); adentro, "Sinks:", "Sources:" y
-- "Devices:" abren una lista y "Streams:"/"Filters:" la cierran.
--
-- Devuelve `{ sinks, sources, devices, configured }`:
--   * sink/source: { id, name, volume, muted, default }
--   * device:      { id, name, driver }
--   * configured:  { index, kind, node } (el default CONFIGURADO de WP)
function M.parseStatus(text: any): any
	local out: any = { sinks = {}, sources = {}, devices = {}, configured = {} }
	if type(text) ~= "string" then return out end
	local scope = ""
	local kind = ""
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		if string.match(line, "^Audio%s*$") then
			scope = "audio"
			kind = ""
		elseif string.match(line, "^Video%s*$") then
			scope = "video"
			kind = ""
		elseif string.match(line, "^Settings%s*$") then
			scope = "settings"
			kind = ""
		elseif scope == "audio" then
			if string.find(line, "Sinks:", 1, true) then
				kind = "sink"
			elseif string.find(line, "Sources:", 1, true) then
				kind = "source"
			elseif string.find(line, "Devices:", 1, true) then
				kind = "device"
			elseif string.find(line, "Streams:", 1, true) or string.find(line, "Filters:", 1, true) then
				kind = ""
			end
			if kind == "sink" or kind == "source" then
				-- " |  *   59. Built-in Audio Analog Stereo        [vol: 1.20]"
				local head, id, name, volume, flags =
					string.match(line, "^(.-)(%d+)%.%s+(.-)%s*%[vol:%s*([%d%.]+)%s*([A-Z]*)%]")
				if id ~= nil then
					local list = out[kind == "sink" and "sinks" or "sources"]
					table.insert(list, {
						id = tonumber(id) or 0,
						name = name,
						volume = tonumber(volume) or 0,
						muted = flags == "MUTED",
						default = string.find(head, "*", 1, true) ~= nil,
					})
				end
			elseif kind == "device" then
				-- " |      48. Built-in Audio                      [alsa]"
				local _, id, name, driver =
					string.match(line, "^(.-)(%d+)%.%s+(.-)%s*%[([%w%.%-]+)%]")
				if id ~= nil then
					table.insert(out.devices, {
						id = tonumber(id) or 0,
						name = name,
						driver = driver,
					})
				end
			end
		elseif scope == "settings" then
			-- "0. Audio/Sink    bluez_output.27_CB_CF_69_1E.1"
			local _, index, kindName, node =
				string.match(line, "^(.-)(%d+)%.%s+Audio/(%a+)%s+(%S+)%s*$")
			if kindName ~= nil then
				table.insert(out.configured, {
					index = tonumber(index) or 0,
					kind = string.lower(kindName),
					node = node,
				})
			end
		end
	end
	return out
end

-- La grafica de EasyEffects en la grafica de audio: con el daemon corriendo
-- aparecen los filtros `easyeffects_sink` / `easyeffects_source`; con el
-- daemon apagado la lista de filtros esta vacia (medido).
function M.hasEasyEffects(text: any): boolean
	if type(text) ~= "string" then return false end
	return string.find(text, "easyeffects_sink", 1, true) ~= nil
		or string.find(text, "easyeffects_source", 1, true) ~= nil
end

-- Un nodo de bluetooth de audio (prefijo `bluez_`): el unico caso en el que
-- vale la pena pedir el `pw-dump` (que pesa 200 KB).
function M.isBluetoothNode(node: any): boolean
	if type(node) ~= "string" then return false end
	return string.find(node, "bluez_", 1, true) == 1
end

-- Alguno de los nodos de la lista es de bluetooth.
function M.hasBluetoothNode(list: any): boolean
	if type(list) ~= "table" then return false end
	for _, row in ipairs(list) do
		if M.isBluetoothNode(row.node) then return true end
	end
	return false
end

-- ── el cruce de las tres fuentes ───────────────────────────────────────────
--
-- El id de `pactl` NO es el id de `wpctl`: son dos namespaces distintos
-- (medido: el sink real es 59 en los dos, pero un sink de prueba fue 84 en
-- `wpctl` y 258396 en `pactl`). El cruce es por NOMBRE de nodo.
--
--   `wpctl status`             -> nombre legible, volumen, mute, default
--   `wpctl list audio sinks`   -> id de wpctl + nombre de nodo
--   `pactl list sinks short`   -> nombre de nodo + formato, rate y estado
--
-- Devuelve `{ devices = { sinks, sources, cards }, codecs = { sinks, sources } }`.
function M.buildDevices(status: any, listSinks: any, listSources: any, pactlSinks: any, pactlSources: any): any
	local out: any = {
		devices = { sinks = {}, sources = {}, cards = {} },
		codecs = { sinks = {}, sources = {} },
	}
	if type(status) ~= "table" then return out end

	-- El nodo de cada id de wpctl (las dos listas comparten el id).
	local nodeOf: { [any]: string } = {}
	local defaultOf: { [any]: boolean } = {}
	for _, row in ipairs(listSinks or {}) do
		nodeOf[row.id] = row.node
		defaultOf[row.id] = row.default
	end
	for _, row in ipairs(listSources or {}) do
		nodeOf[row.id] = row.node
		defaultOf[row.id] = row.default
	end

	-- Los dispositivos: el estado de `wpctl status` mas el nodo de la lista.
	local function devicesOf(rows: any): { any }
		local outRows: { any } = {}
		for _, row in ipairs(rows or {}) do
			table.insert(outRows, {
				id = row.id,
				node = nodeOf[row.id] or "",
				name = row.name,
				volume = row.volume,
				muted = row.muted,
				default = row.default == true or defaultOf[row.id] == true,
			})
		end
		return outRows
	end
	out.devices.sinks = devicesOf(status.sinks)
	out.devices.sources = devicesOf(status.sources)
	out.devices.cards = status.devices or {}

	-- Los codecs: el formato, el rate y el estado de `pactl`, cruzados con
	-- el nombre legible por el nodo.
	local function codecsOf(rows: any, pactlRows: any): { any }
		local outRows: { any } = {}
		for _, row in ipairs(pactlRows or {}) do
			local name = ""
			local id = nil
			for _, device in ipairs(rows or {}) do
				if nodeOf[device.id] == row.node then
					name = device.name
					id = device.id
					break
				end
			end
			table.insert(outRows, {
				id = id,
				node = row.node,
				name = name,
				format = row.format,
				channels = row.channels,
				rate = row.rate,
				state = row.state,
			})
		end
		return outRows
	end
	out.codecs.sinks = codecsOf(status.sinks, pactlSinks)
	out.codecs.sources = codecsOf(status.sources, pactlSources)
	return out
end

-- ── wpctl list audio sinks|sources ──────────────────────────────────────────

-- "59\talsa_output.pci-0000_00_1f.3.analog-stereo\taudio/sink\t*"
-- El `*` marca el default. Devuelve una lista de
-- { id, node, kind, default }.
function M.parseWpctlList(text: any): { any }
	local out: { any } = {}
	if type(text) ~= "string" then return out end
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		local id, node, kind, flags = string.match(line, "^(%d+)%s+(%S+)%s+(%S+)%s*(.*)$")
		if id ~= nil then
			table.insert(out, {
				id = tonumber(id) or 0,
				node = node,
				kind = kind,
				default = string.find(flags, "*", 1, true) ~= nil,
			})
		end
	end
	return out
end

-- ── pactl list sinks|sources short ──────────────────────────────────────────

-- "59\talsa_output...\tPipeWire\ts32le 2ch 48000Hz\tRUNNING"
-- Devuelve una lista de
-- { id, node, driver, format, channels, rate, state }.
function M.parsePactlShort(text: any): { any }
	local out: { any } = {}
	if type(text) ~= "string" then return out end
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		-- El spec de muestra tiene ESPACIOS ("s32le 2ch 48000Hz"): el estado
		-- es el ultimo token y el spec es todo lo que queda antes.
		local id, node, driver, spec, state =
			string.match(line, "^(%d+)%s+(%S+)%s+(%S+)%s+(.+%S)%s+(%S+)%s*$")
		if id ~= nil then
			local format, channels, rate = string.match(spec, "^(%S+)%s+(%d+)ch%s+(%d+)Hz$")
			table.insert(out, {
				id = tonumber(id) or 0,
				node = node,
				driver = driver,
				format = format or spec,
				channels = tonumber(channels or "") or 0,
				rate = tonumber(rate or "") or 0,
				state = state,
			})
		end
	end
	return out
end

-- Un dispositivo de la lista por id.
function M.findById(list: { any }, id: any): any?
	local wanted = tonumber(id)
	if wanted == nil then return nil end
	for _, row in ipairs(list) do
		if row.id == wanted then return row end
	end
	return nil
end

-- ── pw-dump: codec de bluetooth ─────────────────────────────────────────────

-- El codec de bluetooth (`api.bluez5.codec`) aparece como prop de un nodo
-- bluez. El service pasa el texto crudo (200 KB de JSON): se busca el patron
-- en vez de decodificar todo el dump (el dump completo en un callback es
-- caro; ver `references/ipc-and-services.md`).
function M.parseBluezCodec(text: any): any?
	if type(text) ~= "string" then return nil end
	local at = string.find(text, '"api%.bluez5%.codec"', 1)
	if at == nil then return nil end
	local codec = string.match(text, '"api%.bluez5%.codec"%s*:%s*"([^"]*)"')
	if codec == nil then return nil end
	-- El nodo es el "node.name" mas cercano que aparece ANTES del codec.
	local before = string.sub(text, 1, at - 1)
	local node = ""
	for name in string.gmatch(before, '"node%.name"%s*:%s*"([^"]*)"') do node = name end
	return { codec = codec, node = node }
end

-- ── easyeffects ─────────────────────────────────────────────────────────────

-- `easyeffects -p`:
--   Output presets:
--   1	BAD
--
--   No input presets.
function M.parsePresets(text: any): any
	local out: any = { input = {}, output = {} }
	if type(text) ~= "string" then return out end
	local kind = ""
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		if string.find(line, "Output presets", 1, true) then
			kind = "output"
		elseif string.find(line, "Input presets", 1, true) then
			kind = "input"
		elseif kind ~= "" then
			local index, name = string.match(line, "^(%d+)%s+(.+)$")
			if index ~= nil and name ~= nil then
				table.insert(out[kind], name)
			elseif string.match(line, "^No ") then
				kind = ""
			end
		end
	end
	return out
end

-- `easyeffects -s`: "input: " / "output: BAD" (con daemon) o "Input: " /
-- "Output: BAD" (sin daemon). La clave se pasa a minuscula: el daemon
-- escribe en minuscula y el arranque en mayuscula.
function M.parseLastPresets(text: any): any
	local out: any = { input = "", output = "" }
	if type(text) ~= "string" then return out end
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		local kind, value = string.match(line, "^(%a+):%s*(.*)$")
		if kind ~= nil then
			local key = string.lower(kind)
			if key == "input" or key == "output" then out[key] = value end
		end
	end
	return out
end

-- `easyeffects -b 3` (pregunta el estado del bypass global): "1" = bypass
-- activo, "2" = desactivado. Con el daemon apagado no contesta.
function M.parseBypass(text: any): string
	if type(text) ~= "string" then return "unknown" end
	local value = string.match(string.lower(text), "%d+")
	if value == "1" then return "on" end
	if value == "2" then return "off" end
	return "unknown"
end

-- ── wireplumber: preferencia de codecs (SOLO LECTURA) ───────────────────────

-- Los archivos del usuario de WirePlumber (`wireplumber.conf.d/*.conf`). El
-- panel NUNCA los escribe: muestra el valor y el archivo donde esta.
function M.parseCodecPreference(entries: any): any
	local out: any = { found = false, value = "", file = "" }
	if type(entries) ~= "table" then return out end
	for _, entry in ipairs(entries) do
		local name = tostring(entry.name or "")
		local text = tostring(entry.text or "")
		local value = string.match(text, "bluez5%.codecs%s*=%s*([^%s}]+)")
		if value ~= nil then
			out.found = true
			out.value = value
			out.file = name
		end
	end
	return out
end

-- ── validaciones (el service las usa antes de armar el argv) ────────────────

-- El id de un nodo de PipeWire: un numero.
function M.validDeviceId(id: any): boolean
	if type(id) == "number" then
		return id >= 0 and id == math.floor(id)
	end
	if type(id) ~= "string" then return false end
	if #id > 6 then return false end
	return string.match(id, "^%d+$") ~= nil
end

-- El volumen es un factor lineal entre 0 y 2 (1.00 = 100 %; hasta 200 % con
-- amplificacion).
function M.validVolume(value: any): boolean
	if type(value) ~= "number" then return false end
	if value ~= value then return false end
	if value < 0 or value > 2 then return false end
	return true
end

-- Un volumen redondeado a dos decimales (lo que imprime wpctl).
function M.roundVolume(value: number): number
	local rounded = math.floor(value * 100 + 0.5) / 100
	if rounded < 0 then rounded = 0 end
	if rounded > 2 then rounded = 2 end
	return rounded
end

-- El volumen como porcentaje (1.20 -> 120).
function M.percent(volume: any): number
	local value = tonumber(volume) or 0
	return math.floor(value * 100 + 0.5)
end

-- Un paso de volumen: +5 % o -5 %, sin pasar de 0 ni de 200 %.
function M.stepVolume(volume: any, delta: number): number
	local value = tonumber(volume) or 0
	local next = M.roundVolume(value + delta)
	if next < 0 then next = 0 end
	if next > 2 then next = 2 end
	return next
end

-- El nombre de un preset de EasyEffects: texto corto sin caracteres de
-- control (el nombre va como argumento, nunca por un shell).
function M.validPresetName(name: any): boolean
	if type(name) ~= "string" then return false end
	if name == "" or #name > 64 then return false end
	if string.find(name, "%c") ~= nil then return false end
	return true
end

-- El bypass: "toggle" (intercambia) o 1 (activar) / 2 (desactivar).
function M.validBypass(value: any): boolean
	if value == "toggle" then return true end
	if value == 1 or value == 2 then return true end
	if value == "1" or value == "2" then return true end
	return false
end

-- El tipo de preset de EasyEffects: "input" u "output".
function M.validPresetKind(kind: any): boolean
	if type(kind) ~= "string" then return false end
	return kind == "input" or kind == "output"
end

return M
