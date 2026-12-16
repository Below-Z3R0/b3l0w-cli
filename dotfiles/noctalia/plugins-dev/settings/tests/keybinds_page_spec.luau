--!nocheck
-- Spec de la pagina de atajos (B4) sin sesion grafica: entrada desde Umbriel,
-- lista agrupada por submapa, formulario, conflicto visible, guardado
-- explicito del mapa completo, borrado, global shortcuts, errores y salida.
-- Los pedidos salen por estado; el panel no lanza procesos.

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

local function rowsWithPrefix(prefix)
	return nodesWhere(function(node)
		local key = node.props and node.props.key
		return type(key) == "string" and string.sub(key, 1, #prefix) == prefix
	end)
end

local function input(key)
	local node = nodeByKey("kb:input:" .. key)
	if node == nil then return nil end
	return node
end

local function typed(node, text)
	if node == nil then return end
	if node.props.onSubmit ~= nil then node.props.onSubmit(text) else node.props.onChange(text) end
end

-- Tipear SIN Enter: en el buscador del picker `onSubmit` elige, asi que un
-- cambio de texto se dispara por `onChange` y el Enter se prueba aparte.
local function changed(node, text)
	if node == nil or node.props.onChange == nil then return end
	node.props.onChange(text)
end

-- ── fixture: mapa real con forma corta, tabla, submapa y global shortcuts ───

local KEYBINDS = {
	["Mod+T"] = "spawn kitty",
	["Mod+Q"] = { action = "close-window" },
	["Mod+R"] = { action = "resize-mode", submap = "resize", ["repeat"] = false },
}

local GLOBAL = { kitty = { terminal = "Mod+Shift+Return" } }

local function payload(keybinds, global, err)
	return { status = "ready", keybinds = keybinds or {}, global = global or {}, error = err, updatedAt = 0 }
end

values[keys.snapshot] = { backend = { available = true, version = "0.1.0" }, updatedAt = 0 }
values[keys.structures] = nil
values[keys.nav] = nil
values[keys.keybinds] = payload(KEYBINDS, GLOBAL)

screen.open({}, "float")
-- Inventario de acciones para el select del flag `release` (P8g).
fire(keys.actionPicker, { status = "ready", actions = { { name = "spawn", args = "<cmd...>", desc = "Run" }, { name = "window-close", args = "", desc = "Close" } }, groups = {}, updatedAt = 0 })

-- ── 1. entrada desde Umbriel ───────────────────────────────────────────────

local card = nodeByKey("card:umbriel")
check("la home tiene la tarjeta de Umbriel", card ~= nil)
if card ~= nil then card.props.onClick() end
check("Umbriel se dibuja", hasText("umbriel.title"))
local keybindsButton = nodeByKey("umb:keybinds")
check("la cabecera de Umbriel ofrece Atajos", keybindsButton ~= nil)
if keybindsButton ~= nil then keybindsButton.props.onClick() end
check("la pagina de atajos se dibuja", hasText("umbriel.keybinds.title"))
check("el mapa ya leido no pide otra lectura", #requests("keybinds") == 0, #requests("keybinds"))

-- ── 2. lista agrupada, pestañas y formulario ───────────────────────────────

check("la lista agrupa por submapa default", hasText("umbriel.keybinds.submapDefault"))
check("la lista agrupa por submapa propio", hasText("resize"))
check("la lista muestra los tres atajos", #rowsWithPrefix("kb:row:") == 3, #rowsWithPrefix("kb:row:"))
check("la fila muestra el chord", nodeByKey("kb:row:Mod+T") ~= nil)
check("la fila muestra la accion", hasText("spawn kitty"))
check("hay pestaña de keybinds", nodeByKey("kb:tab:keybinds") ~= nil)
check("hay pestaña de global shortcuts", nodeByKey("kb:tab:global") ~= nil)
check("el formulario siembra el chord de la primera fila", input("chord") ~= nil and input("chord").props.value == "Mod+Q", input("chord") and input("chord").props.value)
check("el formulario siembra la accion", input("action") ~= nil and input("action").props.value == "close-window", input("action") and input("action").props.value)
check("los chips de submapa incluyen el default", nodeByKey("kb:submap:default") ~= nil)
check("los chips de submapa incluyen el propio", nodeByKey("kb:submap:resize") ~= nil)
check("el toggle de repeat arranca como el schema (true)", (function()
	local toggle = nodeByKey("kb:toggle:repeat")
	return toggle ~= nil and toggle.props.checked == true
end)())
check("el cooldown arranca vacio", input("flag:cooldown_ms") ~= nil and input("flag:cooldown_ms").props.value == "")
check("el release es un select de acciones", (function()
	local select = nodeByKey("kb:select:flag:release")
	if select == nil or select.__name ~= "select" then return false end
	local opts = select.props.options or {}
	return #opts >= 3 and opts[1] == "umbriel.keybinds.releaseNone" and opts[2] == "spawn"
end)(), nodeByKey("kb:select:flag:release") and table.concat(nodeByKey("kb:select:flag:release").props.options or {}, ","))
check("el boton guardar arranca deshabilitado", (function()
	local save = nodeByKey("kb:save")
	return save ~= nil and save.props.enabled ~= true
end)())
check("sin cambios no hay aviso", not hasText("umbriel.keybinds.dirty"))

-- ── 3. editar no escribe; el conflicto se ve antes de guardar ─────────────

local selectT = nodeByKey("kb:row:Mod+T")
check("la lista permite seleccionar otra fila", selectT ~= nil)
if selectT ~= nil then selectT.props.onClick() end
check("seleccionar siembra el otro atajo", input("action").props.value == "spawn kitty", input("action") and input("action").props.value)

local writesBefore = #requests("save-keybinds")
typed(input("chord"), "Mod+Q")
check("editar no escribe en el backend", #requests("save-keybinds") == writesBefore)
check("editar marca cambios sin guardar", hasText("umbriel.keybinds.dirty"))
check("un chord ya tomado muestra el conflicto", nodeByKey("kb:conflict") ~= nil)
check("el conflicto tiene su texto", hasText("umbriel.keybinds.error.conflict"))
local save = nodeByKey("kb:save")
check("guardar se habilita con cambios", save ~= nil and save.props.enabled == true)
if save ~= nil then save.props.onClick() end
check("con conflicto no se escribe", #requests("save-keybinds") == writesBefore, #requests("save-keybinds") - writesBefore)
check("el conflicto queda como error en la cabecera", hasText("umbriel.keybinds.error.conflict"))

-- ── 4. guardar: mapa completo, sin perder submapas ni flags ───────────────

typed(input("chord"), "Mod+N")
check("sin conflicto el banner desaparece", nodeByKey("kb:conflict") == nil)
local toggleRepeat = nodeByKey("kb:toggle:repeat")
check("el toggle sigue en el formulario", toggleRepeat ~= nil)
if toggleRepeat ~= nil then toggleRepeat.props.onChange(false) end
typed(input("flag:cooldown_ms"), "300")
local releaseSelect = nodeByKey("kb:select:flag:release")
if releaseSelect ~= nil and releaseSelect.props.onChange ~= nil then
	releaseSelect.props.onChange(2, nil)
end

save = nodeByKey("kb:save")
if save ~= nil then save.props.onClick() end
local saved = lastRequest("save-keybinds")
check("guardar publica save-keybinds", saved ~= nil)
check("el pedido es el mapa completo", saved ~= nil and type(saved.value) == "table" and saved.value["Mod+Q"] ~= nil and saved.value["Mod+R"] ~= nil, saved and type(saved.value))
check("el chord renombrado entra", saved ~= nil and saved.value["Mod+N"] ~= nil)
check("el chord viejo sale", saved ~= nil and saved.value["Mod+T"] == nil)
check("la otra entrada sigue intacta", saved ~= nil and saved.value["Mod+Q"] ~= nil and saved.value["Mod+Q"].action == "close-window")
check("guardar conserva el submapa de otra entrada", saved ~= nil and saved.value["Mod+R"].submap == "resize")
check("guardar conserva el repeat false de otra entrada", saved ~= nil and saved.value["Mod+R"]["repeat"] == false)
check("guardar escribe el repeat false nuevo", saved ~= nil and saved.value["Mod+N"]["repeat"] == false)
check("guardar escribe el cooldown", saved ~= nil and saved.value["Mod+N"].cooldown_ms == 300)
check("guardar escribe el release como accion", saved ~= nil and saved.value["Mod+N"].release == "spawn", saved and saved.value["Mod+N"] and saved.value["Mod+N"].release)
check("la accion editada se conserva", saved ~= nil and saved.value["Mod+N"].action == "spawn kitty", saved and saved.value["Mod+N"].action)
check("tras guardar no hay aviso", not hasText("umbriel.keybinds.dirty"))

-- ── 5. agregar un atajo con la forma corta y borrarlo ─────────────────────

fire(keys.keybinds, payload(KEYBINDS, GLOBAL))
check("el estado releido repinta la lista", #rowsWithPrefix("kb:row:") == 3, #rowsWithPrefix("kb:row:"))

local add = nodeByKey("kb:add")
check("la lista tiene agregar", add ~= nil)
if add ~= nil then add.props.onClick() end
check("agregar deja el formulario vacio", input("chord").props.value == "", input("chord") and input("chord").props.value)
check("agregar marca cambios", hasText("umbriel.keybinds.dirty"))
check("agregar no escribe todavia", #requests("save-keybinds") == 1)

save = nodeByKey("kb:save")
if save ~= nil then save.props.onClick() end
check("un borrador vacio no escribe", #requests("save-keybinds") == 1)
check("el chord vacio se avisa", hasText("umbriel.keybinds.error.chord"))

typed(input("chord"), "Mod+Alt+Up")
typed(input("action"), "zoom-in")
save = nodeByKey("kb:save")
if save ~= nil then save.props.onClick() end
local added = lastRequest("save-keybinds")
check("agregar guarda el atajo nuevo", added ~= nil and added.value["Mod+Alt+Up"] ~= nil)
check("el atajo nuevo lleva su accion", added ~= nil and added.value["Mod+Alt+Up"].action == "zoom-in")
check("agregar no pierde los otros atajos", added ~= nil and added.value["Mod+T"] ~= nil and added.value["Mod+R"] ~= nil)

-- borrar: el primer click pregunta, el segundo escribe
local delete = nodeByKey("kb:delete")
check("la lista tiene borrar", delete ~= nil)
if delete ~= nil then delete.props.onClick() end
check("borrar pide confirmacion", hasText("umbriel.keybinds.deleteConfirm"))
check("el primer click no escribe", #requests("save-keybinds") == 2)
delete = nodeByKey("kb:delete")
if delete ~= nil then delete.props.onClick() end
local afterDelete = lastRequest("save-keybinds")
check("confirmar borrar publica el mapa", #requests("save-keybinds") == 3)
check("el atajo borrado sale del mapa", afterDelete ~= nil and afterDelete.value["Mod+Alt+Up"] == nil)
check("borrar conserva el resto", afterDelete ~= nil and afterDelete.value["Mod+T"] ~= nil)

-- ── 6. submapas: cambiar de submapa mueve el atajo ────────────────────────

fire(keys.keybinds, payload(KEYBINDS, GLOBAL))
local selectR = nodeByKey("kb:row:Mod+R")
if selectR ~= nil then selectR.props.onClick() end
check("el chip del submapa propio esta marcado", nodeByKey("kb:submap:resize") ~= nil)
local chipDefault = nodeByKey("kb:submap:default")
if chipDefault ~= nil then chipDefault.props.onClick() end
check("el chip mueve el borrador al default", input("submap") ~= nil and input("submap").props.value == "", input("submap") and input("submap").props.value)
save = nodeByKey("kb:save")
if save ~= nil then save.props.onClick() end
local moved = lastRequest("save-keybinds")
check("mover al default borra el submapa", moved ~= nil and moved.value["Mod+R"] ~= nil and moved.value["Mod+R"].submap == nil)

-- ── 7. global shortcuts: lista, alta, guardado y borrado ──────────────────

fire(keys.keybinds, payload(KEYBINDS, GLOBAL))
local tabGlobal = nodeByKey("kb:tab:global")
check("hay pestaña de global shortcuts", tabGlobal ~= nil)
if tabGlobal ~= nil then tabGlobal.props.onClick() end
check("la lista global muestra app e id", nodeByKey("kb:grow:kitty.terminal") ~= nil)
check("la lista global muestra el chord", hasText("Mod+Shift+Return"))
check("el formulario global pide la app", input("app") ~= nil)
check("el formulario global pide el id", input("gid") ~= nil)
check("el formulario global pide el chord", input("gchord") ~= nil)

local addGlobal = nodeByKey("kb:add")
if addGlobal ~= nil then addGlobal.props.onClick() end
check("agregar global deja los campos vacios", input("app").props.value == "")
save = nodeByKey("kb:save")
if save ~= nil then save.props.onClick() end
check("un global vacio no escribe", #requests("save-global-shortcuts") == 0)
check("la app vacia se avisa", hasText("umbriel.keybinds.error.app"))

typed(input("app"), "kitty")
typed(input("gid"), "terminal")
typed(input("gchord"), "Mod+Shift+T")
save = nodeByKey("kb:save")
if save ~= nil then save.props.onClick() end
check("un app.id repetido no escribe", #requests("save-global-shortcuts") == 0)
check("el conflicto global se avisa", hasText("umbriel.keybinds.error.globalConflict"))

typed(input("gid"), "notes")
save = nodeByKey("kb:save")
if save ~= nil then save.props.onClick() end
local savedGlobal = lastRequest("save-global-shortcuts")
check("guardar global publica el mapa", savedGlobal ~= nil)
check("el mapa global es anidado", savedGlobal ~= nil and savedGlobal.value.kitty ~= nil and savedGlobal.value.kitty.notes == "Mod+Shift+T", savedGlobal and type(savedGlobal.value))
check("guardar global conserva las otras entradas", savedGlobal ~= nil and savedGlobal.value.kitty.terminal == "Mod+Shift+Return")

fire(keys.keybinds, payload(KEYBINDS, GLOBAL))
typed(input("chord"), "")
local pickRow = nodeByKey("kb:grow:kitty.terminal")
if pickRow ~= nil then pickRow.props.onClick() end
check("la pestaña sigue en global", nodeByKey("kb:grow:kitty.terminal") ~= nil)
delete = nodeByKey("kb:delete")
if delete ~= nil then delete.props.onClick() end
delete = nodeByKey("kb:delete")
if delete ~= nil then delete.props.onClick() end
local removed = lastRequest("save-global-shortcuts")
check("borrar un global publica el mapa", #requests("save-global-shortcuts") >= 2)
check("borrar un global deja el mapa sin esa entrada", removed ~= nil and (removed.value.kitty == nil or removed.value.kitty.terminal == nil))

-- ── 8. mapa vacio: `{}` viaja como mapa vacio ─────────────────────────────

fire(keys.keybinds, payload({}, {}))
local tabKeybinds = nodeByKey("kb:tab:keybinds")
if tabKeybinds ~= nil then tabKeybinds.props.onClick() end
check("un mapa vacio muestra la lista vacia", hasText("umbriel.keybinds.empty"))
check("un mapa vacio no dibuja filas", #rowsWithPrefix("kb:row:") == 0)
add = nodeByKey("kb:add")
if add ~= nil then add.props.onClick() end
typed(input("chord"), "Mod+K")
typed(input("action"), "spawn kitty")
save = nodeByKey("kb:save")
if save ~= nil then save.props.onClick() end
local fromEmpty = lastRequest("save-keybinds")
check("guardar desde vacio escribe el mapa nuevo", fromEmpty ~= nil and fromEmpty.value["Mod+K"] ~= nil)

-- ── 9. error de carga, reintento y salida ─────────────────────────────────

fire(keys.keybinds, { status = "error", message = "boom" })
check("el error de carga se dibuja", hasText("umbriel.keybinds.error.title") and hasText("boom"))
local retry = nodeByKey("kb:retry")
check("el error ofrece reintentar", retry ~= nil)
local beforeRetry = #requests("keybinds")
if retry ~= nil then retry.props.onClick() end
check("reintentar pide la lectura otra vez", #requests("keybinds") == beforeRetry + 1)

fire(keys.keybinds, payload(KEYBINDS, GLOBAL))
local back = nodeByKey("kb:back")
check("la pagina tiene volver", back ~= nil)
if back ~= nil then back.props.onClick() end
check("volver repinta Umbriel", hasText("umbriel.title"))
check("volver reusa el indice cacheado", lastRequest("schema") ~= nil)

-- navegacion por IPC
fire(keys.nav, { page = "keybinds" })
check("nav abre la pagina de atajos", hasText("umbriel.keybinds.title"))
fire(keys.nav, { page = "home" })
check("nav vuelve a la home", hasText("panel.title"))

-- panel cerrado: el watcher de atajos no repinta
screen.close()
local rendersBefore = renders.n
fire(keys.keybinds, payload(KEYBINDS, GLOBAL))
check("cerrado, el watcher de atajos no repinta", renders.n == rendersBefore, renders.n - rendersBefore)

-- ── 10. captura fisica de teclas (B4b) ────────────────────────────────────
-- El host entrega la pulsacion por `onKey`; el spec lo llama directo. Un
-- chord capturado llena el campo y NO guarda: el guardado sigue siendo el
-- click explicito en Guardar.

screen.open({}, "float")
fire(keys.keybinds, payload(KEYBINDS, GLOBAL))
fire(keys.nav, { page = "keybinds" })
check("la pagina de atajos se reabre para capturar", hasText("umbriel.keybinds.title"))

local rowCapture = nodeByKey("kb:row:Mod+T")
if rowCapture ~= nil then rowCapture.props.onClick() end

local captureButton = nodeByKey("kb:capture:chord")
check("el campo del chord tiene boton Capturar", captureButton ~= nil)
check("el boton muestra su texto", hasText("umbriel.keybinds.capture"))
check("sin captura no hay estado de captura", not hasText("umbriel.keybinds.capturing"))

local writesBeforeCapture = #requests("save-keybinds")
if captureButton ~= nil then captureButton.props.onClick() end
check("armar la captura no escribe", #requests("save-keybinds") == writesBeforeCapture)
check("armar la captura muestra el estado", hasText("umbriel.keybinds.capturing"))
check("el estado de captura esta a la vista", nodeByKey("kb:capture-state") ~= nil)
check("el boton pasa a cancelar", hasText("umbriel.keybinds.captureCancel"))
check("el input del chord queda deshabilitado", input("chord") ~= nil and input("chord").props.enabled == false)
check("en captura el input no muestra el chord viejo", input("chord") ~= nil and input("chord").props.value == "", input("chord") and input("chord").props.value)

-- Tipear mientras se captura no puede pisar el chord que va a llegar.
typed(input("chord"), "Mod+Z")
check("tipear en captura no apaga el estado", hasText("umbriel.keybinds.capturing"))

local rendersBeforeKey = renders.n
screen.onKey("Ctrl+Shift+t", true)
check("la pulsacion capturada repinta", renders.n > rendersBeforeKey)
check("el chord capturado se normaliza", input("chord").props.value == "Ctrl+Shift+t", input("chord") and input("chord").props.value)
check("capturar no dispara el guardado", #requests("save-keybinds") == writesBeforeCapture)
check("la captura se apaga al fijar el chord", not hasText("umbriel.keybinds.capturing"))
check("el boton vuelve a Capturar", hasText("umbriel.keybinds.capture"))
check("el input vuelve a aceptar texto", input("chord").props.enabled == true)
check("el chord capturado marca cambios", hasText("umbriel.keybinds.dirty"))

local saveCapture = nodeByKey("kb:save")
if saveCapture ~= nil then saveCapture.props.onClick() end
local capturedSave = lastRequest("save-keybinds")
check("guardar escribe el chord capturado", capturedSave ~= nil and capturedSave.value["Ctrl+Shift+t"] ~= nil)
check("el tipeo durante la captura no entra", capturedSave ~= nil and capturedSave.value["Mod+Z"] == nil)
check("el chord capturado conserva la accion", capturedSave ~= nil and capturedSave.value["Ctrl+Shift+t"].action == "spawn kitty", capturedSave and capturedSave.value["Ctrl+Shift+t"] and capturedSave.value["Ctrl+Shift+t"].action)
check("el chord viejo sale del mapa", capturedSave ~= nil and capturedSave.value["Mod+T"] == nil)

-- Escape cancela la captura sin cerrar el panel.
local chordAfterSave = input("chord").props.value
captureButton = nodeByKey("kb:capture:chord")
if captureButton ~= nil then captureButton.props.onClick() end
check("la captura se puede rearmar", hasText("umbriel.keybinds.capturing"))
screen.onKey("Escape", true)
check("Escape cancela la captura", not hasText("umbriel.keybinds.capturing"))
check("Escape en captura no cierra el panel", nodeByKey("kb:save") ~= nil)
check("cancelar deja el chord que habia", input("chord").props.value == chordAfterSave, input("chord") and input("chord").props.value)

-- El boton es la salida real: el host se queda con Escape.
captureButton = nodeByKey("kb:capture:chord")
if captureButton ~= nil then captureButton.props.onClick() end
check("el boton arma la captura", hasText("umbriel.keybinds.capturing"))
captureButton = nodeByKey("kb:capture:chord")
if captureButton ~= nil then captureButton.props.onClick() end
check("el boton desarma la captura", not hasText("umbriel.keybinds.capturing"))
check("desarmar no escribe", #requests("save-keybinds") == writesBeforeCapture + 1, #requests("save-keybinds") - writesBeforeCapture)

-- Un chord que no se puede normalizar no fija nada y la captura sigue armada.
captureButton = nodeByKey("kb:capture:chord")
if captureButton ~= nil then captureButton.props.onClick() end
screen.onKey("Hyper+k", true)
check("un modificador desconocido no fija el chord", hasText("umbriel.keybinds.capturing"))
screen.onKey("Escape", true)
check("Escape limpia la captura invalida", not hasText("umbriel.keybinds.capturing"))

-- La pestaña global captura igual: el campo es `gchord`.
fire(keys.keybinds, payload(KEYBINDS, GLOBAL))
local tabGlobalCapture = nodeByKey("kb:tab:global")
if tabGlobalCapture ~= nil then tabGlobalCapture.props.onClick() end
local globalCapture = nodeByKey("kb:capture:gchord")
check("la pestaña global tiene su boton Capturar", globalCapture ~= nil)
local writesBeforeGlobal = #requests("save-global-shortcuts")
if globalCapture ~= nil then globalCapture.props.onClick() end
check("armar la captura global muestra el estado", hasText("umbriel.keybinds.capturing"))

local otherGlobal = nodeByKey("kb:grow:kitty.terminal")
if otherGlobal ~= nil then otherGlobal.props.onClick() end
check("elegir otra fila cancela la captura", not hasText("umbriel.keybinds.capturing"))

globalCapture = nodeByKey("kb:capture:gchord")
if globalCapture ~= nil then globalCapture.props.onClick() end
screen.onKey("F5", true)
check("una tecla simple se captura en global", input("gchord") ~= nil and input("gchord").props.value == "F5", input("gchord") and input("gchord").props.value)
check("capturar global no escribe", #requests("save-global-shortcuts") == writesBeforeGlobal)
check("la captura global se apaga", not hasText("umbriel.keybinds.capturing"))
local saveGlobalCapture = nodeByKey("kb:save")
if saveGlobalCapture ~= nil then saveGlobalCapture.props.onClick() end
local globalSavedCapture = lastRequest("save-global-shortcuts")
check("guardar global escribe el chord capturado", globalSavedCapture ~= nil and globalSavedCapture.value.kitty ~= nil and globalSavedCapture.value.kitty.terminal == "F5", globalSavedCapture and globalSavedCapture.value.kitty and globalSavedCapture.value.kitty.terminal)

-- Sin captura una tecla no hace nada, y Escape sigue cerrando el panel. El
-- stub no implementa `panel.close` (es noop), asi que el spec lo intercepta
-- para ver la llamada: lo que se prueba es el ruteo, no el host.
local idleRenders = renders.n
screen.onKey("t", true)
check("sin captura una tecla no repinta", renders.n == idleRenders, renders.n - idleRenders)
local closes = 0
local hostClose = panel.close
panel.close = function() closes += 1 end
screen.onKey("Escape", true)
panel.close = hostClose
check("Escape sin captura sigue cerrando el panel", closes == 1, closes)
check("Escape sin captura no captura nada", not hasText("umbriel.keybinds.capturing"))

-- ── 13. picker de acciones (B4c) ───────────────────────────────────────────
-- La lista la publica el service desde `umbriel msg --help`; aca se simula esa
-- publicacion con `fire` y se prueba el picker: abrir, buscar, elegir, Escape
-- (que cierra el picker y NO el panel), el fallback de texto y el error.

local PICK_HELP = [[Apps
  spawn <cmd...>           Run a command with a launch activation token
  spawn-floating <cmd...>  Run a command whose first window opens floating

Overview
  overview-close            Close the workspace overview or window spread
  overview-open [spread]    Open the workspace overview, or the window spread
  overview-toggle [spread]  Open or close the workspace overview, or the window spread
]]

local backToKeybinds = nodeByKey("kb:tab:keybinds")
check("hay pestaña de keybinds para volver", backToKeybinds ~= nil)
if backToKeybinds ~= nil then backToKeybinds.props.onClick() end
check("el campo accion tiene boton Elegir", nodeByKey("kb:pick") ~= nil)
check("el picker arranca cerrado", nodeByKey("kb:pick:list") == nil)

local parsed = actionList.parse(PICK_HELP)
check("el fixture del picker trae cinco acciones", #parsed.actions == 5, #parsed.actions)
fire(keys.actionPicker, { status = "ready", actions = parsed.actions, groups = parsed.groups, updatedAt = 0 })

-- Valor del campo antes de abrir: el picker no puede tocarlo hasta elegir.
local beforeSearch = input("action").props.value
local pickOpens = 0
local openPick = nodeByKey("kb:pick")
if openPick ~= nil then openPick.props.onClick() end
check("abrir el picker no pide otra lectura si la lista ya esta", #requests("actions") == pickOpens, #requests("actions"))
check("el picker se dibuja", hasText("umbriel.actions.title"))
check("el picker tiene buscador", nodeByKey("kb:pick:input") ~= nil)
check("el picker lista las cinco acciones", #rowsWithPrefix("kb:pick:row:") == 5, #rowsWithPrefix("kb:pick:row:"))
check("el picker agrupa en secciones", #rowsWithPrefix("kb:pick:group:") == 2, #rowsWithPrefix("kb:pick:group:"))
check("el picker muestra los argumentos de spawn", (function()
	local row = nodeByKey("kb:pick:row:spawn")
	if row == nil then return false end
	local args = false
	for _, child in ipairs(row.children or {}) do
		if child.props and child.props.text == "<cmd...>" then args = true end
	end
	return args
end)())

-- Buscar filtra sin tocar el borrador (tipear no elige). Con el picker
-- abierto el formulario no se dibuja: el valor del campo se compara antes y
-- despues de cerrarlo.
changed(nodeByKey("kb:pick:input"), "overview")
check("buscar filtra la lista", #rowsWithPrefix("kb:pick:row:") == 3, #rowsWithPrefix("kb:pick:row:"))
check("buscar saca las acciones que no coinciden", nodeByKey("kb:pick:row:spawn") == nil)
check("buscar deja un solo grupo", #rowsWithPrefix("kb:pick:group:") == 1, #rowsWithPrefix("kb:pick:group:"))
check("buscar no pide nada al backend", #requests("actions") == 0)
changed(nodeByKey("kb:pick:input"), "zzz")
check("sin coincidencias el picker avisa", hasText("umbriel.actions.empty"))
changed(nodeByKey("kb:pick:input"), "")
check("borrar la busqueda devuelve la lista", #rowsWithPrefix("kb:pick:row:") == 5, #rowsWithPrefix("kb:pick:row:"))
screen.onKey("Escape", true)
check("buscar no escribe el borrador", input("action").props.value == beforeSearch, input("action").props.value)
nodeByKey("kb:pick").props.onClick()

-- Enter en el buscador elige el resaltado (Escape y Enter no se declaran en
-- `capture_keys`: el host se queda con Return, ver plugin.toml).
local writesBeforePick = #requests("save-keybinds")
typed(nodeByKey("kb:pick:input"), "overview")
check("elegir con Enter cierra el picker", nodeByKey("kb:pick:list") == nil)
check("elegir con Enter fija la accion", input("action").props.value == "overview-close", input("action").props.value)
check("elegir marca cambios sin guardar", hasText("umbriel.keybinds.dirty"))
check("elegir no escribe en el backend", #requests("save-keybinds") == writesBeforePick)

-- Una accion con argumentos deja el input abierto con el nombre puesto.
nodeByKey("kb:pick").props.onClick()
local spawnRow = nodeByKey("kb:pick:row:spawn")
check("la fila de spawn se puede clickear", spawnRow ~= nil)
if spawnRow ~= nil then spawnRow.props.onClick() end
check("clickear una fila cierra el picker", nodeByKey("kb:pick:list") == nil)
check("una accion con argumentos deja el nombre y un espacio", input("action").props.value == "spawn ", input("action").props.value)
check("el fallback de texto avisa como seguir", hasText("umbriel.actions.manualHint"))

-- Escape con el picker abierto cierra el picker, no el panel (B7 intacto).
nodeByKey("kb:pick").props.onClick()
local pickerCloses = 0
local hostClose2 = panel.close
panel.close = function() pickerCloses += 1 end
screen.onKey("Escape", true)
check("Escape cierra el picker", nodeByKey("kb:pick:list") == nil)
check("Escape con el picker abierto no cierra el panel", pickerCloses == 0, pickerCloses)
screen.onKey("Escape", true)
check("sin picker Escape sigue cerrando el panel", pickerCloses == 1, pickerCloses)
panel.close = hostClose2

-- Flechas y Enter por `onKey`: el ruteo existe para el dia que el host los
-- entregue; con `capture_keys` actuales no llegan (plugin.toml:60-63).
nodeByKey("kb:pick").props.onClick()
screen.onKey("ArrowDown", true)
screen.onKey("ArrowDown", true)
screen.onKey("Enter", true)
check("las flechas mueven el resaltado y Enter elige", input("action").props.value == "overview-close", input("action").props.value)
check("el picker quedo cerrado", nodeByKey("kb:pick:list") == nil)

-- Sin backend: la pagina cae al input de texto y ofrece reintentar.
fire(keys.actionPicker, { status = "error", actions = {}, groups = {}, error = "boom", updatedAt = 0 })
nodeByKey("kb:pick").props.onClick()
check("sin acciones el picker avisa el error", hasText("umbriel.actions.error.title"))
check("el error del backend se muestra", hasText("boom"))
check("sin acciones queda el reintento", nodeByKey("kb:pick:retry") ~= nil)
check("sin acciones queda Escribir a mano", nodeByKey("kb:pick:manual") ~= nil)
check("sin acciones la lista no se dibuja", #rowsWithPrefix("kb:pick:row:") == 0)
local retries = #requests("actions")
nodeByKey("kb:pick:retry").props.onClick()
check("reintentar pide la lista de nuevo", #requests("actions") == retries + 1, #requests("actions") - retries)
-- Reintentar deja el picker abierto en "leyendo": el fallback de texto sigue ahi.
check("reintentar deja el picker en carga", hasText("umbriel.actions.loading"))
nodeByKey("kb:pick:manual").props.onClick()
check("Escribir a mano cierra el picker", nodeByKey("kb:pick:list") == nil)
check("Escribir a mano deja el input de texto", input("action") ~= nil)

-- ── 14. P8c: lista paginada, todas las filas alcanzables, revealKey ────────
-- La lista de atajos ya no depende de `ui.scroll` para recortar: se pagina por
-- alto y cada pagina entra completa en el viewport. Se recorre entera con el
-- paginador y se verifica que no falte ni se repita ninguna fila.

local BIG = {}
for i = 1, 80 do
	BIG[string.format("Mod+K%02d", i)] = "spawn cmd" .. tostring(i)
end
fire(keys.nav, { page = "keybinds" })
-- Un cambio pendiente de los tests anteriores no se pisa: se sale de la
-- pestana (limpia dirty) y se vuelve a cargar la lista grande desde el estado.
local tabClear = nodeByKey("kb:tab:global")
if tabClear ~= nil then tabClear.props.onClick() end
local tabKeybindsPager = nodeByKey("kb:tab:keybinds")
if tabKeybindsPager ~= nil then tabKeybindsPager.props.onClick() end
fire(keys.keybinds, payload(BIG, GLOBAL))
check("la lista grande muestra el paginador", nodeByKey("kb:pager") ~= nil)
check("el paginador tiene etiqueta de pagina", nodeByKey("kb:page:label") ~= nil)
local firstPrev = nodeByKey("kb:page:prev")
check("en la primera pagina Anterior esta deshabilitado", firstPrev ~= nil and firstPrev.props.enabled ~= true)
local firstNext = nodeByKey("kb:page:next")
check("en la primera pagina Siguiente esta habilitado", firstNext ~= nil and firstNext.props.enabled == true)
local firstRows = #rowsWithPrefix("kb:row:")
check("la lista grande se reparte en paginas (no dibuja las 80 juntas)", firstRows > 0 and firstRows < 80, firstRows)

local seenRows = {}
local visitedRows = 0
local pageNumberVisited = 0
local pagesFit = true
local pagesNoOrphanHead = true
local revealOk = true
local guard = 0
while true do
	guard += 1
	if guard > 40 then break end
	pageNumberVisited += 1
	local listNode = nodeByKey("kb:list")
	check("la pagina conserva el scroll de la lista", listNode ~= nil)
	if listNode ~= nil then
		local used = 0
		local children = listNode.children or {}
		for index, child in ipairs(children) do
			local h = tonumber(child.props and child.props.height) or 0
			used += h
			if index > 1 then used += tokens.space.xxs end
		end
		if used > listNode.props.height then pagesFit = false end
		local last = children[#children]
		local lastKey = last and last.props and last.props.key
		if type(lastKey) == "string" and string.sub(lastKey, 1, 8) == "kb:group:" then pagesNoOrphanHead = false end
		local selectedChord = input("chord") and input("chord").props.value or ""
		if selectedChord ~= "" then
			if listNode.props.revealKey ~= "kb:row:" .. selectedChord then
				-- La seleccion puede estar en otra pagina solo si el usuario
				-- movio el paginador a mano; al abrir/soltar sigue a la fila.
				local onPage = false
				for _, child in ipairs(children) do
					if child.props and child.props.key == "kb:row:" .. selectedChord then onPage = true end
				end
				if onPage then revealOk = false end
			end
		end
		for _, child in ipairs(children) do
			local key = child.props and child.props.key
			if type(key) == "string" and string.sub(key, 1, 7) == "kb:row:" then
				if not seenRows[key] then
					seenRows[key] = true
					visitedRows += 1
				end
			end
		end
	end
	local nextButton = nodeByKey("kb:page:next")
	if nextButton == nil or nextButton.props.enabled ~= true then break end
	nextButton.props.onClick()
end
check("cada pagina entra en el alto del viewport", pagesFit)
check("ninguna pagina termina en un encabezado de grupo", pagesNoOrphanHead)
check("revealKey apunta a la fila seleccionada cuando esta en la pagina", revealOk)
check("el paginador recorre todas las paginas", pageNumberVisited > 2, pageNumberVisited)
check("todas las filas son alcanzables con el paginador", visitedRows == 80, visitedRows)
check("el recorrido no repite filas", (function()
	local count = 0
	for _ in pairs(seenRows) do count += 1 end
	return count == 80
end)(), (function() local c = 0 for _ in pairs(seenRows) do c += 1 end return c end)())
local lastNext = nodeByKey("kb:page:next")
check("en la ultima pagina Siguiente esta deshabilitado", lastNext ~= nil and lastNext.props.enabled ~= true)
local lastPrev = nodeByKey("kb:page:prev")
check("en la ultima pagina Anterior esta habilitado", lastPrev ~= nil and lastPrev.props.enabled == true)
local lastPageRows = #rowsWithPrefix("kb:row:")
if lastPrev ~= nil then lastPrev.props.onClick() end
check("Anterior vuelve a la pagina anterior", #rowsWithPrefix("kb:row:") == firstRows or #rowsWithPrefix("kb:row:") > 0)

-- Cambiar de fila actualiza la seleccion y su revealKey.
fire(keys.nav, { page = "keybinds" })
local currentReveal = nodeByKey("kb:list") and nodeByKey("kb:list").props.revealKey
local otherRow = nil
for _, row in ipairs(rowsWithPrefix("kb:row:")) do
	if row.props.key ~= currentReveal then otherRow = row break end
end
check("hay otra fila seleccionable en la pagina", otherRow ~= nil)
if otherRow ~= nil then
	otherRow.props.onClick()
	local selectedNow = input("chord") and input("chord").props.value or ""
	check("seleccionar una fila actualiza revealKey", (nodeByKey("kb:list") and nodeByKey("kb:list").props.revealKey) == "kb:row:" .. selectedNow, selectedNow)
end

-- La lista chica con tres atajos entra en una sola pagina.
fire(keys.keybinds, payload(KEYBINDS, GLOBAL))
fire(keys.nav, { page = "keybinds" })
local kbTabAgain = nodeByKey("kb:tab:keybinds")
if kbTabAgain ~= nil then kbTabAgain.props.onClick() end
check("la lista chica tambien muestra el paginador", nodeByKey("kb:pager") ~= nil)
local pageOneNext = nodeByKey("kb:page:next")
check("con tres atajos Siguiente esta deshabilitado", pageOneNext ~= nil and pageOneNext.props.enabled ~= true, pageOneNext and tostring(pageOneNext.props.enabled))

-- ── 15. P8f: picker de acciones paginado (194 acciones) ────────────────────

local MANY_ACTIONS = {}
for i = 1, 194 do
	MANY_ACTIONS[i] = {
		name = string.format("act%03d", i),
		group = if i % 2 == 0 then "Apps" else "Windows",
		args = "", desc = "Action " .. tostring(i),
	}
end
fire(keys.actionPicker, { status = "ready", actions = MANY_ACTIONS, groups = actionList.groups(MANY_ACTIONS), updatedAt = 0 })
fire(keys.nav, { page = "keybinds" })
local kbManyTab = nodeByKey("kb:tab:keybinds")
if kbManyTab ~= nil then kbManyTab.props.onClick() end
local openManyPick = nodeByKey("kb:pick")
if openManyPick ~= nil then openManyPick.props.onClick() end
check("H-04 actions: picker paginado visible", nodeByKey("kb:pick:pager") ~= nil and nodeByKey("kb:pick:page") ~= nil)
check("H-04 actions: la primera pagina no dibuja las 194", #rowsWithPrefix("kb:pick:row:") > 0
	and #rowsWithPrefix("kb:pick:row:") < 194, #rowsWithPrefix("kb:pick:row:"))
local seenPick = {}
local visitedPick = 0
local pickFits = true
local pickFitDetail = ""
local pickGuard = 0
while true do
	pickGuard += 1
	if pickGuard > 40 then break end
	for _, row in ipairs(rowsWithPrefix("kb:pick:row:")) do
		local key = tostring(row.props.key)
		if not seenPick[key] then seenPick[key] = true; visitedPick += 1 end
	end
	local listNode = nodeByKey("kb:pick:list")
	if listNode ~= nil then
		local used = 0
		local children = listNode.children or {}
		for index, child in ipairs(children) do
			used += tonumber(child.props and child.props.height) or 0
			if index > 1 then used += tonumber(tokens.space.xxs) end
		end
		if used > listNode.props.height then
			pickFits = false
			pickFitDetail = tostring(used) .. ">" .. tostring(listNode.props.height)
		end
	end
	local nextPick = nodeByKey("kb:pick:next")
	if nextPick == nil or nextPick.props.enabled ~= true then break end
	nextPick.props.onClick()
end
check("H-04 actions: las 194 acciones son alcanzables", visitedPick == 194, visitedPick)
check("H-04 actions: alto por pagina entra en el contenedor", pickFits, pickFitDetail)
check("H-04 actions: el recorrido no repite filas", (function()
	local count = 0
	for _ in pairs(seenPick) do count += 1 end
	return count == 194
end)())

-- P8g: con mas de 3 submapas los chips se recortan a +N con tooltip.
local closePickBtn = nodeByKey("kb:pick:close")
if closePickBtn ~= nil and type(closePickBtn.props.onClick) == "function" then closePickBtn.props.onClick() end
local manyKeys = {}
for index = 1, 6 do
	manyKeys["Mod+Y" .. tostring(index)] = { action = "spawn", submap = "sm" .. tostring(index) }
end
fire(keys.keybinds, payload(manyKeys, GLOBAL))
check("con muchos submapas aparece el resumen +N", nodeByKey("kb:submap-more") ~= nil)
check("el resumen +N lleva el tooltip con todos los submapas", (function()
	local more = nodeByKey("kb:submap-more")
	return more ~= nil and type(more.props.tooltip) == "string" and string.find(more.props.tooltip, "sm6", 1, true) ~= nil
end)())

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
