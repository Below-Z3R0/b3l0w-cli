--!strict
-- Persistencia JSON en el directorio propio del plugin, con escritura diferida:
-- los services guardan en cada acción y sin esto cada cambio toca el disco.

local M = {}

-- pluginDataDir() puede fallar y devolver nil,err: sin el guard el service
-- muere en la primera escritura.
local function path_for(file: string): string?
	local dir = noctalia.pluginDataDir()
	if type(dir) ~= "string" or dir == "" then
		return nil
	end
	return dir .. "/" .. file
end

-- Carga un JSON del directorio del plugin: nil si falta, está vacío o el decode del host lanza.
function M.load(file: string): any
	local path = path_for(file)
	if path == nil then
		return nil
	end
	local contenido = noctalia.readFile(path)
	if type(contenido) ~= "string" or contenido == "" then
		return nil
	end
	local ok, decoded = pcall(function()
		return noctalia.json.decode(contenido)
	end)
	if not ok or type(decoded) ~= "table" then
		return nil
	end
	return decoded
end

-- Guarda un valor como JSON: false si no se pudo codificar o el host no confirmó la escritura.
function M.save(file: string, value: any): boolean
	local path = path_for(file)
	if path == nil then
		return false
	end
	local encoded_ok, encoded = pcall(function()
		return noctalia.json.encode(value)
	end)
	if not encoded_ok or type(encoded) ~= "string" then
		return false
	end
	return noctalia.writeFile(path, encoded) == true
end

-- Copia profunda de tablas simples (JSON). Evita que el panel mute el estado
-- del service por referencia.
function M.copy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for key, item in pairs(value) do
		out[key] = M.copy(item)
	end
	return out
end

-- ── el snapshot versionado ─────────────────────────────────────────────
--
-- El shape del archivo no cambia: `{version, ...datos}`. Lo único que agrega
-- esta capa es la versión explícita, para que un snapshot de otra versión se
-- ignore en vez de romper el panel.

-- Guarda el snapshot con su versión.
function M.saveSnapshot(file: string, version: number, data: any): boolean
	local payload = M.copy(data)
	if type(payload) ~= "table" then
		payload = {}
	end
	payload.version = version
	return M.save(file, payload)
end

-- Lee el snapshot sólo si es de la versión que se pide.
function M.loadSnapshot(file: string, version: number): any
	local data = M.load(file)
	if type(data) ~= "table" then
		return nil
	end
	if data.version ~= version then
		return nil
	end
	return data
end

return M
