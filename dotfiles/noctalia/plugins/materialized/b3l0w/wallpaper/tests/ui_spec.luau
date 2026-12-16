--!nocheck
-- Spec de las primitivas visuales y del layout. El runner inlina tokens, theme,
-- prefs, layout y ui; acá se reemplaza el global `ui` por un constructor de
-- árboles inspeccionables y `noctalia` por un tema claro fijo.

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
	surface = "#FAF4EE",
	on_surface = "#575279",
	on_surface_variant = "#6E6A86",
	outline_variant = "#D5CAD6",
	primary = "#D7827E",
}

local closed = false
panel = {
	close = function()
		closed = true
	end,
}

noctalia = {
	getColor = function(name)
		return colors[name]
	end,
	isDarkMode = function()
		return false
	end,
	getSetting = function(key)
		return settings[key]
	end,
	getConfig = function()
		return nil
	end,
}

-- ── tokens y layout ────────────────────────────────────────────────────

eq(tokens.gap("xl"), 16, "tokens: espacio por nombre")
eq(tokens.gap("inexistente"), tokens.space.md, "tokens: nombre desconocido cae a md")
local merged = layout.merge({ a = 1, b = 1 }, { b = 2 })
eq(merged.a, 1, "layout: merge conserva a")
eq(merged.b, 2, "layout: merge pisa b")

local page = layout.page({}, {})
eq(page.__name, "column", "layout: page es una columna")
eq(page.props.padding, tokens.layout.panelPadding, "layout: page usa el padding del panel")
eq(page.props.gap, tokens.layout.gap, "layout: page usa el gap del layout")
eq(page.props.flexGrow, 1, "layout: page crece")
eq(page.props.fill, nil, "layout: la raíz no lleva fill (el host dibuja la superficie)")

local page_opts = layout.page({ padding = 4 }, {})
eq(page_opts.props.padding, 4, "layout: page acepta overrides")

local fixed = layout.fixed(190, {}, {})
eq(fixed.props.width, 190, "layout: fixed pide ancho exacto")

local row = layout.row({}, {})
eq(row.__name, "row", "layout: row es una fila")
eq(row.props.gap, tokens.space.sm, "layout: row usa el gap corto")

local scroll = layout.scroll({}, {})
eq(scroll.__name, "scroll", "layout: scroll delega en ui.scroll")
eq(scroll.props.gap, tokens.space.xs, "layout: scroll usa el gap mínimo")

eq(layout.spacer().__name, "spacer", "layout: spacer")

-- ── closeAction (F2-06) ────────────────────────────────────────────────

local close = ui_lib.closeAction("cerrar")
eq(close.__name, "button", "closeAction: devuelve un botón")
eq(close.props.glyph, "close", "closeAction: glifo close")
close.props.onClick()
eq(closed, true, "closeAction: el click cierra el panel")

settings["shell.show_close_buttons"] = false
eq(ui_lib.closeAction(), nil, "closeAction: nil cuando el shell oculta el botón")

