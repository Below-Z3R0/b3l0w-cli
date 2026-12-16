--!strict
-- Engine de la pantalla de b3l0w/ytmusic: Home, Charts, Search, Queue/Now playing.
--
-- Acá vive el estado que la pantalla comparte con el service (`noctalia.state`)
-- y el ciclo de vida del panel (open/close/key/frameTick). El engine arma el
-- árbol y llama a `panel.render`: es el ÚNICO dentro de la pantalla (el mini
-- es otra entry, con su propio ciclo).
--
-- El cromo (`chrome.luau`) y el contenido (`content.luau`) reciben el
-- contexto `C` con lo que necesitan; las vistas (`views/*.luau`) no conocen
-- este módulo (eso sería un ciclo).
--
-- Todo lo que se ve viene del service por `noctalia.state`; el panel NUNCA
-- lanza procesos. Las portadas son rutas locales que bajó el CLI (`--thumbs`),
-- porque ui.image no acepta URLs.

local anim = require("../anim.luau")
local chrome = require("./chrome.luau")
local content = require("./content.luau")
local format = require("../format.luau")
local keys = require("../keys.luau")
local nonce = require("../nonce.luau")
local layout = require("../layout.luau")
local playerbar = require("../playerbar.luau")
local prefs = require("../prefs.luau")
local size = require("../panel_size.luau")
local sidebar = require("../sidebar.luau")
local theme = require("../theme.luau")
local tokens = require("../tokens.luau")
local workarea = require("../workarea.luau")
-- Una celda de ancho fijo. El `width` de un label lo descarta el host, así
-- que la columna va dentro de un flex con `width` (el host lo traduce a
-- minWidth = maxWidth): con labels sueltos cada fila arrancaba en una x
-- distinta.
local function celda(texto: any, ancho: number, props: any): any
	return ui.column(layout.colProps(ancho), { ui.label(layout.celdaProps(texto, props)) })
end


local T = noctalia.tr

local HOME_KEY = keys.state.home
local CHARTS_KEY = keys.state.charts
local SEARCH_KEY = keys.state.search
local QUEUE_KEY = keys.state.queue
local PLAYER_KEY = keys.state.player
local STATUS_KEY = keys.state.status
local REQUEST_KEY = keys.state.request
local SCREEN_KEY = keys.state.screen

local FEED_KEY: { [string]: string } = { home = HOME_KEY, charts = CHARTS_KEY, search = SEARCH_KEY }

local function cfg(key: string, fallback: any): any
	local value = noctalia.getConfig(key)
	if value == nil then
		return fallback
	end
	return value
end

-- El modo del panel lo declara el entry al abrir: "full" usa el layout del
-- cliente real (sidebar + playerbar), "float" el compacto con el ancho del
-- panel flotante, "compact" el de siempre.
--
-- No se resuelve por un módulo compartido: `require` cachea el módulo, así
-- que con dos entries el último en cargarse pisa el modo del otro.
-- UNA sola declaración de MODO. Había dos (una antes de `panelMode` y otra
-- después): la segunda creaba un nuevo local que shadowaba al primero, así que
-- `MODO = ...` asignaba a una variable que nadie leía y los tres modos
-- devolvían "compact" con su ancho.
local MODO = "compact"

-- El modo lo declara el ENTRY al abrir (`panel_compact.luau`, `float_panel.luau`
-- o `full.luau`), no el setting: el setting `panel_mode` elige qué entry
-- abre el widget, pero si el usuario abre otro entry desde el launcher, el
-- código calculaba los anchos sobre el panel equivocado.
local function panelMode(): string
	return MODO
end

local function panelModeFull(): boolean
	return MODO == "full"
end

local function rowHeight(): number
	return size.rowHeight(prefs.density())
end

-- El área de trabajo sólo se consulta en "full"; los paneles attached ya
-- traen su tamaño del manifest.
local function work(): { w: number, h: number, x: number, y: number, fallback: boolean }
	return workarea.work()
