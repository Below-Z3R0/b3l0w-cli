--!strict
-- Claves de `noctalia.state` e ids de entrada del plugin.
--
-- Una sola fuente: panel, widget y service comparten estos literales.
-- Antes estaban repetidos en `panel.luau`, `service.luau` y `widget.luau`
-- y cambiar una clave obligaba a tocar tres archivos.

local M = {}

M.id = "b3l0w/kanban"
M.panel = "b3l0w/kanban:panel"
M.float = "b3l0w/kanban:float"

M.status = "b3l0w_kanban_status"
M.board = "b3l0w_kanban_board"
M.meta = "b3l0w_kanban_meta"
M.request = "b3l0w_kanban_request"
M.screen = "b3l0w_kanban_screen"
M.feed = "b3l0w_kanban_feed"
M.prefs = "b3l0w_kanban_prefs"

return M