-- El bug: una lista literal con el nil adelante deja un hueco y `ipairs` corta.
local literal = { ui_lib.closeAction(), ui.button({ text = "x" }) }
eq(#literal, 2, "acciones: la tabla tiene dos posiciones")
local walked = 0
for _ in ipairs(literal) do
	walked += 1
end
eq(walked, 0, "acciones: ipairs no recorre una lista que arranca con nil")

-- El contrato: header compacta y el botón de atrás no se pierde.
local header = ui_lib.header("título", nil, literal)
eq(header.__name, "row", "header: fila")
local actions_row = header.children[2]
eq(actions_row.__name, "row", "header: las acciones van en su fila")
eq(#actions_row.children, 1, "header: compacta el hueco de closeAction")
eq(actions_row.children[1].props.text, "x", "header: el botón siguiente sobrevive")

local header_nil = ui_lib.header("título", "subtítulo", nil)
eq(#header_nil.children[2].children, 0, "header: sin acciones no rompe")
eq(#header_nil.children[1].children, 2, "header: título y subtítulo")

local banner = ui_lib.banner("boom", "error", { ui_lib.closeAction(), ui.button({ text = "reintentar" }) })
eq(#banner.children, 2, "banner: aviso + acción (hueco compactado)")
eq(banner.children[2].props.text, "reintentar", "banner: la acción sobrevive")

settings["shell.show_close_buttons"] = true

-- ── primitivas ─────────────────────────────────────────────────────────

local section = ui_lib.section("Opciones", { ui.label({ text = "a" }), ui.label({ text = "b" }) })
eq(section.__name, "column", "section: columna")
eq(#section.children, 3, "section: título + hijos")

local setting = ui_lib.settingRow("Densidad", "cómo se ven las filas", ui.button({}))
eq(#setting.children, 2, "settingRow: texto y control")
eq(setting.props.paddingV, tokens.space.md, "settingRow: padding de densidad cozy")

local card = ui_lib.card({ ui.label({ text = "x" }) }, nil)
eq(card.props.radius, tokens.radius.md, "card: radio del token")
eq(card.props.fill, theme.alpha("surface_container", 0.5), "card: superficie por rol con alfa")

local chip = ui_lib.chip("1920x1080")
eq(chip.__name, "row", "chip: fila")
eq(chip.props.radius, tokens.radius.pill, "chip: pill")
eq(chip.children[1].props.text, "1920x1080", "chip: texto")

local metric = ui_lib.metric("Ítems", "2400", "del taller")
eq(metric.__name, "column", "metric: tarjeta")
eq(metric.children[2].props.text, "2400", "metric: valor")

local list = ui_lib.listRow("Aurora", "del taller", "12 MB")
eq(list.children[2].props.text, "12 MB", "listRow: texto de la derecha")

eq(ui_lib.emptyState("nada").__name, "column", "emptyState: columna")
eq(ui_lib.errorState("falló").children[1].props.name, "alert-circle", "errorState: glifo de error")
eq(ui_lib.loadingState().__name, "column", "loadingState: columna")
eq(ui_lib.footer("12 ítems").children[1].props.text, "12 ítems", "footer: texto")
eq(ui_lib.spacer().__name, "spacer", "spacer")

local pager = ui_lib.pager(1, 3, function() end, function() end)
eq(pager.children[1].props.enabled, false, "pager: anterior apagado en la primera página")
eq(pager.children[3].props.enabled, true, "pager: siguiente habilitado")
eq(pager.children[2].props.text, "1 / 3", "pager: contador")

local selected = nil
local tabs = ui_lib.tabs({ { value = "carousel", label = "Carrusel" }, { value = "grid", label = "Grilla" } }, "carousel", function(value)
	selected = value
end)
eq(tabs.children[1].props.variant, "primary", "tabs: la activa es primaria")
eq(tabs.children[2].props.variant, "ghost", "tabs: la inactiva es fantasma")
tabs.children[2].props.onClick()
eq(selected, "grid", "tabs: devuelve el valor elegido")

-- ── imageCard (F2-07) ──────────────────────────────────────────────────

local con_ruta = ui_lib.imageCard("/tmp/a.jpg", 144, 81, "Aurora")
eq(con_ruta.children[1].__name, "image", "imageCard: con ruta dibuja la imagen")
eq(con_ruta.children[1].props.fit, "cover", "imageCard: recorte cover")
eq(con_ruta.children[1].props.width, 144, "imageCard: ancho pedido")
eq(con_ruta.children[2].props.text, "Aurora", "imageCard: pie con la etiqueta")

local sin_ruta = ui_lib.imageCard(nil, 144, 81, "sin miniatura")
eq(sin_ruta.children[1].__name, "box", "imageCard: sin ruta deja el hueco del tamaño exacto")
eq(sin_ruta.children[1].props.fill, theme.surface(), "imageCard: el hueco usa theme.surface()")
ok(sin_ruta.children[1].props.fill ~= "surface_container", "imageCard: no queda el nombre de rol crudo")

print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  OK")
