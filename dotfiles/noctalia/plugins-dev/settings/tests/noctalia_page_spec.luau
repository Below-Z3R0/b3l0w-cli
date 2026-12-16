--!nocheck
-- Spec de la pagina de los huecos de Noctalia (P1): las cuatro secciones, los
-- controles, la confirmacion de G4, el enlace al Settings nativo y el fallback
-- sin backend. La pagina no escribe ni lanza nada: todo sale por sus
-- callbacks.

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

local page = noctaliaPage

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

local VALUES = {
	["backdrop.enabled"] = false,
	["backdrop.blur_intensity"] = 0,
	["backdrop.tint_intensity"] = 0.11,
	["brightness.ignore_mmids"] = {},
	["shell.disable_mipmaps"] = false,
	["shell.shared_gl_context"] = true,
	["shell.setup_wizard_enabled"] = true,
	["bar.order"] = { "top", "bottom", "right", "bar" },
}

local TEMPLATES = {
	{
		id = "nvim",
		fields = {
			enabled = true,
			input_path = "$XDG_CONFIG_HOME/noctalia/templates/nvim.lua",
			output_path = { "$XDG_STATE_HOME/nvim-noctalia.lua" },
			output_path_dynamic = "",
		},
		extra = { compare_to = "" },
	},
	{
		id = "seanime",
		fields = {
			enabled = true,
			input_path = "$XDG_CONFIG_HOME/noctalia/templates/palette.css",
			output_path = { "$XDG_STATE_HOME/noctalia/seanime/palette.css" },
		},
		extra = {},
	},
}

local function fixture(overrides)
	overrides = overrides or {}
	local state = { section = overrides.section or "plantillas", confirm = nil, error = nil, hasData = true }
	for key, value in pairs(overrides.state or {}) do state[key] = value end
	return {
		tr = noctalia.tr,
		theme = theme,
		tokens = tokens,
		layout = layout,
		kit = kit,
		model = noctaliaModel,
		data = overrides.data or { status = "ready" },
		values = overrides.values or VALUES,
		templates = overrides.templates or TEMPLATES,
		previous = overrides.previous or {},
		section = state.section,
		state = state,
		hasData = overrides.hasData ~= false,
		trailing = {},
		onBack = recorder("back"),
		onSection = recorder("section"),
		onRefresh = recorder("refresh"),
		onRetry = recorder("retry"),
		onAsk = recorder("ask"),
		onSet = recorder("set"),
		onConfirm = recorder("confirm"),
		onCancel = recorder("cancel"),
		onRevert = recorder("revert"),
		onNative = recorder("native"),
	}
end

local function render(C)
	captured.tree = { children = { page.header(C), page.body(C) } }
end

-- ── 1. estados: cargando, error y sin backend ──────────────────────────────

calls = {}
render(fixture({ data = { status = "loading" }, hasData = false }))
check("cargando muestra su titulo", hasText("noctalia.loading"))
check("cargando no dibuja filas", nodeByKey("nc:row:backdrop.enabled") == nil)

render(fixture({ data = { status = "error", message = "boom" } }))
check("el error muestra su titulo", hasText("noctalia.error.title"))
check("el error muestra el mensaje", hasText("boom"))
check("el error ofrece reintentar", nodeByKey("nc:retry") ~= nil)
nodeByKey("nc:retry").props.onClick()
check("reintentar sale por el callback", lastCall("retry") ~= nil)

-- ── 2. cabecera: cuatro secciones y volver ─────────────────────────────────

calls = {}
render(fixture({}))
check("la cabecera tiene las cuatro secciones", nodeByKey("nc:tab:plantillas") ~= nil
	and nodeByKey("nc:tab:backdrop") ~= nil
	and nodeByKey("nc:tab:brillo") ~= nil
	and nodeByKey("nc:tab:shell") ~= nil)
check("la cabecera tiene volver", nodeByKey("nc:back") ~= nil)
check("la cabecera tiene recargar", nodeByKey("nc:refresh") ~= nil)
nodeByKey("nc:tab:backdrop").props.onClick()
check("cambiar de seccion sale por el callback", lastCall("section") ~= nil
	and lastCall("section").args[1] == "backdrop")
nodeByKey("nc:back").props.onClick()
check("volver sale por el callback", lastCall("back") ~= nil)

-- ── 3. plantillas de usuario (G2) ──────────────────────────────────────────

calls = {}
render(fixture({ section = "plantillas" }))
check("la seccion de plantillas dibuja las dos plantillas", nodeByKey("nc:tpl:nvim") ~= nil
	and nodeByKey("nc:tpl:seanime") ~= nil)
check("la plantilla tiene su toggle de enabled", nodeByKey("nc:tpltoggle:nvim:enabled") ~= nil)
check("la plantilla tiene su input de input_path", nodeByKey("nc:tplinput:nvim:input_path") ~= nil)
check("la plantilla tiene su input de output_path", nodeByKey("nc:tplinput:nvim:output_path") ~= nil)
check("la plantilla muestra la nota", hasText("noctalia.note.plantillas"))

nodeByKey("nc:tplinput:nvim:input_path").props.onSubmit("/tmp/nvim.lua")
local set = lastCall("set")
check("editar una plantilla sale por onSet", set ~= nil)
check("la clave editada es la del campo", set.args[1] == "theme.templates.user.nvim.input_path", set and set.args[1])
check("el valor editado viaja", set.args[2] == "/tmp/nvim.lua", set and set.args[2])

