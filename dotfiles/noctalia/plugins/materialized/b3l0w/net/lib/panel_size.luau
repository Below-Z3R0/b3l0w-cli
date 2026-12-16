--!strict
-- La geometría del panel: ancho, alto y las cuentas que dependen de ellos.
--
-- PURA a propósito: no lee `noctalia`, no usa `ui` y no renderiza. La
-- comparten el panel (para dibujar), el widget (para abrir la entry
-- correcta) y el service, así los tres calculan lo mismo.
--
-- Es el presupuesto de píxeles de la pantalla: cada bloque de la vista pide
-- su alto acá y la lista de pares recibe lo que sobra. El pie nunca se corta
-- porque el viewport es el leftover real, nunca un mínimo impuesto.

local tokens = require("./tokens.luau")

local M = {}

-- Ancho y alto por modo: el host es dueño del tamaño, así que el modo (la
-- entry abierta) define la caja.
M.COMPACT_W = 560
M.FLOAT_W = 1180
M.COMPACT_H = 720
M.FLOAT_H = 880

-- El cromo: lo que se lleva la pantalla antes del cuerpo.
M.HEADER_H = tokens.layout.headerH
M.TABS_H = tokens.layout.tabsH
M.CHIPS_H = tokens.layout.chipsH
M.FOOTER_H = tokens.layout.footerH

-- La geometría de las dos columnas del flotante.
M.COLUMN_GAP = tokens.layout.columnGap
M.COLUMN_HEAD_H = tokens.layout.columnHeadH

-- El gap entre bloques de una columna.
M.GAP = tokens.layout.cardGap

-- Los altos de las piezas del cuerpo del panel.
M.SELF_H = 78
M.SELF_LINE = 72
-- Con un aviso de salud el nodo local necesita una línea más.
M.SELF_H_HEALTH = 96
M.METRIC_H = 54
M.PREFS_HEAD_H = 16
M.PREFS_ROW_H = 22
M.PICKER_ROW_H = 26
M.NC_H = 62
M.NC_H_FLOAT = 86
M.NC_NONE_H = 50
M.NC_RUN_H = 46
M.NC_ERR_H = 52
M.BANNER_H = 50
M.PEERS_HEAD_H = tokens.layout.peersHeadH

-- Las piezas de Sunshine: en el flotante la columna es más alta y aprovecha
-- el espacio con más detalle por card.
M.SUN_UNIT_H = 124
M.SUN_UNIT_H_FLOAT = 132
M.SUN_FIX_H = 80
M.SUN_PORTS_H = 120
M.SUN_PORTS_H_FLOAT = 132
M.SUN_ENCODER_H = 96
M.SUN_ENCODER_H_FLOAT = 104
M.SUN_SESSION_H = 72
M.SUN_SESSION_H_FLOAT = 84
M.SUN_CONFIG_H = 96
M.SUN_CONFIG_H_FLOAT = 112

-- Una línea de texto chico: el alto de una etiqueta de 10 pt.
M.LINE_H = 16

-- El viewport mínimo de la lista de pares: por debajo de esto no es una
-- lista, es un incongruo. Si el resto no entra, se saca el banner.
M.MIN_VIEWPORT = 96

-- La densidad cambia el alto de la fila del par y los gaps de la lista.
M.PEER_ROW_H = { compact = 26, cozy = 30, comfortable = 34 }
M.PEER_GAP = { compact = 4, cozy = 6, comfortable = 8 }
M.PEER_CARD_GAP = { compact = 2, cozy = 3, comfortable = 4 }

-- El ancho del panel según el modo.
function M.width(mode: string): number
	return if mode == "float" then M.FLOAT_W else M.COMPACT_W
end

-- El alto del panel según el modo.
function M.height(mode: string): number
	return if mode == "float" then M.FLOAT_H else M.COMPACT_H
end

-- El ancho útil: el host recorta 12 px del ancho pedido.
function M.inner(mode: string): number
	return M.width(mode) - 2 * tokens.layout.hostInset
end

-- El ancho del contenido: la raíz del panel tiene 6 px de padding por lado.
function M.contentWidth(mode: string): number
	return M.inner(mode) - 2 * tokens.layout.panelPadding
end

-- El ancho de una columna del cuerpo: el compacto usa todo el contenido; el
-- flotante lo parte en dos columnas iguales con un gap en el medio.
--
-- Compacto: 560 - 24 (recorte del host) - 12 (padding) = 524.
-- Flotante: (1180 - 24 - 12 - 12) / 2 = 566 por columna.
function M.columnWidth(mode: string): number
	if mode == "float" then
		return math.floor((M.inner(mode) - 2 * tokens.layout.panelPadding - M.COLUMN_GAP) / 2)
	end
	return M.contentWidth(mode)
end

-- El ancho que usa una vista: la columna donde se dibuja.
function M.viewWidth(mode: string): number
	return M.columnWidth(mode)
end

-- El ancho de una métrica en una fila de N: el ancho disponible menos los
-- gaps, repartido en partes iguales (nunca `flexGrow`).
function M.metricWidth(width: number, count: number): number
	if count <= 0 then
		return width
	end
	local gaps = (count - 1) * tokens.space.sm
	return math.floor((width - gaps) / count)
end

-- El cromo del modo: el compacto gasta la fila de tabs; el flotante, la de
-- chips (el flotante no lleva tabs: son dos columnas).
function M.chromeHeight(mode: string): number
	if mode == "float" then
		return M.HEADER_H + M.CHIPS_H + M.FOOTER_H
	end
	return M.HEADER_H + M.TABS_H + M.FOOTER_H
