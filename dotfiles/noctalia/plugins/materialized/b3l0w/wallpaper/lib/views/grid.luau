--!nonstrict
-- Vista grilla: columnas fijas calculadas desde el ancho real del panel, scroll
-- vertical con alto numérico dentro de un panel `height="content"` y ventana de
-- tarjetas para no dibujar miles de golpe.

local M = {}

-- El cromo del panel (padding, recorte, zonas de hover) y la fórmula de alto
-- salen de `panel_size`: una sola fuente con el carrusel y el service.
local size = require("../panel_size.luau")
local compat = require("../compat.luau")
local colors = require("../colors.luau")
local color = require("../color.luau")

-- Relleno propio de la grilla dentro del panel: no es el cromo del panel.
M.GRID_PAD_H = 8
local TILE_GAP = size.GRID_GAP
-- Fila de chips de color (búsqueda por color, sólo grilla).
M.COLOR_BAR_H = 30
local PANEL_MAX_H = 920
local COLUMNS_MIN = size.COLUMNS_MIN
local COLUMNS_MAX = 8
-- Tarjeta objetivo cuando el usuario no fija un ancho en Disposición.
local TARGET_CARD = 240

M.GAP = TILE_GAP
M.TARGET_CARD = TARGET_CARD
M.COLUMNS_MIN = COLUMNS_MIN
M.COLUMNS_MAX = COLUMNS_MAX

local function clamp(value: number, lo: number, hi: number): number
	return math.max(lo, math.min(hi, value))
end

-- Columnas que entran con una tarjeta objetivo. Pura y sin ctx: la usan la
-- vista y la navegación por teclado, que no arma un contexto completo.
function M.columnsFor(width: number, target: number, gap: number?): number
	local step = if type(gap) == "number" and gap == gap then math.max(0, gap) else TILE_GAP
	local inner = width - 2 * size.PAD_H - 2 * M.GRID_PAD_H
	if inner <= 0 then
		return COLUMNS_MIN
	end
	local card = if type(target) == "number" and target == target and target >= 80 then target else TARGET_CARD
	-- Redondeo al más cercano: 952 px con tarjeta de 240 piden 4, no 3.
	local count = math.floor((inner + step) / (card + step) + 0.5)
	return clamp(count, COLUMNS_MIN, COLUMNS_MAX)
end

-- Anchos exactos por columna: el resto de la división se reparte de a 1 px
-- entre las primeras celdas, así la fila llena el ancho y no queda hueco a la
-- derecha.
function M.cellWidths(columns: number, width: number, gap: number?): { number }
	local step = if type(gap) == "number" and gap == gap then math.max(0, gap) else TILE_GAP
	local inner = width - 2 * size.PAD_H - 2 * M.GRID_PAD_H
	local usable = math.max(1, inner - (columns - 1) * step)
	-- Piso de 1 px por celda: con un ancho degenerado (0 o negativo) la fila
	-- se sale del contenedor, pero ninguna celda mide 0.
	local base = math.max(1, math.floor(usable / columns))
	local extra = math.max(0, usable - base * columns)
	local out: { number } = {}
	for index = 1, columns do
		out[index] = base + (if index <= extra then 1 else 0)
	end
	return out
end

-- Columnas y ancho de celda salen de la MISMA cuenta. El override manual
-- (`grid_columns` > 0) manda; si no, el ancho real y la tarjeta objetivo.
function M.geometry(ctx: any): (number, number)
	local manual = tonumber(ctx.columns()) or 0
	local columns: number
	if manual > 0 then
		columns = clamp(math.floor(manual), COLUMNS_MIN, COLUMNS_MAX)
	else
		columns = M.columnsFor(ctx.width, tonumber(ctx.layoutFor("grid").w) or 0, TILE_GAP)
	end
	local widths = M.cellWidths(columns, ctx.width, TILE_GAP)
	return columns, widths[1]
end

-- Borde base con el acento del item (paleta matugen); sin paleta, el del tema.
local function card_border(ctx: any, item: any): string
	return colors.accent_for(item.colors, ctx.theme.isDark()) or ctx.theme.border()
end

