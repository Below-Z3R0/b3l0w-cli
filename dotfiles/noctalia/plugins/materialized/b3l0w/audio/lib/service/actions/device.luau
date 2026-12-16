--!nonstrict
-- Acciones de dispositivo: default, volumen, mute, canales, balance, streams y
-- pin. Todas escriben con `pactl`/`pw-metadata` POR NOMBRE.
--
-- Por qué por nombre: en esta build `wpctl` numera con `object.id` y `pactl`
-- con `object.serial` (pactl 55 / node 32 / serial 11297) y `wpctl
-- set-default 55` responde "Node '55' not found". Un nombre
-- (`alsa_output.pci-...`) sobrevive a que el nodo se recree, cosa que pasa en
-- cada cambio de perfil.
--
-- `M.build(ctx)` recibe el contexto del service y devuelve las funciones ya
-- atadas a él (mismo patrón que los módulos de UI: nada de upvalues sueltos).

local MIN_VOLUME = 0
local MAX_VOLUME = 150
local MAX_ERROR_CHARS = 180

local M = {}

function M.build(ctx: any): any
	local S = ctx.S
	local proc = ctx.proc
	local tr = ctx.tr
	local report = ctx.report
	local refresh = ctx.refresh
	local write = ctx.write
	local notifySwitch = ctx.notifySwitch

	local function rowsOf(kind: string): { any }
		return if kind == "source" then S.sources else S.sinks
	end

	local function deviceOf(kind: string, name: string): any
		for _, row in ipairs(rowsOf(kind)) do
			if row.name == name then
				return row
			end
		end
		return nil
	end

	local function flagOf(kind: string): string
		return if kind == "source" then "source" else "sink"
	end

	local function clampPercent(value: any): number
		return math.max(MIN_VOLUME, math.min(MAX_VOLUME, math.floor(tonumber(value) or 0)))
	end

	local function setDefault(kind: string, name: string, cb: (boolean) -> ()): ()
		write("pactl set-default-" .. flagOf(kind) .. " " .. proc.quote(name), function(ok: boolean)
			cb(ok)
		end)
	end

	local function setVolume(kind: string, name: string, value: any, cb: () -> ()): ()
		local command = "pactl set-" .. flagOf(kind) .. "-volume " .. proc.quote(name) .. " "
			.. tostring(clampPercent(value)) .. "%"
		write(command, function()
			refresh(cb)
		end)
	end

	local function setMute(kind: string, name: string, muted: boolean, cb: () -> ()): ()
		local command = "pactl set-" .. flagOf(kind) .. "-mute " .. proc.quote(name) .. " "
			.. (muted and "1" or "0")
		write(command, function()
			refresh(cb)
		end)
	end

	-- Mute-all con restauración: se guarda el mute de cada dispositivo y
	-- "activar todo" devuelve exactamente lo que estaba, no un unmute
	-- indiscriminado.
	local function muteAll(muted: boolean, cb: () -> ()): ()
		local parts = {}
		if muted then
			S.muteBackup = {}
			for _, row in ipairs(S.sinks) do
				S.muteBackup[row.name] = row.muted
				table.insert(parts, "pactl set-sink-mute " .. proc.quote(row.name) .. " 1")
			end
			for _, row in ipairs(S.sources) do
				S.muteBackup[row.name] = row.muted
				table.insert(parts, "pactl set-source-mute " .. proc.quote(row.name) .. " 1")
			end
		elseif S.muteBackup ~= nil then
			for _, row in ipairs(S.sinks) do
				local was = S.muteBackup[row.name]
				table.insert(parts, "pactl set-sink-mute " .. proc.quote(row.name) .. (was == true and " 1" or " 0"))
			end
			for _, row in ipairs(S.sources) do
				local was = S.muteBackup[row.name]
				table.insert(parts, "pactl set-source-mute " .. proc.quote(row.name) .. (was == true and " 1" or " 0"))
			end
			S.muteBackup = nil
		else
			for _, row in ipairs(S.sinks) do
				table.insert(parts, "pactl set-sink-mute " .. proc.quote(row.name) .. " 0")
			end
		end

		if #parts == 0 then
			cb()
			return
		end
		write(table.concat(parts, "; "), function()
			notifySwitch(tr("service.all_devices"), tr(muted and "service.muted" or "service.unmuted"))
			refresh(cb)
		end)
	end

	-- `pactl set-sink-volume SINK V1 V2…` aplica un volumen POR CANAL, en el
	-- orden del channel map del sink (front-left, front-right…).
	local function setChannelVolume(kind: string, name: string, channelIndex: any, value: any, cb: () -> ()): ()
		local row = deviceOf(kind, name)
		if row == nil then
			report(tr("service.error.unknown_device"), true)
			cb()
			return
		end

		local channels = row.channels or {}
		if #channels == 0 then
			report(tr("service.error.no_channels"), true)
			cb()
			return
		end

		local target = math.floor(tonumber(channelIndex) or 0)
		if target < 1 or target > #channels then
			report(tr("service.error.unknown_channel"), true)
			cb()
			return
		end

		local percent = clampPercent(value)
		local parts = {}
		for index, channel in ipairs(channels) do
			local amount = if index == target then percent else (tonumber(channel.percent) or 0)
			table.insert(parts, tostring(amount) .. "%")
		end

		write("pactl set-" .. flagOf(kind) .. "-volume " .. proc.quote(name) .. " " .. table.concat(parts, " "), function()
			refresh(cb)
		end)
	end

	-- El balance va de -1 (izquierda) a 1 (derecha) y se aplica sobre el
	-- volumen MÁXIMO de los canales, así no baja el nivel general.
	local function setBalance(kind: string, name: string, value: any, cb: () -> ()): ()
		local row = deviceOf(kind, name)
		if row == nil then
			report(tr("service.error.unknown_device"), true)
			cb()
			return
		end

		local channels = row.channels or {}
		if #channels < 2 then
			report(tr("service.error.no_channels"), true)
			cb()
			return
		end

		local balance = tonumber(value) or 0
		balance = math.max(-1, math.min(1, balance))

		local maximo = 0
		for _, channel in ipairs(channels) do
			maximo = math.max(maximo, tonumber(channel.percent) or 0)
		end
		if maximo <= 0 then
			maximo = 100
		end

		local left = maximo
		local right = maximo
		if balance > 0 then
			left = math.floor(maximo * (1 - balance) + 0.5)
		elseif balance < 0 then
			right = math.floor(maximo * (1 + balance) + 0.5)
		end

		local parts = {}
		for _, channel in ipairs(channels) do
			local channelName = string.lower(tostring(channel.name or ""))
			local amount = maximo
			if string.find(channelName, "left", 1, true) ~= nil then
				amount = left
			elseif string.find(channelName, "right", 1, true) ~= nil then
				amount = right
			end
			table.insert(parts, tostring(amount) .. "%")
		end

		write("pactl set-" .. flagOf(kind) .. "-volume " .. proc.quote(name) .. " " .. table.concat(parts, " "), function()
			notifySwitch(tr("service.balance"), tostring(math.floor(balance * 100) / 100))
			refresh(cb)
		end)
	end

	local function setStreamVolume(streamId: number, value: any, cb: () -> ()): ()
		local command = "pactl set-sink-input-volume " .. tostring(streamId) .. " "
			.. tostring(clampPercent(value)) .. "%"
		write(command, function()
			refresh(cb)
		end)
	end

	local function moveStream(streamId: number, sinkName: string, cb: () -> ()): ()
		write("pactl move-sink-input " .. tostring(streamId) .. " " .. proc.quote(sinkName), function()
			refresh(cb)
		end)
	end

	-- Mover TODOS los streams puede cambiar la salida por defecto (WirePlumber
	-- sigue al stream), así que después se re-afirma el default que había.
	local function moveStreams(sink: any, cb: () -> ()): ()
		local parts = {}
		for _, stream in ipairs(S.streams) do
			if stream.sink ~= sink.index then
				table.insert(parts, "pactl move-sink-input " .. tostring(stream.id) .. " " .. proc.quote(sink.name))
			end
		end
		if #parts == 0 then
			report(tr("service.nothing_to_move"), false)
			cb()
			return
		end
		local previousDefault = S.defaultSinkName
		write(table.concat(parts, "; "), function()
			local after = function()
				refresh(function()
					notifySwitch(tr("service.streams"), tr("service.moved", { count = tostring(#parts) }))
					cb()
				end)
			end
			if previousDefault ~= nil and previousDefault ~= sink.name then
				setDefault("sink", previousDefault, function()
					after()
				end)
				return
			end
			after()
		end)
	end

	local function cycle(kind: string, cb: () -> ()): ()
		local rows = rowsOf(kind)
		if #rows < 2 then
			report(tr("service.only_one"), false)
			cb()
			return
		end
		local current = 1
		for index, row in ipairs(rows) do
			if row.active then
				current = index
			end
		end
		local nextRow = rows[(current % #rows) + 1]
		setDefault(kind, nextRow.name, function()
			notifySwitch(tr(if kind == "source" then "service.input" else "service.output"), nextRow.description)
			refresh(cb)
		end)
	end

	local function bumpVolume(delta: number, cb: () -> ()): ()
		local step = ctx.settingNumber("volume_step", 5, 1, 25)
		-- El signo va DELANTE: `5%+` lo rechaza pactl ("Invalid volume
		-- specification"), `+5%` es la forma válida.
		local sign = if delta > 0 then "+" else "-"
		write("pactl set-sink-volume @DEFAULT_SINK@ " .. sign .. tostring(step) .. "%", function()
			refresh(cb)
		end)
	end

	-- Pin del default: WirePlumber lo respeta y no roba la salida al conectar
	-- un bluetooth. Vive en pw-metadata, así sobrevive al reinicio.
	local function pinDefault(name: string, cb: () -> ()): ()
		local safe = string.gsub(tostring(name), '["\\]', "")
		local command = "pw-metadata -n default 0 default.configured.audio.sink '{\"name\":\"" .. safe .. "\"}'"
		write(command, function()
			report(tr("service.pinned", { name = tostring(name) }), false)
			refresh(cb)
		end)
	end

	local function unpinDefault(cb: () -> ()): ()
		write("pw-metadata -n default -d 0 default.configured.audio.sink", function()
			report(tr("service.unpinned"), false)
			refresh(cb)
		end)
	end

	-- ── filtros de WirePlumber ─────────────────────────────────────
	--
	-- `wpctl settings <id> <valor>` habilita y deshabilita los módulos de
	-- filtro (no-dsp, mono, autoswitch a HSP…). Es el verbo real del daemon:
	-- los settings son Boolean y se escriben por id.
	local function setModule(moduleId: any, value: any, cb: () -> ()): ()
		local id = tostring(moduleId or "")
		if id == "" then
			report(tr("service.error.unknown_module"), true)
			cb()
			return
		end

		local wanted = if value == true or value == "true" then "true" else "false"
		write("wpctl settings " .. proc.quote(id) .. " " .. wanted, function(ok: boolean, detail: string)
			if not ok then
				report(tr("service.error.module_failed", { detail = tostring(detail):sub(1, MAX_ERROR_CHARS) }), true)
				cb()
				return
			end
			report(tr("service.module_set", { id = id, value = wanted }), false)
			refresh(cb)
		end)
	end

	-- ── entradas de la tabla ACTIONS ────────────────────────────────

	return {
		-- Cambiar de salida aplica el perfil configurado (rol + sample rate),
		-- sólo si es DISTINTO del activo, para no pedir un rate ya puesto.
		setDefault = function(req: any, done: () -> ()): ()
			local kind = if req.kind == "source" then "source" else "sink"
			local row = deviceOf(kind, tostring(req.name or ""))
			if row == nil then
				report(tr("service.error.unknown_device"), true)
				done()
				return
			end
			setDefault(kind, row.name, function()
				notifySwitch(tr(if kind == "source" then "service.input" else "service.output"), row.description)
				local wanted = ctx.configuredProfile()
				if kind == "sink" and S.audioProfile ~= wanted then
					ctx.applyProfile(wanted, function()
						refresh(done)
					end)
					return
				end
				refresh(done)
			end)
		end,

		setVolume = function(req: any, done: () -> ()): ()
			local kind = if req.kind == "source" then "source" else "sink"
			local row = deviceOf(kind, tostring(req.name or ""))
			if row == nil then
				report(tr("service.error.unknown_device"), true)
				done()
				return
			end
			setVolume(kind, row.name, req.value, done)
		end,

		toggleMute = function(req: any, done: () -> ()): ()
			local kind = if req.kind == "source" then "source" else "sink"
			local row = deviceOf(kind, tostring(req.name or ""))
			if row == nil then
				report(tr("service.error.unknown_device"), true)
				done()
				return
			end
			setMute(kind, row.name, not row.muted, done)
		end,

		muteAll = function(req: any, done: () -> ()): ()
			local muted = if req.muted ~= nil then req.muted == true else not ctx.normalize.allMuted(S.sinks)
			muteAll(muted, done)
		end,

		setChannelVolume = function(req: any, done: () -> ()): ()
			local kind = if req.kind == "source" then "source" else "sink"
			local row = deviceOf(kind, tostring(req.name or ""))
			if row == nil then
				report(tr("service.error.unknown_device"), true)
				done()
				return
			end
			setChannelVolume(kind, row.name, req.channel, req.value, done)
		end,

		setBalance = function(req: any, done: () -> ()): ()
			local kind = if req.kind == "source" then "source" else "sink"
			local row = deviceOf(kind, tostring(req.name or ""))
			if row == nil then
				report(tr("service.error.unknown_device"), true)
				done()
				return
			end
			setBalance(kind, row.name, req.value, done)
		end,

		setModule = function(req: any, done: () -> ()): ()
			setModule(req.id, req.value, done)
		end,

		setStreamVolume = function(req: any, done: () -> ()): ()
			local streamId = tonumber(req.stream)
			if streamId == nil then
				report(tr("service.error.unknown_stream"), true)
				done()
				return
			end
			setStreamVolume(streamId, req.value, done)
		end,

		moveStream = function(req: any, done: () -> ()): ()
			local streamId = tonumber(req.stream)
			local sink = deviceOf("sink", tostring(req.sink or ""))
			if streamId == nil or sink == nil then
				report(tr("service.error.unknown_stream"), true)
				done()
				return
			end
			moveStream(streamId, sink.name, function()
				notifySwitch(tr("service.streams"), sink.description)
				done()
			end)
		end,

		moveStreams = function(req: any, done: () -> ()): ()
			local sink = deviceOf("sink", tostring(req.sink or ""))
			if sink == nil then
				report(tr("service.error.unknown_device"), true)
				done()
				return
			end
			moveStreams(sink, done)
		end,

		pinDefault = function(req: any, done: () -> ()): ()
			local name = tostring(req.name or "")
			if name == "" then
				report(tr("service.error.unknown_device"), true)
				done()
				return
			end
			pinDefault(name, done)
		end,

		unpinDefault = function(_req: any, done: () -> ()): ()
			unpinDefault(done)
		end,

		cycleOutput = function(_req: any, done: () -> ()): ()
			cycle("sink", done)
		end,

		cycleInput = function(_req: any, done: () -> ()): ()
			cycle("source", done)
		end,

		volumeUp = function(_req: any, done: () -> ()): ()
			bumpVolume(1, done)
		end,

		volumeDown = function(_req: any, done: () -> ()): ()
			bumpVolume(-1, done)
		end,
	}
end

return M
