--!strict
-- Metadatos de PipeWire: el default fijado (`pw-metadata`) y los códecs de `pw-dump`.

local M = {}

-- Respaldo cuando `wpctl inspect` no existe: `pw-dump` filtrado a las dos
-- propiedades que importan. En la salida de pw-dump las props van ordenadas, así
-- que `api.bluez5.codec` aparece ANTES del `node.name` de su mismo objeto: se
-- acumula el códec y se asigna al nombre que llega después.
function M.parse_pw_dump_codecs(text: any): { [string]: string }
	local out: { [string]: string } = {}
	local pending: string? = nil
	for line in string.gmatch(tostring(text or ""), "[^\r\n]+") do
		local codec = string.match(line, '"api%.bluez5%.codec"%s*:%s*"([^"]*)"')
		if codec ~= nil then
			pending = codec
		end
		local name = string.match(line, '"node%.name"%s*:%s*"([^"]*)"')
		if name ~= nil then
			if pending ~= nil then
				out[name] = pending
				pending = nil
			end
		end
	end
	return out
end

-- ── pin del default ──────────────────────────────────────────────────

-- `pw-metadata -n default 0 default.configured.audio.sink` imprime
--   update: id:0 key:'default.configured.audio.sink' value:'{ "name": "sink" }'
-- y sin valor sólo la cabecera `Found "default" metadata N`.
function M.parse_pinned(text: any): string?
	local value = string.match(tostring(text or ""), "value:'(.-)'") or tostring(text or "")
	return string.match(value, '"name"%s*:%s*"([^"]+)"')
end

return M
