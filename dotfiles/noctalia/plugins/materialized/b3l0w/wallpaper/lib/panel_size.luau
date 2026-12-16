--!strict
-- Geometría del ancho del panel. Pura a propósito: no lee el store ni toca la UI.
--
-- La comparten el panel (para dibujar), el service (para publicar qué entrada
-- hay que abrir) y el widget (para abrir la misma), así que los tres calculan
-- lo mismo y no hay dos fuentes de verdad.
--
-- Por qué existe: el host es dueño del tamaño del panel y NO se puede cambiar
-- en runtime (el API de `panel` no tiene `setWidth` y el manifiesto sólo acepta
-- un entero o "fill"). Por eso el ancho es una ESCALERA de entries, una por
-- escalón de 100 px entre 800 y 1900, y hay que elegir la entrada ANTES de
-- abrir: cerrar y reabrir desde la CLI pierde la barra de origen.

local keys = require("./keys.luau")

local M = {}

-- Escalera.
M.MIN_W = 800
M.MAX_W = 1900
M.STEP = 100
-- Escalón base: el único entry visible en el launcher (ver plugin.toml).
M.BASE_W = 1500
-- Cromo del panel: padding vertical, lo que el host recorta del ancho y las
-- zonas de scroll a cada lado de la tira.
M.PAD_H = 16
M.CROP = 12
M.EDGE_W = 26
-- Ancho de celda cuando el usuario no fija uno: el que entra con 5 celdas en el
-- panel base. Fijo a propósito: al pasar de 5 a 3 wallpapers las tarjetas
-- conservan su tamaño y lo que cambia es el panel.
M.CELL_AUTO = 268

