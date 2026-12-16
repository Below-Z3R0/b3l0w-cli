--!nocheck
-- Spec de la pagina de Backups (B6) sin sesion grafica: lista, detalle,
-- confirmacion de restore, resultado con `pre_backup` y estados. La pagina no
-- escribe ni lanza nada: cada accion sale por su callback.

local ok = 0
local fallas = 0

local function check(nombre, cond, detalle)
	if cond then
		ok += 1
		return
	end
	fallas += 1
	print("FALLA: " .. nombre .. (detalle ~= nil and (" - " .. tostring(detalle)) or ""))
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

local page = backupsPage

-- ── fixture ────────────────────────────────────────────────────────────────

local calls = {}

local function recorder(name)
	return function(...)
		table.insert(calls, { name = name, args = { ... } })
	end
end

local function lastCall(name)
	for index = #calls, 1, -1 do
		if calls[index].name == name then return calls[index] end
	end
	return nil
end

local BK1 = { id = "bk-1", createdAt = 1700000000, files = { "settings.toml" }, targets = { "/x/settings.toml" } }
local BK2 = { id = "bk-2", createdAt = 1700000100, files = { "general.toml", "window.toml" }, targets = {} }

local function fixture(overrides)
	overrides = overrides or {}
	local state = { id = "bk-1", confirm = false, busy = false, error = nil, hasList = true }
	for key, value in pairs(overrides.state or {}) do state[key] = value end
	local list = overrides.list
	if list == nil then list = { BK1, BK2 } end
	return {
		tr = noctalia.tr,
		theme = theme,
		tokens = tokens,
		layout = layout,
		kit = kit,
		backups = backups,
		data = overrides.data or { status = "ready", list = list },
		list = list,
		entry = overrides.entry or (function()
			for _, item in ipairs(list) do
				if item.id == state.id then return item end
			end
			return nil
		end)(),
		result = overrides.result,
		state = state,
		trailing = {},
		onBack = recorder("back"),
		onSelect = recorder("select"),
		onRefresh = recorder("refresh"),
		onRetry = recorder("retry"),
		onConfirm = recorder("confirm"),
		onCancel = recorder("cancel"),
		onRestore = recorder("restore"),
	}
end

local function render(C)
	captured.tree = { children = { page.header(C), page.body(C) } }
end

-- ── 1. estados: cargando, error y lista vacia ──────────────────────────────

calls = {}
local loadingC = fixture({ data = { status = "loading" }, list = {}, state = { hasList = false } })
render(loadingC)
check("cargando muestra su titulo", hasText("backups.loading"))
check("cargando no dibuja filas", nodeByKey("bk:row:bk-1") == nil)
check("cargando no ofrece restaurar", nodeByKey("bk:restore") == nil)

local errorC = fixture({ data = { status = "error", message = "boom" }, list = {} })
render(errorC)
check("el error muestra su titulo", hasText("backups.error.title"))
check("el error muestra el mensaje del backend", hasText("boom"))
check("el error ofrece reintentar", nodeByKey("bk:retry") ~= nil)
nodeByKey("bk:retry").props.onClick()
check("reintentar sale por su callback", lastCall("retry") ~= nil)

calls = {}
local emptyC = fixture({ list = {} })
render(emptyC)
check("la lista vacia lo dice", hasText("backups.empty"))
check("la lista vacia no dibuja filas", nodeByKey("bk:row:bk-1") == nil)

-- ── 2. lista ───────────────────────────────────────────────────────────────

calls = {}
local listC = fixture({})
render(listC)
check("la lista dibuja una fila por backup", nodeByKey("bk:row:bk-1") ~= nil and nodeByKey("bk:row:bk-2") ~= nil)
check("la lista trae el contador", hasText("backups.count"))
check("la lista muestra el id del backup", hasText("bk-1"))
nodeByKey("bk:row:bk-2").props.onClick()
check("elegir un backup sale por su callback", lastCall("select") ~= nil)
check("elegir un backup manda su id", lastCall("select").args[1] == "bk-2", lastCall("select").args[1])

