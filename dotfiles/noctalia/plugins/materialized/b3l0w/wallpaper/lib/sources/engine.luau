--!strict
-- Fuente "engine": el catálogo del Workshop de Steam.
--
-- El backend es el dueño del recorrido: `b3l0w we list --json` ya devuelve los
-- items normalizados (id, título, tipo, preview y las propiedades del
-- proyecto). Acá sólo se traduce esa forma a la que consume el panel y se
-- resuelven los ids sueltos que no están en el catálogo actual.
--
-- El `root` es opcional: sin él el CLI busca la instalación de Steam por su
-- cuenta (y avisa con un error claro si no la encuentra).

local cli = require("../cli.luau")
local compat = require("../compat.luau")

local M = {}

-- El backend dice `video|scene|web|unknown`; el catálogo habla
-- `scene|video|web|other`. `other` es lo que el service usa para distinguir un
-- wallpaper del workshop de una imagen o un video local.
local function normalize_type(raw: any): string
	if raw == "scene" or raw == "video" or raw == "web" then
		return raw
	end
	return "other"
end

-- Instalaciones posibles de Steam en Linux (relativo a $HOME). El backend
-- también auto-detecta, pero el viejo resolvía el root acá y lo pasaba con
-- `--root`; sin él, un Steam en una ruta no estándar daba catálogo vacío
-- (F3a-12).
local WORKSHOP_SUFFIX = "/steamapps/workshop/content/431960"
local STEAM_PREFIXES = {
	"/.steam/steam",
	"/.steam/root",
	"/.local/share/Steam",
	"/.var/app/com.valvesoftware.Steam/.local/share/Steam",
	"/snap/steam/common/.local/share/Steam",
}

function M.roots(): { string }
	local roots: { string } = {}
	local home = noctalia.expandPath("~")
	if type(home) ~= "string" or home == "" then
		return roots
	end
	for _, prefix in ipairs(STEAM_PREFIXES) do
		roots[#roots + 1] = home .. prefix .. WORKSHOP_SUFFIX
	end
	return roots
end

-- Primera instalación cuyo workshop existe, o nil (el CLI auto-detecta).
function M.find_root(): string?
	for _, root in ipairs(M.roots()) do
		if noctalia.fileExists(root) then
			return root
		end
	end
	return nil
end

-- Los argumentos de `we list`. Con `root` se fuerza una instalación concreta.
function M.args(root: string?): { string }
	local args: { string } = { "list", "--json" }
	if type(root) == "string" and root ~= "" then
		args[#args + 1] = "--root"
		args[#args + 1] = root
	end
	return args
end

-- Un item del catálogo del workshop, en la forma que usa el panel.
function M.normalize(raw: any): any?
	if type(raw) ~= "table" then
		return nil
	end
	local id = raw.id
	if type(id) ~= "string" or id == "" then
		return nil
	end
	local title = raw.title
	return {
		id = id,
		title = (type(title) == "string" and title ~= "") and title or id,
		type = normalize_type(raw.type),
		path = raw.dir,
		file = raw.file,
		preview = raw.preview,
		tags = type(raw.tags) == "table" and raw.tags or {},
		props = type(raw.properties) == "table" and raw.properties or {},
		-- `list --json` NO trae `kind`: el backend no lo emite y el panel no
		-- lo consume. `compat` sí viene, de las escenas convertidas; un item
		-- viejo sin `compat` queda en `unknown`.
		compat = compat.normalize(raw.compat),
	}
end

-- El backend puede devolver un array pelado o `{ ok = true, items = [...] }`:
-- tratarlo como array daba un catálogo vacío sin error (F3a-10).
function M.entries(raw: any): { any }
	if type(raw) ~= "table" then
		return {}
	end
	if type(raw.items) == "table" then
		return raw.items
	end
	return raw
end

-- El catálogo completo, normalizado.
function M.normalize_all(raw: any): { any }
	local items: { any } = {}
	for _, entry in ipairs(M.entries(raw)) do
		local item = M.normalize(entry)
		if item then
			items[#items + 1] = item
		end
	end
	return items
end

-- `we list --json`. Devuelve (items, error).
function M.fetch(root: string?, cb: (items: { any }, err: string?) -> ()): ()
	cli.we(M.args(root), function(decoded: any, err: string?)
		if err then
			cb({}, err)
			return
		end
		cb(M.normalize_all(decoded), nil)
	end)
end

-- `we info <id> --json`: un item suelto, para cuando el id no está en el
-- catálogo que el panel está mirando (aplicar un wallpaper del workshop
-- mientras se ve la carpeta de imágenes, por ejemplo).
function M.info(id: string, cb: (item: any?, err: string?) -> ()): ()
	cli.we({ "info", id, "--json" }, function(decoded: any, err: string?)
		if err then
			cb(nil, err)
			return
		end
		cb(M.normalize(decoded), nil)
	end)
end

return M
