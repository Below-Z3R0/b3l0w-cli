--!strict
-- Cache de snapshots por superficie y el único camino de escritura del panel.
--
-- El service es dueño de los datos: acá sólo se leen y se cachean para que un
-- render no repita `noctalia.state.get` por cada card. `send` publica un
-- request con un nonce monotónico por superficie.

local M = {}

local cache: { [string]: any } = {}

-- El nonce necesita un contador propio: `tonumber` del nonce anterior no
-- sirve ("reloj:contador") y `os.clock` es tiempo de CPU, no de pared.
local counters: { [string]: number } = {}

-- Una superficie nunca ve nil: el render indexa el resultado sin guardas.
local function table_of(value: any): any
	if type(value) == "table" then
		return value
	end
	return {}
end

-- El snapshot cacheado de una clave, o el que publica el service.
function M.get(key: string): any
	local value = cache[key]
	if value == nil then
		value = table_of(noctalia.state.get(key))
		cache[key] = value
	end
	return value
end

-- Refresca de una sola vez las claves que abre un entry: el panel se
-- instancia al abrir, así que un cambio previo no existe para ningún watcher.
function M.seed(list: { string }): ()
	if type(list) ~= "table" then
		return
	end
	for _, key in ipairs(list) do
		cache[key] = table_of(noctalia.state.get(key))
	end
end

-- Escucha una clave y deja el cache al día antes de avisar.
function M.watch(key: string, fn: (any) -> ()): ()
	noctalia.state.watch(key, function(value: any)
		cache[key] = table_of(value)
		fn(value)
	end)
end

-- Publica un request: acción explícita y nonce "reloj:contador".
function M.send(request_key: string, action: string, payload: any): any
	counters[request_key] = (counters[request_key] or 0) + 1
	local request = table_of(payload)
	request.action = action
	request.nonce = tostring(noctalia.nowMs()) .. ":" .. tostring(counters[request_key])
	noctalia.state.set(request_key, request)
	return request
end

return M
