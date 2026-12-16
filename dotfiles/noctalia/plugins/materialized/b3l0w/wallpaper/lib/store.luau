--!strict
-- Estado persistente del plugin (state.json dentro de pluginDataDir).
--
-- Todo lo que vuelve del disco pasa por migrate(): se contrasta contra
-- defaults() y se descarta lo que no encaja, de modo que un state.json viejo o
-- editado a mano nunca rompe un spawn. Las funciones que devuelven un estado
-- devuelven una copia: el service reasigna su propia referencia y nadie más ve
-- la mutación.
--
-- La versión 1 del archivo se conserva tal cual: los campos, los nombres y los
-- rangos son los que ya escribió el plugin viejo.

local engine = require("./engine.luau")
local keys = require("./keys.luau")

local M = {}

export type CycleState = { active: boolean, minutes: number, order: string, ids: { string } }
export type LastState = { id: string?, output: string? }
-- Ajustes de una vista. `w`/`h` en 0 significan automático: se derivan del
-- ancho del panel o de la proporción de la tarjeta.
export type LayoutState = {
	layout: string, -- "full" | "minimal"
	w: number,
	h: number,
	progress: boolean, -- sólo tiene efecto en el carrusel
	-- Cuántos wallpapers se ven a la vez en el carrusel (3, 5, 7 o 9). En la
	-- grilla no aplica: siempre vale 5 (el máximo).
	slots: number,
	-- Ancho pedido para el panel de esta vista (0 = automático). El host no sabe
	-- redimensionar un panel abierto, así que el plugin declara una escalera de
	-- entries con anchos fijos (cada 100 px entre 800 y 1900) y abre la que
	-- corresponde; este valor elige el escalón.
	panel_w: number,
	-- El arco del carrusel: cuánto encogen las laterales (0 = sin arco).
	falloff: number,
	-- El piso de encogimiento de las laterales (20..100).
	min_scale: number,
	-- El lift: cuánto se levantan las laterales (0..100).
	lift: number,
}

