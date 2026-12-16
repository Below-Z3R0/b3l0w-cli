--!nonstrict
-- `collect`: la lectura del sistema, un comando por callback.
--
-- Por qué está partido así: el host le da a CADA callback 25 ms de CPU. Juntar
-- `wpctl status` + cinco JSON de `pactl` + `pw-metadata` + `bluetoothctl` en un
-- solo shell (lo que hacía `service.luau` viejo) decodificaba y parseaba todo
-- en un único turno y la vuelta medía 19-31 ms: el service publicaba
-- `phase=error` de forma intermitente. Acá cada `proc.run` lanza UN comando y
-- el parseo de esa sección ocurre en su propio callback, con presupuesto nuevo.
--
-- Cachés por texto (una tarjeta cambia de perfil, no de forma):
--   * `wpctl status`  -> `S.statusText` / `S.wpStatus` (parseado sólo si cambió)
--   * `pactl list cards` -> `S.cardsText` (parseado sólo si cambió)
-- El volcado completo de PipeWire NO corre acá: el códec real de un nodo bluez
-- se lee con `wpctl inspect <id>` (una llamada por nodo), en la pasada de detalle.
--
-- Contrato del contexto (`ctx`), armado por `service.luau`:
--   S         estado compartido (la tabla `S` del service)
--   dom       fachada `lib/audio.luau` (parseo puro)
--   normalize `lib/domain/normalize.luau` (decoración y defaults)
--   proc      `lib/proc.luau`
--   json      `noctalia.json`
--   now()     `os.time()`
--   publish() publica `S`
--   tr(key)   traducción
--   fail(msg) deja el service en `phase=error` y cierra el refresco
--   log(msg)  traza del plugin

local M = {}

local MAX_ERROR_CHARS = 180

-- Sin `pactl` no hay JSON: se arma lo mínimo (nombre, volumen, mute) desde el
-- texto de `wpctl status`, que ya trae el volumen y la marca de mute.
local function rows_from_wpctl(status: any, kind: string): { any }
	local rows = {}
	local source = if kind == "sink" then status.sinks else status.sources
	for _, entry in ipairs(source or {}) do
		table.insert(rows, {
			id = entry.id,
			index = entry.id,
			name = entry.name,
			description = entry.name,
			volume = entry.volume or 0,
			muted = entry.muted == true,
			api = "",
			bluetooth = false,
			address = "",
			cardId = nil,
			cardName = "",
			cardDescription = "",
			formFactor = "",
			activePort = "",
			active = if kind == "sink" then status.defaultSink == entry.id else status.defaultSource == entry.id,
			profiles = {},
			codecs = {},
			codec = nil,
			battery = nil,
			kind = kind,
		})
	end
	return rows
end

local function decode(ctx: any, text: any, fallback: any): any
	if type(text) ~= "string" or ctx.dom.trim(text) == "" then
		return fallback
	end
	local ok, value = pcall(ctx.json.decode, text)
	if not ok or type(value) ~= "table" then
		return fallback
	end
	return value
end

-- El entorno que lee `normalize.decorate`: el mapa de códecs por nombre de nodo
-- y el de batería por MAC. Se pasa por referencia, así la pasada de detalle
-- puede completarlo después del commit.
local function env(ctx: any): any
	return { nodeCodecs = ctx.S.nodeCodecs, battery = ctx.S.battery }
end

