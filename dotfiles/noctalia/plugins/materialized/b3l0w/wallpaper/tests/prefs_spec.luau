--!nocheck
-- Spec de prefs. El runner inlina prefs.luau; acá `noctalia.getConfig` devuelve
-- lo que cada caso necesita (o nil, o falla) para fijar los defaults.

local checks = 0

local function eq(actual: any, expected: any, label: string)
	checks += 1
	if actual ~= expected then
		error(label .. ": esperaba " .. tostring(expected) .. ", obture " .. tostring(actual), 2)
	end
end

local config: { [string]: any } = {}
local explota = false

noctalia = {
	getConfig = function(key)
		if explota then
			error("config rota")
		end
		return config[key]
	end,
}

-- ── sin configuración: defaults ───────────────────────────────────────

eq(prefs.density(), "cozy", "prefs: densidad cozy por defecto")
eq(prefs.show_label(), false, "prefs: sin etiqueta por defecto")
eq(prefs.panel_mode(), "compact", "prefs: panel compacto por defecto")
eq(prefs.animations(), true, "prefs: animaciones encendidas por defecto")

-- ── valores válidos ───────────────────────────────────────────────────

config = { density = "compact", show_label = true, panel_mode = "wide", animations = false }
eq(prefs.density(), "compact", "prefs: densidad compact")
eq(prefs.show_label(), true, "prefs: etiqueta encendida")
-- `wide` es el nombre viejo del setting; la forma vigente es `float`.
eq(prefs.panel_mode(), "float", "prefs: panel wide es alias de float")
eq(prefs.animations(), false, "prefs: animaciones apagadas")
config = { panel_mode = "float" }
eq(prefs.panel_mode(), "float", "prefs: panel float")

config = { density = "comfortable" }
eq(prefs.density(), "comfortable", "prefs: densidad comfortable")

-- ── valores inválidos: caen al default, no rompen ─────────────────────

config = { density = "spacious", show_label = "yes", panel_mode = "huge", animations = "no" }
eq(prefs.density(), "cozy", "prefs: densidad desconocida cae a cozy")
eq(prefs.show_label(), false, "prefs: una cadena no enciende la etiqueta")
eq(prefs.panel_mode(), "compact", "prefs: modo desconocido cae a compact")
eq(prefs.animations(), true, "prefs: un valor no booleano no apaga animaciones")

config = { panel_mode = "compact" }
eq(prefs.panel_mode(), "compact", "prefs: modo compact explícito")

-- ── host que falla ────────────────────────────────────────────────────

explota = true
eq(prefs.density(), "cozy", "prefs: getConfig que rompe no tumba la densidad")
eq(prefs.show_label(), false, "prefs: getConfig que rompe no tumba la etiqueta")
eq(prefs.panel_mode(), "compact", "prefs: getConfig que rompe no tumba el modo")
eq(prefs.animations(), true, "prefs: getConfig que rompe deja animaciones encendidas")

print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  OK")
