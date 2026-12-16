--!nocheck
-- Spec de borde de la geometría de la grilla: anchos degenerados, NaN y
-- columnas fuera de rango. Las fallas se acumulan y se reportan juntas.

local checks = 0
local fallos: { string } = {}

local function check(condition: boolean, label: string)
	checks += 1
	if not condition then
		fallos[#fallos + 1] = label
	end
end

local function sano(value: any): boolean
	return type(value) == "number"
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
		and math.floor(value) == value
		and value >= 1
end

for _, width in ipairs({ -1000, 0, 1, 79, 80, 300, 800, 1000, 1500, 1900, 100000 }) do
	local columns = grid.columnsFor(width, 0, grid.GAP)
	check(sano(columns) and columns >= 2 and columns <= 8, "columnsFor(" .. width .. "): entero en 2..8")
	local widths = grid.cellWidths(columns, width, grid.GAP)
	check(#widths == columns, "cellWidths(" .. width .. "): una por columna")
	local todas = true
	for _, w in ipairs(widths) do
		if not sano(w) then
			todas = false
		end
	end
	check(todas, "cellWidths(" .. width .. "): anchos sanos")
end

-- NaN e infinito no producen NaN ni infinito.
for _, target in ipairs({ 0 / 0, 1 / 0, -1 / 0 }) do
	check(sano(grid.columnsFor(1500, target, grid.GAP)), "target " .. tostring(target) .. ": columnas sanas")
end
for _, gap in ipairs({ 0 / 0, 1 / 0, -1 / 0 }) do
	check(sano(grid.columnsFor(1500, 0, gap)), "gap " .. tostring(gap) .. ": columnas sanas")
	local widths = grid.cellWidths(4, 1000, gap)
	check(sano(widths[1]), "gap " .. tostring(gap) .. ": ancho de celda sano")
end

-- Un ancho mínimo siempre deja al menos 1 px por celda: nada de 0 ni negativo.
local minimo = grid.cellWidths(8, 1, grid.GAP)
check(sano(minimo[1]), "ancho 1 con 8 columnas: celdas de al menos 1 px")

-- ── tope del slider: entradas degeneradas ──────────────────────────────

-- La grilla dibuja con el padding del panel y su relleno; el tope de su slider
-- tiene que ser la MISMA cuenta. Con gap NaN las dos caen a fallbacks
-- distintos (0 en panel_size.luau:141, TILE_GAP=4 en grid.luau:48): el tope
-- queda 2 px por encima de la celda real. Hoy no se alcanza desde la UI
-- (`grid.GAP` es la constante 4), pero es una inconsistencia de las dos
-- fuentes para el mismo valor de entrada.
local tope_nan = size.gridCellIn(1500, 0 / 0, grid.GRID_PAD_H)
local celda_nan = grid.cellWidths(grid.COLUMNS_MIN, 1500, 0 / 0)[1]
check(
	tope_nan == celda_nan,
	"gridCellIn: gap NaN da el mismo tope que cellWidths (panel_size.luau:141 vs grid.luau:48; obtuve "
		.. tostring(tope_nan)
		.. " vs "
		.. tostring(celda_nan)
		.. ")"
)

-- Un ancho NaN no devuelve NaN (cae a 1 px de celda), y el padding NaN se
-- trata como 0 en panel_size: ninguna de las dos rutas propaga NaN.
check(sano(tope_nan), "gridCellIn: gap NaN no propaga NaN (" .. tostring(tope_nan) .. ")")
check(sano(size.gridCellIn(0 / 0, grid.GAP, grid.GRID_PAD_H)), "gridCellIn: ancho NaN da un entero usable")
check(sano(size.gridCellIn(1500, grid.GAP, 0 / 0)), "gridCellIn: padding NaN da un entero usable")
check(size.gridCellIn(1 / 0, grid.GAP, grid.GRID_PAD_H) ~= 1 / 0, "gridCellIn: ancho inf no puede dar tope inf (panel_size.luau:146)")
check(sano(size.gridCellIn(-100, grid.GAP, grid.GRID_PAD_H)), "gridCellIn: ancho negativo no da 0 ni negativo")

-- En todo panel real (>= 800) el tope entra en el rango del control (min 80).
for _, ancho in ipairs({ 800, 850, 1000, 1500, 1900 }) do
	check(size.gridCellIn(ancho, grid.GAP, grid.GRID_PAD_H) >= 80, "gridCellIn(" .. ancho .. "): tope >= 80")
end

-- Fuera de dominio pero documentado: a 200 px el tope (74) cae por debajo del
-- mínimo del slider (80) y el control quedaría con max < min. No se alcanza
-- porque el panel mínimo es 800 (`grid()` nunca da menos).
check(size.gridCellIn(200, grid.GAP, grid.GRID_PAD_H) == 74, "gridCellIn(200): tope 74, bajo el mínimo del control (fuera de dominio)")

if #fallos > 0 then
	print("   " .. tostring(checks - #fallos) .. "/" .. tostring(checks) .. " checks OK")
	error("fallos:\n  " .. table.concat(fallos, "\n  "), 0)
end
print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  OK")
