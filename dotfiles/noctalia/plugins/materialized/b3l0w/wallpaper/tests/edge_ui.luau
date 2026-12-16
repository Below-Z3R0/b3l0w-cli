--!nocheck
-- Spec de borde de las primitivas visuales: huecos en las listas de acciones,
-- opciones ausentes de `card`, árboles anidados con `ui.scroll` en el orden
-- correcto y el contrato de `closeAction` cuando el host no expone el ajuste.
-- El runner inlina tokens, theme, prefs, layout y ui (como `ui_lib`).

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

local function maker(name: string)
	return function(props, children)
		return { __name = name, props = props or {}, children = children or {} }
	end
end

ui = setmetatable({}, { __index = function(_, name)
	return maker(name)
end })

local settings: { [string]: any } = { ["shell.show_close_buttons"] = true }
local colors: { [string]: string } = {
	surface_container = "#F2E9E1",
	surface_container_high = "#EDE1D9",
	surface = "#FAF4EE",
	on_surface = "#575279",
	on_surface_variant = "#6E6A86",
	outline_variant = "#D5CAD6",
	primary = "#D7827E",
	primary_container = "#F3D9D7",
}
local get_setting: any = function(key)
	return settings[key]
end

panel = {
	close = function() end,
}

noctalia = {
	getColor = function(name)
		return colors[name]
	end,
	isDarkMode = function()
		return false
	end,
	getSetting = function(key)
		return get_setting(key)
	end,
	getConfig = function()
		return nil
	end,
}

-- ── header: huecos en las acciones ─────────────────────────────────────

