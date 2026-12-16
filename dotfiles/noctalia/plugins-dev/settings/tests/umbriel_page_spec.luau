--!nocheck
-- Spec de la pagina de Umbriel (B2), sin sesion grafica.
-- Cubre el indice puro (agrupacion, busqueda, filtros, defaults, plantillas),
-- los controles por tipo y el render completo: sidebar, badge de origen,
-- reset, set, estados (loading/error/vacio) y la compuerta de panel cerrado.
--
-- El fixture usa dominios inventados (`alpha`, `beta`, `delta`, `gamma[]`):
-- si algo estuviera hardcodeado en la pagina, no apareceria.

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
	for _, child in ipairs(node.children or {}) do
		walk(child, visit)
	end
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

local function rows()
	return nodesWhere(function(node)
		local key = node.props and node.props.key
		return type(key) == "string" and string.sub(key, 1, 8) == "umb:row:"
	end)
end

-- ── fixture: snapshot + schema, con rangos declarados en el schema ──────────

local fixture = {
	revision = "fixture-1",
	count = 8,
	values = {
		["alpha.accent"] = { value = "#aabbcc", type = "color", default = "#000000", source = "config.toml" },
		["alpha.class"] = { value = "floating", type = "string", default = "floating", source = "default" },
		["alpha.mode"] = { value = "auto", type = "enum", source = "default" },
		["beta.blur.enabled"] = { value = true, type = "bool", default = true, source = "default" },
		["beta.blur.opacity"] = { value = 0.5, type = "float", default = 0.5, source = "noctalia.toml" },
		["beta.blur.radius"] = { value = 3, type = "int", default = 2, source = "config.toml" },
		["delta.legacy"] = { value = 7, type = "int", source = "config.toml", orphan = true },
		["gamma[]"] = { value = nil, type = "bool", source = "default" },
	},
}

local schemaDoc = {
	version = "1",
	revision = "fixture-1",
	options = {
		{ path = "beta.blur.opacity", type = "float", min = 0, max = 1, default = 0.5 },
		{ path = "beta.blur.radius", type = "int", min = 0, max = 10, default = 2 },
	},
}

local index = umbSchema.build(fixture, schemaDoc)

-- ── 1. indice puro ──────────────────────────────────────────────────────────

