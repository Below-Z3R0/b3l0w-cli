--!nocheck
-- Spec de borde del store. El runner inlina keys, engine y store; acá se
-- ejercen entradas hostiles a migrate(), la completitud de defaults(), los
-- rangos de engine.Opts y el aislamiento de las mutaciones (nada toca disco).
--
-- Convención: `check`/`eq` acumulan fallas y el spec las reporta todas juntas
-- al final (una falla no esconde las siguientes). Error final = rojo real.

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

local function deep(a: any, b: any): boolean
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b
	end
	for key, value in pairs(a) do
		if not deep(value, b[key]) then
			return false
		end
	end
	for key in pairs(b) do
		if a[key] == nil then
			return false
		end
	end
	return true
end

local function same(actual: any, expected: any, label: string)
	check(deep(actual, expected), label .. " (estructura distinta)")
end

-- ── stub del host ──────────────────────────────────────────────────────

local files: { [string]: string } = {}

noctalia = {
	log = function() end,
	nowMs = function()
		return 1700000000000
	end,
	readFile = function(path)
		return files[path]
	end,
	writeFile = function(path, text)
		files[path] = text
		return true, nil
	end,
	json = {
		encode = function()
			return "{}"
		end,
		decode = function()
			return {}
		end,
	},
}

local base = store.defaults()

-- ── migrate: entrada que no es tabla ───────────────────────────────────

-- Las entradas que no son tabla convergen al mismo estado que `{}`. Ojo: NO es
-- idéntico a `defaults()`: el loader normaliza el carrusel a 3 slots cuando el
-- archivo no los trae (contrato con el plugin viejo, ver store_spec base).
local vacio = store.migrate({})
same(store.migrate(nil), vacio, "migrate(nil) = migrate({})")
same(store.migrate("basura"), vacio, "migrate(string) = migrate({})")
same(store.migrate(42), vacio, "migrate(número) = migrate({})")
same(store.migrate(true), vacio, "migrate(boleano) = migrate({})")
same(store.migrate({ version = 99 }), vacio, "migrate(version futura sin datos) = migrate({})")
eq(vacio.version, 1, "migrate vacío: versión 1")
eq(vacio.view.carousel.slots, 3, "migrate vacío: el carrusel cae a 3 slots")
eq(base.view.carousel.slots, 5, "defaults(): el carrusel declara 5 slots")

local futuro = store.migrate({ version = 99, cycle = { minutes = 30 }, view = { mode = "grid" } })
eq(futuro.version, 1, "version futura: se reescribe a 1")
eq(futuro.cycle.minutes, 30, "version futura: conserva lo legible")
eq(futuro.view.mode, "grid", "version futura: conserva la vista")

-- ── campos extra ───────────────────────────────────────────────────────

local extra = store.migrate({
	version = 1,
	bogus = 1,
	otra = "x",
	cycle = { minutes = 30, bogus = true },
	view = { columns = 5, bogus = 2, carousel = { slots = 5, bogus = 3 }, grid = { bogus = 4 } },
	last = { id = "w", bogus = 5 },
})
eq(extra.bogus, nil, "campos extra: raíz descarta lo desconocido")
eq(extra.otra, nil, "campos extra: raíz descarta la segunda clave desconocida")
eq(extra.cycle.bogus, nil, "campos extra: cycle descarta lo desconocido")
eq(extra.view.bogus, nil, "campos extra: view descarta lo desconocido")
eq(extra.view.carousel.bogus, nil, "campos extra: view.carousel descarta lo desconocido")
eq(extra.view.grid.bogus, nil, "campos extra: view.grid descarta lo desconocido")
eq(extra.last.bogus, nil, "campos extra: last descarta lo desconocido")
eq(extra.view.columns, 5, "campos extra: lo válido sobrevive")
eq(extra.cycle.minutes, 30, "campos extra: los minutos sobreviven")

-- ── blocklist: tipos raros ─────────────────────────────────────────────