local function nombres(nodes: { any }): string
	local out: { string } = {}
	for _, node in ipairs(nodes) do
		out[#out + 1] = tostring(node.__name)
	end
	return table.concat(out, ",")
end

local a = ui.button({ text = "a" })
local b = ui.button({ text = "b" })
local c = ui.button({ text = "c" })

local con_huecos = ui_lib.header("t", nil, { a, nil, b, nil, c })
local fila = con_huecos.children[2]
eq(fila.__name, "row", "header: acciones en su fila")
eq(#fila.children, 3, "header: compacta dos huecos")
eq(fila.children[1].props.text, "a", "header: conserva el orden (a)")
eq(fila.children[2].props.text, "b", "header: conserva el orden (b)")
eq(fila.children[3].props.text, "c", "header: conserva el orden (c)")

local solo_tercero = ui_lib.header("t", nil, { nil, nil, c })
eq(#solo_tercero.children[2].children, 1, "header: un único botón en la posición 3 sobrevive")
eq(solo_tercero.children[2].children[1].props.text, "c", "header: es el botón correcto")

local con_mapa = ui_lib.header("t", nil, { x = a, y = b })
eq(#con_mapa.children[2].children, 0, "header: claves no numéricas se ignoran")

eq(#ui_lib.header("t", nil, nil).children[2].children, 0, "header: acciones nil no rompen")
eq(#ui_lib.header("t", nil, {}).children[2].children, 0, "header: acciones vacías no rompen")
local con_basura = ui_lib.header("t", nil, { "basura", nil, 5 })
eq(#con_basura.children[2].children, 2, "header: no filtra ni inventa nodos")
eq(con_basura.children[2].children[1], "basura", "header: valor raro conservado tal cual")

local sin_sub = ui_lib.header("t", "", nil)
eq(#sin_sub.children[1].children, 1, "header: subtítulo vacío no se dibuja")
local con_sub = ui_lib.header("t", "s", nil)
eq(#con_sub.children[1].children, 2, "header: subtítulo presente")
eq(con_sub.children[1].children[1].props.text, "t", "header: el título va primero")

-- ── closeAction ────────────────────────────────────────────────────────

settings["shell.show_close_buttons"] = true
local close = ui_lib.closeAction()
eq(close.__name, "button", "closeAction: botón con el ajuste encendido")
eq(close.props.glyph, "close", "closeAction: glifo close")
eq(close.props.tooltip, "", "closeAction: tooltip vacío por default")

settings["shell.show_close_buttons"] = false
eq(ui_lib.closeAction(), nil, "closeAction: nil con el ajuste apagado")

settings["shell.show_close_buttons"] = nil
check(ui_lib.closeAction() ~= nil, "closeAction: ajuste ausente no oculta el botón")

settings["shell.show_close_buttons"] = 0
check(ui_lib.closeAction() ~= nil, "closeAction: sólo `false` oculta el botón")

settings["shell.show_close_buttons"] = true

-- El literal con nil adelante deja hueco y `ipairs` corta: el contrato es
-- pasar la lista a header/banner, que compactan.
local literal = { ui_lib.closeAction(), b }
eq(#literal, 2, "acciones: el literal conserva sus dos posiciones")
local recorridos = 0
for _ in ipairs(literal) do
	recorridos += 1
end
eq(recorridos, 2, "acciones: sin hueco, ipairs recorre las dos")

settings["shell.show_close_buttons"] = false
local con_nil = ui_lib.header("t", nil, { ui_lib.closeAction(), b })
eq(#con_nil.children[2].children, 1, "header: el nil de closeAction no se come el botón siguiente")
eq(con_nil.children[2].children[1].props.text, "b", "header: sobrevive el botón correcto")
settings["shell.show_close_buttons"] = true

-- FALLA ABIERTA (edge-ui-1): `closeAction` llama `noctalia.getSetting` sin
-- pcall, así que un host sin ese ajuste (API vieja o función ausente) tumba el
-- render de la cabecera. theme y prefs ya envuelven sus lecturas del host.
local guardado = noctalia.getSetting
noctalia.getSetting = nil
local ok_sin, boton_sin = pcall(ui_lib.closeAction)
check(ok_sin, "closeAction: un host sin getSetting no puede tumbar el render (ui.luau:74)")
if ok_sin then
	check(boton_sin ~= nil, "closeAction: sin el ajuste devuelve el botón")
end
noctalia.getSetting = guardado

-- ── card: opciones ausentes y ceros ────────────────────────────────────

local hijo1 = ui.label({ text = "x" })
local hijo2 = ui.label({ text = "y" })

local card_nil = ui_lib.card({ hijo1, hijo2 }, nil)
eq(card_nil.__name, "column", "card: columna")
eq(card_nil.props.gap, tokens.space.sm, "card: gap por default")
eq(card_nil.props.padding, tokens.space.md, "card: padding de densidad cozy")
eq(card_nil.props.radius, tokens.radius.md, "card: radio por default")
eq(card_nil.props.fill, theme.alpha("surface_container", 0.5), "card: superficie por rol con alfa")
eq(card_nil.props.borderWidth, 0, "card: sin borde")
eq(card_nil.props.border, nil, "card: sin color de borde")
eq(card_nil.props.width, nil, "card: sin ancho fijo")
eq(card_nil.props.onClick, nil, "card: sin click")
eq(card_nil.props.flexGrow, nil, "card: sin flexGrow")
eq(#card_nil.children, 2, "card: conserva sus hijos")
eq(card_nil.children[1].props.text, "x", "card: primer hijo en orden")
eq(card_nil.children[2].props.text, "y", "card: segundo hijo en orden")

local card_vacia = ui_lib.card({}, {})
eq(card_vacia.props.gap, tokens.space.sm, "card({}): mismos defaults")
eq(#card_vacia.children, 0, "card({}): sin hijos")

local click = function() end
local card_ceros = ui_lib.card({}, {
	gap = 0,
	padding = 0,
	radius = 0,
	borderWidth = 0,
	fill = "#000000",
	width = 100,
	onClick = click,
	flexGrow = 1,
	border = "#FFFFFF",
})
eq(card_ceros.props.gap, 0, "card: gap 0 se respeta")
eq(card_ceros.props.padding, 0, "card: padding 0 se respeta")
eq(card_ceros.props.radius, 0, "card: radius 0 se respeta")
eq(card_ceros.props.borderWidth, 0, "card: borderWidth 0 se respeta")
eq(card_ceros.props.fill, "#000000", "card: fill explícito manda")
eq(card_ceros.props.width, 100, "card: width explícito manda")
eq(card_ceros.props.flexGrow, 1, "card: flexGrow explícito manda")
eq(card_ceros.props.border, "#FFFFFF", "card: borde explícito manda")
eq(card_ceros.props.onClick, click, "card: onClick se propaga")

-- ── árboles anidados ───────────────────────────────────────────────────

local seccion = ui_lib.section("Opciones", { a, b })
eq(seccion.__name, "column", "section: columna")
eq(#seccion.children, 3, "section: título + hijos")
eq(seccion.children[1].props.text, "Opciones", "section: el título va primero")
eq(seccion.children[2], a, "section: primer hijo en orden")
eq(seccion.children[3], b, "section: segundo hijo en orden")

local hoja = ui_lib.spacer()
local scroll = layout.scroll({ hoja, b }, {})
local pagina = layout.page({}, { ui_lib.header("t", nil, nil), scroll, ui_lib.footer("12 ítems") })
eq(pagina.__name, "column", "árbol: la página es una columna")
eq(nombres(pagina.children), "row,scroll,row", "árbol: cabecera, scroll y pie en orden")
eq(scroll.__name, "scroll", "árbol: el scroll va donde se pidió")
eq(nombres(scroll.children), "spacer,button", "árbol: los hijos del scroll conservan el orden")
eq(scroll.props.gap, tokens.space.xs, "árbol: el scroll usa el gap mínimo")
eq(scroll.props.align, "stretch", "árbol: el scroll estira sus hijos")
eq(scroll.children[1], hoja, "árbol: el scroll recibe los nodos, no las props")

local scroll_opts = layout.scroll({ hoja }, { gap = 0, align = "center" })
eq(scroll_opts.props.gap, 0, "árbol: el scroll respeta gap 0")
eq(scroll_opts.props.align, "center", "árbol: el scroll respeta align")

-- ── banner, metric, listRow ────────────────────────────────────────────

local banner = ui_lib.banner("boom", nil, nil)
eq(banner.__name, "row", "banner: fila")
eq(#banner.children, 1, "banner: sólo el texto sin acciones")
eq(banner.props.border, theme.border(), "banner: tono neutro usa el borde del tema")
eq(banner.children[1].props.text, "boom", "banner: conserva el texto")

local banner_error = ui_lib.banner("boom", "error", {})
eq(banner_error.props.border, theme.danger(), "banner: tono error")
eq(#banner_error.children, 1, "banner: acciones vacías no agregan nodos")

local banner_raro = ui_lib.banner("boom", "boom", nil)
eq(banner_raro.props.border, theme.border(), "banner: tono desconocido es neutro")

local banner_huecos = ui_lib.banner("boom", "warning", { nil, b })
eq(#banner_huecos.children, 2, "banner: compacta el hueco de acciones")
eq(banner_huecos.children[2], b, "banner: la acción posterior sobrevive")
eq(banner_huecos.props.border, theme.warn(), "banner: tono warning")

eq(ui_lib.metric("Ítems", "2400", nil).children[3].props.text, "", "metric: detalle ausente es cadena vacía")
eq(ui_lib.listRow("Aurora", "del taller", nil).children[2].props.text, "", "listRow: texto derecho ausente es cadena vacía")

-- ── tabs, pager, imageCard ─────────────────────────────────────────────

local elegido: string? = nil
local tabs_vacias = ui_lib.tabs({}, "carousel", function() end)
eq(#tabs_vacias.children, 0, "tabs: sin items no dibuja botones")

local tabs = ui_lib.tabs({ { value = "carousel", label = "Carrusel" }, { value = "grid", label = "Grilla" } }, "grid", function(value)
	elegido = value
end)
eq(tabs.children[1].props.variant, "ghost", "tabs: la inactiva es fantasma")
eq(tabs.children[2].props.variant, "primary", "tabs: la activa es primaria")
tabs.children[1].props.onClick()
eq(elegido, "carousel", "tabs: devuelve el valor elegido")

local solo = ui_lib.pager(1, 1, function() end, function() end)
eq(solo.children[1].props.enabled, false, "pager: anterior apagado en 1/1")
eq(solo.children[3].props.enabled, false, "pager: siguiente apagado en 1/1")

local fuera = ui_lib.pager(3, 2, function() end, function() end)
eq(fuera.children[1].props.enabled, true, "pager: anterior habilitado fuera de rango")
eq(fuera.children[3].props.enabled, false, "pager: siguiente apagado fuera de rango")

local hueco = ui_lib.imageCard(nil, 144, 81, "sin miniatura")
eq(hueco.children[1].__name, "box", "imageCard: sin ruta dibuja el hueco")
eq(hueco.children[1].props.width, 144, "imageCard: el hueco conserva el ancho")
eq(hueco.children[1].props.height, 81, "imageCard: el hueco conserva el alto")
eq(hueco.children[1].props.fill, theme.surface(), "imageCard: el hueco usa theme.surface()")
eq(hueco.children[2].props.maxWidth, 144, "imageCard: el pie se limita al ancho")

if #fallas > 0 then
	for _, falla in ipairs(fallas) do
		print("   FALLA " .. falla)
	end
	error(tostring(#fallas) .. " de " .. tostring(checks) .. " checks fallaron", 0)
end
print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  OK")
