--!nocheck
-- Spec del editor de estructuras (B3a) sin sesion grafica: integracion desde
-- la pagina de Umbriel, selector de raices, lista de items, formulario con
-- defaults del schema, guardar explicito, agregar/borrar, mapa con renombre y
-- avisos de error. Los pedidos salen por estado; no hay procesos.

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

local function walk(node, visit)
	if type(node) ~= "table" then return end
	visit(node)
	for _, child in ipairs(node.children or {}) do walk(child, visit) end
end

local function nodesWhere(pred)
	local out = {}
	walk(captured.tree, function(node)
		if pred(node) then table.insert(out, node) end
	end)
	return out
end

local function hasText(text)
	return #nodesWhere(function(node) return node.props and node.props.text == text end) > 0
end

local function nodeByKey(key)
	return nodesWhere(function(node) return node.props and node.props.key == key end)[1]
end

local function byName(name)
	return nodesWhere(function(node) return node.__name == name end)
end

local function requests(action)
	local out = {}
	for _, item in ipairs(sent) do
		if type(item.value) == "table" and item.value.action == action then table.insert(out, item.value) end
	end
	return out
end

local function lastRequest(action)
	local list = requests(action)
	return list[#list]
end

-- ── fixture de schema: siete raices, campos reales de dos de ellas ──────────

local schema = {
	options = {
		{ path = "window_rule", type = "array_of_tables" },
		{ path = "window_rule[].match", type = "table" },
		{ path = "window_rule[].match.app_id", type = "string_or_string_array", format = "regex" },
		{ path = "window_rule[].match.is_floating", type = "bool" },
		{ path = "window_rule[].blur", type = "bool", default = true },
		{ path = "window_rule[].opacity", type = "float", min = 0.0, max = 1.0 },
		{ path = "window_rule[].border_width", type = "int", min = 0, max = 100 },
		{ path = "window_rule[].default_scrolling_column_order", type = "int" },
		{ path = "window_rule[].default_floating_size", type = "enum", values = { "small", "normal" }, default = "normal" },
		{ path = "window_rule[].default_scratchpad", type = "string" },
		{ path = "window_rule[].title_bar_buttons", type = "string_array" },
		{ path = "window_rule[].default_position.anchor", type = "enum", values = { "center", "top_left" }, default = "center" },
		{ path = "layer_rule", type = "array_of_tables" },
		{ path = "layer_rule[].blur", type = "bool" },
		{ path = "scratchpad", type = "array_of_tables" },
		{ path = "scratchpad[].name", type = "string" },
		{ path = "scratchpad[].spawn_when_empty", type = "string" },
		{ path = "scratchpad[].layout.mode", type = "enum", values = { "scrolling", "dwindle" } },
		{ path = "workspace", type = "array_of_tables" },
		{ path = "workspace[].index", type = "int", min = 1, max = 64 },
		{ path = "output", type = "map" },
		{ path = "output.<name>", type = "table" },
		{ path = "output.<name>.scale", type = "float", min = 0.25, max = 4.0 },
		{ path = "output.<name>.enabled", type = "bool", default = true },
		{ path = "output.<name>.layout", type = "table" },
		{ path = "output.<name>.layout.mode", type = "enum", values = { "scrolling", "dwindle", "master", "stacking" } },
		{ path = "effects.pool", type = "map" },
		{ path = "effects.pool.<name>.kind", type = "enum", values = { "border", "window", "screen" } },
		{ path = "effects.preset", type = "map" },
		{ path = "effects.preset.<name>.radius", type = "int", min = 0, max = 4096 },
	},
}

local roots = umbStructures.roots(schema)
local windowInfo = umbStructures.rootById(roots, "window_rule")
local outputInfo = umbStructures.rootById(roots, "output")
local windowFields = umbStructures.fields(schema, windowInfo)
local outputFields = umbStructures.fields(schema, outputInfo)

local windowValue = {
	{ name = "terminal", match = { app_id = "kitty" }, b3l0w_unknown = 7 },
	{ match = { app_id = "firefox" } },
}
local outputValue = { ["HDMI-A-1"] = { scale = 2.0 }, ["eDP-1"] = { scale = 1.5 } }

local function payload(root, kind, fields, value, errorText)
	return {
		status = "ready",
		root = root,
		kind = kind,
		roots = roots,
		fields = fields,
		value = value,
		scratchpadNames = { "terminal", "notes" },
		error = errorText,
	}
end

-- snapshot B2 con un escalar y la plantilla de window_rule (entrada al editor)
local snapshot = {
	revision = "fixture-2",
	values = {
		["alpha.x"] = { value = "1", type = "string", source = "default" },
		["window_rule[].match.app_id"] = { value = nil, type = "string_or_string_array", source = "default" },
	},
}
local index = umbSchema.build(snapshot, schema)
values[keys.snapshot] = { backend = { available = true, version = "0.1.0" }, updatedAt = 0 }
values[keys.umbriel] = {
	status = "ready", total = index.total, revision = index.revision,
	order = index.order, domains = index.domains, updatedAt = 0,
}
values[keys.structures] = payload("window_rule", "array", windowFields, windowValue)
values[keys.nav] = nil

screen.open({}, "float")

-- ── 1. entrada desde la pagina de Umbriel ──────────────────────────────────

local card = nodeByKey("card:umbriel")
check("la home tiene la tarjeta de Umbriel", card ~= nil)
if card ~= nil then card.props.onClick() end
check("Umbriel se dibuja", hasText("umbriel.title"))

local templateDomain = nodeByKey("umb:domain:window_rule[]")
check("la plantilla tiene su dominio en la sidebar", templateDomain ~= nil)
if templateDomain ~= nil then templateDomain.props.onClick() end
local openTemplate = nodeByKey("umb:open:window_rule[].match.app_id")
check("la fila plantilla ofrece abrir el editor", openTemplate ~= nil)
if openTemplate ~= nil then openTemplate.props.onClick() end
check("abrir la plantilla publica el pedido de estructura", #requests("structure") == 1, #requests("structure"))
check("el pedido lleva la raiz de la plantilla", lastRequest("structure").root == "window_rule", lastRequest("structure").root)
check("mientras carga se ve el estado", hasText("umbriel.structure.loading"))

-- el service responde con la raiz
fire(keys.structures, payload("window_rule", "array", windowFields, windowValue))

-- ── 2. cabecera, selector, lista y formulario ─────────────────────────────

check("la cabecera muestra el titulo", hasText("umbriel.structure.title"))
check("la cabecera muestra el contador de items", hasText("umbriel.structure.count"))
local rootRows = nodesWhere(function(node)
	local key = node.props and node.props.key
	return type(key) == "string" and string.sub(key, 1, 8) == "st:root:"
end)
check("el selector lista las siete raices", #rootRows == 7, #rootRows)
check("el selector marca la raiz activa", nodeByKey("st:root:window_rule") ~= nil and nodeByKey("st:root:output") ~= nil)
check("la lista de items muestra el name", hasText("terminal"))
check("la lista de items cae a match.app_id", hasText("firefox"))
local itemRows = nodesWhere(function(node)
	local key = node.props and node.props.key
	return type(key) == "string" and string.sub(key, 1, 8) == "st:item:"
end)
check("la lista tiene los dos items", #itemRows == 2, #itemRows)
check("el formulario muestra la clave del campo", hasText("match.app_id"))
check("el formulario agrupa por tabla", hasText("match"))
check("el formulario muestra el grupo general", hasText("general"))
check("el input siembra el valor del item", (function()
	-- match.app_id es un campo con picker: su input vive en `st:field-input:`.
	local inputs = nodesWhere(function(node)
		local key = node.props and node.props.key
		return node.__name == "input" and type(key) == "string"
			and (string.sub(key, 1, 10) == "umb:input:" or string.sub(key, 1, 15) == "st:field-input:")
	end)
	for _, input in ipairs(inputs) do
		if input.props.value == "kitty" then return true end
	end
	return false
end)())
check("un campo con default se dibuja marcado", (function()
	local toggles = byName("toggle")
	for _, toggle in ipairs(toggles) do
		if toggle.props.checked == true then return true end
	end
	return false
end)())
check("el campo de enum ausente es select con su default", (function()
	local selects = byName("select")
	for _, select in ipairs(selects) do
		local key = select.props.key or ""
		if string.find(key, "default_position.anchor", 1, true) ~= nil then
			return select.props.selectedIndex == 1 and select.props.options[1] == "center"
		end
	end
	return false
end)())
check("un array se edita como texto separado por comas", (function()
	local inputs = nodesWhere(function(node)
		local key = node.props and node.props.key
		return node.__name == "input" and type(key) == "string" and string.find(key, "title_bar_buttons", 1, true) ~= nil
	end)
	return #inputs == 1
end)())
check("sin cambios no hay aviso", not hasText("umbriel.structure.dirty"))

-- P8c: select de scratchpad y select de enum con `values`
local scratchSelect = nodeByKey("st:select:window_rule[].default_scratchpad")
check("default_scratchpad es un select", scratchSelect ~= nil and scratchSelect.__name == "select", scratchSelect and scratchSelect.__name)
check("la lista de items tiene paginador", nodeByKey("st:items:pager") ~= nil)
check("el select de scratchpad lista ninguno, default y los names", (function()
	if scratchSelect == nil then return false end
	local opts = scratchSelect.props.options or {}
	return #opts == 4 and opts[1] == "(ninguno)" and opts[2] == "default" and opts[3] == "terminal" and opts[4] == "notes"
end)(), scratchSelect and table.concat(scratchSelect.props.options or {}, ","))
check("el select de scratchpad arranca en ninguno", scratchSelect ~= nil and scratchSelect.props.selectedIndex == 1)
if scratchSelect ~= nil then scratchSelect.props.onChange(3, "terminal") end
local scratchAfter = nodeByKey("st:select:window_rule[].default_scratchpad")
check("elegir un scratchpad escribe el borrador", scratchAfter ~= nil and scratchAfter.props.selectedIndex == 3, scratchAfter and scratchAfter.props.selectedIndex)
local enumSelect = nil
for _, select in ipairs(byName("select")) do
	local key = tostring(select.props.key or "")
	if string.find(key, "output.<name>.layout.mode", 1, true) ~= nil or string.find(key, "default_position.anchor", 1, true) ~= nil then
		enumSelect = select
	end
end
check("los enums de estructuras usan select", enumSelect ~= nil and enumSelect.__name == "select")
check("el select de enum trae las opciones del schema", (function()
	local found = nil
	for _, select in ipairs(byName("select")) do
		local key = tostring(select.props.key or "")
		if string.find(key, "default_position.anchor", 1, true) ~= nil then found = select end
	end
	return found ~= nil and #(found.props.options or {}) == 2 and found.props.options[1] == "center" and found.props.options[2] == "top_left"
end)())

-- ── 3. editar no escribe: solo marca el borrador ───────────────────────────

local function inputFor(suffix)
	local inputs = nodesWhere(function(node)
		local key = node.props and node.props.key
		return node.__name == "input" and type(key) == "string" and string.find(key, suffix, 1, true) ~= nil
	end)
	return inputs[1]
end

local appInput = inputFor("match.app_id")
check("el input de match.app_id existe", appInput ~= nil)
local writesBefore = #requests("save-structure") + #requests("delete-item")
if appInput ~= nil then appInput.props.onSubmit("firefox") end
check("editar no escribe en el backend", #requests("save-structure") + #requests("delete-item") == writesBefore)
check("editar muestra el aviso de cambios sin guardar", hasText("umbriel.structure.dirty"))
local save = nodeByKey("st:save")
check("guardar se habilita con cambios", save ~= nil and save.props.enabled == true)

-- un valor invalido no rompe: avisa en la cabecera
local orderInput = inputFor("default_scrolling_column_order")
check("el campo int sin rango es input", orderInput ~= nil)
if orderInput ~= nil then orderInput.props.onSubmit("no-es-numero") end
check("un numero invalido se avisa", hasText("umbriel.structure.error.invalid"))
if orderInput ~= nil then orderInput.props.onSubmit("12") end

-- ── 4. guardar manda el bloque completo y preserva unknown ─────────────────

save = nodeByKey("st:save")
if save ~= nil then save.props.onClick() end
local saved = lastRequest("save-structure")
check("guardar publica save-structure", saved ~= nil)
check("el pedido lleva la raiz", saved ~= nil and saved.root == "window_rule", saved and saved.root)
check("el valor es una tabla completa", saved ~= nil and type(saved.value) == "table" and #saved.value == 2, saved and #saved.value)
check("guardar aplica el campo editado", saved ~= nil and saved.value[1].match.app_id == "firefox")
check("guardar aplica el scratchpad elegido", saved ~= nil and saved.value[1].default_scratchpad == "terminal", saved and saved.value[1].default_scratchpad)
check("guardar aplica el numero valido", saved ~= nil and saved.value[1].default_scrolling_column_order == 12, saved and saved.value[1].default_scrolling_column_order)
check("guardar preserva la clave desconocida", saved ~= nil and saved.value[1].b3l0w_unknown == 7)
check("guardar no toca el otro item", saved ~= nil and saved.value[2].match.app_id == "firefox")
check("tras guardar no hay aviso", not hasText("umbriel.structure.dirty"))

-- ── 5. agregar y borrar ────────────────────────────────────────────────────

local add = nodeByKey("st:add")
check("la lista tiene agregar", add ~= nil)
if add ~= nil then add.props.onClick() end
check("agregar suma un item local", (function()
	local rows = nodesWhere(function(node)
		local key = node.props and node.props.key
		return type(key) == "string" and string.sub(key, 1, 8) == "st:item:"
	end)
	return #rows == 3
end)(), "items: " .. tostring(#nodesWhere(function(node)
	local key = node.props and node.props.key
	return type(key) == "string" and string.sub(key, 1, 8) == "st:item:"
end)))
check("agregar marca cambios sin guardar", hasText("umbriel.structure.dirty"))
check("agregar no escribe todavia", #requests("save-structure") == 1)
check("el item nuevo trae defaults del schema", (function()
	local toggles = byName("toggle")
	local checked = 0
	for _, toggle in ipairs(toggles) do
		if toggle.props.checked == true then checked += 1 end
	end
	return checked >= 1
end)())

local delete = nodeByKey("st:delete")
check("la lista tiene borrar", delete ~= nil)
if delete ~= nil then delete.props.onClick() end
check("borrar pide confirmacion", hasText("umbriel.structure.deleteConfirm"))
check("el primer click no escribe", #requests("delete-item") == 0)
delete = nodeByKey("st:delete")
if delete ~= nil then delete.props.onClick() end
local deleted = lastRequest("delete-item")
check("confirmar publica delete-item", deleted ~= nil)
check("delete-item manda el bloque sin el item", deleted ~= nil and type(deleted.value) == "table" and #deleted.value == 2, deleted and #deleted.value)
check("delete-item lleva la raiz", deleted ~= nil and deleted.root == "window_rule")

-- el service re-lee despues del borrado
fire(keys.structures, payload("window_rule", "array", windowFields, { windowValue[1], windowValue[2] }))
check("tras borrar la lista queda con dos items", (function()
	local rows = nodesWhere(function(node)
		local key = node.props and node.props.key
		return type(key) == "string" and string.sub(key, 1, 8) == "st:item:"
	end)
	return #rows == 2
end)())

-- ── 6. raiz de mapa: lista por clave y renombre ────────────────────────────

local outputRoot = nodeByKey("st:root:output")
check("el selector tiene la raiz de mapas", outputRoot ~= nil)
if outputRoot ~= nil then outputRoot.props.onClick() end
check("cambiar de raiz pide la estructura", lastRequest("structure") ~= nil and lastRequest("structure").root == "output", lastRequest("structure") and lastRequest("structure").root)
fire(keys.structures, payload("output", "map", outputFields, outputValue))
check("el mapa lista sus claves ordenadas", hasText("HDMI-A-1") and hasText("eDP-1"))
check("el mapa edita la clave como nombre", (function()
	local name = nodeByKey("st:name")
	return name ~= nil and name.props.value == "HDMI-A-1"
end)())
check("el mapa muestra el campo del item", hasText("scale"))
local nameInput = nodeByKey("st:name")
if nameInput ~= nil then nameInput.props.onChange("DP-2") end
check("renombrar marca cambios", hasText("umbriel.structure.dirty"))
local saveMap = nodeByKey("st:save")
if saveMap ~= nil then saveMap.props.onClick() end
local renamed = lastRequest("save-structure")
check("el guardado del mapa usa la clave nueva", renamed ~= nil and renamed.root == "output" and renamed.value["DP-2"] ~= nil, renamed and renamed.root)
check("la clave vieja desaparece", renamed ~= nil and renamed.value["HDMI-A-1"] == nil)
check("el otro item del mapa sigue", renamed ~= nil and renamed.value["eDP-1"] ~= nil)

-- ── 7. error del backend y reintento ──────────────────────────────────────

fire(keys.structures, payload("output", "map", outputFields, outputValue, "no se pudo validar"))
check("el error del backend se muestra", hasText("no se pudo validar"))
fire(keys.structures, { status = "error", root = "output", message = "boom" })
check("el error de carga se dibuja", hasText("boom") and hasText("umbriel.structure.error.title"))
local retry = nodeByKey("st:retry")
check("el error ofrece reintentar", retry ~= nil)
if retry ~= nil then retry.props.onClick() end
check("reintentar pide la estructura otra vez", lastRequest("structure") ~= nil and lastRequest("structure").root == "output")

-- ── 8. volver y boton de estructuras en la cabecera ───────────────────────

fire(keys.structures, payload("output", "map", outputFields, outputValue))
local back = nodeByKey("st:back")
check("el editor tiene volver", back ~= nil)
if back ~= nil then back.props.onClick() end
check("volver repinta Umbriel", hasText("umbriel.title"))
local structuresButton = nodeByKey("umb:structures")
check("la cabecera de Umbriel tiene Estructuras", structuresButton ~= nil)
if structuresButton ~= nil then structuresButton.props.onClick() end
check("el boton abre el editor", lastRequest("structure") ~= nil and lastRequest("structure").root == "window_rule", lastRequest("structure") and lastRequest("structure").root)

-- ── 9. navegacion por IPC y compuerta de panel cerrado ────────────────────

fire(keys.structures, payload("window_rule", "array", windowFields, windowValue))
fire(keys.nav, { page = "structure", root = "output" })
check("nav abre el editor de una raiz", lastRequest("structure").root == "output")
fire(keys.nav, { page = "umbriel" })
check("nav a Umbriel repinta la pagina", hasText("umbriel.title"))

-- ── 10. el trial (B6) NO se dibuja en la pagina: el banner es del shell ────
--
-- El banner global vive en `lib/screen.luau` (visible en Estructuras, Atajos
-- y Backups). La pagina de estructuras solo dibuja su cuerpo: si tambien
-- dibujara el banner, el usuario veria DOS. Su cobertura esta en
-- `tests/trial_banner_spec.luau`.

fire(keys.nav, { page = "structure", root = "output" })
fire(keys.structures, payload("output", "map", outputFields, outputValue))
check("la pagina no dibuja el banner del trial", nodeByKey("trial:banner") == nil)
check("la pagina no dibuja Keep", nodeByKey("trial:keep") == nil)
check("la pagina no dibuja Go back", nodeByKey("trial:revert") == nil)
check("la pagina sigue mostrando Guardar", nodeByKey("st:save") ~= nil)
check("la pagina sigue mostrando Borrar", nodeByKey("st:delete") ~= nil)

-- El cuerpo de la pagina usa todo el alto: el banner lo descuenta el shell.
local form = nodeByKey("st:form:output")
check("el formulario toma el alto del cuerpo", form ~= nil and form.props.height > 0, form and form.props.height)

-- ── 11. confirmacion de descarte y singular del contador ──────────────────

fire(keys.structures, payload("window_rule", "array", windowFields, windowValue))
fire(keys.structures, payload("window_rule", "array", windowFields, { windowValue[1] }))
check("un solo item usa el singular", hasText("umbriel.structure.countOne"))
fire(keys.structures, payload("window_rule", "array", windowFields, windowValue))
check("dos items usan el plural", hasText("umbriel.structure.count") and not hasText("umbriel.structure.countOne"))

local edited = inputFor("match.app_id")
if edited ~= nil then edited.props.onSubmit("alacritty") end
check("el borrador quedo con cambios", hasText("umbriel.structure.dirty"))
local structureRequests = #requests("structure")
local pickOutput = nodeByKey("st:root:output")
if pickOutput ~= nil then pickOutput.props.onClick() end
check("cambiar de raiz con cambios pide confirmacion", nodeByKey("st:discard-view") ~= nil)
check("no navega antes de confirmar", #requests("structure") == structureRequests)
local cancelDiscard = nodeByKey("st:discard-cancel")
check("el pedido ofrece Cancelar", cancelDiscard ~= nil)
if cancelDiscard ~= nil then cancelDiscard.props.onClick() end
check("Cancelar cierra el pedido", nodeByKey("st:discard-view") == nil)
check("Cancelar no navega", #requests("structure") == structureRequests)
check("Cancelar conserva el borrador", hasText("umbriel.structure.dirty"))
local keptInput = inputFor("match.app_id")
check("Cancelar conserva el valor editado", keptInput ~= nil and keptInput.props.value == "alacritty", keptInput and keptInput.props.value)

pickOutput = nodeByKey("st:root:output")
if pickOutput ~= nil then pickOutput.props.onClick() end
local discardButton = nodeByKey("st:discard")
check("el pedido ofrece Descartar", discardButton ~= nil)
if discardButton ~= nil then discardButton.props.onClick() end
check("Descartar cambia de raiz", lastRequest("structure").root == "output", lastRequest("structure").root)
check("Descartar limpia el aviso", not hasText("umbriel.structure.dirty"))

-- lo mismo al cambiar de item
fire(keys.structures, payload("window_rule", "array", windowFields, windowValue))
edited = inputFor("match.app_id")
if edited ~= nil then edited.props.onSubmit("wezterm") end
local secondItem = nodeByKey("st:item:2")
check("la lista tiene el segundo item", secondItem ~= nil)
if secondItem ~= nil then secondItem.props.onClick() end
check("cambiar de item con cambios pide confirmacion", nodeByKey("st:discard-view") ~= nil)
discardButton = nodeByKey("st:discard")
if discardButton ~= nil then discardButton.props.onClick() end
local secondDraft = inputFor("match.app_id")
check("Descartar cambia de item", secondDraft ~= nil and secondDraft.props.value == "firefox", secondDraft and secondDraft.props.value)

-- ── 12. salir del editor con un borrador sucio (B3c) ──────────────────────

fire(keys.structures, payload("window_rule", "array", windowFields, windowValue))
edited = inputFor("match.app_id")
if edited ~= nil then edited.props.onSubmit("alacritty") end
check("el borrador sucio se marca en la cabecera", hasText("umbriel.structure.dirty"))
back = nodeByKey("st:back")
if back ~= nil then back.props.onClick() end
check("volver con cambios pide confirmacion", nodeByKey("st:discard-view") ~= nil)
check("volver no repinta Umbriel antes de confirmar", not hasText("umbriel.title"))
local cancelLeave = nodeByKey("st:discard-cancel")
if cancelLeave ~= nil then cancelLeave.props.onClick() end
check("Cancelar sigue en el editor", nodeByKey("st:discard-view") == nil and not hasText("umbriel.title"))
check("Cancelar conserva el borrador sucio", hasText("umbriel.structure.dirty"))
local keptOnLeave = inputFor("match.app_id")
check("Cancelar conserva el valor editado al volver", keptOnLeave ~= nil and keptOnLeave.props.value == "alacritty", keptOnLeave and keptOnLeave.props.value)
back = nodeByKey("st:back")
if back ~= nil then back.props.onClick() end
local discardLeave = nodeByKey("st:discard")
if discardLeave ~= nil then discardLeave.props.onClick() end
check("Descartar vuelve a Umbriel", hasText("umbriel.title"))
check("volver reusa el indice cacheado de Umbriel", lastRequest("schema") ~= nil)

-- el close del panel pregunta igual que volver
fire(keys.nav, { page = "structure", root = "window_rule" })
fire(keys.structures, payload("window_rule", "array", windowFields, windowValue))
edited = inputFor("match.app_id")
if edited ~= nil then edited.props.onSubmit("kitty") end
local closeButton = nodeByKey("st:close")
check("el editor tiene su close", closeButton ~= nil)
if closeButton ~= nil then closeButton.props.onClick() end
check("cerrar con cambios pide confirmacion", nodeByKey("st:discard-view") ~= nil)
local closeCancel = nodeByKey("st:discard-cancel")
if closeCancel ~= nil then closeCancel.props.onClick() end
check("Cancelar no cierra el editor", hasText("umbriel.structure.dirty"))

-- ── 15. picker de `match` (B3d) ────────────────────────────────────────────
-- El service publica las coincidencias (config + ventanas y capas vivas) y el
-- campo match.app_id abre la lista: abrir, buscar, elegir, Escape (cierra el
-- picker y NO el panel), "Escribir a mano" y el reintento del error.

local function rowsWithPrefix(prefix)
	return nodesWhere(function(node)
		local key = node.props and node.props.key
		return type(key) == "string" and string.sub(key, 1, #prefix) == prefix
	end)
end

local closes = 0
panel.close = function() closes += 1 end

-- La regla activa ya tiene match.app_id = kitty (seccion 14): el boton esta.
local pickButton = nodeByKey("st:pick:window_rule[].match.app_id")
check("el campo match.app_id tiene boton Elegir", pickButton ~= nil)
check("los campos que no son match no tienen boton", nodeByKey("st:pick:window_rule[].layout.ratio") == nil)
check("el picker arranca cerrado", nodeByKey("st:pick:list") == nil)

local opensBefore = #requests("matches")
if pickButton ~= nil then pickButton.props.onClick() end
check("abrir el picker pide las coincidencias", #requests("matches") == opensBefore + 1, #requests("matches") - opensBefore)
check("con la lista en carga el picker se dibuja", nodeByKey("st:pick:list") ~= nil)
check("mientras carga se avisa", hasText("umbriel.match.loading"))
check("el picker tiene buscador", nodeByKey("st:pick:input") ~= nil)
check("el titulo nombra el campo", hasText("umbriel.match.title"))
check("el formulario no se dibuja debajo del picker", nodeByKey("st:form:window_rule") == nil)

local matchFixtures = {
	{ id = "config:app_id:kitty", value = "kitty", field = "app_id", source = "config", detail = "window_rule[1]" },
	{ id = "config:app_id:firefox", value = "firefox", field = "app_id", source = "config", detail = "window_rule[2]" },
	{ id = "live:app_id:code", value = "code", field = "app_id", source = "live", detail = "Visual Studio Code" },
	{ id = "live:namespace:noctalia-bar-top", value = "noctalia-bar-top", field = "namespace", source = "live", detail = "overlay" },
}
fire(keys.matchPicker, { status = "ready", entries = matchFixtures, error = nil })

check("el picker lista las cuatro coincidencias", #rowsWithPrefix("st:pick-row:") == 4, #rowsWithPrefix("st:pick-row:"))
check("el picker agrupa por fuente", #rowsWithPrefix("st:pick-group:") == 2, #rowsWithPrefix("st:pick-group:"))
check("el encabezado trae el contador", hasText("umbriel.match.count"))
check("el grupo de la config se rotula", hasText("umbriel.match.group.config"))
check("el grupo vivo se rotula", hasText("umbriel.match.group.live"))
check("el picker muestra el detalle de la ventana", hasText("Visual Studio Code"))
check("el picker marca el campo de la entrada", hasText("namespace"))

-- Buscar filtra sin elegir: tipear no toca el borrador.
local search = nodeByKey("st:pick:input")
if search ~= nil then search.props.onChange("code") end
check("buscar filtra la lista", #rowsWithPrefix("st:pick-row:") == 1, #rowsWithPrefix("st:pick-row:"))
check("buscar deja un solo grupo", #rowsWithPrefix("st:pick-group:") == 1)
local appInputPick = inputFor("match.app_id")
check("buscar no toca el borrador", appInputPick == nil or appInputPick.props.value == "kitty")

-- Sin coincidencias el picker avisa y el indice no apunta a una fila muerta.
if search ~= nil then search.props.onChange("zzzz") end
check("sin coincidencias el picker avisa", hasText("umbriel.match.empty"))
local writesAtPick = #requests("save-structure") + #requests("delete-item")
if search ~= nil then search.props.onChange("") end

-- Elegir una fila escribe el borrador (sin guardar) y cierra el picker.
local rows = rowsWithPrefix("st:pick-row:")
local firefoxRow = nil
for _, row in ipairs(rows) do
	if string.find(tostring(row.props.key), "firefox", 1, true) ~= nil then firefoxRow = row end
end
check("la fila de firefox esta", firefoxRow ~= nil)
if firefoxRow ~= nil then firefoxRow.props.onClick() end
check("elegir cierra el picker", nodeByKey("st:pick:list") == nil)
check("elegir no escribe en el backend", #requests("save-structure") + #requests("delete-item") == writesAtPick)
check("elegir deja el aviso de cambios sin guardar", hasText("umbriel.structure.dirty"))
local afterPick = inputFor("match.app_id")
check("elegir escribe el campo del borrador", afterPick ~= nil and afterPick.props.value == "firefox", afterPick and afterPick.props.value)
check("el formulario vuelve", nodeByKey("st:form:window_rule") ~= nil)

-- Escape con el picker abierto cierra el picker y NO el panel.
local escapeButton = nodeByKey("st:pick:window_rule[].match.app_id")
local closesBefore = closes
if escapeButton ~= nil then escapeButton.props.onClick() end
check("el picker se reabre", nodeByKey("st:pick:list") ~= nil)
screen.onKey("Escape", true)
check("Escape cierra el picker", nodeByKey("st:pick:list") == nil)
check("Escape no cierra el panel", closes == closesBefore, closes - closesBefore)
check("el formulario sigue ahi despues de Escape", nodeByKey("st:form:window_rule") ~= nil)

-- Enter elige el resaltado; las flechas mueven el indice.
local reopen = nodeByKey("st:pick:window_rule[].match.app_id")
if reopen ~= nil then reopen.props.onClick() end
screen.onKey("ArrowDown", true)
screen.onKey("Enter", true)
check("Enter elige el resaltado y cierra el picker", nodeByKey("st:pick:list") == nil)
local chosenByEnter = inputFor("match.app_id")
check("Enter escribe la coincidencia resaltada", chosenByEnter ~= nil and chosenByEnter.props.value == "firefox", chosenByEnter and chosenByEnter.props.value)

-- "Escribir a mano" cierra la lista y devuelve el input del campo.
local manualOpen = nodeByKey("st:pick:window_rule[].match.app_id")
if manualOpen ~= nil then manualOpen.props.onClick() end
local manualButton = nodeByKey("st:pick:manual")
check("el picker ofrece escribir a mano", manualButton ~= nil)
if manualButton ~= nil then manualButton.props.onClick() end
check("escribir a mano cierra el picker", nodeByKey("st:pick:list") == nil)
check("escribir a mano deja el input del campo", inputFor("match.app_id") ~= nil)

-- Error de lectura: el picker lo dice y el boton Reintentar pide otra vez.
local retryOpen = nodeByKey("st:pick:window_rule[].match.app_id")
if retryOpen ~= nil then retryOpen.props.onClick() end
fire(keys.matchPicker, { status = "error", entries = {}, error = "sin backend" })
check("el error del picker se muestra", hasText("umbriel.match.error.title"))
check("el error trae el mensaje", hasText("sin backend"))
local retry = nodeByKey("st:pick:retry")
check("el error ofrece reintentar", retry ~= nil)
local retriesBefore = #requests("matches")
if retry ~= nil then retry.props.onClick() end
check("reintentar pide la lista otra vez", #requests("matches") == retriesBefore + 1, #requests("matches") - retriesBefore)

-- Cerrar el picker con su boton deja el editor como estaba.
local closePick = nodeByKey("st:pick:close")
check("el picker tiene su boton de volver", closePick ~= nil)
if closePick ~= nil then closePick.props.onClick() end
check("volver cierra el picker", nodeByKey("st:pick:list") == nil)

-- ── 16. P8c: scratchpad select, valor fuera de lista y picker de apps ──────

check("scratchpadNames filtra vacios y repetidos", (function()
	local names = umbStructures.scratchpadNames({ { name = "b" }, { name = " " }, { name = "a" }, { name = "b" }, { name = 3 } })
	return #names == 2 and names[1] == "b" and names[2] == "a"
end)())

fire(keys.nav, { page = "structure", root = "window_rule" })
fire(keys.structures, payload("window_rule", "array", windowFields, { { name = "terminal", default_scratchpad = "ghost", match = { app_id = "kitty" } } }))
local ghostSelect = nodeByKey("st:select:window_rule[].default_scratchpad")
check("un valor fuera de la lista se agrega al select", (function()
	if ghostSelect == nil then return false end
	local opts = ghostSelect.props.options or {}
	return #opts == 5 and opts[5] == "ghost"
end)(), ghostSelect and table.concat(ghostSelect.props.options or {}, ","))
check("el indice seleccionado apunta al valor actual", ghostSelect ~= nil and ghostSelect.props.selectedIndex == 5, ghostSelect and ghostSelect.props.selectedIndex)
if ghostSelect ~= nil then ghostSelect.props.onChange(1, "(ninguno)") end
local cleared = nodeByKey("st:select:window_rule[].default_scratchpad")
check("(ninguno) vuelve el select a vacio", cleared ~= nil and cleared.props.selectedIndex == 1)
local saveClear = nodeByKey("st:save")
check("tras elegir (ninguno) guardar se habilita", saveClear ~= nil and saveClear.props.enabled == true)
if saveClear ~= nil then saveClear.props.onClick() end
local savedClear = lastRequest("save-structure")
check("(ninguno) borra la clave del TOML guardado", savedClear ~= nil and savedClear.value[1].default_scratchpad == nil,
	savedClear and savedClear.value[1].default_scratchpad)

-- Raiz scratchpad: input spawn_when_empty + boton Elegir + picker de apps.
local scratchRoot = umbStructures.rootById(roots, "scratchpad")
local scratchFields = umbStructures.fields(schema, scratchRoot)
local scratchValue = { { name = "terminal", spawn_when_empty = "foot", layout = { mode = "dwindle" } } }
fire(keys.nav, { page = "structure", root = "scratchpad" })
fire(keys.structures, payload("scratchpad", "array", scratchFields, scratchValue))
check("spawn_when_empty tiene input con el valor", (function()
	local node = nodeByKey("st:field-input:scratchpad[].spawn_when_empty")
	return node ~= nil and node.props.value == "foot"
end)())
local appsPickButton = nodeByKey("st:pick:scratchpad[].spawn_when_empty")
check("spawn_when_empty tiene boton Elegir", appsPickButton ~= nil and appsPickButton.props.text == "Elegir…", appsPickButton and appsPickButton.props.text)
check("scratchpad[].layout.mode es select", (function()
	for _, select in ipairs(byName("select")) do
		local key = tostring(select.props.key or "")
		if string.find(key, "scratchpad[].layout.mode", 1, true) ~= nil then
			return #(select.props.options or {}) == 2 and select.props.options[2] == "dwindle" and select.props.selectedIndex == 2
		end
	end
	return false
end)())
check("el render del picker no se dibuja aun", nodeByKey("st:apps:list") == nil)

local appsBefore = #requests("apps")
if appsPickButton ~= nil then appsPickButton.props.onClick() end
check("abrir el picker pide las apps", #requests("apps") == appsBefore + 1, #requests("apps") - appsBefore)
check("el picker de apps reemplaza el formulario", nodeByKey("st:apps:list") ~= nil and nodeByKey("st:form:scratchpad") == nil)
check("mientras carga avisa", hasText("umbriel.apps.loading"))
check("el picker tiene buscador", nodeByKey("st:apps:input") ~= nil)

local appFixtures = {
	{ id = "foot.desktop", name = "Foot Terminal", command = "foot --app-id scratchpad-terminal" },
	{ id = "firefox.desktop", name = "Firefox", command = "firefox" },
	{ id = "nano.desktop", name = "Nano", command = "nano" },
}
fire(keys.appPicker, { status = "ready", entries = appFixtures, error = nil })
check("el picker lista las tres apps", #rowsWithPrefix("st:app-row:") == 3, #rowsWithPrefix("st:app-row:"))
check("el picker muestra nombre y comando", hasText("Foot Terminal") and hasText("foot --app-id scratchpad-terminal"))
local appsSearch = nodeByKey("st:apps:input")
if appsSearch ~= nil then appsSearch.props.onChange("foot") end
check("buscar filtra las apps", #rowsWithPrefix("st:app-row:") == 1, #rowsWithPrefix("st:app-row:"))
if appsSearch ~= nil then appsSearch.props.onChange("zzz") end
check("sin apps el picker avisa", hasText("umbriel.apps.empty"))
if appsSearch ~= nil then appsSearch.props.onChange("") end
check("borrar la busqueda restaura la lista", #rowsWithPrefix("st:app-row:") == 3)
check("buscar no escribe el borrador", nodeByKey("st:field-input:scratchpad[].spawn_when_empty") == nil)

local writesBeforeApp = #requests("save-structure")
local footRow = nodeByKey("st:app-row:foot.desktop")
check("la fila de foot esta", footRow ~= nil)
if footRow ~= nil then footRow.props.onClick() end
check("elegir cierra el picker", nodeByKey("st:apps:list") == nil)
check("elegir escribe el comando en el campo", (function()
	local node = nodeByKey("st:field-input:scratchpad[].spawn_when_empty")
	return node ~= nil and node.props.value == "foot --app-id scratchpad-terminal"
end)(), nodeByKey("st:field-input:scratchpad[].spawn_when_empty") and nodeByKey("st:field-input:scratchpad[].spawn_when_empty").props.value)
check("elegir marca cambios sin guardar", hasText("umbriel.structure.dirty"))
check("elegir no escribe en el backend", #requests("save-structure") == writesBeforeApp)
local saveScratch = nodeByKey("st:save")
if saveScratch ~= nil then saveScratch.props.onClick() end
local savedScratch = lastRequest("save-structure")
check("guardar escribe el comando elegido", savedScratch ~= nil and savedScratch.value[1].spawn_when_empty == "foot --app-id scratchpad-terminal", savedScratch and savedScratch.value[1].spawn_when_empty)

-- Escape cierra el picker de apps y Enter elige el resaltado.
local reopenApps = nodeByKey("st:pick:scratchpad[].spawn_when_empty")
if reopenApps ~= nil then reopenApps.props.onClick() end
local appCloses = 0
local hostCloseApps = panel.close
panel.close = function() appCloses += 1 end
screen.onKey("Escape", true)
check("Escape cierra el picker de apps", nodeByKey("st:apps:list") == nil)
check("Escape del picker de apps no cierra el panel", appCloses == 0, appCloses)
panel.close = hostCloseApps
if reopenApps ~= nil then reopenApps.props.onClick() end
screen.onKey("ArrowDown", true)
screen.onKey("Enter", true)
check("Enter elige la app resaltada", (function()
	local node = nodeByKey("st:field-input:scratchpad[].spawn_when_empty")
	return node ~= nil and node.props.value == "firefox"
end)(), nodeByKey("st:field-input:scratchpad[].spawn_when_empty") and nodeByKey("st:field-input:scratchpad[].spawn_when_empty").props.value)

-- ── 17. P8f: labels descriptivos (H-01) y pickers paginados (H-04) ─────────

screen.open({}, "float")
fire(keys.nav, { page = "structure", root = "window_rule" })
fire(keys.structures, payload("window_rule", "array", windowFields, windowValue))
local appLabel = nodeByKey("st:field-label:window_rule[].match.app_id")
local appPath = nodeByKey("st:field-path:window_rule[].match.app_id")
check("H-01 match.app_id tiene label descriptivo, no el path", appLabel ~= nil
	and appLabel.props.text ~= "window_rule[].match.app_id" and appLabel.props.text ~= ""
	and string.find(tostring(appLabel.props.text), "match.app_id", 1, true) == nil, appLabel and appLabel.props.text)
check("H-01 el path queda como micro texto", appPath ~= nil and appPath.props.text == "match.app_id", appPath and appPath.props.text)
local sizeLabel = nodeByKey("st:field-label:window_rule[].default_floating_size")
check("H-01 default_floating_size se humaniza si el diccionario no trae EN", sizeLabel ~= nil
	and sizeLabel.props.text ~= "window_rule[].default_floating_size"
	and sizeLabel.props.text == "Default floating size", sizeLabel and sizeLabel.props.text)
check("H-01 labels es/en cubren ambos campos", labels.label("window_rule[].match.app_id", "es") == "ID de aplicación"
	and labels.label("window_rule[].match.app_id", "en") == "App ID"
	and labels.label("window_rule[].default_floating_size", "es") == "Tamaño flotante por defecto")

-- Picker de match paginado con 40 coincidencias en dos grupos.
local openMatchLong = nodeByKey("st:pick:window_rule[].match.app_id")
if openMatchLong ~= nil then openMatchLong.props.onClick() end
local longMatches = {}
for i = 1, 40 do
	longMatches[i] = {
		id = "config:app_id:app" .. tostring(i), value = "app" .. tostring(i), field = "app_id",
		source = if i % 2 == 0 then "live" else "config", detail = "d" .. tostring(i),
	}
end
fire(keys.matchPicker, { status = "ready", entries = longMatches, error = nil })
check("H-04 match paginado muestra paginador", nodeByKey("st:pick:pager") ~= nil and nodeByKey("st:pick:page:label") ~= nil)
check("H-04 match paginado no dibuja las 40 juntas", #rowsWithPrefix("st:pick-row:") > 0
	and #rowsWithPrefix("st:pick-row:") < 40, #rowsWithPrefix("st:pick-row:"))
local seenMatch = {}
local visitedMatch = 0
local matchFits = true
local matchFitDetail = ""
local matchGuard = 0
while true do
	matchGuard += 1
	if matchGuard > 30 then break end
	for _, row in ipairs(rowsWithPrefix("st:pick-row:")) do
		local key = tostring(row.props.key)
		if not seenMatch[key] then seenMatch[key] = true; visitedMatch += 1 end
	end
	local listNode = nodeByKey("st:pick:list")
	if listNode ~= nil then
		local used = 0
		local children = listNode.children or {}
		for index, child in ipairs(children) do
			used += tonumber(child.props and child.props.height) or 0
			if index > 1 then used += tonumber(tokens.space.xxs) end
		end
		if used > listNode.props.height then
			matchFits = false
			matchFitDetail = tostring(used) .. ">" .. tostring(listNode.props.height)
		end
	end
	local nextMatch = nodeByKey("st:pick:page:next")
	if nextMatch == nil or nextMatch.props.enabled ~= true then break end
	nextMatch.props.onClick()
end
-- Las 40 coincidencias del fixture + la entrada del borrador (`draft:...`).
check("H-04 match paginado: las 40 filas son alcanzables", visitedMatch == 41, visitedMatch)
check("H-04 match paginado: alto por pagina entra en el contenedor", matchFits, matchFitDetail)
local closeMatch = nodeByKey("st:pick:close")
if closeMatch ~= nil then closeMatch.props.onClick() end

-- Picker de apps paginado con 40 `.desktop`.
local scratchRoot2 = umbStructures.rootById(roots, "scratchpad")
local scratchFields2 = umbStructures.fields(schema, scratchRoot2)
fire(keys.nav, { page = "structure", root = "scratchpad" })
fire(keys.structures, payload("scratchpad", "array", scratchFields2, scratchValue))
local openAppsLong = nodeByKey("st:pick:scratchpad[].spawn_when_empty")
if openAppsLong ~= nil then openAppsLong.props.onClick() end
local longApps = {}
for i = 1, 40 do
	longApps[i] = { id = "app" .. tostring(i) .. ".desktop", name = "App " .. tostring(i), command = "app" .. tostring(i) }
end
fire(keys.appPicker, { status = "ready", entries = longApps, error = nil })
check("H-04 apps paginado muestra paginador", nodeByKey("st:apps:pager") ~= nil and nodeByKey("st:apps:page:label") ~= nil)
check("H-04 apps paginado no dibuja las 40 juntas", #rowsWithPrefix("st:app-row:") > 0
	and #rowsWithPrefix("st:app-row:") < 40, #rowsWithPrefix("st:app-row:"))
local seenAppPick = {}
local visitedAppPick = 0
local appsFits = true
local appsGuard = 0
while true do
	appsGuard += 1
	if appsGuard > 30 then break end
	for _, row in ipairs(rowsWithPrefix("st:app-row:")) do
		local key = tostring(row.props.key)
		if not seenAppPick[key] then seenAppPick[key] = true; visitedAppPick += 1 end
	end
	local listNode = nodeByKey("st:apps:list")
	if listNode ~= nil then
		local used = 0
		local children = listNode.children or {}
		for index, child in ipairs(children) do
			used += tonumber(child.props and child.props.height) or 0
			if index > 1 then used += tonumber(tokens.space.xxs) end
		end
		if used > listNode.props.height then appsFits = false end
	end
	local nextApps = nodeByKey("st:apps:page:next")
	if nextApps == nil or nextApps.props.enabled ~= true then break end
	nextApps.props.onClick()
end
check("H-04 apps paginado: las 40 filas son alcanzables", visitedAppPick == 40, visitedAppPick)
check("H-04 apps paginado: alto por pagina entra en el contenedor", appsFits)

screen.close()
local rendersBefore = renders.n
fire(keys.structures, payload("window_rule", "array", windowFields, windowValue))
check("cerrado, el watcher de estructuras no repinta", renders.n == rendersBefore, renders.n - rendersBefore)

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
