--!strict
-- Colores por ROL del tema activo, nunca hex fijo.
--
-- `noctalia.getColor(rol)` devuelve nil para los roles que el tema no define.
-- El error anterior era usar fallbacks oscuros (#1f1f28, #e6e6ea) asumiendo
-- siempre modo oscuro: con el tema en modo claro el texto quedaba blanco
-- sobre blanco y las tarjetas seguían negras mientras la shell cambiaba.
--
-- La solución: derivar el fallback MEZCLANDO los roles que sí existen
-- (surface_container, on_surface), así el color cae bien en cualquier tema,
-- claro u oscuro, y con cualquier paleta comunitaria.
--
-- Segunda capa, la que faltaba: el host resuelve el texto con el rol CRUDO, y
-- la paleta clara del host (Rosé Pine) deja `on_surface_variant` en 3.2:1,
-- `outline` en 2.2:1 y `primary` en 2.1:1 sobre la card: por eso los chips,
-- los toggles y los textos secundarios se lavaban. Acá cada rol de TEXTO se
-- ajusta contra la superficie REAL donde se dibuja hasta pasar el umbral, y
-- el ajuste conserva el tono del tema (mezclando con la tinta para los roles
-- neutros, escalando hacia negro o blanco para los semánticos).
--
-- Los roles de SUPERFICIE (surface, chip, raised, border, accent, selected)
-- NO se ajustan: son rellenos, no texto, y mezclarlos rompería la paleta.

local M = {}

-- ── utilidades de color ────────────────────────────────────────────────

local function hexToRgb(value: string): (number?, number?, number?)
	local hex = string.gsub(value, "#", "")
	if #hex == 3 then
		hex = hex:sub(1, 1) .. hex:sub(1, 1)
			.. hex:sub(2, 2) .. hex:sub(2, 2)
			.. hex:sub(3, 3) .. hex:sub(3, 3)
	end
	if #hex ~= 6 then
		return nil, nil, nil
	end
	local r = tonumber(hex:sub(1, 2), 16)
	local g = tonumber(hex:sub(3, 4), 16)
	local b = tonumber(hex:sub(5, 6), 16)
	if r == nil or g == nil or b == nil then
		return nil, nil, nil
	end
	return r, g, b
end

local function rgbToHex(r: number, g: number, b: number): string
	return string.format("#%02X%02X%02X", r, g, b)
end

-- `t` = 0 devuelve `a`, `t` = 1 devuelve `b`.
local function mix(a: string, b: string, t: number): string
	local ar, ag, ab = hexToRgb(a)
	local br, bg, bb = hexToRgb(b)
	if ar == nil or br == nil then
		return a
	end
	return rgbToHex(
		math.floor(ar + (br - ar) * t + 0.5),
		math.floor(ag + (bg - ag) * t + 0.5),
		math.floor(ab + (bb - ab) * t + 0.5)
	)
end

-- ── resolución de roles ────────────────────────────────────────────────

-- Sólo los roles que el tema define; los demás se derivan.
-- Sin caché: el usuario puede cambiar de tema en runtime y un valor
-- congelado devolvería el color del tema anterior.
local function rol(nombre: string): string?
	local ok, valor = pcall(function()
		return noctalia.getColor(nombre)
	end)
	if ok and type(valor) == "string" and valor ~= "" then
		return valor
	end
	return nil
end

-- La superficie base: la que usa la shell para tarjetas y filas.
local function surfaceBase(): string
	return rol("surface_container") or rol("surface_variant") or rol("surface") or "#F2E9E1"
end

-- El color de texto principal del tema.
local function onSurfaceBase(): string
	return rol("on_surface") or "#575279"
end

-- ── contraste ────────────────────────────────────────────────────────────

-- Los umbrales: 4.5 para texto normal (WCAG AA), 3.5 para el texto terciario
-- (hints y separadores) y 3.0 para un indicador (un punto de estado).
M.CONTRAST_TEXT = 4.5
M.CONTRAST_DIM = 3.5
M.CONTRAST_MARK = 3.0

-- La luminancia relativa de un color (WCAG 2.1).
function M.luminance(color: string): number
	local r, g, b = hexToRgb(color)
	if r == nil or g == nil or b == nil then
		return 0
	end
	local function channel(value: number): number
		if value <= 0.04045 then
			return value / 12.92
		end
		return ((value + 0.055) / 1.055) ^ 2.4
	end
	-- Los canales van de 0 a 255: se normalizan antes de la curva.
	return 0.2126 * channel(r / 255) + 0.7152 * channel(g / 255) + 0.0722 * channel(b / 255)
end

-- El ratio de contraste entre dos colores: 1 = invisible, 21 = máximo.
function M.contrast(fg: string, bg: string): number
	local a, b = M.luminance(fg), M.luminance(bg)
	local high, low = if a >= b then a else b, if a >= b then b else a
	return (high + 0.05) / (low + 0.05)
end

-- Un color legible sobre `bg`: se mezcla hacia las tintas dadas, en orden,
-- hasta pasar el ratio pedido.
--
-- Mezclar con la tinta conserva el TONO de los roles neutros (variante,
-- outline) que son casi del mismo color que la tinta; y la jerarquía se
-- respeta porque `dim` recibe primero la tinta secundaria y sólo la tinta
-- principal si con la otra no alcanza.
--
-- La memoización es por color de entrada: si cambia la paleta, cambian las
-- claves y los valores se recalculan (no queda cacheado el tema viejo).
local legibleCache: { [string]: string } = {}

-- La mezcla más apagada que pasa el umbral: se barre la mezcla en pasos
-- finos y se queda con el primero que cumple. El paso fijo del 4 % se trababa
-- con el redondeo entero (el color dejaba de cambiar) y el texto quedaba
-- 0.11 por debajo del 4.5 que el módulo promete.
local MIX_STEPS = 64

local function solveMix(color: string, ink: string, bg: string, min: number): string
	for step = 1, MIX_STEPS do
		local candidate = mix(color, ink, step / MIX_STEPS)
		if M.contrast(candidate, bg) >= min then
			return candidate
		end
	end
	-- Ni en la tinta pura se llega: se usa la tinta (es el mejor esfuerzo).
	return ink
end

function M.legible(color: string, bg: string, min: number, inks: { string }?): string
	local paleta = inks or { rol("on_surface") or onSurfaceBase() }
	local key = color .. "|" .. bg .. "|" .. tostring(min)
	for _, ink in ipairs(paleta) do
		key = key .. "|" .. ink
	end
	local cached = legibleCache[key]
	if cached ~= nil then
		return cached
	end
	local result = color
	if M.contrast(color, bg) < min then
		-- Cada tinta es un intento: se mezcla hacia ella lo justo para pasar
		-- el umbral y, si con esa tinta no alcanza, se sigue desde ahí con la
		-- siguiente. El resultado conserva el orden de la jerarquía porque el
		-- umbral decide dónde para.
		for _, ink in ipairs(paleta) do
			result = solveMix(result, ink, bg, min)
			if M.contrast(result, bg) >= min then
				break
			end
		end
	end
	legibleCache[key] = result
	return result
end

-- Un color semántico legible sobre `bg`: se escala hacia negro (fondo claro)
-- o hacia blanco (fondo oscuro) hasta pasar el ratio. Escalar conserva el
-- TONO del rol: mezclar con la tinta lo volvería un gris más, y un chip
-- "online" tiene que seguir pareciendo verde.
local shadeCache: { [string]: string } = {}

function M.shade(color: string, bg: string, min: number): string
	local key = color .. "|" .. bg .. "|" .. tostring(min)
	local cached = shadeCache[key]
	if cached ~= nil then
		return cached
	end
	local r, g, b = hexToRgb(color)
	local result = color
	if r == nil then
		shadeCache[key] = result
		return result
	end
	-- Si el rol crudo ya pasa el umbral se queda crudo: el color de la
	-- paleta es el que el usuario reconoce (y el que el spec exige).
	if M.contrast(color, bg) >= min then
		shadeCache[key] = color
		return color
	end
	if M.luminance(bg) > 0.5 then
		-- Fondo claro: el color tiene que oscurecerse.
		for step = 1, 50 do
			local k = 1 - (step * 0.02)
			result = rgbToHex(
				math.floor(r * k + 0.5),
				math.floor(g * k + 0.5),
				math.floor(b * k + 0.5)
			)
			if M.contrast(result, bg) >= min then
				break
			end
		end
	else
		-- Fondo oscuro: el color tiene que aclararse.
		for step = 1, 50 do
			local k = step * 0.02
			result = rgbToHex(
				math.floor(r + (255 - r) * k + 0.5),
				math.floor(g + (255 - g) * k + 0.5),
				math.floor(b + (255 - b) * k + 0.5)
			)
			if M.contrast(result, bg) >= min then
				break
			end
		end
	end
	shadeCache[key] = result
	return result
end

-- ── API pública ────────────────────────────────────────────────────────

-- La superficie donde el texto se lee PEOR: la más elevada. En claro es la
-- más oscura y en oscuro la más clara; en los dos casos es la que manda.
function M.textSurface(): string
	return M.raised()
end

-- Texto principal: la tinta del tema, garantizada contra la superficie.
function M.text(): string
	return M.legible(rol("on_surface") or onSurfaceBase(), M.textSurface(), M.CONTRAST_TEXT)
end

-- Texto secundario: legible sobre la card, no "apenas visible".
function M.muted(): string
	local base = rol("on_surface_variant") or mix(onSurfaceBase(), surfaceBase(), 0.35)
	return M.legible(base, M.textSurface(), M.CONTRAST_TEXT)
end

-- Texto terciario: hints y separadores. El rol `outline` es el que le
-- corresponde (API 43), pero en claro da 2.2:1 sobre la card: se mezcla
-- primero con la tinta secundaria y, sólo si no alcanza, con la principal.
function M.dim(): string
	local base = rol("outline") or mix(onSurfaceBase(), surfaceBase(), 0.62)
	local secondary = rol("on_surface_variant") or mix(onSurfaceBase(), surfaceBase(), 0.35)
	return M.legible(base, M.textSurface(), M.CONTRAST_DIM, { secondary, rol("on_surface") or onSurfaceBase() })
end

-- El relleno de las barras de espera: algo más que la card, para que se
-- lean como "está cargando" y no como un detalle de la tarjeta.
function M.skeletonFill(): string
	return mix(surfaceBase(), onSurfaceBase(), 0.16)
end

-- Fondo de fila / tarjeta
function M.surface(): string
	return surfaceBase()
end

-- Fondo de chip (ligeramente más elevado que la superficie)
function M.chip(): string
	local base = rol("surface_container_high")
	if base then
		return base
	end
	return mix(surfaceBase(), onSurfaceBase(), 0.07)
end

-- Fondo de la superficie más elevada (cabeceras, player bar)
function M.raised(): string
	local base = rol("surface_container_highest")
	if base then
		return base
	end
	return mix(surfaceBase(), onSurfaceBase(), 0.13)
end

-- Borde sutil
function M.border(): string
	local base = rol("outline_variant")
	if base then
		return base
	end
	return mix(surfaceBase(), onSurfaceBase(), 0.22)
end

-- Acento del tema (lo que la shell usa para "selected"): es un FILL, no un
-- texto, así que no se ajusta por contraste.
function M.accent(): string
	return rol("primary") or "#D7827E"
end

-- Semánticos: si el tema no los define, se derivan mezclando el acento con
-- la superficie, así mantienen el significado sin quedar fuera de paleta.
-- Se usan como texto (un chip "online", una métrica en ámbar) y como marca
-- (un punto de estado): por eso se escalan hasta el umbral del texto.
function M.ok(): string
	return M.shade(rol("primary") or M.accent(), M.textSurface(), M.CONTRAST_TEXT)
end

function M.warn(): string
	return M.shade(rol("tertiary") or "#286983", M.textSurface(), M.CONTRAST_TEXT)
end

function M.danger(): string
	return M.shade(rol("error") or "#B4637A", M.textSurface(), M.CONTRAST_TEXT)
end

function M.info(): string
	return M.shade(rol("secondary") or "#56949F", M.textSurface(), M.CONTRAST_TEXT)
end

function M.isDark(): boolean
	local ok, valor = pcall(function()
		return noctalia.isDarkMode()
	end)
	return ok and valor == true
end

-- Rol con alfa ("surface_container/0.50"): el host resuelve el rol y el alfa.
function M.alpha(role: string, value: number): string
	local bounded = if value ~= value then 0 else math.max(0, math.min(1, value))
	return string.format("%s/%.2f", role, bounded)
end

-- Fondo de un ítem seleccionado: el contenedor del primario o, si el tema
-- no lo declara, el acento mezclado con la superficie.
function M.selected(): string
	local base = rol("primary_container")
	if base then
		return base
	end
	return mix(surfaceBase(), M.accent(), 0.18)
end

-- Fondo de un aviso de error: el contenedor del error o el error mezclado
-- con la superficie si el tema no lo declara.
function M.errorContainer(): string
	local base = rol("error_container")
	if base then
		return base
	end
	return mix(surfaceBase(), M.danger(), 0.18)
end

-- Fondo de la superficie del panel: la que dibuja la shell.
function M.background(): string
	local base = rol("surface")
	if base then
		return base
	end
	return surfaceBase()
end

return M
