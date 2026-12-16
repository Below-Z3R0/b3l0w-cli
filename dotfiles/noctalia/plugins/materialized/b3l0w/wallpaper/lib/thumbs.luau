--!strict
-- Miniaturas de video: qué items necesitan un frame, dónde se cachea y con
-- qué comando se genera.
--
-- mpvpaper no deja pedir un frame, así que lo saca el CLI (`we still`, ffmpeg).
-- La decisión de QUÉ item necesita miniatura no depende de la fuente abierta:
-- un `.mp4` dentro de `images_dir` es un item `type = "video"` y antes quedaba
-- sin imagen porque el service sólo miraba `videos`/`engine`.

local M = {}

-- djb2 de la ruta: el nombre del archivo es estable por contenido y no hay
-- colisiones por basename (dos `clip.mp4` en carpetas distintas).
local function hash(path: string): string
	local value = 5381
	for index = 1, #path do
		value = (value * 33 + string.byte(path, index)) % 4294967296
	end
	return string.format("%x", value)
end

function M.path_for(dir: string, source_path: string): string
	return dir .. "/v-" .. hash(source_path) .. ".jpg"
end

-- De dónde sale el frame: el `preview` que el CLI ya genera para el workshop
-- (es una imagen, no un video) o el archivo de cualquier item de tipo video.
function M.source_path(item: any, kind: string?): string?
	if type(item) ~= "table" then
		return nil
	end
	if kind == "engine" and type(item.preview) == "string" and item.preview ~= "" then
		return item.preview
	end
	if item.type == "video" and type(item.file) == "string" and item.file ~= "" then
		return item.file
	end
	return nil
end

-- Comando de generación. El service lo corre con `runAsync`; acá vive para
-- poder verificarlo sin procesos.
function M.still_command(source_path: string, dest: string): string
	local function quote(value: string): string
		return "'" .. string.gsub(value, "'", "'\\''") .. "'"
	end
	return "b3l0w we still --file " .. quote(source_path) .. " --out " .. quote(dest)
end

-- Reengancha las miniaturas que ya existen en el caché (el catálogo se recrea
-- en cada escaneo y los items nuevos vienen sin `thumb`). Devuelve cuántas
-- enganchó.
function M.attach(items: { any }?, cache: { [string]: boolean }?, dir: string, kind: string?): number
	local puestas = 0
	for _, item in ipairs(items or {}) do
		if type(item) == "table" and item.thumb == nil then
			local source_path = M.source_path(item, kind)
			if source_path then
				local dest = M.path_for(dir, source_path)
				local base = string.match(dest, "([^/]+)$")
				if base and type(cache) == "table" and cache[base] then
					item.thumb = dest
					puestas = puestas + 1
				end
			end
		end
	end
	return puestas
end

-- Items a los que todavía hay que sacarles el frame, en el orden del catálogo.
-- `exists(dest)` es del host (fileExists) para que el módulo siga puro.
function M.pending(items: { any }?, kind: string?, dir: string, exists: (string) -> boolean): { any }
	local out: { any } = {}
	for _, item in ipairs(items or {}) do
		if type(item) == "table" and item.thumb == nil then
			local source_path = M.source_path(item, kind)
			if source_path then
				local dest = M.path_for(dir, source_path)
				if not exists(dest) then
					out[#out + 1] = { item = item, source = source_path, dest = dest }
				end
			end
		end
	end
	return out
end

return M