end

local function workH(): number
	if panelModeFull() then
		return work().h
	end
	return size.maxHeight(panelMode())
end

-- El ancho del contenido: en full lo da el área de trabajo menos el sidebar;
-- en compact/float es la superficie menos el padding que ya inseta el host.
local function panelWidth(): number
	if panelModeFull() then
		return size.contentWidth("full", work().w)
	end
	return size.inner(panelMode())
end

local function panelHeight(): number
	return size.maxHeight(panelMode())
end

-- El alto del cuerpo, ya descontado el cromo; es el viewport del único scroll.
local function bodyHeight(): number
	return size.bodyHeight(panelMode(), workH())
end

-- El alto de la lista paginada: cuerpo menos el pie y su gap.
local function listHeight(): number
	return size.feedHeight(panelMode(), workH())
end

local function pageSize(): number
	return size.pageSize(panelMode(), prefs.density(), workH())
end

local function exactListHeight(): number
	local gap = size.FEED_GAP
	return pageSize() * (rowHeight() + gap) - gap
end

local function rowW(): number
	return panelWidth()
end

-- ── snapshots ────────────────────────────────────────────────────────
-- Se guarda lo que entrega el watcher: `state.get` puede venir un frame atrás.

local SNAP = {
	home = nil :: any,
	charts = nil :: any,
	search = nil :: any,
	queue = nil :: any,
	player = nil :: any,
	status = nil :: any,
}

local S = {
	screen = "home" :: string,
	-- "compact" = el panel de siempre; "full" = el layout del original con
	-- sidebar a la izquierda y playerbar abajo.
	mode = "compact" :: string,
	kind = "home" :: string,
	pages = {} :: { [string]: number },
	query = "" :: string,
	queryRev = 0,
	requestCount = 0,
	anim = { t = 1, from = 0, to = 0, ms = 220 },
	seekDraft = nil :: number?,
	open = false,
}

-- Las vistas del sidebar. El `screen` es la clave que usa el service; las
-- vistas de biblioteca y ajustes son locales (el service no tiene todavía
-- esos comandos) y se muestran con su propio estado vacío.
local TABS = {
	{ id = "home", label = T("panel.tab.home") },
	{ id = "charts", label = T("panel.tab.charts") },
	{ id = "search", label = T("panel.tab.search") },
	{ id = "queue", label = T("panel.tab.queue") },
	{ id = "discover", label = T("panel.tab.discover") },
	{ id = "offline", label = T("panel.tab.offline") },
	{ id = "library", label = T("panel.tab.library") },
	{ id = "settings", label = T("panel.tab.settings") },
}

local function send(payload: any): ()
	S.requestCount += 1
	payload.nonce = nonce.next("e", S.requestCount)
	noctalia.state.set(REQUEST_KEY, payload)
end

local function snapshot(field: string, key: string): { [string]: any }
	local cached = SNAP[field]
	if type(cached) == "table" then
		return cached
	end
	local value = noctalia.state.get(key)
	return type(value) == "table" and value or {}
end

local function feedTable(kind: string): { [string]: any }
	local key = FEED_KEY[kind]
	if key == nil then
		return { items = {} }
	end
	local data = snapshot(kind, key)
	if type(data.items) ~= "table" then
		data.items = {}
	end
	return data
end

local function feedItems(kind: string): { any }
	return feedTable(kind).items
end

local function queueTable(): { [string]: any }
	local data = snapshot("queue", QUEUE_KEY)
	if type(data.items) ~= "table" then
		data.items = {}
	end
	return data
end

local function playerTable(): { [string]: any }
	return snapshot("player", PLAYER_KEY)
end

local function statusTable(): { [string]: any }
	return snapshot("status", STATUS_KEY)
end

-- ── helpers de presentación ──────────────────────────────────────────