local TIERS: { number } = {}
for width = M.MIN_W, M.MAX_W, M.STEP do
	TIERS[#TIERS + 1] = width
end

-- La escalera completa, para el manifiesto y la UI.
function M.tiers(): { number }
	local copy: { number } = {}
	for index, width in ipairs(TIERS) do
		copy[index] = width
	end
	return copy
end

-- El escalón más chico que contiene un ancho pedido.
function M.tierFor(width: number): number
	if width <= M.MIN_W then
		return M.MIN_W
	end
	if width >= M.MAX_W then
		return M.MAX_W
	end
	local steps = math.ceil((width - M.MIN_W) / M.STEP)
	return math.min(M.MAX_W, M.MIN_W + steps * M.STEP)
end

-- El id de la entrada de panel que sirve ese ancho. El escalón base es
-- `base_panel` (la entrada histórica); el resto, `panel_w<N>`.
function M.entryFor(width: number): string
	if width == M.BASE_W then
		return keys.base_panel
	end
	return keys.id .. ":panel_w" .. tostring(width)
end

-- Celda mínima: por debajo de esto la miniatura no se lee.
M.CELL_MIN = 80

-- Un conteo de celdas usable: entero positivo y finito. `slots` llega de la UI
-- (`carouselSlots()`), así que puede venir 0, negativo o NaN; con esos valores
-- la división de `maxCellIn` daría infinito o NaN.
local function cellCount(slots: number): number?
	if slots ~= slots or slots == math.huge or slots == -math.huge or slots < 1 then
		return nil
	end
	return slots
end

-- La celda más ancha que entra en un panel de `width` px con `slots` celdas.
function M.maxCellIn(width: number, slots: number, gap: number): number
	local count = cellCount(slots)
	if count == nil then
		-- Sin celdas no hay reparto: un ancho infinito no es un ancho.
		return M.CELL_MIN
	end
	-- Un gap NaN contaminaría toda la cuenta; se trata como 0.
	local step = if gap ~= gap then 0 else gap
	local inner = width - 2 * M.PAD_H - M.CROP
	local available = inner - 2 * M.EDGE_W - (count - 1) * step
	return math.max(M.CELL_MIN, math.floor(available / count))
end

-- Ancho de la tira completa: celdas más gaps. Es la cuenta que el host usa
-- para recortar, así que es LA que tiene que entrar.
function M.strip(slots: number, gap: number, cell: number): number
	local count = cellCount(slots) or 0
	local step = if gap ~= gap then 0 else math.max(0, gap)
	local width = if cell ~= cell or cell < 0 then 0 else cell
	return count * width + math.max(0, count - 1) * step
end

-- Presupuesto real de la tira: lo que queda del panel después del padding, el
-- recorte del host y las zonas de hover a cada lado.
function M.stripBudget(width: number): number
	return math.max(0, width - 2 * M.PAD_H - M.CROP - 2 * M.EDGE_W)
end

-- ¿Entra la tira entera en el panel?
function M.fits(width: number, slots: number, gap: number, cell: number): boolean
	return M.strip(slots, gap, cell) <= M.stripBudget(width)
end

-- Ancho de celda que garantiza `slots` tarjetas completas: recorta el pedido
-- al presupuesto en vez de dejar que el host corte la última.
function M.fitStrip(width: number, slots: number, gap: number, want: number, minimum: number?): number
	local count = cellCount(slots) or 1
	local step = if gap ~= gap then 0 else math.max(0, gap)
	local floorW = math.max(1, math.floor(minimum or M.CELL_MIN))
	local budget = M.stripBudget(width) - (count - 1) * step
	local ceiling = math.floor(budget / count)
	local cell = math.min(want, ceiling)
	if cell ~= cell then
		cell = floorW
	end
	return math.max(floorW, cell)
end

-- Tope del control de ancho de tarjeta: lo que entra en el panel más ancho.
function M.maxCard(slots: number, gap: number): number
	return M.maxCellIn(M.MAX_W, slots, gap)
end

-- Celda más ancha que la grilla puede dibujar en un panel de `width`: el mismo
-- reparto de `grid.cellWidths` con el piso de columnas, contando su relleno
-- propio (`GRID_PAD_H`) y el gap entre celdas. Es el tope honesto de su slider:
-- elegirlo da exactamente esa celda, no una 4 px más ancha.
function M.gridCellIn(width: number, gap: number, grid_pad: number): number
	-- Ancho no finito: no hay panel que repartir. Un tope chico y finito es lo
	-- único que el slider puede usar sin convertirse en `inf` ni en `NaN`.
	if width ~= width or width == math.huge or width == -math.huge then
		return M.CARD_MIN_H
	end
	local step = if gap ~= gap then M.GRID_GAP else math.max(0, gap)
	local pad = if grid_pad ~= grid_pad then 0 else math.max(0, grid_pad)
	local inner = width - 2 * M.PAD_H - 2 * pad
	local usable = math.max(1, inner - (M.COLUMNS_MIN - 1) * step)
	-- Mismo reparto del resto que la grilla: la primera celda se lleva el +1 px.
	local base = math.max(1, math.floor(usable / M.COLUMNS_MIN))
	local extra = math.max(0, usable - base * M.COLUMNS_MIN)
	return base + (if extra > 0 then 1 else 0)
end

-- Alto de tarjeta. `fixed` (h configurado por el usuario) manda SIEMPRE que sea
-- un alto usable, acotado al rango del control (`CARD_MIN_H`..`CARD_MAX_H`: el
-- store acepta h hasta 900, pero una tarjeta más alta que 560 no entra en el
-- panel). El auto (9:16 del ancho) tiene el mismo rango: piso `CARD_MIN_H` y
-- tope `CARD_MAX_H` (en minimal, además, el tope del auto `MINIMAL_AUTO_H`),
-- así el alto que dibuja la vista siempre es representable por su slider.
M.CARD_MIN_H = 40
M.CARD_MAX_H = 560
M.CARD_RATIO = 9 / 16
M.MINIMAL_AUTO_H = 140
-- Alias histórico: lo leen copias fuera del árbol (plugin instalado, otros
-- worktrees); el nombre nuevo es el que manda.
M.MINIMAL_CARD_MAX = M.MINIMAL_AUTO_H
-- Piso de columnas de la grilla: lo usan la vista y el tope de su slider.
M.COLUMNS_MIN = 2
-- Gap entre celdas de la grilla: la vista lo toma de acá (`grid.TILE_GAP`) y es
-- el fallback de `gridCellIn` con un gap inválido, para que las dos cuentas den
-- el mismo tope.
M.GRID_GAP = 4

function M.cardHeight(width: number, fixed: number, minimal: boolean): number
	if fixed >= M.CARD_MIN_H then
		return math.min(fixed, M.CARD_MAX_H)
	end
	-- Ancho no finito: NaN y -inf no describen una celda, así que se tratan
	-- como 1 px y el piso CARD_MIN_H se encarga; +inf lo acota el tope del
	-- control (420/140), que corre después.
	local span = if width == width and width ~= -math.huge then width else 1
	local auto = math.max(M.CARD_MIN_H, math.floor(math.max(1, span) * M.CARD_RATIO))
	if minimal then
		return math.min(auto, math.min(M.MINIMAL_AUTO_H, M.CARD_MAX_H))
	end
	return math.min(auto, M.CARD_MAX_H)
end

-- ── carrusel 2.0: anchos variables por distancia ─────────────────────────
--
--   k        = 0.08 + falloff/100 * 0.72        -- 0.08 .. 0.80
--   scale(d) = max(min_scale/100, 1/(1 + k*|d|))
--   central  = card_w > 0 ? card_w : CELL_AUTO
--   widths   = floor(central * scale(d))          -- d = -half..half
--
-- La tira NO se encoge entera: si no entra en el panel se recorta la ventana
-- (se quita la carta más lejana de cada lado) hasta que entra, como el deck.
M.CAROUSEL_SLOTS_MIN = 3
M.CAROUSEL_SLOTS_MAX = 9
M.CAROUSEL_FALLOFF_DEFAULT = 15
M.CAROUSEL_MIN_SCALE_DEFAULT = 50
M.CAROUSEL_MIN_SCALE_FLOOR = 20
M.CAROUSEL_LIFT_DEFAULT = 0
-- El lift al 100, en px: el arco de las laterales.
M.CAROUSEL_LIFT_MAX = 80
-- La constante del arco y su pendiente.
M.CAROUSEL_BASE_K = 0.08
M.CAROUSEL_FALLOFF_K = 0.72
-- El alto disponible para la tira: el panel compacto mide 920 y el chrome se
-- come ~132 (ver lib/views/options.luau).
M.CAROUSEL_MAX_H = 700

-- Cuántas cartas se ven: impares entre 3 y 9 (el enfocado va al centro).
function M.carouselSlots(slots: number): number
	if slots ~= slots or slots == math.huge or slots == -math.huge then
		return 5
	end
	local value = math.max(M.CAROUSEL_SLOTS_MIN, math.min(M.CAROUSEL_SLOTS_MAX, math.floor(slots)))
	if value % 2 == 0 then
		value = if value < M.CAROUSEL_SLOTS_MAX then value + 1 else value - 1
	end
	return value
end

-- El piso de encogimiento: 20..100 → 0.2..1.
function M.carouselMinScale(min_scale: number): number
	local value = if min_scale ~= min_scale then M.CAROUSEL_MIN_SCALE_DEFAULT else min_scale
	return math.max(M.CAROUSEL_MIN_SCALE_FLOOR, math.min(100, value)) / 100
end

-- La constante del arco. `falloff = 0` es SIN arco: las laterales miden igual
-- que la central; desde 1 el arco es k = 0.08 + falloff/100 * 0.72.
function M.carouselK(falloff: number): number
	local value = if falloff ~= falloff then M.CAROUSEL_FALLOFF_DEFAULT else falloff
	value = math.max(0, math.min(100, value))
	if value <= 0 then
		return 0
	end
	return M.CAROUSEL_BASE_K + (value / 100) * M.CAROUSEL_FALLOFF_K
end

-- La escala de una carta a `distance` del foco (con el piso `min_scale`).
function M.carouselScale(distance: number, falloff: number, min_scale: number): number
	local d = math.abs(distance)
	if d ~= d then
		d = 0
	end
	return math.max(M.carouselMinScale(min_scale), 1 / (1 + M.carouselK(falloff) * d))
end

-- El lift de una carta (px): el arco de las laterales.
--   lift = lift/100 * 80 * (1 - t^1.45) * scale   con t = |d| / radius
function M.carouselLift(distance: number, lift: number, falloff: number, min_scale: number, radius: number): number
	local value = if lift ~= lift then M.CAROUSEL_LIFT_DEFAULT else lift
	value = math.max(0, math.min(100, value))
	if value <= 0 or radius <= 0 then
		return 0
	end
	local d = math.abs(distance)
	local t = math.min(1, d / radius)
	local scale = M.carouselScale(distance, falloff, min_scale)
	return math.floor(value / 100 * M.CAROUSEL_LIFT_MAX * (1 - t ^ 1.45) * scale)
end

-- Los anchos de la ventana: la central en el medio, las laterales encogidas
-- por la distancia (índice 1 = la más lejana de la izquierda).
function M.carouselWidths(half: number, central: number, falloff: number, min_scale: number): { number }
	local out: { number } = {}
	for index = -half, half do
		out[#out + 1] = math.max(1, math.floor(central * M.carouselScale(index, falloff, min_scale)))
	end
	return out
end

-- La suma de las escalas de una ventana de `half` cartas a cada lado.
local function scaleSum(half: number, falloff: number, min_scale: number): number
	local total = 0
	for index = -half, half do
		total += M.carouselScale(index, falloff, min_scale)
	end
	return total
end

-- El ancho de la tira con esa ventana (sin los floors de los anchos: es una
-- cota, y conviene que sobre).
local function stripWidth(half: number, central: number, step: number, falloff: number, min_scale: number): number
	return central * scaleSum(half, falloff, min_scale) + 2 * half * step
end

-- (ancho del panel, ancho de la central, anchos de la ventana, media ventana).
--
-- `panel_w` >= MIN_W manda (el panel ya está elegido en la escalera); si no, el
-- panel es el que pide la ventana completa. `half` es cuántas cartas caben a
-- cada lado del foco: si la tira no entra, se recorta la ventana en vez de
-- encoger todas las cartas.
function M.carouselLayout(
	slots: number,
	gap: number,
	card_w: number,
	panel_w: number,
	falloff: number,
	min_scale: number
): (number, number, { number }, number)
	local count = M.carouselSlots(slots)
	local step = if gap ~= gap then 0 else math.max(0, gap)
	local half_max = (count - 1) / 2
	-- La central: la pedida si es usable (>= CELL_MIN), si no la automática.
	local central = if card_w ~= card_w or card_w < M.CELL_MIN then M.CELL_AUTO else math.floor(card_w)
	local requested = if panel_w ~= panel_w or panel_w <= 0 then 0 else math.floor(panel_w)
	local panel: number
	if requested >= M.MIN_W then
		panel = M.tierFor(requested)
	else
		local needed = stripWidth(half_max, central, step, falloff, min_scale)
			+ 2 * M.EDGE_W + 2 * M.PAD_H + M.CROP
		panel = M.tierFor(needed)
	end
	-- La ventana: si la tira completa no entra, se quita la carta más lejana
	-- de cada lado (mínimo 1 por lado) hasta que entra.
	local budget = M.stripBudget(panel)
	local half = half_max
	while half > 1 and stripWidth(half, central, step, falloff, min_scale) > budget do
		half -= 1
	end
	-- Ni con la ventana mínima entra: se recorta la central (nunca del todo).
	if stripWidth(half, central, step, falloff, min_scale) > budget then
		local usable = budget - 2 * half * step
		local sum = scaleSum(half, falloff, min_scale)
		local capped = if sum > 0 then math.floor(usable / sum) else M.CELL_MIN
		central = math.max(M.CELL_MIN, math.min(central, capped))
	end
	local widths = M.carouselWidths(half, central, falloff, min_scale)
	return panel, central, widths, half
end

-- El tope del control de ancho: la central más ancha que entra en el panel
-- con TODA la ventana de `slots` cartas. Si no, la tira se recortaría y el
-- control prometería un ancho que el panel no dibuja.
function M.maxCentralIn(width: number, slots: number, gap: number, falloff: number?, min_scale: number?): number
	local count = M.carouselSlots(slots)
	local step = if gap ~= gap then 0 else math.max(0, gap)
	local half = (count - 1) / 2
	local budget = M.stripBudget(width)
	local sum = scaleSum(half, falloff or M.CAROUSEL_FALLOFF_DEFAULT, min_scale or M.CAROUSEL_MIN_SCALE_DEFAULT)
	if sum <= 0 then
		return M.CELL_MIN
	end
	local usable = budget - 2 * half * step
	return math.max(M.CELL_MIN, math.floor(usable / sum))
end

-- (ancho del panel, ancho de la central) para el carrusel.
--
-- Wrapper legacy: usa los defaults del arco (falloff 15, min_scale 50). Los
-- llamadores que necesitan la geometría completa usan `carouselLayout`.
function M.carousel(slots: number, gap: number, card_w: number, panel_w: number): (number, number)
	local panel, central = M.carouselLayout(
		slots,
		gap,
		card_w,
		panel_w,
		M.CAROUSEL_FALLOFF_DEFAULT,
		M.CAROUSEL_MIN_SCALE_DEFAULT
	)
	return panel, central
end

-- Ancho del panel de la grilla: la grilla no usa la tira, así que su ancho sale
-- de su propio control (0 = escalón base).
function M.grid(panel_w: number): number
	return if panel_w >= M.MIN_W then M.tierFor(panel_w) else M.BASE_W
end

return M
