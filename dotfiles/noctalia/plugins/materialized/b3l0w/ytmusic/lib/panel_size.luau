--!strict
-- Geometría del panel: pura. No lee el store ni toca la UI.
--
-- Los anchos y los altos salen del manifest (plugin.toml): 740/1160/380 de
-- ancho y 680/840/460 de max_height. El cromo (lo que no es contenido) se
-- calcula por partes: si la estimación queda corta, la última fila queda
-- tapada; si sobra, queda un hueco vacío abajo, que es el fallo menos grave.
--
-- El panel "full" no tiene tamaño propio (width/height = "fill"): su
-- geometría sale del área de trabajo. Ahí el sidebar (200) es ANCHO y lo
-- descuenta contentWidth; la playerbar (96) es ALTO y lo descuenta
-- bodyHeight. La columna del sidebar no se resta del alto: el cuerpo ocupa
-- la pantalla entera al lado del sidebar.

local tokens = require("./tokens.luau")

local M = {}

-- Del manifest: [[panel]] width de cada entry.
M.WIDTH = { compact = 740, float = 1160, mini = 380 }

-- Del manifest: [[panel]] max_height de cada entry.
M.MAX_HEIGHT = { compact = 680, float = 840, mini = 460 }

-- "full" no declara tamaño: lo da el área de trabajo.
M.FILL = 0

-- El pie de paginación y el gap de la lista del feed.
M.FOOTER = 40
M.FEED_GAP = 6

-- El panel full no cubre el monitor: el host deja ~10 px por lado y la
-- ventana flotante reserva ~30 px de sombra. Sin estos dos, la playerbar
-- queda debajo del borde.
M.PANEL_MARGIN = 10
M.BODY_SLACK = 30

-- El ancho interno: la superficie menos el padding que ya inseta el host.
function M.inner(mode: string): number
	return math.max(0, M.width(mode) - tokens.layout.panelPadding * 2)
end

-- Un número finito, o el default si viene roto (NaN, ±inf, nil).
local function finite(value: any, fallback: number): number
	local n = tonumber(value)
	if n == nil or n ~= n or n == math.huge or n == -math.huge then
		return fallback
	end
	return n
end

-- El ancho de la superficie del panel.
function M.width(mode: string): number
	return M.WIDTH[mode] or M.FILL
end

-- El alto máximo del panel (0 = sin tope, lo decide el área de trabajo).
function M.maxHeight(mode: string): number
	return M.MAX_HEIGHT[mode] or M.FILL
end

-- El alto del cromo: lo que ocupa la superficie sin contenido.
function M.chrome(mode: string): number
	local layout = tokens.layout
	if mode == "mini" then
		return layout.panelPadding + layout.header
	end
	-- cabecera + pestañas + controles + padding + los gaps entre los cuatro
	return layout.header + layout.tabs + layout.controls + layout.panelPadding + layout.gap * 3
end

-- El alto útil del cuerpo: el área de trabajo menos el cromo.
function M.bodyHeight(mode: string, workH: number): number
	local layout = tokens.layout
	local available = finite(workH, 0)
	local ceiling = M.maxHeight(mode)
	if ceiling > 0 and available > ceiling then
		available = ceiling
	end
	if mode == "full" then
		-- Pantalla completa: la playerbar va abajo, el padding a los bordes,
		-- la cabecera arriba, el margen del host y la sombra del flotante.
		return math.max(0, available - layout.playerbar - M.PANEL_MARGIN * 2 - layout.header - layout.gap - M.BODY_SLACK)
	end
	return math.max(0, available - M.chrome(mode))
end

-- El alto de la fila principal del full; la playerbar va debajo.
function M.mainHeight(mode: string, workH: number): number
	local layout = tokens.layout
	local available = finite(workH, 0)
	if mode == "full" then
		return math.max(0, available - layout.playerbar - M.PANEL_MARGIN * 2)
	end
	return math.max(0, M.bodyHeight(mode, available))
end

-- El alto de la lista: el cuerpo menos el pie de paginación y su gap.
function M.feedHeight(mode: string, workH: number): number
	return math.max(0, M.bodyHeight(mode, workH) - M.FOOTER - M.FEED_GAP)
end

-- El alto de una fila según la densidad.
function M.rowHeight(density: string): number
	return tokens.row[density] or tokens.row.cozy
end

-- El alto de la lista: es el alto de la lista paginada.
function M.listHeight(mode: string, workH: number): number
	return M.feedHeight(mode, workH)
end

-- Cuántas filas entran en la lista.
function M.pageSize(mode: string, density: string, workH: number): number
	local layout = tokens.layout
	local height = M.listHeight(mode, workH)
	local step = M.rowHeight(density) + M.FEED_GAP
	if step <= 0 then
		return 3
	end
	return math.max(3, math.floor((height + M.FEED_GAP) / step))
end

-- El ancho útil del contenido. En "full" lo da el área de trabajo menos la
-- columna del sidebar y los dos paddings del layout.
function M.contentWidth(mode: string, workW: number?): number
	local layout = tokens.layout
	if mode == "full" then
		return math.max(0, finite(workW, 0) - layout.sidebar - layout.panelPadding * 2 - layout.gap)
	end
	return M.inner(mode)
end

return M