local function thumbnail(item: any, size: number): any
	local path = item.thumb
	if type(path) == "string" and path ~= "" then
		return ui.image({ path = path, width = size, height = size, radius = 6, fit = "cover" })
	end
	-- Placeholder sin fill negro: se ve intencional, no como un hueco.
	return ui.box({ width = size, height = size, radius = 6, fill = theme.chip() })
end

local function isPlayingItem(item: any): boolean
	local player = playerTable()
	return tostring(player.videoId or "") ~= "" and tostring(player.videoId) == tostring(item.videoId)
end

local function glyphName(): string
	local value = cfg("glyph", "brand-youtube")
	if type(value) == "string" and value ~= "" then
		return value
	end
	return "brand-youtube"
end

-- ── render (forward declaration: los callbacks lo usan) ──────────────

local render: () -> ()

-- Rearmar la animación: al cambiar de vista o de página el tick tiene que
-- volver a correr; sin esto las filas quedan al 85 % de opacidad.
local function restartAnim(): ()
	S.anim.t = if prefs.animations() then 0 else 1
	if prefs.animations() then
		panel.setNeedsFrameTick(true)
	end
end

-- El contexto que el engine le pasa al cromo y a las vistas: todo lo que
-- necesitan para dibujar, sin que tengan que conocer el engine.
local C: any = {}

-- Cambiar de vista desde el sidebar: pide los datos si la vista está vacía y
-- redibuja. Las vistas que el service todavía no implementa (biblioteca,
-- ajustes) se muestran con su estado vacío local.
local function selectView(id: string): ()
	S.screen = id
	S.pages[id] = 1
	restartAnim()
	local known = false
	for _, tab in ipairs(TABS) do
		if tab.id == id then
			known = true
			break
		end
	end
	if known and id ~= "queue" and id ~= "settings" and id ~= "library"
		and id ~= "offline" and FEED_KEY[id] ~= nil and #feedItems(id) == 0 then
		send({ action = if id == "discover" then "search" else id, query = S.query })
	end
	render()
end

-- ── render ───────────────────────────────────────────────────────────

local lastTrace = ""

render = function(): ()
	local kind = if S.screen == "queue" then "queue" else S.screen
	local items = if kind == "queue" then queueTable().items else feedItems(kind)
	local player = playerTable()
	local first = if type(items) == "table" and type(items[1]) == "table" then tostring(items[1].title or "") else ""
	local trace = string.format(
		"%s|%d|%s|playing=%s|%d/%d|p%d|modo=%s|w=%s",
		tostring(kind),
		#(items or {}),
		string.sub(first, 1, 26),
		tostring(player.playing == true),
		tonumber(player.position) or 0,
		tonumber(player.duration) or 0,
		tonumber(S.pages[kind] or 1) or 1,
		-- El modo y el ancho: la forma de VERIFICAR que el entry pasó el modo
		-- correcto. El float usaba el entry compacto, así que un panel de
		-- 1160 px se renderizaba con la lógica del de 740.
		MODO,
		-- El layout "full" usa flexGrow (sidebar + columna): su ancho lo
		-- pone el manifest (pantalla completa), no el del modo.
		if MODO == "full" then "screen" else tostring(panelWidth())
	)
	if trace ~= lastTrace then
		lastTrace = trace
		noctalia.log("[b3l0w-ytmusic] pantalla=" .. trace)
	end

	-- El cuerpo lo elige el router: `S.screen` → vista.
	local body: any = content.build(C)

	-- Estructura del panel completo, como el original:
	--   fila principal (sidebar + columna derecha) + playerbar abajo.
	-- La playerbar es HERMANA del scroll, nunca hija: dentro del scroll
	-- quedaría fuera de la vista.
	local full = panelModeFull()

	if full then
		local sidebarNode = sidebar.build(C, function(id: string)
			selectView(id)
		end)
		panel.render(ui.column({
			-- En modo full el manifest declara `width = "fill"`: la raíz NO lleva
			-- ancho fijo, o el panel mide 740 px y el contenido queda en un rincón.
			align = "stretch",
			key = "ytmusic-root",
			gap = 0,
			padding = 0,
		}, {
			ui.row({
				key = "main-row",
				align = "stretch",
				gap = tokens.layout.gap,
				padding = tokens.layout.panelPadding,
				height = size.mainHeight("full", workH()),
			}, {
				sidebarNode,
				ui.column({ key = "right-col", width = panelWidth(), minWidth = 0, gap = tokens.layout.gap, align = "stretch" }, {
					chrome.header(C),
					ui.scroll({
						key = "content-scroll",
						height = bodyHeight(),
						width = panelWidth(),
						gap = tokens.layout.gap,
					}, { body }),
				}),
			}),
			playerbar.build(C, player, function(action: string, extra: any)
				local payload: any = { action = action }
				if type(extra) == "table" then
					for key, value in pairs(extra) do
						payload[key] = value
					end
				end
				send(payload)
			end),
		}))
		return
	end

	panel.render(ui.column({
		key = "ytmusic-root",
		gap = tokens.layout.gap,
		width = panelWidth(),
		align = "stretch",
	}, {
		chrome.header(C),
		chrome.tabs(C),
		ui.column({ key = "body", height = bodyHeight(), align = "stretch", gap = 0 }, { body }),
		chrome.controls(C),
	}))
