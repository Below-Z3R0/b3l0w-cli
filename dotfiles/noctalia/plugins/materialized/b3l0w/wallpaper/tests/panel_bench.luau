--!nocheck
-- Benchmark del render: 2400 items en la grilla y Opciones abiertas, como el
-- panel viejo (`tests/panel_bench.luau` de 6347ad0^). Se corre con
-- `./tests/run.sh bench`; imprime ms/render y falla si supera el presupuesto
-- del host (25 ms por callback) por más de 4x.
--
-- No valida UI: sólo mide árbol + cálculo de ventana/geometría.

local function walk(node: any, fn: (any) -> ()): ()
	if type(node) ~= "table" then
		return
	end
	fn(node)
	for _, child in ipairs(node.children or {}) do
		walk(child, fn)
	end
end

local ITEMS = 2400
local RENDERS = 30
local BUDGET_MS = 25

TEST.reset()
TEST.catalog = { items = {}, source = "engine", loading = false }
for i = 1, ITEMS do
	TEST.catalog.items[i] = {
		id = "bench-" .. tostring(i),
		title = "Wallpaper de prueba con un título bastante largo #" .. tostring(i),
		kind = "video",
		thumb = "/tmp/bench.jpg",
		preview = "/tmp/bench.jpg",
	}
end

local function medir(nombre: string, preparar: () -> ()): number
	preparar()
	-- Un render de calentamiento: el primero arma memo/decodificaciones.
	open_as("compact", 1500, "panel")
	local start = os.clock()
	for _ = 1, RENDERS do
		open_as("compact", 1500, "panel")
	end
	local elapsed = (os.clock() - start) * 1000 / RENDERS
	print(string.format("%-10s %8.2f ms/render (%d items)", nombre, elapsed, ITEMS))
	return elapsed
end

local grilla = medir("grid", function()
	TEST.store.view.mode = "grid"
	TEST.store.view.columns = 4
end)

local opciones = medir("options", function()
	TEST.store.view.mode = "carousel"
	open_options(nil)
end)

-- Vuelve a la grilla para medir el peor caso con la ventana ya avanzada.
TEST.store.view.mode = "grid"
open_as("compact", 1500, "panel")
local scroll = nil
walk(TEST.tree, function(node)
	if node.__name == "scroll" then
		scroll = node
	end
end)
if scroll and scroll.props.onScroll then
	scroll.props.onScroll(999999, 999999)
end
local peor = medir("grid/fin", function()
	TEST.store.view.mode = "grid"
end)

local tope = math.max(grilla, opciones, peor)
print(string.format("presupuesto %d ms · peor %.2f ms", BUDGET_MS, tope))
if tope > BUDGET_MS * 4 then
	error(string.format("render fuera de presupuesto: %.2f ms > %d ms", tope, BUDGET_MS * 4))
end
