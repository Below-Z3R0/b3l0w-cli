--!nocheck
-- Spec del modulo puro de estructuras (B3a): raices del schema, campos por
-- item, paths anidados, coercion de texto, items de array/mapa y preservacion
-- de claves desconocidas. Sin host.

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

-- ── fixture: las siete raices + campos anidados, mas raices fuera de alcance ─

local schemaDoc = {
	version = "1",
	options = {
		{ path = "window_rule", type = "array_of_tables" },
		{ path = "window_rule[].match", type = "table" },
		{ path = "window_rule[].match.app_id", type = "string_or_string_array", format = "regex" },
		{ path = "window_rule[].match.content_type", type = "enum", values = { "none", "photo", "video", "game" } },
		{ path = "window_rule[].match.is_floating", type = "bool" },
		{ path = "window_rule[].blur", type = "bool", default = true },
		{ path = "window_rule[].blur_ignore_alpha", type = "float", min = 0.0, max = 1.0 },
		{ path = "window_rule[].border_width", type = "int", min = 0, max = 100 },
		{ path = "window_rule[].opacity", type = "float", min = 0.0, max = 1.0 },
		{ path = "window_rule[].title_bar_buttons", type = "string_array", values = { "minimize", "maximize", "close" } },
		{ path = "window_rule[].default_floating_size", type = "table" },
		{ path = "window_rule[].default_floating_size.width", type = "float", min = 0.1, max = 1.0 },
		{ path = "window_rule[].default_position.anchor", type = "enum", values = { "center", "top_left" }, default = "center" },
		{ path = "window_rule[].default_workspace", type = "int_or_string", min = 1, max = 64 },
		{ path = "window_rule[].vrr", type = "enum", values = { "disabled", "always", "fullscreen" } },
		{ path = "layer_rule", type = "array_of_tables" },
		{ path = "layer_rule[].match.layer", type = "enum", values = { "background", "top" } },
		{ path = "scratchpad", type = "array_of_tables" },
		{ path = "scratchpad[].name", type = "string" },
		{ path = "workspace", type = "array_of_tables" },
		{ path = "workspace[].index", type = "int", min = 1, max = 64 },
		{ path = "output", type = "map" },
		{ path = "output.<name>", type = "table" },
		{ path = "output.<name>.scale", type = "float", min = 0.25, max = 4.0 },
		{ path = "output.<name>.enabled", type = "bool", default = true },
		{ path = "output.<name>.layout", type = "table" },
		{ path = "output.<name>.layout.mode", type = "enum", values = { "scrolling", "dwindle", "master", "stacking" } },
		{ path = "output.<name>.position", type = "int_array", min = -100000, max = 100000 },
		{ path = "effects.pool", type = "map" },
		{ path = "effects.pool.<name>", type = "table" },
		{ path = "effects.pool.<name>.kind", type = "enum", values = { "border", "window", "screen" } },
		{ path = "effects.pool.<name>.choose", type = "string_array", format = "effect" },
		{ path = "effects.preset", type = "map" },
		{ path = "effects.preset.<name>.radius", type = "int", min = 0, max = 4096 },
		{ path = "effects.preset.<name>.light", type = "table" },
		{ path = "effects.preset.<name>.light.intensity", type = "float", min = 0.0, max = 4.0 },
		-- fuera de alcance: mapas de B4/parametros y una tabla con hijos
		{ path = "keybinds", type = "map" },
		{ path = "keybinds.<name>.action", type = "string" },
		{ path = "global_shortcuts", type = "map" },
		{ path = "animation.springs", type = "map" },
		{ path = "animation.springs.<name>.stiffness", type = "float" },
		{ path = "input.device", type = "array_of_tables" },
		{ path = "input.device[].name", type = "string" },
		{ path = "appearance", type = "table" },
		{ path = "appearance.blur", type = "bool" },
	},
}

-- ── 1. raices ────────────────────────────────────────────────────────────────

