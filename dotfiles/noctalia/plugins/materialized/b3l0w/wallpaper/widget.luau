--!nonstrict
-- Bar widget. El host resuelve `onClick`, `onRightClick`, `onMiddleClick` y
-- `onScroll` como globales de este script y provee `barWidget`. La entrada de
-- panel se resuelve ANTES de abrir: el host no redimensiona un panel abierto y
-- reabrir por IPC pierde la barra de origen.

local keys = require("./lib/keys.luau")
local size = require("./lib/panel_size.luau")
local prefs = require("./lib/prefs.luau")

local GLYPH = "movie"
local TITLE_MAX = 20
local PANEL_ENTRY_FILE = "~/.local/state/noctalia/panel-entries.json"
-- Lo publica `lib/screen.luau` al abrir/cerrar: con el panel abierto, el botón
-- derecho cambia de pestaña en vez de cerrarlo.
local PANEL_OPEN_KEY = "wes_panel_open"

local requestCount = 0

local function getTable(key: string): any
	local value = noctalia.state.get(key)
	if type(value) ~= "table" then
		return nil
	end
	return value
end

-- Los títulos vienen de autores del Workshop: cortar por codepoints, no bytes.
local function truncate(text: string, max: number): string
	local length = utf8.len(text)
	if not length or length <= max then
		return text
	end
	local cut = utf8.offset(text, max)
	if not cut then
		return text
	end
	return string.sub(text, 1, cut - 1) .. "…"
end

local function paint(status: any): ()
	status = type(status) == "table" and status or getTable(keys.status)
	barWidget.setGlyph(GLYPH)
	-- `show_label`: con texto, la barra muestra el título corto además del
	-- glifo; sin texto, sólo el glifo (tooltip completo).
	local short = ""
	if type(status) == "table" and status.running == true and type(status.title) == "string" and status.title ~= "" then
		short = truncate(status.title, TITLE_MAX)
	end
	barWidget.setText(if prefs.show_label() then short else "")
	if not status or status.running ~= true then
		barWidget.setTooltip(noctalia.tr("widget.idle"))
		return
	end
	local cycle = status.cycle
	if type(cycle) == "table" and cycle.active == true then
		local count = tonumber(cycle.count) or 0
		barWidget.setTooltip(noctalia.tr("widget.cycling", { count = tostring(count) }))
		return
	end
	local title = type(status.title) == "string" and status.title or ""
	if title == "" then
		barWidget.setTooltip(noctalia.tr("widget.playing_unknown"))
		return
	end
	local suffix = ""
	local favorites = (getTable(keys.store) or {}).favorites
	if type(favorites) == "table" and favorites[status.id] == true then
		suffix = " ★"
	end
	barWidget.setTooltip(noctalia.tr("widget.playing", { name = truncate(title, TITLE_MAX) }) .. suffix)
end

local function send(payload: any): ()
	requestCount += 1
	payload.nonce = tostring(noctalia.nowMs()) .. ":" .. tostring(requestCount)
	noctalia.state.set(keys.request, payload)
end