local bl = store.migrate({
	blocklist = {
		["w1"] = "no",
		["w2"] = 7,
		["w3"] = true,
		[8] = { busy_pct = 90 },
		["w4"] = {},
		["w5"] = { busy_pct = 0 / 0, freq_mhz = 1 / 0, at = -1 / 0, reason = 5 },
		["w6"] = { reason = "manual" },
		["w7"] = { reason = "gpu" },
		["w8"] = { busy_pct = "97" },
	},
})
eq(bl.blocklist.w1, nil, "blocklist: entrada string se descarta")
eq(bl.blocklist.w2, nil, "blocklist: entrada número se descarta")
eq(bl.blocklist.w3, nil, "blocklist: entrada booleano se descarta")
eq(bl.blocklist[8], nil, "blocklist: clave numérica se descarta")
eq(bl.blocklist.w4.reason, "gpu", "blocklist vacía: motivo gpu por defecto")
eq(bl.blocklist.w4.busy_pct, nil, "blocklist vacía: no inventa medidas")
eq(bl.blocklist.w5.busy_pct, nil, "blocklist: NaN no sobrevive")
eq(bl.blocklist.w5.freq_mhz, nil, "blocklist: infinito no sobrevive")
eq(bl.blocklist.w5.at, nil, "blocklist: -infinito no sobrevive")
eq(bl.blocklist.w5.reason, "gpu", "blocklist: motivo no-string cae a gpu")
eq(bl.blocklist.w6.reason, "manual", "blocklist: manual se conserva")
eq(bl.blocklist.w7.reason, "gpu", "blocklist: gpu se conserva")
eq(bl.blocklist.w8.busy_pct, nil, "blocklist: pico string no sobrevive")

-- ── favorites: tipos raros ─────────────────────────────────────────────

local fav = store.migrate({
	favorites = { a = true, b = false, c = 1, d = "true", e = 0, [9] = true },
})
eq(fav.favorites.a, true, "favoritos: true con clave string sobrevive")
eq(fav.favorites.b, nil, "favoritos: false se descarta")
eq(fav.favorites.c, nil, "favoritos: 1 no es true")
eq(fav.favorites.d, nil, "favoritos: \"true\" no es true")
eq(fav.favorites.e, nil, "favoritos: 0 se descarta")
eq(fav.favorites[9], nil, "favoritos: clave numérica se descarta")
eq(next(store.migrate({ favorites = "no" }).favorites), nil, "favoritos: valor no-tabla queda vacío")

-- ── cycle ──────────────────────────────────────────────────────────────

eq(store.migrate({ cycle = { active = "true" } }).cycle.active, false, "ciclo: active sólo booleano true")
eq(store.migrate({ cycle = { active = 1 } }).cycle.active, false, "ciclo: active 1 no enciende")
eq(store.migrate({ cycle = { minutes = "30" } }).cycle.minutes, 15, "ciclo: minutos string cae al default")
eq(store.migrate({ cycle = { minutes = 0 / 0 } }).cycle.minutes, 15, "ciclo: minutos NaN cae al default")
eq(store.migrate({ cycle = { minutes = -5 } }).cycle.minutes, 1, "ciclo: minutos negativos al mínimo")
eq(store.migrate({ cycle = { minutes = 1 / 0 } }).cycle.minutes, 15, "ciclo: infinito cae al default")
same(store.migrate({ cycle = { ids = { "a", 5, true, "b" } } }).cycle.ids, { "a", "b" }, "ciclo: ids no-string descartados")
same(store.migrate({ cycle = { ids = { 5, true } } }).cycle.ids, {}, "ciclo: ids sin strings queda vacío")
same(store.migrate({ cycle = { ids = "abc" } }).cycle.ids, {}, "ciclo: ids string no es lista")
eq(store.migrate({ cycle = "x" }).cycle.minutes, 15, "ciclo: valor no-tabla cae al default")

-- ── wallhaven_filters: basura ──────────────────────────────────────────

