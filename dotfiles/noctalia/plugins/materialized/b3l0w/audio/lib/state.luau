--!strict
-- La única puerta a `noctalia.state`: publicar, leer, mirar y pedir.
--
-- El nonce se arma con `noctalia.nowMs()` (reloj de pared) y un contador: dos
-- acciones en el mismo milisegundo comparten reloj y el service descartaría
-- la segunda como duplicada si el nonce fuera sólo el reloj.

local keys = require("./keys.luau")

local M = {}

-- Contador de pedidos: desempata dos acciones del mismo milisegundo.
local counter = 0

-- Copia profunda (JSON): el host guarda la referencia que le des, no una foto.
local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local out: any = {}
	for key, item in pairs(value) do
		out[key] = deepCopy(item)
	end
	return out
end

-- El reloj del host. El reloj de CPU del intérprete no sirve: dos llamadas
-- seguidas dan el mismo número y el nonce repetido se pierde como duplicado.
local function nowMs(): number
	local ok, value = pcall(function()
		return noctalia.nowMs()
	end)
	if ok and type(value) == "number" then
		return value
	end
	return 0
end

-- Publica el snapshot: se copia para que el panel no lo mute por referencia.
function M.publish(value: any): any
	local snapshot = deepCopy(value)
	noctalia.state.set(keys.state, snapshot)
	return snapshot
end

-- El snapshot actual (nil si el service todavía no publicó).
function M.get(): any
	return noctalia.state.get(keys.state)
end

-- Mira el snapshot: el watcher recibe el valor nuevo, no hay que re-leer.
function M.watch(handler: (any) -> ()): any
	return noctalia.state.watch(keys.state, handler)
end

-- Pide una acción al service. Devuelve el payload enviado (con el nonce).
function M.send(action: string, extra: any?): any
	counter += 1
	local payload = deepCopy(extra)
	if type(payload) ~= "table" then
		payload = {}
	end
	payload.action = action
	payload.nonce = tostring(nowMs()) .. ":" .. tostring(counter)
	noctalia.state.set(keys.request, payload)
	return payload
end

return M