local function frame(ctx: any, item: any, width: number, height: number): any
	local applied = ctx.current == item.id
	local selected = ctx.isSelected(tostring(item.id))
	local border = card_border(ctx, item)
	local borderWidth = 1
	if selected then
		border, borderWidth = ctx.theme.accent(), 2
	elseif applied then
		border, borderWidth = ctx.theme.ok(), 2
	end
	local compat_warn = compat.warns_item(item, ctx.status, ctx.store.show_compat_warning)
	if item.purity == "nsfw" then
		border, borderWidth = ctx.theme.danger(), 3
	elseif item.purity == "sketchy" then
		border, borderWidth = ctx.theme.warn(), 2
	elseif compat_warn then
		-- Escena convertida a MP4: se reproduce el video, sin interactividad.
		border, borderWidth = ctx.theme.warn(), 2
	end
	local blocked = ctx.blocked(tostring(item.id))
	local tooltip: string? = nil
	if blocked then
		tooltip = ctx.tr("panel.gpu_badge", { pct = tostring(math.floor(tonumber(blocked.busy_pct) or 0)) })
	elseif compat_warn then
		tooltip = ctx.tr("panel.compat_badge")
	end
	local inset = 2 * 3 + 2 * borderWidth
	local img_w = math.max(24, width - inset)
	local img_h = math.max(16, height - inset)
	local path = item.thumb or item.preview
	local preview = if type(path) == "string" and path ~= ""
		then ui.image({ path = path, width = img_w, height = img_h, radius = ctx.tokens.radius.sm, fit = "cover" })
		else ui.column({ width = img_w, height = img_h, radius = ctx.tokens.radius.sm, align = "center", justify = "center" }, {
			ui.glyph({ name = "photo", size = 18, color = ctx.theme.dim() }),
		})
	return ui.column({
		key = tostring(item.id) .. "/f",
		padding = 3,
		radius = ctx.tokens.radius.lg,
		align = "center",
		justify = "center",
		border = border,
		borderWidth = borderWidth,
		fill = if applied then ctx.theme.alpha("primary", 0.12) else ctx.theme.alpha("surface", 0),
		tooltip = tooltip,
	}, { preview })
end

