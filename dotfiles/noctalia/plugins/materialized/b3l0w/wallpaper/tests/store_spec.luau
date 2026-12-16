--!nocheck
-- Spec puro del store. El runner inlina keys, engine y store; acá sólo se
-- ejerce la API pública con estados armados a mano (nada de disco real).

local checks = 0

local function ok(condition: boolean, label: string)
	checks += 1
	if not condition then
		error(label, 2)
	end
end

local function eq(actual: any, expected: any, label: string)
	checks += 1
	if actual ~= expected then
		error(label .. ": esperaba " .. tostring(expected) .. ", obtuve " .. tostring(actual), 2)
	end
end

-- Igualdad estructural: cuenta como un solo check y muestra la rama que difiere.
local function same(actual: any, expected: any, label: string)
	checks += 1
	local function walk(a: any, b: any, path: string): (boolean, string)
		if type(a) ~= type(b) then
			return false, path .. ": tipo " .. type(a) .. " vs " .. type(b)
		end
		if type(a) ~= "table" then
			if a ~= b then
				return false, path .. ": " .. tostring(a) .. " vs " .. tostring(b)
			end
			return true, ""
		end
		for key, value in pairs(a) do
			local ok_child, why = walk(value, b[key], path .. "." .. tostring(key))
			if not ok_child then
				return false, why
			end
		end
		for key in pairs(b) do
			if a[key] == nil then
				return false, path .. "." .. tostring(key) .. ": falta en el resultado"
			end
		end
		return true, ""
	end
	local equal, why = walk(actual, expected, label)
	if not equal then
		error(why, 2)
	end
end

-- ── stub del host ──────────────────────────────────────────────────────
-- `files` es el "disco": clave -> contenido. json.encode/decode son fijos para
-- poder probar el plumbing sin traer un encoder completo.

local files: { [string]: string } = {}
local encoded_value: any = nil
local decoded_value: any = nil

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
		return true
	end,
	json = {
		encode = function(value)
			encoded_value = value
			return '{"ready":true}'
		end,
		decode = function()
			return decoded_value
		end,
	},
}

-- ── defaults ───────────────────────────────────────────────────────────