local wf = store.migrate({
	wallhaven_filters = { query = "cats", page = 2, purity = true, sorting = {}, [3] = "x", categories = "100" },
})
eq(wf.wallhaven_filters.query, "cats", "filtros: query string sobrevive")
eq(wf.wallhaven_filters.page, 2, "filtros: page número sobrevive")
eq(wf.wallhaven_filters.categories, "100", "filtros: categories string sobrevive")
eq(wf.wallhaven_filters.purity, nil, "filtros: valor booleano no viaja")
eq(wf.wallhaven_filters.sorting, nil, "filtros: valor tabla no viaja")
eq(wf.wallhaven_filters[3], nil, "filtros: clave numérica no viaja")
eq(next(store.migrate({ wallhaven_filters = { purity = true } }).wallhaven_filters or {}), nil, "filtros: sin claves usables no queda nada")
eq(store.migrate({ wallhaven_filters = {} }).wallhaven_filters, nil, "filtros: tabla vacía queda nil")

-- FALLA ABIERTA (edge-store-1): todo número que entra al estado pasa por
-- `asNumber` (finito) salvo los filtros, que sólo miran `type(...) == "number"`.
-- Un NaN/infinito sobrevive a migrate(), no puede sobrevivir al JSON (JSON no
-- tiene NaN) y `save()` escribe un state que no vuelve a leerse igual.
local nan_filter = store.migrate({ wallhaven_filters = { max = 0 / 0 } })
check(
	nan_filter.wallhaven_filters == nil or nan_filter.wallhaven_filters.max == nil,
	"filtros: NaN no puede sobrevivir a migrate (store.luau:415"
		.. "; usar asNumber como el resto del archivo)"
)
local inf_filter = store.migrate({ wallhaven_filters = { page = 1 / 0 } })
check(
	inf_filter.wallhaven_filters == nil or inf_filter.wallhaven_filters.page == nil,
	"filtros: infinito no puede sobrevivir a migrate (store.luau:415"
		.. "; usar asNumber como el resto del archivo)"
)

-- ── view parcial ───────────────────────────────────────────────────────

local vp = store.migrate({ view = { mode = "grid" } })
eq(vp.view.mode, "grid", "vista parcial: el modo elegido manda")
eq(vp.view.columns, 0, "vista parcial: columnas automáticas por default")
eq(vp.view.spacing, 15, "vista parcial: separación por default")
eq(vp.view.apply_on, true, "vista parcial: selector de salida visible")
eq(vp.view.view_label, true, "vista parcial: etiqueta de vista visible")
eq(vp.view.carousel.layout, "full", "vista parcial: carrusel completo")
eq(vp.view.carousel.slots, 3, "vista parcial: carrusel declara slots")
eq(vp.view.carousel.progress, true, "vista parcial: carrusel con progreso")
eq(vp.view.carousel.panel_w, 0, "vista parcial: carrusel con panel automático")
eq(vp.view.grid.slots, 5, "vista parcial: grilla declara slots")
eq(vp.view.grid.panel_w, 0, "vista parcial: grilla con panel automático")
eq(vp.view.grid.progress, false, "vista parcial: grilla sin progreso")
eq(store.migrate({ view = { grid = { progress = true } } }).view.grid.progress, false, "grilla: progress forzado a false")
eq(
	store.migrate({ view = { carousel = { progress = false } } }).view.carousel.progress,
	false,
	"carrusel: progress false se respeta"
)
eq(store.migrate({ view = { columns = 0 / 0 } }).view.columns, 0, "vista: columnas NaN al default automático")
eq(store.migrate({ view = { spacing = 1 / 0 } }).view.spacing, 15, "vista: spacing infinito al default")
eq(store.migrate({ view = { carousel = "x" } }).view.carousel.slots, 3, "vista: carrusel no-tabla cae a defaults")
eq(store.migrate({ view = { mode = "GRID" } }).view.mode, "carousel", "vista: modo con mayúsculas no es grid")

-- ── defaults(): completitud ────────────────────────────────────────────

