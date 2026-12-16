--!strict
-- Primitivas visuales del shell. Las vistas componen; no repiten arboles.
-- Ningun color literal: todo sale de `theme` (roles).

local tokens = require("./tokens.luau")
local theme = require("./theme.luau")

local M = {}

local L = tokens.layout

-- `props` opcional gana sobre el gap/align fijo de la primitiva: una pagina
-- puede pasar ancho, alto, `key`, `paddingH`, fill o borde, pero no el spacing
-- interno de la fila.
local function merge(base: any, extra: any?): any
	local out = {}
	for k, v in pairs(base) do out[k] = v end
	for k, v in pairs(extra or {}) do out[k] = v end
	return out
end

-- Cabecera del panel: titulo + subtitulo a la izquierda, acciones a la derecha.
function M.header(title: string, subtitle: string?, actions: { any }?): any
	local left: { any } = {
		ui.label({ text = title, fontSize = tokens.font.title, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
	}
	if subtitle and subtitle ~= "" then
		table.insert(left, ui.label({ text = subtitle, fontSize = tokens.font.small, color = theme.muted(), maxLines = 1 }))
	end
	return ui.row({ height = L.headerH, gap = tokens.space.md, align = "center", justify = "space_between" }, {
		ui.row({ gap = tokens.space.md, align = "center" }, left),
		ui.row({ gap = tokens.space.xs, align = "center" }, actions or {}),
	})
end

-- El close del host se muestra solo si el shell no lo oculta. Devuelve nil y el
-- llamador lo inserta con `if x ~= nil` (nunca en una lista literal).
function M.closeAction(tooltip: string?, onClose: (() -> ())?, key: string?): any
	if noctalia.getSetting("shell.show_close_buttons") == false then return nil end
	return ui.button({ key = key, glyph = "x", variant = "ghost", controlSize = "sm", tooltip = tooltip or "", onClick = onClose or function() panel.close() end })
end

-- Chip de estado: `ok` para backend listo, `warn` para el fallback.
function M.statusChip(text: string, tone: string?): any
	local color = theme.muted()
	if tone == "ok" then color = theme.ok()
	elseif tone == "warn" then color = theme.warn()
	end
	return ui.row({
		height = L.chipH,
		paddingH = L.chipPadH,
		gap = tokens.space.xs,
		align = "center",
		fill = theme.alpha("surface_container_high", 0.65),
		radius = tokens.radius.pill,
	}, {
		ui.label({ text = text, fontSize = tokens.font.small, color = color, maxLines = 1 }),
	})
end

-- Tarjeta de la home: icono, titulo, subtitulo y chevron. El ancho/alto vienen
-- de `layout` (grilla 2 x 5), nunca de un literal de la vista.
function M.homeCard(card: { id: string, icon: string, title: string, subtitle: string }, width: number, height: number, onClick: () -> ()): any
	local textW = width - L.cardPad * 2 - L.iconBox - L.chevron - tokens.space.lg * 2
	return ui.row({
		key = "card:" .. card.id,
		width = width,
		height = height,
		padding = L.cardPad,
		gap = tokens.space.lg,
		align = "center",
		fill = theme.alpha("surface_container", 0.45),
		radius = tokens.radius.lg,
		border = theme.alpha("outline_variant", 0.55),
		borderWidth = 1,
		onClick = onClick,
		tooltip = card.title,
	}, {
		ui.row({
			width = L.iconBox,
			height = L.iconBox,
			align = "center",
			justify = "center",
			fill = theme.alpha("surface_container_high", 0.75),
			radius = tokens.radius.md,
		}, {
			ui.glyph({ name = card.icon, size = L.iconSize, color = theme.accent() }),
		}),
		ui.column({ width = textW, gap = tokens.space.xxs, align = "start" }, {
			ui.label({ text = card.title, fontSize = tokens.font.label, fontWeight = "bold", color = theme.text(), maxWidth = textW, maxLines = 1 }),
			ui.label({ text = card.subtitle, fontSize = tokens.font.small, color = theme.muted(), maxWidth = textW, maxLines = 1 }),
		}),
		ui.glyph({ name = "chevron-right", size = L.chevron, color = theme.dim() }),
	})
end

-- Pie del panel: version del plugin y ruta del backend.
function M.footer(text: string): any
	return ui.row({ height = L.footerH, gap = tokens.space.sm, align = "center" }, {
		ui.label({ text = text, fontSize = tokens.font.micro, color = theme.dim(), maxLines = 1 }),
	})
end

-- ── primitivas de composicion ───────────────────────────────────────────────
-- Una pagina no arma una fila con `gap` numerico: pide la primitiva y esta
-- fija el spacing una sola vez (references/ui-and-layout.md §Escala de espacio).
-- `props` personaliza geometria/estado (width, height, key, fill, border,
-- onClick, paddingH) pero no el gap interno.

-- Fila de trabajo: input + botones a la derecha, con `ui.spacer` en el medio.
function M.toolbar(children: { any }, props: any?): any
	return ui.row(merge({ gap = tokens.gap.row, align = "center" }, props), children)
end

-- Fila de botones hermanos (apply/save/cancel): el gap mas ajustado del sistema.
function M.actions(children: { any }, props: any?): any
	return ui.row(merge({ gap = tokens.gap.inline, align = "center" }, props), children)
end

-- Campo de formulario: label arriba, control abajo.
function M.field(label: any, control: any, props: any?): any
	return ui.column(merge({ gap = tokens.gap.field, align = "stretch" }, props), { label, control })
end

-- Bloque de pagina: titulo opcional + hijos, separados por gap.section.
function M.section(title: string?, children: { any }, props: any?): any
	local nodes: { any } = {}
	if title ~= nil and title ~= "" then
		table.insert(nodes, ui.label({ text = title, fontSize = tokens.font.label, fontWeight = "bold", color = theme.text(), maxLines = 1 }))
	end
	for _, child in ipairs(children) do table.insert(nodes, child) end
	return ui.column(merge({ gap = tokens.gap.section, align = "stretch" }, props), nodes)
end

-- Fila de lista: mismo padding y gap en todas las listas del plugin.
function M.listRow(children: { any }, props: any?): any
	return ui.row(merge({
		gap = tokens.gap.row,
		paddingH = tokens.space.md,
		paddingV = tokens.space.sm,
		align = "center",
		radius = tokens.radius.sm,
	}, props), children)
end

-- Tarjeta: superficie del host con alpha, nunca un bloque solido.
function M.card(children: { any }, props: any?): any
	return ui.column(merge({
		gap = tokens.gap.field,
		padding = tokens.space.md,
		align = "stretch",
		fill = theme.alpha("surface_container", 0.5),
		radius = tokens.radius.md,
	}, props), children)
end

return M
