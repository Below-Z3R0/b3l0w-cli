--!nocheck
-- Spec del tema. El runner inlina theme.luau; acá `noctalia.getColor` devuelve
-- roles de un tema claro, de uno oscuro o ninguno, según el caso.

local checks = 0

local function eq(actual: any, expected: any, label: string)
	checks += 1
	if actual ~= expected then
		error(label .. ": esperaba " .. tostring(expected) .. ", obtuve " .. tostring(actual), 2)
	end
end

local function ok(condition: boolean, label: string)
	checks += 1
	if not condition then
		error(label, 2)
	end
end

-- ── stub del host ──────────────────────────────────────────────────────

local palette: { [string]: string } = {}
local is_dark = false

noctalia = {
	getColor = function(name)
		return palette[name]
	end,
	isDarkMode = function()
		return is_dark
	end,
}

local function load(colors: { [string]: string }, dark_mode: boolean)
	palette = colors
	is_dark = dark_mode
end

-- ── tema claro con todos los roles ────────────────────────────────────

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

eq(theme.text(), "#575279", "tema claro: text usa on_surface")
eq(theme.surface(), "#F2E9E1", "tema claro: surface usa surface_container")
eq(theme.background(), "#FAF4EE", "tema claro: background usa surface")
eq(theme.muted(), "#6E6A86", "tema claro: muted usa on_surface_variant")
eq(theme.dim(), "#D5CAD6", "tema claro: dim usa outline_variant (F2-03)")
ok(theme.dim() ~= "#9893A5", "tema claro: dim no cae a outline")
eq(theme.elevated(), "#EDE1D9", "tema claro: elevated usa surface_container_high")
eq(theme.chip(), "#EDE1D9", "tema claro: chip usa surface_container_high")
eq(theme.raised(), "#E7D9D0", "tema claro: raised usa surface_container_highest")
eq(theme.border(), "#D5CAD6", "tema claro: border usa outline_variant")
eq(theme.accent(), "#D7827E", "tema claro: accent usa primary")
eq(theme.selected(), "#F3D9D7", "tema claro: selected usa primary_container")
eq(theme.ok(), "#D7827E", "tema claro: ok usa primary")
eq(theme.warn(), "#286983", "tema claro: warn usa tertiary")
eq(theme.danger(), "#B4637A", "tema claro: danger usa error")
eq(theme.info(), "#56949F", "tema claro: info usa secondary")
eq(theme.errorContainer(), "#F5D9DE", "tema claro: errorContainer usa error_container")
eq(theme.isDark(), false, "tema claro: isDark false")
eq(theme.role("primary"), "#D7827E", "tema claro: role devuelve el rol pedido")
eq(theme.role("no_existe"), nil, "tema claro: role inexistente es nil")

-- ── tema oscuro con los mismos nombres ────────────────────────────────

load({
	surface = "#16130F",
	surface_container = "#241F1A",
	on_surface = "#EDE1D9",
	on_surface_variant = "#C9BFB7",
	outline = "#7A736C",
	outline_variant = "#4A433C",
	primary = "#E8A49F",
	secondary = "#6FB3BD",
	tertiary = "#89A8D8",
	error = "#F0A0B0",
}, true)

eq(theme.text(), "#EDE1D9", "tema oscuro: text usa on_surface")
eq(theme.surface(), "#241F1A", "tema oscuro: surface usa surface_container")
eq(theme.muted(), "#C9BFB7", "tema oscuro: muted usa on_surface_variant")
eq(theme.dim(), "#4A433C", "tema oscuro: dim usa outline_variant")
eq(theme.isDark(), true, "tema oscuro: isDark true")

-- ── alfa sobre roles ──────────────────────────────────────────────────

eq(theme.alpha("surface_container", 0.5), "surface_container/0.50", "alpha: dos decimales")
eq(theme.alpha("primary", 1), "primary/1.00", "alpha: tope 1")
eq(theme.alpha("primary", 2), "primary/1.00", "alpha: recorta por arriba")
eq(theme.alpha("primary", -1), "primary/0.00", "alpha: recorta por abajo")
eq(theme.alpha("primary", 0.333), "primary/0.33", "alpha: redondea")

-- ── tema sin roles: el polo lo elige isDarkMode ───────────────────────

load({}, false)
eq(theme.text(), "#000000", "sin roles en claro: texto oscuro (F2-04)")
eq(theme.surface(), "#FFFFFF", "sin roles en claro: superficie clara")
ok(theme.text() ~= "#FFFFFF", "sin roles en claro: no hay blanco fijo")
ok(theme.surface() ~= "#808080", "sin roles en claro: no hay gris fijo")
eq(theme.background(), "#FFFFFF", "sin roles en claro: background sigue a la superficie")
eq(theme.isDark(), false, "sin roles en claro: isDark false")

load({}, true)
eq(theme.text(), "#FFFFFF", "sin roles en oscuro: texto claro")
eq(theme.surface(), "#000000", "sin roles en oscuro: superficie oscura")
eq(theme.background(), "#000000", "sin roles en oscuro: background sigue a la superficie")
ok(theme.text() ~= "#000000", "sin roles en oscuro: no hereda la tinta del modo claro")

-- Sin `on_surface` pero con `on_surface_variant`: el texto no salta al extremo.
load({ on_surface_variant = "#6E6A86", surface_container = "#F2E9E1" }, false)
eq(theme.text(), "#6E6A86", "sin on_surface: cae a on_surface_variant antes que al hex")
eq(theme.muted(), "#6E6A86", "sin on_surface: muted sigue al rol")

-- Host viejo sin `isDarkMode`: no rompe y asume claro.
load({}, false)
noctalia.isDarkMode = nil
eq(theme.isDark(), false, "sin isDarkMode: asume claro")
eq(theme.text(), "#000000", "sin isDarkMode: texto oscuro igual")

print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  OK")
