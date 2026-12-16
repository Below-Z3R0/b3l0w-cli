--!nocheck
-- Spec de borde del tema: getColor que devuelve nil, vacío, un no-string o
-- lanza; isDarkMode que falta o miente; alfa fuera de rango; y la garantía de
-- que text()/surface()/dim() siempre salen con un color usable.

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

local function es_hex(value: any): boolean
	return type(value) == "string" and string.match(value, "^#%x%x%x%x%x%x$") ~= nil
end

-- ── stub del host ──────────────────────────────────────────────────────

local palette: { [string]: any } = {}
local dark_mode: any = false
local explode_color = false
local explode_dark = false

noctalia = {
	getColor = function(name)
		if explode_color then
			error("host roto")
		end
		return palette[name]
	end,
	isDarkMode = function()
		if explode_dark then
			error("host roto")
		end
		return dark_mode
	end,
}

local function load(colors: { [string]: any }, dark: any)
	palette = colors
	dark_mode = dark
	explode_color = false
	explode_dark = false
end

local function acceso_ok(label: string)
	for _, nombre in ipairs({ "text", "muted", "dim", "surface", "background", "elevated", "chip", "raised", "border", "accent", "selected", "ok", "warn", "danger", "info", "errorContainer" }) do
		local value = theme[nombre]()
		check(type(value) == "string" and value ~= "", label .. ": theme." .. nombre .. "() devuelve una cadena no vacía")
	end
end

-- ── tema completo ──────────────────────────────────────────────────────

load({
	surface = "#FAF4EE",
	surface_variant = "#E6DDD6",
	surface_container = "#F2E9E1",
	surface_container_high = "#EDE1D9",
	surface_container_highest = "#E7D9D0",
	on_surface = "#575279",
	on_surface_variant = "#6E6A86",
	outline = "#9893A5",
	outline_variant = "#D5CAD6",
	primary = "#D7827E",
	primary_container = "#F3D9D7",
	secondary = "#56949F",
	tertiary = "#286983",
	error = "#B4637A",
	error_container = "#F5D9DE",
}, false)

eq(theme.text(), "#575279", "tema completo: text usa on_surface")
eq(theme.surface(), "#F2E9E1", "tema completo: surface usa surface_container")
eq(theme.dim(), "#D5CAD6", "tema completo: dim usa outline_variant, no outline")
eq(theme.muted(), "#6E6A86", "tema completo: muted usa on_surface_variant")
eq(theme.role(""), nil, "tema completo: rol vacío es nil")
eq(theme.role("no_existe"), nil, "tema completo: rol inexistente es nil")

-- ── getColor devuelve nil / vacío / basura ─────────────────────────────

load({}, false)
acceso_ok("sin roles en claro")
eq(theme.text(), "#000000", "sin roles en claro: texto oscuro")
eq(theme.surface(), "#FFFFFF", "sin roles en claro: superficie clara")
check(theme.muted() ~= theme.text(), "sin roles en claro: muted se distingue del texto")
check(theme.dim() ~= theme.text(), "sin roles en claro: dim se distingue del texto")

load({ on_surface = "", on_surface_variant = "", surface = "", surface_container = "", outline_variant = "" }, false)
acceso_ok("roles vacíos")
check(theme.text() ~= "", "roles vacíos: text no devuelve la cadena vacía")
check(es_hex(theme.text()), "roles vacíos: text sale como hex")
check(es_hex(theme.muted()), "roles vacíos: muted sale como hex")
check(es_hex(theme.dim()), "roles vacíos: dim sale como hex")

load({ on_surface = 123, on_surface_variant = {}, surface = true, surface_container = 0, outline_variant = 0 / 0 }, false)
acceso_ok("roles no-string")
check(es_hex(theme.text()), "roles no-string: text no usa el número")
check(es_hex(theme.surface()), "roles no-string: surface no usa el booleano")
eq(theme.role("surface"), nil, "roles no-string: role descarta lo que no es cadena")