end

-- El contexto que comparten el cromo y las vistas. Se arma UNA vez: las
-- vistas mutan `C.S` (páginas, animación, query) y el engine ve los cambios.
C.t = T
C.cfg = cfg
C.mode = panelMode
C.anims = anim
C.S = S
C.SNAP = SNAP
C.send = send
C.render = render
C.selectView = selectView
C.restartAnim = restartAnim
C.feedGap = size.FEED_GAP
C.feedItems = feedItems
C.feedTable = feedTable
C.queueTable = queueTable
C.playerTable = playerTable
C.statusTable = statusTable
C.pageSize = pageSize
C.rowW = rowW
C.exactListHeight = exactListHeight
C.thumbnail = thumbnail
C.isPlayingItem = isPlayingItem
C.glyphName = glyphName
C.clock = format.clock
C.subtitleOf = format.subtitle
C.celda = celda
C.TABS = TABS
C.theme = theme
C.layout = layout
C.prefs = prefs
C.sidebar = sidebar
C.playerbar = playerbar
-- Helpers de tamaño que también usan las vistas y el cromo.
C.panelWidth = panelWidth
C.panelModeFull = panelModeFull
C.panelHeight = panelHeight
C.rowHeight = rowHeight
C.listHeight = listHeight
C.bodyHeight = bodyHeight
C.thumbSize = tokens.layout.thumb
C.headerHeight = tokens.layout.header
C.tabsHeight = tokens.layout.tabs
C.controlsHeight = tokens.layout.controls
-- En compacto/flotante sólo se muestran las cuatro vistas principales; el
-- resto (biblioteca, ajustes, offline) vive en el sidebar del full.
C.primaryTabs = { TABS[1], TABS[2], TABS[3], TABS[4] }

-- ── animación ────────────────────────────────────────────────────────

local function onFrameTick(delta: any): ()
	if S.anim.t >= 1 or not prefs.animations() then
		panel.setNeedsFrameTick(false)
		return
	end
	local ms = tonumber(delta) or 16
	S.anim.t = math.min(1, S.anim.t + ms / (S.anim.ms or 220))
	render()
	if S.anim.t >= 1 then
		panel.setNeedsFrameTick(false)
	end
end

-- ── ciclo de vida ────────────────────────────────────────────────────

