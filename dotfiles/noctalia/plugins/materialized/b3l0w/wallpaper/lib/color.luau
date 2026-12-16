--!strict
-- Búsqueda por color: hue de un hex, 32 segmentos y comparación circular.
-- Los grises viven en un bucket aparte (1..2) y nunca matchean un hue.

local M = {}

M.SEGMENTS = 32
-- Radio del filtro alrededor del centro del segmento (≈12.6° de hue).
M.HUE_THRESHOLD = 0.035
-- Saturación HSL por debajo de la cual el color cuenta como gris.
M.GRAY_SAT = 0.12

-- RGB 0..1 de un hex de 6 u 8 dígitos; nil si no es un color válido.
local function hex_rgb(value: any): (number?, number?, number?)
	if type(value) ~= "string" then
		return nil
	end
	local clean = string.gsub(value, "^#", "")
	if #clean == 8 then
		clean = string.sub(clean, 1, 6)
	end
	if #clean ~= 6 or string.match(clean, "^%x%x%x%x%x%x$") == nil then
		return nil
	end
	local r = tonumber(string.sub(clean, 1, 2), 16)
	local g = tonumber(string.sub(clean, 3, 4), 16)
	local b = tonumber(string.sub(clean, 5, 6), 16)
	if not r or not g or not b then
		return nil
	end
	return r / 255, g / 255, b / 255
end

-- HSL con h en [0,1) y s/l en [0,1].
function M.hsl(value: any): (number?, number?, number?)
	local r, g, b = hex_rgb(value)
	if not r then
		return nil
	end
	local maxc = math.max(r, g, b)
	local minc = math.min(r, g, b)
	local l = (maxc + minc) / 2
	if maxc == minc then
		return 0, 0, l
	end
	local d = maxc - minc
	local s = if l > 0.5 then d / (2 - maxc - minc) else d / (maxc + minc)
	local h: number
	if maxc == r then
		h = (g - b) / d
		if g < b then
			h = h + 6
		end
	elseif maxc == g then
		h = (b - r) / d + 2
	else
		h = (r - g) / d + 4
	end
	return h / 6, s, l
end

-- Bucket de matcheo: [0,1) para hues, [1,2] para grises (1 + luminosidad).
-- El +umbral mueve el rojo lejos del borde del wrap circular.
function M.hue_key(value: any): number?
	local h, s, l = M.hsl(value)
	if h == nil or s == nil or l == nil then
		return nil
	end
	if s < M.GRAY_SAT then
		return 1 + l
	end
	return (h + M.HUE_THRESHOLD) % 1
end

-- Distancia circular; un color y un gris nunca matchean (999).
function M.hue_diff(a: any, b: any): number
	if type(a) ~= "number" or type(b) ~= "number" then
		return 999
	end
	local a_gray = a >= 1
	local b_gray = b >= 1
	if a_gray ~= b_gray then
		return 999
	end
	if a_gray then
		return math.abs(a - b)
	end
	local diff = math.abs(a - b)
	if diff > 0.5 then
		diff = 1 - diff
	end
	return diff
end

-- Hex del color que representa a un item: el más saturado de la lista de
-- Wallhaven o el acento del modo del tema (bloque 3).
function M.item_hex(item: any, dark: boolean): string?
	if type(item) ~= "table" then
		return nil
	end
	local c = item.colors
	if type(c) == "string" then
		return c
	end
	if type(c) ~= "table" then
		return nil
	end
	if type(c[1]) == "string" then
		local fallback: string? = nil
		for _, value in ipairs(c) do
			if type(value) == "string" then
				if fallback == nil then
					fallback = value
				end
				local _, s = M.hsl(value)
				if s ~= nil and s >= M.GRAY_SAT then
					return value
				end
			end
		end
		return fallback
	end
	local value = if dark then c.dark else c.light
	if type(value) ~= "string" then
		value = c.dark or c.light
	end
	return if type(value) == "string" then value else nil
end

-- ¿El item entra en el filtro? `target` es el índice del segmento (0..31),
-- "gray" o nil (sin filtro).
function M.matches(item: any, target: any, dark: boolean): boolean
	if target == nil then
		return true
	end
	local key = M.hue_key(M.item_hex(item, dark))
	if key == nil then
		return false
	end
	if target == "gray" then
		return key >= 1
	end
	local index = tonumber(target)
	if index == nil then
		return false
	end
	return M.hue_diff(key, (index % M.SEGMENTS) / M.SEGMENTS) <= M.HUE_THRESHOLD
end

local function canal(p: number, q: number, t: number): number
	if t < 0 then
		t = t + 1
	end
	if t > 1 then
		t = t - 1
	end
	if t < 1 / 6 then
		return p + (q - p) * 6 * t
	end
	if t < 1 / 2 then
		return q
	end
	if t < 2 / 3 then
		return p + (q - p) * (2 / 3 - t) * 6
	end
	return p
end

-- Hex legible del centro de un segmento, para pintar el chip.
function M.segment_hex(index: number): string
	local h = (index % M.SEGMENTS) / M.SEGMENTS
	local s, l = 0.70, 0.50
	local q = if l < 0.5 then l * (1 + s) else l + s - l * s
	local p = 2 * l - q
	local r = canal(p, q, h + 1 / 3)
	local g = canal(p, q, h)
	local b = canal(p, q, h - 1 / 3)
	return string.format("#%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

return M
