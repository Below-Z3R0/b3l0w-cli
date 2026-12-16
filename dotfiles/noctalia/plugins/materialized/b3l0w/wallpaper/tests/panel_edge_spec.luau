--!nocheck
-- Spec de borde de la pantalla F3b: apertura y ciclo de vida, escalera y
-- manifest, vistas con catálogos degenerados, widget con títulos raros,
-- i18n contra los dos idiomas y las acciones publicadas contra el service.
--
-- Se ejecuta con `./tests/run.sh edge`; el runner inlina los módulos, carga los
-- 13 entries reales, el widget, el shim y las tablas generadas desde
-- `plugin.toml`, `translations/*.json` y `service.luau` (MANIFEST,
-- ENTRY_FILES, ENTRY_REQUIRES, CAPTURE_SETS, TR_KEYS, TR_EN, TR_ES,
-- ACTIONS_SET, SEND_ACTIONS).
--
-- Regla: un check por comportamiento observable. Un rojo documenta un bug real
-- con `archivo:línea`; no se borra ni se skipea.

local fallos: { string } = {}
local pasos = 0
local arbol: any = nil
local renders = 0

panel.render = function(tree: any)
	arbol = tree
	renders += 1
end

local function check(cond: any, nombre: string): ()
	pasos += 1
	if not cond then
		fallos[#fallos + 1] = nombre
	end
end

local function eq(actual: any, esperado: any, nombre: string): ()
	pasos += 1
	if actual ~= esperado then
		fallos[#fallos + 1] = nombre .. " (esperaba " .. tostring(esperado) .. ", obtuve " .. tostring(actual) .. ")"
	end
end

local function walk(node: any, fn: (any) -> ()): ()
	if type(node) ~= "table" then
		return
	end
	fn(node)
	for _, child in ipairs(node.children or {}) do
		walk(child, fn)
	end
end

local function buscar(nombre: string, predicado: ((any) -> boolean)?): any
	local found: any = nil
	walk(arbol, function(node)
		if found == nil and node.__name == nombre and (predicado == nil or predicado(node)) then
			found = node
		end
	end)
	return found
end

local function contar(nombre: string, predicado: ((any) -> boolean)?): number
	local total = 0
	walk(arbol, function(node)
		if node.__name == nombre and (predicado == nil or predicado(node)) then
			total += 1
		end
	end)
	return total
end

local function hayTexto(fragmento: string): boolean
	return buscar("label", function(node)
		return type(node.props.text) == "string" and string.find(node.props.text, fragmento, 1, true) ~= nil
	end) ~= nil
end

local function boton(predicado: (any) -> boolean): any
	return buscar("button", predicado)
end

local function abrir(mode: any?, width: any?, entry: any?): ()
	arbol = nil
	open_as(mode or "compact", width or 1500, entry or "panel")
	onFrameTick(16) -- consume el frame de calentamiento para mirar el árbol real
end

local function ultimo(): any
	return TEST.requests[#TEST.requests]
end

local function celdasCarousel(): number
	return contar("column", function(node)
		return node.props.border ~= nil and node.props.borderWidth ~= nil
	end)
end

local function placeholders(): number
	return contar("column", function(node)
		return type(node.props.key) == "string" and string.match(node.props.key, "^ph%-%d+$") ~= nil
	end)
end

local function celdasGrid(): number
	return contar("column", function(node)
		return type(node.props.key) == "string" and string.match(node.props.key, "^g%d+$") ~= nil
	end)
end

-- ── screen: apertura, ancho, entry y modo ──────────────────────────────

TEST.reset()
abrir("compact", 1500, "panel")
eq(geometry().mode, "compact", "open: modo compacto")
eq(geometry().width, 1500, "open: ancho del manifest")
eq(geometry().entry, "panel", "open: entry del manifest")
check(arbol ~= nil and arbol.__name == "column", "open: raíz column")

TEST.store.view.mode = "grid"
abrir("float", 1500, "float")
eq(geometry().mode, "float", "open: modo flotante")
eq(geometry().entry, "float", "open: entry flotante")
check(buscar("scroll") ~= nil and buscar("scroll").props.flexGrow == 1, "float: scroll por flexGrow")

abrir("compact", 200, "panel")
eq(geometry().width, 1500, "open: ancho <320 cae al base (no rompe el host)")

abrir("compact", 900, "panel_w900")
eq(geometry().width, 900, "open: ancho 900")
eq(geometry().entry, "panel_w900", "open: entry 900")

TEST.reset()
abrir("compact", 1500, "panel")
eq(geometry().tab, "browse", "open: tab inicial browse sin pedido")

-- ── screen: pedido de pestaña y nonce ─────────────────────────────────

TEST.reset()
TEST.writes["wes_screen"] = { screen = "options", id = "w1", nonce = "edge-tab-1" }
abrir("compact", 1500, "panel")
eq(geometry().tab, "options", "open: wes_screen abre options")
check(hayTexto("panel.configure"), "open: options de w1 muestra el título de configurar")
check(buscar("input", function(node)
	return node.props.key == "prop-Author"
end) == nil, "open: w1 sin props no dibuja inputs de propiedades")

screen.close()
abrir("compact", 1500, "panel")
eq(geometry().tab, "browse", "open: el mismo nonce no reabre options")

-- Pedido por `context` string (camino viejo del host).
TEST.reset()
screen.open("options", "compact", 1500, "panel")
onFrameTick(16)
check(hayTexto("panel.defaults"), "open: context 'options' abre todas las opciones")

-- ── screen: close limpia estado ───────────────────────────────────────

TEST.reset()
abrir("compact", 1500, "panel")
local antes_cerrar = arbol
renders = 0
screen.close()
TEST.emit("wes_store", TEST.store)
eq(renders, 0, "close: un watcher no repinta un panel cerrado")
check(arbol == antes_cerrar, "close: el árbol queda congelado")
eq(TEST.writes["wes_panel_open"], false, "close: publica panel abierto = false")
screen.frameTick(16)
eq(renders, 0, "close: frameTick de un panel cerrado no repinta")

-- Reabrir enfoca el wallpaper que está en pantalla.
TEST.reset()
TEST.status.id = "w7"
abrir("compact", 1500, "panel")
eq(geometry().focus, 6, "open: reabrir enfoca el wallpaper aplicado")

-- ── screen: teclas ────────────────────────────────────────────────────

TEST.reset()
abrir("compact", 1500, "panel")
onKey("Right", false)
check(hayTexto("1/20"), "key: release no mueve el foco")
onKey("Escape", true)
check(hayTexto("1/20"), "key: Escape no mueve el foco")
onKey(nil, true)
onKey(42, true)
check(hayTexto("1/20"), "key: chord no-string no rompe")

onKey("j", true)
check(hayTexto("2/20"), "key: j avanza en el carrusel")
onKey("k", true)
check(hayTexto("1/20"), "key: k retrocede en el carrusel")
onKey("l", true)
check(hayTexto("2/20"), "key: l avanza en el carrusel")
onKey("h", true)
check(hayTexto("1/20"), "key: h retrocede en el carrusel")
onKey("Down", true)
check(hayTexto("2/20"), "key: flecha abajo avanza en el carrusel")
onKey("Up", true)
check(hayTexto("1/20"), "key: flecha arriba retrocede en el carrusel")

-- En grilla j/k saltan una fila y h/l una celda.
TEST.store.view.mode = "grid"
abrir("compact", 1500, "panel")
local cols_grilla = grid.columnsFor(1500, 0, grid.GAP)
onKey("Down", true)
eq(buscar("scroll").props.revealKey, "w" .. tostring(cols_grilla + 1), "key: Down en grilla salta una fila")
onKey("j", true)
eq(buscar("scroll").props.revealKey, "w" .. tostring(2 * cols_grilla + 1), "key: j en grilla salta otra fila")
onKey("Right", true)
eq(buscar("scroll").props.revealKey, "w" .. tostring(2 * cols_grilla + 2), "key: Right en grilla mueve una celda")
onKey("k", true)
eq(buscar("scroll").props.revealKey, "w" .. tostring(cols_grilla + 2), "key: k en grilla sube una fila")
TEST.reset()

-- Catálogo vacío: ninguna tecla publica ni rompe.
TEST.catalog = { items = {} }
abrir("compact", 1500, "panel")
local pedidos_vacio = #TEST.requests
onKey("Right", true)
onKey("Return", true)
onKey("g", true)
eq(#TEST.requests, pedidos_vacio, "key: catálogo vacío no publica pedidos")

-- Enter en Wallhaven con búsqueda sucia manda la consulta, no aplica.
TEST.reset()
TEST.store.source = "wallhaven"
TEST.status.wallhaven = { page = 1, lastPage = 1, loading = false }
abrir("compact", 1500, "panel")
local input = buscar("input", function(node)
	return node.props.key == "search-input"
end)
check(input ~= nil, "wallhaven: input de búsqueda en la barra")
if input ~= nil then
	input.props.onChange("gatos")
	onKey("Return", true)
	eq(ultimo() and ultimo().action, "set_wallhaven", "wallhaven: Enter con búsqueda sucia consulta")
	eq(ultimo() and ultimo().query, "gatos", "wallhaven: Enter manda el texto escrito")
end
TEST.reset()

-- ── screen: frameTick ─────────────────────────────────────────────────

TEST.reset()
TEST.config.animations = false
abrir("compact", 1500, "panel")
onKey("Right", true)
onKey("Right", false)
eq(geometry().focus, 1, "frameTick: sin animación el foco salta en el acto")
renders = 0
onFrameTick(16)
eq(renders, 0, "frameTick: sin animación pendiente no repinta")
onFrameTick(nil)
eq(renders, 0, "frameTick: delta nil no rompe ni repinta")

TEST.reset()
abrir("compact", 1500, "panel")
onKey("Right", true)
onKey("Right", false)
onFrameTick(0.016)
check(geometry().focus < 1, "frameTick: delta en segundos anima, no salta")
for _ = 1, 40 do
	onFrameTick(0.016)
end
eq(geometry().focus, 1, "frameTick: la animación llega al destino")
renders = 0
onFrameTick(16)
eq(renders, 0, "frameTick: terminada la animación no repinta")
TEST.config.animations = nil

-- ── screen: spring y auto-repeat ──────────────────────────────────────

TEST.reset()
abrir("compact", 1500, "panel")
onKey("Right", true)
onKey("Right", false)
onFrameTick(16)
check(geometry().focus > 0 and geometry().focus < 0.5, "spring: un frame de 16 ms avanza sin saltar")
for _ = 1, 60 do
	onFrameTick(16)
end
eq(geometry().focus, 1, "spring: converge al destino")
renders = 0
onFrameTick(16)
eq(renders, 0, "spring: quieto no repinta")

TEST.reset()
TEST.config.animations = false
abrir("compact", 1500, "panel")
onKey("Right", true)
eq(geometry().focus, 1, "hold: el press salta con animaciones apagadas")
for _ = 1, 3 do
	onFrameTick(100)
end
eq(geometry().focus, 1, "hold: antes de 400 ms no repite")
onFrameTick(100)
eq(geometry().focus, 2, "hold: a los 400 ms repite una vez")
for _ = 1, 2 do
	onFrameTick(100)
end
eq(geometry().focus, 4, "hold: sigue repitiendo cada 90 ms")
onKey("Right", false)
local antes = geometry().focus
for _ = 1, 10 do
	onFrameTick(100)
end
eq(geometry().focus, antes, "hold: el key-up corta el repeat")
TEST.config.animations = nil

-- ── Vistas: carrusel degenerado ───────────────────────────────────────

TEST.reset()
TEST.catalog = { items = { { id = "solo", title = "Uno", thumb = "/tmp/x.jpg" } } }
abrir("compact", 1500, "panel")
eq(celdasCarousel(), 5, "carousel 1 item: 5 slots dibujados")
eq(placeholders(), 4, "carousel 1 item: 4 placeholders repiten el extremo")
check(hayTexto("1/1"), "carousel 1 item: progreso 1/1")
-- La barra sólo va en flotante (PR #17); en compacto queda el contador.
check(contar("progress", function(node)
	return node.props.progress ~= nil
end) == 0, "carousel 1 item: sin barra en compacto")
TEST.reset()
TEST.catalog = { items = { { id = "solo", title = "Uno", thumb = "/tmp/x.jpg" } } }
abrir("float", 1500, "float")
check(contar("progress", function(node)
	return node.props.progress == 0
end) == 1, "carousel 1 item (flotante): barra en 0 sin dividir por cero")

TEST.reset()
TEST.catalog = { items = {
	{ id = "a", title = "A", thumb = "/tmp/x.jpg" },
	{ id = "b", title = "B", thumb = "/tmp/x.jpg" },
	{ id = "c", title = "C", thumb = "/tmp/x.jpg" },
} }
abrir("compact", 1500, "panel")
eq(celdasCarousel(), 5, "carousel 3 items: 5 slots")
eq(placeholders(), 2, "carousel 3 items: 2 placeholders")
onKey("End", true)
eq(placeholders(), 2, "carousel 3 items: al final tampoco faltan slots")
check(hayTexto("3/3"), "carousel 3 items: progreso al final")

TEST.reset()
TEST.catalog = { items = {
	{ id = "a", title = "A", thumb = "/tmp/x.jpg" },
	{ id = "b", title = "B", thumb = "/tmp/x.jpg" },
	{ id = "c", title = "C", thumb = "/tmp/x.jpg" },
} }
TEST.store.view.carousel.slots = 3
TEST.store.view.spacing = 0
TEST.config.animations = false
abrir("compact", 1500, "panel")
eq(celdasCarousel(), 3, "carousel slots 3: 3 celdas")
onKey("Right", true)
eq(placeholders(), 0, "carousel slots 3 con 3 items: sin placeholders en el centro")

TEST.reset()
TEST.config.animations = false
TEST.store.view.carousel.slots = 4
TEST.store.view.carousel.layout = "full"
abrir("compact", 1500, "panel")
eq(celdasCarousel(), 5, "carousel slots par (4): el centro fuerza impar (5)")
TEST.reset()
TEST.store.view.carousel.slots = 0
abrir("compact", 1500, "panel")
eq(celdasCarousel(), 3, "carousel slots 0: piso 3")
TEST.reset()
TEST.store.view.carousel.slots = 99
abrir("compact", 1500, "panel")
eq(celdasCarousel(), 5, "carousel slots 99: techo 5")
TEST.config.animations = nil

-- La vista, llamada directa con 0 items, no inventa celdas.
local vacio = carousel.body({ items = {}, tr = function(k: string) return k end, tokens = tokens, theme = theme })
eq(vacio.__name, "column", "carousel 0 items: devuelve un estado vacío")
check(#vacio.children > 0 and vacio.children[1].props.text == "panel.no_wallpapers", "carousel 0 items: mensaje de vacío")

-- ── Vistas: grilla 0 y 2400 ───────────────────────────────────────────

TEST.reset()
TEST.catalog = { items = {} }
TEST.store.view.mode = "grid"
abrir("compact", 1500, "panel")
check(buscar("scroll") == nil, "grid 0 items: no dibuja un scroll de alto 0")
check(hayTexto("panel.no_wallpapers"), "grid 0 items: estado vacío")

TEST.reset()
TEST.catalog = { items = {}, source = "engine", loading = false }
for i = 1, 2400 do
	TEST.catalog.items[i] = { id = "g" .. tostring(i), title = "Grid " .. tostring(i), thumb = "/tmp/x.jpg" }
end
TEST.store.view.mode = "grid"
abrir("compact", 1500, "panel")
local primera = celdasGrid()
check(primera > 0 and primera <= 300, "grid 2400: ventana inicial ≤300")
local scroll2400 = buscar("scroll")
eq(scroll2400.props.key, "grid-scroll", "grid 2400: scroll con key estable")
for _ = 1, 50 do
	buscar("scroll").props.onScroll(999999, 999999)
end
local final = celdasGrid()
check(final <= 300, "grid 2400: scrollear hasta el final no pasa de 300 celdas")
check(buscar("column", function(node)
	return node.props.key == "g2400"
end) ~= nil, "grid 2400: el último item es alcanzable")
eq(final, primera, "grid 2400: la ventana no crece con el scroll")

-- ── Vistas: Wallhaven con filtros y páginas degeneradas ───────────────

TEST.reset()
TEST.store.source = "wallhaven"
TEST.status.wallhaven = { page = 0, lastPage = 1, loading = false }
abrir("compact", 1500, "panel")
check(boton(function(node)
	return node.props.key == "page-label" and node.props.text == "1/1"
end) ~= nil, "wallhaven page 0: se muestra 1/1")
local prev = boton(function(node)
	return node.props.glyph == "chevron-left"
end)
local nxt = boton(function(node)
	return node.props.glyph == "chevron-right"
end)
check(prev ~= nil and prev.props.enabled == false, "wallhaven page 0: anterior deshabilitado")
check(nxt ~= nil and nxt.props.enabled == false, "wallhaven last_page 1: siguiente deshabilitado")

TEST.reset()
TEST.store.source = "wallhaven"
TEST.status.wallhaven = { page = 1, lastPage = 1, loading = false }
TEST.store.wallhaven_filters = { purity = "banana", categories = "zzzz", sorting = "bogus", ratios = "nope" }
abrir("compact", 1500, "panel")
local sfw = boton(function(node)
	return node.props.text == "panel.wh_purity_sfw"
end)
check(sfw ~= nil, "wallhaven filtros inválidos: chip SFW presente")
eq(ultimo(), nil, "wallhaven filtros inválidos: abrir no publica pedidos")
if sfw ~= nil then
	sfw.props.onClick()
	check(ultimo() ~= nil and ultimo().action == "set_wallhaven", "wallhaven filtro inválido: el chip publica set_wallhaven")
	check(ultimo() ~= nil and ultimo().purity ~= "000", "wallhaven puridad inválida nunca queda en 000")
end
local general = boton(function(node)
	return node.props.text == "panel.wh_cat_general"
end)
check(general ~= nil, "wallhaven filtros inválidos: chip General presente")
if general ~= nil then
	general.props.onClick()
	eq(ultimo() and ultimo().categories, "011", "wallhaven categoría inválida cae a 111 y togglea")
end
eq(wallhaven.purity_code("abc"), "100",
	"BUG filtro purity: un string de 3 caracteres no numérico se toma como código (lib/views/wallhaven.luau:54-57)")
eq(wallhaven.categories_code("zzz"), "111",
	"BUG filtro categories: idem, un 3-char cualquiera pasa como código (lib/views/wallhaven.luau:70-73)")
eq(wallhaven.toggle_digit("000", 1, "100"), "100", "wallhaven: toggle nunca devuelve 000")

TEST.reset()
TEST.store.source = "wallhaven"
TEST.catalog = { items = TEST.catalog.items, source = "wallhaven", loading = true }
TEST.status.wallhaven = { page = 1, lastPage = 1, loading = true }
abrir("compact", 1500, "panel")
check(hayTexto("panel.wh_loading"), "wallhaven loading: banner de carga")

TEST.reset()
TEST.store.source = "wallhaven"
TEST.catalog = { items = TEST.catalog.items, source = "wallhaven", error = nil }
TEST.status.wallhaven = { page = 1, lastPage = 1, error = "rate limit" }
abrir("compact", 1500, "panel")
check(hayTexto("rate limit"), "wallhaven error de status: banner visible")

-- ── Vistas: Opciones con defaults, overrides y propiedades ────────────

TEST.reset()
TEST.store.defaults = { fps = 60 }
open_options(nil)
local aplicar = boton(function(node)
	return node.props.text == "engine.apply"
end)
check(aplicar ~= nil, "options defaults: botón aplicar")
if aplicar ~= nil then
	aplicar.props.onClick()
	eq(ultimo() and ultimo().engine.fps, 60, "options defaults: aplicar hereda fps=60")
	eq(ultimo() and ultimo().id, nil, "options globales: sin id en el payload")
end

TEST.reset()
TEST.store.defaults = { fps = 60, volume = 10 }
TEST.store.overrides = { w1 = { fps = 30 } }
open_options("w1")
aplicar = boton(function(node)
	return node.props.text == "engine.apply"
end)
if aplicar ~= nil then
	aplicar.props.onClick()
	eq(ultimo() and ultimo().id, "w1", "options w1: el payload lleva el id")
	eq(ultimo() and ultimo().engine.fps, 30, "options w1: el override gana al default")
	eq(ultimo() and ultimo().engine.volume, 10, "options w1: el default completa lo que el override no toca")
end

local limpiar = boton(function(node)
	return node.props.text == "engine.clear_overrides"
end)
check(limpiar ~= nil, "options w1: botón borrar overrides")
if limpiar ~= nil then
	limpiar.props.onClick()
	eq(ultimo() and ultimo().action, "set_options", "options w1: borrar overrides publica")
	eq(ultimo() and ultimo().clear_overrides, true, "options w1: clear_overrides=true")
	check(ultimo() ~= nil and next(ultimo().engine) == nil, "options w1: borrar overrides vacía el engine")
end

-- Propiedades del proyecto: prefijo legible, valor guardado y submit.
TEST.reset()
TEST.catalog.items[1].props = {
	Author = { value = "Someone", text = "ui_browse_properties_Author" },
	Speed = { value = 1 },
}
TEST.store.properties = { w1 = { Author = "Me" } }
open_options("w1")
check(hayTexto("Author"), "properties: etiqueta sin prefijo ui_browse_properties_")
local prop = buscar("input", function(node)
	return node.props.key == "prop-Author"
end)
check(prop ~= nil and prop.props.value == "Me", "properties: el input muestra el valor guardado")
check(prop ~= nil and prop.props.placeholder == "Someone", "properties: el placeholder es el valor del proyecto")
local velocidad = buscar("input", function(node)
	return node.props.key == "prop-Speed"
end)
check(velocidad ~= nil and velocidad.props.value == "", "properties: sin valor guardado el input va vacío")
if velocidad ~= nil then
	velocidad.props.onSubmit("2")
	eq(ultimo() and ultimo().action, "set_property", "properties: submit publica set_property")
	eq(ultimo() and ultimo().name, "Speed", "properties: submit con el nombre real")
	eq(ultimo() and ultimo().value, "2", "properties: submit convierte a texto")
end
local borrar = boton(function(node)
	return node.props.text == "panel.props_clear"
end)
check(borrar ~= nil, "properties: botón borrar propiedades")
if borrar ~= nil then
	borrar.props.onClick()
	eq(ultimo() and ultimo().action, "clear_properties", "properties: borrar publica clear_properties")
end

-- Props vacías y item inexistente.
TEST.reset()
TEST.catalog.items[1].props = {}
open_options("w1")
check(hayTexto("panel.no_properties"), "properties vacías: mensaje no_properties")

TEST.reset()
open_options("no-existe")
check(not hayTexto("panel.no_properties"), "options sin item: no inventa el mensaje de propiedades")
check(not hayTexto("panel.options_layout"), "options sin item: sin disposición global")
-- Los enum viven en el bloque Image, cerrado por defecto: se abre.
buscar("row", function(node)
	if node.props.onClick ~= nil then
		for _, child in ipairs(node.children or {}) do
			if child.__name == "label" and child.props.text == "engine.section_image" then
				node.props.onClick()
				return true
			end
		end
	end
	return false
end)
local con_heredar = buscar("select", function(node)
	return type(node.props.options) == "table" and node.props.options[1] == "engine.inherit"
end)
check(con_heredar ~= nil, "options sin item: los enum ofrecen heredar")

-- Teclas de Opciones: PagUp/PagDn mueven la página y j/k no hacen nada.
TEST.reset()
open_options(nil)
local antes_pg = buscar("scroll", function(node)
	return node.props.revealKey ~= nil
end).props.revealKey
onKey("Next", true)
local despues_pg = buscar("scroll", function(node)
	return node.props.revealKey ~= nil
end).props.revealKey
check(antes_pg ~= despues_pg and despues_pg == "opt-r5", "options key: PgDn pagina")
onKey("j", true)
eq(buscar("scroll", function(node)
	return node.props.revealKey ~= nil
end).props.revealKey, despues_pg, "options key: j no pagina")
onKey("Up", true)
check(buscar("scroll", function(node)
	return node.props.revealKey ~= nil
end).props.revealKey ~= despues_pg, "options key: Up retrocede una página")

-- ── Widget ────────────────────────────────────────────────────────────

TEST.reset()
onClick()
eq(TEST.toggled, "b3l0w/wallpaper:panel_w1300", "widget: click sin config abre el escalón de la tira")
TEST.config.panel_mode = "wide"
onClick()
eq(TEST.toggled, "b3l0w/wallpaper:float", "widget: panel_mode 'wide' (alias) abre float")
TEST.config.panel_mode = "float"
onClick()
eq(TEST.toggled, "b3l0w/wallpaper:float", "widget: panel_mode float abre :float")

-- panel_entry publicado por el service manda sobre el cálculo local.
TEST.reset()
TEST.panel_entries = { ["b3l0w/wallpaper:panel"] = "b3l0w/wallpaper:panel_w1000" }
onClick()
eq(TEST.toggled, "b3l0w/wallpaper:panel_w1000", "widget: click respeta panel_entry del service")

-- Archivo ausente: cae al cálculo con la vista del store (5 slots → el
-- escalón que pide la tira: 1300 px).
TEST.reset()
TEST.panel_entries = nil
onClick()
eq(TEST.toggled, "b3l0w/wallpaper:panel_w1300", "widget: sin panel_entry cae al escalón calculado")
TEST.panel_entries = { ["b3l0w/wallpaper:panel"] = "" }
onClick()
eq(TEST.toggled, "b3l0w/wallpaper:panel_w1300", "widget: panel_entry vacío cae al cálculo")

-- JSON corrupto en el archivo: el pcall no puede tumbar el click.
TEST.reset()
TEST.panel_entries = nil
local read_original = noctalia.readFile
local decode_original = noctalia.json.decode
noctalia.readFile = function()
	return "{ esto no es json"
end
noctalia.json.decode = function()
	error("json roto")
end
onClick()
eq(TEST.toggled, "b3l0w/wallpaper:panel_w1300", "widget: panel-entries.json corrupto cae al cálculo")
noctalia.readFile = read_original
noctalia.json.decode = decode_original

-- Archivo válido: se usa el entry del archivo.
TEST.reset()
TEST.panel_entries = nil
noctalia.readFile = function()
	return "{}"
end
noctalia.json.decode = function()
	return { ["b3l0w/wallpaper:panel"] = "b3l0w/wallpaper:panel_w800" }
end
onClick()
eq(TEST.toggled, "b3l0w/wallpaper:panel_w800", "widget: panel-entries.json válido manda")
noctalia.readFile = read_original
noctalia.json.decode = decode_original

-- Etiqueta y tooltips.
TEST.reset()
TEST.status = { running = false }
TEST.config.show_label = true
TEST.emit("wes_status", TEST.status)
eq(TEST.bar.glyph, "movie", "widget: glifo")
eq(TEST.bar.text, "", "widget: idle sin título no muestra texto")
eq(TEST.bar.tooltip, "widget.idle", "widget idle: tooltip")
TEST.config.show_label = false

TEST.status = { running = true, id = "w1", title = "Uno", output = "eDP-1", cycle = { active = false } }
TEST.config.show_label = true
TEST.emit("wes_status", TEST.status)
eq(TEST.bar.text, "Uno", "widget: show_label pinta el título")
TEST.config.show_label = false
TEST.emit("wes_status", TEST.status)
eq(TEST.bar.text, "", "widget: sin show_label no hay texto")

TEST.status.cycle = { active = true, count = 3 }
TEST.config.show_label = true
TEST.emit("wes_status", TEST.status)
eq(TEST.bar.tooltip, "widget.cycling", "widget: ciclo activo usa el tooltip de rotación")

TEST.status.cycle = { active = false }
TEST.status.title = ""
TEST.emit("wes_status", TEST.status)
eq(TEST.bar.tooltip, "widget.playing_unknown", "widget: título vacío usa playing_unknown")
TEST.status.title = "Uno"

-- Título largo multibyte: se corta por codepoints, nunca por bytes.
TEST.status.title = string.rep("😀", 30)
TEST.emit("wes_status", TEST.status)
check(TEST.bar.text ~= "" and utf8.len(TEST.bar.text) ~= nil and utf8.len(TEST.bar.text) <= 20,
	"widget: título emoji se corta a ≤20 codepoints")
check(string.sub(TEST.bar.text, -3) == "…", "widget: título cortado termina en elipsis")
TEST.status.title = string.rep("á", 20)
TEST.emit("wes_status", TEST.status)
eq(TEST.bar.text, string.rep("á", 20), "widget: 20 codepoints justos no se cortan")

-- Favorito: el ★ llega con el watcher del store. El service publica `wes_store`
-- al marcar favorito (service.luau:1393) sin republicar `wes_status`, así que
-- este render es el único que puede actualizar la barra.
TEST.reset()
TEST.status = { running = true, id = "w1", title = "Uno", cycle = { active = false } }
TEST.store.favorites = { w1 = true }
TEST.config.show_label = true
TEST.emit("wes_status", TEST.status)
TEST.emit("wes_store", TEST.store)
check(TEST.bar.tooltip == "widget.playing" .. " ★",
	"BUG widget: el watcher del store repinta como idle y pierde el ★ del favorito (widget.luau:41-43, 200-203)")
check(TEST.bar.text == "Uno",
	"BUG widget: el watcher del store borra el título de la barra (widget.luau:41-43)")

-- Botón derecho: publica Opciones y no cierra un panel abierto.
TEST.reset()
TEST.status = { running = true, id = "w1", title = "Uno", cycle = { active = false } }
TEST.writes["wes_panel_open"] = true
local toggles = TEST.toggled
onRightClick()
eq(TEST.toggled, toggles, "widget: derecho con panel abierto no toca el panel")
eq(type(TEST.writes["wes_screen"]), "table", "widget: derecho publica wes_screen")
eq(TEST.writes["wes_screen"].tab, "options", "widget: derecho pide la pestaña options")
check(type(TEST.writes["wes_screen"].nonce) == "string", "widget: derecho publica nonce")

-- Medio sin wallpaper: avisa, no publica.
TEST.reset()
TEST.status = { running = true, id = nil, cycle = { active = false } }
local notificado: any = nil
local notify_original = noctalia.notify
noctalia.notify = function(title: any, body: any)
	notificado = body or title
end
onMiddleClick()
noctalia.notify = notify_original
eq(notificado, "widget.idle", "widget: medio sin id avisa idle")
eq(#TEST.requests, 0, "widget: medio sin id no publica")

TEST.status.id = "w7"
TEST.status.title = "Siete"
onMiddleClick()
eq(ultimo() and ultimo().action, "favorite", "widget: medio marca favorito")
eq(ultimo() and ultimo().id, "w7", "widget: medio usa el id en pantalla")

-- Rueda: gestos, cero pasos y ciclo con vuelta.
TEST.reset()
TEST.status = { running = false }
onScroll(1, 1, true)
eq(TEST.writes["wes_nav"] and TEST.writes["wes_nav"].delta, 1, "widget: rueda sin wallpaper navega la vista del panel")

TEST.reset()
TEST.status = { running = true, id = "w1", title = "Uno", cycle = { active = false } }
onScroll(1, 0, true)
eq(TEST.writes["wes_nav"], nil, "widget: rueda con 0 pasos no navega")
onScroll(1, 1, false)
eq(TEST.writes["wes_nav"], nil, "widget: rueda sin startsGesture no navega")
onScroll(nil, nil, nil)
eq(TEST.writes["wes_nav"], nil, "widget: rueda sin pasos válidos no navega")
onScroll(1, -1, true)
eq(TEST.writes["wes_nav"] and TEST.writes["wes_nav"].delta, -1, "widget: rueda hacia arriba navega -1")

TEST.status.cycle = { active = true, count = 2 }
TEST.status.id = "w1"
onScroll(1, -1, true)
eq(ultimo() and ultimo().action, "apply", "widget: rueda con ciclo aplica")
eq(ultimo() and ultimo().id, "w20", "widget: ciclo desde el primero hacia atrás da la vuelta")
TEST.status.id = "w20"
onScroll(1, 1, true)
eq(ultimo() and ultimo().id, "w1", "widget: ciclo desde el último hacia adelante da la vuelta")
TEST.status.id = "w7"
onScroll(1, 1, true)
eq(ultimo() and ultimo().id, "w8", "widget: ciclo avanza al siguiente")

-- ── Escalera, manifest y wrappers ─────────────────────────────────────

TEST.reset()
eq(#MANIFEST, 13, "manifest: 13 paneles")
local ids: { string } = {}
local ids_unicos = true
for _, item in ipairs(MANIFEST) do
	if ids[item.id] then
		ids_unicos = false
	end
	ids[item.id] = true
end
check(ids_unicos, "manifest: ids únicos")

for _, item in ipairs(MANIFEST) do
	check(ENTRY_FILES[item.entry] == true, "manifest: existe el archivo " .. item.entry)
	local reqs = ENTRY_REQUIRES[item.entry] or {}
	local apunta = false
	for _, req in ipairs(reqs) do
		if req == "./lib/screen.luau" then
			apunta = true
		end
	end
	check(apunta, "manifest: " .. item.entry .. " requiere lib/screen")
	local numero = string.match(item.entry, "^panel_e(%d+)%.luau$")
	if numero ~= nil then
		eq(item.width, tonumber(numero), "manifest: ancho del archivo vs manifest (" .. item.entry .. ")")
	end
	local entry = WRAPPERS[item.file]
	check(entry ~= nil and entry.onOpen ~= nil, "manifest: wrapper cargado (" .. item.entry .. ")")
	if entry ~= nil and entry.onOpen ~= nil then
		entry.onOpen({})
		local g = geometry()
		check(g.mode == item.mode and g.width == item.width and g.entry == item.id,
			"wrapper " .. item.entry .. " abre " .. item.mode .. "/" .. tostring(item.width) .. "/" .. item.id)
	end
end

for _, item in ipairs(MANIFEST) do
	if item.entry == "panel.luau" then
		eq(keys.id .. ":" .. item.id, keys.base_panel, "manifest: la entrada base es keys.base_panel")
		eq(item.width, 1500, "manifest: la entrada base mide 1500")
		eq(item.mode, "compact", "manifest: la entrada base es compacta")
	end
	if item.entry == "float.luau" then
		eq(item.mode, "float", "manifest: la entrada flotante es float")
		eq(item.width, 1500, "manifest: la entrada flotante mide 1500")
	end
end

-- capture_keys: todos los escalones capturan lo mismo y el handler lo usa.
local capturas_base = CAPTURE_SETS["panel"] or {}
check(#capturas_base > 0, "manifest: capture_keys declaradas")
local mismo_set = true
for _, item in ipairs(MANIFEST) do
	local set = CAPTURE_SETS[item.id] or {}
	if #set ~= #capturas_base then
		mismo_set = false
	end
	for index, chord in ipairs(set) do
		if capturas_base[index] ~= chord then
			mismo_set = false
		end
	end
end
check(mismo_set, "manifest: los 13 escalones capturan las mismas teclas")

-- Teclas que `M.key` atiende (lib/screen.luau:1066-1131), en minúscula.
local atendidas = {
	left = true, right = true, up = true, down = true,
	prior = true, next = true, home = true, ["end"] = true,
	["return"] = true, enter = true, g = true, f = true, p = true,
	j = true, k = true, h = true, l = true,
}
local capturadas_sin_handler: { string } = {}
for _, chord in ipairs(capturas_base) do
	if atendidas[string.lower(chord)] ~= true then
		capturadas_sin_handler[#capturadas_sin_handler + 1] = chord
	end
end
eq(#capturadas_sin_handler, 0, "capture_keys: el handler atiende cada tecla capturada (sobra: " .. table.concat(capturadas_sin_handler, ",") .. ")")

local requeridas = { "return", "g", "f", "p", "j", "k", "h", "l", "home", "end", "prior", "next", "left", "right", "up", "down" }
local capturadas = {}
for _, chord in ipairs(capturas_base) do
	capturadas[string.lower(chord)] = true
end
local sin_capturar: { string } = {}
for _, chord in ipairs(requeridas) do
	if capturadas[chord] ~= true then
		sin_capturar[#sin_capturar + 1] = chord
	end
end
eq(#sin_capturar, 0, "capture_keys: cubre todo lo que el handler atiende (falta: " .. table.concat(sin_capturar, ",") .. ")")

-- ── i18n ──────────────────────────────────────────────────────────────

local faltan_en: { string } = {}
local faltan_es: { string } = {}
local total_claves = 0
for key in pairs(TR_KEYS) do
	total_claves += 1
	if TR_EN[key] ~= true then
		faltan_en[#faltan_en + 1] = key
	end
	if TR_ES[key] ~= true then
		faltan_es[#faltan_es + 1] = key
	end
end
check(total_claves > 100, "i18n: el código pide más de 100 claves")
eq(#faltan_en, 0, "i18n: toda clave pedida existe en en.json (falta: " .. table.concat(faltan_en, ",") .. ")")
eq(#faltan_es, 0, "i18n: toda clave pedida existe en es.json (falta: " .. table.concat(faltan_es, ",") .. ")")

local solo_en: { string } = {}
local solo_es: { string } = {}
for key in pairs(TR_EN) do
	if TR_ES[key] ~= true then
		solo_en[#solo_en + 1] = key
	end
end
for key in pairs(TR_ES) do
	if TR_EN[key] ~= true then
		solo_es[#solo_es + 1] = key
	end
end
eq(#solo_en, 0, "i18n: paridad en→es (sobra: " .. table.concat(solo_en, ",") .. ")")
eq(#solo_es, 0, "i18n: paridad es→en (sobra: " .. table.concat(solo_es, ",") .. ")")

-- ── Acciones contra el service ────────────────────────────────────────

local acciones = 0
local sin_soporte: { string } = {}
for action in pairs(SEND_ACTIONS) do
	acciones += 1
	if ACTIONS_SET[action] ~= true then
		sin_soporte[#sin_soporte + 1] = action
	end
end
check(acciones >= 15, "acciones: el panel/widget publican al menos 15 acciones distintas")
eq(#sin_soporte, 0, "acciones: toda acción publicada existe en ACTIONS (falta: " .. table.concat(sin_soporte, ",") .. ")")
for _, esperada in ipairs({ "apply", "favorite", "cycle_start", "cycle_stop", "stop", "pause", "resume", "set_view", "set_source", "set_options", "set_wallhaven", "refresh", "unblock", "report", "probe_all" }) do
	check(ACTIONS_SET[esperada] == true, "acciones: el service soporta " .. esperada)
end

-- ── Vistas: catálogo cargando y con error (no Wallhaven) ──────────────

TEST.reset()
TEST.catalog = { items = {}, source = "engine", loading = true }
abrir("compact", 1500, "panel")
check(not hayTexto("panel.no_wallpapers"),
	"BUG catálogo cargando: items vacío + loading=true muestra 'no hay wallpapers' (lib/screen.luau:989-991)")
check(hayTexto("panel.wh_loading") or buscar("glyph", function(node)
	return node.props.name == "loader"
end) ~= nil, "BUG catálogo cargando: no hay indicador de carga fuera de Wallhaven")

TEST.reset()
TEST.catalog = { items = {}, source = "engine", error = "scan roto" }
abrir("compact", 1500, "panel")
check(hayTexto("scan roto"),
	"BUG catálogo con error: el mensaje de wes_catalog.error no aparece fuera de Wallhaven (lib/screen.luau:989-1002)")

-- ── Resultado ─────────────────────────────────────────────────────────

print(string.format("checks: %d, fallos: %d", pasos, #fallos))
for _, nombre in ipairs(fallos) do
	print("  FALLA: " .. nombre)
end
if #fallos > 0 then
	error("spec de borde del panel en rojo")
end
