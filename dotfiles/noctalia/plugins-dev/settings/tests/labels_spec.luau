--!nocheck
-- Spec del modulo puro de labels descriptivos (P8b): es/en, grupo padre,
-- fallback humanizado y que nunca se devuelva una clave con puntos.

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

check("label es de curve", labels.label("animation.border.curve", "es") == "Curva", labels.label("animation.border.curve", "es"))
check("label en de curve", labels.label("animation.border.curve", "en") == "Curve", labels.label("animation.border.curve", "en"))
check("grupo es de border", labels.group("animation.border.curve", "es") == "Borde", labels.group("animation.border.curve", "es"))
check("grupo en de border", labels.group("animation.border.curve", "en") == "Border", labels.group("animation.border.curve", "en"))
check("full es une grupo y campo", labels.full("animation.border.curve", "es") == "Borde · Curva", labels.full("animation.border.curve", "es"))
check("full en une grupo y campo", labels.full("animation.border.curve", "en") == "Border · Curve", labels.full("animation.border.curve", "en"))
check("duracion ms es", labels.label("animation.border.duration_ms", "es") == "Duración (ms)", labels.label("animation.border.duration_ms", "es"))
check("duracion ms en", labels.label("animation.border.duration_ms", "en") == "Duration (ms)", labels.label("animation.border.duration_ms", "en"))
check("color sin subgrupo", labels.group("colors.accent_primary", "es") == nil)
check("acento primario es", labels.label("colors.accent_primary", "es") == "Acento primario", labels.label("colors.accent_primary", "es"))
check("acento primario en", labels.label("colors.accent_primary", "en") == "Primary accent", labels.label("colors.accent_primary", "en"))
check("estilo de ventana", labels.label("animation.windows_in.style", "es") == "Estilo", labels.label("animation.windows_in.style", "es"))
check("grupo windows in es", labels.group("animation.windows_in.style", "es") == "Entrada de ventanas", labels.group("animation.windows_in.style", "es"))
check("plantilla device", labels.group("input.device[].accel_profile", "es") == "Dispositivo", labels.group("input.device[].accel_profile", "es"))
check("campo de plantilla", labels.label("input.device[].accel_profile", "es") == "Perfil de aceleración", labels.label("input.device[].accel_profile", "es"))
check("subgrupo profundo", labels.group("input.touchpad.gestures.four_finger.down", "es") == "Touchpad · Gestos · Cuatro dedos", labels.group("input.touchpad.gestures.four_finger.down", "es"))
check("fallback humaniza snake_case es", labels.label("general.unknown_segment_xyz", "es") == "Unknown segment xyz", labels.label("general.unknown_segment_xyz", "es"))
check("fallback humaniza snake_case en", labels.label("general.unknown_segment_xyz", "en") == "Unknown segment xyz")
check("fallback de plantilla generica", labels.label("window_rule[]", "es") == "Window rule", labels.label("window_rule[]", "es"))
check("segmento con [] se limpia", labels.segment("device[]", "es") == "Dispositivo", labels.segment("device[]", "es"))
check("id sin lang cae a en", labels.label("colors.accent_primary", nil) == "Primary accent", labels.label("colors.accent_primary", nil))

-- Nunca una clave con puntos como etiqueta principal.
local paths = {
	"animation.border.curve",
	"animation.windows_in.style",
	"colors.accent_primary",
	"input.touchpad.gestures.three_finger.up",
	"window_rule[].blur",
	"scratchpad[].layout.gap",
}
local dotted = 0
for _, path in ipairs(paths) do
	for _, lang in ipairs({ "es", "en" }) do
		local text = labels.label(path, lang)
		if text == "" or string.find(text, ".", 1, true) ~= nil then dotted += 1 end
	end
end
check("ninguna etiqueta principal tiene puntos", dotted == 0, dotted)

-- Descripciones.
check("descripcion de curva es", labels.description("animation.border.curve", "es") ~= nil)
check("descripcion de curva en", labels.description("animation.border.curve", "en") ~= nil)
check("descripcion de efecto", labels.description("animation.border.effect", "es") ~= nil)
check("descripcion de color", labels.description("colors.accent_primary", "es") ~= nil)
check("sin descripcion para bool", labels.description("animation.border.enabled", "es") == nil)
check("domainKey quita []", labels.domainKey("window_rule[]") == "umbriel.domain.window_rule", labels.domainKey("window_rule[]"))
check("domainKey normal", labels.domainKey("colors") == "umbriel.domain.colors")

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
