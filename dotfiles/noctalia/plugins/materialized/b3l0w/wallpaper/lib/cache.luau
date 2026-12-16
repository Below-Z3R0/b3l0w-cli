--!strict
-- Poda de la caché de miniaturas de Wallhaven: cuánto pesa, qué se borra y
-- con qué comandos se lista y se elimina.
--
-- Todo lo de adentro es puro: el service corre los comandos y le pasa la
-- salida del listado. El patrón es el del deck (límite por MB con histéresis
-- y borrado del más viejo al más nuevo), pero el código es propio.

local M = {}

-- Tope de la caché en MB.
M.limit_mb = 300

-- Histéresis: al podar se baja al 80 % del tope, no justo al límite.
M.HYSTERESIS = 0.8

local MB = 1024 * 1024

type CacheFile = { name: string, size: number, mtime: number }

-- Quote simple para los comandos de shell.
local function quote(value: string): string
	return "'" .. string.gsub(value, "'", "'\\''") .. "'"
end

-- Una línea de `ls -l --time-style=+%s`: permisos, links, usuario, grupo,
-- tamaño, epoch y nombre. Sólo los archivos regulares (`-` al principio)
-- cuentan: los directorios y los enlaces no se tocan.
function M.parse_ls(output: string): { CacheFile }
	local out: { CacheFile } = {}
	if type(output) ~= "string" then
		return out
	end
	for line in string.gmatch(output, "[^\n]+") do
		local perms, size, mtime, name = string.match(line, "^(%S+)%s+%d+%s+%S+%s+%S+%s+(%d+)%s+(-?%d+)%s+(.+)$")
		if perms ~= nil and name ~= nil and string.sub(perms, 1, 1) == "-" then
			out[#out + 1] = {
				name = name,
				size = tonumber(size) or 0,
				mtime = tonumber(mtime) or 0,
			}
		end
	end
	return out
end

