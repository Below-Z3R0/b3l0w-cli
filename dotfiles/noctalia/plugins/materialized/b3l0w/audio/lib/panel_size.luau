--!strict
-- Geometría pura del panel: anchos, altos y viewport.
--
-- NO depende de `noctalia`: esta tabla se puede testear sin host y es la
-- única fuente de las medidas de la ventana. Los números que llegan de la UI
-- o del estado se sanean ANTES de dividir o redondear: NaN y ±inf caen al
-- mínimo, así una medida rota no rompe el layout.

local tokens = require("./tokens.luau")

local M = {}

-- ── medidas de la ventana ────────────────────────────────────────────

-- El ancho lo declara el manifest (el host es dueño del tamaño), pero el
-- layout lo necesita para calcular el ancho del cuerpo.
M.COMPACT_W = 640
M.FLOAT_W = 1120

-- El alto máximo de cada modo: el manifest lo recorta, esto es el tope real.
M.COMPACT_MAX_H = 720
M.FLOAT_MAX_H = 820

-- Padding horizontal del panel.
M.PAD_H = 12

-- Margen que se le deja al cuerpo: la barra del shell y la sombra de la
-- ventana flotante no las reporta el host y el contenido se salía abajo.
M.BODY_SLACK = 24

-- Ancho de la sidebar del flotante.
M.SIDEBAR_W = 190

-- El cromo de la ventana: cabecera, pestañas y pie.
M.HEADER_H = 40
M.TABS_H = 36
M.FOOTER_H = 28

-- La card de dispositivo: bloque base (nombre, descripción) más el slider.
M.CARD_BASE = 64

-- ── saneamiento ──────────────────────────────────────────────────────

-- Un número que puede venir roto. NaN, ±inf y no-números caen al mínimo.
local function sane(value: any, minimum: number): number
	local n = tonumber(value)
	if n == nil then
		return minimum
	end
	if n ~= n then
		return minimum
	end
	if n == math.huge or n == -math.huge then
		return minimum
	end
	if n < minimum then
		return minimum
	end
	return n
end

-- ── ancho y alto ─────────────────────────────────────────────────────

-- El ancho del panel según el modo.
function M.width(mode: string): number
	if mode == "float" then
		return M.FLOAT_W
	end
	return M.COMPACT_W
end

-- El alto máximo del panel según el modo.
function M.maxHeight(mode: string): number
	if mode == "float" then
		return M.FLOAT_MAX_H
	end
	return M.COMPACT_MAX_H
end

-- El alto del cromo (cabecera + pestañas + pie) del modo.
function M.chrome(mode: string): number
	return M.HEADER_H + M.TABS_H + M.FOOTER_H
end

-- El ancho útil del contenido: el ancho total menos el padding horizontal y,
-- en flotante, menos la sidebar (que vive al lado, no dentro del padding).
function M.contentWidth(mode: string): number
	local total = M.width(mode)
	if mode == "float" then
		total = total - M.SIDEBAR_W
	end
	return math.max(1, total - 2 * M.PAD_H)
end

-- El viewport de un scroll: nunca pasa del límite del modo y nunca baja de 1.
-- `content` es el alto que el contenido quiere; `chrome` el alto que ya se
-- comió la ventana.
function M.viewport(mode: string, chrome: number, content: number): number
	local limit = M.maxHeight(mode) - M.BODY_SLACK - sane(chrome, 0)
	if limit < 1 then
		limit = 1
	end
	local wanted = sane(content, 1)
	if wanted > limit then
		wanted = limit
	end
	if wanted < 1 then
		wanted = 1
	end
	return math.floor(wanted)
end

-- ── la card de dispositivo ───────────────────────────────────────────

-- El alto de la card: base + perfiles + códecs + canales + balance +
-- avanzado, con la densidad que eligió el usuario.
--
-- `opts` acepta: density (string), profiles (n), codecs (n), channels (n),
-- balance (bool) y advanced (bool).
function M.cardHeight(opts: any): number
	local o = type(opts) == "table" and opts or {}
	local d = tokens.densityFor(o.density)
	local total = M.CARD_BASE + d.row
	total = total + sane(o.profiles, 0) * d.row
	total = total + sane(o.codecs, 0) * d.row
	total = total + sane(o.channels, 0) * d.row
	if o.balance == true then
		total = total + d.row
	end
	if o.advanced == true then
		total = total + 2 * d.row
	end
	return total
end

return M
