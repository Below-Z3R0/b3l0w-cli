--!strict
-- Preferencias del plugin. `getConfig` devuelve nil cuando el usuario nunca
-- toco el ajuste: cada lector replica el default del manifest.

local M = {}

-- `show_status` default true: comparar contra `false` (no `~= nil`) para que
-- un nil caiga en el default y no invierta el setting.
function M.showStatus(): boolean
	return noctalia.getConfig("show_status") ~= false
end

return M
