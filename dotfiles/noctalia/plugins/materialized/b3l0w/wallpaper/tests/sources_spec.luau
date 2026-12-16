-- Spec de los adaptadores de fuentes: flags, normalización y acumulación.
-- El CLI se reemplaza por un stub síncrono (cli.we), así no hay procesos ni red.

local total = 0
local fallos = 0

-- Se guarda antes de stubbear: el caso de exit code ejercita cli.json real.
local real_we = cli.we

local function ok(cond, nombre, detalle)
	total = total + 1
	if cond then
		return
	end
	fallos = fallos + 1
	print(string.format("  FALLO %s %s", nombre, detalle or ""))
end

local function eq(a, b, nombre)
	ok(a == b, nombre, "esperado=" .. tostring(b) .. " obtenido=" .. tostring(a))
end

local function join(list)
	local out = {}
	for _, value in ipairs(list or {}) do
		out[#out + 1] = tostring(value)
	end
	return table.concat(out, " ")
end

-- ── engine ───────────────────────────────────────────────────────────────

eq(join(sources_engine.args(nil)), "list --json", "engine.args mínimo")
eq(join(sources_engine.args("/steam/431960")), "list --json --root /steam/431960", "engine.args con root")
eq(join(sources_engine.args("")), "list --json", "engine.args root vacío")

local item = sources_engine.normalize({
	id = "123",
	title = "Ciudad",
	type = "scene",
	dir = "/steam/431960/123",
	file = "scene.pkg",
	preview = "/steam/431960/123/preview.jpg",
	tags = { "city" },
	properties = { hue = 1 },
})
ok(item ~= nil, "engine.normalize acepta un item válido")
eq(item.title, "Ciudad", "engine.normalize conserva título")
eq(item.type, "scene", "engine.normalize conserva scene")
eq(item.path, "/steam/431960/123", "engine.normalize mapea dir -> path")
eq(item.props.hue, 1, "engine.normalize conserva props")

eq(sources_engine.normalize({ id = "" }), nil, "engine.normalize rechaza id vacío")
eq(sources_engine.normalize("x"), nil, "engine.normalize rechaza no tabla")
eq(sources_engine.normalize({ id = "1", type = "video" }).type, "video", "engine.normalize video")
eq(sources_engine.normalize({ id = "1", type = "web" }).type, "web", "engine.normalize web")
eq(sources_engine.normalize({ id = "1", type = "otro" }).type, "other", "engine.normalize otro -> other")
eq(sources_engine.normalize({ id = "1" }).title, "1", "engine.normalize sin título usa id")

-- `list --json` del contrato nuevo: `compat` por item. `kind` NO lo emite el
-- backend (`list --json` y `scan --json` no lo traen), así que el normalizador
-- no lo inventa: el panel no puede basarse en él (F-review-6).
local parcial = sources_engine.normalize({
	id = "9",
	title = "Escena convertida",
	type = "scene",
	kind = "mpv",
	compat = { state = "partial", video = "/home/u/Videos/wallpaper-compat/9.mp4", duration = 8 },
})
eq(parcial.compat.state, "partial", "engine.normalize conserva compat partial")
eq(parcial.compat.video, "/home/u/Videos/wallpaper-compat/9.mp4", "engine.normalize conserva el MP4")
eq(parcial.kind, nil, "engine.normalize no inventa kind")
eq(sources_engine.normalize({ id = "1" }).compat.state, "unknown", "engine.normalize sin compat -> unknown")
eq(sources_engine.normalize({ id = "1", compat = { state = "raro" } }).compat.state, "unknown", "engine.normalize compat inválido -> unknown")

local engine_args = nil
cli.we = function(args, cb)
	engine_args = args
	cb({
		{ id = "1", title = "Uno", type = "scene", dir = "/a", file = "scene.pkg" },
		{ id = "2" },
		{ id = "" },
	}, nil)
end
local engine_items, engine_err = nil, "sin llamar"
sources_engine.fetch("/root", function(items, err)
	engine_items = items
	engine_err = err
end)
eq(join(engine_args), "list --json --root /root", "engine.fetch pasa el root")
eq(#engine_items, 2, "engine.fetch descarta el id vacío")
eq(engine_err, nil, "engine.fetch sin error")

cli.we = function(args, cb)
	cb(nil, "exit 1: no such file")
end
sources_engine.fetch(nil, function(items, err)
	engine_items = items
	engine_err = err
end)
eq(#engine_items, 0, "engine.fetch error devuelve lista vacía")
eq(engine_err, "exit 1: no such file", "engine.fetch propaga el error")

-- F3a-12: el root del workshop se resuelve como el viejo.
local esperado = "/home/u/.local/share/Steam/steamapps/workshop/content/431960"
noctalia = {
	expandPath = function() return "/home/u" end,
	fileExists = function(path) return path == esperado end,
}
eq(#sources_engine.roots(), 5, "roots lista las instalaciones de Steam")
eq(sources_engine.find_root(), esperado, "find_root resuelve la instalación existente")
noctalia.fileExists = function() return false end
eq(sources_engine.find_root(), nil, "find_root sin instalación devuelve nil")

-- ── local ────────────────────────────────────────────────────────────────

eq(join(sources_local.args({})), "scan --kind image --sort name --max 400 --depth 2 --json", "local.args defaults")
eq(join(sources_local.args({ kind = "videos", sort = "date", depth = 0 })), "scan --kind video --sort date --max 400 --depth 0 --json", "local.args videos/date")
eq(join(sources_local.args({ kind = "images", dir = "/pics", thumbs = "/th" })), "scan --kind image --sort name --max 400 --depth 2 --dir /pics --thumbs /th --json", "local.args dir+thumbs")
eq(join(sources_local.args({ sort = "raro", max = 0 / 0 })), "scan --kind image --sort name --max 400 --depth 2 --json", "local.args sanitiza sort/max")

eq(sources_local.from_path("/pics/a.MP4").type, "video", "from_path video en mayúsculas")
eq(sources_local.from_path("/pics/a.png").type, "image", "from_path imagen")
eq(sources_local.from_path("/pics/a.txt"), nil, "from_path extensión desconocida")
eq(sources_local.from_path("rel/a.png"), nil, "from_path relativa no es id")
eq(sources_local.from_path("/pics/mi_foto-01.png").title, "mi foto 01", "from_path etiqueta")

local n = sources_local.normalize({ file = "/pics/a.png" }, "images")
eq(n.id, "/pics/a.png", "local.normalize id = ruta")
eq(n.thumb, "/pics/a.png", "local.normalize imagen es su miniatura")
eq(n.title, "a", "local.normalize etiqueta sin título")
local v = sources_local.normalize({ id = "/vids/b.mp4", kind = "video" }, "videos")
eq(v.type, "video", "local.normalize video por extensión")
eq(v.thumb, nil, "local.normalize video sin miniatura")
eq(v.kind, nil, "local.normalize no inventa kind (scan --json no lo emite)")
eq(sources_local.normalize({}, "images"), nil, "local.normalize sin ruta")

local con_puestas = {
	{ id = "/pics/a.png", thumb = nil },
	{ id = "/pics/b.png", thumb = nil },
	{ id = "/pics/c.png", thumb = "/ya.jpg" },
}
eq(sources_local.with_thumbs(con_puestas, {
	{ id = "/pics/a.png", thumb = "/th/a.jpg" },
	{ id = "/pics/b.png" },
	{ id = "/pics/c.png", thumb = "/th/c.jpg" },
}), 2, "local.with_thumbs cuenta las puestas")
eq(con_puestas[1].thumb, "/th/a.jpg", "local.with_thumbs engancha por id")
eq(con_puestas[2].thumb, nil, "local.with_thumbs no inventa miniaturas")

local local_args = nil
cli.we = function(args, cb)
	local_args = args
	cb({ { file = "/pics/a.png" }, { file = "/pics/b.png" } }, nil)
end
local local_items, local_err = nil, "sin llamar"
sources_local.scan({ kind = "images", dir = "/pics" }, function(items, err)
	local_items = items
	local_err = err
end)
eq(#local_items, 2, "local.scan normaliza la lista")
eq(local_err, nil, "local.scan sin error")
eq(local_args[3], "image", "local.scan usa --kind image")

-- F3a-10: el backend puede envolver la respuesta en { ok, items }.
cli.we = function(args, cb)
	cb({ ok = true, items = { { id = "77", title = "Envuelto", type = "scene" } } }, nil)
end
sources_engine.fetch(nil, function(items)
	eq(#items, 1, "engine.fetch acepta { ok, items }")
	eq(items[1].id, "77", "engine.fetch normaliza la respuesta envuelta")
end)
cli.we = function(args, cb)
	cb({ ok = true, items = { { file = "/pics/w.png" } } }, nil)
end
sources_local.scan({ kind = "images" }, function(items)
	eq(#items, 1, "local.scan acepta { ok, items }")
end)
eq(#sources_engine.normalize_all({ ok = true }), 0, "normalize_all sin items no explota")
eq(#sources_local.normalize_all(nil), 0, "normalize_all nil")

-- ── wallhaven ────────────────────────────────────────────────────────────

eq(sources_wh.api_page(1, { sorting = "relevance", query = "" }), 2, "api_page suma uno con relevancia sin texto")
eq(sources_wh.api_page(1, { sorting = "relevance", query = "gato" }), 1, "api_page no suma con texto")
eq(sources_wh.api_page(0 / 0, {}), 1, "api_page sanitiza NaN")
eq(sources_wh.last_page(10, 1, { sorting = "relevance", query = "" }), 9, "last_page descuenta uno con relevancia")
eq(sources_wh.last_page(1, 1, { sorting = "relevance", query = "" }), 1, "last_page nunca baja de 1")

-- F3a-06: whitelists. Lo inválido vuelve al default o se descarta.
local limpio = sources_wh.sanitize({ purity = "nsfw", categories = "anime", sorting = "views", order = "asc", ratios = "4x3", res = "1920x1080", resmode = "exact" })
eq(limpio.purity, "nsfw", "sanitize conserva purity válido")
eq(limpio.categories, "anime", "sanitize conserva categories válida")
eq(limpio.sorting, "views", "sanitize conserva sorting válido")
eq(limpio.order, "asc", "sanitize conserva order válido")
eq(limpio.ratios, "4x3", "sanitize conserva ratios válido")
eq(limpio.res, "1920x1080", "sanitize conserva res válida")
eq(limpio.resmode, "exact", "sanitize conserva resmode exacto")

local sucio = sources_wh.sanitize({ purity = "xxx", categories = 42, sorting = "mejor", order = "arriba", ratios = "3x7", res = "grande", resmode = "casi" })
eq(sucio.purity, "sfw", "sanitize degrada purity inválido al default")
eq(sucio.categories, "all", "sanitize degrada categories inválida al default")
eq(sucio.sorting, "date_added", "sanitize degrada sorting inválido al default")
eq(sucio.order, nil, "sanitize descarta order inválido")
eq(sucio.ratios, nil, "sanitize descarta ratios inválido")
eq(sucio.res, nil, "sanitize descarta res inválida")
eq(sucio.resmode, nil, "sanitize no deja resmode sin res")

-- R3-1: el backend rechaza "--resmode necesita --res"; sin res no viaja.
eq(sources_wh.sanitize({ resmode = "exact" }).resmode, nil, "sanitize sin res descarta resmode")
eq(sources_wh.sanitize({ res = "1920x1080" }).resmode, "atleast", "sanitize con res siembra resmode")
eq(sources_wh.opts({ resmode = "exact" }, 1, nil).resmode, nil, "opts sin res no manda resmode")
eq(sources_wh.opts({ res = "1920x1080", resmode = "exact" }, 1, nil).resmode, "exact", "opts con res manda resmode")

local bits_ok = sources_wh.sanitize({ purity = "111", categories = "010" })
eq(bits_ok.purity, "111", "sanitize acepta códigos de bits de purity")
eq(bits_ok.categories, "010", "sanitize acepta códigos de bits de categories")
eq(sources_wh.sanitize(nil).sorting, "date_added", "sanitize sin filtros usa defaults")
eq(sources_wh.sanitize({ query = 5 }).query, "", "sanitize descarta query no-string")

-- Los flags que llegan al CLI ya vienen saneados: nada de basura.
local args_sucios = sources_wh.args({ purity = "xxx", order = "arriba", res = "grande" }, 1, nil)
eq(join(args_sucios), "wallhaven search --page 1 --purity sfw --categories all --sorting date_added --json", "args usa filtros saneados")

local wh_args = sources_wh.args({ query = "gato", purity = "sfw", categories = "general", sorting = "date_added", order = "desc" }, 2, "K")
eq(join(wh_args), "wallhaven search --page 2 --query gato --purity sfw --categories general --sorting date_added --order desc --api-key K --json", "wallhaven.args completo")
eq(join(sources_wh.args({}, 1, nil)), "wallhaven search --page 1 --purity sfw --categories all --sorting date_added --json", "wallhaven.args sin filtros manda defaults saneados")
eq(join(sources_wh.args({ res = "1920x1080", resmode = "exact" }, 1, nil)), "wallhaven search --page 1 --purity sfw --categories all --sorting date_added --res 1920x1080 --resmode exact --json", "wallhaven.args con res manda resmode")

local raw = sources_wh.normalize({
	id = "abc",
	resolution = "1920x1080",
	path = "https://w/full.jpg",
	url = "https://w/page",
	thumbs = { large = "https://w/thumb.jpg" },
	file_size = 1234,
	purity = "sfw",
})
eq(raw.type, "wallhaven", "wallhaven.normalize tipo")
eq(raw.full, "https://w/full.jpg", "wallhaven.normalize full desde path")
eq(raw.thumb_url, "https://w/thumb.jpg", "wallhaven.normalize thumb_url")
eq(raw.title, "1920x1080", "wallhaven.normalize título = resolución")
eq(raw.bytes, 1234, "wallhaven.normalize bytes")
eq(sources_wh.normalize({}), nil, "wallhaven.normalize sin id")

local flat = sources_wh.normalize({ id = "x", full = "https://w/f.png", thumb_url = "https://w/t.jpg" })
eq(flat.full, "https://w/f.png", "wallhaven.normalize acepta forma aplanada")
eq(flat.thumb_url, "https://w/t.jpg", "wallhaven.normalize thumb aplanado")

eq(#sources_wh.normalize_all({ data = { { id = "1" }, { id = "2" }, {} } }), 2, "wallhaven.normalize_all con data")
eq(sources_wh.extension({ full = "https://w/a.PNG" }), "png", "wallhaven.extension")
eq(sources_wh.extension({}), "jpg", "wallhaven.extension default")

local merged, added = sources_wh.merge({ { id = "a" }, { id = "b" } }, { { id = "b" }, { id = "c" } })
eq(#merged, 3, "wallhaven.merge deduplica")
eq(added, 1, "wallhaven.merge cuenta las nuevas")
eq(merged[3].id, "c", "wallhaven.merge conserva el orden")

-- R3-2: la API rota el seed, así que el lote pagina y el dedupe compensa.
eq(sources_wh.has_more(1, 5, 24, 1200), true, "has_more: quedan páginas")
eq(sources_wh.has_more(5, 5, 24, 1200), false, "has_more: última página")
eq(sources_wh.has_more(2, 9, 1200, 1200), false, "has_more: cupo lleno")
eq(sources_wh.has_more(1, 1, 0, 1200), false, "has_more: una sola página")
eq(sources_wh.has_more(0 / 0, 5, 0, 1200), true, "has_more: página NaN cae a 1")

eq(sources_wh.batch_size(1, 10, 24, 1200, 3), 3, "batch: lote completo de 3")
eq(sources_wh.batch_size(9, 10, 24, 1200, 3), 1, "batch: no pasa la última página")
eq(sources_wh.batch_size(10, 10, 24, 1200, 3), 0, "batch: sin páginas pendientes")
eq(sources_wh.batch_size(1, 10, 1190, 1200, 3), 1, "batch: no pide más de lo que falta para el cupo")
eq(sources_wh.batch_size(1, 10, 1200, 1200, 3), 0, "batch: cupo lleno no pide")
eq(sources_wh.batch_size(1, 10, 24, 1200, nil), 3, "batch: tope por defecto 3")

-- Repetidos: la página nueva apenas suma, pero el lote sigue (seed rotado).
local rotado, nuevas = sources_wh.merge({ { id = "a" }, { id = "b" } }, { { id = "a" }, { id = "b" }, { id = "z" } })
eq(nuevas, 1, "merge: la página rotada suma sólo los ids nuevos")
eq(sources_wh.has_more(2, 9, #rotado, 1200), true, "batch: con repetidos todavía hay más")

-- F3a-13: el camino real de cli (exit code + decode) también se ejerce.
cli.we = real_we
noctalia = {
	runAsync = function(cmd, cb)
		cb({ exitCode = 1, stdout = "", stderr = "boom" })
	end,
	json = { decode = function() return {} end, encode = function() return nil end },
}
local exit_err = nil
sources_engine.fetch(nil, function(items, err)
	local_items = items
	exit_err = err
end)
ok(type(exit_err) == "string" and string.find(exit_err, "exit 1") ~= nil, "engine.fetch propaga el exit code real de cli.json", tostring(exit_err))

local wh_items, wh_total, wh_err = nil, 0, "sin llamar"
local wh_opts = nil
cli.wallhaven = function(opts, cb)
	wh_opts = opts
	cb({ data = { { id = "z", path = "https://w/z.jpg" } }, meta = { last_page = 7 } }, nil)
end
sources_wh.fetch({ sorting = "date_added" }, 1, "K", function(items, total_pages, err)
	wh_items = items
	wh_total = total_pages
	wh_err = err
end)
eq(#wh_items, 1, "wallhaven.fetch normaliza")
eq(wh_total, 7, "wallhaven.fetch devuelve total crudo")
eq(wh_err, nil, "wallhaven.fetch sin error")
eq(wh_opts.page, 1, "wallhaven.fetch manda la pagina de la API")
eq(wh_opts.api_key, "K", "wallhaven.fetch manda la key como opcion")

cli.wallhaven = function(opts, cb)
	cb(nil, "exit 2: rate limit")
end
sources_wh.fetch({}, 1, nil, function(items, total_pages, err)
	wh_items = items
	wh_total = total_pages
	wh_err = err
end)
eq(wh_items, nil, "wallhaven.fetch error sin items")
eq(wh_err, "exit 2: rate limit", "wallhaven.fetch propaga el error")

-- ── cierre ───────────────────────────────────────────────────────────────

print(string.format("  %d/%d checks OK", total - fallos, total))
if fallos > 0 then
	error(string.format("%d fallos", fallos))
end