local d = store.defaults()
eq(d.version, 1, "defaults: versión 1")
eq(d.cycle.active, false, "defaults: ciclo apagado")
eq(d.cycle.minutes, 15, "defaults: 15 minutos")
eq(d.cycle.order, "sequential", "defaults: orden secuencial")
eq(#d.cycle.ids, 0, "defaults: ciclo sin ids")
eq(d.source, "engine", "defaults: fuente motor")
eq(d.sync_colors, true, "defaults: paleta sincronizada")
eq(d.local_sort, "name", "defaults: orden por nombre")
eq(d.debug, nil, "defaults: debug sin tocar")
eq(d.color, nil, "defaults: sin color sólido")
eq(d.last.id, nil, "defaults: sin último aplicado")
eq(d.view.mode, "carousel", "defaults: vista carrusel")
eq(d.view.columns, 0, "defaults: columnas automáticas (0)")
eq(d.view.spacing, 15, "defaults: separación 15")
eq(d.view.apply_on, true, "defaults: selector de salida visible")
eq(d.view.view_label, true, "defaults: etiqueta de vista visible")
eq(d.view.carousel.layout, "full", "defaults: carrusel completo")
eq(d.view.carousel.slots, 5, "defaults: 5 slots")
eq(d.view.carousel.progress, true, "defaults: progreso en carrusel")
eq(d.view.carousel.panel_w, 0, "defaults: ancho de panel automático")
eq(d.view.carousel.falloff, 15, "defaults: caída 15")
eq(d.view.carousel.min_scale, 50, "defaults: piso de encogimiento 50")
eq(d.view.carousel.lift, 0, "defaults: sin lift")
eq(d.view.grid.progress, false, "defaults: sin progreso en grilla")
eq(d.view.grid.slots, 5, "defaults: la grilla declara slots (F2-02)")
eq(d.view.grid.panel_w, 0, "defaults: la grilla declara panel_w (F2-02)")
eq(next(d.favorites), nil, "defaults: sin favoritos")
eq(next(d.overrides), nil, "defaults: sin overrides")
eq(next(d.defaults), nil, "defaults: sin defaults de engine")
eq(next(d.blocklist), nil, "defaults: blocklist vacía")
eq(next(d.properties), nil, "defaults: sin propiedades")

-- Cada llamada devuelve tablas nuevas: el service muta su copia.
d.favorites["w1"] = true
d.cycle.ids[1] = "x"
eq(store.defaults().favorites["w1"], nil, "defaults: favoritos no se comparten")
eq(#store.defaults().cycle.ids, 0, "defaults: ids no se comparten")

-- ── migrate: entrada vacía ─────────────────────────────────────────────

local vacio = store.migrate(nil)
same(vacio, store.migrate({}), "migrate: nil y {} dan lo mismo")
same(store.defaults().view.grid, vacio.view.grid, "defaults: la grilla coincide con el loader (F2-02)")
eq(vacio.view.mode, "carousel", "migrate vacío: carrusel")
eq(vacio.cycle.minutes, 15, "migrate vacío: 15 minutos")
eq(vacio.sync_colors, true, "migrate vacío: paleta sincronizada")
eq(vacio.show_compat_warning, true, "migrate vacío: aviso de compatibilidad encendido")
eq(vacio.debug, nil, "migrate vacío: debug nil")
eq(vacio.view.carousel.slots, 3, "migrate vacío: slots al mínimo cuando el archivo no los trae")
eq(vacio.view.grid.slots, 5, "migrate vacío: la grilla normaliza slots a 5")
eq(vacio.view.grid.panel_w, 0, "migrate vacío: grilla con panel automático")

-- ── migrate: basura descartada ─────────────────────────────────────────

local basura = {
	version = 99,
	defaults = { fps = 30, bogus = 1, volume = 999 },
	overrides = { w1 = { fps = 60, nope = true }, ["2"] = { silent = true } },
	properties = { w1 = { quality = 3, glow = true, nested = { a = 1 }, extra = "x" } },
	blocklist = { w1 = { busy_pct = 98, at = 1700000000 }, w2 = { reason = "manual" } },
	cycle = { active = true, minutes = 999999, order = "weird", ids = { "a", 5, "b" } },
	last = { id = "w1", output = 7 },
	source = "images",
	sync_colors = false,
	show_compat_warning = false,
	debug = true,
	local_sort = "date",
	color = "#123456",
	wallhaven_max = 5,
	wallhaven_filters = { query = "cats", max = 12, bad = true },
	view = {
		mode = "grid",
		columns = 99,
		spacing = -5,
		apply_on = false,
		view_label = false,
		carousel = {
			layout = "minimal",
			w = 9000,
			h = 800,
			slots = 4,
			progress = false,
			panel_w = 2000,
			falloff = 500,
			min_scale = 5,
			lift = -3,
		},
		grid = { layout = "weird", w = -3, panel_w = 850 },
	},
	favorites = { a = true, b = false, [3] = true },
}

local m = store.migrate(basura)
eq(m.version, 1, "migrate: la versión se reescribe a 1")
same(m.defaults, { fps = 30 }, "migrate: defaults de engine sólo con claves válidas")
same(m.overrides, { w1 = { fps = 60 }, ["2"] = { silent = true } }, "migrate: overrides limpios")
same(m.properties, { w1 = { quality = 3, glow = true, extra = "x" } }, "migrate: propiedades sin tablas anidadas")
eq(m.blocklist.w1.busy_pct, 98, "migrate: pico de GPU conservado")
eq(m.blocklist.w1.at, 1700000000, "migrate: marca de tiempo conservada")
eq(m.blocklist.w1.reason, "gpu", "migrate: motivo por defecto gpu")
eq(m.blocklist.w2.reason, "manual", "migrate: motivo manual conservado")
eq(m.cycle.active, true, "migrate: ciclo activo")
eq(m.cycle.minutes, 1440, "migrate: minutos recortados al tope")
eq(m.cycle.order, "sequential", "migrate: orden desconocido cae a secuencial")
same(m.cycle.ids, { "a", "b" }, "migrate: ids no-string descartados")
eq(m.last.id, "w1", "migrate: último id")
eq(m.last.output, nil, "migrate: salida no-string descartada")
eq(m.source, "images", "migrate: fuente local conservada")
eq(m.sync_colors, false, "migrate: paleta apagada por el usuario")
eq(m.show_compat_warning, false, "migrate: aviso de compatibilidad apagado por el usuario")
eq(store.migrate({ show_compat_warning = "no" }).show_compat_warning, true, "migrate: aviso no-booleano vuelve al default")
-- copyState conserva el toggle (las mutaciones no lo pierden).
local con_favorito = store.toggle_favorite(m, "w9")
eq(con_favorito.show_compat_warning, false, "copyState: el toggle sobrevive a una mutación")
eq(m.debug, true, "migrate: debug encendido")
eq(m.local_sort, "date", "migrate: orden por fecha")
eq(m.color, "#123456", "migrate: último color sólido")
eq(m.wallhaven_max, 24, "migrate: tope de Wallhaven recortado al mínimo")
same(m.wallhaven_filters, { query = "cats", max = 12 }, "migrate: filtros sólo string/number")
eq(m.view.mode, "grid", "migrate: vista grilla")
eq(m.view.columns, 8, "migrate: columnas recortadas al tope")
eq(m.view.spacing, 0, "migrate: separación negativa recortada a 0")
eq(m.view.apply_on, false, "migrate: selector de salida oculto")
eq(m.view.view_label, false, "migrate: etiqueta de vista oculta")
eq(m.view.carousel.layout, "minimal", "migrate: layout minimal")
eq(m.view.carousel.w, 1200, "migrate: ancho de tarjeta recortado")
eq(m.view.carousel.h, 800, "migrate: alto de tarjeta")
eq(m.view.carousel.slots, 5, "migrate: slots pares suben al impar siguiente")
eq(m.view.carousel.progress, false, "migrate: progreso apagado")
eq(m.view.carousel.panel_w, 1900, "migrate: ancho de panel recortado")
eq(m.view.carousel.falloff, 100, "migrate: caída recortada al tope")
eq(m.view.carousel.min_scale, 20, "migrate: piso de encogimiento al mínimo")
eq(m.view.carousel.lift, 0, "migrate: lift negativo recortado a 0")
eq(m.view.grid.layout, "full", "migrate: layout de grilla desconocido cae a full")
eq(m.view.grid.w, 0, "migrate: ancho negativo de grilla recortado a 0")
eq(m.view.grid.panel_w, 850, "migrate: grilla conserva su panel_w")
same(m.favorites, { a = true }, "migrate: sólo favoritos en true con clave string")

-- Rango de minutos y orden aleatorio.
eq(store.migrate({ cycle = { minutes = 0 } }).cycle.minutes, 1, "migrate: minutos mínimo 1")
eq(store.migrate({ cycle = { minutes = 5.9 } }).cycle.minutes, 5, "migrate: minutos enteros")
eq(store.migrate({ cycle = { order = "random" } }).cycle.order, "random", "migrate: orden aleatorio")
eq(store.migrate({ source = "videos" }).source, "videos", "migrate: fuente videos")
eq(store.migrate({ source = "otra" }).source, "engine", "migrate: fuente desconocida cae al motor")
eq(store.migrate({ wallhaven_max = 99999 }).wallhaven_max, 2400, "migrate: tope de Wallhaven al máximo")
eq(store.migrate({ wallhaven_filters = {} }).wallhaven_filters, nil, "migrate: filtros vacíos quedan nil")
eq(store.migrate({ local_sort = "zzz" }).local_sort, "name", "migrate: orden desconocido cae a nombre")
eq(store.migrate({ view = { spacing = 250 } }).view.spacing, 100, "migrate: separación al máximo")
eq(store.migrate({ view = { columns = 1 } }).view.columns, 2, "migrate: columnas mínimo 2")
eq(store.migrate({ view = { columns = 0 } }).view.columns, 0, "migrate: 0 columnas es automático")
eq(store.migrate({ view = { columns = -3 } }).view.columns, 0, "migrate: columnas negativas caen a automático")
eq(store.migrate({ view = { columns = 3 } }).view.columns, 3, "migrate: override manual se respeta")

-- La migración es idempotente: migrar lo migrado no cambia nada.
same(store.migrate(m), m, "migrate: idempotente")

-- ── blocklist ──────────────────────────────────────────────────────────

local s0 = store.defaults()
local blocked = store.block(s0, "w1", { busy_pct = 97.5, freq_mhz = 2100.25 }, "manual")
eq(blocked.blocklist.w1.busy_pct, 97.5, "block: pico medido")
eq(blocked.blocklist.w1.freq_mhz, 2100.25, "block: frecuencia medida")
eq(blocked.blocklist.w1.at, 1700000000, "block: marca en segundos")
eq(blocked.blocklist.w1.reason, "manual", "block: motivo manual")
eq(store.is_blocked(blocked, "w1"), true, "block: queda bloqueado")
eq(store.is_blocked(s0, "w1"), false, "block: el estado original no cambia")
eq(s0.blocklist.w1, nil, "block: no muta el original")

local gpu = store.block(s0, "w2", nil, nil)
eq(gpu.blocklist.w2.reason, "gpu", "block: motivo gpu por defecto")
eq(gpu.blocklist.w2.busy_pct, nil, "block: perfil ausente no inventa medidas")

local freed = store.unblock(blocked, "w1")
eq(store.is_blocked(freed, "w1"), false, "unblock: sale de la blocklist")
eq(store.is_blocked(blocked, "w1"), true, "unblock: la copia anterior no se toca")

-- ── favoritos ──────────────────────────────────────────────────────────

local fav1 = store.toggle_favorite(s0, "w1")
eq(fav1.favorites["w1"], true, "favorito: se marca")
eq(s0.favorites["w1"], nil, "favorito: no muta el original")
local fav2 = store.toggle_favorite(fav1, "w1")
eq(fav2.favorites["w1"], nil, "favorito: se desmarca")
local fav3 = store.toggle_favorite(fav1, "w2")
eq(fav3.favorites["w1"], true, "favorito: conserva el anterior")
eq(fav3.favorites["w2"], true, "favorito: agrega el nuevo")

-- ── overrides y defaults ───────────────────────────────────────────────

local with_s1 = {
	version = 1,
	defaults = {},
	overrides = { w1 = { fps = 60 } },
	properties = {},
	blocklist = {},
	cycle = { active = false, minutes = 15, order = "sequential", ids = {} },
	last = {},
	source = "engine",
	sync_colors = true,
	local_sort = "name",
	view = {
		mode = "carousel",
		columns = 4,
		spacing = 15,
		apply_on = true,
		view_label = true,
		carousel = { layout = "full", w = 0, h = 0, progress = true, slots = 5, panel_w = 0 },
		grid = { layout = "full", w = 0, h = 0, progress = false },
	},
	favorites = {},
}

local over = store.replace_override(with_s1, "w1", { fps = 30, scaling = "fill", volume = 500, bogus = 1 })
same(over.overrides.w1, { fps = 30, scaling = "fill" }, "override: reemplaza y descarta lo inválido")
eq(with_s1.overrides.w1.fps, 60, "override: no muta el original")

local cleared = store.replace_override(over, "w1", nil)
same(cleared.overrides.w1, {}, "override: nil borra todas las claves")

local dropped = store.drop_override_keys(over, { "fps" })
same(dropped.overrides.w1, { scaling = "fill" }, "drop_override_keys: borra sólo la clave pedida")
eq(over.overrides.w1.fps, 30, "drop_override_keys: no muta el original")

local defaults_next = store.replace_defaults(s0, { fps = 30, bogus = "x" })
same(defaults_next.defaults, { fps = 30 }, "replace_defaults: valida contra engine")
eq(next(s0.defaults), nil, "replace_defaults: no muta el original")

-- ── copias (F2-01) ─────────────────────────────────────────────────────
-- La copia no puede compartir tablas anidadas: mutar el resultado no puede
-- tocar el estado original (es el que el host ya publicó en `wes_store`).

local original = store.migrate({ view = { carousel = { slots = 5 } }, wallhaven_filters = { query = "cats" } })
local copia = store.toggle_favorite(original, "w1")
ok(copia ~= original, "copia: es otra tabla")

copia.view.carousel.slots = 3
eq(original.view.carousel.slots, 5, "copia: view.carousel no se comparte")
eq(copia.view.carousel ~= original.view.carousel, true, "copia: view.carousel es otra tabla")

copia.view.grid.slots = 3
copia.view.grid.panel_w = 800
eq(original.view.grid.slots, 5, "copia: view.grid no se comparte")
eq(original.view.grid.panel_w, 0, "copia: view.grid.panel_w no se comparte")

copia.wallhaven_filters.query = "dogs"
eq(original.wallhaven_filters.query, "cats", "copia: wallhaven_filters no se comparte")

-- Y el camino de vuelta: mutar el original tampoco cambia la copia ya hecha.
original.view.carousel.slots = 5
eq(copia.view.carousel.slots, 3, "copia: el original no pisa la copia")

-- ── disco ──────────────────────────────────────────────────────────────

eq(store.has_state("/data"), false, "has_state: sin archivo")
files["/data/state.json"] = ""
eq(store.has_state("/data"), false, "has_state: archivo vacío")
files["/data/state.json"] = "{}"
eq(store.has_state("/data"), true, "has_state: archivo con contenido")

decoded_value = { view = { mode = "grid" }, cycle = { minutes = 30 } }
local loaded = store.load("/data")
eq(loaded.view.mode, "grid", "load: migra lo leído")
eq(loaded.cycle.minutes, 30, "load: conserva los minutos")
eq(loaded.view.columns, 0, "load: completa lo que faltaba con el default automático")

decoded_value = nil
local fallback = store.load("/data")
eq(fallback.view.mode, "carousel", "load: JSON ilegible cae a defaults")

files["/data/state.json"] = nil
eq(store.load("/data").cycle.minutes, 15, "load: sin archivo cae a defaults")

local saved_ok, saved_err = store.save("/data", s0)
eq(saved_ok, true, "save: escribe")
eq(saved_err, nil, "save: sin error")
eq(files["/data/state.json"], '{"ready":true}', "save: guarda lo que devuelve el encoder")
eq(encoded_value.version, 1, "save: serializa el estado completo")

eq(store.key(), "b3l0w/wallpaper", "key: identidad del plugin")

print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  OK")
