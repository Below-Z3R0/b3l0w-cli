--!nonstrict
-- Primitivas visuales compartidas por las vistas. Reciben el estado por
-- parámetro; no leen `S`.

local tokens = require("./tokens.luau")
local theme = require("./theme.luau")
local format = require("./format.luau")
local prefs = require("./prefs.luau")

local T = noctalia.tr
local M = {}

function M.chip(text: string, color: string, fill: string?): any
	return ui.row({
		fill = fill or "surface_container/0.70",
		radius = tokens.radius.sm,
		paddingH = tokens.chip.padH,
		paddingV = tokens.chip.padV,
		align = "center",
	}, {
		ui.label({ text = format.ellipsis(text, tokens.chip.maxChars), fontSize = tokens.font.small, color = color, maxLines = 1 }),
	})
end

function M.dot(color: string, size: number?): any
	local px = size or tokens.labelChip.dot
	return ui.box({ width = px, height = px, radius = math.ceil(px / 2), fill = color })
end

function M.labelChips(labels: { any }, maxChips: number): any
	local children = {}
	for index, label in ipairs(labels) do
		if index > maxChips then
			break
		end
		local color = "#" .. tostring(label.color or "")
		if string.len(tostring(label.color or "")) ~= 6 then
			color = theme.dim()
		end
		children[#children + 1] = ui.row({
			fill = "surface_container/0.70",
			radius = tokens.radius.xs,
			paddingH = tokens.labelChip.padH,
			paddingV = tokens.labelChip.padV,
			gap = tokens.labelChip.gap,
			align = "center",
		}, {
			M.dot(color, tokens.labelChip.dot),
			ui.label({ text = tostring(label.name or ""), fontSize = tokens.labelChip.font, color = "on_surface_variant", maxLines = 1 }),
		})
	end
	if #labels > maxChips then
		children[#children + 1] = ui.label({ text = "+" .. tostring(#labels - maxChips), fontSize = tokens.labelChip.font, color = "on_surface_variant" })
	end
	return ui.row({ gap = tokens.labelChip.gap, align = "center" }, children)
end

function M.emptyState(illustration: boolean, height: number?): any
	local children = {}
	if illustration and tokens.bool("appearance_show_empty_illustration", true) then
		children[#children + 1] = ui.glyph({ name = "inbox", size = tokens.icon.hero, color = "on_surface_variant", opacity = 0.7 })
	end
	children[#children + 1] = ui.label({ text = T("panel.empty"), fontSize = tokens.font.label, color = "on_surface_variant" })
	return ui.column({ height = height, gap = tokens.space.lg, align = "center", justify = "center", padding = tokens.space.xxl }, children)
end

function M.rowCard(children: { any }, active: boolean, unread: boolean, onClick: any, onHover: any): any
	local border, borderWidth = tokens.cardBorder(active, unread)
	return ui.row({
		gap = tokens.pad(),
		padding = tokens.pad(),
		radius = tokens.radiusFor(),
		fill = tokens.hoverFill(active, unread),
		border = border,
		borderWidth = borderWidth,
		align = "center",
		onClick = onClick,
		onHover = onHover,
	}, children)
end

-- Handler de hover para una fila: el estado y el render llegan del núcleo.
function M.cardHover(key: string, S: any, render: any): any
	return function(value: any)
		if not prefs.animations() then
			return
		end
		S.hovered = if value == "true" then key else nil
		render()
	end
end

-- Un solo scroll de cuerpo por vista, con alto numérico (panel de alto fijo).
function M.scrollList(rows: { any }, width: number, height: number, gap: number?): any
	if #rows == 0 then
		return M.emptyState(true, height)
	end
	return ui.scroll({
		width = width,
		key = "dash-scroll",
		height = height,
		gap = gap or tokens.spacing(),
		align = "stretch",
	}, rows)
end

-- El host no recorta un scroll con más filas que su `height`: la lista empuja
-- el pie fuera del panel. Por eso las listas se paginan al viewport.
function M.pageBounds(total: number, perPage: number, S: any): (number, number, number, number)
	local size = math.max(1, perPage)
	local pages = math.max(1, math.ceil(total / size))
	local page = math.clamp(tonumber(S.page) or 1, 1, pages)
	S.page = page
	return (page - 1) * size + 1, math.min(total, page * size), pages, page
end

function M.pager(from: number, to: number, total: number, pages: number, page: number, S: any, render: any): any
	if pages <= 1 then
		return nil
	end
	return ui.row({ height = 26, gap = tokens.space.sm, align = "center" }, {
		ui.button({
			key = "list-prev",
			glyph = "chevron-left",
			controlSize = tokens.control.sm,
			variant = "ghost",
			enabled = page > 1,
			tooltip = T("board.pager_prev"),
			onClick = function()
				S.page = math.max(1, page - 1)
				render()
			end,
		}),
		ui.label({
			text = T("board.pager", { from = tostring(from), to = tostring(to), total = tostring(total) }),
			fontSize = tokens.font.small,
			color = "on_surface_variant",
			maxLines = 1,
		}),
		ui.button({
			key = "list-next",
			glyph = "chevron-right",
			controlSize = tokens.control.sm,
			variant = "ghost",
			enabled = page < pages,
			tooltip = T("board.pager_next"),
			onClick = function()
				S.page = math.min(pages, page + 1)
				render()
			end,
		}),
	})
end

-- Devuelve nil cuando no hay error: el llamador lo inserta condicionalmente.
function M.errorBanner(message: any): any
	local text = tostring(message or "")
	if text == "" then
		return nil
	end
	return ui.row({
		gap = tokens.space.md,
		align = "center",
		paddingH = tokens.space.md,
		paddingV = tokens.space.xs,
		radius = tokens.radius.sm,
		fill = "tertiary/0.18",
	}, {
		ui.glyph({ name = "alert-triangle", size = tokens.icon.xs, color = theme.warn() }),
		ui.label({ text = format.ellipsis(text, tokens.chip.maxChars), fontSize = tokens.font.small, color = "on_surface_variant", maxLines = 2 }),
	})
end

function M.metric(label: string, value: any, glyph: string, width: number, compact: boolean?): any
	local valueSize = if compact then tokens.fontScale(tokens.font.label) else tokens.fontScale(tokens.font.metric)
	local pad = if compact then tokens.space.xs else tokens.pad()
	local glyphSize = if compact then tokens.fontScale(tokens.icon.sm) else tokens.fontScale(tokens.icon.md)
	return ui.column({
		key = "metric-" .. label,
		width = width,
		gap = if compact then 0 else 2,
		padding = pad,
		radius = tokens.radiusFor(),
		fill = tokens.cardFill(),
		align = "center",
	}, {
		ui.glyph({ name = glyph, size = glyphSize, color = tokens.iconColor(false) }),
		ui.label({ text = tostring(value or 0), fontSize = valueSize, fontWeight = "bold" }),
		ui.label({ text = label, fontSize = tokens.fontScale(tokens.font.micro), color = "on_surface_variant", maxLines = 1 }),
	})
end

return M
