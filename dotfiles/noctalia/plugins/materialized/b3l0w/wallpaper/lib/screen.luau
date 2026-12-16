--!nonstrict
-- Pantalla del plugin: el modo (compact/float), el ancho real de la entrada, las
-- pestañas, el header/footer, el ciclo, las teclas y el reloj de animación.
--
-- No define callbacks globales: `panel.luau`, `float.luau` y los
-- `panel_e<N>.luau` son wrappers que pasan el modo y el ancho al montar. El
-- service es la única fuente de datos: acá sólo se leen snapshots y se publican
-- requests por `wes_request`.
--
-- Las vistas viven en `lib/views/*` y reciben un `ctx` (abajo): un contrato
-- chico para no repetir accesores en cinco archivos. El cromo (header,
-- toolbar, ciclo, vacío) vive en `lib/screen/chrome.luau` y usa el mismo `ctx`.

local keys = require("./keys.luau")
local tokens = require("./tokens.luau")
local theme = require("./theme.luau")
local kit = require("./ui.luau")
local page = require("./layout.luau")
local size = require("./panel_size.luau")
local engine = require("./engine.luau")
local carousel = require("./views/carousel.luau")
local grid = require("./views/grid.luau")
local color = require("./color.luau")
local wallhaven = require("./views/wallhaven.luau")
local options = require("./views/options.luau")
local chrome = require("./screen/chrome.luau")

local T = noctalia.tr

-- Densidad de fila: la usan las vistas que no pasan por `kit`.
local M = {}

-- Ventana de la grilla: tope duro de celdas por render y offset de scroll
-- (la ventana se calcula desde el offset, no crece para siempre).
local MAX_WINDOW = 300
-- Estado de apertura que publica esta pantalla para que el widget sepa si el
-- panel ya está abierto (derecho = Opciones sin cerrarlo).
local PANEL_OPEN_KEY = "wes_panel_open"
-- Spring del foco: crítico (omega=32) — llega rápido, frena y no rebota.
local OMEGA = 32
-- Tolerancias del spring: por debajo de esto el foco ya llegó y la velocidad
-- es ruido (nada que dibujar).
local FOCUS_EPS = 0.008
local VEL_EPS = 0.15
-- Auto-repeat del teclado: primer disparo a los 400 ms y luego cada 90 ms.
local HOLD_DELAY_MS = 400
local HOLD_REPEAT_MS = 90

-- ── estado de la pantalla ──────────────────────────────────────────────

local S: any = {
	open = false,
	mode = "compact",
	-- Ancho real de la entrada que abrió este panel. El host es dueño del
	-- tamaño y no se puede cambiar en runtime: el valor llega del wrapper.
	width = size.BASE_W,
	entry = keys.base_panel,
	-- browse | options
	tab = "browse",
	-- Sección de Opciones que se muestra al entrar (nil = todas).
	optionsId = nil,
	optFocus = nil,
	focus = 0,
	focusTo = 0,
	focusVel = 0,
	-- Filtro por color de la grilla: índice de segmento (0..31), "gray" o nil.
	colorFilter = nil,
	-- Selección múltiple para el ciclo. Vive entre renders; se siembra del
	-- store sólo si hay un ciclo corriendo (ver seedFromStore).
	selected = {},
	selecting = false,
	minutes = 15,
	order = "sequential",
	-- Bloques colapsables de Opciones. Cerrados por defecto; el primero
	-- (Playback) y el diagnóstico de GPU arrancan abiertos. Un grupo ausente
	-- se dibuja cerrado.
	sections = { playback = true, gpu = true },
	draft = {},
	cleared = {},
	-- Valores que el usuario acaba de elegir y el store todavía no confirma.
	pendingView = nil,
	pendingLayout = nil,
	pendingFlags = nil,
	localColumns = nil,
	localSpacing = nil,
	-- Búsqueda local del catálogo (sólo grilla) y de Wallhaven (API).
	search = "",
	searchDirty = false,
	whQuery = "",
	onlyFav = false,
	-- Salida elegida en "Aplicar en": "*" = todas.
	output = "*",
	pageEdit = false,
	gridWindow = nil,
	gridOffset = 0,
	gridStart = 0,
	lastScreenNonce = nil,
	optPage = 1,
	optRows = 0,
	-- Diagnóstico de GPU.
	probeTotal = 0,
	-- Animación.
	anim = 1,
	warm = false,
	hoverDir = 0,
	hoverId = nil,
	lastFirm = nil,
	-- Auto-repeat del teclado: dirección mantenida (-1/1), cuenta desde el
	-- último disparo y delay hasta el próximo.
	holdDir = 0,
	holdMs = 0,
	holdWait = HOLD_DELAY_MS,
	-- Filtros de Wallhaven tal como los publica el service.
	wh = { purity = "100", categories = "all", sorting = "toplist", order = "desc", ratios = "any", page = 1, lastPage = 1, resmode = "atleast", width = "", height = "", hasMore = false },
}

