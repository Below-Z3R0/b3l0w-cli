--!nocheck
-- Spec de la geometría pura de la grilla: columnas desde el ancho real,
-- celdas que llenan el ancho exacto y override manual. El runner inlina
-- lib/views/grid.luau (no depende del store ni del host).

local checks = 0
local fallos: { string } = {}

local function check(condition: boolean, label: string)
	checks += 1
	if not condition then
		fallos[#fallos + 1] = label
	end
end

local function eq(actual: any, expected: any, label: string)
	checks += 1
	if actual ~= expected then
		fallos[#fallos + 1] = label .. " (esperaba " .. tostring(expected) .. ", obtuve " .. tostring(actual) .. ")"
	end
end

-- Ancho interior que la grilla reparte: padding del panel (una sola fuente:
-- panel_size) + el relleno propio de la grilla.
local function inner(width: number): number
	return width - 2 * size.PAD_H - 2 * grid.GRID_PAD_H
end

local function suma(widths: { number }, gap: number): number
	local total = 0
	for _, w in ipairs(widths) do
		total += w
	end
	return total + (#widths - 1) * gap
end

-- ── columnas desde el ancho ────────────────────────────────────────────

eq(grid.columnsFor(800, 0, grid.GAP), 3, "800 px: 3 columnas de tarjeta 240")
eq(grid.columnsFor(1000, 0, grid.GAP), 4, "1000 px: 4 columnas redondeando al más cercano")
eq(grid.columnsFor(1500, 0, grid.GAP), 6, "1500 px: 6 columnas")
eq(grid.columnsFor(1900, 0, grid.GAP), 8, "1900 px: tope de 8 columnas")
eq(grid.columnsFor(300, 0, grid.GAP), 2, "300 px: piso de 2 columnas")
eq(grid.columnsFor(1500, 0 / 0, 0 / 0), 6, "NaN de target/gap no rompe la cuenta")
eq(grid.columnsFor(1500, 1200, grid.GAP), 2, "tarjeta ancha: menos columnas")

-- La tarjeta objetivo sale de conf.w cuando es válida (>= 80).
eq(grid.columnsFor(1500, 300, grid.GAP), 5, "conf.w 300: 5 columnas")
eq(grid.columnsFor(1500, 79, grid.GAP), 6, "conf.w 79 cae a la tarjeta de 240")

-- Clamp duro 2..8 para cualquier ancho.
for _, width in ipairs({ 0, 1, 200, 800, 1500, 2400, 100000 }) do
	local count = grid.columnsFor(width, 0, grid.GAP)
	check(count >= 2 and count <= 8, "ancho " .. width .. ": columnas en 2..8")
end

-- ── celdas que llenan el ancho ─────────────────────────────────────────

for _, width in ipairs({ 800, 1000, 1500 }) do
	local columns = grid.columnsFor(width, 0, grid.GAP)
	local widths = grid.cellWidths(columns, width, grid.GAP)
	eq(#widths, columns, "cellWidths(" .. width .. "): una celda por columna")
	eq(suma(widths, grid.GAP), inner(width), "cellWidths(" .. width .. "): la fila llena el ancho")
	local minimo, maximo = widths[1], widths[1]
	for _, w in ipairs(widths) do
		minimo = math.min(minimo, w)
		maximo = math.max(maximo, w)
	end
	check(maximo - minimo <= 1, "cellWidths(" .. width .. "): celdas parejas (±1 px)")
	check(maximo >= 200, "cellWidths(" .. width .. "): tarjeta legible")
end

-- Un ancho que no divide exacto se reparte de a 1 px: nada de hueco.
local widths = grid.cellWidths(6, 1500, grid.GAP)
eq(suma(widths, grid.GAP), inner(1500), "resto repartido: suma exacta")
eq(widths[1] - widths[6] <= 1 and widths[1] - widths[6] >= 0, true, "resto repartido: diferencia de 1 px como máximo")

-- Gap 0 también cierra.
eq(suma(grid.cellWidths(4, 1000, 0), 0), inner(1000), "gap 0: la fila llena el ancho")

-- ── cromo y alto: una sola fuente con panel_size ───────────────────────

eq(grid.GRID_PAD_H, 8, "grid: relleno propio declarado")
eq(grid.COLUMNS_MIN, size.COLUMNS_MIN, "grid: piso de columnas desde panel_size")
eq(grid.cardHeight, nil, "grid: sin fórmula de alto propia (delega en panel_size)")
-- El tope del slider de la grilla es la celda real que dibuja con 2 columnas.
eq(size.gridCellIn(1500, grid.GAP, grid.GRID_PAD_H), grid.cellWidths(grid.COLUMNS_MIN, 1500, grid.GAP)[1], "grid: el tope del slider = celda real")
-- El interior se reparte con el padding del panel, no con un 16 local.
eq(suma(grid.cellWidths(2, 1000, 0), 0), 1000 - 2 * size.PAD_H - 2 * grid.GRID_PAD_H, "grid: usa el padding del panel")

-- ── tope del slider de ancho: la celda real, no una 4 px más ancha ─────

-- El tope del slider (`gridCellIn`) y la celda que dibuja la fila de 2
-- columnas tienen que ser el MISMO número en toda la escalera y con gap 0/4/8;
-- si se separan, elegir el tope deja el slider mintiendo.
local anchos = { 800, 1000, 1500, 1900 }
for _, ancho in ipairs(anchos) do
	for _, gap in ipairs({ 0, grid.GAP, 8 }) do
		local tope = size.gridCellIn(ancho, gap, grid.GRID_PAD_H)
		local celda = grid.cellWidths(grid.COLUMNS_MIN, ancho, gap)[1]
		eq(tope, celda, "tope del slider = celda real (" .. ancho .. "px, gap " .. gap .. ")")
		-- Y ese tope tiene que producir exactamente 2 columnas, no 3.
		eq(grid.columnsFor(ancho, tope, gap), grid.COLUMNS_MIN, "el tope del slider da 2 columnas (" .. ancho .. "px, gap " .. gap .. ")")
		check(tope >= 80, "el tope del slider no baja del mínimo del control (" .. ancho .. "px, gap " .. gap .. ")")
	end
end

-- El alto que dibuja la grilla es el número que promete el slider: nada de
-- sumarle un piso propio en la vista (grid.luau:191 delega en cardHeight; el
-- carrusel hace lo mismo en carousel.luau:66).
for _, ancho in ipairs(anchos) do
	local celda = grid.cellWidths(grid.COLUMNS_MIN, ancho, grid.GAP)[1]
	for _, minimal in ipairs({ true, false }) do
		eq(size.cardHeight(celda, size.CARD_MAX_H, minimal), size.CARD_MAX_H, "la grilla dibuja 420 exactos (" .. ancho .. ", minimal=" .. tostring(minimal) .. ")")
		eq(size.cardHeight(celda, size.CARD_MIN_H, minimal), size.CARD_MIN_H, "la grilla respeta el piso de 40 (" .. ancho .. ", minimal=" .. tostring(minimal) .. ")")
		local auto = size.cardHeight(celda, 0, minimal)
		check(auto >= size.CARD_MIN_H and (not minimal or auto <= size.MINIMAL_AUTO_H), "alto automático en rango (" .. ancho .. ", minimal=" .. tostring(minimal) .. ")")
	end
end

-- ── geometry: override manual ──────────────────────────────────────────

local function ctx(width: number, columns: number, target: number): any
	return {
		width = width,
		columns = function()
			return columns
		end,
		layoutFor = function()
			return { w = target }
		end,
	}
end

local cols, cell = grid.geometry(ctx(1500, 0, 0))
eq(cols, 6, "geometry: sin override manda el ancho")
eq(cell, grid.cellWidths(6, 1500, grid.GAP)[1], "geometry: ancho de celda = primera columna")

cols = grid.geometry(ctx(1500, 3, 0))
eq(cols, 3, "geometry: override manual 3")
cols = grid.geometry(ctx(1500, 99, 0))
eq(cols, 8, "geometry: override manual recortado a 8")
cols = grid.geometry(ctx(1500, 1, 0))
eq(cols, 2, "geometry: override 1 sube al piso de 2")
cols = grid.geometry(ctx(1500, 0, 300))
eq(cols, 5, "geometry: el ancho fijado en Disposición cambia las columnas")

if #fallos > 0 then
	print("   " .. tostring(checks - #fallos) .. "/" .. tostring(checks) .. " checks OK")
	error("fallos:\n  " .. table.concat(fallos, "\n  "), 0)
end
print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  OK")