check("el indice cuenta todos los escalares", index.total == 8, index.total)
check("el indice agrupa en 4 dominios", #index.order == 4, #index.order)
check("los dominios salen ordenados", index.order[1] == "alpha" and index.order[2] == "beta" and index.order[3] == "delta" and index.order[4] == "gamma[]", table.concat(index.order, ","))
check("el count por dominio", index.domains["beta"].count == 3, index.domains["beta"].count)
check("las filas de un dominio salen ordenadas por clave", index.domains["alpha"].rows[1].key == "alpha.accent", index.domains["alpha"].rows[1].key)
check("el tipo viaja del snapshot", index.domains["alpha"].rows[3].type == "enum")
check("el rango sale del schema", index.domains["beta"].rows[2].min == 0 and index.domains["beta"].rows[2].max == 1)
check("sin rango en el schema, la fila no trae min", index.domains["beta"].rows[1].min == nil)
check("el default se conserva", index.domains["alpha"].rows[1].default == "#000000")
check("una clave sin default queda en nil", index.domains["alpha"].rows[3].default == nil)
check("domainOf corta en el primer punto", umbSchema.domainOf("alpha.beta.gamma") == "alpha")
check("domainLabelKey quita el sufijo []", umbSchema.domainLabelKey("window_rule[]") == "umbriel.domain.window_rule", umbSchema.domainLabelKey("window_rule[]"))
check("una clave con [ es plantilla", umbSchema.isTemplate("gamma[]") == true)
check("una clave normal no es plantilla", umbSchema.isTemplate("alpha.class") == false)
check("isModified mira el source", umbSchema.isModified(index.domains["alpha"].rows[1]) == true and umbSchema.isModified(index.domains["alpha"].rows[2]) == false)
check("clampMode cae en all", umbSchema.clampMode("nope") == "all" and umbSchema.clampMode("orphan") == "orphan")

-- formato de valores
check("format(bool) usa true/false", umbSchema.format(true) == "true" and umbSchema.format(false) == "false")
check("format(nil) usa el guion", umbSchema.format(nil) == "—", umbSchema.format(nil))
check("format(int)", umbSchema.format(42) == "42", umbSchema.format(42))
check("format(float) recorta ceros", umbSchema.format(0.5) == "0.5", umbSchema.format(0.5))
check("format(string) respeta el texto", umbSchema.format("floating") == "floating")
check("format(string vacio)", umbSchema.format("") == "")

-- keyset y defaults: el service valida contra esto
local keyset = umbSchema.keySet(fixture)
local defaults = umbSchema.defaults(fixture)
local claves = 0
for _ in pairs(keyset) do claves += 1 end
check("keySet tiene todas las claves", claves == 8, claves)
check("keySet conoce la plantilla", keyset["gamma[]"] == true)
check("defaults omite las claves sin default", defaults["alpha.mode"] == nil and defaults["alpha.accent"] == "#000000")

-- busqueda y filtros
local porNombre = umbSchema.view(index, "BLUR", "all")
check("la busqueda es case-insensitive", porNombre.total == 3, porNombre.total)
check("la busqueda filtra dominios", #porNombre.order == 1 and porNombre.order[1] == "beta", #porNombre.order)
local modificados = umbSchema.view(index, nil, "modified")
check("el filtro modified cuenta 4", modificados.total == 4, modificados.total)
check("modified deja afuera la plantilla", modificados.domains["gamma[]"] == nil)
local huerfanos = umbSchema.view(index, nil, "orphan")
check("el filtro orphan cuenta 1", huerfanos.total == 1, huerfanos.total)
check("orphan trae la clave huerfana", huerfanos.domains["delta"].rows[1].key == "delta.legacy")
local vacio = umbSchema.view(index, "zzzz", "all")
check("sin coincidencias el indice queda vacio", vacio.total == 0 and #vacio.order == 0)
local sinSnapshot = umbSchema.build(nil, nil)
check("sin snapshot el indice no rompe", sinSnapshot.total == 0 and #sinSnapshot.order == 0)

-- ── 2. controles ────────────────────────────────────────────────────────────

local llamadas = {}
local C = {
	tokens = tokens,
	theme = theme,
	tr = function(k) return k end,
	format = umbSchema.format,
	onSet = function(row, value) table.insert(llamadas, { key = row.key, value = value }) end,
	onInvalid = function(row) table.insert(llamadas, { key = row.key, invalid = true }) end,
}

local opacidad = index.domains["beta"].rows[2]
local radio = index.domains["beta"].rows[3]
local enabled = index.domains["beta"].rows[1]
check("un rango genera slider", umbControls.hasRange(opacidad) == true)
check("un bool no tiene rango", umbControls.hasRange(enabled) == false)
check("el paso de un int es 1", umbControls.step(radio) == 1, umbControls.step(radio))
check("el paso de un float es 1/100 del rango", umbControls.step(opacidad) == 0.01, umbControls.step(opacidad))

local toggle = umbControls.build(C, enabled)
check("bool -> toggle", toggle.__name == "toggle", toggle.__name)
check("el toggle arranca en el valor efectivo", toggle.props.checked == true)
toggle.props.onChange("false")
check("el toggle escribe al cambiar", #llamadas == 1 and llamadas[1].value == false, llamadas[1] and tostring(llamadas[1].value))

local sliderRow = umbControls.build(C, opacidad)
check("float con rango -> slider", sliderRow.children[1].__name == "slider", sliderRow.children[1].__name)
check("el slider toma min/max del schema", sliderRow.children[1].props.min == 0 and sliderRow.children[1].props.max == 1)
sliderRow.children[1].props.onChange("0.75")
check("mientras se arrastra no escribe", #llamadas == 1, #llamadas)
sliderRow.children[1].props.onDragEnd()
check("al soltar escribe el valor arrastrado", #llamadas == 2 and llamadas[2].value == 0.75, llamadas[2] and tostring(llamadas[2].value))

local colorRow = umbControls.build(C, index.domains["alpha"].rows[1])
check("color -> colorPicker (P8b)", colorRow.__name == "colorPicker", colorRow.__name)
check("el colorPicker siembra el valor efectivo", colorRow.props.value == "#AABBCC", colorRow.props.value)
colorRow.props.onChangeEnd("#112233")
check("soltar el colorPicker escribe el texto", #llamadas == 3 and llamadas[3].value == "#112233", llamadas[3] and tostring(llamadas[3].value))

local htmlRow = umbControls.build(C, index.domains["alpha"].rows[2])
htmlRow.props.onSubmit("tiling")
check("string -> input escribe texto", llamadas[4].value == "tiling")

local modeRow = umbControls.build(C, index.domains["alpha"].rows[3])
check("enum -> input (sin lista de valores en el schema)", modeRow.__name == "input")

local plantilla = umbControls.build(C, index.domains["gamma[]"].rows[1])
check("la plantilla no dibuja control editable", plantilla.__name == "row" and #plantilla.children == 1, plantilla.__name)

local antes = #llamadas
local radioInput = umbControls.build(C, { key = "x.int", type = "int", value = 5, source = "default" })
radioInput.props.onSubmit("no-es-numero")
check("un numero invalido avisa en vez de escribir", llamadas[#llamadas].invalid == true, #llamadas - antes)

-- ── 3. render de la pagina ──────────────────────────────────────────────────

local ready = {
	status = "ready",
	total = index.total,
	revision = index.revision,
	order = index.order,
	domains = index.domains,
	updatedAt = 0,
}

values[keys.snapshot] = { backend = { available = true, version = "0.1.0" }, updatedAt = 0 }
values[keys.umbriel] = ready
screen.open({}, "float")

local card = nodesWhere(function(node) return node.props and node.props.key == "card:umbriel" end)[1]
check("la home tiene la tarjeta de Umbriel", card ~= nil)
if card ~= nil then card.props.onClick() end

check("la pagina de Umbriel se dibuja", captured.tree ~= nil)
check("la raiz conserva el tamaño del panel", captured.tree.props.width == 1076 and captured.tree.props.height == 676)
check("la cabecera muestra el titulo", hasText("umbriel.title"))
check("la cabecera muestra el contador", hasText("umbriel.count"))
check("la cabecera tiene busqueda", nodeByKey("umb:search") ~= nil)
check("la cabecera tiene los tres filtros", nodeByKey("umb:filter:all") ~= nil and nodeByKey("umb:filter:modified") ~= nil and nodeByKey("umb:filter:orphan") ~= nil)
check("la cabecera tiene volver", nodesWhere(function(node) return node.props and node.props.glyph == "arrow-left" end)[1] ~= nil)
check("la sidebar lista los 4 dominios del fixture", #nodesWhere(function(node)
	local key = node.props and node.props.key
	return type(key) == "string" and string.sub(key, 1, 11) == "umb:domain:"
end) == 4)
check("el label del dominio cae al id sin traduccion", hasText("alpha"))
check("el dominio activo es el primero del indice", #rows() == 3, #rows())
check("la fila muestra la clave", hasText("alpha.accent"))
check("la fila muestra el badge del archivo de origen", hasText("config.toml"))
check("la fila con default tiene reset", nodeByKey("umb:reset:alpha.accent") ~= nil)
check("la fila sin default no tiene reset", nodeByKey("umb:reset:alpha.mode") == nil)

-- dominio beta: control interactivo y badge del archivo
local beta = nodeByKey("umb:domain:beta")
check("el dominio beta esta en la sidebar", beta ~= nil)
if beta ~= nil then beta.props.onClick() end
check("cambiar de dominio pinta sus filas", hasText("beta.blur.radius"))
check("el badge muestra el archivo que aporta el valor", hasText("noctalia.toml"))
local renderToggle = byName("toggle")[1]
check("la fila bool dibuja un toggle", renderToggle ~= nil)
if renderToggle ~= nil then
	local antesSet = #sent
	renderToggle.props.onChange("false")
	local pedido = sent[#sent]
	check("el toggle publica un set", #sent == antesSet + 1 and pedido.value.action == "set", pedido and pedido.value.action)
	check("el set lleva la clave de la fila", pedido.value.key == "beta.blur.enabled", pedido.value.key)
	check("el set lleva el valor booleano", pedido.value.value == false, tostring(pedido.value.value))
end
local renderSlider = byName("slider")[1]
check("la fila float con rango dibuja slider", renderSlider ~= nil)
if renderSlider ~= nil then
	renderSlider.props.onChange("0.2")
	local antesSet = #sent
	renderSlider.props.onDragEnd()
	local pedido = sent[#sent]
	check("el slider publica al soltar", #sent == antesSet + 1 and pedido.value.action == "set")
	check("el slider manda el numero", pedido.value.value == 0.2, tostring(pedido.value.value))
end
local reset = nodeByKey("umb:reset:beta.blur.radius")
check("la fila con default tiene reset", reset ~= nil)
if reset ~= nil then
	local antesReset = #sent
	reset.props.onClick()
	local pedido = sent[#sent]
	check("el reset publica un reset", #sent == antesReset + 1 and pedido.value.action == "reset", pedido and pedido.value.action)
	check("el reset manda la clave y no el valor", pedido.value.key == "beta.blur.radius" and pedido.value.value == nil)
end

-- búsqueda
local search = nodeByKey("umb:search")
check("el input de busqueda existe", search ~= nil)
if search ~= nil then
	search.props.onSubmit("legacy")
	check("la busqueda deja solo las filas que coinciden", #rows() == 1, #rows())
	check("la busqueda trae la clave huerfana", hasText("delta.legacy"))
	check("la busqueda achica la sidebar", #nodesWhere(function(node)
		local key = node.props and node.props.key
		return type(key) == "string" and string.sub(key, 1, 11) == "umb:domain:"
	end) == 1)
	local again = nodeByKey("umb:search")
	again.props.onChange("")
	check("limpiar la busqueda vuelve al primer dominio", #rows() == 3, #rows())
end

-- filtros
local orphanChip = nodeByKey("umb:filter:orphan")
if orphanChip ~= nil then
	orphanChip.props.onClick()
	check("el filtro huerfanos deja solo el huerfano", #rows() == 1 and hasText("delta.legacy"), #rows())
	check("el huerfano lleva su badge", hasText("umbriel.badge.orphan"))
end
local modifiedChip = nodeByKey("umb:filter:modified")
if modifiedChip ~= nil then
	modifiedChip.props.onClick()
	check("modified esconde el dominio sin cambios", nodeByKey("umb:domain:gamma[]") == nil)
	check("modified deja la fila modificada del dominio activo", #rows() == 1, #rows())
end
local allChip = nodeByKey("umb:filter:all")
if allChip ~= nil then
	allChip.props.onClick()
	check("volver a todos recupera la plantilla en la sidebar", nodeByKey("umb:domain:gamma[]") ~= nil)
end

-- plantilla de array: se muestra, no se escribe
local plantillaDomain = nodeByKey("umb:domain:gamma[]")
if plantillaDomain ~= nil then
	plantillaDomain.props.onClick()
	check("la plantilla tiene su propia fila", #rows() == 1, #rows())
	check("la plantilla lleva badge", hasText("umbriel.badge.template"))
	check("la plantilla no dibuja toggle ni slider", #byName("toggle") == 0 and #byName("slider") == 0)
end

-- error de escritura del backend: la lista sigue y aparece el mensaje
local conError = {
	status = "ready", total = index.total, revision = index.revision,
	order = index.order, domains = index.domains,
	error = { key = "alpha.class", message = "boom" },
}
fire(keys.umbriel, conError)
check("el error del backend se muestra en la lista", hasText("boom"))

-- estados
fire(keys.umbriel, { status = "loading" })
check("cargando se dibuja", hasText("umbriel.loading.title"))
fire(keys.umbriel, { status = "error", message = "boom2" })
check("el error de carga se dibuja", hasText("boom2") and hasText("umbriel.error.title"))
local retry = nodeByKey("umb:retry")
check("el error ofrece reintentar", retry ~= nil)
if retry ~= nil then
	local antesRetry = #sent
	retry.props.onClick()
	check("reintentar pide el schema de nuevo", #sent == antesRetry + 1 and sent[#sent].value.action == "schema")
end

-- vacio
fire(keys.umbriel, ready)
local searchAgain = nodeByKey("umb:search")
if searchAgain ~= nil then
	searchAgain.props.onSubmit("zzzz")
	check("sin coincidencias se dibuja el vacio", hasText("umbriel.empty.title"))
	searchAgain = nodeByKey("umb:search")
	if searchAgain ~= nil then searchAgain.props.onChange("") end
end

-- volver a la home
local back = nodesWhere(function(node) return node.props and node.props.glyph == "arrow-left" end)[1]
check("la pagina tiene volver", back ~= nil)
if back ~= nil then
	back.props.onClick()
	check("volver repinta la home", hasText("home.card.kitty.title"))
end

-- navegación por IPC (mismo camino que usa `noctalia msg ... open umbriel`)
screen.open({}, "float")
fire(keys.nav, { page = "umbriel", query = "legacy" })
check("nav abre la pagina de Umbriel", hasText("umbriel.title"))
check("nav aplica la busqueda", #rows() == 1 and hasText("delta.legacy"), #rows())
fire(keys.nav, { page = "umbriel", query = "", filter = "orphan" })
check("nav aplica el filtro", #rows() == 1 and hasText("umbriel.badge.orphan"))
fire(keys.nav, { page = "home" })
check("nav a home vuelve a las tarjetas", hasText("home.card.kitty.title"))

-- compuerta de panel cerrado
screen.close()
local cerrados = renders.n
fire(keys.umbriel, ready)
check("cerrado, el watcher de Umbriel no repinta", renders.n == cerrados, renders.n - cerrados)

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
