--!nocheck
-- Spec del modelo puro de los huecos de Noctalia (P1): secciones, allowlist
-- de claves, confirmacion de G4, parseo del bloque de plantillas de usuario y
-- codificacion de los valores para `b3l0w settings noctalia set`.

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

local M = noctaliaModel

-- ── 1. secciones ───────────────────────────────────────────────────────────

check("hay cuatro secciones", #M.SECTIONS == 4, #M.SECTIONS)
local ids = {}
for _, section in ipairs(M.SECTIONS) do ids[section.id] = true end
check("seccion plantillas", ids.plantillas == true)
check("seccion backdrop", ids.backdrop == true)
check("seccion brillo", ids.brillo == true)
check("seccion shell", ids.shell == true)
check("section() encuentra la seccion", M.section("shell").id == "shell")
check("section() de una seccion desconocida da nil", M.section("nope") == nil)
check("sectionIndex", M.sectionIndex("brillo") == 3, M.sectionIndex("brillo"))
check("sectionIndex de desconocida es 0", M.sectionIndex("nope") == 0)

-- ── 2. claves por seccion y allowlist ──────────────────────────────────────

local backdrop = M.keysFor("backdrop")
check("backdrop tiene tres claves", #backdrop == 3, #backdrop)
check("la seccion brillo tiene una clave", #M.keysFor("brillo") == 1)
check("la seccion shell tiene cuatro claves", #M.keysFor("shell") == 4, #M.keysFor("shell"))
check("la seccion plantillas no tiene claves fijas", #M.keysFor("plantillas") == 0)

check("backdrop.enabled es de solo lectura", M.isWritableKey("backdrop.enabled") == false)
check("backdrop.blur_intensity es de solo lectura", M.isWritableKey("backdrop.blur_intensity") == false)
check("brightness.ignore_mmids se escribe", M.isWritableKey("brightness.ignore_mmids") == true)
check("shell.disable_mipmaps se escribe", M.isWritableKey("shell.disable_mipmaps") == true)
check("bar.order se escribe", M.isWritableKey("bar.order") == true)
check("una clave desconocida no se escribe", M.isWritableKey("wallpaper.enabled") == false)
check("una clave de plantilla se escribe", M.isWritableKey("theme.templates.user.nvim.input_path") == true)
check("un campo de plantilla desconocido no se escribe", M.isWritableKey("theme.templates.user.nvim.requires_path") == false)
check("una clave de plantilla sin id no se escribe", M.isWritableKey("theme.templates.user.") == false)

-- G4 pide confirmacion; el resto no.
check("G4 pide confirmacion (mipmaps)", M.requiresConfirm("shell.disable_mipmaps") == true)
check("G4 pide confirmacion (gl context)", M.requiresConfirm("shell.shared_gl_context") == true)
check("G4 pide confirmacion (wizard)", M.requiresConfirm("shell.setup_wizard_enabled") == true)
check("G4 pide confirmacion (bar.order)", M.requiresConfirm("bar.order") == true)
check("brightness no pide confirmacion", M.requiresConfirm("brightness.ignore_mmids") == false)
check("backdrop no pide confirmacion", M.requiresConfirm("backdrop.enabled") == false)
check("una plantilla no pide confirmacion", M.requiresConfirm("theme.templates.user.nvim.enabled") == false)

check("kindOf de una clave fija", M.kindOf("backdrop.enabled") == "bool")
check("kindOf de una lista", M.kindOf("bar.order") == "list")
check("kindOf de un float", M.kindOf("backdrop.tint_intensity") == "float")
check("kindOf de un campo de plantilla", M.kindOf("theme.templates.user.nvim.output_path") == "list")
check("kindOf de una clave desconocida da nil", M.kindOf("nope.nope") == nil)

local id, field = M.splitTemplateKey("theme.templates.user.nvim.input_path")
check("splitTemplateKey separa id", id == "nvim", id)
check("splitTemplateKey separa campo", field == "input_path", field)
check("splitTemplateKey de una clave normal da nil", M.splitTemplateKey("bar.order") == nil)

-- ── 3. lectura de una lista ────────────────────────────────────────────────

local lista = M.parseList({ "eDP-1", "DP-2" })
check("parseList de una tabla JSON", #lista == 2 and lista[1] == "eDP-1" and lista[2] == "DP-2")
local listaToml = M.parseList("[ 'top', 'bottom', 'right', 'bar' ]")
check("parseList de un texto TOML", #listaToml == 4 and listaToml[1] == "top" and listaToml[4] == "bar", #listaToml)
check("parseList de un texto que no es lista", #M.parseList("top") == 0)
check("parseList de nil", #M.parseList(nil) == 0)

local split = M.splitList(" eDP-1 , DP-2 ,")
check("splitList separa por comas", #split == 2 and split[1] == "eDP-1" and split[2] == "DP-2", #split)
check("splitList de un texto vacio", #M.splitList("") == 0)
check("joinList", M.joinList({ "a", "b" }) == "a, b")

-- ── 4. parseo del bloque de plantillas de usuario ──────────────────────────
--
-- Medido con `b3l0w settings noctalia get theme.templates.user` (Noctalia
-- 5.7.0): el bloque llega como texto TOML con headers RELATIVOS.

local bloque = "[nvim]\n"
	.. "compare_to = ''\n"
	.. "enabled = true\n"
	.. "hook_async = true\n"
	.. "index = 0\n"
	.. "input_path = '$XDG_CONFIG_HOME/noctalia/templates/nvim.lua'\n"
	.. "output_path = [ '$XDG_STATE_HOME/nvim-noctalia.lua' ]\n"
	.. "output_path_dynamic = ''\n"
	.. "post_action = ''\n"
	.. "requires_path = ''\n"
	.. "\n[seanime]\n"
	.. "enabled = true\n"
	.. "input_path = '$XDG_CONFIG_HOME/noctalia/templates/palette.css'\n"
	.. "output_path = [ '$XDG_STATE_HOME/noctalia/seanime/palette.css' ]\n"

local plantillas = M.parseTemplates(bloque)
check("parseTemplates ve dos plantillas", #plantillas == 2, #plantillas)
check("la primera plantilla es nvim", plantillas[1].id == "nvim", plantillas[1] and plantillas[1].id)
check("la segunda plantilla es seanime", plantillas[2].id == "seanime")
check("enabled de nvim", plantillas[1].fields.enabled == true)
check("input_path de nvim", plantillas[1].fields.input_path == "$XDG_CONFIG_HOME/noctalia/templates/nvim.lua", plantillas[1].fields.input_path)
check("output_path de nvim es una lista", type(plantillas[1].fields.output_path) == "table" and plantillas[1].fields.output_path[1] == "$XDG_STATE_HOME/nvim-noctalia.lua")
check("output_path_dynamic vacio", plantillas[1].fields.output_path_dynamic == "")
check("una clave desconocida queda en extra", plantillas[1].extra.compare_to == "", plantillas[1].extra.compare_to)
check("requires_path queda en extra", plantillas[1].extra.requires_path == "")
check("index queda en extra", plantillas[1].extra.index == 0)
check("no se inventa enabled si no esta", plantillas[2].fields.enabled == true)

-- Headers completos (un bloque con `theme.templates.user.`).
local absoluto = "[theme.templates.user.nvim]\nenabled = false\ninput_path = '/x.lua'\n"
local parsedAbs = M.parseTemplates(absoluto)
check("parseTemplates acepta headers completos", #parsedAbs == 1 and parsedAbs[1].id == "nvim", #parsedAbs)
check("enabled false se parsea", parsedAbs[1].fields.enabled == false)

-- Subtabla de modos.
local conModos = "[nvim]\nenabled = true\n\n[nvim.input_path_modes]\ndark = '/d.lua'\nlight = '/l.lua'\n"
local parsedModos = M.parseTemplates(conModos)
check("input_path_modes.dark se parsea", parsedModos[1].fields["input_path_modes.dark"] == "/d.lua", parsedModos[1].fields["input_path_modes.dark"])
check("input_path_modes.light se parsea", parsedModos[1].fields["input_path_modes.light"] == "/l.lua")
check("parseTemplates de un numero", #M.parseTemplates("") == 0)
check("parseTemplates de nil", #M.parseTemplates(nil) == 0)

-- ── 5. codificacion de los valores ─────────────────────────────────────────

check("encodeValue bool true", M.encodeValue("bool", true) == "true")
check("encodeValue bool false", M.encodeValue("bool", false) == "false")
check("encodeValue bool de un no-bool da nil", M.encodeValue("bool", "x") == nil)
check("encodeValue float", M.encodeValue("float", 0.25) == "0.25")
check("encodeValue float de un texto", M.encodeValue("float", "x") == nil)
check("encodeValue lista", M.encodeValue("list", { "a", "b" }) == '["a","b"]', M.encodeValue("list", { "a", "b" }))
check("encodeValue lista vacia", M.encodeValue("list", {}) == "[]")
check("encodeValue lista de un no-lista da nil", M.encodeValue("list", 5) == nil)
-- Un string viaja como literal TOML entrecomillado: el backend lo pasa tal
-- cual al `config-set`, que lo parsea como TOML.
check("encodeValue string", M.encodeValue("string", "/x/y.lua") == '"\\"/x/y.lua\\""', M.encodeValue("string", "/x/y.lua"))
check("encodeValue string con comillas", M.encodeValue("string", 'a"b') == '"\\"a\\\\\\"b\\""', M.encodeValue("string", 'a"b'))
check("encodeValue string de un numero da nil", M.encodeValue("string", 5) == nil)

-- ── 6. lectura del export ──────────────────────────────────────────────────

local doc = {
	backdrop = { enabled = false, blur_intensity = 0, tint_intensity = 0.11 },
	brightness = { ignore_mmids = {} },
	bar = { order = { "top", "bottom" } },
	shell = { disable_mipmaps = false, shared_gl_context = true },
}
check("exportValue de una clave anidada", M.exportValue(doc, "backdrop.enabled") == false)
check("exportValue de un float", M.exportValue(doc, "backdrop.tint_intensity") == 0.11)
check("exportValue de una lista", type(M.exportValue(doc, "bar.order")) == "table")
check("exportValue de una clave ausente da nil", M.exportValue(doc, "shell.nope") == nil)
check("exportValue de un documento invalido da nil", M.exportValue(nil, "backdrop.enabled") == nil)

check("displayValue de un bool", M.displayValue({ kind = "bool" }, true) == "true")
check("displayValue de una lista", M.displayValue({ kind = "list" }, { "a", "b" }) == "a, b")
check("displayValue de una lista vacia", M.displayValue({ kind = "list" }, {}) == "—")
check("displayValue de nil", M.displayValue({ kind = "bool" }, nil) == "—")

check("fixedKeys trae las ocho claves", #M.fixedKeys() == 8, #M.fixedKeys())

-- P8g: `bar.order` se valida contra el inventario de barras.
local okBar, badBar = M.validateBarOrder({ "bar", "top", "bottom" })
check("validateBarOrder acepta barras conocidas", okBar == true and badBar == nil)
local okBad, badName = M.validateBarOrder({ "bar", "izquierda" })
check("validateBarOrder rechaza una barra desconocida", okBad == false and badName == "izquierda", badName)
local okDup, dupName = M.validateBarOrder({ "top", "top" })
check("validateBarOrder rechaza duplicados", okDup == false and dupName == "top")
local okEmpty = M.validateBarOrder({})
check("validateBarOrder rechaza una lista vacia", okEmpty == false)

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
