--!nocheck
-- Spec del design system: tokens, theme, prefs, layout y ui.
--
-- El runner inlina los módulos y el stub del host antes de este archivo, así
-- que acá los módulos son locales (tokens, keys, theme, prefs, layout, size,
-- store, kit) y `ui`/`noctalia` son los globales del stub.

local checks = 0
local failures = 0

local function fail(label, detail)
	failures += 1
	print("FALLA: " .. label .. (detail and (": " .. detail) or ""))
end

local function eq(actual, expected, label)
	checks += 1
	if actual ~= expected then
		fail(label, "esperaba " .. tostring(expected) .. ", obtuve " .. tostring(actual))
	end
end

local function ok(condition, label)
	checks += 1
	if not condition then
		fail(label, nil)
	end
end

-- ── tokens: la escala única ──────────────────────────────────────────────

eq(tokens.space.none, 0, "tokens: space.none")
eq(tokens.space.xs, 4, "tokens: space.xs")
eq(tokens.space.sm, 6, "tokens: space.sm")
eq(tokens.space.md, 8, "tokens: space.md")
eq(tokens.space.lg, 12, "tokens: space.lg")
eq(tokens.space.xl, 16, "tokens: space.xl")
eq(tokens.space.xxl, 24, "tokens: space.xxl")
eq(tokens.radius.sm, 6, "tokens: radius.sm")
eq(tokens.radius.md, 8, "tokens: radius.md")
eq(tokens.radius.lg, 10, "tokens: radius.lg")
eq(tokens.radius.xl, 12, "tokens: radius.xl")
eq(tokens.radius.pill, 999, "tokens: radius.pill")
eq(tokens.font.micro, 10, "tokens: font.micro")
eq(tokens.font.small, 11, "tokens: font.small")
eq(tokens.font.body, 12, "tokens: font.body")
eq(tokens.font.label, 13, "tokens: font.label")
eq(tokens.font.title, 16, "tokens: font.title")
eq(tokens.font.hero, 20, "tokens: font.hero")
eq(tokens.icon.xs, 12, "tokens: icon.xs")
eq(tokens.icon.sm, 14, "tokens: icon.sm")
eq(tokens.icon.md, 16, "tokens: icon.md")
eq(tokens.icon.lg, 20, "tokens: icon.lg")
eq(tokens.icon.xl, 24, "tokens: icon.xl")
eq(tokens.row.compact, 48, "tokens: row.compact")
eq(tokens.row.cozy, 56, "tokens: row.cozy")
eq(tokens.row.comfortable, 64, "tokens: row.comfortable")
eq(tokens.layout.panelPadding, 6, "tokens: layout.panelPadding")
eq(tokens.layout.gap, 4, "tokens: layout.gap")
eq(tokens.layout.cardGap, 6, "tokens: layout.cardGap")
eq(tokens.layout.cardPaddingH, 10, "tokens: layout.cardPaddingH")
eq(tokens.layout.cardPaddingV, 8, "tokens: layout.cardPaddingV")
eq(tokens.layout.headerH, 32, "tokens: layout.headerH")
eq(tokens.layout.tabsH, 30, "tokens: layout.tabsH")
eq(tokens.layout.chipsH, 24, "tokens: layout.chipsH")
eq(tokens.layout.footerH, 24, "tokens: layout.footerH")
eq(tokens.layout.peersHeadH, 26, "tokens: layout.peersHeadH")
eq(tokens.layout.columnGap, 12, "tokens: layout.columnGap")
eq(tokens.layout.columnHeadH, 22, "tokens: layout.columnHeadH")
eq(tokens.layout.hostInset, 12, "tokens: layout.hostInset")
eq(tokens.layout.prefsLabelW, 150, "tokens: layout.prefsLabelW")
eq(tokens.layout.prefsValueW, 96, "tokens: layout.prefsValueW")
eq(tokens.layout.headerTitleW, 96, "tokens: layout.headerTitleW")
eq(tokens.layout.headerActionsW, 132, "tokens: layout.headerActionsW")

-- ── keys: la identidad y las claves de estado ───────────────────────────

eq(keys.id, "b3l0w/net", "keys: id")
eq(keys.panel, "b3l0w/net:panel", "keys: panel")
eq(keys.float, "b3l0w/net:float", "keys: float")
eq(keys.state, "b3l0w_net_state", "keys: state")
eq(keys.status, "b3l0w_net_status", "keys: status")
eq(keys.request, "b3l0w_net_request", "keys: request")
eq(keys.screen, "b3l0w_net_screen", "keys: screen")
eq(keys.netcheck, "b3l0w_net_netcheck", "keys: netcheck")
eq(keys.ping, "b3l0w_net_ping", "keys: ping")
eq(keys.exit_nodes, "b3l0w_net_exit_nodes", "keys: exit_nodes")
eq(keys.snapshot_file, "snapshot.json", "keys: snapshot_file")
eq(keys.snapshot_version, 1, "keys: snapshot_version")

