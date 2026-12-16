--!strict
-- Nonce compartido por las superficies (panel, mini y widget).
--
-- `noctalia.nowMs()` es reloj de pared: `os.clock()` es tiempo de CPU y no
-- avanza con el panel quieto, así que dos superficies podían emitir el mismo
-- nonce. El tag separa cada superficie y el contador desempata el mismo ms.

local M = {}

function M.next(tag: string, count: number): string
	return tostring(noctalia.nowMs()) .. ":" .. tag .. ":" .. tostring(count)
end

return M