nodeByKey("nc:tplinput:nvim:output_path").props.onSubmit("/a.lua, /b.lua")
local setLista = lastCall("set")
check("output_path viaja como lista", type(setLista.args[2]) == "table" and setLista.args[2][2] == "/b.lua", setLista.args[2])

nodeByKey("nc:tpltoggle:nvim:enabled").props.onChange(false)
check("el toggle de la plantilla escribe", lastCall("set") ~= nil and lastCall("set").args[2] == false)

-- Sin plantillas: la pagina avisa.
render(fixture({ templates = {} }))
check("sin plantillas avisa", hasText("noctalia.empty.templates"))

-- ── 4. fondo / backdrop (G1): solo lectura ────────────────────────────────

calls = {}
render(fixture({ section = "backdrop" }))
check("backdrop dibuja las tres filas", nodeByKey("nc:row:backdrop.enabled") ~= nil
	and nodeByKey("nc:row:backdrop.blur_intensity") ~= nil
	and nodeByKey("nc:row:backdrop.tint_intensity") ~= nil)
check("backdrop no ofrece toggle (es inerte en Umbriel)", nodeByKey("nc:toggle:backdrop.enabled") == nil)
check("backdrop no ofrece input", nodeByKey("nc:input:backdrop.blur_intensity") == nil)
check("backdrop muestra la nota del limite", hasText("noctalia.note.backdrop"))
check("backdrop no tiene enlace nativo", nodeByKey("nc:native:appearance") == nil)

-- ── 5. pantalla y brillo (G3) ─────────────────────────────────────────────

calls = {}
render(fixture({ section = "brillo" }))
check("brillo dibuja la fila de ignore_mmids", nodeByKey("nc:row:brightness.ignore_mmids") ~= nil)
check("brillo ofrece el input de la lista", nodeByKey("nc:input:brightness.ignore_mmids") ~= nil)
check("brillo muestra la nota", hasText("noctalia.note.brillo"))
check("brillo enlaza al panel nativo de servicios", nodeByKey("nc:native:services") ~= nil)
check("el enlace nativo vive en una fila propia", nodeByKey("nc:native-row:services") ~= nil)
nodeByKey("nc:native:services").props.onClick()
check("el enlace nativo sale por onNative", lastCall("native") ~= nil and lastCall("native").args[1] == "services")

nodeByKey("nc:input:brightness.ignore_mmids").props.onSubmit("eDP-1, DP-2")
local ask = lastCall("ask")
check("editar la lista sale por onAsk", ask ~= nil)
check("la lista editada viaja como tabla", type(ask.args[2]) == "table" and ask.args[2][1] == "eDP-1", ask.args[2])

-- ── 6. shell avanzado (G4): confirmacion ──────────────────────────────────

calls = {}
render(fixture({ section = "shell" }))
check("shell dibuja las cuatro filas", nodeByKey("nc:row:shell.disable_mipmaps") ~= nil
	and nodeByKey("nc:row:shell.shared_gl_context") ~= nil
	and nodeByKey("nc:row:shell.setup_wizard_enabled") ~= nil
	and nodeByKey("nc:row:bar.order") ~= nil)
check("shell ofrece los toggles", nodeByKey("nc:toggle:shell.disable_mipmaps") ~= nil
	and nodeByKey("nc:toggle:shell.shared_gl_context") ~= nil
	and nodeByKey("nc:toggle:shell.setup_wizard_enabled") ~= nil)
check("shell muestra la nota de los flags", hasText("noctalia.note.shell"))

-- Sin confirmacion pendiente no hay barra de confirmacion.
check("sin confirmacion no hay barra", nodeByKey("nc:confirm") == nil)
nodeByKey("nc:toggle:shell.disable_mipmaps").props.onChange(true)
check("un flag de G4 pide confirmacion", lastCall("ask") ~= nil and lastCall("ask").args[1] == "shell.disable_mipmaps")
check("un flag de G4 no escribe solo", lastCall("set") == nil)

-- Con la confirmacion pendiente aparece la barra.
calls = {}
render(fixture({ section = "shell", state = { confirm = { key = "shell.disable_mipmaps", value = true } } }))
check("la barra de confirmacion aparece", nodeByKey("nc:confirm") ~= nil)
check("la barra ofrece aplicar", nodeByKey("nc:confirm-ok") ~= nil)
check("la barra ofrece cancelar", nodeByKey("nc:confirm-cancel") ~= nil)
nodeByKey("nc:confirm-ok").props.onClick()
check("aplicar sale por onConfirm", lastCall("confirm") ~= nil)
nodeByKey("nc:confirm-cancel").props.onClick()
check("cancelar sale por onCancel", lastCall("cancel") ~= nil)

-- bar.order es una lista editable y pide confirmacion.
calls = {}
render(fixture({ section = "shell" }))
nodeByKey("nc:input:bar.order").props.onSubmit("bottom, top")
check("bar.order pide confirmacion", lastCall("ask") ~= nil and lastCall("ask").args[1] == "bar.order")

-- ── 7. deshacer ────────────────────────────────────────────────────────────

calls = {}
render(fixture({ section = "brillo", previous = { ["brightness.ignore_mmids"] = { "eDP-1" } } }))
check("con valor anterior hay boton de deshacer", nodeByKey("nc:revert:brightness.ignore_mmids") ~= nil)
nodeByKey("nc:revert:brightness.ignore_mmids").props.onClick()
check("deshacer sale por onRevert", lastCall("revert") ~= nil
	and lastCall("revert").args[1] == "brightness.ignore_mmids")

render(fixture({ section = "brillo", previous = {} }))
check("sin valor anterior no hay boton de deshacer", nodeByKey("nc:revert:brightness.ignore_mmids") == nil)

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
