--!strict
-- Formateo de texto: puro, sin `ui` y sin estado.
--
-- Los helpers que estaban repetidos en panel.luau, playerbar.luau y
-- layout.luau viven acá. El texto es idéntico al de hoy: el bloque B3 sólo
-- cambia de módulo, no de formato.

local M = {}

-- "0:00" / "1:01" / "1:02:03".
function M.clock(seconds: number): string
	if seconds <= 0 then
		return "0:00"
	end
	local total = math.floor(seconds)
	local hours = math.floor(total / 3600)
	local minutes = math.floor((total % 3600) / 60)
	if hours > 0 then
		return tostring(hours) .. ":" .. string.format("%02d", minutes) .. ":" .. string.format("%02d", total % 60)
	end
	return tostring(minutes) .. ":" .. string.format("%02d", total % 60)
end

-- "artista · álbum · duración": lo que va bajo el título de la fila.
function M.subtitle(song: any): string
	local parts: { string } = {}
	local artist = tostring(song.artist or "")
	if artist ~= "" then
		table.insert(parts, artist)
	end
	local album = tostring(song.album or "")
	if album ~= "" then
		table.insert(parts, album)
	end
	local duration = tostring(song.duration or "")
	if duration ~= "" then
		table.insert(parts, duration)
	end
	return table.concat(parts, " · ")
end

-- "1.5 K" / "3.4 M": el conteo compacto de vistas y likes.
function M.count(value: any): string
	local n = tonumber(value) or 0
	if n >= 1000000 then
		return string.format("%.1f M", n / 1000000)
	end
	if n >= 1000 then
		return string.format("%.1f K", n / 1000)
	end
	return tostring(n)
end

-- Recorta con elipsis en vez de empujar el ancho.
function M.ellipsis(text: any, max: number): string
	local t = tostring(text or "")
	if #t <= max then
		return t
	end
	return t:sub(1, math.max(1, max - 1)) .. "…"
end

-- El singular o el plural, según el número.
function M.plural(n: number, one: string, many: string): string
	return if n == 1 then one else many
end

return M
