--!strict
-- Identidad y claves de estado en un solo lugar.
--
-- El panel, el widget y el service hablan por `noctalia.state`: esas claves son
-- un contrato entre entries y no pueden escribirse a mano en tres archivos.
-- Los prefijos `wes_` se conservan porque son los que ya usa el plugin vivo.

local M = {
	id = "b3l0w/wallpaper",
	base_panel = "b3l0w/wallpaper:panel",
	-- Publicado por el service.
	status = "wes_status",
	catalog = "wes_catalog",
	store = "wes_store",
	nav = "wes_nav",
	screen = "wes_screen",
	-- Publicado por el panel y consumido por el service.
	request = "wes_request",
	-- Qué entry de panel abrir (lo publica el service para el widget).
	panel_entry = "panel_entry",
}

return M
