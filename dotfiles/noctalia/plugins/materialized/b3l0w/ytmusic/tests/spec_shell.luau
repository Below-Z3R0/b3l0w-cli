--!nocheck
-- Shell: geometría del UI CONTRACT. Renderiza el engine y afirma los números
-- del contrato (root, body, header, tabs, controls) y la ausencia de `wrap`.

local checks = 0
local function eq(actual, esperado, etiqueta)
	checks += 1
	if actual ~= esperado then
		error(etiqueta .. ": esperaba " .. tostring(esperado) .. ", obtuve " .. tostring(actual))
	end
end

local function find(nodo, clave)
	if type(nodo) ~= "table" then
		return nil
	end
	if type(nodo.props) == "table" and nodo.props.key == clave then
		return nodo
	end
	for _, hijo in ipairs(nodo.children or {}) do
		local hit = find(hijo, clave)
		if hit ~= nil then
			return hit
		end
	end
	return nil
end

local function contar_botones(nodo)
	local total = 0
	if type(nodo) ~= "table" then
		return total
	end
	if nodo.__name == "button" then
		total += 1
	end
	for _, hijo in ipairs(nodo.children or {}) do
		total += contar_botones(hijo)
	end
	return total
end

local function tiene_wrap(nodo)
	if type(nodo) ~= "table" then
		return false
	end
	if type(nodo.props) == "table" and nodo.props.wrap == true then
		return true
	end
	for _, hijo in ipairs(nodo.children or {}) do
		if tiene_wrap(hijo) then
			return true
		end
	end
	return false
end

local function tiene_glyph(nodo, glyph)
	if type(nodo) ~= "table" then
		return false
	end
	if type(nodo.props) == "table" and (nodo.props.glyph == glyph or nodo.props.name == glyph) then
		return true
	end
	for _, hijo in ipairs(nodo.children or {}) do
		if tiene_glyph(hijo, glyph) then
			return true
		end
	end
	return false
end

local function find_name(nodo, nombre)
	if type(nodo) ~= "table" then
		return nil
	end
	if nodo.__name == nombre then
		return nodo
	end
	for _, hijo in ipairs(nodo.children or {}) do
		local hit = find_name(hijo, nombre)
		if hit ~= nil then
			return hit
		end
	end
	return nil
end

local function contar_prefijo(nodo, prefijo)
	local total = 0
	if type(nodo) ~= "table" then
		return total
	end
	if type(nodo.props) == "table" and type(nodo.props.key) == "string" then
		if string.sub(nodo.props.key, 1, #prefijo) == prefijo then
			total += 1
		end
	end
	for _, hijo in ipairs(nodo.children or {}) do
		total += contar_prefijo(hijo, prefijo)
	end
	return total
end

local filas = {}
for i = 1, 8 do
	table.insert(filas, { videoId = "v" .. tostring(i), title = "Tema " .. tostring(i), artist = "Artista", duration = "3:00", rank = i })
end
VALUES[keys.state.home] = { kind = "home", title = "Home", items = filas, continuation = "c1" }
VALUES[keys.state.search] = { kind = "search", title = "Buscar", items = filas, query = "x" }
VALUES[keys.state.player] = { playing = true, videoId = "v1", title = "Tema 1", position = 10, duration = 180 }
VALUES[keys.state.queue] = { session = "s1", items = filas, cursor = 0 }
VALUES[keys.state.status] = { busy = false, playing = true }

local function render(modo)
	RENDERS.tree = nil
	engine.open({}, modo)
	if RENDERS.tree == nil then
		error("shell/" .. modo .. ": no renderizó")
	end
	return RENDERS.tree
end

local compact = render("compact")
local root = find(compact, "ytmusic-root")
eq(root ~= nil, true, "root compact existe")
eq(root.props.width, 716, "root compact 716")
eq(find(compact, "body").props.height, 452, "body compact 452")
eq(find(compact, "header").props.height, 56, "header 56")
eq(find(compact, "tabs").props.height, 40, "tabs 40")
eq(find(compact, "controls").props.height, 96, "controls 96")
eq(contar_botones(find(compact, "tabs")), 4, "cuatro tabs")
eq(tiene_glyph(compact, "close"), true, "close visible")
eq(tiene_wrap(compact), false, "sin wrap")
eq(contar_prefijo(compact, "feed-"), 6, "seis filas en la página 1")

local float = render("float")
eq(find(float, "ytmusic-root").props.width, 1136, "root float 1136")
eq(find(float, "body").props.height, 612, "body float 612")

local full = render("full")
eq(find(full, "ytmusic-root").props.width, nil, "root full sin width")
eq(find(full, "content-scroll").props.height, 870, "scroll full 870")
eq(find(full, "content-scroll").props.width, 1688, "scroll full 1688")
eq(find(full, "main-row").props.height, 964, "main row full 964")
eq(find(full, "sidebar") ~= nil, true, "sidebar full")
eq(contar_prefijo(full, "sb-"), 8, "ocho vistas en el sidebar")
eq(find(full, "sb-charts") ~= nil, true, "charts en el sidebar")
eq(find(full, "player-bar") ~= nil, true, "playerbar full")
eq(find(full, "pb-play") ~= nil, true, "play en la playerbar")
eq(find(full, "pb-volume"), nil, "playerbar sin volumen")
eq(tiene_glyph(full, "heart"), false, "playerbar sin like")
eq(tiene_glyph(full, "repeat"), false, "playerbar sin repeat")

VALUES[keys.state.screen] = { screen = "queue" }
local cola = render("compact")
eq(contar_prefijo(cola, "queue-v"), 6, "cola página 1")
engine.key("Next", true)
eq(contar_prefijo(RENDERS.tree, "queue-v"), 2, "cola página 2 saltea las 6 primeras")
engine.key("Home", true)

VALUES[keys.state.screen] = { screen = "library" }
local library = render("compact")
eq(tiene_wrap(library), false, "library sin wrap")
eq(tiene_glyph(library, "library"), true, "library con su glifo")

VALUES[keys.state.screen] = { screen = "discover" }
local discover = render("compact")
eq(tiene_wrap(discover), false, "discover sin wrap")
eq(find(discover, "discover-charts") ~= nil, true, "discover sólo con acciones reales")
VALUES[keys.state.screen] = { screen = "home" }

VALUES[keys.state.screen] = { screen = "search" }
local search = render("compact")
local input = find_name(search, "input")
eq(input ~= nil, true, "input de búsqueda")
eq(input.props.key, "search-input-0", "input inicial")
WATCHERS[keys.state.search]({ query = "otra", title = "Resultados de otra", items = filas })
local search2 = render("compact")
eq(find_name(search2, "input").props.key, "search-input-1", "input re-sembrado")
eq(find_name(search2, "input").props.value, "otra", "input conserva la consulta, no el título")
VALUES[keys.state.screen] = { screen = "home" }

print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  shell OK")