local function open(_context: any, modo: string): ()
	-- "compact" = 740 px, "float" = 1160 px (el mismo layout, más ancho),
	-- "full" = el layout del cliente real con sidebar y playerbar.
	S.open = true
	MODO = if modo == "full" then "full" elseif modo == "float" then "float" else "compact"
	lastTrace = ""
	SNAP.home = noctalia.state.get(HOME_KEY)
	SNAP.charts = noctalia.state.get(CHARTS_KEY)
	SNAP.search = noctalia.state.get(SEARCH_KEY)
	SNAP.queue = noctalia.state.get(QUEUE_KEY)
	SNAP.player = noctalia.state.get(PLAYER_KEY)
	SNAP.status = noctalia.state.get(STATUS_KEY)

	-- Una orden de pantalla pedida por IPC con el panel cerrado no llega por el
	-- watcher (el entry se instancia recién al abrir): se siembra acá.
	local order = noctalia.state.get(SCREEN_KEY)
	if type(order) == "table" and type(order.screen) == "string" and order.screen ~= "" then
		S.screen = order.screen
	end
	restartAnim()

	if S.screen ~= "queue" and FEED_KEY[S.screen] ~= nil and #feedItems(S.screen) == 0 then
		send({ action = S.screen })
	end
	render()
end

local function close(): ()
	S.open = false
	S.seekDraft = nil
end

local function onKeyHandler(chord: string, pressed: boolean): ()
	if not pressed then
		return
	end
	if chord == "g" then
		S.screen = if S.screen == "queue" then "home" else "queue"
		restartAnim()
		render()
	elseif chord == "Prior" or chord == "Next" then
		local kind = if S.screen == "queue" then "queue" else S.screen
		local items = if kind == "queue" then queueTable().items else feedItems(kind)
		local pages = math.max(1, math.ceil(#(items or {}) / pageSize()))
		local page = tonumber(S.pages[kind]) or 1
		if chord == "Next" then
			S.pages[kind] = math.min(pages, page + 1)
		else
			S.pages[kind] = math.max(1, page - 1)
		end
		restartAnim()
		render()
	elseif chord == "Home" then
		S.screen = "home"
		S.pages.home = 1
		restartAnim()
		render()
	end
end

noctalia.state.watch(HOME_KEY, function(value: any)
	SNAP.home = value
	if not S.open then
		return
	end
	if S.screen == "home" then
		render()
	end
end)

noctalia.state.watch(CHARTS_KEY, function(value: any)
	SNAP.charts = value
	if not S.open then
		return
	end
	if S.screen == "charts" then
		render()
	end
end)

noctalia.state.watch(SEARCH_KEY, function(value: any)
	SNAP.search = value
	if not S.open then
		return
	end
	if S.screen == "search" then
		if type(value) == "table" and type(value.query) == "string" then
			if S.query ~= value.query then
				S.queryRev += 1
			end
			S.query = value.query
		end
		render()
	end
end)

noctalia.state.watch(QUEUE_KEY, function(value: any)
	SNAP.queue = value
	if not S.open then
		return
	end
	if S.screen == "queue" then
		render()
	end
end)

noctalia.state.watch(PLAYER_KEY, function(value: any)
	SNAP.player = value
	if not S.open then
		return
	end
	render()
end)

noctalia.state.watch(STATUS_KEY, function(value: any)
	SNAP.status = value
	if not S.open then
		return
	end
	render()
end)

noctalia.state.watch(SCREEN_KEY, function(value: any)
	local order = if type(value) == "table" then value else {}
	local screen = tostring(order.screen or "")
	if screen == "" or not S.open then
		return
	end
	-- Mismo camino que el sidebar: cambia la vista y pide el feed si falta.
	selectView(screen)
end)

-- El entry devuelve un valor no-nil: `full.luau` lo carga con `require` para
-- reutilizar toda la lógica del panel. (El sandbox exige exactamente un
-- valor no-nil.)
return {
	open = open,
	close = close,
	key = onKeyHandler,
	-- `onFrameTick` es global y `require` no lo exporta: el entry lo llama
	-- a través de esta referencia. Sin esto la animación nunca avanzaba
	-- (S.anim.t quedaba en 0) y las filas se quedaban con la opacidad del
	-- primer frame: INVISIBLES.
	frameTick = onFrameTick,
}
