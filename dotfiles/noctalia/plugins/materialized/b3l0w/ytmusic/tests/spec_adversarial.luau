--!nocheck
-- Spec adversarial del front de b3l0w/ytmusic.
--
-- Chunk `entries`: host stub + libs puras + engine/vistas + lib/service +
-- mini.luau + widget.luau + este archivo.
--
-- Qué afirma: contratos del front con entradas hostiles. Los fixtures van
-- incrustados (el sandbox de `luau` no tiene io/os) y los hooks reales son
-- `panel.render` (RENDERS.tree), `noctalia.state`, `barWidget`, `noctalia.tr`
-- y las funciones globales que definen las entries (`render`, `onOpen`,
-- `onClick`).
--
-- A diferencia de los specs anteriores, acá NO se aborta en el primer rojo:
-- se acumulan las fallas y se listan al final, para que una sola corrida dé
-- la matriz completa. El runner igual sale con código distinto de cero.
--
-- ORDEN: primero las superficies (mini/widget), después el engine y al final
-- el service. El service publica feeds al estado (VALUES[home]) y eso
-- pisa los fixtures del engine: por eso va último.

local chequeos = 0
local fallas = {}

local function eq(actual, esperado, etiqueta)
	chequeos += 1
	if actual ~= esperado then
		table.insert(
			fallas,
			etiqueta .. ": esperaba " .. tostring(esperado) .. ", obtuve " .. tostring(actual)
		)
	end
end

local function fallo(etiqueta)
	chequeos += 1
	table.insert(fallas, etiqueta)
end

-- ── recorridas del árbol ─────────────────────────────────────────────

local function nodo(arbol, clave)
	if type(arbol) ~= "table" then
		return nil
	end
	if type(arbol.props) == "table" and arbol.props.key == clave then
		return arbol
	end
	for _, hijo in ipairs(arbol.children or {}) do
		local hit = nodo(hijo, clave)
		if hit ~= nil then
			return hit
		end
	end
	return nil
end