-- Rueda con ciclo activo: un paso = un wallpaper del catálogo desde el actual.
-- Sin ciclo mueve la vista del panel, que es lo que el usuario espera.
local function cycleStep(direction: number): boolean
	local status = getTable(keys.status)
	if not status or status.running ~= true then
		return false
	end
	local cycle = status.cycle
	if type(cycle) ~= "table" or cycle.active ~= true then
		return false
	end
	local items = (getTable(keys.catalog) or {}).items
	if type(items) ~= "table" or #items == 0 then
		return false
	end
	local current = nil
	for index, item in ipairs(items) do
		if type(item) == "table" and item.id == status.id then
			current = index
			break
		end
	end
	local offset = current or (if direction > 0 then 0 else 1)
	local next_index = ((offset - 1 + direction) % #items) + 1
	local target = items[next_index]
	if type(target) == "table" and type(target.id) == "string" then
		send({ action = "apply", id = target.id })
		return true
	end
	return false
end

-- Entrada de panel: `panel_mode` elige compacto/flotante; dentro del compacto,
-- el escalón que pide la configuración (`panel_entry` publicado por el service
-- o, si todavía no está, el cálculo con `view.<modo>.panel_w`).
local function panelEntry(): string
	if prefs.panel_mode() == "float" then
		return keys.id .. ":float"
	end
	local map = getTable(keys.panel_entry)
	if type(map) ~= "table" then
		local text = noctalia.readFile(PANEL_ENTRY_FILE)
		if type(text) == "string" and text ~= "" then
			local ok, decoded = pcall(function()
				return noctalia.json.decode(text)
			end)
			if ok then
				map = decoded
			end
		end
	end
	if type(map) == "table" and type(map[keys.base_panel]) == "string" and map[keys.base_panel] ~= "" then
		return map[keys.base_panel]
	end
	local store = getTable(keys.store) or {}
	local view = type(store.view) == "table" and store.view or {}
	local width: number
	if view.mode == "grid" then
		width = size.grid(math.floor(tonumber((type(view.grid) == "table" and view.grid or {}).panel_w) or 0))
	else
		local conf = type(view.carousel) == "table" and view.carousel or {}
		width = size.carouselLayout(
			math.floor(tonumber(conf.slots) or 5),
			math.max(0, math.min(100, tonumber(view.spacing) or 15)),
			tonumber(conf.w) or 0,
			math.floor(tonumber(conf.panel_w) or 0),
			tonumber(conf.falloff) or size.CAROUSEL_FALLOFF_DEFAULT,
			tonumber(conf.min_scale) or size.CAROUSEL_MIN_SCALE_DEFAULT
		)
	end
	return size.entryFor(width)
end

function onClick(): ()
	noctalia.togglePanel(panelEntry())
end

-- Botón derecho: deja el pedido de Opciones en `wes_screen` ANTES de abrir (el
-- service no hace falta en el camino) y abre el panel. Con el panel ya abierto
-- el watcher de la pantalla cambia de pestaña y no se cierra/reabre.
function onRightClick(): ()
	requestCount += 1
	noctalia.state.set(keys.screen, {
		screen = "options",
		tab = "options",
		nonce = tostring(noctalia.nowMs()) .. ":right:" .. tostring(requestCount),
	})
	if noctalia.state.get(PANEL_OPEN_KEY) == true then
		return
	end
	noctalia.togglePanel(panelEntry())
end

-- Botón del medio: marca o quita de favoritos el wallpaper en pantalla.
function onMiddleClick(): ()
	local status = getTable(keys.status)
	local id = type(status) == "table" and status.id or nil
	if type(id) ~= "string" or id == "" then
		noctalia.notify(noctalia.tr("widget.idle"))
		return
	end
	send({ action = "favorite", id = id })
end

function onScroll(axis: any, steps: any, startsGesture: any): ()
	if type(steps) ~= "number" or steps == 0 then
		return
	end
	-- Un trackpad manda muchos eventos por gesto: sin `startsGesture` la tira
	-- saltaría diez wallpapers de una.
	if startsGesture == false then
		return
	end
	local direction = if steps > 0 then 1 else -1
	if not cycleStep(direction) then
		noctalia.state.set(keys.nav, {
			delta = direction,
			nonce = tostring(noctalia.nowMs()) .. ":" .. tostring(requestCount),
		})
	end
end

noctalia.state.watch(keys.status, paint)
-- El favorito vive en el store, pero el VALOR del watcher es la tienda, no el
-- status: si entra como `status` la barra se repinta como idle y borra el
-- título hasta el próximo `wes_status`. Se repinta leyendo el status fresco.
noctalia.state.watch(keys.store, function()
	paint()
end)
paint()