explode_color = true
palette = {}
acceso_ok("getColor que lanza")
check(es_hex(theme.text()), "getColor que lanza: text cae a la tinta del modo")
check(es_hex(theme.surface()), "getColor que lanza: surface cae al papel del modo")
eq(theme.isDark(), false, "getColor que lanza no afecta a isDark")

-- ── isDarkMode ausente o mentiroso ─────────────────────────────────────

load({}, nil)
eq(theme.isDark(), false, "isDarkMode nil: asume claro")
eq(theme.text(), "#000000", "isDarkMode nil: texto oscuro")

load({}, "true")
eq(theme.isDark(), false, "isDarkMode string: no enciende el modo oscuro")
eq(theme.text(), "#000000", "isDarkMode string: texto oscuro igual")

load({}, 1)
eq(theme.isDark(), false, "isDarkMode número: no enciende el modo oscuro")

load({}, true)
eq(theme.isDark(), true, "isDarkMode true: modo oscuro")
eq(theme.text(), "#FFFFFF", "modo oscuro sin roles: texto claro")
eq(theme.surface(), "#000000", "modo oscuro sin roles: superficie oscura")
check(theme.text() ~= theme.surface(), "modo oscuro sin roles: hay contraste")

explode_dark = true
eq(theme.isDark(), false, "isDarkMode que lanza: asume claro")

-- ── alfa ───────────────────────────────────────────────────────────────

local function alfa_valida(value: string): boolean
	local numero = string.match(value, "^primary/(%d+%.%d%d)$")
	if numero == nil then
		return false
	end
	local n = tonumber(numero)
	return n ~= nil and n >= 0 and n <= 1
end

eq(theme.alpha("surface_container", 0.5), "surface_container/0.50", "alpha: dos decimales")
eq(theme.alpha("primary", 0), "primary/0.00", "alpha: 0 es el mínimo")
eq(theme.alpha("primary", 1), "primary/1.00", "alpha: 1 es el tope")
eq(theme.alpha("primary", -1), "primary/0.00", "alpha: negativo se recorta a 0")
eq(theme.alpha("primary", 2), "primary/1.00", "alpha: >1 se recorta a 1")
eq(theme.alpha("primary", 0.333), "primary/0.33", "alpha: redondea a dos decimales")
eq(theme.alpha("primary", 0.005), "primary/0.01", "alpha: redondea el medio centésimo hacia arriba")
eq(theme.alpha("", 0.5), "/0.50", "alpha: nombre vacío no rompe")

for _, valor in ipairs({ 0 / 0, 1 / 0, -1 / 0, 0.999, 1.001 }) do
	local salida = theme.alpha("primary", valor)
	check(alfa_valida(salida), "alpha: valor " .. tostring(valor) .. " queda dentro de 0..1 (" .. tostring(salida) .. ")")
end

-- ── paleta parcial ─────────────────────────────────────────────────────

load({ surface_container = "#F2E9E1", on_surface = "#575279" }, false)
eq(theme.surface(), "#F2E9E1", "paleta parcial: surface sale del rol")
eq(theme.text(), "#575279", "paleta parcial: text sale del rol")
check(es_hex(theme.muted()), "paleta parcial: muted se deriva como hex")
check(es_hex(theme.dim()), "paleta parcial: dim se deriva como hex")
check(theme.muted() ~= theme.text(), "paleta parcial: muted no repite el texto")

load({ surface = "#101010", on_surface = "#EEEEEE" }, true)
eq(theme.background(), "#101010", "paleta parcial oscura: background usa surface")
check(es_hex(theme.elevated()), "paleta parcial oscura: elevated se deriva como hex")

-- Nada de nombres de rol crudos ni literales fuera de la paleta derivada.
load({}, false)
for _, nombre in ipairs({ "text", "muted", "dim", "surface", "background", "border", "elevated", "chip", "raised" }) do
	local value = theme[nombre]()
	check(es_hex(value), "sin roles: theme." .. nombre .. "() devuelve un hex")
end

if #fallas > 0 then
	for _, falla in ipairs(fallas) do
		print("   FALLA " .. falla)
	end
	error(tostring(#fallas) .. " de " .. tostring(checks) .. " checks fallaron", 0)
end
print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  OK")
