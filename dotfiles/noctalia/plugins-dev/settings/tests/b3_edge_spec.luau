--!nocheck
-- Spec de bordes del modulo puro de estructuras (B3a/B3b), escrito por el
-- tester en contexto cero. No repite lo que ya cubre `structures_spec.luau`:
-- ataca entradas raras (tipos fuera del bloque, options duplicadas, paths con
-- segmentos vacios, claves no-string, valores gigantes) y fija los invariantes
-- que el editor necesita para no mentir en la cabecera ni perder datos.
--
-- Los rangos y los `values` del schema SI se aplican (B3c): un numero fuera de
-- `min`/`max` se clampea y un enum fuera de su lista se rechaza; los bordes de
-- esas dos reglas se fijan en `structures_spec.luau`.

local ok = 0
local fallas = 0

local function check(nombre, cond, detalle)
	if cond then
		ok += 1
		return
	end
	fallas += 1
	print("FALLA: " .. nombre .. (detalle ~= nil and (" — " .. tostring(detalle)) or ""))
end

local S = umbStructures

-- ── 1. raices: schema raro ─────────────────────────────────────────────────

do
	-- una raiz declarada dos veces (array y map) no se duplica
	local doc = { options = {
		{ path = "output", type = "map" },
		{ path = "output", type = "table" },
		{ path = "window_rule", type = "array_of_tables" },
		{ path = "window_rule", type = "array_of_tables" },
	} }
	local roots = S.roots(doc)
	check("una raiz repetida en el schema aparece una sola vez", #roots == 1, #roots)
	check("la ultima forma del schema manda", roots[1].id == "window_rule" and roots[1].kind == "array", roots[1] and roots[1].kind)
end
check("una raiz que el schema declara como table no entra al bloque", (function()
	local doc = { options = { { path = "output", type = "table" } } }
	return #S.roots(doc) == 0
end)())
check("un option sin path no rompe roots", (function()
	local doc = { options = { { type = "map" }, 7, { path = "output", type = "map" } } }
	return #S.roots(doc) == 1
end)())
check("roots tolera options que no es tabla", #S.roots({ options = "x" }) == 0)
check("rootById tolera roots nil", S.rootById(nil, "output") == nil and S.rootById({}, nil) == nil)

-- ── 2. campos: root invalido y options fuera de forma ──────────────────────

check("fields sin root no inventa campos", #S.fields({ options = {} }, nil) == 0)
check("fields con root sin id no inventa campos", #S.fields({ options = {} }, { kind = "map" }) == 0)
check("fields ignora una option con < fuera de la base", (function()
	local doc = { options = {
		{ path = "output", type = "map" },
		{ path = "output.<name>.scale", type = "float" },
		{ path = "output.<otro>.scale", type = "float" },
	} }
	local fields = S.fields(doc, { id = "output", kind = "map" })
	local paths = {}
	for _, field in ipairs(fields) do paths[field.path] = true end
	return paths["scale"] == true and paths["<otro>.scale"] == nil
end)())

-- ── 3. coercion: texto raro ────────────────────────────────────────────────

local intField = { type = "int", min = 0, max = 100, path = "w" }
local floatField = { type = "float", min = 0.25, max = 4.0, path = "scale" }
local listField = { type = "string_array", path = "buttons" }

do
	local value, good = S.coerce(intField, "0x10")
	check("int acepta hexadecimal de Lua", good and value == 16, value)
	value, good = S.coerce(intField, " +5 ")
	check("int acepta signo y espacios", good and value == 5, value)
	value, good = S.coerce(intField, "1e3")
	check("int clampea al max del schema (1e3 > 100)", good and value == 100, value)
	value, good = S.coerce(intField, "12,5")
	check("int rechaza la coma decimal", value == nil and good == false)
	value, good = S.coerce(intField, "")
	check("int vacio es desmarcar", value == nil and good == true)
	value, good = S.coerce(floatField, "-0.5")
	check("float clampea al min del schema (-0.5 < 0.25)", good and value == 0.25, value)
end

check("una lista descarta segmentos vacios", (function()
	local value, good = S.coerce(listField, " a, , b ,")
	return good and type(value) == "table" and #value == 2 and value[1] == "a" and value[2] == "b"
end)())
check("una lista vacia es desmarcar", (function()
	local value, good = S.coerce(listField, " , ")
	return value == nil and good == true
end)())
check("int_or_string_array separa y tipa cada elemento", (function()
	local field = { type = "int_or_string_array", path = "x" }
	local value, good = S.coerce(field, "1, dyn")
	return good and type(value) == "table" and value[1] == 1 and value[2] == "dyn"
end)())
check("int_or_string con un solo valor queda escalar", (function()
	local value, good = S.coerce({ type = "int_or_string", path = "x" }, "7")
	return good and value == 7
end)())
check("un enum acepta un valor de su lista", (function()
	local value, good = S.coerce({ type = "enum", values = { "a" }, path = "m" }, "a")
	return good and value == "a"
end)())
check("un enum sin values no restringe (el schema lo declara libre)", (function()
	local value, good = S.coerce({ type = "enum", path = "m" }, "libre")
	return good and value == "libre"
end)())

-- ── 4. paths: segmentos vacios y pisado de escalares ──────────────────────

local nested = { a = { b = 1 } }
check("un path con segmentos vacios resuelve igual que sin ellos", S.getPath(nested, "a..b") == 1, S.getPath(nested, "a..b"))
check("un path con punto inicial resuelve igual", S.getPath(nested, ".a.b") == 1, S.getPath(nested, ".a.b"))
check("getPath no rompe con un escalar a mitad de camino", S.getPath({ a = 3 }, "a.b") == nil)
do
	-- Fija el comportamiento: `setPath` reemplaza el escalar por una tabla. El
	-- schema real no tiene dos campos donde uno sea hoja y prefijo del otro, asi
	-- que no se alcanza desde la UI; queda documentado.
	local item = { blur = true }
	S.setPath(item, "blur.x", 1)
	check("setPath pisa un escalar intermedio sin avisar", type(item.blur) == "table" and item.blur.x == 1, type(item.blur))
end

-- ── 5. count e items coinciden con datos con forma de TOML ────────────────

local mapRoot = { id = "output", kind = "map" }
local arrayRoot = { id = "window_rule", kind = "array" }
check("count y items coinciden en un mapa con forma de TOML", (function()
	local value = { ["eDP-1"] = { scale = 1.5 }, ["HDMI-A-1"] = { scale = 2.0 } }
	return S.count(value, mapRoot) == #S.items(value, mapRoot) and S.count(value, mapRoot) == 2
end)())
check("count ignora valores que no son tablas en un mapa", (function()
	local value = { ["eDP-1"] = { scale = 1.5 }, roto = "no" }
	return S.count(value, mapRoot) == 1 and #S.items(value, mapRoot) == 1
end)())
check("count y items coinciden en un array", (function()
	local value = { { blur = true }, { blur = false } }
	return S.count(value, arrayRoot) == #S.items(value, arrayRoot) and S.count(value, arrayRoot) == 2
end)())

-- ── 6. preservacion de claves: mapa con basura y renombre ─────────────────

do
	local value = { ["eDP-1"] = { scale = 1.5 }, basura = "x" }
	local added = S.add(value, mapRoot, {})
	check("agregar a un mapa conserva un valor que no es tabla", added.basura == "x")
	local removed = S.remove(value, mapRoot, "eDP-1")
	check("borrar de un mapa conserva un valor que no es tabla", removed.basura == "x" and removed["eDP-1"] == nil)
	local renamed, okRename = S.rename(value, mapRoot, "eDP-1", "DP-1")
	check("renombrar conserva un valor que no es tabla", okRename and renamed.basura == "x" and renamed["DP-1"] ~= nil)
end
do
	local value = { ["item"] = { scale = 1 }, ["item2"] = { scale = 2 } }
	local _, _, key = S.add(value, mapRoot, {})
	check("la tercera clave de mapa salta las existentes", key == "item3", key)
end
do
	local unknown = { match = { app_id = "kitty" }, futuro = { nested = true } }
	local value = { unknown }
	local draft = S.clone(value[1])
	S.setPath(draft, "match.app_id", "alacritty")
	local saved = S.put(value, arrayRoot, "1", draft)
	check("guardar conserva una tabla desconocida anidada", saved[1].futuro ~= nil and saved[1].futuro.nested == true)
	check("guardar no muta el valor publicado", value[1].match.app_id == "kitty", value[1].match.app_id)
end

-- ── 7. claves que no son de la forma esperada ─────────────────────────────

do
	local arr = { { name = "a" }, { name = "b" } }
	check("put con clave no numerica agrega al final", #S.put(arr, arrayRoot, "x", { name = "c" }) == 3)
	check("remove con clave no numerica no borra nada", #S.remove(arr, arrayRoot, "x") == 2)
	check("remove con indice fuera de rango no borra nada", #S.remove(arr, arrayRoot, "9") == 2)
	check("put con indice fuera de rango agrega al final", #S.put(arr, arrayRoot, "8", { name = "z" }) == 3)
end
check("el label ignora un name que no es string", S.label(arrayRoot, { name = 5 }, "1") == "1")
check("el label de un mapa es la clave aunque el item tenga name", S.label(mapRoot, { name = "x" }, "eDP-1") == "eDP-1")
check("el label cae a la clave si match.app_id es una lista vacia", (function()
	local item = { match = { app_id = {} } }
	return S.label(arrayRoot, item, "2") == "2"
end)())

-- ── 8. numeros grandes en el seed del input ───────────────────────────────

check("format no imprime decimales de un entero grande", S.format(1e15) == "1e+15", S.format(1e15))
check("format de un float con ruido binario es corto", S.format(0.1 + 0.2) == "0.3", S.format(0.1 + 0.2))
check("format de un array con booleanos", S.format({ true, false }) == "true, false", S.format({ true, false }))
check("clone de un escalar lo devuelve igual", S.clone(true) == true and S.clone("x") == "x")

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