local roots = S.roots(schemaDoc)
check("el schema declara las siete raices del bloque", #roots == 7, #roots)
local ids = {}
for _, root in ipairs(roots) do table.insert(ids, root.id) end
check("las raices salen en el orden del bloque", table.concat(ids, ",") ==
	"window_rule,layer_rule,scratchpad,workspace,output,effects.pool,effects.preset", table.concat(ids, ","))
check("cuatro raices son arrays", (function()
	local count = 0
	for _, root in ipairs(roots) do if root.kind == "array" then count += 1 end end
	return count == 4
end)())
check("tres raices son mapas", (function()
	local count = 0
	for _, root in ipairs(roots) do if root.kind == "map" then count += 1 end end
	return count == 3
end)())
check("el label de una raiz con punto se aplana", S.labelKey("effects.pool") == "umbriel.structure.label.effects_pool", S.labelKey("effects.pool"))
check("sin schema no hay raices", #S.roots(nil) == 0 and #S.roots({}) == 0)
check("keybinds no es raiz del bloque", S.rootById(roots, "keybinds") == nil)
check("una raiz ausente del schema se omite", (function()
	local sinOutput = { options = { { path = "window_rule", type = "array_of_tables" }, { path = "output", type = "table" } } }
	local only = S.roots(sinOutput)
	return #only == 1 and only[1].id == "window_rule"
end)())
check("rootById encuentra la raiz por id", S.rootById(roots, "output") ~= nil and S.rootById(roots, "output").kind == "map")
check("rootById ignora ids desconocidos", S.rootById(roots, "nope") == nil)

-- ── 2. clave de plantilla -> raiz ────────────────────────────────────────────

check("window_rule suelto abre su raiz", S.rootOfKey("window_rule") == "window_rule")
check("window_rule[] abre su raiz", S.rootOfKey("window_rule[]") == "window_rule")
check("una plantilla de campo abre su raiz", S.rootOfKey("window_rule[].match.app_id") == "window_rule", S.rootOfKey("window_rule[].match.app_id"))
check("una plantilla de mapa abre su raiz", S.rootOfKey("output.<name>.scale") == "output", S.rootOfKey("output.<name>.scale"))
check("effects.pool.<name> gana sobre effects", S.rootOfKey("effects.pool.<name>.kind") == "effects.pool", S.rootOfKey("effects.pool.<name>.kind"))
check("workspaces no es workspace", S.rootOfKey("workspaces.foo") == nil, S.rootOfKey("workspaces.foo"))
check("keybinds no abre el editor de B3a", S.rootOfKey("keybinds.<name>.action") == nil)
check("una clave cualquiera no abre nada", S.rootOfKey("appearance.blur") == nil and S.rootOfKey(nil) == nil)

-- ── 3. campos desde el schema ────────────────────────────────────────────────

local windowRule = S.rootById(roots, "window_rule")
local fields = S.fields(schemaDoc, windowRule)
local byPath = {}
local order = {}
for _, field in ipairs(fields) do
	byPath[field.path] = field
	table.insert(order, field.path)
end
check("los campos salen del schema con path relativo", byPath["match.app_id"] ~= nil and byPath["blur"] ~= nil, #fields)
check("una tabla intermedia no es campo", byPath["match"] == nil and byPath["default_floating_size"] == nil)
check("el tipo viaja del schema", byPath["match.is_floating"].type == "bool")
check("los valores de enum viajan", byPath["match.content_type"].values ~= nil and byPath["match.content_type"].values[2] == "photo")
check("el rango viaja", byPath["border_width"].min == 0 and byPath["border_width"].max == 100)
check("el default viaja", byPath["blur"].default == true)
check("el formato viaja", byPath["match.app_id"].format == "regex")
check("el grupo sale del primer segmento", byPath["match.app_id"].group == "match" and byPath["default_position.anchor"].group == "default_position")
check("un campo plano cae en general", byPath["blur"].group == "general")
check("la clave del control es base + path", byPath["blur"].key == "window_rule[].blur", byPath["blur"].key)
check("los campos conservan el orden del schema", order[1] == "match.app_id" and order[2] == "match.content_type", order[1])
check("el campo anidado de un mapa sale con base <name>", (function()
	local output = S.rootById(roots, "output")
	local map = {}
	for _, field in ipairs(S.fields(schemaDoc, output)) do map[field.path] = field end
	return map["scale"] ~= nil and map["layout.mode"] ~= nil and map["layout"] == nil and map["scale"].key == "output.<name>.scale"
end)())
check("sin schema no hay campos", #S.fields(nil, windowRule) == 0)

local fieldMap = S.fieldMap(fields)
check("fieldMap indexa por clave de control", fieldMap["window_rule[].blur"] ~= nil)

-- ── 4. valor efectivo y defaults ─────────────────────────────────────────────

local item = { match = { app_id = "kitty" }, border_width = 3 }
check("un campo ausente se ve con su default", S.effective(item, byPath["blur"]) == true)
check("un campo presente manda sobre el default", S.effective({ blur = false }, byPath["blur"]) == false)
check("un campo anidado ausente usa el default del schema", S.effective(item, byPath["default_position.anchor"]) == "center")
check("un campo sin default se ve vacio", S.effective(item, byPath["opacity"]) == nil)
check("getPath lee anidado", S.getPath(item, "match.app_id") == "kitty")
check("getPath devuelve nil si falta", S.getPath(item, "match.nope.x") == nil)

local nested = {}
S.setPath(nested, "layout.master.position", "left")
check("setPath crea las tablas intermedias", nested.layout.master.position == "left")
S.setPath(nested, "layout.master.position", nil)
check("setPath con nil borra la hoja", nested.layout.master.position == nil and type(nested.layout.master) == "table")

-- ── 5. coercion de texto ─────────────────────────────────────────────────────

local function coerce(path, text)
	return S.coerce(byPath[path], text)
end
do
	local value, good = coerce("border_width", "12")
	check("int acepta digitos", good and value == 12)
	value, good = coerce("border_width", " 12.7 ")
	check("int recorta decimales", good and value == 12, value)
	value, good = coerce("border_width", "doce")
	check("int rechaza texto", value == nil and good == false)
	value, good = coerce("opacity", "0.35")
	check("float acepta decimales", good and value == 0.35)
	value, good = coerce("blur", "false")
	check("bool acepta false", good and value == false)
	value, good = coerce("blur", "quizas")
	check("bool rechaza otro texto", good == false)
	value, good = coerce("match.app_id", "kitty")
	check("string_or_string_array con un valor queda escalar", good and value == "kitty", type(value))
	value, good = coerce("match.app_id", "kitty, firefox")
	check("string_or_string_array con comas queda lista", good and type(value) == "table" and value[2] == "firefox", type(value))
	value, good = coerce("title_bar_buttons", "minimize,close")
	check("string_array se separa por comas", good and type(value) == "table" and value[1] == "minimize" and value[2] == "close")
	value, good = coerce("default_workspace", "3")
	check("int_or_string con digito es numero", good and value == 3, type(value))
	value, good = coerce("default_workspace", "dynamic")
	check("int_or_string con texto es string", good and value == "dynamic")
	value, good = coerce("blur", "")
	check("vacio es desmarcar, no error", value == nil and good == true)
	value, good = coerce("match.is_floating", true)
	check("un booleano ya tipado pasa tal cual", good and value == true)
end

-- ── 5b. rangos, no finitos y enum (B3c) ─────────────────────────────────────
-- El editor no manda al backend un valor que Umbriel va a corregir al cargar:
-- un numero fuera de `min`/`max` se clampea y se muestra clampeado, un
-- `inf`/`nan` se rechaza y un enum fuera de `values` es un error de campo.
do
	local value, good = S.coerce({ type = "float", min = 0.25, max = 4.0, path = "scale" }, "99")
	check("un float arriba del max se clampea al max", good and value == 4.0, value)
	value, good = S.coerce({ type = "int", min = 0, max = 100, path = "w" }, "-40")
	check("un int abajo del min se clampea al min", good and value == 0, value)
	value, good = coerce("border_width", "150")
	check("el rango del campo real del schema se aplica", good and value == 100, value)
	value, good = S.coerce({ type = "float", path = "libre" }, "12.5")
	check("sin rango el numero queda tal cual", good and value == 12.5, value)
	value, good = S.coerce({ type = "int", min = 0.4, max = 3.5, path = "raro" }, "9")
	check("un int se clampea a un entero aunque el borde no lo sea", good and value == 3, value)
	value, good = S.coerce({ type = "float", min = 0, max = 1, path = "opacity" }, "inf")
	check("inf no es un numero valido", value == nil and good == false, value)
	value, good = S.coerce({ type = "float", min = 0, max = 1, path = "opacity" }, "-inf")
	check("-inf no es un numero valido", value == nil and good == false, value)
	value, good = S.coerce({ type = "float", min = 0, max = 1, path = "opacity" }, "nan")
	check("nan no es un numero valido", value == nil and good == false, value)
	value, good = S.coerce({ type = "float", min = 0, max = 1, path = "opacity" }, 9)
	check("un numero ya tipado fuera de rango se clampea", good and value == 1, value)
end
do
	local value, good = coerce("match.content_type", "photo")
	check("un enum acepta un valor declarado en values", good and value == "photo", value)
	value, good = coerce("match.content_type", "nope")
	check("un enum rechaza un valor fuera de values", value == nil and good == false, value)
end
check("structures no filtra globals a la VM compartida", type(base) == "nil", type(base))

-- ── 6. items de array y mapa ─────────────────────────────────────────────────

local array = {
	{ name = "terminal", match = { app_id = "kitty" }, b3l0w_unknown = 7 },
	{ match = { app_id = { "firefox", "librewolf" } } },
	{},
}
local arrayItems = S.items(array, windowRule)
check("el array lista por indice", #arrayItems == 3 and arrayItems[1].key == "1" and arrayItems[2].key == "2", #arrayItems)
check("el label usa name", S.label(windowRule, array[1], "1") == "terminal")
check("el label cae a match.app_id", S.label(windowRule, array[2], "2") == "firefox")
check("el label cae al indice", S.label(windowRule, array[3], "3") == "3")
check("count de un array", S.count(array, windowRule) == 3)
check("itemAt encuentra por clave", S.itemAt(array, windowRule, "1") == array[1] and S.itemAt(array, windowRule, "9") == nil)

local mapRoot = S.rootById(roots, "output")
local map = { ["eDP-1"] = { scale = 1.5 }, ["HDMI-A-1"] = { scale = 2.0 }, roto = "no" }
local mapItems = S.items(map, mapRoot)
check("el mapa lista por clave ordenada", #mapItems == 2 and mapItems[1].key == "HDMI-A-1" and mapItems[2].key == "eDP-1", #mapItems)
check("el mapa ignora valores que no son tablas", S.count(map, mapRoot) == 2)
check("el label de un mapa es su clave", S.label(mapRoot, map["eDP-1"], "eDP-1") == "eDP-1")

-- defaults al crear: solo las hojas con default del schema
local nuevo = S.newItem(windowRule, fields)
check("el item nuevo trae los defaults del schema", nuevo.blur == true and nuevo.default_position ~= nil and nuevo.default_position.anchor == "center")
check("el item nuevo no trae claves sin default", nuevo.opacity == nil and nuevo.border_width == nil)

local added, addedItem, addedKey = S.add(array, windowRule, fields)
check("agregar a un array devuelve una clave nueva", addedKey == "4" and #added == 4, addedKey)
check("agregar no muta el valor original", #array == 3, #array)
check("agregar trae el item con defaults", addedItem.blur == true)
added, _, addedKey = S.add({}, windowRule, fields)
check("agregar al array vacio usa la clave 1", addedKey == "1" and #added == 1, addedKey)

local mapAdded, mapItem, mapKey = S.add(map, mapRoot, fields)
check("agregar a un mapa genera una clave unica", mapKey == "item" and mapAdded["item"] == mapItem, mapKey)
mapAdded, mapItem, mapKey = S.add(mapAdded, mapRoot, fields)
check("la segunda clave de mapa no pisa la primera", mapKey == "item2" and mapAdded["item"] ~= nil and mapAdded["item2"] == mapItem, mapKey)

local put = S.put(array, windowRule, "2", { name = "web" })
check("put reemplaza el item de un array", put[2].name == "web" and #put == 3)
put = S.put(array, windowRule, "8", { name = "late" })
check("put agrega si el indice no existe", #put == 4 and put[4].name == "late")
local putMap = S.put(map, mapRoot, "DP-2", { scale = 1.0 })
check("put escribe un item de mapa", putMap["DP-2"] ~= nil and map["DP-2"] == nil)

local removed = S.remove(array, windowRule, "2")
check("remove quita el item del array y reindexa", #removed == 2 and removed[2].name == nil, #removed)
local removedMap = S.remove(map, mapRoot, "eDP-1")
check("remove quita la clave del mapa", removedMap["eDP-1"] == nil and removedMap["HDMI-A-1"] ~= nil)

local renamed, renamedOk = S.rename(map, mapRoot, "eDP-1", "DP-1")
check("rename cambia la clave del mapa", renamedOk and renamed["DP-1"] ~= nil and renamed["eDP-1"] == nil)
local _, sameOk = S.rename(map, mapRoot, "eDP-1", "eDP-1")
check("rename a la misma clave es valido", sameOk == true)
local _, dupOk = S.rename(map, mapRoot, "eDP-1", "HDMI-A-1")
check("rename a una clave existente falla", dupOk == false)
local _, emptyOk = S.rename(map, mapRoot, "eDP-1", "")
check("rename a vacio falla", emptyOk == false)
local _, arrayOk = S.rename(array, windowRule, "1", "9")
check("rename no aplica a arrays", arrayOk == false)

-- ── 7. claves desconocidas y round-trip ────────────────────────────────────

local draft = S.clone(array[1])
S.setPath(draft, "match.app_id", "alacritty")
local saved = S.put({ draft }, windowRule, "1", draft)
check("editar preserva la clave desconocida", saved[1].b3l0w_unknown == 7)
check("editar aplica el cambio", saved[1].match.app_id == "alacritty")
check("el borrador es copia profunda", draft.match ~= array[1].match and array[1].match.app_id == "kitty")
check("clone copia arrays anidados", (function()
	local copy = S.clone({ { 1, 2 } })
	return copy[1] ~= nil and copy[1][2] == 2
end)())
check("format de lista para el seed", S.format({ "a", "b" }) == "a, b", S.format({ "a", "b" }))
check("format de booleano y nil", S.format(false) == "false" and S.format(nil) == "")

-- P8g: clearPath borra la clave sin tocar el resto (para "(ninguno)").
local clearedItem = S.clone(array[1])
clearedItem.default_scratchpad = "terminal"
S.clearPath(clearedItem, "default_scratchpad")
check("clearPath borra la clave", clearedItem.default_scratchpad == nil)
check("clearPath conserva el resto", clearedItem.name == array[1].name and clearedItem.match ~= nil)
local nestedClear = { layout = { mode = "dwindle", extra = 1 } }
S.clearPath(nestedClear, "layout.mode")
check("clearPath anidado borra solo la hoja", nestedClear.layout.mode == nil and nestedClear.layout.extra == 1)

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