type ViewState = {
	mode: string,
	columns: number,
	-- Separación del carrusel: 0 = tarjetas pegadas, 100 = muy separadas.
	spacing: number,
	-- Selector "Aplicar en" visible en la barra superior.
	apply_on: boolean,
	-- Texto (en vez de sólo el icono) en el selector carrusel/grilla.
	view_label: boolean,
	carousel: LayoutState,
	grid: LayoutState,
}
export type BlockEntry = {
	busy_pct: number?,
	freq_mhz: number?,
	at: number?,
	reason: string,
}
export type State = {
	version: number,
	defaults: engine.Opts,
	overrides: { [string]: engine.Opts },
	-- Propiedades del proyecto por wallpaper (--set-property).
	properties: { [string]: { [string]: any } },
	blocklist: { [string]: BlockEntry },
	cycle: CycleState,
	last: LastState,
	source: string,
	-- El tema sigue la paleta del wallpaper (como los plugins de la casa).
	sync_colors: boolean,
	-- Borde de aviso en las cards de escenas convertidas a MP4 (`compat.state`
	-- `partial`/`unsupported`). Apagado, las cards se ven normales.
	show_compat_warning: boolean,
	-- Trazas detalladas en el log. Apagado por defecto: el log del host es uno
	-- solo y el ruido tapa los errores reales.
	debug: boolean?,
	-- Orden del catálogo local: name | date | random.
	local_sort: string,
	-- Último color sólido aplicado (#rrggbb).
	color: string?,
	-- Filtros vigentes de Wallhaven (los publica el service al cambiarlos).
	wallhaven_filters: { [string]: any }?,
	-- Tope de resultados de Wallhaven por consulta.
	wallhaven_max: number?,
	view: ViewState,
	-- Marcados por el usuario; sobreviven al reescaneo del catálogo.
	favorites: { [string]: boolean },
}

-- ── constantes ─────────────────────────────────────────────────────────

local STATE_FILE = "state.json"
local VERSION = 1
local DEFAULT_MINUTES = 15
local DEFAULT_COLUMNS = 0
local DEFAULT_SPACING = 15
local MAX_MINUTES = 1440
local MIN_WALLHAVEN_MAX = 24
local MAX_WALLHAVEN_MAX = 2400

-- ── coerción ───────────────────────────────────────────────────────────

-- Tabla o vacío: `pairs(nil)` explota y `pairs("x")` también.
local function asTable(value: any): { [any]: any }
	if type(value) == "table" then
		return value :: { [any]: any }
	end
	return {}
end

local function asString(value: any): string?
	if type(value) == "string" then
		return value
	end
	return nil
end

-- Número finito; NaN e infinitos no sobreviven al disco.
local function asNumber(value: any): number?
	if type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge then
		return value
	end
	return nil
end

-- Entero dentro de rango; fuera de rango se recorta, no se descarta.
local function clampInt(value: number?, fallback: number, lo: number, hi: number): number
	local n = math.floor(value or fallback)
	if n < lo then
		return lo
	elseif n > hi then
		return hi
	end
	return n
end

-- Columnas de la grilla: 0 es "automático" (el ancho real manda); cualquier
-- valor explícito se recorta a 2..8. Un 1 o un negativo no es una grilla.
local function cleanColumns(value: any): number
	local n = asNumber(value)
	if n == nil or math.floor(n) <= 0 then
		return DEFAULT_COLUMNS
	end
	return clampInt(n, DEFAULT_COLUMNS, 2, 8)
end

-- ── copia ──────────────────────────────────────────────────────────────

local function copyOpts(source: engine.Opts?): engine.Opts
	local out: engine.Opts = {}
	if type(source) == "table" then
		for key, value in pairs(source) do
			out[key] = value
		end
	end
	return out
end

-- La forma canónica de "no hay último wallpaper": SIEMPRE una tabla, con
-- `id`/`output` en nil. Dejar `last` en `nil` (lo que hacía `act_color`)
-- reventaba `copyState` y con él toda mutación del store (F-review-1).
function M.empty_last(): LastState
	return { id = nil, output = nil }
end

-- Copia plana de una disposición: LayoutState sólo tiene escalares.
local function copyLayout(layout: LayoutState?): LayoutState
	local out: { [string]: any } = {}
	if type(layout) == "table" then
		for key, value in pairs(layout) do
			out[key] = value
		end
	end
	return out :: LayoutState
end

-- Copia de los filtros de Wallhaven (escalares: lo garantiza migrate).
local function copyFilters(filters: { [string]: any }?): { [string]: any }?
	if type(filters) ~= "table" then
		return nil
	end
	local out: { [string]: any } = {}
	for key, value in pairs(filters) do
		out[key] = value
	end
	return out
end

-- Copia estructural explícita: el llamador puede mutar el resultado sin tocar
-- el original. Las tablas anidadas también se copian (`view.carousel`,
-- `view.grid` y los filtros de Wallhaven): compartirlas hacía que ajustar el
-- `slots` de una copia corrompiera el estado ya publicado en el host.
local function copyState(state: State): State
	local properties: { [string]: { [string]: any } } = {}
	for id, props in pairs(state.properties or {}) do
		local copy: { [string]: any } = {}
		for name, value in pairs(props) do
			copy[name] = value
		end
		properties[id] = copy
	end

	local overrides: { [string]: engine.Opts } = {}
	for id, opts in pairs(state.overrides) do
		overrides[id] = copyOpts(opts)
	end

	local blocklist: { [string]: BlockEntry } = {}
	for id, entry in pairs(state.blocklist) do
		blocklist[id] = {
			busy_pct = entry.busy_pct,
			freq_mhz = entry.freq_mhz,
			at = entry.at,
			reason = entry.reason,
		}
	end

	local ids: { string } = {}
	for index, id in ipairs(state.cycle.ids) do
		ids[index] = id
	end

	local favorites: { [string]: boolean } = {}
	for id, flag in pairs(state.favorites or {}) do
		if flag then
			favorites[id] = true
		end
	end

	-- `last` puede no ser tabla (un estado viejo, o el service que lo
	-- vació): indexarlo sin guarda reventaba toda mutación del store.
	local last: LastState = if type(state.last) == "table" then state.last else M.empty_last()

	return {
		version = state.version,
		defaults = copyOpts(state.defaults),
		overrides = overrides,
		properties = properties,
		blocklist = blocklist,
		cycle = {
			active = state.cycle.active,
			minutes = state.cycle.minutes,
			order = state.cycle.order,
			ids = ids,
		},
		last = { id = last.id, output = last.output },
		source = state.source or "engine",
		sync_colors = state.sync_colors ~= false,
		show_compat_warning = state.show_compat_warning ~= false,
		debug = state.debug,
		local_sort = state.local_sort or "name",
		color = state.color,
		favorites = favorites,
		-- Los filtros de Wallhaven son parte del estado: sin esta copia,
		-- marcar un favorito (que pasa por copyState) los borraba, y sin
		-- copiarlos en profundidad, mutar la copia corrompía el original.
		wallhaven_filters = copyFilters(state.wallhaven_filters),
		wallhaven_max = state.wallhaven_max,
		view = {
			mode = state.view.mode,
			columns = state.view.columns,
			spacing = state.view.spacing,
			apply_on = state.view.apply_on ~= false,
			view_label = state.view.view_label ~= false,
			carousel = copyLayout(state.view.carousel),
			grid = copyLayout(state.view.grid),
		},
	}
end

-- ── limpieza de campos ─────────────────────────────────────────────────

-- Disposición de una vista: sólo sobrevive lo que cumple el rango.
local function cleanLayout(value: any, with_progress: boolean): LayoutState
	local raw = asTable(value)
	-- `slots` (cuántos wallpapers se ven en el carrusel) sólo aplica al
	-- carrusel: en la grilla no hay tira. Se normaliza a un impar entre 3 y 9
	-- porque el wallpaper enfocado va en el centro y los demás se reparten a
	-- partes iguales a cada lado.
	local slots = 5
	if with_progress then
		local valor = clampInt(asNumber(raw.slots), 3, 3, 9)
		-- Impar: con 4 no hay reparto equitativo.
		if valor % 2 == 0 then
			valor = valor + 1
		end
		slots = valor
	end
	return {
		layout = (raw.layout == "minimal") and "minimal" or "full",
		w = clampInt(asNumber(raw.w), 0, 0, 1200),
		h = clampInt(asNumber(raw.h), 0, 0, 900),
		progress = with_progress and raw.progress ~= false or false,
		slots = slots,
		panel_w = clampInt(asNumber(raw.panel_w), 0, 0, 1900),
		-- El arco del carrusel: los defaults son los de `lib/panel_size`
		-- (falloff 15, min_scale 50, lift 0); se repiten porque el store no
		-- depende de la geometría.
		falloff = clampInt(asNumber(raw.falloff), 15, 0, 100),
		min_scale = clampInt(asNumber(raw.min_scale), 50, 20, 100),
		lift = clampInt(asNumber(raw.lift), 0, 0, 100),
	}
end

-- Sólo sobreviven las claves que FIELDS declara y cuyo tipo/rango valida el
-- engine; cualquier otra cosa es basura de una versión anterior.
local function cleanOpts(value: any): engine.Opts
	local opts: engine.Opts = {}
	local source = asTable(value)
	for _, field in ipairs(engine.FIELDS) do
		local raw = source[field.key]
		if raw ~= nil and engine.is_valid(field.key, raw) then
			opts[field.key] = raw
		end
	end
	return opts
end

local function cleanIds(value: any): { string }
	local list = asTable(value) :: { any }
	local ids: { string } = {}
	for _, raw in ipairs(list) do
		if type(raw) == "string" then
			ids[#ids + 1] = raw
		end
	end
	return ids
end

-- Propiedades por wallpaper: nombre -> valor (string, número o bool).
local function cleanProperties(value: any): { [string]: { [string]: any } }
	local properties: { [string]: { [string]: any } } = {}
	for id, props in pairs(asTable(value)) do
		if type(id) == "string" and type(props) == "table" then
			local clean: { [string]: any } = {}
			for name, raw_value in pairs(props) do
				if type(name) == "string"
					and (type(raw_value) == "string" or type(raw_value) == "number" or type(raw_value) == "boolean")
				then
					clean[name] = raw_value
				end
			end
			properties[id] = clean
		end
	end
	return properties
end

local function cleanOverrides(value: any): { [string]: engine.Opts }
	local overrides: { [string]: engine.Opts } = {}
	for id, entry in pairs(asTable(value)) do
		if type(id) == "string" and type(entry) == "table" then
			overrides[id] = cleanOpts(entry)
		end
	end
	return overrides
end

-- Blocklist: el pico medido se conserva para mostrar en el panel por qué se
-- rechazó; el motivo sólo puede ser `manual` o `gpu`.
local function cleanBlocklist(value: any): { [string]: BlockEntry }
	local blocklist: { [string]: BlockEntry } = {}
	for id, entry in pairs(asTable(value)) do
		if type(id) == "string" and type(entry) == "table" then
			local row = asTable(entry)
			blocklist[id] = {
				busy_pct = asNumber(row.busy_pct),
				freq_mhz = asNumber(row.freq_mhz),
				at = asNumber(row.at),
				reason = (row.reason == "manual") and "manual" or "gpu",
			}
		end
	end
	return blocklist
end

-- ── defaults y migración ───────────────────────────────────────────────

function M.defaults(): State
	return {
		version = VERSION,
		defaults = {},
		overrides = {},
		properties = {},
		blocklist = {},
		cycle = {
			active = false,
			minutes = DEFAULT_MINUTES,
			order = "sequential",
			ids = {},
		},
		last = {},
		source = "engine",
		sync_colors = true,
		show_compat_warning = true,
		debug = nil,
		local_sort = "name",
		color = nil,
		view = {
			mode = "carousel",
			columns = DEFAULT_COLUMNS,
			spacing = DEFAULT_SPACING,
			apply_on = true,
			view_label = true,
			carousel = {
				layout = "full",
				w = 0,
				h = 0,
				progress = true,
				slots = 5,
				panel_w = 0,
				falloff = 15,
				min_scale = 50,
				lift = 0,
			},
			-- La grilla declara `slots`/`panel_w` como `cleanLayout`: sin ellos,
			-- el `State` de una instalación nueva no cumple su propio tipo y el
			-- primer consumidor que compare `panel_w < 800` explota.
			grid = {
				layout = "full",
				w = 0,
				h = 0,
				progress = false,
				slots = 5,
				panel_w = 0,
				falloff = 15,
				min_scale = 50,
				lift = 0,
			},
		},
		favorites = {},
	}
end

-- Contrato con el disco: lo que no valida se reemplaza por el default, nunca se
-- propaga. Un state.json de otra versión entra por acá y sale en v1.
function M.migrate(raw: any): State
	local out = M.defaults()
	local source = asTable(raw)

	out.defaults = cleanOpts(source.defaults)
	out.overrides = cleanOverrides(source.overrides)
	out.properties = cleanProperties(source.properties)
	out.blocklist = cleanBlocklist(source.blocklist)

	local cycle = asTable(source.cycle)
	out.cycle = {
		active = cycle.active == true,
		minutes = clampInt(asNumber(cycle.minutes), DEFAULT_MINUTES, 1, MAX_MINUTES),
		order = (cycle.order == "random") and "random" or "sequential",
		ids = cleanIds(cycle.ids),
	}

	local last = asTable(source.last)
	out.last = { id = asString(last.id), output = asString(last.output) }

	-- Fuente del catálogo: cualquier valor desconocido cae al motor.
	local source_name = asString(source.source)
	if source_name ~= "images" and source_name ~= "videos" and source_name ~= "wallhaven" then
		source_name = "engine"
	end
	out.source = source_name

	-- Filtros de Wallhaven: string tal cual o número FINITO. Un NaN/infinito no
	-- existe en JSON, así que sobrevive a `migrate` y muere al releer el archivo:
	-- el estado cambia solo entre arranques. Se descarta con el mismo `asNumber`
	-- que usa el resto de la migración. Si no queda nada útil, nil.
	local raw_filters = asTable(source.wallhaven_filters)
	local wallhaven_filters = nil
	if next(raw_filters) ~= nil then
		wallhaven_filters = {}
		for key, raw_value in pairs(raw_filters) do
			if type(key) == "string" then
				local value: any = asString(raw_value) or asNumber(raw_value)
				if value ~= nil then
					wallhaven_filters[key] = value
				end
			end
		end
	end
	out.wallhaven_filters = wallhaven_filters

	-- Se deja nil si nunca se tocó: el service lo siembra con el ajuste del
	-- manifiesto, y a partir de ahí el toggle del panel manda.
	if type(source.debug) == "boolean" then
		out.debug = source.debug
	end

	-- El tema que sigue la paleta del wallpaper está encendido salvo que el
	-- usuario lo haya apagado explícitamente.
	out.sync_colors = if type(source.sync_colors) == "boolean" then source.sync_colors else true
	-- El aviso de compatibilidad está encendido salvo que el usuario lo apague.
	out.show_compat_warning = source.show_compat_warning ~= false

	local favorites: { [string]: boolean } = {}
	for id, flag in pairs(asTable(source.favorites)) do
		if type(id) == "string" and flag == true then
			favorites[id] = true
		end
	end
	out.favorites = favorites

	-- Orden del catálogo local y último color sólido aplicado.
	local sort = asString(source.local_sort)
	if sort == "date" or sort == "random" then
		out.local_sort = sort
	else
		out.local_sort = "name"
	end
	out.color = asString(source.color)

	-- Tope de resultados de Wallhaven por consulta.
	local wh_max = asNumber(source.wallhaven_max)
	if wh_max ~= nil then
		out.wallhaven_max = math.max(MIN_WALLHAVEN_MAX, math.min(MAX_WALLHAVEN_MAX, math.floor(wh_max)))
	end

	local view = asTable(source.view)
	out.view = {
		spacing = clampInt(asNumber(view.spacing), DEFAULT_SPACING, 0, 100),
		mode = (view.mode == "grid") and "grid" or "carousel",
		columns = cleanColumns(view.columns),
		apply_on = view.apply_on ~= false,
		view_label = view.view_label ~= false,
		carousel = cleanLayout(view.carousel, true),
		grid = cleanLayout(view.grid, false),
	}

	return out
end

-- ── disco ──────────────────────────────────────────────────────────────

-- ¿Ya hay un state.json? Distingue un arranque limpio (mandan los ajustes del
-- manifiesto) de una instalación en uso (manda el store).
function M.has_state(dataDir: string): boolean
	local raw = noctalia.readFile(dataDir .. "/" .. STATE_FILE)
	return type(raw) == "string" and raw ~= ""
end

-- Lee y migra. Cualquier falla de disco o de JSON cae a defaults con un log.
function M.load(dataDir: string): State
	local path = dataDir .. "/" .. STATE_FILE
	local raw, readErr = noctalia.readFile(path)
	if not raw then
		noctalia.log("[store] sin estado en " .. path .. " (" .. tostring(readErr) .. "): arranco con defaults")
		return M.defaults()
	end

	local decoded, decodeErr = noctalia.json.decode(raw)
	if type(decoded) ~= "table" then
		noctalia.log("[store] " .. path .. " ilegible (" .. tostring(decodeErr) .. "): arranco con defaults")
		return M.defaults()
	end

	return M.migrate(decoded)
end

-- Escribe el estado completo; devuelve (ok, error) en vez de lanzar.
function M.save(dataDir: string, state: State): (boolean, string?)
	local encoded, encodeErr = noctalia.json.encode(state, true)
	if not encoded then
		noctalia.log("[store] no se pudo serializar el estado: " .. tostring(encodeErr))
		return false, encodeErr
	end

	local path = dataDir .. "/" .. STATE_FILE
	local ok, writeErr = noctalia.writeFile(path, encoded)
	if not ok then
		noctalia.log("[store] no se pudo escribir " .. path .. ": " .. tostring(writeErr))
		return false, writeErr
	end

	return true, nil
end

-- Identidad del dueño del archivo; sirve para el log y contra mezclas de estado.
function M.key(): string
	return keys.id
end

-- Expuesto para que el service valide lo que llega del panel antes de guardar.
M.clean_opts = cleanOpts

-- ── mutaciones (devuelven copia) ───────────────────────────────────────

-- Reemplazo total: el panel es dueño del formulario, así que borrar un campo
-- allá tiene que borrarlo acá. Con un merge, "quitar" un setting no se guardaba.
function M.replace_override(state: State, id: string, opts: engine.Opts?): State
	local nextState = copyState(state)
	nextState.overrides[id] = cleanOpts(opts)
	return nextState
end

function M.replace_defaults(state: State, opts: engine.Opts?): State
	local nextState = copyState(state)
	nextState.defaults = cleanOpts(opts)
	return nextState
end

-- Borra de cada override sólo las claves indicadas (las que cambiaron en los
-- defaults), dejando intacto lo que el usuario tuneó por wallpaper.
function M.drop_override_keys(state: State, keys: { string }): State
	local nextState = copyState(state)
	for _, id in pairs(nextState.overrides) do
		for _, key in ipairs(keys) do
			id[key] = nil
		end
	end
	return nextState
end

-- `profile` es el resultado de gpuprobe.profile(); se guarda el pico medido para
-- mostrarlo en el panel y entender por qué se rechazó.
function M.block(state: State, id: string, profile: any, reason: string?): State
	local measured = asTable(profile)
	local nextState = copyState(state)
	nextState.blocklist[id] = {
		busy_pct = asNumber(measured.busy_pct),
		freq_mhz = asNumber(measured.freq_mhz),
		at = math.floor(noctalia.nowMs() / 1000),
		reason = (reason == "manual") and "manual" or "gpu",
	}
	return nextState
end

function M.unblock(state: State, id: string): State
	local nextState = copyState(state)
	nextState.blocklist[id] = nil
	return nextState
end

-- Favorito por id de item: se guarda en el estado para que no se pierda cuando
-- el catálogo se reescanea (los ids del workshop y las rutas son estables).
function M.toggle_favorite(state: State, id: string): State
	local nextState = copyState(state)
	local favorites = {}
	for key, value in pairs(nextState.favorites or {}) do
		favorites[key] = value
	end
	if favorites[id] then
		favorites[id] = nil
	else
		favorites[id] = true
	end
	nextState.favorites = favorites
	return nextState
end

function M.is_blocked(state: State, id: string): boolean
	return state.blocklist[id] ~= nil
end

return M