local function marks(ctx: any, item: any, applied: boolean, width: number): any
	local row: { any } = {}
	if ctx.isFavorite(tostring(item.id)) then
		row[#row + 1] = ui.glyph({ name = "star-filled", size = ctx.tokens.icon.xs, color = ctx.theme.accent() })
	end
	if ctx.blocked(tostring(item.id)) then
		row[#row + 1] = ui.glyph({ name = "alert-triangle", size = ctx.tokens.icon.xs, color = ctx.theme.danger() })
	elseif ctx.isSelected(tostring(item.id)) then
		row[#row + 1] = ui.glyph({ name = "check", size = ctx.tokens.icon.sm, color = ctx.theme.accent() })
	end
	local chars = math.min(22, math.max(8, math.floor((width - 16) / 6.2)))
	local title = ctx.itemTitle(item)
	if utf8.len(title) and utf8.len(title) > chars then
		local cut = utf8.offset(title, chars)
		if cut then
			title = string.sub(title, 1, cut - 1) .. "…"
		end
	end
	row[#row + 1] = ui.label({
		text = title,
		fontSize = ctx.tokens.font.small,
		color = if applied then ctx.theme.accent() else ctx.theme.text(),
		maxWidth = math.max(20, width - 16),
		maxLines = 1,
		flexGrow = 1,
	})
	return ui.row({ gap = ctx.tokens.space.xs, align = "center" }, row)
end

local function cell(ctx: any, item: any, width: number, height: number): any
	local applied = ctx.current == item.id
	local children: { any } = { frame(ctx, item, width, height) }
	if not ctx.minimal() then
		children[#children + 1] = marks(ctx, item, applied, width)
	end
	return ui.column({
		key = tostring(item.id),
		width = width,
		align = "center",
		gap = ctx.tokens.space.xs,
		onClick = function()
			ctx.activate(item)
		end,
	}, children)
end

-- Alto que ocupa el chrome sobre la grilla dentro del max_height del panel.
-- Alto estimado de la ventana del flotante (alto fijo 820 menos chrome). En
-- compacto manda `max_height`; en flotante el scroll reparte por flexGrow y
-- este número sólo dimensiona cuántas filas se dibujan.
local FLOAT_VIEW_H = 560
local MAX_WINDOW = 300

local function chrome(ctx: any): number
	local total = 56
	if ctx.activeSource() == "wallhaven" then
		total += 92
	end
	local cycle = ctx.status.cycle
	if ctx.S.selecting or (type(cycle) == "table" and cycle.active == true) then
		total += 48
	end
	if not ctx.minimal() then
		total += 44 + M.COLOR_BAR_H
	end
	return total
end

-- Chips de color: 32 segmentos + grises + "todos". Sólo en la grilla y fuera
-- del minimal, donde el cromo se esconde a propósito.
local function color_bar(ctx: any): any
	local chips: { any } = {
		ui.column({
			key = "color-clear",
			width = 26,
			height = 20,
			radius = 6,
			align = "center",
			justify = "center",
			border = if ctx.colorFilter == nil then ctx.theme.accent() else ctx.theme.border(),
			borderWidth = if ctx.colorFilter == nil then 2 else 1,
			tooltip = ctx.tr("panel.color_all"),
			onClick = function()
				ctx.setColor(nil)
			end,
		}, { ui.label({ text = "×", fontSize = ctx.tokens.font.small, color = ctx.theme.muted() }) }),
	}
	for index = 0, color.SEGMENTS - 1 do
		chips[#chips + 1] = ui.column({
			key = "color-" .. tostring(index),
			width = 12,
			height = 20,
			radius = 3,
			fill = color.segment_hex(index),
			border = if ctx.colorFilter == index then ctx.theme.text() else ctx.theme.border(),
			borderWidth = if ctx.colorFilter == index then 2 else 1,
			onClick = function()
				ctx.setColor(index)
			end,
		}, { ui.box({ width = 1, height = 1 }) })
	end
	chips[#chips + 1] = ui.column({
		key = "color-gray",
		width = 18,
		height = 20,
		radius = 3,
		fill = "#808080",
		border = if ctx.colorFilter == "gray" then ctx.theme.text() else ctx.theme.border(),
		borderWidth = if ctx.colorFilter == "gray" then 2 else 1,
		tooltip = ctx.tr("panel.color_gray"),
		onClick = function()
			ctx.setColor("gray")
		end,
	}, { ui.box({ width = 1, height = 1 }) })
	return ui.row({ key = "color-bar", gap = 2, align = "center", paddingH = M.GRID_PAD_H, height = M.COLOR_BAR_H }, chips)
end

function M.body(ctx: any): any
	local items = ctx.items
	local total = #items
	local columns, width = M.geometry(ctx)
	local widths = M.cellWidths(columns, ctx.width, TILE_GAP)
	local height = ctx.size.cardHeight(width, tonumber(ctx.layoutFor("grid").h) or 0, ctx.minimal())
	local row_h = height + (if ctx.minimal() then 10 else 60)
	local total_rows = math.ceil(total / columns)

	-- Filas que entran en la ventana del panel, más dos de buffer. El tope de
	-- 300 celdas por render se respeta bajando filas, no dejando de dibujar.
	local view_h = if ctx.mode == "float" then FLOAT_VIEW_H else math.max(row_h, PANEL_MAX_H - chrome(ctx))
	local visible_rows = math.ceil(view_h / row_h) + 2
	local max_rows = math.max(1, math.floor(MAX_WINDOW / columns))
	visible_rows = math.max(1, math.min(visible_rows, max_rows))

	-- La ventana sale del offset de scroll. `revealPending` (teclado/nav) manda
	-- sobre el offset para que el foco quede a la vista.
	local focus_index = ctx.focused()
	local reveal = ctx.S.revealPending == true
	ctx.S.revealPending = false
	local start_row = math.floor((tonumber(ctx.S.gridOffset) or 0) / row_h)
	if reveal then
		start_row = math.floor(focus_index / columns) - 1
	end
	start_row = math.max(0, math.min(start_row, math.max(0, total_rows - visible_rows)))
	local end_row = math.min(total_rows, start_row + visible_rows)
	ctx.S.gridStart = start_row
	ctx.S.gridWindow = (end_row - start_row) * columns

	local rows: { any } = {}
	-- Huecos arriba y abajo: sin ellos el contenido mide sólo la ventana y el
	-- host no tiene rango real de scroll.
	if start_row > 0 then
		rows[#rows + 1] = ui.box({ height = start_row * row_h })
	end
	local row: { any } = {}
	for index = start_row * columns + 1, math.min(total, end_row * columns) do
		local column = (index - 1) % columns + 1
		row[#row + 1] = cell(ctx, items[index], widths[column], height)
		if #row == columns then
			rows[#rows + 1] = ui.row({ gap = TILE_GAP, align = "start" }, row)
			row = {}
		end
	end
	if #row > 0 then
		rows[#rows + 1] = ui.row({ gap = TILE_GAP, align = "start" }, row)
	end
	if end_row < total_rows then
		rows[#rows + 1] = ui.box({ height = (total_rows - end_row) * row_h })
	end

	local props: any = {
		key = "grid-scroll",
		gap = TILE_GAP,
		paddingH = M.GRID_PAD_H,
		align = "stretch",
	}
	if ctx.mode == "float" then
		props.flexGrow = 1
	else
		props.height = math.min(PANEL_MAX_H - chrome(ctx), total_rows * row_h)
	end
	local focus_item = items[focus_index + 1]
	if reveal and focus_item then
		props.revealKey = tostring(focus_item.id)
	end
	props.onScroll = function(offset: any, max_offset: any)
		local pos = math.max(0, tonumber(offset) or 0)
		local limit = math.max(0, tonumber(max_offset) or 0)
		ctx.S.gridOffset = math.min(pos, limit)
		local next_start = math.floor(ctx.S.gridOffset / row_h)
		next_start = math.max(0, math.min(next_start, math.max(0, total_rows - visible_rows)))
		if next_start ~= ctx.S.gridStart then
			ctx.S.gridStart = next_start
			ctx.render()
		end
		-- Final del catálogo: se pide el lote siguiente. `loadMore` deduplica
		-- por conteo, así que el scroll puede seguir disparando sin spamear.
		if type(ctx.loadMore) == "function" and type(ctx.hasMore) == "function" and ctx.hasMore() then
			local last_visible = math.min(total_rows, next_start + visible_rows)
			if last_visible >= total_rows then
				ctx.loadMore()
			end
		end
	end
	local scroll = ui.scroll(props, rows)
	if ctx.minimal() then
		return scroll
	end
	return ui.column({
		key = "grid-shell",
		width = ctx.width,
		gap = 0,
		flexGrow = if ctx.mode == "float" then 1 else nil,
	}, { color_bar(ctx), scroll })
end

return M