-- Snapshots del service. Vivien fuera de S porque el watcher reemplaza la
-- tabla entera y `state.get` puede devolver el valor anterior.
local SNAP: any = { store = nil, catalog = nil, status = nil }

local requestCount = 0
local render: () -> () = function() end

-- ── accesores ──────────────────────────────────────────────────────────

local function tbl(value: any): any
	return if type(value) == "table" then value else {}
end

local function tr(key: string, subst: any?): string
	if subst then
		return noctalia.tr(key, subst)
	end
	return noctalia.tr(key)
end

local function storeTable(): any
	if type(SNAP.store) == "table" then
		return SNAP.store
	end
	return tbl(noctalia.state.get(keys.store))
end

local function statusTable(): any
	if type(SNAP.status) == "table" then
		return SNAP.status
	end
	return tbl(noctalia.state.get(keys.status))
end

local function catalogTable(): any
	if type(SNAP.catalog) == "table" then
		return SNAP.catalog
	end
	return tbl(noctalia.state.get(keys.catalog))
end

local function config(key: string): any
	local ok, value = pcall(function()
		return noctalia.getConfig(key)
	end)
	if ok then
		return value
	end
	return nil
end

local function send(payload: any): ()
	requestCount += 1
	payload.nonce = tostring(noctalia.nowMs()) .. ":" .. tostring(requestCount)
	if tbl(storeTable()).debug == true then
		local parts: { string } = { "[dbg:panel] send" }
		for key, value in pairs(payload) do
			parts[#parts + 1] = tostring(key) .. "=" .. tostring(value)
		end
		noctalia.log(table.concat(parts, " "))
	end
	noctalia.state.set(keys.request, payload)
end

-- ── catálogo visible ───────────────────────────────────────────────────

local function activeSource(): string
	local source = tbl(storeTable()).source
	if S.pendingSource and S.pendingSource ~= source then
		return S.pendingSource
	end
	if source == "images" or source == "videos" or source == "wallhaven" then
		return source
	end
	return "engine"
end

local function viewMode(): string
	local mode = tbl(tbl(storeTable()).view).mode
	if S.pendingView and S.pendingView ~= mode then
		return S.pendingView
	end
	if mode == "grid" or mode == "carousel" then
		return mode
	end
	return if config("default_view") == "grid" then "grid" else "carousel"
end

local function isFavorite(id: string): boolean
	return tbl(tbl(storeTable()).favorites)[id] == true
end

local function catalogItems(): { any }
	local catalog = catalogTable()
	local items = if type(catalog.items) == "table" then catalog.items else {}
	if S.onlyFav then
		local picked: { any } = {}
		for _, item in ipairs(items) do
			if type(item) == "table" and isFavorite(tostring(item.id)) then
				picked[#picked + 1] = item
			end
		end
		items = picked
	end
	-- Filtro por color: sólo la grilla. Wallhaven también entra: su API no
	-- filtra por color y cada resultado trae sus hex.
	if S.colorFilter ~= nil and viewMode() == "grid" then
		local dark = theme.isDark()
		local picked: { any } = {}
		for _, item in ipairs(items) do
			if type(item) == "table" and color.matches(item, S.colorFilter, dark) then
				picked[#picked + 1] = item
			end
		end
		items = picked
	end
	-- El buscador local filtra la grilla de fuentes locales; en Wallhaven la
	-- consulta va a la API y no se filtra acá.
	if activeSource() == "wallhaven" or viewMode() ~= "grid" then
		return items
	end
	local needle = string.lower(string.gsub(tostring(S.search or ""), "^%s*(.-)%s*$", "%1"))
	if needle == "" then
		return items
	end
	local out: { any } = {}
	for _, item in ipairs(items) do
		local title = string.lower(tostring(item.title or item.id or ""))
		if string.find(title, needle, 1, true) then
			out[#out + 1] = item
		end
	end
	return out
end

local function itemTitle(item: any): string
	if type(item.title) == "string" and item.title ~= "" then
		return item.title
	end
	return tostring(item.id or "")
end

local function findItem(items: { any }, id: any): any?
	if type(id) ~= "string" then
		return nil
	end
	for _, item in ipairs(items) do
		if item.id == id then
			return item
		end
	end
	return nil
end

local function blockEntry(id: string): any?
	local entry = tbl(tbl(storeTable()).blocklist)[id]
	return if type(entry) == "table" then entry else nil
end

local function currentId(): string?
	local status = statusTable()
	return if type(status.id) == "string" and status.id ~= "" then status.id else nil
end

-- ── disposición por modo ───────────────────────────────────────────────

local function storedLayout(mode: string): any
	return tbl(tbl(tbl(storeTable()).view)[mode])
end

local function layoutFor(mode: string): any
	local merged: any = {}
	for key, value in pairs(storedLayout(mode)) do
		merged[key] = value
	end
	local pending = S.pendingLayout
	if type(pending) == "table" then
		local prefix = mode .. "."
		for key, value in pairs(pending) do
			if string.sub(tostring(key), 1, #prefix) == prefix then
				merged[string.sub(tostring(key), #prefix + 1)] = value
			end
		end
	end
	return merged
end

local function setPendingLayout(mode: string, key: string, value: any): ()
	S.pendingLayout = S.pendingLayout or {}
	S.pendingLayout[mode .. "." .. key] = value
end

local function confirmPending(): ()
	if type(S.pendingLayout) == "table" then
		local done: { string } = {}
		for clavel in pairs(S.pendingLayout) do
			local mode, key = string.match(tostring(clavel), "^(%a+)%.(%a+)$")
			if mode and key and storedLayout(mode)[key] == S.pendingLayout[clavel] then
				done[#done + 1] = clavel
			end
		end
		for _, clavel in ipairs(done) do
			S.pendingLayout[clavel] = nil
		end
	end
	if type(S.pendingFlags) == "table" then
		local view = tbl(tbl(storeTable()).view)
		for key, value in pairs(S.pendingFlags) do
			if view[key] == value then
				S.pendingFlags[key] = nil
			end
		end
	end
end

local function viewFlag(key: string): boolean
	if type(S.pendingFlags) == "table" and S.pendingFlags[key] ~= nil then
		return S.pendingFlags[key] == true
	end
	return tbl(tbl(storeTable()).view)[key] ~= false
end

-- ── selección ──────────────────────────────────────────────────────────

local function selectionIndex(id: string): number?
	for index, value in ipairs(S.selected) do
		if value == id then
			return index
		end
	end
	return nil
end

local function isSelected(id: string): boolean
	return selectionIndex(id) ~= nil
end

local function toggleSelection(id: string): ()
	local index = selectionIndex(id)
	if index then
		table.remove(S.selected, index)
	else
		S.selected[#S.selected + 1] = id
	end
end

local function seedFromStore(): ()
	local cycle = tbl(tbl(storeTable()).cycle)
	if cycle.active == true and type(cycle.ids) == "table" then
		local list: { string } = {}
		for _, value in ipairs(cycle.ids) do
			if type(value) == "string" then
				list[#list + 1] = value
			end
		end
		S.selected = list
	else
		S.selected = {}
	end
	local minutes = tonumber(cycle.minutes) or 15
	S.minutes = math.max(1, math.min(120, math.floor(minutes)))
	S.order = if cycle.order == "random" then "random" else "sequential"
	S.selecting = false
end

-- ── navegación del catálogo ────────────────────────────────────────────

local function focusedIndex(): number
	local total = #catalogItems()
	if total == 0 then
		return 0
	end
	return math.max(0, math.min(math.floor(S.focusTo + 0.5), total - 1))
end

local function animationsOn(): boolean
	return config("animations") ~= false
end

-- El spring está vivo mientras el foco no llegó al destino o todavía lleva
-- velocidad: si no, no hay nada que dibujar.
local function springActive(): boolean
	return math.abs(S.focus - S.focusTo) > FOCUS_EPS or math.abs(S.focusVel) > VEL_EPS
end

local function focusTo(index: number): ()
	local items = catalogItems()
	if #items == 0 then
		return
	end
	local target = math.max(0, math.min(math.floor(index + 0.5), #items - 1))
	if target == S.focusTo and not springActive() then
		return
	end
	S.focusTo = target
	if animationsOn() then
		-- La velocidad actual se conserva: interrumpir el spring no lo frena.
		panel.setNeedsFrameTick(true)
	else
		S.focus = target
		S.focusVel = 0
	end
	-- El scroll de la grilla sigue al foco sólo cuando el foco lo pidió: si
	-- `revealKey` viaja en cada render, la rueda vuelve a saltar al enfocado.
	S.revealPending = true
	S.searchDirty = false
	render()
end

-- ── requests de la pantalla ────────────────────────────────────────────

-- La ventana dibujada depende de la lista visible: cambiar de fuente, de
-- búsqueda, de favoritos o de columnas invalida offset y ventana. Sin esto,
-- `gridWindow` crecía para siempre y cada repintado dibujaba miles de celdas.
local function resetGrid(): ()
	S.gridWindow = nil
	S.gridOffset = 0
	S.gridStart = 0
end

local function setSource(next_source: string): ()
	S.pendingSource = next_source
	S.focus, S.focusTo, S.focusVel = 0, 0, 0
	resetGrid()
	send({ action = "set_source", source = next_source })
	render()
end

local function setView(mode: string): ()
	S.pendingView = mode
	resetGrid()
	send({ action = "set_view", mode = mode, spacing = S.localSpacing or tonumber(tbl(tbl(tbl(storeTable()).view)).spacing) })
	render()
end

local function activate(item: any): ()
	if S.selecting then
		toggleSelection(tostring(item.id))
		render()
		return
	end
	S.searchDirty = false
	local req: any = { action = "apply", id = item.id }
	if type(S.output) == "string" and S.output ~= "" and S.output ~= "*" then
		req.output = S.output
	end
	send(req)
	noctalia.notify(tr("panel.title"), tr("panel.apply", { name = itemTitle(item) }))
end

local function openOptions(id: string?): ()
	S.tab = "options"
	S.optionsId = id
	S.draft = {}
	S.cleared = {}
	S.optPage = 1
	render()
end

local function closeOptions(): ()
	S.tab = "browse"
	S.optionsId = nil
	render()
end

local function refresh(): ()
	S.focus, S.focusTo, S.focusVel = 0, 0, 0
	resetGrid()
	send({ action = "refresh" })
	render()
end

-- ── filtros de Wallhaven ───────────────────────────────────────────────

-- La API acepta "all" o el código de tres dígitos. El store guarda la palabra;
-- los chips trabajan con el código.
local function categorias_a_codigo(value: any): string
	if type(value) ~= "string" then
		return "111"
	end
	if value == "general" then
		return "100"
	end
	if value == "anime" then
		return "010"
	end
	if value == "people" then
		return "001"
	end
	if #value == 3 then
		return value
	end
	return "111"
end

local function syncWh(): ()
	local filters = tbl(tbl(storeTable()).wallhaven_filters)
	local status_wh = tbl(tbl(statusTable()).wallhaven)
	if tonumber(status_wh.page) then
		S.wh.page = tonumber(status_wh.page)
	end
	if tonumber(status_wh.lastPage) then
		S.wh.lastPage = tonumber(status_wh.lastPage)
	end
	S.wh.hasMore = status_wh.has_more == true
	if next(filters) ~= nil then
		if type(filters.purity) == "string" then
			S.wh.purity = filters.purity
		end
		if type(filters.categories) == "string" then
			S.wh.categories = filters.categories
			S.wh.categoriesCode = categorias_a_codigo(filters.categories)
		end
		if type(filters.sorting) == "string" then
			S.wh.sorting = filters.sorting
		end
		if type(filters.order) == "string" then
			S.wh.order = filters.order
		end
		if type(filters.ratios) == "string" then
			S.wh.ratios = filters.ratios
		end
		if type(filters.resmode) == "string" then
			S.wh.resmode = filters.resmode
		end
		if tonumber(filters.page) then
			S.wh.page = tonumber(filters.page)
		end
		if tonumber(filters.last_page) then
			S.wh.lastPage = tonumber(filters.last_page)
		end
	else
		S.wh.categoriesCode = categorias_a_codigo(S.wh.categories)
	end
	S.wh.categoriesCode = S.wh.categoriesCode or categorias_a_codigo(S.wh.categories)
end

local function sendWallhaven(patch: any): ()
	local req: any = { action = "set_wallhaven" }
	for key, value in pairs(patch) do
		S.wh[key] = value
		req[(key == "categoriesCode") and "categories" or key] = value
	end
	send(req)
	render()
end

-- ── contexto para las vistas ───────────────────────────────────────────

-- Separación del carrusel (0..100) con el override local del slider.
local function spacingValue(): number
	local value = tonumber(S.localSpacing) or tonumber(tbl(tbl(storeTable()).view).spacing)
	if value == nil then
		return 15
	end
	return math.max(0, math.min(100, value))
end

-- Sólo lo que una vista necesita. Las vistas no tocan `noctalia` ni el store
-- directamente: piden por acá y así el spec puede mover el mundo desde TEST.
local function context(): any
	return {
		S = S,
		mode = S.mode,
		width = S.width,
		entry = S.entry,
		items = catalogItems(),
		colorFilter = S.colorFilter,
		current = currentId(),
		status = statusTable(),
		store = storeTable(),
		catalog = catalogTable(),
		wh = S.wh,
		tr = tr,
		send = send,
		render = render,
		kit = kit,
		theme = theme,
		tokens = tokens,
		layout = page,
		size = size,
		engine = engine,
		-- Disposición
		layoutFor = layoutFor,
		viewFlag = viewFlag,
		viewMode = viewMode,
		minimal = function()
			return layoutFor(viewMode()).layout == "minimal"
		end,
		setLayout = function(mode: string, key: string, value: any)
			setPendingLayout(mode, key, value)
			send({ action = "set_view", [mode] = { [key] = value } })
			render()
		end,
		setViewField = function(key: string, value: any)
			resetGrid()
			if key == "columns" then
				S.localColumns = value
			elseif key == "spacing" then
				S.localSpacing = value
			end
			render()
		end,
		commitViewField = function(key: string, value: any)
			send({ action = "set_view", [key] = value })
			render()
		end,
		setColor = function(key: any)
			resetGrid()
			S.colorFilter = key
			render()
		end,
		columns = function(): number
			-- 0 = automático (el ancho real manda en `grid.geometry`); 2..8 es
			-- un override explícito del usuario.
			return math.max(0, math.min(8, math.floor(tonumber(S.localColumns) or tonumber(tbl(tbl(storeTable()).view).columns) or 0)))
		end,
		spacing = spacingValue,
		-- `show_header` sólo importa en minimal: en full el header va siempre.
		showHeader = function(): boolean
			return config("show_header") == true
		end,
		-- Selección y foco
		focused = focusedIndex,
		focusTo = focusTo,
		isSelected = isSelected,
		toggleSelection = toggleSelection,
		isFavorite = isFavorite,
		activate = activate,
		blocked = blockEntry,
		itemTitle = itemTitle,
		findItem = findItem,
		openOptions = openOptions,
		closeOptions = closeOptions,
		refresh = refresh,
		-- Cabecera
		setView = setView,
		setSource = setSource,
		activeSource = activeSource,
		-- Cromo: `lib/screen/chrome.luau` no toca el estado ni el store, así
		-- que recibe los mismos accesores que una vista.
		tbl = tbl,
		resetGrid = resetGrid,
		statusTable = statusTable,
		catalogTable = catalogTable,
		catalogItems = catalogItems,
		currentId = currentId,
		-- Wallhaven
		syncWh = syncWh,
		sendWallhaven = sendWallhaven,
		-- ¿Queda más de la fuente activa? El grid lo consulta al llegar al
		-- final; el botón "Más" de la barra usa lo mismo.
		hasMore = function(): boolean
			return activeSource() == "wallhaven" and S.wh.hasMore == true
		end,
		-- Una request por lista: el scroll dispara muchas veces con el mismo
		-- conteo y el service ya ignora los pedidos concurrentes.
		loadMore = function(): (boolean)
			if activeSource() ~= "wallhaven" or S.wh.hasMore ~= true then
				return false
			end
			local total = #catalogItems()
			if S.moreFor == total then
				return false
			end
			S.moreFor = total
			send({ action = "wallhaven_more" })
			return true
		end,
	}
end

-- ── render ─────────────────────────────────────────────────────────────

render = function(): ()
	if not S.open then
		return
	end
	local ctx = context()
	local children: { any } = {}

	if S.tab == "options" then
		children[#children + 1] = chrome.headerOptions(ctx)
		children[#children + 1] = options.body(ctx)
	else
		local minimal = layoutFor(viewMode()).layout == "minimal"
		-- En minimal el header completo es opcional (`show_header`, default
		-- false); en full va siempre.
		if not minimal or ctx.showHeader() then
			children[#children + 1] = kit.header(tr("panel.title"), tr("panel.subtitle", { count = tostring(#ctx.items), width = tostring(S.width) }), chrome.headerActions(ctx))
			children[#children + 1] = chrome.toolbar(ctx)
		else
			children[#children + 1] = chrome.compactHeader(ctx)
		end
		if activeSource() == "wallhaven" then
			children[#children + 1] = wallhaven.bar(ctx)
		end
		local cycle = tbl(statusTable().cycle)
		if S.selecting or cycle.active == true then
			children[#children + 1] = chrome.cycleBar(ctx)
		end
		if #ctx.items == 0 then
			-- Cargando o con error, el mensaje de "no hay wallpapers" miente:
			-- primero el estado real, después el vacío. El error es el de la
			-- fuente activa: el del workshop no aplica a Wallhaven.
			local wh_status = tbl(ctx.status.wallhaven)
			local source_error = if activeSource() == "wallhaven"
				then (type(wh_status.error) == "string" and wh_status.error or "")
				else (type(ctx.catalog.error) == "string" and ctx.catalog.error or "")
			if ctx.catalog.loading == true or (activeSource() == "wallhaven" and wh_status.loading == true) then
				children[#children + 1] = kit.loadingState()
			elseif source_error ~= "" then
				children[#children + 1] = kit.errorState(source_error)
			else
				children[#children + 1] = chrome.emptyState(ctx)
			end
		elseif viewMode() == "grid" then
			children[#children + 1] = grid.body(ctx)
		else
			children[#children + 1] = carousel.body(ctx)
		end
		if not minimal then
			children[#children + 1] = chrome.nowPlaying(ctx)
		end
	end

	-- Footer: sólo en full. En minimal la imagen manda y el pie le roba alto;
	-- el contador y la entrada ya no se muestran (el panel queda más limpio).
	local minimal = S.tab ~= "options" and layoutFor(viewMode()).layout == "minimal"
	if not minimal then
		local footer_text = tr("screen.footer", {
			count = tostring(#ctx.items),
			width = tostring(S.width),
			entry = tostring(S.entry),
		})
		children[#children + 1] = kit.footer(footer_text)
	end
	panel.render(page.page({ flexGrow = 1 }, children))
end

-- ── teclas ─────────────────────────────────────────────────────────────

local function keyOptions(chord: string): boolean
	if chord == "next" or chord == "pagedown" or chord == "down" then
		S.optPage = math.min(math.max(1, S.optRows or 1), (S.optPage or 1) + 4)
	elseif chord == "prior" or chord == "pageup" or chord == "up" then
		S.optPage = math.max(1, (S.optPage or 1) - 4)
	elseif chord == "home" then
		S.optPage = 1
	elseif chord == "end" then
		S.optPage = math.max(1, (S.optRows or 1) - 6)
	else
		return false
	end
	render()
	return true
end

-- Teclas de navegación que el host no repite: con la tecla mantenida el
-- panel hace el auto-repeat.
local HOLD_KEYS: { [string]: number } = { left = -1, h = -1, right = 1, l = 1 }

function M.key(chord: any, pressed: any): ()
	if type(chord) ~= "string" then
		return
	end
	local key = string.lower(chord)
	if pressed ~= true then
		-- El release se atiende ANTES del filtro: corta el auto-repeat (antes
		-- se descartaba y la tecla mantenida nunca repetía).
		if HOLD_KEYS[key] ~= nil then
			S.holdDir = 0
			S.holdMs = 0
		end
		return
	end
	if S.tab == "options" then
		keyOptions(key)
		return
	end

	local items = catalogItems()
	local focused = focusedIndex()
	local total = #items
	if total == 0 then
		return
	end
	-- Sólo una tecla mantenida repite: cualquier otra lo corta.
	S.holdDir = 0
	S.holdMs = 0
	local dir = HOLD_KEYS[key] or 0
	if viewMode() == "grid" then
		-- Las columnas del dibujo salen del ancho real, no del store: subir y
		-- bajar tienen que recorrer la misma fila que se ve.
		local columns = grid.columnsFor(S.width, tonumber(layoutFor("grid").w) or 0, grid.GAP)
		if key == "up" or key == "k" then
			focusTo(math.max(0, focused - columns))
			return
		elseif key == "down" or key == "j" then
			focusTo(math.min(total - 1, focused + columns))
			return
		end
	end
	if key == "left" or key == "h" or key == "up" or key == "k" then
		focusTo(focused - 1)
	elseif key == "right" or key == "l" or key == "down" or key == "j" then
		focusTo(focused + 1)
	elseif key == "prior" then
		focusTo(focused - 3)
	elseif key == "next" then
		focusTo(focused + 3)
	elseif key == "home" then
		focusTo(0)
	elseif key == "end" then
		focusTo(total - 1)
	elseif key == "f" then
		if not S.searchDirty then
			local item = items[focused + 1]
			if item then
				send({ action = "favorite", id = item.id })
			end
		end
	elseif key == "p" then
		if not S.searchDirty then
			local paused = statusTable().paused == true
			send({ action = if paused then "resume" else "pause" })
		end
	elseif key == "return" or key == "enter" then
		if S.searchDirty and activeSource() == "wallhaven" then
			S.searchDirty = false
			sendWallhaven({ query = S.whQuery ~= "" and S.whQuery or S.wh.query })
		else
			local item = items[focused + 1]
			if item then
				activate(item)
			end
		end
	elseif key == "g" then
		if not S.searchDirty then
			setView(if viewMode() == "carousel" then "grid" else "carousel")
		end
	end
	if dir ~= 0 then
		-- Tecla mantenida: el frameTick repite el avance solo.
		S.holdDir = dir
		S.holdMs = 0
		S.holdWait = HOLD_DELAY_MS
		panel.setNeedsFrameTick(true)
	end
end

-- ── ciclo de vida ──────────────────────────────────────────────────────

-- Petición de pantalla pendiente (`wes_screen`): el service publica
-- `screen`/`name`, el widget publica `tab`. El nonce evita reabrir Opciones por
-- un pedido ya consumido.
local function pendingScreen(): (string?, any)
	local value = noctalia.state.get(keys.screen)
	if type(value) ~= "table" then
		return nil, nil
	end
	if value.nonce ~= nil and value.nonce == S.lastScreenNonce then
		return nil, nil
	end
	if value.nonce ~= nil then
		S.lastScreenNonce = value.nonce
	end
	local destino = value.tab or value.screen or value.name
	return if type(destino) == "string" then destino else nil, value.id
end

function M.open(context: any, mode: string?, width: number?, entry: string?): ()
	S.open = true
	S.mode = if mode == "float" then "float" else "compact"
	if type(width) == "number" and width >= 320 then
		S.width = math.floor(width)
	else
		S.width = size.BASE_W
	end
	S.entry = if type(entry) == "string" and entry ~= "" then entry else keys.base_panel
	-- La pestaña inicial no se pisa: si el widget (o la CLI) pidió Opciones
	-- antes de abrir, `wes_screen` manda. El `context` string sigue valiendo.
	local destino, screen_id = pendingScreen()
	if type(context) == "string" and context == "options" then
		destino, screen_id = "options", nil
	end
	S.tab = if destino == "options" then "options" else "browse"
	S.optionsId = if destino == "options" then screen_id else nil
	S.focus, S.focusTo, S.focusVel = 0, 0, 0
	-- El auto-repeat no sobrevive a una apertura nueva.
	S.holdDir, S.holdMs, S.holdWait = 0, 0, HOLD_DELAY_MS
	S.pendingView = nil
	S.pendingLayout = nil
	S.pendingFlags = nil
	S.localColumns = nil
	S.localSpacing = nil
	S.gridWindow = nil
	S.optPage = 1
	S.probeTotal = 0
	S.whQuery = ""
	SNAP.store = noctalia.state.get(keys.store)
	SNAP.catalog = noctalia.state.get(keys.catalog)
	SNAP.status = noctalia.state.get(keys.status)
	seedFromStore()
	syncWh()
	resetGrid()
	S.lastFirm = nil
	-- Frame invisible a tamaño máximo: el host decodifica las miniaturas una
	-- vez y el cambio de foco ya no las vuelve a decodificar más grandes.
	S.warm = true
	noctalia.state.set(PANEL_OPEN_KEY, true)

	local items = catalogItems()
	local status = statusTable()
	local applied = type(status.id) == "string" and status.id or nil
	if applied then
		for index, item in ipairs(items) do
			if item.id == applied then
				S.focus, S.focusTo, S.focusVel = index - 1, index - 1, 0
				break
			end
		end
	end
	if S.tab == "options" then
		S.draft = {}
		S.cleared = {}
		S.optPage = 1
	end
	panel.setNeedsFrameTick(true)
	render()
end

function M.close(): ()
	S.open = false
	S.hoverDir = 0
	S.hoverId = nil
	S.holdDir = 0
	S.holdMs = 0
	noctalia.state.set(PANEL_OPEN_KEY, false)
end

local HOVER_STEP_MS = 260
local hoverAccum = 0

-- Firma de anchos del carrusel: el frameTick sólo repinta cuando un ancho
-- cambia 1 px.
local function firma(): string
	-- Contexto liviano para la firma: no filtra el catálogo ni arma helpers
	-- por frame. Con 1200 resultados de Wallhaven, `context()` a 60 fps se
	-- notaba en el render.
	local light = { S = S, width = S.width, size = size, layoutFor = layoutFor, spacing = spacingValue }
	return carousel.signature(light, S.focus)
end

local function hoverTick(): ()
	if not S.open or S.tab ~= "browse" or viewMode() ~= "carousel" then
		return
	end
	if (S.hoverDir or 0) ~= 0 then
		-- Sólo avanza con el spring quieto: si no, la tira y el hover se pelean.
		if not springActive() then
			focusTo(focusedIndex() + S.hoverDir)
		end
		return
	end
	if S.hoverId == nil then
		return
	end
	local items = catalogItems()
	local focused = focusedIndex()
	local right = items[focused + 2]
	if right and right.id == S.hoverId then
		focusTo(focused + 1)
		return
	end
	local left = items[focused]
	if left and left.id == S.hoverId then
		focusTo(focused - 1)
	end
end

-- Spring del foco: integración exacta del spring crítico (omega=32). No
-- rebota: llega al destino y frena.
local function springTick(step: number): ()
	if not springActive() then
		return
	end
	local diff = S.focus - S.focusTo
	-- Un reset externo (búsqueda o favoritos) deja el foco en el destino con
	-- la velocidad vieja: esa velocidad ya no describe el movimiento.
	if math.abs(diff) <= FOCUS_EPS then
		S.focusVel = 0
	end
	if not springActive() then
		-- Ya llegó: el foco queda exacto en el destino y se repinta una vez.
		S.focus = S.focusTo
		S.focusVel = 0
		S.lastFirm = firma()
		render()
		return
	end
	local dt = math.max(0.001, math.min(0.15, step / 1000))
	local c = (S.focusVel + OMEGA * diff) * dt
	local e = math.exp(-OMEGA * dt)
	S.focus = S.focusTo + (diff + c) * e
	S.focusVel = (S.focusVel - OMEGA * c) * e
	local firm = firma()
	local settled = not springActive()
	if settled then
		S.focus = S.focusTo
		S.focusVel = 0
		firm = firma()
	end
	if firm ~= S.lastFirm or settled then
		S.lastFirm = firm
		render()
	end
end

-- Auto-repeat: con la tecla mantenida, tras el delay avanza sola.
local function holdTick(step: number): ()
	if S.holdDir == 0 then
		return
	end
	S.holdMs += step
	if S.holdMs < S.holdWait then
		return
	end
	S.holdMs = 0
	S.holdWait = HOLD_REPEAT_MS
	local total = #catalogItems()
	local next_index = focusedIndex() + S.holdDir
	if total == 0 or next_index < 0 or next_index > total - 1 then
		-- Borde: la tecla mantenida ya no tiene a dónde ir.
		S.holdDir = 0
		return
	end
	focusTo(next_index)
end

function M.frameTick(delta: any): ()
	local step = tonumber(delta) or 0
	-- El host entrega ms, pero algunas versiones dan segundos (0.016).
	if step > 0 and step < 1 then
		step = step * 1000
	end
	if S.warm then
		S.warm = false
		render()
		return
	end
	springTick(step)
	holdTick(step)
	hoverAccum += step
	if hoverAccum >= HOVER_STEP_MS then
		hoverAccum = 0
		hoverTick()
	end
	-- El host sólo repinta mientras algo se mueve: el spring o el hold.
	panel.setNeedsFrameTick(springActive() or S.holdDir ~= 0 or (S.hoverDir or 0) ~= 0 or S.hoverId ~= nil)
end

-- ── resolución de la entrada ───────────────────────────────────────────

-- Qué entrada de la escalera pide la configuración vigente. La usa el spec y
-- el widget (este último por su cuenta, con el mismo `panel_size`).
local function desiredPanel(): (string, number)
	local view = tbl(tbl(storeTable()).view)
	local mode = viewMode()
	local ancho: number
	if mode == "carousel" then
		local conf = tbl(view.carousel)
		ancho = size.carouselLayout(
			math.floor(tonumber(conf.slots) or 5),
			math.max(0, math.min(100, tonumber(tbl(view).spacing) or 0)),
			tonumber(conf.w) or 0,
			math.floor(tonumber(conf.panel_w) or 0),
			tonumber(conf.falloff) or size.CAROUSEL_FALLOFF_DEFAULT,
			tonumber(conf.min_scale) or size.CAROUSEL_MIN_SCALE_DEFAULT
		)
	else
		ancho = size.grid(math.floor(tonumber(tbl(view.grid).panel_w) or 0))
	end
	return size.entryFor(ancho), ancho
end

function M.desired(): (string, number)
	return desiredPanel()
end

function M.geometry(): any
	return {
		mode = S.mode,
		width = S.width,
		entry = S.entry,
		tab = S.tab,
		focus = S.focus,
		focus_to = S.focusTo,
		reveal = S.revealPending,
		warm = S.warm == true,
		selected = #S.selected,
		desired_entry = (desiredPanel()),
	}
end

-- ── watchers ───────────────────────────────────────────────────────────

noctalia.state.watch(keys.catalog, function(value: any)
	SNAP.catalog = value
	render()
end)

noctalia.state.watch(keys.status, function(value: any)
	SNAP.status = value
	render()
end)

noctalia.state.watch(keys.store, function(value: any)
	SNAP.store = value
	confirmPending()
	render()
end)

noctalia.state.watch(keys.nav, function(value: any)
	if type(value) ~= "table" then
		return
	end
	local delta = tonumber(value.delta) or 0
	if delta == 0 or not S.open then
		return
	end
	local items = catalogItems()
	if #items == 0 then
		return
	end
	if viewMode() == "carousel" then
		focusTo(focusedIndex() + delta)
		return
	end
	local total = #items
	if total == 0 then
		return
	end
	focusTo(focusedIndex() + delta * math.max(1, tonumber(tbl(tbl(storeTable()).view).columns) or 4))
end)

noctalia.state.watch(keys.screen, function(value: any)
	if type(value) ~= "table" then
		return
	end
	local destino = value.tab or value.screen or value.name
	if type(destino) ~= "string" then
		return
	end
	S.lastScreenNonce = value.nonce or S.lastScreenNonce
	S.tab = if destino == "options" then "options" else "browse"
	S.optionsId = value.id
	if S.tab == "options" then
		S.draft = {}
		S.cleared = {}
		S.optPage = 1
	end
	S.focus, S.focusTo, S.focusVel = 0, 0, 0
	render()
end)

return M
