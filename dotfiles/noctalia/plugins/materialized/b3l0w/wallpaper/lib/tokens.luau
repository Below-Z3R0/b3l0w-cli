--!strict
-- Escala única de la UI. Si un número no está acá, no va en un panel.
--
-- Un solo lugar para espacios, radios, tipografías y alturas de fila: las vistas
-- de F3 componen con estos tokens y así el panel no mezcla 6/8/10 px al azar.

local M = {}

M.space = { none = 0, xs = 4, sm = 6, md = 8, lg = 12, xl = 16, xxl = 24 }
M.radius = { sm = 6, md = 8, lg = 12, xl = 16, pill = 999 }
M.font = { micro = 10, small = 11, body = 12, label = 13, title = 16, hero = 20, display = 24 }
M.control = { sm = "sm", md = "md", lg = "lg" }
M.row = { compact = 48, cozy = 56, comfortable = 64 }
M.icon = { xs = 12, sm = 14, md = 18, lg = 20, xl = 24 }
M.layout = {
	-- Coincide con panel_size.PAD_H: el cromo del panel y el relleno de la raíz
	-- tienen que ser el mismo número o la geometría del ancho no cierra.
	panelPadding = 16,
	gap = 12,
	sectionGap = 10,
	sidebar = 190,
	sidebarItem = 176,
	floatScroll = 560,
	-- Anchos de los controles de Opciones: slider de una fila, slider corto y
	-- select compacto. Si un control pide otro ancho, va acá.
	slider = 240,
	slider_sm = 200,
	select = 96,
	-- Alto del estado vacío: no reserva el alto de una grilla llena.
	empty = 180,
	-- Miniatura 16:9 del carrusel y la grilla. Sin consumidores hoy: la relación
	-- que manda es panel_size.CARD_RATIO (9/16); estos dos sólo la documentan.
	tile = 144,
	tileHeight = 81,
}

-- Espacio por nombre con fallback a `md`: un token inexistente no rompe el árbol.
function M.gap(key: string?): number
	return M.space[key or "md"] or M.space.md
end

return M