local d = store.defaults()
local raiz = {
	{ "version", "number" },
	{ "defaults", "table" },
	{ "overrides", "table" },
	{ "properties", "table" },
	{ "blocklist", "table" },
	{ "cycle", "table" },
	{ "last", "table" },
	{ "source", "string" },
	{ "sync_colors", "boolean" },
	{ "show_compat_warning", "boolean" },
	{ "local_sort", "string" },
	{ "view", "table" },
	{ "favorites", "table" },
}
for _, campo in ipairs(raiz) do
	eq(type(d[campo[1]]), campo[2], "defaults: " .. campo[1] .. " presente y del tipo declarado")
end
eq(d.debug, nil, "defaults: debug sin tocar")
eq(d.color, nil, "defaults: color sin tocar")
eq(d.wallhaven_filters, nil, "defaults: filtros sin tocar (nil, no {})")
eq(d.wallhaven_max, nil, "defaults: tope de Wallhaven sin tocar")

local sub = {
	{ "cycle", "active", "boolean" },
	{ "cycle", "minutes", "number" },
	{ "cycle", "order", "string" },
	{ "cycle", "ids", "table" },
	{ "view", "mode", "string" },
	{ "view", "columns", "number" },
	{ "view", "spacing", "number" },
	{ "view", "apply_on", "boolean" },
	{ "view", "view_label", "boolean" },
	{ "view", "carousel", "table" },
	{ "view", "grid", "table" },
}
for _, campo in ipairs(sub) do
	eq(type(d[campo[1]][campo[2]]), campo[3], "defaults: " .. campo[1] .. "." .. campo[2] .. " presente")
end

local layout = {
	{ "layout", "string" },
	{ "w", "number" },
	{ "h", "number" },
	{ "progress", "boolean" },
	{ "slots", "number" },
	{ "panel_w", "number" },
}
for _, vista in ipairs({ "carousel", "grid" }) do
	for _, campo in ipairs(layout) do
		eq(type(d.view[vista][campo[1]]), campo[2], "defaults: view." .. vista .. "." .. campo[1])
	end