-- ── 3. detalle ──────────────────────────────────────────────────────────────

calls = {}
local detailC = fixture({ entry = BK1 })
render(detailC)
check("el detalle lista los archivos", hasText("settings.toml"))
check("el detalle lista el destino", hasText("/x/settings.toml"))
check("el detalle ofrece restaurar", nodeByKey("bk:restore") ~= nil)
check("sin confirmacion no hay fila de confirmacion", nodeByKey("bk:confirm") == nil)
nodeByKey("bk:restore").props.onClick()
check("restaurar pide confirmacion", lastCall("confirm") ~= nil)

-- ── 4. confirmacion ────────────────────────────────────────────────────────

calls = {}
local confirmC = fixture({ state = { confirm = true } })
render(confirmC)
check("la confirmacion se ve", nodeByKey("bk:confirm") ~= nil)
check("la confirmacion avisa del backup previo", hasText("backups.restoreAsk"))
check("la confirmacion ofrece el boton final", nodeByKey("bk:restore-confirm") ~= nil)
check("la confirmacion ofrece cancelar", nodeByKey("bk:cancel") ~= nil)
nodeByKey("bk:restore-confirm").props.onClick()
check("confirmar sale por su callback", lastCall("restore") ~= nil)
nodeByKey("bk:cancel").props.onClick()
check("cancelar sale por su callback", lastCall("cancel") ~= nil)

-- ── 5. resultado del restore ───────────────────────────────────────────────

calls = {}
local resultC = fixture({
	result = { id = "bk-1", restored = { "settings.toml" }, preBackup = "bk-0" },
})
render(resultC)
check("el resultado se ve", hasText("backups.restored"))
check("el resultado nombra el backup previo", hasText("backups.preBackup"))
check("el resultado ofrece el hint para deshacer", hasText("backups.undoHint"))
check("la lista de backups tiene paginador", nodeByKey("bk:list:pager") ~= nil)

-- ── 6. sin resultado no hay hint ───────────────────────────────────────────

calls = {}
local sinResultado = fixture({})
render(sinResultado)
check("sin restore no hay hint de deshacer", not hasText("backups.undoHint"))

-- ── 7. la pagina no habla con el host ──────────────────────────────────────

local pageSrc = (function()
	local f = io and io.open and io.open("settings/lib/backups_page.luau", "r")
	if f == nil then return "" end
	local text = f:read("*a")
	f:close()
	return text
end)()
if pageSrc ~= "" then
	for _, aguja in ipairs({ "noctalia.run", "noctalia.state", "runAsync", "sh -c", "bash -c" }) do
		check("la pagina no puede usar " .. aguja, not string.find(pageSrc, aguja, 1, true))
	end
	check("la pagina no tiene colores literales", not string.find(pageSrc, "#%x%x%x%x%x%x"))
end

-- ── 8. la pagina no pasa numeros de spacing ────────────────────────────────

local tokensSrc = (function()
	local f = io and io.open and io.open("settings/lib/backups_page.luau", "r")
	if f == nil then return "" end
	local text = f:read("*a")
	f:close()
	return text
end)()
if tokensSrc ~= "" then
	local numeros = {}
	for linea in string.gmatch(tokensSrc, "[^\n]+") do
		for prop in string.gmatch(linea, "(gap|padding|paddingH|paddingV|margin)\s*=\s*(%-?%d+)") do
			table.insert(numeros, prop)
		end
	end
	check("la pagina no fija spacing numerico", #numeros == 0, table.concat(numeros, ", "))
end

-- P8g: sin `pre_backup` no se promete deshacer; la lista tiene paginador.
calls = {}
local sinPre = fixture({
	result = { id = "bk-1", restored = { "settings.toml" } },
})
render(sinPre)
check("sin pre_backup no hay undoHint", not hasText("backups.undoHint"))

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
