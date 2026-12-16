--!nonstrict
-- Vista carrusel (coverflow horizontal). No tiene estado propio: lee el foco y
-- la disposición de `ctx.S`, y dibuja la tira completa con el wallpaper enfocado
-- al centro. Los vecinos encogen con la distancia; la animación la maneja
-- `screen.frameTick` con `M.signature`.

local M = {}

-- El cromo (padding, recorte, zonas de hover) y el alto salen de `ctx.size`
-- (panel_size): la misma cuenta que la grilla y el service.
local compat = require("../compat.luau")
local colors = require("../colors.luau")
-- El viejo cortaba a 22 codepoints: el Workshop tiene títulos largos y el host
-- no recorta solo.
local TITLE_MAX = 22

local function clamp(value: number, lo: number, hi: number): number
	return math.max(lo, math.min(hi, value))
end

-- Corte por codepoints: nunca parte un carácter multibyte.
local function truncate(text: string, max: number): string
	local length = utf8.len(text)
	if not length or length <= max then
		return text
	end
	local cut = utf8.offset(text, max)
	if not cut then
		return text
	end
	return string.sub(text, 1, cut - 1) .. "…"
end

-- Cuántos wallpapers se ven (3..9, siempre impar: el enfocado al centro).
function M.slots(ctx: any): number
	return ctx.size.carouselSlots(tonumber(ctx.layoutFor("carousel").slots) or 5)
end

function M.gap(ctx: any): number
	return clamp(ctx.spacing(), 0, 100)
end

-- El arco: cuánto encogen las laterales (0 = sin arco, todas iguales).
function M.falloff(ctx: any): number
	local value = tonumber(ctx.layoutFor("carousel").falloff)
	if value == nil then
		return ctx.size.CAROUSEL_FALLOFF_DEFAULT
	end
	return clamp(value, 0, 100)
end

-- El piso de encogimiento (20..100): la lateral nunca baja de ese porcentaje.
function M.minScale(ctx: any): number
	local value = tonumber(ctx.layoutFor("carousel").min_scale)
	if value == nil then
		return ctx.size.CAROUSEL_MIN_SCALE_DEFAULT
	end
	return clamp(value, ctx.size.CAROUSEL_MIN_SCALE_FLOOR, 100)
end

-- El lift (0..100): cuánto se levantan las laterales.
function M.lift(ctx: any): number
	local value = tonumber(ctx.layoutFor("carousel").lift)
	if value == nil then
		return ctx.size.CAROUSEL_LIFT_DEFAULT
	end
	return clamp(value, 0, 100)
end

function M.radius(ctx: any): number
	return math.floor(M.slots(ctx) / 2)
end

-- La geometría de la tira contra el panel ABIERTO: (panel, central, anchos de
-- la ventana, media ventana). El panel real manda: si la entrada abierta no es
-- la que pide la configuración, la ventana se recorta para que la tira entre.
function M.layout(ctx: any): (number, number, { number }, number)
	local conf = ctx.layoutFor("carousel")
	return ctx.size.carouselLayout(
		M.slots(ctx),
		M.gap(ctx),
		tonumber(conf.w) or 0,
		ctx.width,
		M.falloff(ctx),
		M.minScale(ctx)
	)
end

-- (ancho del panel, ancho de la central) que pide la configuración. La cuenta
-- vive en `lib/panel_size` porque el service la necesita igual.
function M.geometry(ctx: any): (number, number)
	local conf = ctx.layoutFor("carousel")
	local panel, central = ctx.size.carouselLayout(
		M.slots(ctx),
		M.gap(ctx),
		tonumber(conf.w) or 0,
		math.floor(tonumber(conf.panel_w) or 0),
		M.falloff(ctx),
		M.minScale(ctx)
	)
	return panel, central
end

-- El ancho de la carta enfocada: la central de la tira.
function M.slotWidth(ctx: any): number
	local _, central = M.layout(ctx)
	return central
end

function M.slotHeight(ctx: any, width: number): number
	local fixed = tonumber(ctx.layoutFor("carousel").h) or 0
	return ctx.size.cardHeight(width, fixed, ctx.minimal())
end

-- Coverflow: la carta se encoge con la distancia al foco (piso `min_scale`).
function M.focusScale(ctx: any, distance: number): number
	return ctx.size.carouselScale(distance, M.falloff(ctx), M.minScale(ctx))
