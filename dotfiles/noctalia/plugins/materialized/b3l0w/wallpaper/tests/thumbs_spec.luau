-- Spec de miniaturas de video: qué item necesita frame, de dónde sale la ruta
-- y con qué comando se pide. Es el caso del `.mp4` dentro de `images_dir`,
-- que quedaba sin tarjeta porque el service sólo miraba videos/engine.

local total = 0
local fallos = 0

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

local DIR = "/data/thumbs"

-- ── source_path ─────────────────────────────────────────────────────────

local desde_images = { id = "/pics/clip.mp4", type = "video", file = "/pics/clip.mp4" }
eq(thumbs.source_path(desde_images, "images"), "/pics/clip.mp4", "un video en images sí pide frame")
eq(thumbs.source_path({ id = "/pics/a.png", type = "image", file = "/pics/a.png" }, "images"), nil, "una imagen no pide frame")
eq(thumbs.source_path({ id = "1", type = "scene", file = "scene.pkg", preview = "/w/1/preview.jpg" }, "engine"), "/w/1/preview.jpg", "el workshop usa el preview")
eq(thumbs.source_path({ id = "1", type = "video", file = "video.mp4" }, "videos"), "video.mp4", "videos usa el archivo")
eq(thumbs.source_path({ id = "w", type = "wallhaven", full = "https://w/a.jpg" }, "wallhaven"), nil, "wallhaven no pide frame")
eq(thumbs.source_path(nil, "images"), nil, "item nil")

-- ── path_for ────────────────────────────────────────────────────────────

local uno = thumbs.path_for(DIR, "/vids/a.mp4")
local dos = thumbs.path_for(DIR, "/vids/b.mp4")
eq(thumbs.path_for(DIR, "/vids/a.mp4"), uno, "path_for es estable")
ok(uno ~= dos, "path_for distingue archivos", uno .. " vs " .. dos)
ok(string.match(uno, "^/data/thumbs/v%-%x+%.jpg$") ~= nil, "path_for: nombre en thumbs", uno)

-- ── still_command ───────────────────────────────────────────────────────

local cmd = thumbs.still_command("/vids/a b.mp4", uno)
eq(cmd, "b3l0w we still --file '/vids/a b.mp4' --out '" .. uno .. "'", "still_command cita la ruta")
ok(string.find(thumbs.still_command("/vids/o'brien.mp4", uno), "'/vids/o'\\''brien.mp4'", 1, true) ~= nil, "still_command escapa apóstrofos")

-- ── attach ──────────────────────────────────────────────────────────────

local base = string.match(uno, "([^/]+)$")
local items = {
	{ id = "/pics/clip.mp4", type = "video", file = "/vids/a.mp4" },
	{ id = "/pics/a.png", type = "image", file = "/pics/a.png" },
	{ id = "/pics/b.mp4", type = "video", file = "/vids/b.mp4" },
}
local puestas = thumbs.attach(items, { [base] = true }, DIR, "images")
eq(puestas, 1, "attach engancha sólo la miniatura cacheada")
eq(items[1].thumb, uno, "attach pone thumb en el video de images")
eq(items[2].thumb, nil, "attach no inventa miniatura de imagen")
eq(items[3].thumb, nil, "attach no engancha lo que no está en caché")

-- Los items de tipo video del workshop también: el preview es su frame.
local engine_items = { { id = "9", type = "video", file = "video.mp4", preview = "/w/9/preview.jpg" } }
local preview_dest = thumbs.path_for(DIR, "/w/9/preview.jpg")
thumbs.attach(engine_items, { [string.match(preview_dest, "([^/]+)$")] = true }, DIR, "engine")
eq(engine_items[1].thumb, preview_dest, "attach engancha el frame del workshop")

-- ── pending ─────────────────────────────────────────────────────────────

local frescos = {
	{ id = "/pics/clip.mp4", type = "video", file = "/vids/a.mp4" },
	{ id = "/pics/ya.mp4", type = "video", file = "/vids/y.mp4", thumb = "/thumbs/ya.jpg" },
}
local pendientes = thumbs.pending(frescos, "images", DIR, function()
	return false
end)
eq(#pendientes, 1, "pending lista sólo los videos sin miniatura")
eq(pendientes[1].source, "/vids/a.mp4", "pending: ruta de origen")
eq(pendientes[1].dest, uno, "pending: destino estable")
eq(#thumbs.pending(frescos, "images", DIR, function()
	return true
end), 0, "pending: nada si el frame ya existe")
eq(#thumbs.pending(nil, "images", DIR, function()
	return false
end), 0, "pending: lista vacía")

-- ── cierre ───────────────────────────────────────────────────────────────

print(string.format("  %d/%d checks OK", total - fallos, total))
if fallos > 0 then
	error(string.format("%d fallos", fallos))
end
