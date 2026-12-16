--!nocheck
-- Spec de la pantalla: modos, escalera de entradas, teclas, vistas, estados
-- vacío/error y resolución de la entrada. Se ejecuta con tests/run.sh.
--
-- Regla: un check por comportamiento observable (nodo presente, request
-- publicado, ancho calculado). No se testea "que no explote".

local fallos: { string } = {}
local pasos = 0
local arbol: any = nil

panel.render = function(tree: any)
	arbol = tree
end

local function check(cond: any, nombre: string): ()
	pasos += 1
	if not cond then
		fallos[#fallos + 1] = nombre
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
		if found == nil and node.__name == nombre then
			if predicado == nil or predicado(node) then
				found = node
			end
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

-- Header clickeable de un bloque colapsable de Opciones.
local function abrir_seccion(titulo: string): any
	local fila = buscar("row", function(node)
		if node.props.onClick == nil then
			return false
		end
		for _, child in ipairs(node.children or {}) do
			if child.__name == "label" and child.props.text == titulo then
				return true
			end
		end
		return false
	end)
	check(fila ~= nil, "opciones: bloque " .. titulo .. " clickeable")
	if fila ~= nil then
		fila.props.onClick()
	end
end

local function abrir(mode: any?, width: any?, entry: any?): ()
	arbol = nil
	open_as(mode or "compact", width or 1500, entry or "panel")
end

local function conf_carousel(patch: any): ()
	for key, value in pairs(patch) do
		TEST.store.view.carousel[key] = value
	end
end

local function ultimo(): any
	return TEST.requests[#TEST.requests]
end

-- ── Escalera de entradas ───────────────────────────────────────────────

TEST.reset()
local tiers = size.tiers()
check(#tiers == 12, "escalera: 12 escalones")
check(tiers[1] == 800 and tiers[12] == 1900, "escalera: 800..1900")
check(size.entryFor(1500) == "b3l0w/wallpaper:panel", "escalón base = entrada panel")
check(size.entryFor(800) == "b3l0w/wallpaper:panel_w800", "escalón 800 = panel_w800")
check(size.tierFor(1234) == 1300 and size.entryFor(1300) == "b3l0w/wallpaper:panel_w1300", "tierFor redondea al escalón superior")

local entry, ancho = desired()
-- Carrusel 2.0: la tira tiene anchos variables, así que la ventana completa
-- (5 cartas) ocupa menos que antes y el panel automático baja a 1300 (la
-- central sigue siendo 268: el ancho de celda de siempre).
check(entry == "b3l0w/wallpaper:panel_w1300" and ancho == 1300, "car 5 slots auto pide el panel que pide la tira")

conf_carousel({ slots = 3, spacing = 0 })
TEST.store.view.spacing = 0
entry, ancho = desired()
check(ancho == 900 and entry == "b3l0w/wallpaper:panel_w900", "car 3 slots pide 900")

conf_carousel({ slots = 3, panel_w = 1000 })
entry, ancho = desired()
check(ancho == 1000 and entry == "b3l0w/wallpaper:panel_w1000", "panel_w fija el escalón")

TEST.store.view.mode = "grid"
TEST.store.view.grid.panel_w = 1200
entry, ancho = desired()
check(ancho == 1200 and entry == "b3l0w/wallpaper:panel_w1200", "grid panel_w fija el escalón")
TEST.reset()

-- ── Compacto base ──────────────────────────────────────────────────────

abrir("compact", 1500, "panel")
check(arbol ~= nil, "compacto: renderiza")
check(arbol.__name == "column", "raíz column")
check(arbol.props.fill == nil, "raíz sin fill (la superficie la dibuja el host)")
check(arbol.props.flexGrow == 1, "raíz flexGrow")
check(hayTexto("panel.title"), "header: título")
check(hayTexto("screen.footer"), "footer")
check(hayTexto("Wallpaper 1"), "caption del foco")

local fuente = buscar("select", function(node)
	return type(node.props.options) == "table" and #node.props.options == 4
end)
check(fuente ~= nil, "toolbar: selector de 4 fuentes")
check(buscar("progress") == nil, "carrusel compacto: sin barra de progreso")
check(buscar("label", function(node)
	return type(node.props.text) == "string" and string.match(node.props.text, "^%d+/%d+$") ~= nil
end) ~= nil, "carrusel compacto: contador N/total")

local tira = buscar("row", function(node)
	return node.props.justify == "space_between"
end)
check(tira ~= nil, "carrusel: tira con zonas a los lados")
check(contar("column", function(node)
	return type(node.props.key) == "string" and string.match(node.props.key, "^wh%-edge%-") ~= nil
end) == 2, "carrusel: dos zonas de hover")
check(contar("column", function(node)
	return node.props.border ~= nil and node.props.borderWidth ~= nil
end) == 5, "carrusel: 5 celdas (slots)")
-- Look del overview: el contador y el título van en pills (arriba y abajo).
check(buscar("row", function(node)
	return node.props.key == "carousel-count"
end) ~= nil and buscar("row", function(node)
	return node.props.key == "carousel-caption"
end) ~= nil, "carrusel: pills de contador y de título")

-- La barra de progreso sólo va en flotante; en compacto queda el contador.
abrir("float", 1500, "float")
check(buscar("progress") ~= nil, "flotante: barra de progreso")
abrir("compact", 1500, "panel")

-- Minimal y "aplicar en"
conf_carousel({ layout = "minimal" })
abrir("compact", 1500, "panel")
check(not hayTexto("Wallpaper 1"), "minimal: sin caption")
check(not hayTexto("panel.apply_on"), "minimal: sin selector de salida")
check(buscar("progress") == nil, "minimal: sin barra en compacto")
check(buscar("label", function(node)
	return type(node.props.text) == "string" and string.match(node.props.text, "^%d+/%d+$") ~= nil
end) == nil, "minimal: sin contador N/total")
-- En minimal no hay pills: ni contador ni título en capsule.
check(buscar("row", function(node)
	return node.props.key == "carousel-count"
end) == nil and buscar("row", function(node)
	return node.props.key == "carousel-caption"
end) == nil, "minimal: sin pills de carrusel")
check(not hayTexto("panel.title"), "minimal sin show_header: sin título")
check(not hayTexto("panel.subtitle"), "minimal sin show_header: sin subtítulo")
check(buscar("label", function(node)
	return node.props.text == "screen.footer_minimal"
end) == nil, "minimal: sin footer")
check(buscar("label", function(node)
	return node.props.text == "screen.footer"
end) == nil, "minimal: footer sin el ancho redundante")
local celda_min = buscar("column", function(node)
	return node.props.key == "w1" and node.props.height ~= nil
end)
check(celda_min ~= nil and celda_min.props.height <= size.MINIMAL_AUTO_H, "minimal: tarjeta con tope de alto")
local fuente_min = buscar("select", function(node)
	return type(node.props.options) == "table" and #node.props.options == 4
end)
check(fuente_min ~= nil, "minimal: la fila compacta conserva el selector de fuente")

-- `show_header` devuelve el header completo en minimal.
TEST.config.show_header = true
abrir("compact", 1500, "panel")
check(hayTexto("panel.title"), "show_header: título de vuelta")
check(not hayTexto("screen.footer"), "minimal: sin footer aunque show_header")
TEST.config.show_header = nil

-- La tira entera entra en el ancho abierto, aunque la config pida más.
local light = {
	width = 800,
	size = size,
	spacing = function()
		return 0
	end,
	minimal = function()
		return false
	end,
	layoutFor = function()
		return { slots = 3, w = 400, panel_w = 0, h = 0 }
	end,
}
-- Carrusel 2.0: la tira ya no es de celdas iguales sino de anchos variables,
-- así que la entraña es la SUMA de la ventana (no `slots * celda`).
local _, central, widths = carousel.layout(light)
local suma = 0
for _, width in ipairs(widths) do
	suma += width
end
check(suma <= size.stripBudget(800), "carrusel: la tira de 3 entra en 800 px")
check(central < 400, "carrusel: achica la central antes que recortar")
check(#widths == 3, "carrusel: la ventana mínima son 3 cartas")

-- ── Carrusel 2.0: anchos variables, ventana y lift ──────────────────────

-- Las celdas de la tira, en orden (la fila con `justify = "start"` las
-- junta; el spacer no es una celda).
local function celdas(): { any }
	local fila = buscar("row", function(node)
		return node.props.justify == "start"
	end)
	local out: { any } = {}
	if fila == nil then
		return out
	end
	for _, child in ipairs(fila.children or {}) do
		if child.__name == "column" and child.props.key ~= nil then
			out[#out + 1] = child
		end
	end
	return out
end

-- Los anchos de las cartas dibujadas (en orden de la tira).
local function anchos(): { number }
	local out: { number } = {}
	for _, celda in ipairs(celdas()) do
		out[#out + 1] = celda.props.width
	end
	return out
end

-- Las cajas de las cartas (el alto de la caja es la carta + su lift).
local function cajas(): { { width: number, height: number } }
	local out: { { width: number, height: number } } = {}
	for _, celda in ipairs(celdas()) do
		out[#out + 1] = { width = celda.props.width, height = celda.props.height }
	end
	return out
end

-- El primer render es el "warm" (todas las cartas al ancho máximo, para que
-- el host decodifique las imágenes); el frame siguiente dibuja la tira real.
local function abrir_tira(width: number, entry: string): ()
	abrir("compact", width, entry)
	onFrameTick(16)
end

-- 9 cartas en el panel más ancho: la ventana completa entra y se dibuja.
TEST.reset()
TEST.store.view.carousel.slots = 9
TEST.store.view.carousel.falloff = 20
abrir_tira(1900, "panel_w1900")
check(#anchos() == 9, "carrusel 2.0: 9 celdas dibujadas en 1900")

-- Los anchos decrecen con la distancia al foco y la ventana es simétrica.
local tira = anchos()
check(#tira == 9, "carrusel 2.0: la tira de 9 tiene 9 anchos")
check(tira[5] > tira[4] and tira[4] > tira[3] and tira[3] > tira[2], "carrusel 2.0: los anchos decrecen con la distancia")
check(tira[4] == tira[6] and tira[3] == tira[7] and tira[2] == tira[8], "carrusel 2.0: la ventana es simétrica")
check(tira[1] == tira[9], "carrusel 2.0: los bordes miden lo mismo")

-- 9 cartas en un panel chico: la ventana se recorta (no se encogen todas).
TEST.reset()
TEST.store.view.carousel.slots = 9
abrir_tira(1000, "panel_w1000")
check(#anchos() == 3, "carrusel 2.0: en 1000 px la ventana se recorta a 3")

-- El lift: la central es la más alta del arco y las laterales se levantan
-- menos; la fila no se pasa del alto disponible.
TEST.reset()
TEST.store.view.carousel.slots = 5
TEST.store.view.carousel.lift = 100
abrir_tira(1500, "panel")
local arcos = cajas()
check(#arcos == 5, "carrusel 2.0: 5 cajas con lift")
check(arcos[3].height > arcos[2].height, "carrusel 2.0: la central es la más alta")
check(arcos[2].height > arcos[1].height, "carrusel 2.0: las laterales se levantan con el arco")
check(arcos[3].height - arcos[2].height > 0 and arcos[2].height - arcos[1].height > 0,
	"carrusel 2.0: el arco levanta cada vez menos")
check(arcos[3].height == math.floor(arcos[3].width * size.CARD_RATIO) + size.CAROUSEL_LIFT_MAX,
	"carrusel 2.0: la caja de la central suma el lift máximo")
local fila = buscar("row", function(node)
	return node.props.justify == "start"
end)
check(fila ~= nil and fila.props.height <= size.CAROUSEL_MAX_H, "carrusel 2.0: la fila no pasa del alto disponible")

-- Sin lift la fila es baja: el arco es lo que la levanta.
TEST.reset()
TEST.store.view.carousel.slots = 5
abrir_tira(1500, "panel")
local planas = cajas()
check(#planas == 5, "carrusel 2.0: 5 cajas sin lift")
check(planas[3].height == math.floor(planas[3].width * size.CARD_RATIO),
	"carrusel 2.0: sin lift la caja es la carta (el alto lo da el ancho)")

-- La central pedida se dibuja: `card_w = 500` con 3 cartas en 1900.
TEST.reset()
TEST.store.view.carousel.slots = 3
TEST.store.view.carousel.w = 500
abrir_tira(1900, "panel_w1900")
local central_500 = anchos()
check(#central_500 == 3, "carrusel 2.0: 3 cartas con central pedida")
check(central_500[2] == 500, "carrusel 2.0: la central se dibuja a 500")

-- El alto pedido se dibuja (hasta 560); el minimal conserva su tope de 140
-- para el alto automático (lo cubre el check de minimal de más arriba).
TEST.reset()
TEST.store.view.carousel.h = 560
abrir_tira(1500, "panel")
local altas = cajas()
check(altas[3].height == 560, "carrusel 2.0: el alto 560 se dibuja")

-- Caída 0: sin arco, todas las cartas miden igual que la central.
TEST.reset()
TEST.store.view.carousel.falloff = 0
abrir_tira(1500, "panel")
local sin_arco = anchos()
check(sin_arco[1] == sin_arco[2] and sin_arco[2] == sin_arco[3] and sin_arco[3] == sin_arco[4],
	"carrusel 2.0: con caída 0 todas las cartas miden igual que la central")

-- Piso 100: sin encogimiento aunque la caída pida más.
TEST.reset()
TEST.store.view.carousel.falloff = 100
TEST.store.view.carousel.min_scale = 100
abrir_tira(1500, "panel")
local sin_encogir = anchos()
check(sin_encogir[1] == sin_encogir[3] and sin_encogir[3] == sin_encogir[4],
	"carrusel 2.0: con piso 100 no hay encogimiento")

-- Regresión: los defaults (5 slots, caída 15, piso 50, lift 0) reproducen el
-- layout anterior: la central de 268 y las laterales a menos de un 10 % de
-- diferencia (el arco nuevo es k = 0.08 + 15/100*0.72 contra el 0.1505 viejo).
TEST.reset()
abrir_tira(1500, "panel")
local antes = anchos()
check(#antes == 5, "carrusel 2.0: la ventana por defecto son 5 cartas")
check(antes[3] == 268, "carrusel 2.0: la central por defecto sigue en 268")
local function ancho_viejo(distancia: number): number
	return math.floor(268 * math.max(0.5, 1 / (1 + (0.08 + 0.15 * 0.47) * distancia)))
end
for distancia = 1, 2 do
	local viejo = ancho_viejo(distancia)
	local nuevo = antes[3 - distancia]
	check(math.abs(nuevo - viejo) <= viejo * 0.1,
		"carrusel 2.0: la lateral a " .. tostring(distancia) .. " queda cerca de la del layout viejo")
end

TEST.reset()
TEST.store.view.apply_on = false
abrir("compact", 1500, "panel")
check(not hayTexto("panel.apply_on"), "apply_on=false esconde el selector")
TEST.reset()

-- ── Teclas del carrusel ────────────────────────────────────────────────

abrir("compact", 1500, "panel")
onKey("Right", true)
check(hayTexto("2/20"), "Right mueve el foco")
onKey("Left", true)
check(hayTexto("1/20"), "Left vuelve el foco")
onKey("End", true)
check(hayTexto("20/20"), "End va al final")
onKey("Home", true)

onKey("g", true)
check(ultimo() and ultimo().action == "set_view" and ultimo().mode == "grid", "g cambia a grilla")

abrir("compact", 1500, "panel")
onKey("f", true)
check(ultimo() and ultimo().action == "favorite" and ultimo().id == "w1", "f marca favorito")
onKey("p", true)
check(ultimo() and ultimo().action == "pause", "p pausa")
onKey("Return", true)
check(ultimo() and ultimo().action == "apply" and ultimo().id == "w1", "Enter aplica el foco")
TEST.reset()

-- ── Grid ───────────────────────────────────────────────────────────────

TEST.store.view.mode = "grid"
abrir("compact", 1500, "panel")
local scroll = buscar("scroll")
check(scroll ~= nil, "grid: scroll")
check(type(scroll.props.height) == "number" and scroll.props.height > 0, "grid: scroll con alto numérico")
check(scroll.props.flexGrow == nil, "grid: scroll sin flexGrow en compacto")
check(contar("column", function(node)
	return type(node.props.key) == "string" and string.match(node.props.key, "^w%d+$") ~= nil
end) == 20, "grid: 20 celdas")
check(contar("column", function(node)
	return node.props.key == "w1"
end) == 1, "grid: key por item (reveal)")

onKey("Down", true)
scroll = buscar("scroll")

-- Las columnas salen del ancho real (1500) y la tarjeta objetivo de 240.
local columnas = grid.columnsFor(1500, 0, grid.GAP)
check(columnas >= 2 and columnas <= 8, "grid: columnas derivadas del ancho en 2..8")
check(scroll.props.revealKey == "w" .. tostring(columnas + 1), "grid: Down baja una fila y revela")
onKey("Right", true)
check(buscar("scroll").props.revealKey == "w" .. tostring(columnas + 2), "grid: Right mueve el foco y revela")

local celda = buscar("column", function(node)
	return node.props.key == "w3"
end)
check(celda ~= nil and celda.props.onClick ~= nil, "grid: celda clickeable")
celda.props.onClick()
check(ultimo() and ultimo().action == "apply" and ultimo().id == "w3", "click aplica")

-- Flotante: mismo grid, scroll por flexGrow
abrir("float", 1500, "float")
scroll = buscar("scroll")
check(scroll.props.flexGrow == 1 and scroll.props.height == nil, "flotante: scroll con flexGrow, sin height")
check(geometry().mode == "float", "geometry: modo float")
TEST.reset()

-- ── Alto de tarjeta: una sola fórmula para las dos vistas ─────────────

-- Con la misma `h` el carrusel y la grilla miden lo mismo, también en minimal
-- (el fixed del usuario manda y no se recorta a MINIMAL_AUTO_H).
local function alto_carrusel(h: number, layout: string): number
	TEST.reset()
	TEST.store.view.mode = "carousel"
	TEST.store.view.carousel.layout = layout
	TEST.store.view.carousel.h = h
	abrir("compact", 1500, "panel")
	local celda = buscar("column", function(node)
		return node.props.key == "w1" and type(node.props.height) == "number"
	end)
	return if celda then celda.props.height else -1
end

local function alto_grid(h: number, layout: string): number
	TEST.reset()
	TEST.store.view.mode = "grid"
	TEST.store.view.grid.layout = layout
	TEST.store.view.grid.h = h
	abrir("compact", 1500, "panel")
	local marco = buscar("column", function(node)
		return node.props.key == "w1/f"
	end)
	if marco == nil then
		return -1
	end
	local imagen = nil
	for _, child in ipairs(marco.children or {}) do
		if child.__name == "image" then
			imagen = child
		end
	end
	if imagen == nil then
		return -1
	end
	-- El marco descuenta su padding y el borde: el alto de la celda se reconstruye.
	local inset = 2 * 3 + 2 * (tonumber(marco.props.borderWidth) or 1)
	return imagen.props.height + inset
end

local car420 = alto_carrusel(420, "minimal")
local grid420 = alto_grid(420, "minimal")
check(car420 == 420, "alto: carrusel minimal respeta h=420")
check(grid420 == car420, "alto: grilla y carrusel miden igual con la misma h en minimal")
check(car420 > size.MINIMAL_AUTO_H, "alto: el fixed no se recorta al tope del auto")
check(alto_carrusel(420, "full") == 420, "alto: carrusel full respeta h=420")
check(alto_grid(420, "full") == 420, "alto: grilla full respeta h=420")
check(alto_carrusel(60, "minimal") == 60, "alto: carrusel minimal respeta h=60")
check(alto_grid(60, "minimal") == 60, "alto: grilla minimal respeta h=60")
-- Sin fixed, el auto minimal sigue recortado a 140.
check(alto_carrusel(0, "minimal") == size.MINIMAL_AUTO_H, "alto: sin h, minimal usa el auto recortado")

-- ── Compatibilidad: escenas convertidas a MP4 ──────────────────────────

local function marco(id: string): any
	return buscar("column", function(node)
		return node.props.key == id .. "/f"
	end)
end

TEST.store.view.mode = "grid"
TEST.catalog.items[1].compat = { state = "partial", video = "/home/u/Videos/wallpaper-compat/w1.mp4" }
TEST.catalog.items[2].compat = { state = "full" }
TEST.catalog.items[3].compat = { state = "unsupported" }
abrir("compact", 1500, "panel")
check(marco("w1") ~= nil and marco("w1").props.border == theme.warn() and marco("w1").props.borderWidth == 2,
	"compat: grilla partial pinta borde warn")
check(marco("w1").props.tooltip == "panel.compat_badge", "compat: partial explica el motivo en tooltip")
check(marco("w2").props.border ~= theme.warn(), "compat: grilla full no pinta warn")
check(marco("w3").props.border == theme.warn(), "compat: grilla unsupported pinta warn")

TEST.store.show_compat_warning = false
abrir("compact", 1500, "panel")
check(marco("w1").props.border ~= theme.warn(), "compat: toggle en false no pinta warn")

TEST.store.show_compat_warning = true
TEST.catalog.items[1].compat = nil
abrir("compact", 1500, "panel")
check(marco("w1").props.border ~= theme.warn(), "compat: item sin compat no pinta warn")

-- `status` completa el item en pantalla cuando el catálogo no trae compat.
TEST.status = { running = true, id = "w1", paused = false, compat = { state = "partial" }, cycle = { active = false } }
abrir("compact", 1500, "panel")
check(marco("w1") ~= nil and marco("w1").props.border == theme.warn(), "compat: status completa el item en pantalla")
TEST.reset()

-- Carrusel: mismo borde en el marco de la tira.
TEST.catalog.items[1].compat = { state = "partial" }
abrir("compact", 1500, "panel")
check(marco("w1") ~= nil and marco("w1").props.border == theme.warn() and marco("w1").props.borderWidth == 2,
	"compat: carrusel partial pinta borde warn")
TEST.reset()

-- Paleta por item: el borde base usa el acento; el foco/selección sigue
-- mandando (por eso el carrusel se prueba en un vecino, no en la central).
TEST.store.view.mode = "grid"
TEST.catalog.items[2].colors = { dark = "#ff8800", light = "#ff8800" }
abrir("compact", 1500, "panel")
check(marco("w2") ~= nil and marco("w2").props.border == "#ff8800",
	"colors: grilla pinta el acento del item")
TEST.store.view.mode = "carousel"
abrir("compact", 1500, "panel")
check(marco("w2") ~= nil and marco("w2").props.border == "#ff8800", "colors: carrusel pinta el acento en un vecino")
TEST.catalog.items[2].colors = nil
TEST.reset()

-- ── Búsqueda por color (sólo grilla) ──────────────────────────────────
TEST.store.view.mode = "grid"
TEST.catalog.items[1].colors = { "#ff0000" }
TEST.catalog.items[2].colors = { "#0000ff" }
TEST.catalog.items[3].colors = { "#00ff00" }
abrir("compact", 1500, "panel")
local chip = buscar("column", function(node)
	return node.props.key == "color-22"
end)
check(chip ~= nil, "color: 32 chips en la grilla")
check(buscar("column", function(node)
	return node.props.key == "color-gray"
end) ~= nil, "color: chip de grises")
chip.props.onClick()
check(marco("w2") ~= nil and marco("w1") == nil and marco("w3") == nil, "color: el filtro deja sólo los azules")
local clear = buscar("column", function(node)
	return node.props.key == "color-clear"
end)
clear.props.onClick()
check(marco("w1") ~= nil, "color: limpiar restaura la grilla")
TEST.store.view.mode = "carousel"
abrir("compact", 1500, "panel")
check(buscar("column", function(node)
	return node.props.key == "color-0"
end) == nil, "color: el carrusel no muestra chips")
check(marco("w1") ~= nil, "color: el carrusel no filtra")
TEST.catalog.items[1].colors = nil
TEST.catalog.items[2].colors = nil
TEST.catalog.items[3].colors = nil
TEST.store.view.mode = "grid"
TEST.reset()

-- ── Selección y ciclo ──────────────────────────────────────────────────

abrir("compact", 1500, "panel")
local checks = boton(function(node)
	return node.props.glyph == "checks"
end)
check(checks ~= nil, "botón de selección múltiple")
checks.props.onClick()
check(hayTexto("panel.selected_count"), "barra de ciclo al entrar en selección")
local primera = buscar("column", function(node)
	return node.props.key == "w1"
end)
primera.children[1].props.onClick()
local start = boton(function(node)
	return node.props.text == "panel.cycle_start"
end)
check(start ~= nil, "botón iniciar ciclo")
start.props.onClick()
local req = ultimo()
check(req.action == "cycle_start" and type(req.ids) == "table" and req.ids[1] == "w1", "ciclo: ids seleccionados")
check(req.minutes == 15 and req.order == "sequential", "ciclo: minutos y orden")

TEST.reset()
TEST.store.cycle = { active = true, minutes = 5, order = "random", ids = { "w1", "w2" } }
TEST.status.cycle = { active = true, count = 2, minutes = 5 }
abrir("compact", 1500, "panel")
check(hayTexto("panel.cycle_running"), "ciclo activo: barra con resumen")
check(boton(function(node)
	return node.props.text == "panel.cycle_stop"
end) ~= nil, "ciclo activo: botón detener")
TEST.reset()

-- ── Wallhaven ──────────────────────────────────────────────────────────

TEST.store.source = "wallhaven"
TEST.status.wallhaven = { page = 2, lastPage = 7, loading = false, error = nil }
abrir("compact", 1500, "panel")
check(boton(function(node)
	return node.props.text == "panel.wh_purity_sfw"
end) ~= nil, "wallhaven: chip SFW")
check(boton(function(node)
	return node.props.text == "panel.wh_cat_general"
end) ~= nil, "wallhaven: chip General")
check(boton(function(node)
	return node.props.text == "2/7"
end) ~= nil, "wallhaven: paginador")
local nsfw = boton(function(node)
	return node.props.text == "panel.wh_purity_nsfw"
end)
nsfw.props.onClick()
check(ultimo().action == "set_wallhaven" and ultimo().purity == "101", "wallhaven: chip cambia la pureza")
local next_page = boton(function(node)
	return node.props.glyph == "chevron-right"
end)
next_page.props.onClick()
check(ultimo().action == "set_wallhaven" and ultimo().page == 3, "wallhaven: página siguiente")
check(buscar("select", function(node)
	return type(node.props.options) == "table" and #node.props.options == 7
end) ~= nil, "wallhaven: selector de orden con 7 opciones")

TEST.status.wallhaven.error = "boom"
abrir("compact", 1500, "panel")
check(hayTexto("boom"), "wallhaven: error visible")
TEST.status.wallhaven = { page = 1, lastPage = 1, loading = true }
abrir("compact", 1500, "panel")
check(hayTexto("panel.wh_loading"), "wallhaven: estado de carga")
TEST.reset()

-- R3-2: load-more desde el final de la grilla, una request por lista.
TEST.store.source = "wallhaven"
TEST.store.view.mode = "grid"
TEST.status.wallhaven = { page = 1, lastPage = 9, loading = false, error = nil, has_more = true }
abrir("compact", 1500, "panel")
check(boton(function(node)
	return node.props.key == "wh-more"
end) ~= nil, "wallhaven: botón más")
local scroll_wh = buscar("scroll")
scroll_wh.props.onScroll(999999, 999999)
check(ultimo() ~= nil and ultimo().action == "wallhaven_more", "grid: al llegar al final pide el lote")
local pedidos = #TEST.requests
scroll_wh = buscar("scroll")
scroll_wh.props.onScroll(999999, 999999)
check(#TEST.requests == pedidos, "grid: no repite el lote con la misma lista")

TEST.status.wallhaven = { page = 1, lastPage = 1, loading = false, error = nil, has_more = false }
abrir("compact", 1500, "panel")
check(boton(function(node)
	return node.props.key == "wh-more"
end) == nil, "wallhaven: sin has_more no hay botón más")
TEST.reset()

-- R3-4: el banner es el de la fuente activa y el vacío/pager también.
TEST.store.source = "wallhaven"
TEST.catalog = { items = {}, error = "workshop roto", loading = false }
TEST.status.wallhaven = { page = 2, lastPage = 2, loading = false, error = nil }
abrir("compact", 1500, "panel")
check(not hayTexto("workshop roto"), "wallhaven: no muestra el error del workshop")
check(hayTexto("panel.no_wallhaven"), "wallhaven: vacío propio")
check(boton(function(node)
	return node.props.text == "1/1"
end) ~= nil, "wallhaven: pager 1/1 con 0 resultados")

TEST.status.wallhaven = { page = 1, lastPage = 1, loading = false, error = "rate limit" }
abrir("compact", 1500, "panel")
check(hayTexto("rate limit"), "wallhaven: muestra el error de su fuente")

for _, caso in ipairs({ { "images", "panel.no_images" }, { "videos", "panel.no_videos" } }) do
	TEST.reset()
	TEST.store.source = caso[1]
	TEST.catalog = { items = {} }
	abrir("compact", 1500, "panel")
	check(hayTexto(caso[2]), "vacío con fuente " .. caso[1])
end
TEST.reset()

-- ── Vacío y error de catálogo ──────────────────────────────────────────

TEST.catalog = { items = {} }
abrir("compact", 1500, "panel")
check(hayTexto("panel.no_wallpapers"), "vacío: mensaje")
check(boton(function(node)
	return node.props.text == "panel.refresh"
end) ~= nil, "vacío: acción de reintento")
local vacio = buscar("column", function(node)
	return node.props.height == tokens.layout.empty
end)
check(vacio ~= nil, "vacío: alto bajo (token empty, no 420)")
check(buscar("column", function(node)
	return node.props.height == 420
end) == nil, "vacío: ya no reserva 420 px")

TEST.catalog = {}
abrir("compact", 1500, "panel")
check(hayTexto("panel.list_failed"), "error de catálogo: mensaje")
TEST.reset()

-- ── Opciones ───────────────────────────────────────────────────────────

open_options(nil)
check(hayTexto("panel.defaults"), "opciones: título de valores globales")
check(not hayTexto("engine.fps"), "opciones: fps ya no está en Playback")
check(hayTexto("engine.volume"), "opciones: campo volume")
check(hayTexto("engine.section_image"), "opciones: bloque Image")
check(not hayTexto("engine.scaling"), "opciones: Image cerrado por defecto")
check(hayTexto("engine.section_performance"), "opciones: bloque Performance")
check(not hayTexto("engine.disable_particles"), "opciones: Performance cerrado por defecto")
check(not hayTexto("engine.disable_mouse"), "opciones: Input cerrado por defecto")
check(not hayTexto("panel.apply_on"), "opciones: Layout cerrado por defecto")
check(hayTexto("panel.options_layout"), "opciones: sección disposición")
check(hayTexto("panel.settings"), "opciones: sección ajustes")
check(hayTexto("panel.options_wallhaven"), "opciones: sección wallhaven")
check(not hayTexto("engine.section_advanced"), "opciones: sin bloque Avanzado (flags retirados)")

-- Abrir los bloques largos para el resto del caso (Input queda cerrado).
abrir_seccion("engine.section_image")
abrir_seccion("engine.section_performance")
abrir_seccion("panel.options_wallhaven")
abrir_seccion("panel.options_layout")
abrir_seccion("panel.settings")
check(hayTexto("engine.scaling"), "opciones: Image abierto muestra scaling")
-- El mismo header vuelve a cerrar el bloque.
abrir_seccion("engine.section_image")
check(not hayTexto("engine.scaling"), "opciones: Image se vuelve a cerrar")
abrir_seccion("engine.section_image")
check(hayTexto("engine.scaling"), "opciones: Image reabre")
check(hayTexto("engine.disable_particles"), "opciones: Performance abierto muestra partículas")
check(hayTexto("engine.fps"), "opciones: Performance muestra el fps")
check(hayTexto("settings.layout.apply_on"), "opciones: Layout abierto muestra aplicar en")
check(not hayTexto("engine.disable_mouse"), "opciones: Input sigue cerrado")

-- Scroll real: alto calculado desde el max_height, nunca 820 fijos.
local opt_scroll = buscar("scroll", function(node)
	return node.props.key == "options-scroll"
end)
check(opt_scroll ~= nil, "opciones: scroll presente")
check(type(opt_scroll.props.onScroll) == "function", "opciones: el scroll recibe la rueda")
check(opt_scroll.props.height == options.viewport(options.PANEL_MAX_H), "opciones: viewport = alto disponible")
check(opt_scroll.props.height <= options.PANEL_MAX_H - options.OPTIONS_CHROME_H, "opciones: viewport no pasa el alto disponible")
check(opt_scroll.props.height < options.OPTIONS_MAX_H, "opciones: ya no pide 820 fijos")
check(options.viewport(900) <= 900 - options.OPTIONS_CHROME_H, "opciones: viewport escala con el alto")
check(options.viewport(300) >= 200, "opciones: viewport tiene piso usable")

local sliders = {}
walk(arbol, function(node)
	if node.__name == "slider" then
		sliders[#sliders + 1] = node
	end
end)
-- 2 de engine (fps, volume) + 3 de carrusel + 3 del arco (caída, piso, lift)
-- + 3 de grilla + 2 de ajustes.
check(#sliders == 13, "opciones: 13 sliders exactos")

-- El tope del ancho de tarjeta sale del panel ABIERTO y de la celda real, no del
-- máximo del manifiesto ni de una cuenta paralela: un slider que pide más de lo
-- que la vista dibuja vuelve a mentir.
local function slider_of(label: string): any
	local found: any = nil
	walk(arbol, function(node)
		if found ~= nil or node.__name ~= "row" then
			return
		end
		local labeled = false
		for _, child in ipairs(node.children or {}) do
			if child.__name == "label" and child.props.text == label then
				labeled = true
			end
		end
		if labeled then
			for _, child in ipairs(node.children or {}) do
				if child.__name == "slider" then
					found = child
				end
			end
		end
	end)
	return found
end

local car_w_slider = slider_of("settings.layout.carousel_w")
check(car_w_slider ~= nil, "opciones: slider de ancho del carrusel localizable")
if car_w_slider ~= nil then
	local spacing_now = tonumber(TEST.store.view.spacing) or 0
	-- El tope es la CENTRAL (la carta enfocada): las laterales encogen con la
	-- distancia, así que la central puede ser más ancha que una celda igual.
	local tope = size.maxCentralIn(1500, 5, spacing_now, size.CAROUSEL_FALLOFF_DEFAULT, size.CAROUSEL_MIN_SCALE_DEFAULT)
	check(car_w_slider.props.max == tope, "opciones: tope del slider = la central que entra en el panel abierto")
	check(car_w_slider.props.max < size.maxCard(5, spacing_now), "opciones: el tope no se calcula sobre el panel máximo")
	check(car_w_slider.props.width == tokens.layout.slider, "opciones: slider con el ancho del token")
end
-- Los tres controles del arco: caída, piso de encogimiento y lift.
local falloff_slider = slider_of("settings.layout.carousel_falloff")
local min_scale_slider = slider_of("settings.layout.carousel_min_scale")
local lift_slider = slider_of("settings.layout.carousel_lift")
check(falloff_slider ~= nil and falloff_slider.props.min == 0 and falloff_slider.props.max == 100, "opciones: slider de caída 0..100")
check(min_scale_slider ~= nil and min_scale_slider.props.min == 20 and min_scale_slider.props.max == 100, "opciones: slider de encogimiento 20..100")
check(lift_slider ~= nil and lift_slider.props.min == 0 and lift_slider.props.max == 100, "opciones: slider de lift 0..100")
local grid_w_slider = slider_of("settings.layout.grid_w")
check(grid_w_slider ~= nil, "opciones: slider de ancho de la grilla localizable")
if grid_w_slider ~= nil then
	local celda_real = grid.cellWidths(grid.COLUMNS_MIN, 1500, grid.GAP)[1]
	check(grid_w_slider.props.max == celda_real, "opciones: tope del slider de la grilla = celda real de 2 columnas")
	check(grid.columnsFor(1500, grid_w_slider.props.max, grid.GAP) == grid.COLUMNS_MIN, "opciones: el tope deja la grilla en su piso de columnas")
end
local slots_select = buscar("select", function(node)
	return node.props.key == "carousel-slots"
end)
check(slots_select ~= nil and slots_select.props.width == tokens.layout.select, "opciones: select de slots con el ancho del token")
local fps_slider = nil
walk(arbol, function(node)
	if node.__name == "row" and fps_slider == nil then
		for _, child in ipairs(node.children or {}) do
			if child.__name == "label" and child.props.text == "engine.fps" then
				for _, sibling in ipairs(node.children) do
					if sibling.__name == "row" then
						for _, ctrl in ipairs(sibling.children or {}) do
							if ctrl.__name == "slider" then
								fps_slider = ctrl
							end
						end
					end
				end
			end
		end
	end
end)
check(fps_slider ~= nil, "opciones: slider de fps localizable")
fps_slider.props.onChange(60)
local aplicar = boton(function(node)
	return node.props.text == "engine.apply"
end)
check(aplicar ~= nil, "opciones: botón aplicar")
aplicar.props.onClick()
req = ultimo()
check(req.action == "set_options" and type(req.engine) == "table" and req.engine.fps == 60, "opciones: aplicar manda engine.fps")

local toggles = {}
walk(arbol, function(node)
	if node.__name == "toggle" then
		toggles[#toggles + 1] = node
	end
end)
-- apply_on, view_label, progreso del carrusel, sync_colors, aviso de
-- compatibilidad y debug.
check(#toggles == 11, "opciones: 11 toggles exactos")
local debug_toggle = nil
walk(arbol, function(node)
	if debug_toggle == nil and node.__name == "row" then
		for _, child in ipairs(node.children or {}) do
			if child.__name == "column" then
				for _, grand in ipairs(child.children or {}) do
					if grand.__name == "label" and grand.props.text == "settings.debug.label" then
						for _, sibling in ipairs(node.children) do
							if sibling.__name == "toggle" then
								debug_toggle = sibling
							end
						end
					end
				end
			end
		end
	end
end)
check(debug_toggle ~= nil, "opciones: toggle de debug localizable por etiqueta")
debug_toggle.props.onChange(false)
check(ultimo().action == "set_debug" and ultimo().enabled == true, "opciones: toggle de debug manda enabled=true")

local compat_toggle = nil
walk(arbol, function(node)
	if compat_toggle == nil and node.__name == "row" then
		for _, child in ipairs(node.children or {}) do
			if child.__name == "column" then
				for _, grand in ipairs(child.children or {}) do
					if grand.__name == "label" and grand.props.text == "settings.compat_warning.label" then
						for _, sibling in ipairs(node.children) do
							if sibling.__name == "toggle" then
								compat_toggle = sibling
							end
						end
					end
				end
			end
		end
	end
end)
check(compat_toggle ~= nil, "opciones: toggle de aviso de compatibilidad")
check(compat_toggle.props.checked == true, "opciones: aviso de compatibilidad encendido por defecto")
compat_toggle.props.onChange()
check(ultimo().action == "set_compat_warning" and ultimo().enabled == false, "opciones: apagar el aviso manda enabled=false")

-- Teclas de opciones
local before = buscar("scroll", function(node)
	return node.props.revealKey ~= nil
end).props.revealKey
onKey("Next", true)
local after = buscar("scroll", function(node)
	return node.props.revealKey ~= nil
end).props.revealKey
check(before ~= after and after == "opt-r5", "opciones: PgDn pagina el scroll")

-- Propiedades por wallpaper
TEST.catalog.items[1].props = {
	Author = { value = "Someone", text = "ui_browse_properties_Author" },
	Speed = { value = 1 },
}
open_options("w1")
check(hayTexto("Author"), "propiedades: etiqueta legible")
check(buscar("input", function(node)
	return node.props.key == "prop-Author"
end) ~= nil, "propiedades: input por nombre")
local prop = buscar("input", function(node)
	return node.props.key == "prop-Author"
end)
prop.props.onSubmit("Me")
req = ultimo()
check(req.action == "set_property" and req.id == "w1" and req.name == "Author" and req.value == "Me", "propiedades: submit")
check(not hayTexto("panel.options_layout"), "opciones por wallpaper: sin disposición global")
TEST.reset()

-- ── GPU ────────────────────────────────────────────────────────────────

TEST.store.blocklist = { w2 = { busy_pct = 92, reason = "gpu" } }
open_options("gpu")
check(hayTexto("gpu.title"), "gpu: título")
check(buscar("progress") ~= nil, "gpu: progreso de medición")
check(hayTexto("gpu.busy"), "gpu: carga del bloqueado")
local dump = boton(function(node)
	return node.props.text == "gpu.dump_button"
end)
check(dump ~= nil, "gpu: botón de reporte")
dump.props.onClick()
check(ultimo().action == "report", "gpu: reporte")
local allow = boton(function(node)
	return node.props.text == "gpu.allow"
end)
check(allow ~= nil, "gpu: botón permitir")
allow.props.onClick()
check(ultimo().action == "unblock" and ultimo().id == "w2", "gpu: desbloquear")
TEST.reset()

-- ── Watchers y navegación externa ──────────────────────────────────────

abrir("compact", 1500, "panel")
TEST.store.view.mode = "grid"
TEST.emit("wes_store", TEST.store)
check(buscar("scroll") ~= nil, "watcher de store repinta")

TEST.store.view.mode = "carousel"
TEST.emit("wes_store", TEST.store)
TEST.emit("wes_nav", { delta = 1 })
check(hayTexto("2/20"), "wes_nav mueve el foco")

TEST.emit("wes_screen", { screen = "options" })
check(hayTexto("engine.fps"), "wes_screen abre opciones")
abrir("compact", 1500, "panel")

-- ── Props inválidas ────────────────────────────────────────────────────

local invalidas = 0
walk(arbol, function(node)
	if node.__name == "label" and node.props.width ~= nil then
		invalidas += 1
	end
	if node.props.wrap ~= nil then
		invalidas += 1
	end
end)
check(invalidas == 0, "árbol: sin width en label ni wrap")

local sin_color = 0
walk(arbol, function(node)
	if node.__name == "label" and node.props.color == nil then
		sin_color += 1
	end
end)
check(sin_color == 0, "árbol: todo label tiene color por rol")

check(geometry().desired_entry == "b3l0w/wallpaper:panel_w1300", "geometry: entrada deseada exacta")

-- ── Wrappers reales vs manifest (F3b-06) ──────────────────────────────

TEST.reset()
check(#MANIFEST == 13, "manifest: 13 paneles")
local invocados = 0
for _, panel in ipairs(MANIFEST) do
	local entry = WRAPPERS[panel.file]
	check(entry ~= nil, "wrapper cargado: " .. panel.entry)
	if entry ~= nil and entry.onOpen ~= nil then
		TEST.writes["wes_screen"] = nil
		entry.onOpen({})
		local g = geometry()
		check(g.mode == panel.mode and g.width == panel.width and g.entry == panel.id,
			"wrapper " .. panel.entry .. " abre " .. panel.mode .. "/" .. tostring(panel.width) .. "/" .. panel.id)
		invocados += 1
	end
end
check(invocados == 13, "13 wrappers invocados")

-- ── Widget (F3b-01, F3b-03) ────────────────────────────────────────────

TEST.reset()
onClick()
-- El widget abre el escalón que pide la tira del carril (con la config por
-- defecto son 1300 px: la ventana de 5 cartas con anchos variables entra).
check(TEST.toggled == "b3l0w/wallpaper:panel_w1300", "widget: click abre el escalón que pide la tira")
TEST.config.panel_mode = "float"
onClick()
check(TEST.toggled == "b3l0w/wallpaper:float", "widget: panel_mode float abre :float")

TEST.reset()
TEST.status = { running = true, id = "w1", title = "Un título bastante largo para la barra", cycle = { active = false } }
TEST.config.show_label = true
TEST.emit("wes_status", TEST.status)
check(TEST.bar.text ~= "" and utf8.len(TEST.bar.text) <= 20, "widget: show_label pinta el título corto")
TEST.config.show_label = false
TEST.emit("wes_status", TEST.status)
check(TEST.bar.text == "", "widget: sin show_label sólo el glifo")

-- Derecho con el panel cerrado: publica Opciones y abre en esa pestaña.
TEST.reset()
TEST.status = { running = true, id = "w1", title = "Uno", cycle = { active = false } }
onRightClick()
check(TEST.writes["wes_screen"] ~= nil and TEST.writes["wes_screen"].tab == "options", "widget: derecho publica tab options")
check(TEST.toggled == "b3l0w/wallpaper:panel_w1300", "widget: derecho abre el panel")
onOpen({})
check(hayTexto("engine.fps"), "widget: derecho abre en Opciones")

-- Derecho con el panel abierto: cambia de pestaña sin cerrar.
TEST.writes["wes_panel_open"] = true
TEST.toggled = nil
onRightClick()
check(TEST.toggled == nil, "widget: derecho con panel abierto no cierra")
TEST.emit("wes_screen", TEST.writes["wes_screen"])
check(hayTexto("engine.fps"), "widget: derecho cambia de tab sin cerrar")

-- Medio y rueda.
TEST.reset()
TEST.status = { running = true, id = "w7", title = "Siete", cycle = { active = false } }
onMiddleClick()
check(ultimo().action == "favorite" and ultimo().id == "w7", "widget: medio marca favorito")
onScroll(1, 1, true)
check(TEST.writes["wes_nav"] ~= nil and TEST.writes["wes_nav"].delta == 1, "widget: rueda sin ciclo navega")
TEST.status.cycle = { active = true, count = 2 }
onScroll(1, 1, true)
check(ultimo().action == "apply" and ultimo().id ~= nil, "widget: rueda con ciclo aplica")

-- ── Calentamiento del carrusel (F3b-04) ────────────────────────────────

TEST.reset()
abrir("compact", 1500, "panel")
check(geometry().warm == true, "warm: se activa al abrir")
local opacos = contar("column", function(node)
	return node.props.opacity == 0
end)
check(opacos > 0, "warm: primer render decodifica a tamaño máximo")
onFrameTick(16)
check(geometry().warm == false, "warm: se apaga en el primer frame")
check(contar("column", function(node)
	return node.props.opacity == 0
end) == 0, "warm: después del frame no quedan frames invisibles")

-- ── Ventana del grid (F3b-02) ──────────────────────────────────────────

TEST.reset()
TEST.catalog = { items = {}, source = "engine", loading = false }
for i = 1, 1200 do
	TEST.catalog.items[i] = { id = "g" .. tostring(i), title = "Grid " .. tostring(i), thumb = "/tmp/x.jpg" }
end
TEST.store.view.mode = "grid"
abrir("compact", 1500, "panel")
local function celdas_grid(): number
	return contar("column", function(node)
		return type(node.props.key) == "string" and string.match(node.props.key, "^g%d+$") ~= nil
	end)
end
check(celdas_grid() > 0 and celdas_grid() <= 300, "grid: ventana inicial acotada")
local primera_ventana = celdas_grid()
local scroll_grid = buscar("scroll")
scroll_grid.props.onScroll(999999, 999999)
check(celdas_grid() <= 300, "grid: ventana acotada al llegar al final")
check(buscar("column", function(node)
	return node.props.key == "g1200"
end) ~= nil, "grid: el final del catálogo es alcanzable")
for _ = 1, 50 do
	local s = buscar("scroll")
	s.props.onScroll(999999, 999999)
end
check(celdas_grid() == primera_ventana, "grid: scrollear 50 veces no agranda la ventana")

-- ── Caption del carrusel (F3b-08) ──────────────────────────────────────

TEST.reset()
TEST.catalog.items[1].title = string.rep("á", 30) .. "😀"
abrir("compact", 1500, "panel")
local recortado = buscar("label", function(node)
	return type(node.props.text) == "string" and string.find(node.props.text, "…", 1, true) ~= nil
end)
check(recortado ~= nil, "caption: trunca títulos largos")
check(recortado ~= nil and utf8.len(recortado.props.text) <= 22, "caption: 22 codepoints como máximo")
check(recortado ~= nil and recortado.props.maxWidth ~= nil, "caption: maxWidth en el label")

-- ── Sin hex literales (F3b-12) ─────────────────────────────────────────

local hex_literales = 0
walk(arbol, function(node)
	if type(node.props.fill) == "string" and node.props.fill == "#00000000" then
		hex_literales += 1
	end
end)
check(hex_literales == 0, "árbol: sin el hex transparente literal")

-- ── Resultado ──────────────────────────────────────────────────────────

print(string.format("checks: %d, fallos: %d", pasos, #fallos))
for _, nombre in ipairs(fallos) do
	print("  FALLA: " .. nombre)
end
if #fallos > 0 then
	error("spec del panel en rojo")
end
