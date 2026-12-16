--!strict
-- Service entry: orquestador del plugin.
--
-- Es el único que habla con el panel por `noctalia.state` y el único que
-- decide *qué* aplicar. Los procesos y la red son del CLI `b3l0w we`
-- (`lib/sources/*` arma las consultas, `lib/playback` lanza y detiene); acá
-- quedan el estado, el IPC, la publicación, los throttles y las acciones.
--
-- El contrato con el panel viejo no cambia: `wes_status`, `wes_catalog`,
-- `wes_store`, `wes_request` y `wes_nav`, más `panel_entry` por archivo.
--
-- No devuelve tabla: el host resuelve `update`, `onConfigChanged` y `onIpc`
-- como globales de este script.

local util = require("./lib/util.luau")
local engine = require("./lib/engine.luau")
local store = require("./lib/store.luau")
local gpuprobe = require("./lib/gpuprobe.luau")
local panel_size = require("./lib/panel_size.luau")
local cycle_lib = require("./lib/cycle.luau")
local outputs_lib = require("./lib/outputs.luau")
local compat = require("./lib/compat.luau")
local probe = require("./lib/probe.luau")
local playback = require("./lib/playback.luau")
local src_engine = require("./lib/sources/engine.luau")
local src_local = require("./lib/sources/local.luau")
local src_wh = require("./lib/sources/wallhaven.luau")
local thumbs_service = require("./lib/service/thumbs.luau")
local colors_service = require("./lib/service/colors.luau")
local wallhaven_service = require("./lib/service/wallhaven.luau")

-- Mapa base→real que leen otros plugins desde el disco.
local PANEL_ENTRY_FILE = "~/.local/state/noctalia/panel-entries.json"
local PANEL_ENTRY_ID = "b3l0w/wallpaper:panel"

local STATUS_KEY = "wes_status"
local CATALOG_KEY = "wes_catalog"
local STORE_KEY = "wes_store"
local REQUEST_KEY = "wes_request"

local TICK_MS = 500
-- El catálogo no cambia cada tick: escanear cada 500 ms reventaba el
-- presupuesto de 25 ms por callback.
local CATALOG_TICK_MS = 1000
local RESCAN_MS = 30000
local THUMBS_TICK_MS = 5000
local SAVE_DEBOUNCE_MS = 1500
local STATUS_MS = playback.STATUS_MS
-- Después de aplicar se le da al CLI una ventana antes de creerle que no hay
-- nada corriendo: `apply` es asíncrono y el primer `status` puede llegar antes.
local STATUS_GRACE_MS = 4000

local LOCAL_MAX = src_local.MAX_ITEMS

type Proc = { id: string, output: string }

local S = {
	dataDir = nil :: string?,
	state = store.defaults(),
	items = {} :: { any },
	itemsStamp = 0 :: number,
	itemsRoot = "" :: string,
	itemsError = nil :: string?,
	scanToken = 0 :: number,
	publishSign = nil :: string?,
	procs = {} :: { [string]: Proc },
	status = {
		running = false,
		paused = false,
		kind = nil :: string?,
		id = nil :: string?,
		title = nil :: string?,
		output = nil :: string?,
		since = nil :: number?,
		fps = nil :: number?,
		-- Compat de la escena en pantalla (`partial`/`unsupported` avisan).
		compat = nil :: any,
		graceUntil = 0 :: number,
	},
	lastNonce = nil :: string?,
	statusSign = nil :: string?,
	dirtyAt = 0 :: number,
	cycle = { index = 0, nextAt = 0 :: number },
	wallhaven = {
		items = {} :: { any },
		page = 1,
		lastPage = 1,
		loading = false,
		pending = nil :: number?,
		hasMore = false,
		-- Páginas que faltan del lote pedido por `wallhaven_more`.
		batch = 0,
		error = nil :: string?,
		seq = 0,
		retries = 0,
		at = 0 :: number,
		nextAt = 0 :: number,
		filters = {
			query = "",
			purity = "sfw",
			categories = "all",
			sorting = "date_added",
		},
	},
	probe = {
		phase = "idle",
		queue = {} :: { string },
		id = nil :: string?,
		output = nil :: string?,
		startedAt = 0 :: number,
		prev = nil :: any,
		restore = {} :: { [string]: string },
		results = {} :: { [string]: any },
	},
	thumbCache = nil :: { [string]: boolean }?,
	thumbCacheAt = 0 :: number,
	thumbCachePending = false,
	catalogTickAt = 0 :: number,
	thumbsAt = 0 :: number,
	colorsAt = 0 :: number,
	matugenAvailable = nil :: boolean?,
	colorsTried = nil :: { [string]: number }?,
	whPodaAt = 0 :: number,
	statusAt = 0 :: number,
}

local function now(): number
	return noctalia.nowMs()
end

