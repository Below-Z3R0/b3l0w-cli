--!nonstrict
-- Tiempo y texto: ISO 8601 a epoch, días desde, formato de fecha y elipsis.
-- Puro y testeable: no lee `S` ni config (el modo llega por parámetro).

local M = {}

local T = noctalia.tr

-- gjd/kim prescinden de os.time para las zonas: la fecha civil se convierte
-- a UTC a mano y recién después se aplica el offset.
function M.parse_iso(value: string): number?
	local y, m, d, h, minute, second, suffix = string.match(
		tostring(value or ""),
		"^(%d%d%d%d)%-(%d%d)%-(%d%d)T(%d%d):(%d%d):(%d%d)(.*)$"
	)
	if not y then
		return nil
	end
	y, m, d, h, minute, second = tonumber(y), tonumber(m), tonumber(d), tonumber(h), tonumber(minute), tonumber(second)
	local zone = string.match(suffix, "^[%.%d]*([Zz])$")
	local sign, offsetHours, offsetMinutes = string.match(suffix, "^[%.%d]*([+-])(%d%d):?(%d%d)$")
	if not zone and not sign then
		return os.time({ year = y, month = m, day = d, hour = h, min = minute, sec = second })
	end
	local adjustedYear = y - (if m <= 2 then 1 else 0)
	local era = math.floor(adjustedYear / 400)
	local yearOfEra = adjustedYear - era * 400
	local adjustedMonth = m + (if m > 2 then -3 else 9)
	local dayOfYear = math.floor((153 * adjustedMonth + 2) / 5) + d - 1
	local dayOfEra = yearOfEra * 365 + math.floor(yearOfEra / 4) - math.floor(yearOfEra / 100) + dayOfYear
	local epoch = (era * 146097 + dayOfEra - 719468) * 86400 + h * 3600 + minute * 60 + second
	if sign == "+" or sign == "-" then
		local offset = (tonumber(offsetHours) * 60 + tonumber(offsetMinutes)) * 60
		if sign == "-" then
			offset = -offset
		end
		epoch -= offset
	end
	return epoch
end

function M.days_since(value: string): number
	local stamp = M.parse_iso(value)
	if stamp == nil then
		return 0
	end
	return math.max(0, math.floor((os.time() - stamp) / 86400 + 0.5))
end

-- `mode` = "relative" | "local" | "iso". El llamador lo saca de tokens.
function M.display_time(value: string, mode: string?): string
	if value == nil or value == "" then
		return ""
	end
	if mode == "iso" then
		return value
	end
	local stamp = M.parse_iso(value)
	if stamp == nil then
		return value
	end
	if mode == "local" then
		return noctalia.formatTime("%Y-%m-%d %H:%M", stamp)
	end
	local seconds = math.max(0, os.time() - stamp)
	if seconds < 3600 then
		return T("time.minutes", { count = tostring(math.floor(seconds / 60)) })
	elseif seconds < 86400 then
		return T("time.hours", { count = tostring(math.floor(seconds / 3600)) })
	end
	return T("time.days", { count = tostring(math.floor(seconds / 86400)) })
end

function M.ellipsis(texto: any, maximo: number): string
	local t = tostring(texto or "")
	if #t <= maximo then
		return t
	end
	return t:sub(1, math.max(1, maximo - 1)) .. "…"
end

return M