-- Las miniaturas de la caché: `thumb-<id>.jpg`. La carpeta comparte sitio
-- con las imágenes bajadas al aplicar (`<id>.jpg`), que no son caché y no se
-- tocan nunca.
function M.thumbs(files: { CacheFile }?): { CacheFile }
	local out: { CacheFile } = {}
	for _, file in ipairs(files or {}) do
		if type(file) == "table" and type(file.name) == "string" and string.match(file.name, "^thumb%-.+%.jpg$") then
			out[#out + 1] = file
		end
	end
	return out
end

-- Nombre de la miniatura de un item de Wallhaven.
function M.thumb_name(id: any): string?
	if type(id) ~= "string" or id == "" then
		return nil
	end
	if string.find(id, "/", 1, true) or string.find(id, "..", 1, true) then
		return nil
	end
	return "thumb-" .. id .. ".jpg"
end

-- Los nombres que la vista está usando: una miniatura por item de la página.
function M.keep_names(items: { any }?): { [string]: boolean }
	local out: { [string]: boolean } = {}
	for _, item in ipairs(items or {}) do
		if type(item) == "table" then
			local name = M.thumb_name(item.id)
			if name then
				out[name] = true
			end
		end
	end
	return out
end

-- Miniatura del wallpaper aplicado. El store guarda `last = { id, output }`:
-- el id es el del item aplicado y su miniatura se busca por nombre. Como la
-- carpeta es de Wallhaven, un id de otra fuente no tiene miniatura ahí: el
-- nombre no aparece en el listado y no hay nada que proteger.
function M.applied_thumb(last: any): string?
	if type(last) ~= "table" then
		return nil
	end
	return M.thumb_name(last.id)
end

-- Los nombres que no se borran nunca: la miniatura del wallpaper aplicado, si
-- todavía está en el caché. Va aparte de `keep` porque el aplicado puede ya
-- no estar en la página y, aun así, su miniatura no se toca.
function M.protect_names(last: any, files: { CacheFile }?): { [string]: boolean }
	local out: { [string]: boolean } = {}
	local name = M.applied_thumb(last)
	if not name then
		return out
	end
	for _, file in ipairs(files or {}) do
		if type(file) == "table" and file.name == name then
			out[name] = true
			break
		end
	end
	return out
end

-- Qué borrar. `keep` son los nombres que la vista está usando (se borran los
-- huérfanos primero) y `protect` los que no se borran nunca (la miniatura
-- del wallpaper aplicado).
--
-- Fase A: los huérfanos, del más viejo al más nuevo, hasta llegar al 80 %
-- del tope. Fase B: si todavía se pasa el objetivo, se sigue con los más
-- viejos aunque estén en `keep`; lo protegido no se toca, nunca se borra el
-- último `keep` que queda (si había, siguen siendo necesarios) y el
-- conjunto de archivos nunca queda vacío.
function M.evictions(
	files: { CacheFile }?,
	limit_mb: number?,
	keep: { [string]: boolean }?,
	protect: { [string]: boolean }?
): { string }
	local out: { string } = {}
	local limit = limit_mb
	if type(limit) ~= "number" or limit <= 0 then
		return out
	end
	local lista = files or {}
	local keep_set = keep or {}
	local protect_set = protect or {}

	-- Copia ordenada por antigüedad (mtime asc); a igual mtime, por nombre,
	-- para que el resultado sea el mismo siempre.
	local sorted: { CacheFile } = {}
	for _, file in ipairs(lista) do
		if type(file) == "table" and type(file.name) == "string" and file.name ~= "" then
			sorted[#sorted + 1] = {
				name = file.name,
				size = tonumber(file.size) or 0,
				mtime = tonumber(file.mtime) or 0,
			}
		end
	end
	table.sort(sorted, function(a, b)
		if a.mtime == b.mtime then
			return a.name < b.name
		end
		return a.mtime < b.mtime
	end)

	local total = 0
	for _, file in ipairs(sorted) do
		total = total + file.size
	end
	local max_bytes = limit * MB
	if total <= max_bytes then
		return out
	end
	local target = max_bytes * M.HYSTERESIS

	local done: { [string]: boolean } = {}

	-- Cuántos archivos quedan sin borrar.
	local function remaining(): number
		local count = 0
		for _, file in ipairs(sorted) do
			if not done[file.name] then
				count = count + 1
			end
		end
		return count
	end

	-- Cuántos `keep` quedan sin borrar.
	local function keep_left(): number
		local count = 0
		for _, file in ipairs(sorted) do
			if keep_set[file.name] and not done[file.name] then
				count = count + 1
			end
		end
		return count
	end

	local function drop(file: CacheFile)
		done[file.name] = true
		out[#out + 1] = file.name
		total = total - file.size
	end

	-- Fase A: los huérfanos, del más viejo al más nuevo.
	for _, file in ipairs(sorted) do
		if total <= target then
			break
		end
		if not keep_set[file.name] and not protect_set[file.name] then
			drop(file)
		end
	end

	-- Fase B: todavía por encima del objetivo, se sigue con los más viejos
	-- aunque estén en `keep`.
	for _, file in ipairs(sorted) do
		if total <= target then
			break
		end
		if not done[file.name] and not protect_set[file.name] then
			if remaining() <= 1 then
				break
			end
			if keep_set[file.name] and keep_left() <= 1 then
				break
			end
			drop(file)
		end
	end

	return out
end

-- Listado de la carpeta de miniaturas.
function M.command(dir: string): string
	return "ls -l --time-style=+%s " .. quote(dir) .. " 2>/dev/null || true"
end

-- Borrado de las miniaturas elegidas: `rm -f` con las rutas citadas. Los
-- nombres con `/` o `..` se descartan: el comando nunca sale de la carpeta.
function M.rm_command(dir: string, names: { string }?): string
	local out: { string } = {}
	for _, name in ipairs(names or {}) do
		if type(name) == "string" and name ~= "" and not string.find(name, "/", 1, true) and not string.find(name, "..", 1, true) then
			out[#out + 1] = quote(dir .. "/" .. name)
		end
	end
	if #out == 0 then
		return ""
	end
	return "rm -f " .. table.concat(out, " ")
end

return M
