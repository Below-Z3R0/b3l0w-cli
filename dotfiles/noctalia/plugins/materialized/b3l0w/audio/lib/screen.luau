--!nonstrict
-- Núcleo de la pantalla de b3l0w/audio: lo comparten el panel compacto y el
-- flotante. Los entries (`panel.luau` y `float.luau`) son wrappers finos que
-- pasan el modo al montar.
--
-- La pantalla NO lanza procesos: publica pedidos por `noctalia.state` y el
-- service los ejecuta. Acá vive el estado de la pantalla (modo, pestaña,
-- borradores de los sliders) y el chrome; las vistas viven en `lib/views/`.
--
-- La raíz del panel NO lleva `width`, `fill` ni `padding`: el host ya insetó
-- la superficie. `panel_size.PAD_H` sólo sirve para calcular el ancho útil.

local keys = require("./keys.luau")
local state = require("./state.luau")
local prefs = require("./prefs.luau")
local theme = require("./theme.luau")
local tokens = require("./tokens.luau")
local size = require("./panel_size.luau")
local kit = require("./ui.luau")
local layout = require("./layout.luau")
local anim = require("./anim.luau")

local device = require("./views/device.luau")
local outputsView = require("./views/outputs.luau")
local inputsView = require("./views/inputs.luau")
local streamsView = require("./views/streams.luau")
local filtersView = require("./views/filters.luau")
local bluetoothView = require("./views/bluetooth.luau")

local T = noctalia.tr

local M = {}

-- El estado de la pantalla. `render` se DECLARA acá (Luau resuelve los
-- upvalues al crear la closure: una función que use `render` antes de su
-- declaración captura un global nil y revienta al llamarlo).
local S = {
	open = false,
	mode = "compact",
	tab = "outputs",
	data = {},
	draft = {},
	anim = { t = 1, ms = 220 },
}

local render: () -> ()

