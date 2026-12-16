--!strict
-- Primitivas visuales del panel: las pantallas componen con estas; el color sale de theme.* y las medidas de tokens.*.

local prefs = require("./prefs.luau")
local theme = require("./theme.luau")
local tokens = require("./tokens.luau")

local M = {}

-- El padding vertical de una fila, según la densidad elegida en Ajustes.
local function densityPadding(): number
	local density = prefs.density()
	if density == "compact" then
		return tokens.space.sm
	elseif density == "comfortable" then
		return tokens.space.lg
	end
	return tokens.space.md
end

-- Una lista sin huecos: un nil en el medio rompe ipairs y se pierde lo que viene detrás (un closeAction puede ser nil).
local function compact(items: { any }?): { any }
	local out: { any } = {}
	if type(items) ~= "table" then
		return out
	end
	local indexes: { number } = {}
	for key in pairs(items) do
		if type(key) == "number" then
			indexes[#indexes + 1] = key
		end
	end
	table.sort(indexes)
	for _, index in ipairs(indexes) do
		if items[index] ~= nil then
			out[#out + 1] = items[index]
		end
	end
	return out
end

-- La cabecera: UNA línea con el título, el estado al lado y las acciones a la
-- derecha. En 560 px, título y subtítulo apilados dejaban los íconos pegados
-- al borde: ahora comparten la fila y el estado se acota con `maxWidth`.
function M.header(title: string, subtitle: string?, actions: { any }?, subtitleColor: string?, opts: any?): any
	local p = type(opts) == "table" and opts or {}
	local left: { any } = {
		ui.label({
			text = title,
			fontSize = tokens.font.title,
			fontWeight = "bold",
			color = theme.text(),
			maxLines = 1,
			maxWidth = p.titleWidth,
		}),
	}
	if subtitle and subtitle ~= "" then
		table.insert(left, ui.label({
			text = subtitle,
			fontSize = tokens.font.small,
			color = subtitleColor or theme.muted(),
			maxLines = 1,
			maxWidth = p.statusWidth,
		}))
	end
	return ui.row({ gap = tokens.space.md, align = "center", height = p.height }, {
		ui.row({ gap = tokens.space.sm, align = "center" }, left),
		ui.spacer({ flexGrow = 1 }),
		ui.row({ gap = tokens.space.xs, align = "center" }, compact(actions)),
	})
end

-- El botón de cierre: nil si shell.show_close_buttons está apagado, porque en una lista literal un nil corta ipairs.
function M.closeAction(tooltip: string?): any
	local ok, value = pcall(function()
		return noctalia.getSetting("shell.show_close_buttons")
	end)
	if ok and value == false then
		return nil
	end
	return ui.button({
		glyph = "close",
		variant = "ghost",
		controlSize = "sm",
		tooltip = tooltip or "",
		onClick = function()
			panel.close()
		end,
	})
end

-- Un botón de ícono con tooltip.
function M.iconButton(glyph: string, tooltip: string, onClick: () -> (), opts: any?): any
	local p = type(opts) == "table" and opts or {}
	p.glyph = glyph
	p.tooltip = tooltip
	p.onClick = onClick
	if p.variant == nil then
		p.variant = "ghost"
	end
	if p.controlSize == nil then
		p.controlSize = "sm"
	end
	return ui.button(p)
end

-- Una etiqueta corta tipo pastilla.
--
-- El fondo es OPACO (`surface_container_high`): con alfa 0.6 el chip se
-- fundía con la card en tema claro y el texto encima perdía contraste. El
-- color del texto lo garantiza el tema (el que se pasa ya viene ajustado
-- al umbral contra la superficie donde se dibuja).
function M.chip(text: string, color: string?, opts: any?): any
	local p = type(opts) == "table" and opts or {}
	-- El alto es el de la fila que lo hospeda (`chipsH`), no el que sale de
	-- sumar padding a mano: una pastilla de 16 px con letra de 10 se leía
	-- como una etiqueta suelta y no como un chip.
	return ui.row({
		paddingH = tokens.space.sm,
		paddingV = 0,
		height = tokens.layout.chipsH,
		gap = tokens.space.xs,
		align = "center",
		fill = theme.chip(),
		radius = tokens.radius.pill,
	}, {
		ui.label({ text = text, fontSize = tokens.font.small, color = color or theme.muted(), maxLines = 1 }),
	})
end

-- Una tarjeta: superficie translúcida derivada del rol, nunca un bloque sólido.
-- Acepta `padding` (los cuatro lados) sin `paddingH/V`, y `height`/`key`/`opacity`
-- porque las cards de esta pantalla llevan alto presupuestado y clave de scroll.
function M.card(children: { any }, opts: any?): any
	local p = type(opts) == "table" and opts or {}
	local flat = p.padding ~= nil
	return ui.column({
		key = p.key,
		gap = p.gap or tokens.layout.cardGap,
		padding = p.padding,
		paddingH = p.paddingH or (if flat then nil else tokens.layout.cardPaddingH),
		paddingV = p.paddingV or (if flat then nil else tokens.layout.cardPaddingV),
		align = "stretch",
		width = p.width,
		height = p.height,
		opacity = p.opacity,
		fill = p.fill or theme.alpha("surface_container", 0.5),
		radius = p.radius or tokens.radius.lg,
		border = p.border,
		borderWidth = p.borderWidth or 0,
		flexGrow = p.flexGrow,
		onClick = p.onClick,
	}, children)
end

-- Un bloque con título y sus hijos apilados.
function M.section(title: string, children: { any }): any
	local nodes: { any } = {
		ui.label({ text = title, fontSize = tokens.font.label, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
	}
	for _, child in ipairs(children) do
		table.insert(nodes, child)
	end
	return ui.column({ gap = tokens.space.md, align = "stretch" }, nodes)
end

-- El título de una columna (flotante): una línea de alto fijo.
function M.columnTitle(text: string, height: number): any
	return ui.label({
		text = text,
		fontSize = tokens.font.label,
		fontWeight = "bold",
		color = theme.text(),
		maxLines = 1,
		height = height,
	})
end

-- Una fila de Ajustes: etiqueta y descripción a la izquierda, control a la derecha.
-- `opts.labelWidth` acota la etiqueta: sin eso el control queda pegado al
-- borde de una columna ancha y la fila se lee como dos cosas sueltas.
function M.settingRow(label: string, description: string?, control: any, opts: any?): any
	local p = type(opts) == "table" and opts or {}
	local text: { any } = {
		ui.label({
			text = label,
			fontSize = tokens.font.body,
			fontWeight = "medium",
			color = theme.text(),
			maxLines = 1,
			maxWidth = p.labelWidth,
		}),
	}
	if description and description ~= "" then
		table.insert(text, ui.label({ text = description, fontSize = tokens.font.small, color = theme.muted(), maxLines = 2 }))
	end
	return ui.row({ gap = tokens.space.lg, align = "center", paddingV = densityPadding() }, {
		ui.column({ gap = 1, flexGrow = 1 }, text),
		control,
	})
end

-- Un aviso con tono: sin tono es neutro; error/warning/info toman el rol semántico.
function M.banner(text: string, tone: string?, actions: { any }?): any
	local color = theme.border()
	local labelColor = theme.muted()
	if tone == "error" then
		color = theme.danger()
		labelColor = theme.danger()
	elseif tone == "warning" then
		color = theme.warn()
		labelColor = theme.warn()
	elseif tone == "info" then
		color = theme.info()
		labelColor = theme.info()
	end
	local nodes: { any } = {
		ui.label({ text = text, fontSize = tokens.font.small, color = labelColor, maxLines = 3, flexGrow = 1 }),
	}
	for _, action in ipairs(compact(actions)) do
		table.insert(nodes, action)
	end
	return ui.row({
		gap = tokens.space.sm,
		align = "center",
		padding = tokens.space.md,
		radius = tokens.radius.sm,
		border = color,
		borderWidth = 1,
	}, nodes)
end

-- El estado vacío de una lista. Con `opts.height` ocupa toda la región que
-- le quedó a la lista: sin eso queda un bloque de 110 px y el resto del
-- cuerpo se ve como un hueco muerto.
function M.emptyState(message: string, opts: any?): any
	local p = type(opts) == "table" and opts or {}
	return ui.column({
		gap = tokens.space.xs,
		padding = tokens.space.xl,
		align = "center",
		justify = "center",
		height = p.height,
		flexGrow = p.flexGrow,
	}, {
		ui.glyph({ name = p.glyph or "inbox", size = tokens.icon.xl, color = theme.dim() }),
		ui.label({ text = message, fontSize = tokens.font.body, color = theme.muted(), textAlign = "center", maxLines = 2 }),
	})
end

-- El fallo de una lectura o de un comando.
function M.errorState(message: string, opts: any?): any
	local p = type(opts) == "table" and opts or {}
	return ui.column({
		gap = tokens.space.xs,
		padding = tokens.space.lg,
		align = "center",
		justify = "center",
		height = p.height,
		flexGrow = p.flexGrow,
	}, {
		ui.glyph({ name = "alert-circle", size = tokens.icon.xl, color = theme.danger() }),
		ui.label({ text = message, fontSize = tokens.font.body, color = theme.danger(), textAlign = "center", maxLines = 3 }),
	})
end

-- La espera de un comando en curso.
function M.loadingState(opts: any?): any
	local p = type(opts) == "table" and opts or {}
	return ui.column({
		gap = tokens.space.xs,
		padding = tokens.space.lg,
		align = "center",
		justify = "center",
		height = p.height,
		flexGrow = p.flexGrow,
	}, {
		ui.glyph({ name = "loader", size = tokens.icon.lg, color = theme.dim() }),
		ui.label({ text = "…", fontSize = tokens.font.body, color = theme.muted() }),
	})
end

-- El esqueleto de carga: barras de placeholder con el ancho del contenido.
-- El ancho se CALCULA (la fracción del ancho real): `flexGrow` no reparte
-- el ancho de forma confiable y las barras quedaban de 60 px.
function M.skeleton(rows: number, width: number): any
	local ratios = { 4, 2, 3, 1 }
	local total = 0
	for index = 1, rows do
		total += ratios[index] or 2
	end
	local nodes: { any } = {}
	for index = 1, rows do
		local ratio = ratios[index] or 2
		local tall = index == 1
		local bar = math.floor((width * ratio) / total)
		table.insert(nodes, ui.row({ gap = tokens.space.sm, align = "center" }, {
			ui.box({
				height = if tall then tokens.layout.skeletonTall else tokens.layout.skeletonShort,
				width = bar,
				radius = tokens.radius.sm,
				fill = theme.chip(),
			}),
		}))
	end
	return ui.column({ gap = tokens.space.sm, align = "stretch" }, nodes)
end

-- Una métrica: el valor manda y la etiqueta va debajo. El ancho lo calcula
-- el llamador (`panel_size.metricWidth`): nunca `flexGrow`, que no reparte.
function M.metric(label: string, value: string, opts: any?): any
	local p = type(opts) == "table" and opts or {}
	return M.card({
		ui.label({ text = value, fontSize = tokens.font.title, fontWeight = "bold", color = p.color or theme.text(), maxLines = 1 }),
		ui.label({ text = label, fontSize = tokens.font.micro, color = theme.muted(), maxLines = 1 }),
	}, {
		paddingH = tokens.space.md,
		paddingV = tokens.space.sm,
		gap = 2,
		width = p.width,
		height = p.height,
	})
end

-- Una fila de lista: título, subtítulo y un texto a la derecha.
function M.listRow(title: string, subtitle: string, trailing: string?): any
	return ui.row({ gap = tokens.space.sm, align = "center", padding = densityPadding(), radius = tokens.radius.sm }, {
		ui.column({ gap = 1, flexGrow = 1 }, {
			ui.label({ text = title, fontSize = tokens.font.body, fontWeight = "medium", color = theme.text(), maxLines = 1 }),
			ui.label({ text = subtitle, fontSize = tokens.font.small, color = theme.muted(), maxLines = 1 }),
		}),
		ui.label({ text = trailing or "", fontSize = tokens.font.small, color = theme.muted(), maxLines = 1 }),
	})
end

-- El pie del panel: un texto y, si hace falta, extras a la derecha.
function M.footer(text: string, extras: { any }?, opts: any?): any
	local p = type(opts) == "table" and opts or {}
	local nodes: { any } = {
		ui.label({ text = text, fontSize = tokens.font.small, color = theme.muted(), maxLines = 1, flexGrow = 1 }),
	}
	for _, extra in ipairs(compact(extras)) do
		table.insert(nodes, extra)
	end
	return ui.row({ gap = tokens.space.sm, align = "center", paddingV = tokens.space.xs, height = p.height }, nodes)
end

-- Un separador que empuja lo que viene después.
function M.spacer(): any
	return ui.spacer({ flexGrow = 1 })
end

-- Las pestañas: todas fantasma, y la activa marcada con `selected`.
function M.tabs(items: { { value: string, label: string } }, active: string, onSelect: (string) -> ()): any
	local buttons: { any } = {}
	for _, item in ipairs(items) do
		table.insert(buttons, ui.button({
			text = item.label,
			variant = "ghost",
			selected = item.value == active,
			controlSize = "sm",
			onClick = function()
				onSelect(item.value)
			end,
		}))
	end
	return ui.row({ gap = tokens.space.xs, align = "center" }, buttons)
end

return M
