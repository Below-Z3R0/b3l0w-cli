--!strict
-- `bluetoothctl` y `busctl`: equipos conocidos, info, conexión y batería.

local textlib = require("./text.luau")

local M = {}

-- `bluetoothctl devices Connected` lista una línea por equipo conectado:
--   Device 31:92:D9:51:AF:84 Cubitt Headphones
-- Salir vacío es la señal de "no hay ningún bluetooth conectado".
function M.parse_bt_connected(text: any): boolean
	return string.match(tostring(text or ""), "^Device%s+%x%x:") ~= nil
end

-- `busctl --system get-property org.bluez <path> org.bluez.Battery1 Percentage`
-- responde `y 80`. Falla con rc!=0 cuando el equipo no expone Battery1.
function M.parse_busctl_battery(text: any): number?
	return tonumber(string.match(tostring(text or ""), "^y%s+(%d+)%s*$"))
end

-- ── bluetooth ───────────────────────────────────────────────────────

-- `bluetoothctl devices` lista los equipos conocidos:
--   Device 31:92:D9:51:AF:84 Cubitt Headphones
--
-- La cabecera de `bluetoothctl info` (`Device 31:92:... (public)`) tiene la
-- misma forma pero sin nombre real: se descarta lo que viene entre
-- paréntesis. El nombre puede llevar espacios ("HP H23C Earbuds"), así que
-- sólo se corta en el paréntesis.
function M.parse_bt_devices(text: any): { any }
	local out: { any } = {}
	for mac, name in string.gmatch(tostring(text or "") .. "\n", "Device%s+([%x:]+)%s+(.-)\n") do
		local limpio = string.match(name, "^(.-)%s*%(") or textlib.trim(name)
		local valor = textlib.trim(limpio)
		if valor ~= "" then
			table.insert(out, { mac = tostring(mac), name = valor })
		end
	end
	return out
end

-- `bluetoothctl info <mac>`:
--   Name: Cubitt Headphones
--   Icon: audio-headset
--   Paired: yes
--   Connected: no
function M.parse_bt_info(text: any): any
	local out: any = {
		name = "",
		alias = "",
		icon = "",
		connected = false,
		paired = false,
		trusted = false,
		battery = nil,
	}
	for line in string.gmatch(tostring(text or ""), "[^\r\n]+") do
		local key, value = string.match(line, "^%s+([%a]+):%s*(.*)$")
		if key ~= nil then
			local texto = textlib.trim(value)
			if key == "Name" then
				out.name = texto
			elseif key == "Alias" then
				out.alias = texto
			elseif key == "Icon" then
				out.icon = texto
			elseif key == "Connected" then
				out.connected = texto == "yes"
			elseif key == "Paired" then
				out.paired = texto == "yes"
			elseif key == "Trusted" then
				out.trusted = texto == "yes"
			elseif key == "BatteryPercentage" then
				out.battery = tonumber(texto)
			end
		end
	end
	return out
end

return M