-- Las cinco pestañas: salidas, entradas, streams, filtros y bluetooth. Cada
-- una lleva su conteo real del estado.
local TABS = {
	{ value = "outputs", label = "panel.outputs", glyph = "volume-2", count = function(d: any): number return #(d.sinks or {}) end },
	{ value = "inputs", label = "panel.inputs", glyph = "microphone", count = function(d: any): number return #(d.sources or {}) end },
	{ value = "streams", label = "panel.streams_tab", glyph = "music", count = function(d: any): number return tonumber(d.streamCount) or 0 end },
	{ value = "filters", label = "panel.filters", glyph = "filter", count = function(d: any): number return #(d.modules or {}) end },
	{ value = "bluetooth", label = "panel.bt_tab", glyph = "bluetooth", count = function(d: any): number return #(d.btList or {}) end },
}

local VIEWS = {
	outputs = outputsView,
	inputs = inputsView,
	streams = streamsView,
	filters = filtersView,
	bluetooth = bluetoothView,
}

-- Un pedido al service: la acción y su payload. El nonce lo arma `lib/state`
-- con `noctalia.nowMs()` (nunca `os.clock`).
local function send(action: string, payload: any?): ()
	state.send(action, payload)
end

-- El ancho útil de la ventana: el del manifest menos el inset del host.
local function rootWidth(mode: string): number
	return size.width(mode) - 2 * size.PAD_H
end

-- La fila por defecto de salida o de entrada: la activa, o la que el service
-- nombró como default.
local function defaultRow(data: any, kind: string): any
	local rows = if kind == "source" then (data.sources or {}) else (data.sinks or {})
	local name = if kind == "source" then data.defaultSourceName else data.defaultSinkName
	for _, row in ipairs(rows) do
		if row.active == true then
			return row
		end
	end
	for _, row in ipairs(rows) do
		if name ~= nil and row.name == name then
			return row
		end
	end
	return nil
end

-- El nombre legible de la fila por defecto (la descripción, no el nombre de
-- PipeWire): el header y las master cards muestran esto.
local function defaultLabel(data: any, kind: string): string?
	local row = defaultRow(data, kind)
	if row == nil then
		return nil
	end
	return row.description or row.name
end

-- La opacidad de una fila durante el desvanecido de la animación.
local function fade(index: number): number
	if S.anim.t >= 1 then
		return 1
	end
	return 0.85 + 0.15 * anim.stagger(index, anim.ease_out(S.anim.t), 0.05)
end

-- El contexto que reciben las vistas. No hay procesos ni archivos: sólo el
-- estado publicado y un `send` para pedir acciones.
local function context(): any
	local density = prefs.density()
	local d = tokens.densityFor(density)
	local data = type(S.data) == "table" and S.data or {}
	-- El ancho útil del CUERPO: en el flotante el contenido va al lado de
	-- la sidebar, así que le resta su ancho y el gap que los separa.
	local width = if S.mode == "float" then size.contentWidth(S.mode) - d.gap else rootWidth(S.mode)
	return {
		mode = S.mode,
		width = width,
		data = data,
		prefs = prefs,
		tokens = tokens,
		theme = theme,
		ui = kit,
		layout = layout,
		send = send,
		advanced = prefs.showAdvanced(),
		density = density,
		densityPad = d.pad,
		gap = d.gap,
		size = size,
		tr = T,
		draft = S.draft,
		fade = fade,
		emptyHeight = size.cardHeight({ density = density }),
	}
end

-- ── cabecera ─────────────────────────────────────────────────────────

-- La cabecera: el ícono del estado, el título, el subítulo (los defaults, el
-- error o la carga) y las acciones (refrescar, ajustes, cerrar).
local function header(ctx: any): any
	local data = ctx.data
	local muted = data.allMuted == true
	local subtitle
	local subtitleColor = theme.muted()
	if tostring(data.err or "") ~= "" then
		subtitle = tostring(data.err)
		subtitleColor = theme.danger()
	elseif data.phase == "loading" then
		subtitle = T("panel.loading")
	else
		subtitle = T("panel.defaults", {
			output = tostring(defaultLabel(data, "sink") or T("panel.no_output")),
			input = tostring(defaultLabel(data, "source") or T("panel.no_input")),
		})
	end

	local actions: { any } = {
		ui.button({
			glyph = "refresh",
			controlSize = "sm",
			variant = "ghost",
			tooltip = T("panel.refresh"),
			onClick = function()
				send("refresh")
			end,
		}),
		ui.button({
			glyph = "settings",
			controlSize = "sm",
			variant = "ghost",
			tooltip = T("panel.settings"),
			onClick = function()
				send("open_settings")
			end,
		}),
	}
	-- El botón de cerrar sólo si la shell muestra los botones.
	local close = kit.closeAction(T("panel.close"))
	if close ~= nil then
		table.insert(actions, close)
	end

	return ui.row({ gap = tokens.space.sm, align = "center" }, {
		ui.glyph({
			name = if muted then "volume-x" else "volume-2",
			size = tokens.icon.md,
			color = if muted then theme.warn() else theme.accent(),
		}),
		ui.label({
			text = T("panel.title"),
			fontSize = tokens.font.title,
			fontWeight = "bold",
			color = theme.text(),
			maxLines = 1,
		}),
		ui.label({
			text = subtitle,
			fontSize = tokens.font.small,
			color = subtitleColor,
			maxLines = 1,
			flexGrow = 1,
		}),
		ui.row({ gap = tokens.space.xs, align = "center" }, actions),
	})
end

-- ── la fila maestra ──────────────────────────────────────────────────

-- La fila maestra: la tarjeta de la salida y la de la entrada por defecto,
-- con descripción, mute y volumen. Es la primera fila de la pantalla.
local function masterRow(ctx: any): any
	local width = math.floor((rootWidth(S.mode) - ctx.gap) / 2)
	return ui.row({ gap = ctx.gap, align = "stretch" }, {
		device.masterCard(ctx, "sink", defaultRow(ctx.data, "sink"), width),
		device.masterCard(ctx, "source", defaultRow(ctx.data, "source"), width),
	})
end

-- ── pestañas y acciones ──────────────────────────────────────────────

-- Un botón de pestaña. En el compacto va con el nombre y el conteo en el
-- tooltip; en el flotante el nombre lleva el conteo a la vista.
local function tabButton(ctx: any, def: any): any
	local count = def.count(ctx.data)
	local label = T(def.label)
	local active = S.tab == def.value
	return ui.button({
		key = "tab-" .. def.value,
		text = if S.mode == "float" then label .. " (" .. tostring(count) .. ")" else label,
		glyph = def.glyph,
		controlSize = "sm",
		variant = if active then "secondary" else "ghost",
		selected = active,
		tooltip = label .. " (" .. tostring(count) .. ")",
		onClick = function()
			S.tab = def.value
			S.anim.t = if prefs.animations() then 0 else 1
			render()
		end,
	})
end

-- Las acciones globales: silenciar todo y pasar al siguiente dispositivo.
-- Sólo aplican a las pestañas de dispositivos.
local function globalActions(ctx: any, wide: boolean): { any }
	local muted = ctx.data.allMuted == true
	local visible = S.tab == "outputs" or S.tab == "inputs"
	local mute = ui.button({
		key = "mute-all",
		text = if wide then (if muted then T("panel.unmute_all") else T("panel.mute_all")) else "",
		glyph = if muted then "volume-2" else "volume-x",
		controlSize = "sm",
		variant = if muted then "primary" else "outline",
		tooltip = T("panel.mute_all_tip"),
		visible = visible,
		onClick = function()
			send("mute_all", { muted = not muted })
		end,
	})
	local cycle = ui.button({
		key = "cycle",
		text = if wide then T("panel.cycle") else "",
		glyph = "arrows-shuffle",
		controlSize = "sm",
		variant = "ghost",
		tooltip = T("panel.cycle_tip"),
		visible = visible,
		onClick = function()
			send(if S.tab == "inputs" then "cycle_input" else "cycle_output")
		end,
	})
	return { mute, cycle }
end

-- La barra de pestañas: los cinco botones y, al lado, las acciones globales.
local function tabsRow(ctx: any): any
	local buttons: { any } = {}
	for _, def in ipairs(TABS) do
		table.insert(buttons, tabButton(ctx, def))
	end
	-- Las acciones globales viven en la sidebar del flotante; en el compacto
	-- van al lado de los tabs. Duplicarlas en los dos lados era ruido.
	local actions = if S.mode == "float" then {} else globalActions(ctx, false)
	return ui.row({ gap = tokens.space.sm, align = "center" }, {
		ui.row({ gap = tokens.space.xs, align = "center" }, buttons),
		ui.spacer({ flexGrow = 1 }),
		ui.row({ gap = tokens.space.xs, align = "center" }, actions),
	})
end

-- ── cuerpo ───────────────────────────────────────────────────────────

-- El cuerpo: un scroll que se lleva el alto restante (patrón del panel de
-- ejemplo del host: columna raíz con flexGrow y scroll con flexGrow).
local function body(ctx: any): any
	local built = VIEWS[S.tab].build(ctx)
	return ui.scroll({
		key = "body-" .. S.tab,
		flexGrow = 1,
		gap = ctx.gap,
		align = "stretch",
	}, built.nodes)
end

-- El pie: el feedback del service o la pista de uso.
local function footer(ctx: any): any
	local text = tostring(ctx.data.feedback or "")
	local isError = ctx.data.feedbackError == true
	if text == "" then
		text = T("panel.hint")
		isError = false
	end
	return ui.row({ gap = tokens.space.sm, align = "center" }, {
		ui.glyph({
			name = if isError then "alert-triangle" else "info",
			size = tokens.icon.xs,
			color = if isError then theme.danger() else theme.dim(),
		}),
		ui.label({
			text = text,
			fontSize = tokens.font.small,
			color = if isError then theme.danger() else theme.dim(),
			maxLines = 1,
			flexGrow = 1,
		}),
	})
end

-- ── render ───────────────────────────────────────────────────────────

render = function(): ()
	-- El módulo se carga con `require` y el watcher puede disparar antes de
	-- que el panel exista: sin esta compuerta `panel.render` revienta.
	if not S.open then
		return
	end
	local ctx = context()

	local root: { any } = { header(ctx) }
	if S.mode == "float" then
		-- El flotante: la sidebar de 190 con la fila maestra (salida y
		-- entrada por defecto) y las acciones globales; al lado, el
		-- contenido con las pestañas y la lista.
		local sidebar = ui.column({ width = size.SIDEBAR_W, gap = ctx.gap, align = "stretch" }, {
			device.masterCard(ctx, "sink", defaultRow(ctx.data, "sink"), nil),
			device.masterCard(ctx, "source", defaultRow(ctx.data, "source"), nil),
			ui.row({ gap = tokens.space.xs, align = "center" }, globalActions(ctx, true)),
		})
		local content = ui.column({ width = ctx.width, flexGrow = 1, gap = ctx.gap, align = "stretch" }, {
			tabsRow(ctx),
			body(ctx),
		})
		table.insert(root, ui.row({ flexGrow = 1, gap = ctx.gap, align = "stretch" }, { sidebar, content }))
	else
		-- El compacto: la fila maestra arriba, las pestañas y la lista.
		table.insert(root, masterRow(ctx))
		table.insert(root, tabsRow(ctx))
		table.insert(root, body(ctx))
	end
	table.insert(root, footer(ctx))

	panel.render(ui.column({ flexGrow = 1, gap = tokens.space.md, align = "stretch" }, root))
end

-- ── ciclo de vida ────────────────────────────────────────────────────

function M.open(_context: any, mode: string?): ()
	S.mode = if mode == "float" then "float" else "compact"
	S.open = true
	S.tab = "outputs"
	S.draft = {}
	S.anim.t = if prefs.animations() then 0 else 1
	S.data = state.get() or {}
	-- El tick de frames no se apaga: `setNeedsFrameTick(false)` es una puerta
	-- de una sola dirección y volver a `true` no reinicia el bucle.
	panel.setNeedsFrameTick(prefs.animations())
	send("refresh")
	render()
end

function M.close(): ()
	S.open = false
	S.draft = {}
end

function M.configChanged(): ()
	render()
end

function M.frameTick(delta: any): ()
	if not prefs.animations() then
		return
	end
	local advance = tonumber(delta) or 0
	if advance > 0 and advance < 1 then
		advance = advance * 1000
	end
	if S.anim.t >= 1 then
		return
	end
	S.anim.t = math.min(1, S.anim.t + advance / S.anim.ms)
	render()
end

-- El service publica aunque el panel esté cerrado: sólo se pinta si está
-- abierto. Un refresco trae volúmenes nuevos: los borradores viejos ya no
-- representan nada.
state.watch(function(value: any)
	S.data = value
	S.draft = {}
	if S.open then
		render()
	end
end)

return M
