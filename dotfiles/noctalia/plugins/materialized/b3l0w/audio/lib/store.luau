--!strict
-- Persistencia JSON en el directorio propio del plugin, con escritura diferida:
-- los services guardan en cada acción y sin esto cada cambio toca el disco.

local M = {}

-- La versión del snapshot persistido. El service la compara al leer: un
-- archivo de otra versión se ignora en vez de可比arse con un shape nuevo.
M.SNAPSHOT_VERSION = 1

-- pluginDataDir() puede fallar y devolver nil,err: sin el guard el service
-- muere en la primera escritura.
local function path_for(file: string): string?
	local dir = noctalia.pluginDataDir()
	if type(dir) ~= "string" or dir == "" then
		return nil
	end
	return dir .. "/" .. file
end

function M.load(file: string): any
	local path = path_for(file)
	if path == nil then
		return nil
	end
	local contenido = noctalia.readFile(path)
	if type(contenido) ~= "string" or contenido == "" then
		return nil
	end
	local decoded = noctalia.json.decode(contenido)
	return if type(decoded) == "table" then decoded else nil
end

function M.save(file: string, value: any): boolean
	local path = path_for(file)
	if path == nil then
		return false
	end
	local ok = noctalia.writeFile(path, noctalia.json.encode(value))
	return ok ~= false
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

-- ── el shape persistido ──────────────────────────────────────────────

-- El snapshot con sus valores por defecto: el shape que el service guarda.
function M.defaults(): any
	return {
		version = M.SNAPSHOT_VERSION,
		sinks = {},
		sources = {},
		defaultSinkName = "",
		defaultSourceName = "",
		at = 0,
	}
end

-- Trae un snapshot viejo (o roto) al shape actual. Devuelve SIEMPRE el
-- mismo shape que `defaults()`: una clave que falta se rellena con su
-- default y una que no existe se descarta.
function M.migrate(data: any): any
	local out = M.defaults()
	if type(data) ~= "table" then
		return out
	end
	if type(data.version) == "number" then
		out.version = data.version
	end
	if type(data.sinks) == "table" then
		out.sinks = M.copy(data.sinks)
	end
	if type(data.sources) == "table" then
		out.sources = M.copy(data.sources)
	end
	if type(data.defaultSinkName) == "string" then
		out.defaultSinkName = data.defaultSinkName
	end
	if type(data.defaultSourceName) == "string" then
		out.defaultSourceName = data.defaultSourceName
	end
	local at = tonumber(data.at)
	if at ~= nil then
		out.at = at
	end
	return out
end

return M