local function nodoConPrefijo(arbol, prefijo)
	if type(arbol) ~= "table" then
		return nil
	end
	if type(arbol.props) == "table" and type(arbol.props.key) == "string" then
		if string.sub(arbol.props.key, 1, #prefijo) == prefijo then
			return arbol
		end
	end
	for _, hijo in ipairs(arbol.children or {}) do
		local hit = nodoConPrefijo(hijo, prefijo)
		if hit ~= nil then
			return hit
		end
	end
	return nil
end

local function porNombre(arbol, nombre)
	if type(arbol) ~= "table" then
		return nil
	end
	if arbol.__name == nombre then
		return arbol
	end
	for _, hijo in ipairs(arbol.children or {}) do
		local hit = porNombre(hijo, nombre)
		if hit ~= nil then
			return hit
		end
	end
	return nil
end

local function textos(arbol, lista)
	if type(arbol) ~= "table" then
		return lista
	end
	if arbol.__name == "label" and type(arbol.props) == "table" and type(arbol.props.text) == "string" then
		table.insert(lista, arbol.props.text)
	end
	for _, hijo in ipairs(arbol.children or {}) do
		textos(hijo, lista)
	end
	return lista
end

local function contiene(lista, texto)
	for _, valor in ipairs(lista) do
		if valor == texto then
			return true
		end
	end
	return false
end

local function tieneGlifo(arbol, nombre)
	if type(arbol) ~= "table" then
		return false
	end
	if arbol.__name == "glyph" and type(arbol.props) == "table" and arbol.props.name == nombre then
		return true
	end
	for _, hijo in ipairs(arbol.children or {}) do
		if tieneGlifo(hijo, nombre) then
			return true
		end
	end
	return false
end

local function botonPorGlifo(arbol, glyph)
	if type(arbol) ~= "table" then
		return nil
	end
	if arbol.__name == "button" and type(arbol.props) == "table" and arbol.props.glyph == glyph then
		return arbol
	end
	for _, hijo in ipairs(arbol.children or {}) do
		local hit = botonPorGlifo(hijo, glyph)
		if hit ~= nil then
			return hit
		end
	end
	return nil
end

local function botonPorTexto(arbol, texto)
	if type(arbol) ~= "table" then
		return nil
	end
	if arbol.__name == "button" and type(arbol.props) == "table" and arbol.props.text == texto then
		return arbol
	end
	for _, hijo in ipairs(arbol.children or {}) do
		local hit = botonPorTexto(hijo, texto)
		if hit ~= nil then
			return hit
		end
	end
	return nil
end

local function propsDe(nodo_)
	if type(nodo_) == "table" and type(nodo_.props) == "table" then
		return nodo_.props
	end
	return {}
end

local function click(nodo_, etiqueta)
	if nodo_ == nil then
		fallo(etiqueta .. ": el botón no existe")
		return
	end
	local p = propsDe(nodo_)
	if type(p.onClick) ~= "function" then
		fallo(etiqueta .. ": el botón no tiene onClick")
		return
	end
	p.onClick()
end

-- ── cli falso (lo leen los módulos de lib/service como global) ───────

CLI = { llamadas = {}, respuestas = {} }

function CLI.reset()
	CLI.llamadas = {}
	CLI.respuestas = {}
end

function CLI.count(comando)
	local total = 0
	for _, llamada in ipairs(CLI.llamadas) do
		if llamada == comando then
			total += 1
		end
	end
	return total
end

cli = {
	json = function(ext, args, cb)
		local comando = args[1] or ""
		table.insert(CLI.llamadas, comando)
		local respuesta = CLI.respuestas[comando]
		local valor = nil
		local err = "sin respuesta para " .. comando
		if respuesta ~= nil then
			if type(respuesta) == "string" then
				err = respuesta
			else
				valor = respuesta
				err = nil
			end
		end
		cb(valor, err)
	end,
}

-- ── helpers ──────────────────────────────────────────────────────────

local function config(clave, valor)
	CONFIG[clave] = valor
end

-- Dispara todos los watchers registrados para la clave. El engine es el
-- único que observa las claves de feed; el player lo observan el engine, el
-- mini y el widget (por eso el stub guarda la lista).
local function disparar(clave, valor)
	VALUES[clave] = valor
	for _, watcher in ipairs(WATCHER_LISTS[clave] or {}) do
		watcher(valor)
	end
end

local function filas(cantidad)
	local lista = {}
	for i = 1, (cantidad or 8) do
		table.insert(lista, {
			videoId = "v" .. tostring(i),
			title = "Tema " .. tostring(i),
			artist = "Artista",
			duration = "3:00",
			rank = i,
		})
	end
	return lista
end

local function abrir(modo)
	engine.open({}, modo or "compact")
	return RENDERS.tree
end

-- El mini pinta con su propio ciclo: el watcher actualiza su snapshot y
-- `onOpen` lo abre (el render real lo dispara la entry).
local function pintarMini(jugador)
	MINI_WATCHER(jugador)
	onOpen({})
	return RENDERS.tree
end

-- El widget se repinta con su watcher del player.
local function pintarWidget(jugador)
	WIDGET_WATCHER(jugador)
	return BARWIDGET
end

-- ══════════════════════════════════════════════════════════════════════
-- 1. NONCES DE LAS SUPERFICIES (mini y widget)
-- ══════════════════════════════════════════════════════════════════════

local arbolMini = pintarMini({})
local botonNext = nodo(arbolMini, "mini-next")
eq(botonNext ~= nil, true, "mini: hay botón de siguiente")
PANEL_CALLS = {}
click(botonNext, "mini: click en siguiente")
local reqMini1 = VALUES[keys.state.request]
eq(type(reqMini1), "table", "mini: el request se publica como tabla")
eq(reqMini1.action, "next", "mini: la acción viaja en el request")
local nonceMini1 = reqMini1.nonce
eq(
	type(nonceMini1) == "string" and nonceMini1:match("^%d+:m:%d+$") ~= nil,
	true,
	"mini: el nonce lleva el prefijo de superficie m y el contador"
)
eq(type(nonceMini1) == "string" and nonceMini1:match(":%d+$"), ":1", "mini: el contador arranca en 1")
eq(
	type(nonceMini1) == "string" and nonceMini1:match("^%d+:(%a+):%d+$"),
	"m",
	"mini: el tag del nonce es la superficie m"
)

click(botonNext, "mini: segundo click en siguiente")
local reqMini2 = VALUES[keys.state.request]
eq(
	type(reqMini2.nonce) == "string" and reqMini2.nonce:match(":%d+$"),
	":2",
	"mini: el contador avanza"
)
eq(reqMini2.nonce == nonceMini1, false, "mini: dos envíos no comparten nonce")

-- El widget numera aparte y con otro prefijo de superficie.
onMiddleClick()
local reqWidget1 = VALUES[keys.state.request]
eq(reqWidget1.action, "pause", "widget: el medio publica pause")
local nonceWidget1 = reqWidget1.nonce
eq(
	type(nonceWidget1) == "string" and nonceWidget1:match("^%d+:w:%d+$") ~= nil,
	true,
	"widget: el nonce lleva el prefijo de superficie w y el contador"
)
eq(
	type(nonceWidget1) == "string" and nonceWidget1:match(":%d+$"),
	":1",
	"widget: el contador del widget arranca en 1"
)
eq(
	type(nonceWidget1) == "string" and nonceWidget1:match("^%d+:(%a+):%d+$"),
	"w",
	"widget: el tag del nonce es la superficie w"
)
onRightClick()
local reqWidget2 = VALUES[keys.state.request]
eq(reqWidget2.action, "next", "widget: el derecho publica next")
eq(
	type(reqWidget2.nonce) == "string" and reqWidget2.nonce:match(":%d+$"),
	":2",
	"widget: el contador del widget avanza"
)

-- Dos superficies distintas no se pisan aunque comparten el mismo ms.
eq(nonceWidget1 == nonceMini1, false, "superficies: mini y widget no comparten nonce")
eq(
	type(nonceWidget1) == "string" and nonceWidget1:match("^%d+:(%a+):%d+$") ~= "m",
	true,
	"superficies: el nonce del widget no es el del mini"
)

-- ══════════════════════════════════════════════════════════════════════
-- 2. MINI: título, artista, vacío, portada, scrubber, expand y reloj
-- ══════════════════════════════════════════════════════════════════════

arbolMini = pintarMini({ title = "Canción", artist = "Artista", playing = true, position = 61, duration = 180 })
local wrap = nodo(arbolMini, "mini-title-wrap")
eq(wrap ~= nil, true, "mini: hay bloque de título")
local textosMini = textos(wrap, {})
eq(textosMini[1], "Canción", "mini: el título es el del player")
eq(textosMini[2], "Artista", "mini: el artista es el del player")

-- Sin nada sonando: el copy sale del i18n, no de un literal.
arbolMini = pintarMini({})
textosMini = textos(nodo(arbolMini, "mini-title-wrap"), {})
eq(textosMini[1], "panel.nothing_playing", "mini: el título vacío usa panel.nothing_playing")
eq(textosMini[2], "", "mini: sin artista no hay línea de artista")
eq(contiene(TR_CALLS, "panel.nothing_playing"), true, "mini: el copy vacío se pide al i18n")

-- La portada: placeholder con tokens.layout.miniCover, nunca un image.
arbolMini = pintarMini({})
local filaCover = nodo(arbolMini, "mini-cover")
eq(filaCover ~= nil, true, "mini: hay fila de portada")
local cover = filaCover and filaCover.children[1]
eq(type(cover) == "table" and cover.__name or "nil", "column", "mini: sin thumb la portada es un placeholder")
eq(propsDe(cover).width, tokens.layout.miniCover, "mini: el placeholder usa tokens.layout.miniCover")
eq(propsDe(cover).height, tokens.layout.miniCover, "mini: el alto del placeholder usa tokens.layout.miniCover")
eq(porNombre(arbolMini, "image"), nil, "mini: sin thumb no hay image")

-- Con thumb: un image con la ruta local.
arbolMini = pintarMini({ thumb_path = "/tmp/portada.png" })
local imagen = porNombre(arbolMini, "image")
eq(imagen ~= nil, true, "mini: con thumb hay image")
eq(propsDe(imagen).path, "/tmp/portada.png", "mini: la portada usa la ruta local")
eq(propsDe(imagen).width, tokens.layout.miniCover, "mini: la portada real usa tokens.layout.miniCover")

-- El placeholder no está hardcodeado: si cambia el token, cambia el dibujo.
local miniCoverOriginal = tokens.layout.miniCover
tokens.layout.miniCover = 111
arbolMini = pintarMini({})
filaCover = nodo(arbolMini, "mini-cover")
cover = filaCover and filaCover.children[1]
eq(propsDe(cover).width, 111, "mini: la medida sale del token, no de un literal")
tokens.layout.miniCover = miniCoverOriginal

-- El scrubber: lo decide el estado, no el texto del título.
local function scrubberHabilitado(jugador)
	local arbol = pintarMini(jugador)
	local slider = nodo(arbol, "mini-seek-slider")
	if slider == nil then
		fallo("mini: no hay scrubber")
		return nil
	end
	return propsDe(slider).enabled
end

eq(scrubberHabilitado({ playing = true, duration = 180 }), true, "mini: scrubber con playing")
eq(scrubberHabilitado({ starting = true, duration = 180 }), true, "mini: scrubber con starting")
eq(scrubberHabilitado({ playing = true, duration = 0 }), false, "mini: sin duración no hay scrubber")
eq(
	scrubberHabilitado({ title = "Nada sonando", playing = true, duration = 180 }),
	true,
	"mini: un tema llamado como el copy no deshabilita el scrubber"
)

-- El reloj del mini.
arbolMini = pintarMini({ playing = true, position = 61, duration = 180 })
local tiempos = nodo(arbolMini, "mini-times")
eq(tiempos ~= nil, true, "mini: hay fila de tiempos")
local textosTiempos = textos(tiempos, {})
eq(textosTiempos[1], "1:01", "mini: el reloj muestra la posición")
eq(textosTiempos[2], "3:00", "mini: el reloj muestra la duración")

-- El reloj del mini con pistas de más de una hora: tiene que ser el mismo
-- reloj que usa el panel (format.clock), no uno propio más corto.
arbolMini = pintarMini({ playing = true, position = 3723, duration = 3723 })
textosTiempos = textos(nodo(arbolMini, "mini-times"), {})
eq(
	textosTiempos[1],
	format.clock(3723),
	"mini: el reloj del mini coincide con format.clock en pistas de más de una hora"
)

-- Expandir: abre el panel full (no toggle, no el service).
PANEL_CALLS = {}
click(nodo(arbolMini, "btn-expand-full"), "mini: click en expandir")
eq(#PANEL_CALLS, 1, "mini: expandir llama al host una vez")
eq(PANEL_CALLS[1].kind, "open", "mini: expandir usa openPanel")
eq(PANEL_CALLS[1].id, keys.entry("full"), "mini: expandir abre la entry full")

-- ══════════════════════════════════════════════════════════════════════
-- 3. WIDGET: tooltip i18n, click según panel_mode, show_label y glyph
-- ══════════════════════════════════════════════════════════════════════

local widget = pintarWidget({ title = "Canción", artist = "Artista", playing = false, paused = true })
eq(
	type(widget.tooltip) == "string" and widget.tooltip:find("widget.paused", 1, true) ~= nil,
	true,
	"widget: el tooltip de pausa sale de widget.paused"
)
eq(
	type(widget.tooltip) == "string" and widget.tooltip:find("widget.stopped", 1, true) == nil,
	true,
	"widget: con pausa no aparece widget.stopped"
)
eq(contiene(TR_CALLS, "widget.paused"), true, "widget: la etiqueta de pausa se pide al i18n")

widget = pintarWidget({ title = "Canción", artist = "Artista", playing = false })
eq(
	type(widget.tooltip) == "string" and widget.tooltip:find("widget.stopped", 1, true) ~= nil,
	true,
	"widget: el tooltip de parado sale de widget.stopped"
)
eq(contiene(TR_CALLS, "widget.stopped"), true, "widget: la etiqueta de parado se pide al i18n")

widget = pintarWidget({ title = "Canción", artist = "Artista", playing = true })
eq(
	type(widget.tooltip) == "string"
		and widget.tooltip:find("widget.paused", 1, true) == nil
		and widget.tooltip:find("widget.stopped", 1, true) == nil,
	true,
	"widget: reproduciendo no marca ni pausa ni parado"
)

-- El click abre el panel del ajuste panel_mode (nunca el mini).
local modos = {
	{ modo = "compact", id = "b3l0w/ytmusic:panel" },
	{ modo = "float", id = "b3l0w/ytmusic:float" },
	{ modo = "full", id = "b3l0w/ytmusic:full" },
}
for _, caso in ipairs(modos) do
	config("panel_mode", caso.modo)
	PANEL_CALLS = {}
	onClick()
	eq(#PANEL_CALLS, 1, "widget: el click llama al host una vez (" .. caso.modo .. ")")
	eq(PANEL_CALLS[1].kind, "open", "widget: el click usa openPanel (" .. caso.modo .. ")")
	eq(PANEL_CALLS[1].id, caso.id, "widget: el click abre el panel del ajuste (" .. caso.modo .. ")")
end
config("panel_mode", nil)

-- show_label: con el ajuste apagado no hay texto; con pause, el prefijo.
config("show_label", false)
widget = pintarWidget({ title = "Canción", playing = true })
eq(widget.text, "", "widget: sin show_label no hay texto en la barra")
config("show_label", true)
widget = pintarWidget({ title = "Canción", playing = true })
eq(widget.text, "Canción", "widget: con show_label el título va en la barra")
widget = pintarWidget({ title = "Canción", playing = false, paused = true })
eq(widget.text, "⏸ Canción", "widget: en pausa el texto lleva el prefijo")
config("show_label", nil)

-- Glyph: el ajuste manda; sin ajuste, el del plugin.
config("glyph", "music")
widget = pintarWidget({})
eq(widget.glyph, "music", "widget: el glyph sale del ajuste")
config("glyph", nil)
widget = pintarWidget({})
eq(widget.glyph, "brand-youtube", "widget: sin ajuste el glyph es el del plugin")

-- ══════════════════════════════════════════════════════════════════════
-- 4. ESTADOS DEL FEED: carga, error, vacío y el vacío de la cola
-- ══════════════════════════════════════════════════════════════════════

VALUES[keys.state.home] = { kind = "home", title = "Inicio", items = filas(), continuation = "" }
VALUES[keys.state.status] = { busy = false }
VALUES[keys.state.screen] = { screen = "home" }
abrir("compact")

-- Carga: el nodo del loader con el copy de carga.
VALUES[keys.state.home] = { kind = "home", title = "Inicio", items = {}, loading = true }
disparar(keys.state.home, VALUES[keys.state.home])
local arbolFeed = RENDERS.tree
eq(tieneGlifo(arbolFeed, "loader"), true, "feed: cargando dibuja el loader")
eq(contiene(textos(arbolFeed, {}), "panel.loading"), true, "feed: el copy de carga es panel.loading")

-- Error: glifo de error y botón de reintento.
VALUES[keys.state.home] = { kind = "home", title = "Inicio", items = {}, error = "boom" }
disparar(keys.state.home, VALUES[keys.state.home])
arbolFeed = RENDERS.tree
eq(tieneGlifo(arbolFeed, "alert-circle"), true, "feed: el error dibuja alert-circle")
eq(contiene(textos(arbolFeed, {}), "boom"), true, "feed: el error muestra su mensaje")
local retry = botonPorTexto(arbolFeed, "panel.retry")
eq(retry ~= nil, true, "feed: el error trae botón de reintento")
VALUES[keys.state.request] = nil
click(retry, "feed: click en reintentar")
eq(VALUES[keys.state.request].action, "home", "feed: el reintento pide la vista que falló")

-- Vacío: el copy genérico y el reintento.
VALUES[keys.state.home] = { kind = "home", title = "Inicio", items = {} }
disparar(keys.state.home, VALUES[keys.state.home])
arbolFeed = RENDERS.tree
local textosVacio = textos(arbolFeed, {})
eq(contiene(textosVacio, "panel.empty"), true, "feed: el vacío usa panel.empty")
eq(contiene(textosVacio, "panel.queue_empty"), false, "feed: el vacío de un feed no usa el copy de la cola")
eq(botonPorTexto(arbolFeed, "panel.retry") ~= nil, true, "feed: el vacío trae botón de reintento")

-- Cola vacía: copy propio y reintento contra la cola, no contra home.
VALUES[keys.state.screen] = { screen = "queue" }
VALUES[keys.state.queue] = { session = "", seed = "", items = {}, cursor = 0 }
VALUES[keys.state.status] = { busy = false }
abrir("compact")
arbolFeed = RENDERS.tree
local textosCola = textos(arbolFeed, {})
eq(contiene(textosCola, "panel.queue_empty"), true, "cola: el vacío usa panel.queue_empty")
eq(contiene(textosCola, "panel.empty"), false, "cola: el vacío no usa el copy genérico")
retry = botonPorTexto(arbolFeed, "panel.retry")
eq(retry ~= nil, true, "cola: el vacío trae botón de reintento")
VALUES[keys.state.request] = nil
click(retry, "cola: click en reintentar")
eq(VALUES[keys.state.request].action, "queue", "cola: el reintento pide la cola, no home")

-- ══════════════════════════════════════════════════════════════════════
-- 5. state.get ESTRICTO: las vistas locales no piden una clave nil
-- ══════════════════════════════════════════════════════════════════════

for _, pantalla in ipairs({ "discover", "offline", "library", "settings" }) do
	VALUES[keys.state.screen] = { screen = pantalla }
	VALUES[keys.state.status] = { busy = false }
	local ok, res = pcall(abrir, "compact")
	if ok then
		eq(true, true, "state.get: " .. pantalla .. " renderiza sin clave no-string")
	else
		eq("sin error", tostring(res), "state.get: " .. pantalla .. " renderiza sin clave no-string")
	end
	eq(RENDERS.tree ~= nil, true, "state.get: " .. pantalla .. " dibuja algo")
end
VALUES[keys.state.screen] = { screen = "home" }

-- ══════════════════════════════════════════════════════════════════════
-- 6. BÚSQUEDA: el watcher usa value.query, no value.title
-- ══════════════════════════════════════════════════════════════════════

VALUES[keys.state.screen] = { screen = "search" }
VALUES[keys.state.search] = { kind = "search", title = "", query = "", items = {} }
VALUES[keys.state.status] = { busy = false }
abrir("compact")

disparar(
	keys.state.search,
	{ kind = "search", query = "rock", title = "Resultados de rock", items = {} }
)
local arbolSearch = RENDERS.tree
local input = porNombre(arbolSearch, "input")
eq(input ~= nil, true, "búsqueda: hay input")
eq(propsDe(input).value, "rock", "búsqueda: el input conserva la consulta tipeada")
eq(
	propsDe(input).value ~= "Resultados de rock",
	true,
	"búsqueda: el título decorado no reescribe el input"
)
eq(
	type(propsDe(input).key) == "string" and propsDe(input).key:match("^search%-input%-%d+$") ~= nil,
	true,
	"búsqueda: el input se re-siembra con la revisión de la consulta"
)

-- ══════════════════════════════════════════════════════════════════════
-- 7. REFRESCO POR VISTA: la acción depende de la vista
-- ══════════════════════════════════════════════════════════════════════

local refrescoDe = { { "home", "home" }, { "charts", "charts" }, { "search", "search" }, { "queue", "queue" } }

for _, caso in ipairs(refrescoDe) do
	local vista, accion = caso[1], caso[2]
	VALUES[keys.state.screen] = { screen = vista }
	VALUES[keys.state.status] = { busy = false }
	VALUES[keys.state.home] = { kind = "home", title = "Inicio", items = filas(), continuation = "" }
	VALUES[keys.state.charts] = { kind = "charts", title = "Charts", items = filas(), continuation = "" }
	VALUES[keys.state.search] = { kind = "search", title = "Resultados", query = "rock", items = filas(), continuation = "" }
	VALUES[keys.state.queue] = { session = "s1", seed = "", items = filas(), cursor = 0 }
	abrir("compact")
	local header = nodo(RENDERS.tree, "header")
	eq(header ~= nil, true, "refresco: hay cabecera en " .. vista)
	local boton = botonPorGlifo(header, "refresh")
	eq(boton ~= nil, true, "refresco: hay botón de refresco en " .. vista)
	eq(propsDe(boton).enabled, true, "refresco: el botón está habilitado en " .. vista)
	VALUES[keys.state.request] = nil
	click(boton, "refresco: click en " .. vista)
	eq(VALUES[keys.state.request].action, accion, "refresco: en " .. vista .. " manda " .. accion)
end

for _, vista in ipairs({ "library", "settings", "discover", "offline" }) do
	VALUES[keys.state.screen] = { screen = vista }
	VALUES[keys.state.status] = { busy = false }
	abrir("compact")
	local header = nodo(RENDERS.tree, "header")
	eq(header ~= nil, true, "refresco: hay cabecera en " .. vista)
	local boton = botonPorGlifo(header, "refresh")
	eq(boton ~= nil, true, "refresco: hay botón de refresco en " .. vista)
	eq(propsDe(boton).enabled, false, "refresco: el botón está deshabilitado en " .. vista)
	VALUES[keys.state.request] = { sentinel = true }
	click(boton, "refresco: click en " .. vista)
	eq(
		VALUES[keys.state.request].sentinel,
		true,
		"refresco: en " .. vista .. " no se manda ninguna acción"
	)
end

VALUES[keys.state.screen] = { screen = "home" }

-- ══════════════════════════════════════════════════════════════════════
-- 8. GEOMETRÍA ÚNICA: rowHeight, feedGap y miniCover
-- ══════════════════════════════════════════════════════════════════════

for _, densidad in ipairs({ "compact", "cozy", "comfortable" }) do
	config("density", densidad)
	VALUES[keys.state.screen] = { screen = "home" }
	VALUES[keys.state.status] = { busy = false }
	VALUES[keys.state.home] = { kind = "home", title = "Inicio", items = filas(), continuation = "" }
	abrir("compact")
	local fila = nodoConPrefijo(RENDERS.tree, "feed-")
	eq(fila ~= nil, true, "geometría: hay filas en " .. densidad)
	eq(
		propsDe(fila).height,
		size.rowHeight(densidad),
		"geometría: el alto de fila sale de panel_size (" .. densidad .. ")"
	)
	eq(
		propsDe(fila).height,
		tokens.row[densidad],
		"geometría: el alto de fila es el del token de densidad (" .. densidad .. ")"
	)
	local scroll = nodo(RENDERS.tree, "home-scroll")
	eq(scroll ~= nil, true, "geometría: hay scroll del feed en " .. densidad)
	eq(propsDe(scroll).gap, size.FEED_GAP, "geometría: el gap del feed es panel_size.FEED_GAP (" .. densidad .. ")")
end
config("density", nil)

-- ══════════════════════════════════════════════════════════════════════
-- 9. DEDUPE DE NONCES: no consecutivo y ventana de 32
-- ══════════════════════════════════════════════════════════════════════

-- El service es lo último: publicar un feed pisa VALUES[home].

CLI.reset()
CLI.respuestas.home = { title = "Inicio", items = {}, continuation = "" }
state.S.busy = false
state.S.seenNonces = nil
state.S.seenNonceOrder = nil

actions.handle({ action = "home", nonce = "dd-a" })
eq(CLI.count("home"), 1, "dedupe: la primera acción corre")
actions.handle({ action = "home", nonce = "dd-b" })
eq(CLI.count("home"), 2, "dedupe: una nonce distinta corre")
actions.handle({ action = "home", nonce = "dd-a" })
eq(CLI.count("home"), 2, "dedupe: la segunda A (no consecutiva) se descarta")

-- La ventana recuerda 32: la más vieja se cae, la más reciente se recuerda.
local total = CLI.count("home")
for i = 1, 33 do
	actions.handle({ action = "home", nonce = "win-" .. tostring(i) })
end
eq(CLI.count("home"), total + 33, "dedupe: 33 nonces distintas corren")
actions.handle({ action = "home", nonce = "win-1" })
eq(CLI.count("home"), total + 34, "dedupe: la nonce más vieja salió de la ventana de 32")
actions.handle({ action = "home", nonce = "win-33" })
eq(CLI.count("home"), total + 34, "dedupe: la nonce más reciente sigue en la ventana")

-- ══════════════════════════════════════════════════════════════════════
-- 10. AUTOPLAY SIN SESIÓN: ended → next → radio → ended avanza dos veces
-- ══════════════════════════════════════════════════════════════════════

CLI.reset()
CLI.respuestas.status = {
	playing = true,
	videoId = "v1",
	title = "Primera",
	ended = true,
	duration = 180,
	position = 180,
}
CLI.respuestas.radio = {
	id = "ses1",
	seed = "v1",
	cursor = 0,
	queue = { { videoId = "v1", title = "Primera" } },
}
CLI.respuestas.play = { playing = true, videoId = "v1", title = "Primera", pid = 1 }
CLI.respuestas.next = {
	cursor = 1,
	session = "ses1",
	song = { videoId = "v2" },
	queueLength = 3,
	player = { playing = true, videoId = "v2" },
}

state.S.busy = false
state.S.session = ""
state.S.advancing = false
state.S.player = { playing = true, videoId = "v1", title = "Primera" }
state.ensureDataDir()

playback.refreshPlayer()
eq(CLI.count("radio"), 1, "autoplay: sin sesión, ended dispara la radio")
eq(state.S.advancing, false, "autoplay: la bandera advancing queda limpia tras el avance")
eq(state.S.session, "ses1", "autoplay: la radio abre sesión")

playback.refreshPlayer()
eq(CLI.count("next"), 1, "autoplay: el segundo ended vuelve a avanzar")
eq(state.S.advancing, false, "autoplay: la bandera advancing queda limpia tras el segundo avance")

-- ── resultado ─────────────────────────────────────────────────────────

if #fallas == 0 then
	print("   " .. tostring(chequeos) .. "/" .. tostring(chequeos) .. " checks OK")
	print("  entries OK")
else
	print(
		"   "
			.. tostring(chequeos - #fallas)
			.. "/"
			.. tostring(chequeos)
			.. " checks, "
			.. tostring(#fallas)
			.. " fallas"
	)
	for _, mensaje in ipairs(fallas) do
		print("  FAIL " .. mensaje)
	end
	error("entries: " .. tostring(#fallas) .. " fallas")
end