end

-- Firma de anchos: el frameTick sólo repinta cuando cambia al menos 1 px.
function M.signature(ctx: any, focus: number): string
	local _, central, _, half = M.layout(ctx)
	local base = math.floor(focus)
	local out: { string } = {}
	for slot = 1, 2 * half + 1 do
		local index = base + 1 - half + (slot - 1)
		local distance = math.abs((index - 1) - focus)
		out[#out + 1] = tostring(math.floor(central * M.focusScale(ctx, distance)))
	end
	return table.concat(out, ",")
end

local function still(ctx: any, item: any, width: number, height: number): any
	local path = item.thumb or item.preview
	if type(path) == "string" and path ~= "" then
		return ui.image({ path = path, width = width, height = height, radius = ctx.tokens.radius.sm, fit = "cover" })
	end
	return ui.column({
		width = width,
		height = height,
		radius = ctx.tokens.radius.sm,
		align = "center",
		justify = "center",
		gap = ctx.tokens.space.xs,
	}, {
		ui.glyph({ name = "photo", size = 18, color = ctx.theme.dim() }),
		ui.label({ text = ctx.tr("panel.no_thumb"), fontSize = ctx.tokens.font.micro, color = ctx.theme.muted(), maxLines = 2, textAlign = "center" }),
	})
end

-- Borde base con el acento del item (paleta matugen); sin paleta, el del tema.
local function card_border(ctx: any, item: any): string
	return colors.accent_for(item.colors, ctx.theme.isDark()) or ctx.theme.border()
end

-- Marco: el borde es el estado (foco, selección, aplicado, pureza, GPU). Va
-- DENTRO del tamaño pedido: la imagen descuenta padding y borde, así la celda
-- mide exacto y la tira no se sale del panel.
local function frame(ctx: any, item: any, width: number, height: number, focused: boolean, alpha: number?, onClick: () -> ()): any
	local selected = ctx.isSelected(tostring(item.id))
	local applied = ctx.current == item.id
	local border = card_border(ctx, item)
	local borderWidth = 1
	if focused or selected then
		border = ctx.theme.accent()
	end
	if applied then
		border = ctx.theme.ok()
	end
	local compat_warn = compat.warns_item(item, ctx.status, ctx.store.show_compat_warning)
	if item.purity == "nsfw" then
		border, borderWidth = ctx.theme.danger(), 3
	elseif item.purity == "sketchy" then
		border, borderWidth = ctx.theme.warn(), 2
	elseif compat_warn then
		-- Escena convertida a MP4: se reproduce el video, sin interactividad.
		border, borderWidth = ctx.theme.warn(), 2
	elseif focused or selected then
		borderWidth = 2
	elseif applied then
		borderWidth = 2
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
		opacity = alpha or 1,
		onClick = onClick,
	}, { still(ctx, item, img_w, img_h) })
end

-- La pill del contador (arriba): el N/total del overview, con fondo y borde.
local function count_pill(ctx: any, index: number, total: number): any
	return ui.row({
		key = "carousel-count",
		align = "center",
		justify = "center",
		paddingH = ctx.tokens.space.lg,
		paddingV = ctx.tokens.space.xs,
		radius = ctx.tokens.radius.pill,
		fill = ctx.theme.chip(),
		border = ctx.theme.border(),
		borderWidth = 1,
	}, {
		ui.label({
			text = tostring(index) .. "/" .. tostring(total),
			fontSize = ctx.tokens.font.small,
			color = ctx.theme.muted(),
			maxLines = 1,
		}),
	})
end

