--!strict
-- Ciclo de wallpapers: qué toca ahora y cuándo.
--
-- Puro a propósito: la decisión (orden, índice, vencimiento) no toca el host,
-- así se puede probar sola. El service sólo aplica lo que devuelve `next` y
-- agenda `nextAt` con `interval_ms`.

local M = {}

M.DEFAULT_MINUTES = 15
M.MIN_MINUTES = 1
M.MAX_MINUTES = 1440

-- "random" es lo único distinto de secuencial; cualquier otra cosa secuencia.
function M.order(value: any): string
	return (value == "random") and "random" or "sequential"
end

-- Minutos enteros dentro de rango; lo que no sea número cae al fallback.
function M.minutes(value: any, fallback: number?): number
	local n = tonumber(value) or fallback or M.DEFAULT_MINUTES
	if n ~= n or n == math.huge or n == -math.huge then
		n = fallback or M.DEFAULT_MINUTES
	end
	n = math.floor(n :: number)
	if n < M.MIN_MINUTES then
		return M.MIN_MINUTES
	end
	if n > M.MAX_MINUTES then
		return M.MAX_MINUTES
	end
	return n
end

-- Ids limpios: strings no vacíos, sin repetir, en el orden pedido. Un mismo
-- fondo dos veces seguidas es un turno de más en el ciclo.
function M.sanitize_ids(ids: any): { string }
	local out: { string } = {}
	if type(ids) ~= "table" then
		return out
	end
	local seen: { [string]: boolean } = {}
	for _, id in ipairs(ids) do
		if type(id) == "string" and id ~= "" and not seen[id] then
			seen[id] = true
			out[#out + 1] = id
		end
	end
	return out
end

function M.interval_ms(minutes: any): number
	return M.minutes(minutes) * 60000
end

-- Siguiente id del ciclo. `rng(n)` inyectable para los specs (math.random por
-- defecto) y devuelve también el índice nuevo: secuencial avanza, aleatorio lo
-- deja donde estaba para que apagar/encender no salte de lugar.
function M.next(ids: { string }, index: number, order: string, rng: ((number) -> number)?): (string?, number)
	local count = #ids
	if count == 0 then
		return nil, 0
	end
	if M.order(order) == "random" then
		local pick = (rng or math.random)(count)
		if type(pick) ~= "number" or pick ~= pick then
			pick = 1
		end
		pick = math.floor(pick)
		if pick < 1 then
			pick = 1
		elseif pick > count then
			pick = count
		end
		return ids[pick], index
	end
	local next_index = (index % count) + 1
	return ids[next_index], next_index
end

-- ¿Venció el turno? `nextAt` arranca en 0: el primer tick aplica enseguida.
function M.due(now: number, next_at: number): boolean
	return now >= next_at
end

-- El bloque `cycle` de `wes_status`: lo que dibuja el widget.
function M.status(cycle: any): { active: boolean, minutes: number, order: string, count: number }
	local c = type(cycle) == "table" and cycle or {}
	return {
		active = c.active == true,
		minutes = M.minutes(c.minutes),
		order = M.order(c.order),
		count = type(c.ids) == "table" and #c.ids or 0,
	}
end

return M