end
eq(next(d.last), nil, "defaults: last vacío")
eq(next(d.defaults), nil, "defaults: defaults de engine vacío")
eq(next(d.overrides), nil, "defaults: overrides vacío")
eq(next(d.properties), nil, "defaults: properties vacío")
eq(next(d.blocklist), nil, "defaults: blocklist vacía")
eq(#d.cycle.ids, 0, "defaults: ids vacío")

-- ── aislamiento de las mutaciones ──────────────────────────────────────
-- El service publica el estado en el host; si una mutación comparte tablas
-- anidadas, tocar el resultado corrompe lo ya publicado.

local function estado(): any
	return store.migrate({
		defaults = { fps = 30 },
		overrides = { w1 = { fps = 60, scaling = "fill" } },
		properties = { w1 = { quality = 2 } },
		blocklist = { w2 = { busy_pct = 97 } },
		cycle = { ids = { "a", "b" } },
		favorites = { w3 = true },
		wallhaven_filters = { query = "cats" },
		wallhaven_max = 48,
		view = { carousel = { slots = 5 }, grid = { panel_w = 1000 } },
	})
end

local orig = estado()

local tf = store.toggle_favorite(orig, "w9")
check(tf ~= orig, "toggle_favorite: devuelve otra tabla")
eq(tf.favorites.w9, true, "toggle_favorite: marca el nuevo")
eq(tf.favorites.w3, true, "toggle_favorite: conserva el anterior")
tf.view.carousel.slots = 3
tf.view.grid.panel_w = 800
tf.wallhaven_filters.query = "dogs"
tf.cycle.ids[1] = "z"
tf.properties.w1.quality = 9
tf.overrides.w1.fps = 5
tf.blocklist.w2.busy_pct = 1
tf.last.id = "x"
tf.favorites.w3 = nil
eq(orig.view.carousel.slots, 5, "toggle_favorite: view.carousel aislado")
eq(orig.view.grid.panel_w, 1000, "toggle_favorite: view.grid aislado")
eq(orig.wallhaven_filters.query, "cats", "toggle_favorite: filtros aislados")
eq(orig.cycle.ids[1], "a", "toggle_favorite: cycle.ids aislado")
eq(orig.properties.w1.quality, 2, "toggle_favorite: properties aisladas")
eq(orig.overrides.w1.fps, 60, "toggle_favorite: overrides aislados")
eq(orig.blocklist.w2.busy_pct, 97, "toggle_favorite: blocklist aislada")
eq(orig.last.id, nil, "toggle_favorite: last aislado")
eq(orig.favorites.w3, true, "toggle_favorite: favorites del original intactos")
eq(orig.favorites.w9, nil, "toggle_favorite: el favorito nuevo no aparece en el original")

local blk = store.block(orig, "w9", { busy_pct = 99.5, freq_mhz = 2100 }, "manual")
eq(blk.blocklist.w9.reason, "manual", "block: motivo manual")
eq(blk.blocklist.w9.at, 1700000000, "block: marca de tiempo en segundos")
eq(blk.blocklist.w9.busy_pct, 99.5, "block: pico medido")
blk.view.carousel.slots = 4
blk.blocklist.w2.busy_pct = 1
eq(orig.view.carousel.slots, 5, "block: view aislada")
eq(orig.blocklist.w2.busy_pct, 97, "block: blocklist aislada")
eq(orig.blocklist.w9, nil, "block: no agrega al original")
eq(store.block(orig, "w8", { busy_pct = 0 / 0 }, "gpu").blocklist.w8.busy_pct, nil, "block: NaN no se guarda")
eq(store.block(orig, "w7", {}, "manual").blocklist.w7.reason, "manual", "block: manual explícito")
eq(store.block(orig, "w6", nil, "otra").blocklist.w6.reason, "gpu", "block: motivo desconocido cae a gpu")

local ro = store.replace_override(orig, "w1", { fps = 30, bogus = 1 })
same(ro.overrides.w1, { fps = 30 }, "replace_override: valida contra engine")
ro.overrides.w1.fps = 9
ro.view.grid.panel_w = 800
ro.wallhaven_filters.query = "x"
eq(orig.overrides.w1.fps, 60, "replace_override: override original intacto")
eq(orig.view.grid.panel_w, 1000, "replace_override: view aislada")
eq(orig.wallhaven_filters.query, "cats", "replace_override: filtros aislados")
same(store.replace_override(orig, "w1", nil).overrides.w1, {}, "replace_override(nil): deja {}")

local rd = store.replace_defaults(orig, { volume = 50 })
same(rd.defaults, { volume = 50 }, "replace_defaults: valida contra engine")
rd.defaults.volume = 10
eq(orig.defaults.volume, nil, "replace_defaults: defaults del original intactos")
same(store.replace_defaults(orig, nil).defaults, {}, "replace_defaults(nil): defaults vacíos")

local drop = store.drop_override_keys(orig, { "fps" })
same(drop.overrides.w1, { scaling = "fill" }, "drop_override_keys: borra sólo la clave pedida")
drop.overrides.w1.scaling = nil
eq(orig.overrides.w1.scaling, "fill", "drop_override_keys: override del original intacto")
same(
	store.drop_override_keys(orig, { "nope", "fps", "fps" }).overrides.w1,
	{ scaling = "fill" },
	"drop_override_keys: claves repetidas o desconocidas no rompen"
)

local un = store.unblock(orig, "w2")
eq(un.blocklist.w2, nil, "unblock: sale de la copia")
eq(orig.blocklist.w2.busy_pct, 97, "unblock: el original sigue bloqueado")
eq(store.is_blocked(orig, "w2"), true, "is_blocked: w2 bloqueado")
eq(store.is_blocked(orig, "w9"), false, "is_blocked: w9 libre")
eq(store.is_blocked(orig, 5), false, "is_blocked: id no-string no rompe")

-- ── F-review-1: `last` puede no ser tabla ───────────────────────────────
-- `act_color` dejaba `S.state.last = nil` y `copyState` indexaba
-- `state.last.id` sin guarda: reventaba TODA mutación del store (favoritos,
-- opciones, bloqueo) después de aplicar un color sólido.
local sin_last = estado()
sin_last.last = nil
eq(store.toggle_favorite(sin_last, "w9").favorites.w9, true, "last nil: toggle_favorite no crashea")
eq(store.replace_override(sin_last, "w1", { fps = 30 }).overrides.w1.fps, 30, "last nil: replace_override no crashea")
eq(store.replace_defaults(sin_last, { volume = 50 }).defaults.volume, 50, "last nil: replace_defaults no crashea")
eq(store.block(sin_last, "w9", { busy_pct = 99 }, "manual").blocklist.w9.busy_pct, 99, "last nil: block no crashea")
eq(store.unblock(sin_last, "w2").blocklist.w2, nil, "last nil: unblock no crashea")
eq(type(store.toggle_favorite(sin_last, "w9").last), "table", "last nil: la copia deja last en tabla")
-- La forma canónica de "no hay wallpaper en pantalla": siempre una tabla.
local vacio = store.empty_last()
eq(type(vacio), "table", "empty_last devuelve tabla")
eq(vacio.id, nil, "empty_last sin id")
eq(vacio.output, nil, "empty_last sin salida")
eq(type(store.toggle_favorite(sin_last, "w9").last.id), "nil", "last nil: la copia deja last sin id")

-- ── rangos de engine.Opts ──────────────────────────────────────────────

local function opts(entry: any): any
	return store.migrate({ defaults = entry }).defaults
end

eq(opts({ fps = 240 }).fps, 240, "engine: fps en el tope se acepta")
eq(opts({ fps = 241 }).fps, nil, "engine: fps sobre el tope se descarta")
eq(opts({ fps = 0 }).fps, nil, "engine: fps bajo el mínimo se descarta")
eq(opts({ fps = 30.5 }).fps, nil, "engine: fps no entero se descarta")
eq(opts({ fps = 0 / 0 }).fps, nil, "engine: fps NaN se descarta")
eq(opts({ volume = 50.5 }).volume, 50.5, "engine: volume admite decimales")
eq(opts({ volume = 101 }).volume, nil, "engine: volume sobre el tope se descarta")
eq(opts({ volume = -1 }).volume, nil, "engine: volume negativo se descarta")
eq(opts({ scaling = "fill" }).scaling, "fill", "engine: enum válido se conserva")
eq(opts({ scaling = "bogus" }).scaling, nil, "engine: enum desconocido se descarta")
eq(opts({ scaling = "default" }).scaling, "default", "engine: default es válido")
eq(opts({ layer = "below" }).layer, "below", "engine: alias heredado se guarda tal cual")
eq(opts({ silent = false }).silent, false, "engine: bool false se conserva")
eq(opts({ silent = "yes" }).silent, nil, "engine: bool no-booleano se descarta")
eq(opts({ disable_mouse = true }).disable_mouse, true, "engine: bool true se conserva")
eq(opts({ nope = 1 }).nope, nil, "engine: clave fuera de FIELDS se descarta")
eq(opts({}).fps, nil, "engine: tabla vacía queda vacía")

local ov = store.migrate({ overrides = { w1 = { fps = 500, silent = true }, w2 = "x", w3 = { bogus = 1 } } })
same(ov.overrides.w1, { silent = true }, "overrides: se descarta por campo, no por entrada")
eq(ov.overrides.w2, nil, "overrides: entrada no-tabla se descarta")
eq(next(ov.overrides.w3), nil, "overrides: entrada basura queda vacía pero presente")

same(store.migrate(orig), orig, "migrate: idempotente sobre un estado completo")
eq(store.key(), "b3l0w/wallpaper", "key: identidad del plugin")

if #fallas > 0 then
	for _, falla in ipairs(fallas) do
		print("   FALLA " .. falla)
	end
	error(tostring(#fallas) .. " de " .. tostring(checks) .. " checks fallaron", 0)
end
print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  OK")