-- Trazas de diagnóstico: el log del host es uno solo para todos los plugins,
-- así que el ruido tapa los errores reales.
local function dbg(event: string, data: any?)
	if not (type(S.state) == "table" and S.state.debug == true) then
		return
	end
	local partes = { "[dbg] " .. event }
	if type(data) == "table" then
		for key, value in pairs(data) do
			partes[#partes + 1] = tostring(key) .. "=" .. tostring(value)
		end
	end
	noctalia.log(table.concat(partes, " "))
end

local function setting(key: string, fallback: any): any
	local value = noctalia.getConfig(key)
	if value == nil then
		return fallback
	end
	return value
end

-- Comilla simple para los comandos de shell que arma el service (listados y
-- señales); todo lo demás pasa por el CLI, que cita sus propios argumentos.
local function quote(value: string): string
	return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

-- El ajuste `debug` del manifiesto es el valor inicial; después manda el store.
local function seed_debug()
	if S.state.debug == nil then
		S.state.debug = setting("debug", false) == true
	end
end

-- Primer arranque: la vista inicial sale de los ajustes del manifiesto; el
-- store es dueño de lo que el usuario elige en Opciones.
local function seed_view()
	local mode = tostring(setting("default_view", "carousel"))
	if mode == "grid" or mode == "carousel" then
		S.state.view.mode = mode
	end
	local columns = tonumber(setting("grid_columns", 0))
	if columns and columns >= 2 and columns <= 8 then
		S.state.view.columns = math.floor(columns)
	end
end

-- Filtros guardados: sin sembrarlos al arrancar, la búsqueda empezaba siempre
-- en los valores por defecto y el panel mostraba otra cosa.
local function seed_wallhaven_filters()
	local guardados = S.state.wallhaven_filters
	if type(guardados) ~= "table" then
		return
	end
	local filters = S.wallhaven.filters
	for _, campo in ipairs({ "query", "purity", "categories", "sorting", "order", "ratios", "res", "resmode" }) do
		if type(guardados[campo]) == "string" then
			filters[campo] = guardados[campo]
		end
	end
	if tonumber(guardados.page) then
		S.wallhaven.page = math.max(1, math.floor(tonumber(guardados.page)))
	end
end

local function sync_colors(): boolean
	if S.state.sync_colors == false then
		return false
	end
	return setting("sync_colors", true) ~= false
end

-- ── publicación hacia el panel ────────────────────────────────────────────────

-- Firma de todo lo que viaja en `wes_status`: si no cambió, no se publica.
-- El sondeo es cada 2 s, pero un `state.set` idéntico hace re-renderizar al
-- panel y al widget sin motivo (F3a-05).
local function status_signature(): string
	local cycle = S.state.cycle or {}
	local done = 0
	for _ in pairs(S.probe.results) do
		done = done + 1
	end
	return table.concat({
		tostring(S.status.running == true),
		tostring(S.status.paused == true),
		tostring(S.status.id),
		tostring(S.status.title),
		tostring(S.status.output),
		tostring(S.status.since),
		tostring(S.status.fps),
		tostring(type(S.status.compat) == "table" and S.status.compat.state or nil),
		tostring(cycle.active == true),
		tostring(cycle.minutes),
		tostring(cycle.order),
		tostring(#(cycle.ids or {})),
		tostring(S.wallhaven.page),
		tostring(S.wallhaven.lastPage),
		tostring(S.wallhaven.loading == true),
		tostring(S.wallhaven.error),
		tostring(S.wallhaven.pending),
		tostring(S.wallhaven.hasMore == true),
		tostring(S.probe.phase),
		tostring(S.probe.id),
		tostring(done),
	}, "|")
end

local function publish_status()
	local sign = status_signature()
	if sign == S.statusSign then
		return
	end
	S.statusSign = sign
	S.status.running = S.status.running == true
	noctalia.state.set(STATUS_KEY, {
		running = S.status.running,
		-- `paused` tiene que publicarse: sin él la tecla `p` mandaba `pause`
		-- para siempre y no había forma de reanudar.
		paused = S.status.paused == true,
		id = S.status.id,
		title = S.status.title,
		output = S.status.output,
		since = S.status.since,
		fps = S.status.fps,
		compat = S.status.compat,
		cycle = cycle_lib.status(S.state.cycle),
		-- El estado de Wallhaven viaja acá: paginación, spinner y error.
		wallhaven = {
			page = S.wallhaven.page,
			lastPage = S.wallhaven.lastPage,
			loading = S.wallhaven.loading == true,
			error = S.wallhaven.error,
			pending = S.wallhaven.pending,
			has_more = S.wallhaven.hasMore == true,
			filters = {
				query = S.wallhaven.filters.query,
				purity = S.wallhaven.filters.purity,
				categories = S.wallhaven.filters.categories,
				sorting = S.wallhaven.filters.sorting,
			},
		},
		probe = { phase = S.probe.phase, id = S.probe.id, done = S.probe.results },
	})
end

-- Qué entrada de panel abrir. El host ancla el panel a la barra desde donde se
-- abre, así que el plugin no cambia de entrada a la fuerza: publica el mapa y
-- quien abre (widget, hover zone, otro plugin) resuelve con él.
-- El archivo se MERGEA: pisarlo borraba las entradas de otros plugins.
local function publish_panel_entry()
	local view = S.state.view or {}
	local carousel = view.carousel or {}
	local grid = view.grid or {}
	local ancho: number
	if (view.mode or "carousel") == "carousel" then
		ancho = panel_size.carouselLayout(
			math.floor(tonumber(carousel.slots) or 5),
			math.max(0, math.min(100, tonumber(view.spacing) or 0)),
			tonumber(carousel.w) or 0,
			math.floor(tonumber(carousel.panel_w) or 0),
			tonumber(carousel.falloff) or panel_size.CAROUSEL_FALLOFF_DEFAULT,
			tonumber(carousel.min_scale) or panel_size.CAROUSEL_MIN_SCALE_DEFAULT
		)
	else
		ancho = panel_size.grid(math.floor(tonumber(grid.panel_w) or 0))
	end
	local entrada = panel_size.entryFor(ancho)
	dbg("panel_entry", { ancho = ancho, entry = entrada })
	local mapa = { [PANEL_ENTRY_ID] = entrada }
	noctalia.state.set("panel_entry", mapa)

	local merged: { [string]: any } = {}
	local previo = noctalia.readFile(PANEL_ENTRY_FILE)
	if type(previo) == "string" and previo ~= "" then
		local ok, decoded = pcall(function()
			return noctalia.json.decode(previo)
		end)
		if ok and type(decoded) == "table" then
			merged = decoded
		end
	end
	for key, value in pairs(mapa) do
		merged[key] = value
	end
	local texto = noctalia.json.encode(merged)
	if type(texto) == "string" then
		noctalia.writeFile(PANEL_ENTRY_FILE, texto)
	end
end

local function publish_store()
	noctalia.state.set(STORE_KEY, S.state)
	publish_panel_entry()
end

local function publish_catalog()
	local source_name = tostring(S.state.source or "engine")
	local firma = source_name .. ":" .. tostring(#S.items) .. ":" .. tostring(S.itemsError or "")
	if S.publishSign ~= firma then
		S.publishSign = firma
		noctalia.log("[publish] " .. firma)
	end
	dbg("publish", { source = source_name, items = #S.items })
	-- Superset del shape viejo: el panel lee `items`; el resto documenta el
	-- estado de la carga para el panel nuevo y para el reporte.
	noctalia.state.set(CATALOG_KEY, {
		items = S.items,
		source = source_name,
		ts = S.itemsStamp,
		root = S.itemsRoot,
		error = S.itemsError,
		loading = S.wallhaven.loading == true,
		page = S.wallhaven.page,
		last_page = S.wallhaven.lastPage,
		has_more = S.wallhaven.hasMore == true,
		wallhaven = {
			page = S.wallhaven.page,
			lastPage = S.wallhaven.lastPage,
		},
	})
end

local function save()
	S.dirtyAt = now()
end

-- Debounce: un arrastre del slider no escribe state.json cien veces.
local function flush()
	if S.dirtyAt == 0 or now() - S.dirtyAt < SAVE_DEBOUNCE_MS then
		return
	end
	S.dirtyAt = 0
	if S.dataDir then
		store.save(S.dataDir, S.state)
	end
end

-- ── resolución de items ──────────────────────────────────────────────────────

local function find_item(id: string): any?
	for _, item in ipairs(S.items) do
		if type(item) == "table" and item.id == id then
			return item
		end
	end
	return nil
end

-- Aplicar no puede depender de la fuente abierta: primero el catálogo, después
-- la ruta suelta (imagen/video local) y por último el workshop por id.
local function resolve_item(id: string, cb: (item: any?) -> ()): ()
	local found = find_item(id)
	if found then
		cb(found)
		return
	end
	local from_path = src_local.from_path(id)
	if from_path then
		cb(from_path)
		return
	end
	if string.match(id, "^%d+$") then
		src_engine.info(id, function(item: any?, err: string?)
			if err then
				dbg("resolve-miss", { id = id, err = err })
			end
			cb(item)
		end)
		return
	end
	cb(nil)
end

-- ── fuentes: catálogo ───────────────────────────────────────────────────────

local function source(): string
	local value = S.state.source
	if value == "images" or value == "videos" or value == "wallhaven" then
		return value
	end
	return "engine"
end

local function local_dir(kind: string): string
	local key = kind == "videos" and "videos_dir" or "images_dir"
	local value = setting(key, "")
	if type(value) ~= "string" or value == "" then
		return ""
	end
	return noctalia.expandPath(value)
end

local function wallhaven_dir(): string
	return (S.dataDir or "/tmp") .. "/wallhaven"
end

-- Carpeta donde se guarda la imagen bajada de Wallhaven.
local function download_dir(): string
	local chosen = setting("download_dir", "")
	if type(chosen) == "string" and chosen ~= "" then
		return noctalia.expandPath(chosen)
	end
	return wallhaven_dir()
end

-- Dominio thumbs (carpeta, ruta estable, caché del listado y frames de video).
-- El service sigue siendo el dueño del host y del estado: el módulo recibe
-- `S` y las publicaciones por `deps`.
local thumbs_svc = thumbs_service.make({
	S = S,
	source = source,
	now = now,
	quote = quote,
	publish_catalog = publish_catalog,
})

-- Dominio colors (paleta por item con matugen): puro en lib/colors.luau; sin
-- matugen o sin imagen no cambia nada del render.
local colors_svc = colors_service.make({
	S = S,
	now = now,
	quote = quote,
	publish_catalog = publish_catalog,
})

-- Escaneo de carpetas locales: catálogo primero y miniaturas después, para que
-- la lista aparezca antes de que ffmpeg termine.
local function scan_local(kind: string, dir: string, depth: number)
	S.scanToken = S.scanToken + 1
	local token = S.scanToken
	-- Reservar ANTES de lanzar el CLI: `ensure_catalog` corre cada segundo y sin
	-- esto veía la carpeta vieja y descartaba el escaneo en curso.
	S.itemsRoot = dir
	S.itemsStamp = now()
	local base = {
		kind = kind,
		dir = dir,
		sort = tostring(S.state.local_sort or "name"),
		depth = depth,
		max = LOCAL_MAX,
	}

	src_local.scan(base, function(items: { any }?, err: string?)
		if S.scanToken ~= token then
			return
		end
		if err or items == nil then
			S.itemsError = err or "escaneo fallido"
			S.items = {}
			noctalia.log("[scan] " .. tostring(err))
			publish_catalog()
			return
		end
		S.itemsError = nil
		thumbs_svc.apply_cached_thumbs("images", items)
		colors_svc.apply_cached_colors(items)
		S.items = items
		S.itemsRoot = dir
		S.itemsStamp = now()
		dbg("scan", { kind = kind, items = #items, dir = dir })
		noctalia.log(string.format("[%s] %d items en %s", kind, #items, dir == "" and "(sin carpeta)" or dir))
		publish_catalog()

		if kind ~= "images" then
			return
		end
		-- Fase 2: miniaturas de imágenes (la primera vez tardan ~4 s cada una).
		local con_thumbs = {
			kind = kind,
			dir = dir,
			sort = base.sort,
			depth = depth,
			max = LOCAL_MAX,
			thumbs = thumbs_svc.thumbs_dir(),
		}
		src_local.scan(con_thumbs, function(generated: { any }?, second_err: string?)
			if S.scanToken ~= token or second_err or generated == nil then
				return
			end
			local puestas = src_local.with_thumbs(S.items, generated)
			if puestas > 0 then
				noctalia.log(string.format("[images] %d miniaturas", puestas))
				publish_catalog()
			end
		end)
	end)
end

-- Catálogo del Workshop. El recorrido en Luau medía 26-30 ms fríos contra un
-- presupuesto de 25 ms: `set_source` moría a mitad. El CLI tarda 2 ms.
-- Root del workshop: el ajuste `engine_root` manda; si no, se resuelve como
-- el viejo (`~/.local/share/Steam/...`) y el CLI auto-detecta como último
-- recurso (F3a-12).
local function engine_root(): string?
	local configured = setting("engine_root", "")
	if type(configured) == "string" and configured ~= "" then
		return noctalia.expandPath(configured)
	end
	return src_engine.find_root()
end

local function scan_engine(force: boolean)
	if not force and now() - S.itemsStamp < RESCAN_MS then
		return
	end
	S.scanToken = S.scanToken + 1
	local token = S.scanToken
	local root = engine_root()
	dbg("scan-engine", { force = tostring(force), root = tostring(root) })
	S.itemsRoot = root or ""
	S.itemsStamp = now()

	src_engine.fetch(root, function(items: { any }?, err: string?)
		if S.scanToken ~= token then
			return
		end
		if err or items == nil then
			S.itemsError = err or "catálogo inaccesible"
			S.items = {}
			noctalia.log("[engine] " .. tostring(err))
			publish_catalog()
			return
		end
		S.itemsError = nil
		S.items = items
		S.itemsStamp = now()
		thumbs_svc.apply_cached_thumbs("engine", items)
		colors_svc.apply_cached_colors(items)
		publish_catalog()
		noctalia.log(string.format("[engine] %d items", #items))
	end)
end

-- Dominio Wallhaven (tope, miniaturas a disco, paginación y pedido de página).
-- Los `act_*` de IPC quedan acá y llaman `wallhaven_svc.fetch/has_more/cap`.
local wallhaven_svc = wallhaven_service.make({
	S = S,
	src_wh = src_wh,
	setting = setting,
	source = source,
	now = now,
	quote = quote,
	dbg = dbg,
	publish_catalog = publish_catalog,
	publish_status = publish_status,
	publish_store = publish_store,
	wallhaven_dir = wallhaven_dir,
})

local function ensure_catalog(force: boolean)
	local kind = source()

	if kind == "wallhaven" then
		if #S.wallhaven.items == 0 then
			-- Sin ventana de reintento: si el pedido nunca volvió, la fuente no
			-- cargaba nunca más.
			if now() - S.wallhaven.at > 3000 then
				S.wallhaven.at = now()
				wallhaven_svc.fetch()
			end
		elseif S.items ~= S.wallhaven.items then
			-- Volver a wallhaven con resultados cargados: se republica lo que
			-- hay en vez de dejar el catálogo de la fuente anterior.
			S.items = S.wallhaven.items
			publish_catalog()
		end
		return
	end

	if kind ~= "engine" then
		local dir = local_dir(kind)
		-- `update` corre cada 500 ms: sin esta ventana se reescanearía la
		-- carpeta dos veces por segundo para nada.
		local fresh = force or dir ~= S.itemsRoot or (now() - S.itemsStamp) > RESCAN_MS
		if fresh then
			local depth = tonumber(setting("scan_depth", 2)) or 2
			scan_local(kind, dir, depth)
		end
		return
	end

	scan_engine(force)
end

-- ── salidas ─────────────────────────────────────────────────────────────────

-- Dentro de un callback asíncrono `focusedOutputName()` puede venir vacío.
local function current_output(): string?
	local focused = noctalia.focusedOutputName()
	if focused then
		return focused
	end
	if type(S.status.output) == "string" and S.status.output ~= "*" then
		return S.status.output
	end
	local lastApplied = S.state.last
	if type(lastApplied) == "table" and type(lastApplied.output) == "string" then
		return lastApplied.output
	end
	local outputs = noctalia.outputs()
	if type(outputs) == "table" and type(outputs[1]) == "table" then
		return outputs[1].name
	end
	return nil
end

-- ── aplicar / detener ──────────────────────────────────────────────────────

-- Opciones del motor: base del plugin (30 fps, sin interacción con el mouse),
-- ajuste `engine_fps` del manifiesto, defaults del usuario y override del
-- wallpaper, en ese orden. Los flags de pausa retirados no viajan nunca, ni
-- siquiera desde un state.json viejo.
local function options_for(id: string): engine.Opts
	local base: engine.Opts = {
		fps = engine.base_fps(setting("engine_fps", engine.FPS_DEFAULT)),
		disable_mouse = true,
	}
	local overrides = S.state.overrides or {}
	local defaults = engine.resolve(base, S.state.defaults or {})
	local opts = engine.resolve(defaults, overrides[id])
	-- Un override roto (fps 241, tipo basura) se descarta en `resolve` y no
	-- debe arrastrar el default del usuario: se repone lo que ya valía antes
	-- del override y, si tampoco estaba, la base del plugin.
	for key, value in pairs(defaults) do
		if opts[key] == nil then
			opts[key] = value
		end
	end
	opts = engine.fill_base(opts)
	opts.no_fullscreen_pause = nil
	opts.fullscreen_pause_only_active = nil
	return opts
end

-- Opciones de reproducción de video: el mismo conjunto que expone el plugin
-- oficial de mpvpaper, tomado de los ajustes.
local function video_options(): any
	return {
		loop = setting("video_loop", true) ~= false,
		mute = setting("video_mute", true) ~= false,
		hwdec = setting("video_hwdec", true) ~= false,
		extra = setting("video_options", ""),
	}
end

-- Lanza un item en una salida. No toca `last` ni publica: lo usan apply, el
-- relanzamiento y la medición de GPU. `on_done(ok)` corre en el callback del
-- CLI para que nadie marque "aplicado" antes del resultado (F3a-04).
local function launch(item: any, output: string, opts: engine.Opts?, on_done: ((ok: boolean) -> ())?): ()
	local req = {
		item = item,
		output = output,
		opts = opts or options_for(item.id),
		props = (S.state.properties or {})[item.id],
		video = video_options(),
		images_dir = download_dir(),
	}
	playback.apply(req, function(ok: boolean, err: string?)
		if ok then
			-- La paleta sólo tiene sentido para lo que corre en el motor.
			if item.type ~= "image" and item.type ~= "wallhaven" then
				playback.palette(output, item, sync_colors())
			end
			if on_done then
				on_done(true)
			end
			return
		end
		dbg("apply-failed", { id = item.id, output = output, err = err })
		noctalia.notifyError(noctalia.tr("panel.apply_failed"), tostring(item.title or item.id))
		if on_done then
			on_done(false)
		end
	end)
end

-- Deja el estado de "esto está en pantalla".
local function mark_running(item: any, output: string, fps: number?)
	-- Proceso = motor o mpvpaper; imagen y wallhaven los pinta el host y no
	-- entran a `S.procs` (no hay PID que pausar ni que restaurar).
	local process = item.type ~= "image" and item.type ~= "wallhaven"
	if process then
		S.procs[output] = { id = item.id, output = output }
	end
	S.status.kind = process and "process" or "image"
	S.status.running = process
	S.status.id = item.id
	S.status.title = item.title
	S.status.output = output
	S.status.since = now()
	S.status.fps = fps
	S.status.paused = false
	S.status.compat = item.compat
	S.status.graceUntil = now() + STATUS_GRACE_MS
end

-- Quedó aplicado: estado en pantalla + última elección + persistencia.
local function mark_applied(item: any, target: string, fps: number?)
	mark_running(item, target, fps)
	S.state.last = { id = item.id, output = target }
	save()
	publish_status()
end

local function stop(output: string?)
	local target = output or current_output()
	if not target then
		return
	end
	dbg("stop", { output = target })
	playback.stop(target)
	S.procs[target] = nil
	-- Sin proceso no queda superficie: se devuelve el wallpaper propio de
	-- Noctalia para no dejar la salida vacía.
	noctalia.setWallpaperEnabled(target, true)
	S.status.id = nil
	S.status.title = nil
	S.status.output = nil
	S.status.since = nil
	S.status.fps = nil
	S.status.paused = false
	S.status.running = false
	S.status.kind = nil
	S.status.compat = nil
	-- `last` es lo que el arranque usa para relanzar: si queda puesto, al
	-- recargar el shell el wallpaper vuelve solo.
	S.state.last = store.empty_last()
	save()
	publish_store()
	publish_status()
end

-- Relanza lo que está en pantalla para que tome las opciones nuevas.
-- Recorre los procesos vivos: cada salida con SU id (dos monitores pueden
-- tener wallpapers distintos). `S.status.output` puede ser "*": se expande a
-- las salidas reales, porque "*" no es un nombre y `--output '*'` no arranca
-- en ningún monitor (F3a-02, F3a-07).
local function restart_running()
	local jobs = outputs_lib.jobs(S.procs, S.status, noctalia.outputs())
	for _, job in ipairs(jobs) do
		local id, output = job.id, job.output
		resolve_item(id, function(item: any?)
			if item == nil then
				return
			end
			launch(item, output, options_for(id))
		end)
	end
end

local function apply(id: string, output: string?, force: boolean?)
	if type(id) ~= "string" or id == "" then
		return
	end
	resolve_item(id, function(item: any?)
		if item == nil then
			noctalia.notifyError(noctalia.tr("panel.missing_item"), id)
			return
		end

		if store.is_blocked(S.state, id) and not force then
			noctalia.notifyError(noctalia.tr("gpu.blocked", { name = tostring(item.title or id) }))
			return
		end

		-- "*" = todas las salidas (lo que hace `setWallpaper` sin conector).
		if output == "*" then
			local opts = options_for(id)
			local targets: { string } = {}
			for _, entry in ipairs(noctalia.outputs()) do
				if type(entry.name) == "string" and entry.name ~= "" then
					targets[#targets + 1] = entry.name
				end
			end
			if #targets == 0 then
				noctalia.notifyError(noctalia.tr("panel.apply_failed"), tostring(item.title or id))
				return
			end
			-- El comodín se persiste como tal: al recargar el shell hay que
			-- relanzar en TODAS las salidas, no sólo en la última que
			-- respondió (F-review-2). Antes se guardaba la salida concreta y
			-- los demás monitores quedaban sin wallpaper al reiniciar.
			local pending = #targets
			local applied = 0
			for _, target in ipairs(targets) do
				launch(item, target, opts, function(ok: boolean)
					if ok then
						applied = applied + 1
						mark_running(item, target, opts.fps)
					end
					pending = pending - 1
					if pending == 0 then
						if applied > 0 then
							S.state.last = { id = item.id, output = "*" }
							save()
							publish_store()
						end
						S.status.output = "*"
						publish_status()
					end
				end)
			end
			return
		end

		local target = output or current_output()
		if not target then
			noctalia.notifyError(noctalia.tr("panel.apply_failed"), tostring(item.title or id))
			return
		end

		local opts = options_for(id)
		launch(item, target, opts, function(ok: boolean)
			if ok then
				mark_applied(item, target, opts.fps)
			end
		end)
	end)
end

-- ── ciclo ────────────────────────────────────────────────────────────────────

local function cycle_ids(): { string }
	local ids = (S.state.cycle and S.state.cycle.ids) or {}
	if #ids > 0 then
		return ids
	end
	local all: { string } = {}
	for _, item in ipairs(S.items) do
		if type(item) == "table" and type(item.id) == "string" then
			all[#all + 1] = item.id
		end
	end
	return all
end

local function cycle_tick()
	local cycle = S.state.cycle
	if cycle == nil or cycle.active ~= true then
		return
	end
	if not cycle_lib.due(now(), S.cycle.nextAt) then
		return
	end
	local next_id, index = cycle_lib.next(cycle_ids(), S.cycle.index, cycle.order, math.random)
	S.cycle.index = index
	if next_id == nil then
		return
	end
	apply(next_id, nil, false)
	S.cycle.nextAt = now() + cycle_lib.interval_ms(cycle.minutes)
	publish_status()
end

local function cycle_set(ids: { string }?, minutes: any, order: any, active: boolean)
	local cycle = S.state.cycle
	cycle.ids = cycle_lib.sanitize_ids(ids or cycle.ids or {})
	cycle.minutes = cycle_lib.minutes(minutes, cycle.minutes)
	cycle.order = cycle_lib.order(order)
	cycle.active = active
	S.cycle.index = 0
	if active then
		cycle_tick()
	end
	save()
	publish_status()
end

-- ── medición de GPU ──────────────────────────────────────────────────────────

local function probe_finish()
	local id = S.probe.id
	local result = id and S.probe.results[id] or nil
	local threshold = probe.threshold(setting("gpu_threshold", probe.DEFAULT_THRESHOLD))

	if result and probe.heavy(result, threshold) then
		S.state = store.block(S.state, id :: string, result, "gpu")
		noctalia.notify(noctalia.tr("gpu.marked"), noctalia.tr("gpu.marked_body", {
			busy = tostring(math.floor(result.busy_pct)),
		}))
		save()
		publish_store()
	end

	-- Se restaura el tipo que había: un video local vuelve con mpvpaper y una
	-- imagen con setWallpaper. Con el motor, un video reaparecía como
	-- `linux-wallpaperengine --bg '/ruta/al.mp4'`.
	for output, restoreId in pairs(S.probe.restore) do
		resolve_item(restoreId, function(item: any?)
			if item then
				launch(item, output, options_for(restoreId))
			else
				playback.stop(output)
			end
		end)
	end
	S.probe.restore = {}
	S.probe.id = nil
	S.probe.output = nil
	S.probe.prev = nil
	S.probe.phase = "idle"
	publish_status()
end

local function probe_start(id: string)
	local item = find_item(id)
	local output = noctalia.focusedOutputName()
	if not item or not output then
		return
	end
	if not gpuprobe.available() then
		noctalia.notifyError(noctalia.tr("gpu.unavailable"))
		return
	end

	-- Guarda qué había en pantalla para devolverlo al terminar la medición.
	local previous = S.procs[output]
	if previous then
		S.probe.restore[output] = previous.id
	end

	local opts = options_for(id)
	S.probe.id = id
	S.probe.output = output
	S.probe.startedAt = now()
	S.probe.prev = gpuprobe.read()
	S.probe.phase = "warmup"
	launch(item, output, opts, function(ok: boolean)
		if not ok then
			-- No se mide lo que no arrancó: la fase vuelve a idle para que la
			-- cola siga con el próximo item.
			S.probe.id = nil
			S.probe.output = nil
			S.probe.prev = nil
			S.probe.phase = "idle"
			publish_status()
			return
		end
		mark_running(item, output, opts.fps)
		publish_status()
	end)
end

local function probe_tick()
	local phase = S.probe.phase
	if phase == "idle" then
		if #S.probe.queue > 0 then
			local nextId = table.remove(S.probe.queue, 1)
			if nextId then
				probe_start(nextId)
			end
		end
		return
	end

	local warmup = probe.warmup(setting("probe_warmup_ms", probe.WARMUP_MS))
	local sample = probe.sample(setting("probe_sample_ms", probe.SAMPLE_MS))
	local elapsed = now() - S.probe.startedAt
	local step = probe.step(phase, elapsed, warmup, sample)

	if step == "sample" then
		S.probe.prev = gpuprobe.read()
		S.probe.startedAt = now()
		S.probe.phase = "sample"
		return
	end

	if step == "finish" then
		local current = gpuprobe.read()
		local prev = S.probe.prev
		if current and prev then
			local profile = gpuprobe.profile(prev, current, elapsed)
			if profile and S.probe.id then
				S.probe.results[S.probe.id :: string] = profile
			end
		end
		probe_finish()
	end
end

-- ── sondeo de estado del CLI ─────────────────────────────────────────────────

-- `we status` cada 2 s: la verdad sobre qué corre la tiene el CLI, no un
-- pidfile. Si no responde se mantiene lo último publicado.
local function poll_status()
	if now() - S.statusAt < STATUS_MS then
		return
	end
	S.statusAt = now()
	playback.status_raw(function(decoded: any?, err: string?)
		if err or decoded == nil then
			return
		end
		local mapped = playback.map_status(decoded)
		-- Poda: sólo quedan las salidas que `we status` sigue reportando como
		-- vivas, así el probe no restaura un id fantasma (F3a-08). Dentro de
		-- la ventana de gracia NO se poda: un apply recién lanzado puede
		-- todavía no figurar en `we status` y, si se podara, las opciones no
		-- lo relanzarían (F-review-7).
		local alive: { [string]: boolean } = {}
		for _, entry in ipairs(playback.processes(decoded)) do
			local name = entry.output or entry.screen or entry.screen_root
			if type(name) == "string" and name ~= "" then
				alive[name] = true
			end
		end
		S.procs = outputs_lib.prune(S.procs, alive, now() < S.status.graceUntil)
		if mapped.running then
			S.status.running = true
			-- La pausa sólo se pisa si el backend la dice: si el campo no
			-- viene, se conserva la que puso el usuario (si no, cada poll la
			-- apagaba y no había forma de reanudar) (F-review-3).
			S.status.paused = playback.merge_paused(S.status.paused, mapped)
			-- El compat del item en pantalla: si el backend no pudo resolver
			-- el índice, el anterior era de otro item y no puede quedar
			-- pegado (F-review-9).
			S.status.compat = compat.for_status(mapped, S.status.compat, S.status.id)
			S.status.id = mapped.id or S.status.id
			S.status.title = mapped.title or S.status.title
			S.status.output = mapped.output or S.status.output
			S.status.since = mapped.since or S.status.since
			S.status.fps = mapped.fps or S.status.fps
		elseif S.status.kind == "process" then
			-- Lo que corría ya no está: se limpia salvo que estemos dentro de
			-- la ventana de gracia de un apply recién lanzado.
			if now() >= S.status.graceUntil and S.status.paused ~= true then
				S.status.running = false
				S.status.id = nil
				S.status.title = nil
				S.status.output = nil
				S.status.since = nil
				S.status.fps = nil
				S.status.kind = nil
				S.status.compat = nil
			end
		end
		publish_status()
	end)
end

-- ── acciones del panel ───────────────────────────────────────────────────────

local function act_set_options(req: any)
	if req.id then
		S.state = store.replace_override(S.state, req.id, req.engine)
	else
		local changed: { string } = {}
		for _, field in ipairs(engine.FIELDS) do
			local before = (S.state.defaults or {})[field.key]
			local after = (req.engine or {})[field.key]
			if before ~= after then
				changed[#changed + 1] = field.key
			end
		end
		S.state = store.replace_defaults(S.state, req.engine)
		if req.clear_overrides and #changed > 0 then
			S.state = store.drop_override_keys(S.state, changed)
		end
	end
	save()
	publish_store()
	-- Las opciones son argumentos de un proceso nuevo: se relanza lo que está
	-- en pantalla salvo que el panel pida lo contrario.
	if req.restart ~= false then
		restart_running()
	end
end

local function act_set_view(req: any)
	local view = S.state.view
	if req.mode == "grid" or req.mode == "carousel" then
		view.mode = req.mode
	end
	if req.columns then
		view.columns = util.clamp(tonumber(req.columns) or view.columns, 2, 8)
	end
	if req.spacing then
		view.spacing = util.clamp(tonumber(req.spacing) or view.spacing, 0, 100)
	end
	if type(req.apply_on) == "boolean" then
		view.apply_on = req.apply_on
	end
	if type(req.view_label) == "boolean" then
		view.view_label = req.view_label
	end
	-- Disposición por modo: cada uno con su layout y sus medidas (0 = automático).
	for _, key in ipairs({ "carousel", "grid" }) do
		local patch = req[key]
		if type(patch) == "table" then
			local actual = view[key]
			if patch.layout == "full" or patch.layout == "minimal" then
				actual.layout = patch.layout
			end
			if patch.w ~= nil then
				actual.w = util.clamp(tonumber(patch.w) or actual.w, 0, 1200)
			end
			if patch.panel_w ~= nil then
				actual.panel_w = util.clamp(tonumber(patch.panel_w) or actual.panel_w or 0, 0, 1900)
			end
			if patch.h ~= nil then
				actual.h = util.clamp(tonumber(patch.h) or actual.h, 0, 900)
			end
			if type(patch.progress) == "boolean" then
				actual.progress = patch.progress
			end
			-- Carrusel: siempre impar (el enfocado va al centro).
			if patch.slots ~= nil then
				local valor = math.floor(tonumber(patch.slots) or actual.slots or 5)
				if valor % 2 == 0 then
					valor = valor + 1
				end
				actual.slots = math.max(3, math.min(9, valor))
			end
			-- El arco del carrusel: caída, piso de encogimiento y lift.
			if patch.falloff ~= nil then
				actual.falloff = util.clamp(tonumber(patch.falloff) or actual.falloff, 0, 100)
			end
			if patch.min_scale ~= nil then
				actual.min_scale = util.clamp(tonumber(patch.min_scale) or actual.min_scale, 20, 100)
			end
			if patch.lift ~= nil then
				actual.lift = util.clamp(tonumber(patch.lift) or actual.lift, 0, 100)
			end
		end
	end
	save()
	publish_store()
end

-- Publica los filtros vigentes: el panel dibuja los chips con esto.
local function publish_wallhaven_filters()
	local filters = S.wallhaven.filters
	S.state.wallhaven_filters = {
		purity = filters.purity,
		categories = filters.categories,
		sorting = filters.sorting,
		order = filters.order,
		ratios = filters.ratios,
		res = filters.res,
		resmode = filters.resmode,
		query = filters.query,
		page = S.wallhaven.page,
		last_page = S.wallhaven.lastPage,
		has_more = S.wallhaven.hasMore == true,
	}
	save()
	publish_store()
end

local function act_set_wallhaven(req: any)
	local filters = S.wallhaven.filters
	local changed = false

	-- Cada filtro se copia sólo si vino, y cualquier cambio que no sea la
	-- página reinicia la búsqueda desde la primera.
	if type(req.query) == "string" then
		filters.query = req.query
		changed = true
		-- `toplist` + texto devuelve un puñado de resultados; con relevancia
		-- son miles.
		if req.query ~= "" and filters.sorting == "toplist" then
			filters.sorting = "relevance"
		end
	end
	for _, campo in ipairs({ "purity", "categories", "sorting", "order", "ratios" }) do
		if type(req[campo]) == "string" then
			filters[campo] = req[campo]
			changed = true
		end
	end
	if req.res ~= nil then
		-- Cadena vacía = limpiar la resolución.
		filters.res = req.res
		changed = true
	elseif type(req.atleast) == "string" then
		filters.res = req.atleast
		changed = true
	end
	if req.resmode ~= nil then
		filters.resmode = (req.resmode == "exact") and "exact" or "atleast"
		changed = true
	end

	if req.page then
		S.wallhaven.page = math.max(1, math.floor(tonumber(req.page) or 1))
	elseif changed then
		S.wallhaven.page = 1
	end

	publish_wallhaven_filters()

	-- Se limpia siempre: lo acumulado era de la búsqueda anterior.
	S.wallhaven.items = {}
	S.wallhaven.pending = nil
	S.wallhaven.hasMore = false
	S.wallhaven.batch = 0
	S.wallhaven.retries = 0
	publish_status()
	wallhaven_svc.fetch(S.wallhaven.page, false)
end

-- La API rota el seed por request, así que "otra página" trae ids nuevos: se
-- pide un lote corto (hasta 3 páginas, tope de ritmo) y el dedupe por id de
-- `merge` deja la lista sin repetidos. El grid lo dispara al llegar al final.
local function act_wallhaven_more(_req: any)
	-- Un lote en curso (loading o página agendada) no se reinicia: el botón y
	-- el final del grid pueden disparar varias veces.
	if source() ~= "wallhaven" or S.wallhaven.loading == true or S.wallhaven.pending ~= nil or S.wallhaven.batch > 0 then
		return
	end
	local pages = src_wh.batch_size(
		S.wallhaven.page,
		S.wallhaven.lastPage,
		#S.wallhaven.items,
		wallhaven_svc.cap(),
		src_wh.BATCH_PAGES
	)
	if pages <= 0 then
		S.wallhaven.hasMore = false
		S.wallhaven.pending = nil
		S.wallhaven.batch = 0
		publish_status()
		publish_catalog()
		return
	end
	S.wallhaven.pending = nil
	S.wallhaven.nextAt = now()
	wallhaven_svc.fetch(S.wallhaven.page + 1, true, pages)
end

local function act_property(req: any, clear: boolean)
	local id = tostring(req.id or "")
	if id == "" then
		return
	end
	if clear then
		S.state.properties[id] = nil
	else
		local name = tostring(req.name or "")
		if name == "" then
			return
		end
		local current = S.state.properties[id] or {}
		if req.value == nil or tostring(req.value) == "" then
			current[name] = nil
		else
			current[name] = req.value
		end
		S.state.properties[id] = current
	end
	save()
	publish_store()
	if S.status.id == id then
		restart_running()
	end
end

local function act_pause(paused: boolean)
	-- SIGSTOP/SIGCONT: congela el wallpaper sin matarlo, así se reanuda donde
	-- estaba. Los PIDs salen de `we status` porque mpvpaper no lleva
	-- `--screen-root` en su argv; sin PIDs se cae al patrón por salida, que
	-- cubre motor y mpvpaper (F3a-03).
	playback.status_raw(function(decoded: any?, err: string?)
		local pids: { number } = {}
		if err == nil and decoded ~= nil then
			pids = playback.pids(decoded)
		end
		if #pids > 0 then
			playback.signal_pids(pids, paused)
		else
			for _, output in ipairs(outputs_lib.real(noctalia.outputs())) do
				playback.signal(output, paused)
			end
		end
	end)
	S.status.paused = paused
	publish_status()
end

local function act_favorite(req: any)
	if type(req.id) ~= "string" then
		return
	end
	local item = find_item(req.id)
	local title = item and item.title or req.id
	S.state = store.toggle_favorite(S.state, req.id)
	save()
	publish_store()
	noctalia.notify(tostring(title) .. (((S.state.favorites or {})[req.id]) and " ★" or " ☆"))
end

local function act_source(req: any)
	local next_source = req.source
	if next_source == "engine" or next_source == "images" or next_source == "videos" or next_source == "wallhaven" then
		S.state.source = next_source
		-- Salir de Wallhaven cancela la página agendada: si no, al volver
		-- arrancaba un fetch de la consulta anterior.
		if next_source ~= "wallhaven" then
			S.wallhaven.pending = nil
			S.wallhaven.loading = false
		end
		save()
		-- Publicar primero: el panel refleja la fuente al instante y el
		-- escaneo no bloquea la UI.
		publish_store()
		ensure_catalog(true)
	end
end

local function act_screen(req: any)
	noctalia.state.set("wes_screen", {
		screen = tostring(req.screen or "browse"),
		id = req.id,
		nonce = tostring(now()) .. ":" .. tostring(math.random(1, 1000000)),
	})
end

-- Reporte autocontenido: estado, catálogo, procesos vivos y las últimas líneas
-- del log del motor. Sirve para diagnosticar sin acceso a la máquina.
local function act_report()
	local fecha = "?"
	local ok_date, stamped = pcall(function()
		return os.date("%Y-%m-%d %H:%M:%S")
	end)
	if ok_date and type(stamped) == "string" then
		fecha = stamped
	end
	local reporte: { string } = {
		"# b3l0w wallpaper — reporte de diagnóstico",
		"fecha: " .. fecha,
		"fuente: " .. tostring(S.state.source) .. " | items: " .. tostring(#S.items)
			.. " | debug: " .. tostring(S.state.debug == true),
		"vista: " .. tostring(S.state.view.mode) .. " | columnas: " .. tostring(S.state.view.columns)
			.. " | carrusel: " .. tostring(S.state.view.carousel.w) .. "x" .. tostring(S.state.view.carousel.h)
			.. " | grilla: " .. tostring(S.state.view.grid.w) .. "x" .. tostring(S.state.view.grid.h),
		"wallhaven: página " .. tostring(S.wallhaven.page) .. "/" .. tostring(S.wallhaven.lastPage)
			.. " | items " .. tostring(#S.wallhaven.items) .. " | tope " .. tostring(wallhaven_svc.cap())
			.. " | has_more " .. tostring(S.wallhaven.hasMore == true)
			.. " | error " .. tostring(S.wallhaven.error),
		"status: id=" .. tostring(S.status.id) .. " output=" .. tostring(S.status.output)
			.. " running=" .. tostring(S.status.running == true) .. " paused=" .. tostring(S.status.paused == true)
			.. " fps=" .. tostring(S.status.fps),
		"catálogo: root=" .. tostring(S.itemsRoot) .. " items=" .. tostring(#S.items)
			.. " error=" .. tostring(S.itemsError),
	}
	noctalia.runAsync("pgrep -af '[l]inux-wallpaperengine|[m]pvpaper' || true", function(result: any)
		local procs = "ninguno"
		if type(result) == "table" and type(result.stdout) == "string" and result.stdout ~= "" then
			procs = string.gsub(result.stdout, "\n", " | ")
		end
		table.insert(reporte, "procesos: " .. procs)
		local motor = noctalia.readFile((S.dataDir or "/tmp") .. "/engine.log")
		if type(motor) == "string" and motor ~= "" then
			local lineas: { string } = {}
			for linea in string.gmatch(motor, "[^\n]+") do
				lineas[#lineas + 1] = linea
			end
			local desde = math.max(1, #lineas - 15)
			table.insert(reporte, "--- engine.log (últimas " .. tostring(#lineas - desde + 1) .. " líneas) ---")
			for index = desde, #lineas do
				table.insert(reporte, lineas[index])
			end
		end
		local texto = table.concat(reporte, "\n")
		local destino = (S.dataDir or "/tmp") .. "/debug-report.txt"
		local ok = noctalia.writeFile(destino, texto)
		-- Volcado en JSON del estado: lo consume quien no puede leer el panel.
		local dump = noctalia.json.encode({
			generated = fecha,
			source = S.state.source,
			items = #S.items,
			items_error = S.itemsError,
			root = S.itemsRoot,
			status = {
				running = S.status.running == true,
				paused = S.status.paused == true,
				id = S.status.id,
				title = S.status.title,
				output = S.status.output,
				fps = S.status.fps,
			},
			wallhaven = {
				page = S.wallhaven.page,
				last_page = S.wallhaven.lastPage,
				items = #S.wallhaven.items,
				error = S.wallhaven.error,
			},
			store = S.state,
		})
		if type(dump) == "string" then
			noctalia.writeFile((S.dataDir or "/tmp") .. "/debug-state.json", dump)
		end
		for linea in string.gmatch(texto, "[^\n]+") do
			noctalia.log("[reporte] " .. linea)
		end
		if ok then
			noctalia.notify("b3l0w wallpaper", "Reporte en " .. destino)
		else
			noctalia.notifyError("b3l0w wallpaper", "No se pudo escribir el reporte")
		end
	end)
end

local function act_color(req: any)
	local hex = tostring(req.color or ""):gsub("#", "")
	if not string.match(hex, "^%x%x%x%x%x%x$") then
		noctalia.notifyError(noctalia.tr("panel.color_invalid"), tostring(req.color or ""))
		return
	end
	playback.color(hex, S.dataDir or "/tmp", function(path: string?, err: string?)
		if err or path == nil then
			dbg("color-failed", { err = err })
			noctalia.notifyError(noctalia.tr("panel.apply_failed"), "color #" .. hex)
			return
		end
		-- La salida se resuelve acá: en el click `focusedOutputName()` puede
		-- venir vacío y el host ya tiene foco cuando vuelve el CLI (F3a-14).
		local target = current_output()
		if not target then
			noctalia.notifyError(noctalia.tr("panel.apply_failed"), "color #" .. hex)
			return
		end
		playback.stop(target)
		noctalia.setWallpaper(target, path)
		noctalia.setWallpaperEnabled(target, true)
		S.state.color = "#" .. hex
		-- `last` nunca es nil: `store.copyState` indexaba `state.last.id` y
		-- reventaba toda mutación del store (favoritos, opciones, bloqueo).
		-- La misma forma que deja `stop()`.
		S.state.last = store.empty_last()
		save()
		publish_store()
		S.status.id = "color:#" .. hex
		S.status.title = "Color #" .. hex
		S.status.output = target
		S.status.since = now()
		S.status.fps = nil
		S.status.kind = "image"
		S.status.running = false
		publish_status()
	end)
end

local ACTIONS: { [string]: (any) -> () } = {
	apply = function(req)
		apply(tostring(req.id or ""), req.output, req.force == true)
	end,
	stop = function(req)
		stop(req.output)
	end,
	refresh = function()
		ensure_catalog(true)
	end,
	cycle_start = function(req)
		cycle_set(req.ids, req.minutes, req.order, true)
	end,
	cycle_stop = function()
		cycle_set(nil, nil, nil, false)
	end,
	probe = function(req)
		if req.id then
			if S.probe.phase == "idle" then
				probe_start(req.id)
			else
				table.insert(S.probe.queue, req.id)
			end
		end
	end,
	probe_all = function()
		for _, id in ipairs(probe.queue(S.items, S.state.blocklist, S.probe.results)) do
			table.insert(S.probe.queue, id)
		end
		publish_status()
	end,
	set_options = act_set_options,
	set_property = function(req)
		act_property(req, false)
	end,
	clear_properties = function(req)
		act_property(req, true)
	end,
	set_wh_max = function(req)
		S.state.wallhaven_max = math.max(24, math.min(2400, tonumber(req.value) or 1200))
		save()
		-- Sin publicar, el select del panel seguía mostrando el valor viejo.
		publish_store()
		-- Cambiar el tope reinicia la carga acumulada.
		S.wallhaven.items = {}
		S.wallhaven.page = 1
		S.wallhaven.pending = nil
		wallhaven_svc.fetch(1, false)
	end,
	set_debug = function(req)
		S.state.debug = req.enabled ~= false
		save()
		publish_store()
		noctalia.log("[debug] " .. (S.state.debug and "activado" or "desactivado"))
	end,
	debug_dump = act_report,
	-- Alias del encargo: mismo reporte.
	report = act_report,
	set_theme = function(req)
		S.state.sync_colors = req.enabled ~= false
		save()
		publish_store()
	end,
	-- Borde de aviso de compatibilidad en las cards (`compat` partial/unsupported).
	set_compat_warning = function(req)
		S.state.show_compat_warning = req.enabled ~= false
		save()
		publish_store()
	end,
	favorite = act_favorite,
	pause = function()
		act_pause(true)
	end,
	resume = function()
		act_pause(false)
	end,
	unblock = function(req)
		S.state = store.unblock(S.state, tostring(req.id or ""))
		save()
		publish_store()
		-- Desbloqueado: si era el que estaba en pantalla, se puede reintentar.
		restart_running()
	end,
	open_screen = act_screen,
	-- Alias viejo (`screen` con `name`).
	screen = function(req)
		act_screen({ screen = req.name or req.screen, id = req.id })
	end,
	nav = function(req)
		-- La rueda sobre el widget de la barra llega acá; también sirve para
		-- manejar la vista desde la CLI.
		noctalia.state.set("wes_nav", {
			delta = tonumber(req.delta) or 0,
			nonce = tostring(now()) .. ":" .. tostring(math.random(1, 1000000)),
		})
	end,
	set_wallhaven = act_set_wallhaven,
	wallhaven_more = act_wallhaven_more,
	set_source = act_source,
	set_local_sort = function(req)
		local sort = tostring(req.sort or "name")
		if sort ~= "date" and sort ~= "random" then
			sort = "name"
		end
		S.state.local_sort = sort
		save()
		publish_store()
		-- Reordenar = volver a escanear la carpeta de la fuente actual.
		ensure_catalog(true)
	end,
	apply_color = act_color,
	set_view = act_set_view,
}

local function handle(req: any)
	if type(req) ~= "table" then
		return
	end
	if req.nonce ~= nil and req.nonce == S.lastNonce then
		return
	end
	S.lastNonce = req.nonce

	local action = tostring(req.action or "")
	dbg("ipc", { action = action, id = req.id, output = req.output })
	local run = ACTIONS[action]
	if run then
		run(req)
	else
		noctalia.log("[req] acción desconocida: " .. action)
	end
end

-- ── callbacks del host ───────────────────────────────────────────────────────

function onConfigChanged()
	noctalia.log("[service] settings actualizados")
	ensure_catalog(false)
	publish_status()
end

-- Permite manejar el service desde la CLI, además del panel:
--   noctalia msg plugin b3l0w/wallpaper:start all apply '{"id":"123","output":"eDP-1"}'
function onIpc(event: string, payload: any)
	if event == "refresh" then
		ensure_catalog(true)
		return
	end

	local request: any = nil
	if type(payload) == "table" then
		request = payload
	elseif type(payload) == "string" and payload ~= "" then
		local ok, decoded = pcall(function()
			return noctalia.json.decode(payload)
		end)
		if ok and type(decoded) == "table" then
			request = decoded
		end
	end

	if request == nil then
		return
	end
	request.action = request.action or event
	handle(request)
end

function update()
	if now() - S.catalogTickAt > CATALOG_TICK_MS then
		S.catalogTickAt = now()
		ensure_catalog(false)
	end

	if now() - S.thumbsAt > THUMBS_TICK_MS then
		S.thumbsAt = now()
		thumbs_svc.video_thumbs()
	end

	if now() - S.colorsAt > THUMBS_TICK_MS then
		S.colorsAt = now()
		colors_svc.generate_colors()
	end

	-- Página siguiente de Wallhaven, espaciada para no chocar con el límite de
	-- la API: arranque rápido mientras la lista es corta, después 1,2 s.
	local gap = (#S.wallhaven.items < 120) and 400 or 1200
	if S.wallhaven.pending and source() == "wallhaven" and now() - S.wallhaven.nextAt > gap then
		local next_page = S.wallhaven.pending
		S.wallhaven.nextAt = now()
		S.wallhaven.pending = nil
		wallhaven_svc.fetch(next_page, true, S.wallhaven.batch)
	end

	cycle_tick()
	probe_tick()
	poll_status()
	flush()
end

-- ── arranque ─────────────────────────────────────────────────────────────────

local dataDir = noctalia.pluginDataDir()
S.dataDir = dataDir

local fresh_state = dataDir ~= nil and not store.has_state(dataDir)

if dataDir then
	S.state = store.load(dataDir)
else
	S.state = store.defaults()
	noctalia.log("[service] sin directorio de datos: la configuración no se persiste")
end
seed_debug()
seed_wallhaven_filters()
if fresh_state then
	seed_view()
	save()
	noctalia.log("[store] primer arranque: vista desde el manifiesto")
end

math.randomseed(math.floor(now() % 2147483647))

noctalia.state.watch(REQUEST_KEY, handle)
noctalia.setUpdateInterval(TICK_MS)

ensure_catalog(false)
publish_store()
publish_status()

-- Restaura lo que estaba sonando antes de una recarga del shell. Se marca
-- recién cuando el CLI confirma: si falla, `last` sigue siendo el intento y no
-- hay estado "aplicado" fantasma (F3a-04).
local last = S.state.last
if type(last) == "table" and type(last.id) == "string" and last.id ~= "" then
	local lastId = last.id
	-- `last.output` puede ser el comodín "*": entonces hay que relanzar en
	-- todas las salidas reales, no sólo en una (F-review-2).
	for _, job in ipairs(outputs_lib.last_jobs(last, noctalia.outputs())) do
		local target = job.output
		resolve_item(lastId, function(item: any?)
			if item then
				local opts = options_for(lastId)
				launch(item, target, opts, function(ok: boolean)
					if ok then
						mark_running(item, target, opts.fps)
						publish_status()
					end
				end)
			end
		end)
	end
end
