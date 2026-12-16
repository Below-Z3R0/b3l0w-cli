--!nonstrict
-- Widget de barra: estado de Tailscale y Sunshine con el contador de pares
-- online. Nunca corre un comando: lee lo que publica el service.
--
--   click izq: abrir/cerrar el panel (compacto o flotante según panel_mode)
--   click der: poll inmediato (status + log + puertos)

local keys = require("./lib/keys.luau")
local prefs = require("./lib/prefs.luau")
local state = require("./lib/state.luau")
local theme = require("./lib/theme.luau")

local lastSignature = ""

local function subTable(source, key)
	local value = source[key]
	return if type(value) == "table" then value else {}
end

local function tsLabel(ts)
	if ts.err ~= nil then
		return tostring(ts.err)
	end
	local counts = subTable(ts, "counts")
	return noctalia.tr("widget.ts_value", {
		backend = tostring(ts.backend or "—"),
		online = tostring(tonumber(counts.online) or 0),
		total = tostring(tonumber(counts.total) or 0),
	})
end

local function sunLabel(sun)
	local ports = subTable(sun, "ports")
	return noctalia.tr("widget.sun_value", {
		state = tostring(sun.state or "—"),
		ports = tostring(tonumber(ports.count) or 0),
		http = (if tostring(sun.http or "") ~= "" then tostring(sun.http) else "—"),
	})
end

local function paint()
	local data = state.get(keys.state)
	local status = state.get(keys.status)
	local ts = subTable(data, "ts")
	local sun = subTable(data, "sun")
	local counts = subTable(ts, "counts")
	local online = tonumber(counts.online) or 0
	local total = tonumber(counts.total) or 0
	local relayed = tonumber(counts.relayed) or 0
	local tsOnline = ts.running == true or ts.backend == "Running"
	local failed = sun.failed == true

	-- Traza sólo cuando cambia la firma: es la forma de verificar que el widget
	-- corre con datos sin mirar la barra.
	local signature = tostring(ts.backend) .. "/" .. tostring(online) .. "/" .. tostring(total)
		.. "/relayed=" .. tostring(relayed) .. "/sun=" .. tostring(sun.state)
	if signature ~= lastSignature then
		lastSignature = signature
		noctalia.log("[b3l0w-net-widget] " .. signature)
	end

	if not tsOnline then
		barWidget.setGlyph("wifi-off")
		barWidget.setGlyphColor("error")
	elseif failed then
		barWidget.setGlyph("alert-triangle")
		barWidget.setGlyphColor(theme.danger())
	elseif relayed > 0 then
		barWidget.setGlyph("world")
		barWidget.setGlyphColor(theme.warn())
	elseif sun.state == "active" then
		barWidget.setGlyph(prefs.glyph())
		barWidget.setGlyphColor(theme.ok())
	else
		barWidget.setGlyph(prefs.glyph())
		barWidget.setGlyphColor("on_surface_variant")
	end

	local text = ""
	if prefs.show_label() then
		text = if tsOnline then tostring(online) else noctalia.tr("widget.offline")
	end
	barWidget.setText(text)
	barWidget.setVisible(noctalia.getConfig("hide_when_offline") ~= true or tsOnline)

	local rows = {
		{ key = noctalia.tr("widget.tooltip.ts"), value = tsLabel(ts) },
		{ key = noctalia.tr("widget.tooltip.sun"), value = sunLabel(sun) },
	}
	if relayed > 0 then
		table.insert(rows, {
			key = noctalia.tr("widget.tooltip.relay"),
			value = noctalia.trp("count.relayed", relayed),
		})
	end
	-- La conexión del NODO LOCAL: si esta máquina también va por DERP, el icono
	-- no lo delata y la latencia parece del peer.
	local self_node = subTable(ts, "self")
	if self_node.direct == false and tostring(self_node.relay or "") ~= "" then
		table.insert(rows, { key = noctalia.tr("widget.tooltip.local_relay"), value = tostring(self_node.relay) })
	end
	-- Avisos de salud del nodo local (reloj, DNS, permisos).
	local health = subTable(self_node, "health")
	if #health > 0 then
		local parts = {}
		for _, entry in ipairs(health) do
			table.insert(parts, tostring(entry))
		end
		table.insert(rows, { key = noctalia.tr("widget.tooltip.health"), value = table.concat(parts, ", ") })
	end
	-- Sunshine: sin conexiones establecidas no hay cliente.
	if sun.state == "active" and (tonumber(sun.established) or 0) == 0 then
		table.insert(rows, {
			key = noctalia.tr("widget.tooltip.sun_no_client"),
			value = noctalia.tr("widget.tooltip.sun_no_client_v"),
		})
	end
	if status.busy == true then
		table.insert(rows, { key = "", value = noctalia.tr("widget.tooltip.busy") })
	end
	table.insert(rows, { key = "", value = noctalia.tr("widget.tooltip.hint") })
	barWidget.setTooltip(rows)
end

function onClick()
	noctalia.togglePanel(prefs.panel_id(keys.id))
end

function onRightClick()
	state.send(keys.request, "refresh")
end

state.watch(keys.state, function()
	paint()
end)

state.watch(keys.status, function()
	paint()
end)

-- Red de seguridad para cambios de ajustes; el watch es el camino real.
function update()
	paint()
end

noctalia.setUpdateInterval(60000)

paint()