-- Corre la lista de etapas de a una. `#stages` se evalúa en cada paso: una
-- etapa puede agregar más (los `bluetoothctl info` y los `busctl` se conocen
-- recién cuando llegó la lista de equipos o de sinks).
-- `finish(stale)` cierra el refresco; `stale` dice que otra vuelta lo pisó.
local function chain(ctx: any, token: number, stages: { any }, index: number, finish: (boolean?) -> ()): ()
	if index > #stages then
		finish(false)
		return
	end

	local stage = stages[index]
	ctx.proc.run(stage.cmd, function(result: any)
		if token ~= ctx.S.seq then
			finish(true)
			return
		end

		local ok, keep = pcall(stage.fn, tostring((result or {}).stdout or ""))
		if not ok then
			ctx.log("parse fallo (" .. tostring(stage.name or stage.cmd):sub(1, 32) .. "): "
				.. tostring(keep):sub(1, MAX_ERROR_CHARS))
		elseif keep == false then
			-- La etapa abortó y ya publicó su error.
			return
		end

		chain(ctx, token, stages, index + 1, finish)
	end)
end

local function stage(cmd: string, fn: (string) -> (any), name: string?): any
	return { cmd = cmd, fn = fn, name = name or cmd }
end

-- ── vuelta principal ─────────────────────────────────────────────────