-- La pill del título (abajo): el patrón del overview de Umbriel, con el
-- ancho útil del texto = ancho de la tarjeta − 24.
local function caption(ctx: any, item: any, applied: boolean, width: number): any
	local marks: { any } = {}
	if ctx.isFavorite(tostring(item.id)) then
		marks[#marks + 1] = ui.glyph({ name = "star-filled", size = ctx.tokens.icon.xs, color = ctx.theme.accent() })
	end
	if ctx.blocked(tostring(item.id)) then
		marks[#marks + 1] = ui.glyph({ name = "alert-triangle", size = ctx.tokens.icon.xs, color = ctx.theme.danger() })
	elseif ctx.isSelected(tostring(item.id)) then
		marks[#marks + 1] = ui.glyph({ name = "check", size = ctx.tokens.icon.sm, color = ctx.theme.accent() })
	end
	marks[#marks + 1] = ui.label({
		text = truncate(ctx.itemTitle(item), TITLE_MAX),
		fontSize = ctx.tokens.font.body,
		color = if applied then ctx.theme.accent() else ctx.theme.text(),
		maxLines = 1,
		maxWidth = math.max(80, width - 24),
	})
	return ui.row({
		key = "carousel-caption",
		align = "center",
		justify = "center",
		gap = ctx.tokens.space.xs,
		paddingH = ctx.tokens.space.lg,
		paddingV = ctx.tokens.space.xs,
		radius = ctx.tokens.radius.pill,
		fill = ctx.theme.chip(),
		border = ctx.theme.border(),
		borderWidth = 1,
	}, marks)
end

-- Una celda de la tira. El ancho lo fija la distancia al foco; el lift
-- levanta la carta desde la base (la caja crece, la imagen no).
local function cell(ctx: any, item: any, width: number, height: number, alpha: number?, focused: boolean?, index: number?, node_key: string?, lift: number?): any
	local on_click = function()
		if focused == true or index == nil then
			ctx.activate(item)
		else
			ctx.focusTo(index)
		end
	end
	return ui.column({
		key = node_key or tostring(item.id),
		width = width,
		height = height + (lift or 0),
		align = "center",
		justify = "end",
		onHover = function(state: any)
			local id = tostring(item.id)
			ctx.S.hoverId = if state == "true" then id elseif ctx.S.hoverId == id then nil else ctx.S.hoverId
		end,
	}, { frame(ctx, item, width, height, focused == true, alpha, on_click) })
end

-- Placeholder del borde del catálogo: repite el wallpaper extremo con alfa
-- bajo para que la tira se vea completa y el foco quede centrado. Lleva una
-- key propia: repetir la del wallpaper real rompía `revealKey` y los tests.
local function edge_placeholder(ctx: any, item: any, slot_w: number, slot_h: number, slot: number, lift: number?): any
	if item == nil then
		return ui.column({ key = "ph-" .. tostring(slot), width = slot_w, height = slot_h + (lift or 0) }, {})
	end
	return cell(ctx, item, slot_w, slot_h, 0.35, false, -1, "ph-" .. tostring(slot), lift)
end

function M.body(ctx: any): any
	local items = ctx.items
	local total = #items
	if total == 0 then
		return ui.column({ align = "center", justify = "center", padding = ctx.tokens.space.xl }, {
			ui.label({ text = ctx.tr("panel.no_wallpapers"), fontSize = ctx.tokens.font.label, color = ctx.theme.muted(), maxLines = 2 }),
		})
	end

	-- Clamp en float: redondear acá pisaba el spring (S.focus volvía a 0 en
	-- cada render y el foco nunca cruzaba 0.5).
	local center = math.max(0, math.min(ctx.S.focus, total - 1))
	ctx.S.focus = center
	local gap = M.gap(ctx)
	local minimal = ctx.minimal()
	local falloff = M.falloff(ctx)
	local min_scale = M.minScale(ctx)
	local lift_pct = M.lift(ctx)
	local radius = M.radius(ctx)
	local _, central, _, half = M.layout(ctx)

	-- La carta que lleva el foco y su fracción (para el centrado).
	local focus_index = math.floor(center + 0.5) + 1
	local frac = center - (focus_index - 1)

	-- La ventana: `half` cartas a cada lado, cada una con el ancho que le da
	-- la distancia al foco y el lift que le da el arco.
	local widths: { number } = {}
	local heights: { number } = {}
	local lifts: { number } = {}
	local sum_left = 0
	local row_h = 0
	for slot = 1, 2 * half + 1 do
		local index = focus_index - half + (slot - 1)
		local item = items[index]
		local distance = if item then math.abs((index - 1) - center) else math.abs(slot - (half + 1))
		local width = math.max(48, math.floor(central * ctx.size.carouselScale(distance, falloff, min_scale)))
		local height = M.slotHeight(ctx, width)
		local lift = ctx.size.carouselLift(distance, lift_pct, falloff, min_scale, radius)
		widths[slot], heights[slot], lifts[slot] = width, height, lift
		if slot <= half then
			sum_left += width + gap
		end
		row_h = math.max(row_h, height + lift)
	end
	-- El alto de la fila no pasa del disponible: el chrome del panel se come
	-- ~132 de los 920 del compacto, y las pills (contador y título) reservan
	-- su banda para que la tira no las tape.
	local pills_h = if minimal then 0 else 74
	row_h = math.min(row_h, ctx.size.CAROUSEL_MAX_H - pills_h)

	local tiles: { any } = {}
	for slot = 1, 2 * half + 1 do
		local index = focus_index - half + (slot - 1)
		local item = items[index]
		local distance = if item then math.abs((index - 1) - center) else math.abs(slot - (half + 1))
		local width = widths[slot]
		local height = math.min(heights[slot], row_h - lifts[slot])
		local alpha = 1
		if ctx.S.warm then
			-- Frame invisible a tamaño máximo: el host decodifica la imagen al
			-- crear el nodo y después achicar no vuelve a decodificar.
			width, height, alpha = central, M.slotHeight(ctx, central), 0
		end
		if item then
			tiles[#tiles + 1] = cell(ctx, item, width, height, alpha, distance < 0.5, index - 1, nil, lifts[slot])
		else
			local borde = if index < 1 then items[1] else items[#items]
			tiles[#tiles + 1] = edge_placeholder(ctx, borde, width, height, slot, lifts[slot])
		end
	end

	-- El centrado: un spacer delante de la fila (manda el foco, no el reparto).
	local w_center = widths[half + 1]
	local w_next = widths[half + 2] or w_center
	local pitch = (w_center + w_next) / 2 + gap
	local left = ctx.width / 2 - sum_left - w_center / 2 - frac * pitch - ctx.size.EDGE_W
	local strip_kids: { any } = {}
	if left > gap then
		strip_kids[#strip_kids + 1] = ui.box({ width = left - gap })
	end
	for _, tile in ipairs(tiles) do
		strip_kids[#strip_kids + 1] = tile
	end
	local strip = ui.row({ align = "end", justify = "start", gap = gap, height = row_h, flexGrow = 1 }, strip_kids)
	local function zone(direction: number, width: number): any
		return ui.column({
			key = "wh-edge-" .. tostring(direction),
			width = width,
			height = row_h,
			align = "center",
			justify = "center",
			onHover = function(state: any)
				if state == "true" then
					ctx.S.hoverDir = direction
				elseif ctx.S.hoverDir == direction then
					ctx.S.hoverDir = 0
				end
			end,
		}, {})
	end
	local row = ui.row({ align = "center", justify = "space_between", gap = 0 }, {
		zone(-1, ctx.size.EDGE_W),
		strip,
		zone(1, ctx.size.EDGE_W),
	})

	local focused = math.max(0, math.min(math.floor(ctx.S.focusTo + 0.5), total - 1))
	local progress_on = ctx.layoutFor("carousel").progress ~= false
	-- La barra sólo en el flotante; en compacto queda el contador (en pill).
	local show_bar = progress_on and ctx.mode ~= "compact"

	-- El cuerpo del overview: contador en pill arriba, tira al medio, barra y
	-- título en pill abajo. En minimal no hay pills: la imagen manda.
	local kids: { any } = {}
	if progress_on and not minimal then
		kids[#kids + 1] = ui.row({ align = "center", justify = "center" }, { count_pill(ctx, focused + 1, total) })
	end
	kids[#kids + 1] = row
	if show_bar and not minimal then
		kids[#kids + 1] = ui.row({ align = "center", justify = "center" }, {
			ui.progress({
				progress = if total <= 1 then 0 else focused / math.max(1, total - 1),
				height = 2,
				radius = 1,
				width = ctx.width - 2 * ctx.size.PAD_H - ctx.size.CROP,
			}),
		})
	end
	if not minimal then
		local item = items[focused + 1]
		if item then
			kids[#kids + 1] = ui.row({ align = "center", justify = "center" }, { caption(ctx, item, ctx.current == item.id, central) })
		end
	end
	return ui.column({ gap = ctx.tokens.space.md, align = "stretch" }, kids)
end

return M
