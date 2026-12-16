--!nocheck
-- Spec del modelo de coincidencias del picker de `match` (B3d): fuentes
-- (config / vivas / catalogo), dedupe, orden, filtro, grupos, indice y el
-- valor del borrador. Modulo puro: no hay host ni procesos.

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

local M = umbMatches

local function values(list)
	local out = {}
	for _, entry in ipairs(list) do table.insert(out, entry.value) end
	return out
end

local function joined(list)
	return table.concat(values(list), "|")
end

-- ── 1. campos que abren el picker ──────────────────────────────────────────

check("match.app_id es elegible", M.pickable("match.app_id") == true)
check("match.title es elegible", M.pickable("match.title") == true)
check("match.class es elegible", M.pickable("match.class") == true)
check("match.namespace es elegible", M.pickable("match.namespace") == true)
check("otro campo de match no es elegible", M.pickable("match.anything") == false)
check("un campo fuera de match no es elegible", M.pickable("layout.ratio") == false)
check("un campo anidado no es elegible", M.pickable("match.app_id.x") == false)
check("nil no rompe", M.pickable(nil) == false)
check("fieldOf devuelve el nombre", M.fieldOf("match.app_id") == "app_id")
check("fieldOf tolera espacios", M.fieldOf("  match.class  ") == "class")
check("fieldOf de otro campo es nil", M.fieldOf("name") == nil)

-- ── 2. colecta de las tres fuentes ─────────────────────────────────────────

local config = {
	window_rule = {
		{ match = { app_id = "kitty", title = "Terminal" } },
		{ match = { app_id = "firefox" } },
		{ name = "sin-match" },
	},
	layer_rule = {
		{ match = { namespace = "noctalia-bar-top" } },
	},
}
local live = {
	windows = {
		{ app_id = "kitty", title = "Terminal" },
		{ app_id = "code", title = "Visual Studio Code" },
	},
	layers = {
		{ namespace = "noctalia-bar-top", layer = "overlay" },
		{ namespace = "noctalia-wallpaper", layer = "background" },
	},
}
local catalog = { "kitty", "org.gnome.Nautilus" }