end

-- El alto del cuerpo: el panel menos el cromo, el padding de la raíz y los
-- tres gaps de la página (header/tabs/cuerpo/footer).
function M.bodyHeight(mode: string): number
	return M.height(mode) - M.chromeHeight(mode) - 2 * tokens.layout.panelPadding - 3 * tokens.layout.gap
end

-- El alto que puede usar una vista: en el compacto es todo el cuerpo; en el
-- flotante es el cuerpo menos el título de la columna y su gap.
function M.viewHeight(mode: string): number
	if mode == "float" then
		return M.bodyHeight(mode) - M.COLUMN_HEAD_H - tokens.layout.gap
	end
	return M.bodyHeight(mode)
end

-- El ancho del estado del header: el contenido menos el título, las acciones
-- y los gaps. Nunca elipsis de 48 caracteres: el estado dice lo que dice.
function M.headerStatusWidth(mode: string): number
	local reserved = tokens.layout.headerTitleW + tokens.layout.headerActionsW + 3 * tokens.space.sm
	return math.max(120, M.contentWidth(mode) - reserved)
end

-- El alto de la card de netcheck: 0 si no se dibuja. El compacto muestra el
-- resumen de dos líneas; el flotante agrega la lista de DERP.
function M.netcheckHeight(kind: string, mode: string?): number
	if kind == "running" then
		return M.NC_RUN_H
	elseif kind == "error" then
		return M.NC_ERR_H
	elseif kind == "report" then
		return if mode == "float" then M.NC_H_FLOAT else M.NC_H
	elseif kind == "none" then
		return M.NC_NONE_H
	end
	return 0
end

-- El alto del banner de relay: 0 si no hay banner.
function M.bannerHeight(visible: boolean): number
	return if visible then M.BANNER_H else 0
end

-- El alto de la card del nodo local: una línea más si hay avisos de salud.
function M.selfHeight(withHealth: boolean?): number
	return if withHealth == true then M.SELF_H_HEALTH else M.SELF_H
end

-- El alto de una métrica.
function M.metricHeight(): number
	return M.METRIC_H
end

-- El alto del bloque de preferencias: cabecera + una fila por ajuste.
-- `rows` son los ajustes y `picker` los botones del selector de salida.
function M.prefsHeight(rows: number?, picker: number?): number
	local count = rows or 4
	local extra = picker or 0
	local gaps = count + extra
	return M.PREFS_HEAD_H
		+ count * M.PREFS_ROW_H
		+ extra * M.PICKER_ROW_H
		+ gaps * tokens.layout.gap
		+ 2 * tokens.layout.cardPaddingV
end

-- El alto de la fila principal de un par: la densidad lo cambia.
function M.peerRowHeight(density: string?): number
	return M.PEER_ROW_H[density or "cozy"] or M.PEER_ROW_H.cozy
end

-- El alto de la card de un par: la fila + dos líneas + gaps + padding.
function M.peerHeight(density: string?): number
	return M.peerRowHeight(density) + 2 * M.LINE_H + 2 * M.peerCardGap(density) + 2 * tokens.layout.cardPaddingV
end

-- El gap entre filas de la lista de pares: la densidad también lo cambia.
function M.peerGap(density: string?): number
	return M.PEER_GAP[density or "cozy"] or M.PEER_GAP.cozy
end

-- El gap interno de la card de un par.
function M.peerCardGap(density: string?): number
	return M.PEER_CARD_GAP[density or "cozy"] or M.PEER_CARD_GAP.cozy
end

-- El alto del contenido de la lista de pares.
function M.peersContent(count: number, density: string?): number
	local peerH = M.peerHeight(density)
	local gap = M.peerGap(density)
	local rows = if count ~= count or count < 0 then 0 else math.floor(count)
	if rows <= 0 then
		return 0
	end
	return rows * peerH + (rows - 1) * gap
end

-- Los altos de las cards de Sunshine según el modo.
function M.sunUnitHeight(mode: string?): number
	return if mode == "float" then M.SUN_UNIT_H_FLOAT else M.SUN_UNIT_H
end

function M.sunPortsHeight(mode: string?): number
	return if mode == "float" then M.SUN_PORTS_H_FLOAT else M.SUN_PORTS_H
end

function M.sunEncoderHeight(mode: string?): number
	return if mode == "float" then M.SUN_ENCODER_H_FLOAT else M.SUN_ENCODER_H
end

function M.sunSessionHeight(mode: string?): number
	return if mode == "float" then M.SUN_SESSION_H_FLOAT else M.SUN_SESSION_H
end

-- El alto de la card de config: crece con los avisos que muestra.
function M.sunConfigHeight(warnings: number?, mode: string?): number
	local base = if mode == "float" then M.SUN_CONFIG_H_FLOAT else M.SUN_CONFIG_H
	local extra = math.max(0, (warnings or 0) - 3) * M.LINE_H
	return base + extra
end

-- Cuánto queda de un cuerpo después de los bloques que ya se dibujaron.
function M.remaining(height: number, used: number, gaps: number?): number
	local count = gaps or 0
	return math.max(0, height - used - count * M.GAP)
end

-- Un número que viene de la UI o del estado: NaN e infinitos caen al
-- mínimo, y el resto queda acotado.
function M.clampNumber(value: number, min: number, max: number?): number
	if value ~= value or value == math.huge or value == -math.huge then
		return min
	end
	if max ~= nil and value > max then
		return max
	end
	if value < min then
		return min
	end
	return value
end

return M
