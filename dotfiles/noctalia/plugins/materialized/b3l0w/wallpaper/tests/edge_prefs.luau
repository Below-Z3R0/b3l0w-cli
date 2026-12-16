--!nocheck
-- Spec de borde de prefs: host sin `getConfig`, config que lanza, valores de
-- tipo equivocado y ausencia total de configuración. Todo debe caer al default
-- declarado sin tumbar el render.

local checks = 0
local fallas: { string } = {}

local function check(condition: boolean, label: string)
	checks += 1
	if not condition then
		fallas[#fallas + 1] = label
	end
end

local function eq(actual: any, expected: any, label: string)
	checks += 1
	if actual ~= expected then
		fallas[#fallas + 1] = label .. " (esperaba " .. tostring(expected) .. ", obtuve " .. tostring(actual) .. ")"
	end
end

-- ── stub del host ──────────────────────────────────────────────────────

local config: { [string]: any } = {}
local modo = "ok"

noctalia = {
	getConfig = function(key)
		if modo == "throw" then
			error("config rota")
		elseif modo == "ausente" then
			noctalia.getConfig = nil
			error("sin getConfig")
		end
		return config[key]
	end,
}

local function load(values: { [string]: any })
	config = values
	modo = "ok"
end

local function defaults_ok(label: string)
	eq(prefs.density(), "cozy", label .. ": densidad cozy")
	eq(prefs.show_label(), false, label .. ": sin etiqueta")
	eq(prefs.panel_mode(), "compact", label .. ": panel compacto")
	eq(prefs.animations(), true, label .. ": animaciones encendidas")
end

-- ── sin configuración ──────────────────────────────────────────────────

load({})
defaults_ok("sin config")
eq(type(prefs.density()), "string", "sin config: density es string")
eq(type(prefs.show_label()), "boolean", "sin config: show_label es boolean")
eq(type(prefs.panel_mode()), "string", "sin config: panel_mode es string")
eq(type(prefs.animations()), "boolean", "sin config: animations es boolean")

-- ── valores válidos ────────────────────────────────────────────────────

load({ density = "compact", show_label = true, panel_mode = "wide", animations = false })
eq(prefs.density(), "compact", "config: densidad compact")
eq(prefs.show_label(), true, "config: etiqueta encendida")
eq(prefs.panel_mode(), "float", "config: panel wide es alias de float")
eq(prefs.animations(), false, "config: animaciones apagadas")
load({ panel_mode = "float" })
eq(prefs.panel_mode(), "float", "config: panel float")

load({ density = "comfortable", show_label = false, panel_mode = "compact", animations = true })
eq(prefs.density(), "comfortable", "config: densidad comfortable")
eq(prefs.show_label(), false, "config: etiqueta apagada explícita")
eq(prefs.panel_mode(), "compact", "config: panel compact explícito")
eq(prefs.animations(), true, "config: animaciones encendidas explícitas")

-- ── tipos equivocados ──────────────────────────────────────────────────

load({ density = 3, show_label = 1, panel_mode = false, animations = 0 })
eq(prefs.density(), "cozy", "tipos: densidad numérica cae a cozy")
eq(prefs.show_label(), false, "tipos: show_label 1 no enciende")
eq(prefs.panel_mode(), "compact", "tipos: panel_mode false cae a compact")
eq(prefs.animations(), true, "tipos: animations 0 no apaga")

load({ density = {}, show_label = {}, panel_mode = {}, animations = {} })
defaults_ok("tipos: tablas")

load({ density = "COZY", show_label = "true", panel_mode = "WIDE", animations = "false" })
eq(prefs.density(), "cozy", "tipos: mayúsculas no son compact/comfortable")
eq(prefs.show_label(), false, "tipos: \\\"true\\\" no es true")
eq(prefs.panel_mode(), "compact", "tipos: \\\"WIDE\\\" no es wide")
eq(prefs.animations(), true, "tipos: \\\"false\\\" no apaga animaciones")

load({ density = "cozy", panel_mode = "compact", animations = true })
eq(prefs.density(), "cozy", "tipos: cozy explícito")
eq(prefs.panel_mode(), "compact", "tipos: compact explícito")
eq(prefs.animations(), true, "tipos: true explícito")

-- ── host que falla ─────────────────────────────────────────────────────

load({ density = "compact" })
modo = "throw"
defaults_ok("getConfig que lanza")
eq(type(prefs.density()), "string", "getConfig que lanza: devuelve string")

-- Host sin `getConfig` (API vieja): el pcall tiene que absorber el nil-call.
modo = "ok"
config = {}
noctalia.getConfig = nil
defaults_ok("host sin getConfig")

if #fallas > 0 then
	for _, falla in ipairs(fallas) do
		print("   FALLA " .. falla)
	end
	error(tostring(#fallas) .. " de " .. tostring(checks) .. " checks fallaron", 0)
end
print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  OK")