-- ── theme: los roles del tema activo ───────────────────────────────────

local palette = {}
local dark = false

noctalia.getColor = function(name)
	return palette[name]
end
noctalia.isDarkMode = function()
	return dark
end

palette = {
	surface = "#FAF4EE",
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
}
dark = false

-- El contrato del tema, en una línea: los roles de TEXTO se ajustan contra
-- la superficie donde se dibujan (4.5 texto, 3.5 terciario) y las
-- SUPERFICIES devuelven el rol crudo del host.
--
-- El hex exacto dejó de ser el contrato: lo que importa es que el texto se
-- lea, y un hex crudo con el tema del host cambiaba la paleta entera. Por
-- eso el spec mide RATIOS y no compara colores literales.
local ROLES_TEXTO = { "text", "muted", "ok", "warn", "danger", "info" }

local function checkTextos(label: string)
	for _, role in ipairs(ROLES_TEXTO) do
		ok(type(theme[role]) == "function", label .. ": " .. role .. " existe en la API")
		local value = theme[role]()
		ok(type(value) == "string" and #value == 7, label .. ": " .. role .. " devuelve un color")
		ok(
			theme.contrast(value, theme.textSurface()) >= theme.CONTRAST_TEXT,
			label .. ": " .. role .. " pasa 4.5 contra la superficie donde se dibuja"
		)
		ok(
			theme.contrast(value, theme.surface()) >= theme.CONTRAST_TEXT,
			label .. ": " .. role .. " pasa 4.5 contra la card"
		)
	end
	ok(type(theme.dim) == "function", label .. ": dim existe en la API")
	ok(
		theme.contrast(theme.dim(), theme.textSurface()) >= theme.CONTRAST_DIM,
		label .. ": dim pasa 3.5 contra la superficie donde se dibuja"
	)
	ok(
		theme.contrast(theme.dim(), theme.surface()) >= theme.CONTRAST_DIM,
		label .. ": dim pasa 3.5 contra la card"
	)
end

-- El matiz de un color (0-360): un semántico tiene que seguir siendo el rol
-- del palette (mismo tono) aunque el ajuste lo haya oscurecido.
local function hue(hex: string): number
	local r = tonumber(hex:sub(2, 3), 16) or 0
	local g = tonumber(hex:sub(4, 5), 16) or 0
	local b = tonumber(hex:sub(6, 7), 16) or 0
	local max, min = math.max(r, g, b), math.min(r, g, b)
	local delta = max - min
	if delta == 0 then
		return 0
	end
	local h
	if max == r then
		h = 60 * ((g - b) / delta)
	elseif max == g then
		h = 60 * (2 + (b - r) / delta)
	else
		h = 60 * (4 + (r - g) / delta)
	end
	if h < 0 then
		h = h + 360
	end
	return h
end

-- El semántico conserva el matiz del rol del palette.
local function checkMatiz(label: string, origen: string, rol: string)
	local delta = math.abs(hue(theme[rol]()) - hue(origen))
	if delta > 180 then
		delta = 360 - delta
	end
	ok(delta <= 10, label .. ": " .. rol .. " conserva el matiz del rol del palette")
end

checkTextos("light")
checkMatiz("light", palette.primary, "ok")
checkMatiz("light", palette.tertiary, "warn")
checkMatiz("light", palette.error, "danger")
checkMatiz("light", palette.secondary, "info")

-- Las superficies: el rol CRUDO del host, sin ajustar.
eq(theme.surface(), "#F2E9E1", "theme: surface usa surface_container")
eq(theme.chip(), "#EDE1D9", "theme: chip usa surface_container_high")
eq(theme.raised(), "#E7D9D0", "theme: raised usa surface_container_highest")
eq(theme.border(), "#D5CAD6", "theme: border usa outline_variant")
eq(theme.accent(), "#D7827E", "theme: accent usa primary")
eq(theme.selected(), "#F3D9D7", "theme: selected usa primary_container")
eq(theme.errorContainer(), "#F5D9DE", "theme: errorContainer usa error_container")
eq(theme.background(), "#FAF4EE", "theme: background usa surface")
eq(theme.isDark(), false, "theme: isDark respeta al host")

-- El mismo contrato con la paleta OSCURA del host: la paleta cambia, el
-- contrato no. Es el caso que faltaba y el que dejó la regresión pasar.
palette = {
	surface = "#191724",
	surface_container = "#1F1D2E",
	surface_container_high = "#26233A",
	surface_container_highest = "#302C42",
	on_surface = "#E0DEF4",
	on_surface_variant = "#908CAA",
	outline = "#6E6A86",
	outline_variant = "#403D52",
	primary = "#EBBCBA",
	primary_container = "#40363F",
	secondary = "#9CCFD8",
	tertiary = "#31748F",
	error = "#EB6F92",
	error_container = "#3F2F3C",
}
dark = true

eq(theme.isDark(), true, "theme: isDark sigue al host en oscuro")
checkTextos("dark")
checkMatiz("dark", palette.primary, "ok")
checkMatiz("dark", palette.tertiary, "warn")
checkMatiz("dark", palette.error, "danger")
checkMatiz("dark", palette.secondary, "info")

eq(theme.surface(), "#1F1D2E", "theme oscuro: surface usa surface_container")
eq(theme.chip(), "#26233A", "theme oscuro: chip usa surface_container_high")
eq(theme.raised(), "#302C42", "theme oscuro: raised usa surface_container_highest")
eq(theme.border(), "#403D52", "theme oscuro: border usa outline_variant")
eq(theme.accent(), "#EBBCBA", "theme oscuro: accent usa primary")
eq(theme.selected(), "#40363F", "theme oscuro: selected usa primary_container")
eq(theme.errorContainer(), "#3F2F3C", "theme oscuro: errorContainer usa error_container")
eq(theme.background(), "#191724", "theme oscuro: background usa surface")

-- Sin roles: los fallbacks son los del módulo, no un hex de otro tema.
palette = {}
dark = false

eq(theme.alpha("surface_container", 0.5), "surface_container/0.50", "theme: alpha con dos decimales")
eq(theme.alpha("primary", 2), "primary/1.00", "theme: alpha recortado por arriba")
eq(theme.alpha("primary", -1), "primary/0.00", "theme: alpha recortado por abajo")
eq(theme.alpha("primary", 0.333), "primary/0.33", "theme: alpha redondea")

-- Sin roles: los fallbacks son los del módulo, no un hex de otro tema.
palette = {}
eq(theme.text(), "#575279", "theme: sin roles, text cae al fallback del módulo")
eq(theme.surface(), "#F2E9E1", "theme: sin roles, surface cae al fallback del módulo")
eq(theme.background(), "#F2E9E1", "theme: sin roles, background sigue a la superficie")
ok(theme.dim() ~= nil, "theme: sin roles, dim sigue devolviendo un color")
-- Sin roles el contrato sigue valiendo: los fallbacks se ajustan igual.
checkTextos("sin roles")

-- ── prefs: los lectores ─────────────────────────────────────────────────

local config = {}

noctalia.getConfig = function(key)
	return config[key]
end

config = {}
eq(prefs.showLabel(), false, "prefs: showLabel apagado por defecto")
eq(prefs.panelMode(), "compact", "prefs: panelMode compacto por defecto")
eq(prefs.panelId(), "b3l0w/net:panel", "prefs: panelId compacto por defecto")
eq(prefs.density(), "cozy", "prefs: density cómoda por defecto")
eq(prefs.animations(), true, "prefs: animations prendido por defecto")
eq(prefs.glyph(), "wifi", "prefs: glyph wifi por defecto")
eq(prefs.refreshSeconds(), 20, "prefs: refreshSeconds 20 por defecto")
eq(prefs.hideWhenOffline(), false, "prefs: hideWhenOffline apagado por defecto")

-- La API vieja (snake_case) sigue igual: no la rompe el superconjunto.
eq(prefs.show_label(), true, "prefs: show_label conserva su default viejo")
eq(prefs.panel_mode(), "compact", "prefs: panel_mode conserva su default viejo")
eq(prefs.panel_id("b3l0w/net"), "b3l0w/net:panel", "prefs: panel_id conserva su firma")

config = {
	show_label = true,
	panel_mode = "float",
	density = "comfortable",
	animations = false,
	glyph = "ethernet",
	refresh_seconds = 45,
	hide_when_offline = true,
}
eq(prefs.showLabel(), true, "prefs: showLabel lee el ajuste")
eq(prefs.panelMode(), "float", "prefs: panelMode lee el ajuste")
eq(prefs.panelId(), "b3l0w/net:float", "prefs: panelId sigue el modo")
eq(prefs.panelId("otro/plugin"), "otro/plugin:float", "prefs: panelId acepta otro plugin")
eq(prefs.density(), "comfortable", "prefs: density lee el ajuste")
eq(prefs.animations(), false, "prefs: animations lee el ajuste")
eq(prefs.glyph(), "ethernet", "prefs: glyph lee el ajuste")
eq(prefs.refreshSeconds(), 45, "prefs: refreshSeconds lee el ajuste")
eq(prefs.hideWhenOffline(), true, "prefs: hideWhenOffline lee el ajuste")

config = { refresh_seconds = 1000 }
eq(prefs.refreshSeconds(), 300, "prefs: refreshSeconds recortado al máximo")
config = { refresh_seconds = 1 }
eq(prefs.refreshSeconds(), 5, "prefs: refreshSeconds recortado al mínimo")
config = { refresh_seconds = "60" }
eq(prefs.refreshSeconds(), 60, "prefs: refreshSeconds acepta un string")

-- ── layout: la API vieja y los helpers nuevos ──────────────────────────

config = {}
eq(layout.mode(), "auto", "layout: mode auto por defecto")
eq(layout.is_auto(), true, "layout: is_auto en auto")
eq(layout.row(320), nil, "layout: row no declara ancho en auto")
eq(layout.width(320), 320, "layout: width devuelve lo declarado")
eq(layout.chrome({ 32, 30, 24 }), 86, "layout: chrome suma las partes")
eq(layout.ellipsis("hola", 10), "hola", "layout: ellipsis no toca lo que entra")
eq(layout.ellipsis("hola mundo", 8), "hola mu…", "layout: ellipsis recorta")
eq(layout.text("hola", { color = "#fff" }).text, "hola", "layout: text arma las props")
eq(layout.text("hola", {}).maxLines, 1, "layout: text pone maxLines")
eq(layout.colProps(120).width, 120, "layout: colProps declara el ancho")
eq(layout.celdaProps("x", {}).maxLines, 1, "layout: celdaProps pone maxLines")
eq(layout.merge({ a = 1 }, { a = 2, b = 3 }).a, 2, "layout: merge pisa")
eq(layout.merge({ a = 1 }, { b = 3 }).b, 3, "layout: merge agrega")
eq(layout.scrollExtra(400, false).height, 400, "layout: scrollExtra con alto declarado")
eq(layout.scrollExtra(400, true).flexGrow, 1, "layout: scrollExtra con alto flexible")

config = { layout_mode = "fixed" }
eq(layout.mode(), "fixed", "layout: mode fixed cuando el ajuste lo pide")
eq(layout.is_auto(), false, "layout: is_auto en fixed")
eq(layout.row(320), 320, "layout: row declara el ancho en fixed")

config = {}
local page = layout.page({}, {})
eq(page.__name, "column", "layout: page es una column")
eq(page.props.gap, tokens.layout.gap, "layout: page usa el gap de los tokens")
eq(page.props.padding, tokens.layout.panelPadding, "layout: page usa el padding de los tokens")
eq(page.props.flexGrow, 1, "layout: page crece")

local fixedCol = layout.fixed(320, {}, {})
eq(fixedCol.__name, "column", "layout: fixed es una column")
eq(fixedCol.props.width, 320, "layout: fixed declara el ancho")

local hrow = layout.hrow({ gap = 9 }, {})
eq(hrow.__name, "row", "layout: hrow es una row")
eq(hrow.props.gap, 9, "layout: hrow acepta props")
eq(hrow.props.align, "center", "layout: hrow centra por defecto")

local scroll = layout.scroll({}, { height = 120 })
eq(scroll.__name, "scroll", "layout: scroll es un scroll")
eq(scroll.props.height, 120, "layout: scroll acepta opts")
eq(scroll.props.align, "stretch", "layout: scroll estira")

local spacer = layout.spacer()
eq(spacer.__name, "spacer", "layout: spacer es un spacer")
eq(spacer.props.flexGrow, 1, "layout: spacer empuja")

-- ── ui: las primitivas visuales ─────────────────────────────────────────

local card = kit.card({})
eq(card.__name, "column", "ui: card es una column")
eq(card.props.fill, "surface_container/0.50", "ui: card usa el fill por defecto")
eq(card.props.radius, tokens.radius.lg, "ui: card usa el radio de los tokens")
eq(card.props.paddingH, tokens.layout.cardPaddingH, "ui: card usa el padding horizontal")
eq(card.props.paddingV, tokens.layout.cardPaddingV, "ui: card usa el padding vertical")
eq(card.props.gap, tokens.layout.cardGap, "ui: card usa el gap de los tokens")

local tabs = kit.tabs({ { value = "a", label = "A" }, { value = "b", label = "B" } }, "a", function() end)
eq(tabs.__name, "row", "ui: tabs es una row")
eq(#tabs.children, 2, "ui: tabs dibuja un botón por item")
eq(tabs.children[1].props.variant, "ghost", "ui: la pestaña activa es ghost")
eq(tabs.children[1].props.selected, true, "ui: la pestaña activa va marcada")
eq(tabs.children[2].props.variant, "ghost", "ui: la pestaña inactiva también es ghost")
eq(tabs.children[2].props.selected, false, "ui: la pestaña inactiva no va marcada")

local close = kit.closeAction("cerrar")
ok(close ~= nil, "ui: hay botón de cierre por defecto")
noctalia.getSetting = function()
	return false
end
eq(kit.closeAction("cerrar"), nil, "ui: sin botón si la shell oculta el cierre")
noctalia.getSetting = function()
	return nil
end

local bannerError = kit.banner("boom", "error")
eq(bannerError.props.border, theme.danger(), "ui: el banner de error toma el rol de peligro")
eq(bannerError.children[1].props.color, theme.danger(), "ui: el texto del banner de error toma el rol")
eq(kit.banner("aviso", "warning").props.border, theme.warn(), "ui: el banner de aviso toma el rol")
eq(kit.banner("info", "info").props.border, theme.info(), "ui: el banner informativo toma el rol")
eq(kit.banner("neutro").props.border, theme.border(), "ui: el banner sin tono es neutro")

local header = kit.header("Título", "subtítulo", {})
eq(header.__name, "row", "ui: header es una row")
eq(header.children[1].children[1].props.text, "Título", "ui: header lleva el título")
eq(header.children[1].children[2].props.text, "subtítulo", "ui: header lleva el subtítulo")
eq(header.children[1].children[2].props.color, theme.muted(), "ui: el subtítulo usa el color muted")
eq(header.props.height, nil, "ui: el header no lleva alto si no se lo piden")
local headerH = kit.header("Título", "subtítulo", {}, nil, { height = 32 })
eq(headerH.props.height, 32, "ui: el header acepta el alto del presupuesto")
local headerW = kit.header("Título", "subtítulo", {}, nil, { statusWidth = 280 })
eq(headerW.children[1].children[2].props.maxWidth, 280, "ui: el subtítulo se acota con maxWidth")

local section = kit.section("Sección", { ui.label({ text = "x" }) })
eq(section.__name, "column", "ui: section es una column")
eq(section.children[1].props.text, "Sección", "ui: section lleva el título")

eq(kit.settingRow("Etiqueta", "Descripción", ui.label({ text = "control" })).__name, "row", "ui: settingRow es una row")
eq(#kit.settingRow("Etiqueta", "Descripción", ui.label({ text = "control" })).children, 2, "ui: settingRow tiene texto y control")
local skel = kit.skeleton(3, 300)
eq(skel.__name, "column", "ui: skeleton es una column")
eq(skel.children[1].children[1].props.width, math.floor((300 * 4) / 9), "ui: skeleton calcula el ancho de la barra")
eq(kit.columnTitle("Columna", 22).props.height, 22, "ui: columnTitle lleva el alto pedido")

eq(kit.emptyState("nada").children[2].props.text, "nada", "ui: emptyState muestra el mensaje")
eq(kit.errorState("falla").children[1].props.color, theme.danger(), "ui: errorState usa el rol de peligro")
eq(kit.loadingState().__name, "column", "ui: loadingState es una column")
eq(kit.metric("etiqueta", "valor", {}).__name, "column", "ui: metric es una card")
eq(kit.metric("etiqueta", "valor", { width = 100 }).props.width, 100, "ui: metric acepta el ancho calculado")
eq(kit.listRow("título", "sub", "cola").__name, "row", "ui: listRow es una row")
eq(kit.footer("pie").children[1].props.text, "pie", "ui: footer lleva el texto")
eq(kit.spacer().__name, "spacer", "ui: spacer es un spacer")
eq(kit.chip("x").props.radius, tokens.radius.pill, "ui: chip es una pastilla")

local iconButton = kit.iconButton("wifi", "tooltip", function() end)
eq(iconButton.__name, "button", "ui: iconButton es un botón")
eq(iconButton.props.glyph, "wifi", "ui: iconButton lleva el glyph")
eq(iconButton.props.tooltip, "tooltip", "ui: iconButton lleva el tooltip")
eq(iconButton.props.variant, "ghost", "ui: iconButton es ghost por defecto")

print("checks: " .. tostring(checks))
print("fallas: " .. tostring(failures))