local list = M.collect({ config = config, live = live, catalog = catalog })
check("la lista no esta vacia", #list > 0, #list)
check("la config va primero", list[1].source == "config", list[1] and list[1].source)

-- config en el orden del archivo: kitty, Terminal, firefox y la capa
local configEntries = M.filter(list, "")
local configValues = {}
for _, entry in ipairs(list) do
	if entry.source == "config" then table.insert(configValues, entry.field .. "=" .. entry.value) end
end
check("config conserva el orden del archivo",
	table.concat(configValues, "|") == "app_id=kitty|title=Terminal|app_id=firefox|namespace=noctalia-bar-top",
	table.concat(configValues, "|"))
check("el detalle de la config cita la regla", list[1].detail == "#1", list[1].detail)

-- dedupe: kitty ya estaba en la config y vuelve por ventana viva y catalogo
local kittyRows = 0
for _, entry in ipairs(list) do
	if entry.value == "kitty" and entry.field == "app_id" then kittyRows += 1 end
end
check("la app_id repetida se deduplica", kittyRows == 1, kittyRows)
check("dedupe deja la de la config", (function()
	for _, entry in ipairs(list) do
		if entry.value == "kitty" and entry.field == "app_id" then return entry.source == "config" end
	end
	return false
end)())
check("el titulo repetido tambien se deduplica", (function()
	local count = 0
	for _, entry in ipairs(list) do
		if entry.value == "Terminal" and entry.field == "title" then count += 1 end
	end
	return count == 1
end)())
check("la capa repetida se deduplica", (function()
	local count = 0
	for _, entry in ipairs(list) do
		if entry.value == "noctalia-bar-top" then count += 1 end
	end
	return count == 1
end)())

-- tramo vivo: lo que no estaba en la config, alfabetico
local liveValues = {}
for _, entry in ipairs(list) do
	if entry.source == "live" then table.insert(liveValues, entry.value) end
end
check("las vivas quedan despues de la config", liveValues[1] == "code", liveValues[1])
check("las vivas estan en orden alfabetico",
	table.concat(liveValues, "|") == "code|noctalia-wallpaper|Visual Studio Code",
	table.concat(liveValues, "|"))

-- catalogo al final
check("el catalogo va al final", list[#list].source == "catalog", list[#list] and list[#list].source)
check("el catalogo trae el app_id con puntos", (function()
	for _, entry in ipairs(list) do
		if entry.value == "org.gnome.Nautilus" then return entry.field == "app_id" end
	end
	return false
end)())

-- ── 3. valores vacios o raros no entran ────────────────────────────────────

local dirty = M.collect({
	config = { window_rule = { { match = { app_id = "  ", title = "" } }, { match = { app_id = "ok" } } } },
	live = { windows = { { app_id = nil, title = nil }, "basura" } },
	catalog = { "" },
})
check("los vacios no entran", joined(dirty) == "ok", joined(dirty))
check("collect sin argumentos es una lista vacia", #M.collect(nil) == 0)
check("collect con tablas raras no rompe", #M.collect({ config = { window_rule = "no" }, live = { windows = 7 } }) == 0)
check("cada entrada tiene id estable", (function()
	for _, entry in ipairs(list) do
		if type(entry.id) ~= "string" or entry.id == "" then return false end
	end
	return true
end)())
check("no hay ids repetidos", (function()
	local seen = {}
	for _, entry in ipairs(list) do
		if seen[entry.id] then return false end
		seen[entry.id] = true
	end
	return true
end)())

-- ── 4. filtro ──────────────────────────────────────────────────────────────

check("filtro vacio devuelve todo", #M.filter(list, "") == #list)
check("filtro nil devuelve todo", #M.filter(list, nil) == #list)
check("filtro por valor", #M.filter(list, "org.gnome.Nautilus") == 1)
check("filtro sin mayusculas", joined(M.filter(list, "KITTY")) == "kitty")
check("filtro por campo", #M.filter(list, "namespace") == 2, #M.filter(list, "namespace"))
check("filtro por detalle (titulo de la ventana)", #M.filter(list, "visual") == 2, #M.filter(list, "visual"))
check("filtro por fuente", #M.filter(list, "live") >= 3, #M.filter(list, "live"))
check("varios terminos se piden todos", #M.filter(list, "code visual") == 2, #M.filter(list, "code visual"))
check("terminos que no coinciden juntos dan cero", #M.filter(list, "code kitty") == 0)
check("filtro sobre lista nil es vacio", #M.filter(nil, "x") == 0)

-- ── 5. grupos ──────────────────────────────────────────────────────────────

local groups = M.groups(M.filter(list, ""))
check("hay tres grupos", #groups == 3, #groups)
check("el primer grupo es la config", groups[1].name == "config", groups[1] and groups[1].name)
check("el segundo grupo son las vivas", groups[2].name == "live", groups[2] and groups[2].name)
check("el tercero es el catalogo", groups[3].name == "catalog", groups[3] and groups[3].name)
check("un grupo sin coincidencias no se dibuja", #M.groups(M.filter(list, "code")) == 1)
check("grupos de una lista vacia", #M.groups({}) == 0)
check("grupos tolera nil", #M.groups(nil) == 0)

-- ── 6. indice, paso y label ────────────────────────────────────────────────

check("count de la lista", M.count(list) == #list)
check("count tolera nil", M.count(nil) == 0)
check("at devuelve la entrada", M.at(list, 1).value == list[1].value)
check("at fuera de rango es nil", M.at(list, 99) == nil)
check("at con indice no numerico es nil", M.at(list, "1") == nil)
check("step baja", M.step(2, 4, -1) == 1)
check("step sube", M.step(1, 4, 1) == 2)
check("step da la vuelta al final", M.step(4, 4, 1) == 1)
check("step da la vuelta al principio", M.step(1, 4, -1) == 4)
check("step con total cero es cero", M.step(1, 0, 1) == 0)
check("step con indice invalido arranca en el primero", M.step(99, 4, 1) == 2)
check("label es el valor", M.label(list[1]) == list[1].value)
check("label de nil es vacio", M.label(nil) == "")

-- ── 7. valor del borrador ──────────────────────────────────────────────────

local draft = { match = { app_id = "firefox" } }
check("draftValue lee match.app_id", M.draftValue(draft, "app_id") == "firefox")
check("draftValue de un campo vacio es nil", M.draftValue(draft, "title") == nil)
check("draftValue sin match es nil", M.draftValue({ name = "x" }, "app_id") == nil)
check("draftValue de nil es nil", M.draftValue(nil, "app_id") == nil)

-- El valor del borrador entra PRIMERO si no estaba en la lista.
local withDraft = M.withDraft(list, { match = { app_id = "mi-app-rara" } }, "app_id")
check("el borrador se suma a la lista", #withDraft == #list + 1, #withDraft)
check("el valor del borrador va primero", withDraft[1].value == "mi-app-rara")
check("el borrador entra como config", withDraft[1].source == "config")
check("el borrador trae su id", withDraft[1].id == "draft:app_id:mi-app-rara", withDraft[1].id)
local same = M.withDraft(list, { match = { app_id = "kitty" } }, "app_id")
check("un valor que ya estaba no se duplica", #same == #list, #same)
check("withDraft sin campo es la lista original", #M.withDraft(list, draft, nil) == #list)
check("withDraft sin borrador es la lista original", #M.withDraft(list, nil, "app_id") == #list)
check("withDraft sobre nil no rompe", #M.withDraft(nil, nil, nil) == 0)

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
