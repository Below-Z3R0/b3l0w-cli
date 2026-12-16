--!strict
-- Texto compartido del dominio: recorte de espacios y partido de secciones `##nombre`.

local M = {}

function M.trim(value: any): string
	return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Las secciones se marcan con una línea `##nombre`.
--
-- El nombre acepta guiones bajos: los headers de bluetooth llevan la MAC
-- (`##btinfo_31_92_D9_51_AF_84`) y con `%w` (que en Luau NO incluye el
-- guion bajo) esos headers no se reconocían: la salida del `info` se
-- mezclaba con la lista de equipos y la lista de bluetooth CRECÍA en cada
-- refresco (3 → 6 → 9 → 12…).
function M.split_sections(text: any): { [string]: string }
	local out: { [string]: string } = {}
	local name: string? = nil
	local buf: { string } = {}
	for line in string.gmatch(tostring(text or "") .. "\n", "([^\r\n]*)\n") do
		local header = string.match(line, "^##([%w_%-]+)$")
		if header ~= nil then
			if name ~= nil then
				out[name] = table.concat(buf, "\n")
			end
			name = header
			buf = {}
		elseif name ~= nil then
			table.insert(buf, line)
		end
	end
	if name ~= nil then
		out[name] = table.concat(buf, "\n")
	end
	return out
end

return M
