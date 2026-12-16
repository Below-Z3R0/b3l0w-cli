--!strict
-- Fuente "local": carpetas de imágenes y videos del usuario.
--
-- El recorrido lo hace el CLI (`b3l0w we scan`): caminar ~/Pictures en Luau se
-- comía el presupuesto de 25 ms por callback del host y el catálogo quedaba
-- vacío. Acá sólo se arman los flags y se normaliza la respuesta a la forma que
-- consume el panel, donde `id` es la ruta absoluta del archivo.

local cli = require("../cli.luau")

local M = {}

-- Extensiones que mpvpaper (video) y el host (imagen) saben pintar.
local IMAGE_EXT: { [string]: boolean } = {
	jpg = true,
	jpeg = true,
	png = true,
	webp = true,
	gif = true,
	bmp = true,
	avif = true,
	tif = true,
	tiff = true,
}

local VIDEO_EXT: { [string]: boolean } = {
	mp4 = true,
	webm = true,
	mkv = true,
	mov = true,
	m4v = true,
	avi = true,
}

M.IMAGE_EXT = IMAGE_EXT
M.VIDEO_EXT = VIDEO_EXT

-- Tope de items por escaneo: más que esto no entra en el presupuesto del panel.
M.MAX_ITEMS = 400

local function extension(name: string): string
	local ext = string.match(name, "%.([%w]+)$")
	return ext and string.lower(ext) or ""
end

M.extension = extension

-- "01 - ciudad.png" -> "01 ciudad": el título que muestra la tarjeta.
local function label(name: string): string
	local clean = string.gsub(name, "%.[%w]+$", "")
	return (string.gsub(clean, "[_%-]+", " "))
end

M.label = label

-- Tipo del item a partir de la extensión de la ruta.
function M.kind_of(path: string): string?
	local ext = extension(path)
	if VIDEO_EXT[ext] then
		return "video"
	end
	if IMAGE_EXT[ext] then
		return "image"
	end
	return nil
end

-- Un item mínimo para una ruta suelta. Aplicar no puede depender de la fuente
-- abierta: si el panel está en el workshop y llega la ruta de un video local,
-- el id no está en el catálogo pero la ruta existe.
function M.from_path(id: string): any?
	if type(id) ~= "string" or string.sub(id, 1, 1) ~= "/" then
		return nil
	end
	local kind = M.kind_of(id)
	if kind == nil then
		return nil
	end
	local name = string.match(id, "([^/]+)$") or id
	return { id = id, file = id, type = kind, title = label(name) }
end

-- "images" | "videos" -> el `--kind` que entiende el backend.
function M.cli_kind(kind: string): string
	return (kind == "videos") and "video" or "image"
end

local function sort_arg(sort: any): string
	if sort == "date" or sort == "random" then
		return sort
	end
	return "name"
end

-- Argumentos de `we scan`. `opts` = { kind, dir, sort, depth, max?, thumbs? }.
-- `thumbs` es la fase 2: el CLI genera las miniaturas y devuelve el mapa.
function M.args(opts: any): { string }
	local o = type(opts) == "table" and opts or {}
	local max = tonumber(o.max) or M.MAX_ITEMS
	if max ~= max or max < 1 then
		max = M.MAX_ITEMS
	end
	local depth = tonumber(o.depth) or 2
	if depth ~= depth or depth < 0 then
		depth = 0
	end
	local args: { string } = {
		"scan",
		"--kind",
		M.cli_kind(tostring(o.kind or "images")),
		"--sort",
		sort_arg(o.sort),
		"--max",
		tostring(math.floor(max)),
		"--depth",
		tostring(math.floor(depth)),
	}
	if type(o.dir) == "string" and o.dir ~= "" then
		args[#args + 1] = "--dir"
		args[#args + 1] = o.dir
	end
	if type(o.thumbs) == "string" and o.thumbs ~= "" then
		args[#args + 1] = "--thumbs"
		args[#args + 1] = o.thumbs
	end
	args[#args + 1] = "--json"
	return args
end

-- Un entry del `scan` (o del respaldo) a la forma del panel.
function M.normalize(raw: any, kind: string?): any?
	if type(raw) ~= "table" then
		return nil
	end
	local file = raw.file
	if type(file) ~= "string" or file == "" then
		file = raw.id
	end
	if type(file) ~= "string" or file == "" then
		return nil
	end
	local tipo = raw.type
	if tipo ~= "video" and tipo ~= "image" then
		tipo = M.kind_of(file) or ((kind == "videos") and "video" or "image")
	end
	local title = raw.title
	if type(title) ~= "string" or title == "" then
		title = label(string.match(file, "([^/]+)$") or file)
	end
	local thumb = raw.thumb
	return {
		id = file,
		title = title,
		type = tipo,
		file = file,
		thumb = (type(thumb) == "string" and thumb ~= "") and thumb or (tipo == "image" and file or nil),
		-- El backend NO manda `kind` en `scan --json` (sólo `type`), así que
		-- el panel no puede basarse en él para decidir el badge.
	}
end

-- Igual que la fuente engine: array pelado o `{ ok = true, items = [...] }`
-- (F3a-10).
function M.entries(raw: any): { any }
	if type(raw) ~= "table" then
		return {}
	end
	if type(raw.items) == "table" then
		return raw.items
	end
	return raw
end

function M.normalize_all(raw: any, kind: string?): { any }
	local items: { any } = {}
	for _, entry in ipairs(M.entries(raw)) do
		local item = M.normalize(entry, kind)
		if item then
			items[#items + 1] = item
		end
	end
	return items
end

-- Fase 2: el `--thumbs` devuelve `[{ id, thumb }]`. Se engancha por id y se
-- devuelve cuántas se pusieron (el service republica sólo si hubo cambios).
function M.with_thumbs(items: { any }, generated: any): number
	if type(items) ~= "table" or type(generated) ~= "table" then
		return 0
	end
	local mapa: { [string]: string } = {}
	for _, entry in ipairs(generated) do
		if type(entry) == "table" and type(entry.id) == "string" and type(entry.thumb) == "string" and entry.thumb ~= "" then
			mapa[entry.id] = entry.thumb
		end
	end
	local puestas = 0
	for _, item in ipairs(items) do
		local found = type(item) == "table" and mapa[item.id]
		if found then
			item.thumb = found
			puestas = puestas + 1
		end
	end
	return puestas
end

-- `we scan`. Devuelve (items, nil) o (nil, error): el service decide el mensaje.
function M.scan(opts: any, cb: (items: { any }?, err: string?) -> ()): ()
	local kind = type(opts) == "table" and tostring(opts.kind or "images") or "images"
	cli.we(M.args(opts), function(decoded: any, err: string?)
		if err then
			cb(nil, err)
			return
		end
		cb(M.normalize_all(decoded, kind), nil)
	end)
end

return M
