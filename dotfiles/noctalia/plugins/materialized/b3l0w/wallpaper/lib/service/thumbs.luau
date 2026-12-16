--!strict
-- Dominio thumbs del service: carpeta de miniaturas, ruta estable por
-- contenido, caché del listado y generación de frames de video.
--
-- Movido de `service.luau` sin cambios de lógica. El service arma una
-- instancia con `M.make(deps)` y sigue siendo el dueño del host: acá sólo se
-- usan `noctalia.runAsync/fileExists/log` como globales de la VM del service.
--
-- Lo puro (hash de ruta, comando `we still`, enganche y pendientes) vive en
-- `lib/thumbs.luau`; este módulo es la parte que habla con el estado y el host.

local thumb_util = require("../thumbs.luau")

local M = {}

-- El listado del caché se reusa 15 s: recorrer el directorio en cada escaneo
-- se comía el presupuesto de CPU con 97 miniaturas.
local THUMB_CACHE_MS = 15000

type Deps = {
	S: any,
	source: () -> string,
	now: () -> number,
	quote: (string) -> string,
	publish_catalog: () -> (),
}

type Thumbs = {
	thumbs_dir: () -> string,
	video_thumb_path: (string) -> string,
	apply_cached_thumbs: (string, { any }?) -> (),
	video_thumbs: () -> (),
}

function M.make(deps: Deps): Thumbs
	local S = deps.S

	local function thumbs_dir(): string
		return (S.dataDir or "/tmp") .. "/thumbs"
	end

	-- Ruta de la miniatura de un video, estable por contenido (djb2 de la ruta).
	local function video_thumb_path(path: string): string
		return thumb_util.path_for(thumbs_dir(), path)
	end

	-- Reengancha las miniaturas ya generadas: el catálogo se recrea en cada
	-- escaneo y los items nuevos vienen sin `thumb`.
	-- El listado va por shell y se cachea 15 s: `listDir` en el callback se
	-- comía el presupuesto de CPU con 97 miniaturas.
	local function apply_cached_thumbs(kind: string, lista: { any }?)
		local dir = thumbs_dir()
		local cache = S.thumbCache
		if not cache or deps.now() - S.thumbCacheAt > THUMB_CACHE_MS then
			if S.thumbCachePending then
				return
			end
			S.thumbCachePending = true
			noctalia.runAsync("ls -1 " .. deps.quote(dir) .. " 2>/dev/null", function(result: any)
				S.thumbCachePending = false
				S.thumbCacheAt = deps.now()
				if type(result) ~= "table" or type(result.stdout) ~= "string" then
					return
				end
				local nuevo: { [string]: boolean } = {}
				for line in string.gmatch(result.stdout, "[^\n]+") do
					local name = line:gsub("^%s+", ""):gsub("%s+$", "")
					if name ~= "" then
						nuevo[name] = true
					end
				end
				S.thumbCache = nuevo
				-- El listado llegó tarde: se engancha ahora, sin volver a escanear.
				apply_cached_thumbs(kind, lista)
			end)
			return
		end
		-- Cualquier item de tipo video necesita frame, venga de `videos`, `images`
		-- o de una búsqueda: antes `images` cortaba acá y el `.mp4` quedaba sin
		-- miniatura. Las imágenes son su propia miniatura y no entran.
		thumb_util.attach(lista or S.items, cache, dir, kind)
	end

	-- Miniaturas de videos y de previews del workshop: mpvpaper no deja pedir un
	-- frame, así que lo hace el CLI (`we still`, ffmpeg, ~0.4 s por video). Se
	-- generan de a cuatro para no encadenar procesos.
	local function video_thumbs()
		local kind = deps.source()
		local dir = thumbs_dir()
		noctalia.runAsync("mkdir -p " .. deps.quote(dir), nil, 3000)

		local started = 0
		local changed = false
		for _, job in ipairs(S.items) do
			local path = thumb_util.source_path(job, kind)
			if path ~= nil and job.thumb == nil then
				local dest = video_thumb_path(path)
				if noctalia.fileExists(dest) then
					job.thumb = dest
					changed = true
				elseif started < 4 then
					started = started + 1
					noctalia.runAsync(thumb_util.still_command(path, dest), function(result: any)
						if noctalia.fileExists(dest) then
							job.thumb = dest
							deps.publish_catalog()
						else
							local code = type(result) == "table" and result.exitCode or -1
							noctalia.log("[thumbs] fallo code=" .. tostring(code))
						end
					end)
				end
			end
		end
		if changed then
			deps.publish_catalog()
		end
	end

	return {
		thumbs_dir = thumbs_dir,
		video_thumb_path = video_thumb_path,
		apply_cached_thumbs = apply_cached_thumbs,
		video_thumbs = video_thumbs,
	}
end

return M
