--!nocheck
-- Spec de la pagina de Umbriel (P8b) con el snapshot/schema REAL de fixture:
-- labels descriptivos, agrupacion por subgrupo, breadcrumb, controles por
-- tipo, busqueda por etiqueta (es/en) y picker de acciones.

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

local function rows()
	return nodesWhere(function(node)
		local key = node.props and node.props.key
		return type(key) == "string" and string.sub(key, 1, 8) == "umb:row:"
	end)
end

local index = umbSchema.build(umbFixture.snapshot, umbFixture.schema)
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

local card = nodeByKey("card:umbriel")
check("la home tiene la tarjeta de Umbriel", card ~= nil)
if card ~= nil then card.props.onClick() end

-- Dominio animation (primero ordenado): labels en ingles + grupos.
check("la pagina se dibuja con el fixture real", captured.tree ~= nil)
check("el dominio activo es animation", #rows() == 7, #rows())
check("el breadcrumb muestra el dominio", nodeByKey("umb:crumb") ~= nil and string.find(nodeByKey("umb:crumb").props.text, "animation", 1, true) ~= nil, nodeByKey("umb:crumb") and nodeByKey("umb:crumb").props.text)
check("el breadcrumb muestra el subgrupo unico", string.find(nodeByKey("umb:crumb").props.text, "Border", 1, true) ~= nil, nodeByKey("umb:crumb") and nodeByKey("umb:crumb").props.text)
check("hay encabezado de grupo Border", nodeByKey("umb:group:animation.border") ~= nil)
check("hay encabezado de grupo Dialogs", nodeByKey("umb:group:animation.dialogs") ~= nil)
check("hay encabezado de grupo Windows in", nodeByKey("umb:group:animation.windows_in") ~= nil)
check("el grupo muestra su label legible", hasText("Windows in"))

-- La fila muestra el nombre descriptivo como principal y la clave como detalle.
local curveRowNode = nodeByKey("umb:row:animation.border.curve")
check("la fila de curve existe", curveRowNode ~= nil)
if curveRowNode ~= nil then
	local column = curveRowNode.children[1]
	local main = column.children[1]
	local detail = column.children[2]
	check("la etiqueta principal es descriptiva", main.props.text == "Curve", main.props.text)
	check("la clave cruda es el detalle secundario", detail.props.text == "animation.border.curve", detail.props.text)
	check("la etiqueta principal no tiene puntos", string.find(main.props.text, ".", 1, true) == nil)
	check("el tooltip trae la clave y la pista", type(curveRowNode.props.tooltip) == "string" and string.find(curveRowNode.props.tooltip, "animation.border.curve", 1, true) ~= nil)
	check("el tooltip de curve explica la curva", string.find(curveRowNode.props.tooltip, "curve", 1, true) ~= nil or string.find(curveRowNode.props.tooltip, "Curva", 1, true) ~= nil)
end
local styleRowNode = nodeByKey("umb:row:animation.windows_in.style")
check("style muestra Style", styleRowNode ~= nil and styleRowNode.children[1].children[1].props.text == "Style", styleRowNode and styleRowNode.children[1].children[1].props.text)

-- Controles por tipo en la pagina.
check("la fila curve dibuja select", nodeByKey("umb:select:animation.border.curve") ~= nil)
check("la fila effect dibuja select", nodeByKey("umb:select:animation.border.effect") ~= nil)
check("la fila enum dibuja select", nodeByKey("umb:select:animation.windows_in.style") ~= nil)
check("la fila bool dibuja toggle", nodeByKey("umb:toggle:animation.border.enabled") ~= nil)
local sliders = byName("slider")
check("las filas con rango dibujan slider", #sliders == 3, #sliders)

-- curve select publica set
local curveSelect = nodeByKey("umb:select:animation.border.curve")
if curveSelect ~= nil then
	local before = #sent
	curveSelect.props.onChange(3, "easeoutsine")
	local pedido = sent[#sent]
	check("curve select publica set", #sent == before + 1 and pedido.value.action == "set")
	check("curve select manda la curva", pedido.value.key == "animation.border.curve" and pedido.value.value == "easeoutsine", tostring(pedido.value.value))
end

-- Dominio colors: colorPicker y labels.
local colorsDomain = nodeByKey("umb:domain:colors")
check("el dominio colors esta en la sidebar", colorsDomain ~= nil)
if colorsDomain ~= nil then colorsDomain.props.onClick() end
check("colors pinta sus 3 filas", #rows() == 3, #rows())
check("colors tiene tres colorPicker", #byName("colorPicker") == 3, #byName("colorPicker"))
check("los colorPicker tienen alpha", byName("colorPicker")[1].props.alpha == true)
check("color muestra Primary accent", hasText("Primary accent"))
local colorRowNode = nodeByKey("umb:row:colors.background")
check("color mantiene la clave como detalle", colorRowNode ~= nil and colorRowNode.children[1].children[2].props.text == "colors.background")
local pickerNode = byName("colorPicker")[1]
local beforeColor = #sent
pickerNode.props.onChangeEnd("#11223344")
local colorPedido = sent[#sent]
check("colorPicker publica set al soltar", #sent == beforeColor + 1 and colorPedido.value.action == "set")
check("colorPicker manda el color normalizado", colorPedido.value.value == "#11223344", tostring(colorPedido.value.value))

-- Busqueda por etiqueta (en y es) ademas de la clave.
local search = nodeByKey("umb:search")
if search ~= nil then
	search.props.onSubmit("primary accent")
	check("buscar por etiqueta en deja solo el color", #rows() == 1 and hasText("Primary accent"), #rows())
	-- P8g: si el dominio activo queda sin filas pero la vista tiene resultados,
	-- se muestra "sin resultados" en vez de una tabla vacia.
	local otherDomain = nodeByKey("umb:domain:animation")
	if otherDomain ~= nil then
		otherDomain.props.onClick()
		check("busqueda sin filas en el dominio muestra sin resultados", nodeByKey("umb:no-results") ~= nil and hasText("umbriel.noResults"))
		local backColors = nodeByKey("umb:domain:colors")
		if backColors ~= nil then backColors.props.onClick() end
	end
	local again = nodeByKey("umb:search")
	again.props.onSubmit("acento primario")
	check("buscar por etiqueta es deja solo el color", #rows() == 1 and hasText("Primary accent"), #rows())
	again = nodeByKey("umb:search")
	again.props.onSubmit("border")
	check("buscar por subgrupo trae las filas de borde", #rows() >= 3, #rows())
	again = nodeByKey("umb:search")
	again.props.onChange("")
	check("limpiar la busqueda vuelve al primer dominio", #rows() == 7, #rows())
end

-- Picker de acciones (format action) en hot_corners.
local actionsPayload = {
	status = "ready",
	actions = {
		{ name = "window-close", group = "Windows", args = "", desc = "Close the focused window" },
		{ name = "window-fullscreen", group = "Windows", args = "", desc = "Toggle fullscreen" },
		{ name = "spawn", group = "Apps", args = "<cmd...>", desc = "Run a command" },
	},
}
values[keys.actionPicker] = actionsPayload
fire(keys.actionPicker, actionsPayload)
local hotDomain = nodeByKey("umb:domain:hot_corners")
check("el dominio hot_corners esta en la sidebar", hotDomain ~= nil)
if hotDomain ~= nil then hotDomain.props.onClick() end
check("la fila de accion existe con boton Elegir", nodeByKey("umb:action:hot_corners.bottom_left.action") ~= nil and hasText("Elegir…"))
local actionButton = nodeByKey("umb:action:hot_corners.bottom_left.action")
if actionButton ~= nil then actionButton.props.onClick() end
check("el picker de acciones se abre", nodeByKey("umb:pick") ~= nil)
check("el picker lista las acciones", nodeByKey("umb:pick:row:window-close") ~= nil and nodeByKey("umb:pick:row:spawn") ~= nil)
local pickInput = nodeByKey("umb:pick:input")
if pickInput ~= nil then pickInput.props.onChange("fullscreen") end
check("el picker filtra por busqueda", nodeByKey("umb:pick:row:window-fullscreen") ~= nil and nodeByKey("umb:pick:row:window-close") == nil)
local pickRow = nodeByKey("umb:pick:row:window-fullscreen")
if pickRow ~= nil then pickRow.props.onClick() end
local afterPick = sent[#sent]
check("elegir accion publica set", afterPick.value.action == "set" and afterPick.value.key == "hot_corners.bottom_left.action", tostring(afterPick.value.action))
check("elegir accion manda su nombre", afterPick.value.value == "window-fullscreen", tostring(afterPick.value.value))
check("elegir cierra el picker", nodeByKey("umb:pick") == nil)

-- Picker: volver a abrir, modo manual y escribir a mano.
actionButton = nodeByKey("umb:action:hot_corners.bottom_left.action")
if actionButton ~= nil then actionButton.props.onClick() end
local manualToggle = nodeByKey("umb:pick:manual-toggle")
if manualToggle ~= nil then manualToggle.props.onClick() end
local manualInput = nodeByKey("umb:pick:manual")
check("modo manual muestra el input de texto", manualInput ~= nil)
if manualInput ~= nil then
	manualInput.props.onSubmit("custom-action --flag")
	local manualPedido = sent[#sent]
	check("modo manual publica el texto tal cual", manualPedido.value.action == "set" and manualPedido.value.value == "custom-action --flag", tostring(manualPedido.value.value))
end
check("modo manual cierra el picker", nodeByKey("umb:pick") == nil)

-- Volver a la home sigue andando.
local back = nodeByKey("umb:back")
if back ~= nil then back.props.onClick() end
check("volver repinta la home", hasText("home.card.kitty.title"))

-- ── P8f: picker de acciones de Umbriel paginado (H-04, 194 acciones) ───────

local MANY_UMB = {}
for i = 1, 194 do
	MANY_UMB[i] = { name = string.format("uact%03d", i), group = "General", args = "", desc = "U " .. tostring(i) }
end
fire(keys.actionPicker, { status = "ready", actions = MANY_UMB, updatedAt = 0 })
local umbCardMany = nodeByKey("card:umbriel")
if umbCardMany ~= nil then umbCardMany.props.onClick() end
local hotMany = nodeByKey("umb:domain:hot_corners")
if hotMany ~= nil then hotMany.props.onClick() end
local actionMany = nodeByKey("umb:action:hot_corners.bottom_left.action")
if actionMany ~= nil then actionMany.props.onClick() end
check("H-04 umbriel: picker paginado visible", nodeByKey("umb:pick:pager") ~= nil and nodeByKey("umb:pick:page") ~= nil)
check("H-04 umbriel: la primera pagina no dibuja las 194", (function()
	local count = 0
	for _, node in ipairs(nodesWhere(function(n)
		local key = n.props and n.props.key
		return type(key) == "string" and string.sub(key, 1, 13) == "umb:pick:row:"
	end)) do count += 1 end
	return count > 0 and count < 194
end)())
local seenUmb = {}
local visitedUmb = 0
local umbFits = true
local umbGuard = 0
while true do
	umbGuard += 1
	if umbGuard > 40 then break end
	for _, node in ipairs(nodesWhere(function(n)
		local key = n.props and n.props.key
		return type(key) == "string" and string.sub(key, 1, 13) == "umb:pick:row:"
	end)) do
		local key = tostring(node.props.key)
		if not seenUmb[key] then seenUmb[key] = true; visitedUmb += 1 end
	end
	local listNode = nodeByKey("umb:pick:list")
	if listNode ~= nil then
		local used = 0
		local children = listNode.children or {}
		for index, child in ipairs(children) do
			used += tonumber(child.props and child.props.height) or 0
			if index > 1 then used += tonumber(tokens.space.xxs) end
		end
		if used > listNode.props.height then umbFits = false end
	end
	local nextUmb = nodeByKey("umb:pick:next")
	if nextUmb == nil or nextUmb.props.enabled ~= true then break end
	nextUmb.props.onClick()
end
check("H-04 umbriel: las 194 acciones son alcanzables", visitedUmb == 194, visitedUmb)
check("H-04 umbriel: alto por pagina entra en el contenedor", umbFits)

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
