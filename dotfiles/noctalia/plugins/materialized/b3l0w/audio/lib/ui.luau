--!strict
-- Primitives visuales del panel: header, cards, filas, banners, tabs.
--
-- Las pantallas componen con estos helpers; no repiten árboles de `ui.*`.
-- Los números salen de `tokens`, los colores de `theme` y las preferencias
-- de `prefs`: una vista nueva no lleva literales de padding ni de color.

local tokens = require("./tokens.luau")
local theme = require("./theme.luau")
local prefs = require("./prefs.luau")

local M = {}

-- El padding vertical de una fila, según la densidad elegida.
local function pad(): number
	return tokens.densityFor(prefs.density()).pad
end

-- ── cabecera ─────────────────────────────────────────────────────────

-- La cabecera de una vista: título, subtítulo opcional y acciones a la derecha.
function M.header(title: string, subtitle: string?, actions: { any }?): any
	local left: { any } = {
		ui.label({ text = title, fontSize = tokens.font.title, fontWeight = "bold", color = theme.text(), flexGrow = 1 }),
	}
	if subtitle ~= nil and subtitle ~= "" then
		table.insert(left, ui.label({ text = subtitle, fontSize = tokens.font.small, color = theme.muted(), maxLines = 1 }))
	end
	return ui.row({ gap = tokens.space.sm, align = "center", justify = "space_between" }, {
		ui.column({ gap = 1, flexGrow = 1 }, left),
		ui.row({ gap = tokens.space.xs, align = "center" }, actions or {}),
	})
end

-- El botón de cerrar: nil si el usuario apagó los botones de la shell.
-- El llamador lo inserta con `if` (una lista literal con nil deja un hueco).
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
		tooltip = tooltip or "",
		onClick = function()
			panel.close()
		end,
	})
end

-- ── bloques ──────────────────────────────────────────────────────────

-- Un bloque con título.
function M.section(title: string, children: { any }): any
	local nodes: { any } = {
		ui.label({ text = title, fontSize = tokens.font.label, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
	}
	for _, child in ipairs(children) do
		table.insert(nodes, child)
	end
	return ui.column({ gap = tokens.space.md, align = "stretch" }, nodes)
end

-- Una fila de opción: texto a la izquierda, control a la derecha.
function M.settingRow(label: string, description: string?, control: any): any
	local text: { any } = {
		ui.label({ text = label, fontSize = tokens.font.body, fontWeight = "medium", color = theme.text(), maxLines = 1 }),
	}
	if description ~= nil and description ~= "" then
		table.insert(text, ui.label({ text = description, fontSize = tokens.font.small, color = theme.muted(), maxLines = 2 }))
	end
	return ui.row({ gap = tokens.space.lg, align = "center", paddingV = pad() }, {
		ui.column({ gap = 1, flexGrow = 1 }, text),
		control,
	})
end

-- Una card: fondo con alpha y radio, nunca un bloque opaco.
function M.card(children: { any }, opts: any?): any
	local p = if type(opts) == "table" then opts else {}
	return ui.column({
		gap = p.gap or tokens.space.sm,
		padding = p.padding or pad(),
		align = "stretch",
		fill = p.fill or theme.alpha("surface_container", 0.5),
		radius = p.radius or tokens.radius.md,
		border = p.border,
		borderWidth = p.borderWidth or 0,
	}, children)
end

-- Un chip: una etiqueta corta con fondo tenue.
function M.chip(text: string, color: string?): any
	return ui.row({
		paddingH = tokens.space.sm,
		paddingV = 2,
		gap = tokens.space.xs,
		align = "center",
		fill = theme.alpha("surface_container_high", 0.6),
		radius = tokens.radius.pill,
	}, {
		ui.label({ text = text, fontSize = tokens.font.micro, color = color or theme.muted(), maxLines = 1 }),
	})
end

-- Una métrica: etiqueta, valor grande y detalle.
function M.metric(label: string, value: string, detail: string?): any
	return M.card({
		ui.label({ text = label, fontSize = tokens.font.small, color = theme.muted(), maxLines = 1 }),
		ui.label({ text = value, fontSize = tokens.font.hero, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
		ui.label({ text = detail or "", fontSize = tokens.font.micro, color = theme.dim(), maxLines = 1 }),
	}, { padding = tokens.space.md })
end

-- Una fila de lista: título, subtítulo y texto final.
function M.listRow(title: string, subtitle: string, trailing: string?): any
	return ui.row({ gap = tokens.space.sm, align = "center", padding = pad(), radius = tokens.radius.sm }, {
		ui.column({ gap = 1, flexGrow = 1 }, {
			ui.label({ text = title, fontSize = tokens.font.body, fontWeight = "medium", color = theme.text(), maxLines = 1 }),
			ui.label({ text = subtitle, fontSize = tokens.font.small, color = theme.muted(), maxLines = 1 }),
		}),
		ui.label({ text = trailing or "", fontSize = tokens.font.small, color = theme.muted(), maxLines = 1 }),
	})
end

-- Un aviso con borde: error, warning o info.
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
	for _, action in ipairs(actions or {}) do
		table.insert(nodes, action)
	end
	return ui.row({ gap = tokens.space.sm, align = "center", padding = tokens.space.md, radius = tokens.radius.sm, border = color, borderWidth = 1 }, nodes)
end

-- ── estados vacíos ───────────────────────────────────────────────────

function M.emptyState(message: string): any
	return ui.column({ gap = tokens.space.xs, padding = tokens.space.xl, align = "center", justify = "center", flexGrow = 1 }, {
		ui.glyph({ name = "inbox", size = 28, color = theme.dim() }),
		ui.label({ text = message, fontSize = tokens.font.body, color = theme.muted(), textAlign = "center", maxLines = 2 }),
	})
end

function M.errorState(message: string): any
	return ui.column({ gap = tokens.space.xs, padding = tokens.space.lg, align = "center", justify = "center", flexGrow = 1 }, {
		ui.glyph({ name = "alert-circle", size = 28, color = theme.danger() }),
		ui.label({ text = message, fontSize = tokens.font.body, color = theme.danger(), textAlign = "center", maxLines = 3 }),
	})
end

function M.loadingState(): any
	return ui.column({ gap = tokens.space.xs, padding = tokens.space.lg, align = "center", justify = "center", flexGrow = 1 }, {
		ui.glyph({ name = "loader", size = 24, color = theme.dim() }),
		ui.label({ text = "…", fontSize = tokens.font.body, color = theme.muted() }),
	})
end

-- ── pie y navegación ─────────────────────────────────────────────────

function M.footer(text: string): any
	return ui.row({ gap = tokens.space.sm, align = "center", paddingV = tokens.space.xs }, {
		ui.label({ text = text, fontSize = tokens.font.small, color = theme.muted(), maxLines = 1, flexGrow = 1 }),
	})
end

function M.spacer(): any
	return ui.spacer({ flexGrow = 1 })
end

-- Una fila de pestañas: siempre `ghost` + `selected`. Un `primary` en una
-- fila de tabs compite con el acento de la vista.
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

-- Un paginador: página actual sobre el total.
function M.pager(page: number, total: number, onPrev: () -> (), onNext: () -> ()): any
	return ui.row({ gap = tokens.space.sm, align = "center", justify = "center" }, {
		ui.button({ glyph = "chevron-left", variant = "ghost", enabled = page > 1, onClick = onPrev }),
		ui.label({ text = tostring(page) .. " / " .. tostring(total), fontSize = tokens.font.small, color = theme.muted() }),
		ui.button({ glyph = "chevron-right", variant = "ghost", enabled = page < total, onClick = onNext }),
	})
end

return M