-- Lee el estado y lo publica. `cb` se llama una sola vez, cuando terminó la
-- vuelta completa (incluida la pasada de detalle).
function M.refresh(ctx: any, cb: (() -> ())?): ()
	local S = ctx.S
	S.seq += 1
	local token = S.seq
	S.busy = true
	ctx.publish()

	local function done(): ()
		if cb ~= nil then
			cb()
		end
	end

	local function fail(message: string): ()
		S.phase = "error"
		S.err = message
		S.busy = false
		ctx.publish()
		done()
	end

	local round = {
		status = nil,
		statusText = S.statusText,
		changed = false,
		filters = nil,
		defaultSinkName = nil,
		defaultSourceName = nil,
		sinks = nil,
		sources = nil,
		streams = {},
		pinned = nil,
		btConnected = false,
	}

	local stages = {}

	-- 1. El árbol de WirePlumber. Cacheado por texto: es el bloque más caro.
	table.insert(stages, stage("wpctl status 2>/dev/null", function(text: string)
		if ctx.dom.trim(text) == "" then
			fail(ctx.tr("service.error.no_backend"))
			return false
		end
		if text == S.statusText and S.wpStatus ~= nil then
			round.status = S.wpStatus
		else
			round.status = ctx.dom.parse_wpctl(text)
			round.statusText = text
			round.changed = true
			round.filters = ctx.dom.parse_wp_filters(text)
		end
	end, "status"))

	-- 2. Los defaults por nombre: `pactl` los da sin parseo.
	table.insert(stages, stage("pactl get-default-sink 2>/dev/null; pactl get-default-source 2>/dev/null", function(text: string)
		local lines = {}
		for line in string.gmatch(text, "[^\r\n]+") do
			local value = ctx.dom.trim(line)
			if value ~= "" then
				table.insert(lines, value)
			end
		end
		round.defaultSinkName = lines[1]
		round.defaultSourceName = lines[2]
	end, "defaults"))

	-- 3-5. Un JSON de `pactl` por callback: cada uno se decodifica y se parsea
	-- en su propio turno de CPU.
	table.insert(stages, stage("pactl -f json list sinks 2>/dev/null", function(text: string)
		local list = decode(ctx, text, nil)
		if list == nil then
			return
		end
		round.sinks = ctx.dom.parse_pactl(list, "sink", round.defaultSinkName, (round.status or {}).defaultSink)
	end, "sinks"))

	table.insert(stages, stage("pactl -f json list sources 2>/dev/null", function(text: string)
		local list = decode(ctx, text, nil)
		if list == nil then
			return
		end
		round.sources = ctx.dom.parse_pactl(list, "source", round.defaultSourceName, (round.status or {}).defaultSource)
	end, "sources"))

	table.insert(stages, stage("pactl -f json list sink-inputs 2>/dev/null", function(text: string)
		round.streams = ctx.dom.parse_sink_inputs(decode(ctx, text, {}))
	end, "streams"))

	-- 6. Las tarjetas: se decodifican sólo cuando el texto cambió. Es el JSON
	-- más grande de los cinco y su contenido no cambia entre refrescos.
	table.insert(stages, stage("pactl -f json list cards 2>/dev/null", function(text: string)
		if text == S.cardsText then
			return
		end
		S.cards = ctx.dom.parse_cards(decode(ctx, text, {}))
		S.cardsText = text
	end, "cards"))

	-- 7. El pin de WirePlumber y el bluetooth conectado: dos comandos chicos,
	-- uno por callback.
	table.insert(stages, stage("pw-metadata -n default 0 default.configured.audio.sink 2>/dev/null", function(text: string)
		round.pinned = ctx.dom.parse_pinned(text)
	end, "pinned"))

	table.insert(stages, stage("bluetoothctl devices Connected 2>/dev/null", function(text: string)
		round.btConnected = ctx.dom.parse_bt_connected(text)
	end, "btconnected"))

	-- 8. Finalize: acá se decora y se publica. Turno propio (`true`) porque
	-- cruza filas, tarjetas, batería y códecs.
	table.insert(stages, stage("true", function()
		local status = round.status or { sinks = {}, sources = {}, devices = {} }
		local cards = S.cards or {}

		local sinks = round.sinks
		local sources = round.sources
		if sinks == nil or sources == nil then
			sinks = rows_from_wpctl(status, "sink")
			sources = rows_from_wpctl(status, "source")
		end

		local shared = env(ctx)
		ctx.normalize.decorate(sinks, cards, "sink", shared)
		ctx.normalize.decorate(sources, cards, "source", shared)

		local defaultSink = ctx.normalize.findDefault(sinks, round.defaultSinkName, status.defaultSink)
		local defaultSource = ctx.normalize.findDefault(sources, round.defaultSourceName, status.defaultSource)
		if defaultSink == nil and #sinks > 0 then
			defaultSink = sinks[1]
		end
		if defaultSource == nil and #sources > 0 then
			defaultSource = sources[1]
		end
		for _, row in ipairs(sinks) do
			row.active = defaultSink ~= nil and row.id == defaultSink.id
		end
		for _, row in ipairs(sources) do
			row.active = defaultSource ~= nil and row.id == defaultSource.id
		end

		S.sinks = sinks
		S.sources = sources
		S.streams = round.streams
		S.defaultSinkName = defaultSink ~= nil and defaultSink.name or nil
		S.defaultSourceName = defaultSource ~= nil and defaultSource.name or nil
		S.pinned = round.pinned
		S.btConnected = round.btConnected
		if round.statusText ~= nil then
			S.statusText = round.statusText
		end
		if round.changed then
			S.wpStatus = round.status
			if round.filters ~= nil then
				S.filters = round.filters
			end
		end
		S.phase = "ready"
		S.err = nil
		S.at = ctx.now()

		-- El sample rate REAL del default de salida: sale del backend, nunca
		-- del perfil pedido.
		S.rateActual = 0
		for _, row in ipairs(sinks) do
			if row.active then
				S.rateActual = tonumber(row.rate) or 0
			end
		end

		-- Traza de una línea, sólo cuando cambia: es la forma de verificar que
		-- el service publicó dispositivos reales sin abrir el panel.
		local bluetooth = 0
		local codecDevices = 0
		local names = {}
		for _, row in ipairs(sinks) do
			if row.bluetooth then
				bluetooth = bluetooth + 1
				table.insert(names, tostring(row.name) .. ":" .. tostring(row.codec or "?"))
			end
			if #row.codecs > 0 then
				codecDevices = codecDevices + 1
			end
		end
		S.btDevices = names

		local signature = "out=" .. tostring(#sinks) .. " in=" .. tostring(#sources)
			.. " streams=" .. tostring(#S.streams) .. " cards=" .. tostring(#cards)
			.. " bt=" .. tostring(bluetooth) .. "/" .. tostring(S.btConnected)
			.. " codecs=" .. tostring(codecDevices) .. " pin=" .. tostring(S.pinned)
		if signature ~= S.signature then
			S.signature = signature
			ctx.log(signature .. (#names > 0 and (" [" .. table.concat(names, " ") .. "]") or ""))
		end

		ctx.publish()
	end, "finalize"))

	chain(ctx, token, stages, 1, function(stale: boolean?)
		if stale == true then
			done()
			return
		end
		M.detail(ctx, done)
	end)
end

-- ── pasada de detalle ────────────────────────────────────────────────
--
-- Lo que no hace falta en cada refresco: módulos de filtro de WirePlumber,
-- equipos bluetooth con su detalle, batería por `busctl` y el códec real de
-- los nodos bluez por `wpctl inspect`. Corre después del commit y vuelve a
-- decorar sin releer el estado principal.
function M.detail(ctx: any, cb: (() -> ())?): ()
	local S = ctx.S
	local token = S.seq

	-- Mapas frescos: un equipo que se fue no debe dejar su batería pegada.
	S.battery = {}
	S.nodeCodecs = {}

	local function finish(): ()
		if token ~= S.seq then
			if cb ~= nil then
				cb()
			end
			return
		end
		local shared = env(ctx)
		ctx.normalize.decorate(S.sinks, S.cards, "sink", shared)
		ctx.normalize.decorate(S.sources, S.cards, "source", shared)
		S.busy = false
		ctx.publish()
		if cb ~= nil then
			cb()
		end
	end

	local stages = {}

	table.insert(stages, stage("wpctl settings 2>/dev/null", function(text: string)
		S.modules = ctx.dom.parse_wp_settings(text)
	end, "settings"))

	table.insert(stages, stage("bluetoothctl devices 2>/dev/null", function(text: string)
		local devices = ctx.dom.parse_bt_devices(text)
		S.btList = devices
		for _, device in ipairs(devices) do
			local mac = tostring(device.mac or "")
			if mac ~= "" then
				table.insert(stages, stage("bluetoothctl info " .. mac .. " 2>/dev/null", function(infoText: string)
					local info = ctx.dom.parse_bt_info(infoText)
					device.connected = info.connected
					device.paired = info.paired
					device.trusted = info.trusted
					device.icon = info.icon
					if info.name ~= "" then
						device.name = info.name
					elseif info.alias ~= "" then
						device.name = info.alias
					end
					if S.battery[mac] ~= nil then
						device.battery = S.battery[mac]
					elseif info.battery ~= nil then
						device.battery = info.battery
					end
				end, "btinfo"))
			end
		end
	end, "btdevices"))

	-- Batería y códec: una llamada por dispositivo bluetooth. `busctl` lee
	-- org.bluez.Battery1 por MAC; `wpctl inspect` da `api.bluez5.codec` del nodo
	-- (distingue CVSD de mSBC dentro del mismo perfil HFP).
	local seen = {}
	for _, row in ipairs(S.sinks or {}) do
		if row.bluetooth then
			local address = tostring(row.address or "")
			if address ~= "" and not seen[address] then
				seen[address] = true
				local path = "/org/bluez/hci0/dev_" .. string.gsub(string.upper(address), ":", "_")
				table.insert(stages, stage(
					"busctl --system get-property org.bluez " .. path .. " org.bluez.Battery1 Percentage 2>/dev/null",
					function(text: string)
						local percent = ctx.dom.parse_busctl_battery(text)
						if percent ~= nil then
							S.battery[address] = percent
						end
					end,
					"battery"
				))
			end
			if row.id ~= nil then
				table.insert(stages, stage("wpctl inspect " .. tostring(row.id) .. " 2>/dev/null", function(text: string)
					local info = ctx.dom.parse_inspect(text)
					if info.codec ~= "" then
						S.nodeCodecs[tostring(row.name)] = info.codec
					end
				end, "inspect"))
			end
		end
	end

	chain(ctx, token, stages, 1, finish)
end

return M
