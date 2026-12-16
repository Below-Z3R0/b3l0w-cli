--!strict
-- Identidad y claves de estado del plugin en un solo lugar.
--
-- El panel, el widget, el mini y el service se hablan por `noctalia.state`:
-- esas claves son un contrato entre entries y no pueden escribirse a mano en
-- cuatro archivos. Los ids de panel son los que declara el manifest.

local M = {}

M.plugin = "b3l0w/ytmusic"

-- Claves de estado: el prefijo y el sufijo no se tocan (el service vivo las
-- publica con estos nombres).
M.state = { home = "b3l0w_ytmusic_home", charts = "b3l0w_ytmusic_charts", search = "b3l0w_ytmusic_search", queue = "b3l0w_ytmusic_queue", player = "b3l0w_ytmusic_player", status = "b3l0w_ytmusic_status", request = "b3l0w_ytmusic_request", screen = "b3l0w_ytmusic_screen" }

-- Ids de las entries de panel (ver `[[panel]]` en plugin.toml).
M.panel = { panel = "panel", float = "float", full = "full", mini = "mini" }

-- El id completo de una entry: "b3l0w/ytmusic:panel".
function M.entry(name: string): string
	return M.plugin .. ":" .. name
end

return M
