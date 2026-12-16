--!strict
-- Modelo puro de la pagina de Red (P2): wifi, bluetooth y firewall.
--
-- Modulo sin host: no llama al sistema ni publica nada. Aca vive el parseo
-- de lo que miden las herramientas y las validaciones que el service aplica
-- ANTES de armar un argv:
--
--   nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY device wifi list
--   nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device status
--   bluetoothctl devices
--   bluetoothctl info <MAC>
--   rfkill list
--   systemctl is-active ufw
--
-- Formato medido (wayland-1, 2026-12-14):
--
--   nmcli -t   ->  " :Fides:85:WPA2 WPA3"  /  "*:Fides:57:WPA2 WPA3"
--                  (el campo IN-USE va vacio o "*"; un SSID oculto es "")
--   bluetoothctl devices -> "Device 31:92:D9:51:AF:84 Cubitt Headphones"
--   rfkill list -> "0: ideapad_wlan: Wireless LAN" + "\tSoft blocked: no"
--   systemctl is-active ufw -> "active"
--
-- La contrasena de una red con clave NO pasa por aca: la pide `nmcli --ask`
-- en una terminal (ver `bugs.md`): este modulo solo dice si la red es abierta.

local M = {}

-- Las tres secciones de la pagina.
M.SECTIONS = {
	{ id = "wifi", titleKey = "network.tab.wifi" },
	{ id = "bluetooth", titleKey = "network.tab.bluetooth" },
	{ id = "firewall", titleKey = "network.tab.firewall" },
}

-- Las acciones del firewall. NINGUNA se ejecuta desde el panel: cada una
-- abre una terminal con el comando equivalente (el service arma el argv).
M.FIREWALL_VERBS = {
	{ id = "status", titleKey = "network.firewall.verb.status" },
	{ id = "enable", titleKey = "network.firewall.verb.enable" },
	{ id = "disable", titleKey = "network.firewall.verb.disable" },
}

-- La seccion del panel por id (para el deep link por IPC).
function M.section(id: any): any?
	if type(id) ~= "string" then return nil end
	for _, item in ipairs(M.SECTIONS) do
		if item.id == id then return item end
	end
	return nil
end

-- El verbo `status` solo lee; los otros dos cambian el estado y necesitan
-- root: por eso van a la terminal.
M.FIREWALL_ROOT_VERBS = {
	enable = true,
	disable = true,
}

-- ── split de la salida terse de nmcli ────────────────────────────────────────
--
-- `nmcli -t` separa con ":" y escapa con backslash. Un SSID con ":" (muy
-- comun: "Cafe: Sur") llega como "Cafe\: Sur" y hay que desarmarlo antes de
-- usar el texto.
local function splitTerse(line: string): { string }
	local out: { string } = {}
	local current = ""
	local escaped = false
	for index = 1, #line do
		local char = string.sub(line, index, index)
		if escaped then
			current ..= char
			escaped = false
		elseif char == "\\" then
			escaped = true
		elseif char == ":" then
			table.insert(out, current)
			current = ""
		else
			current ..= char
		end
	end
	table.insert(out, current)
	return out
end

M.splitTerse = splitTerse

-- Una red sin clave (el campo SECURITY vacio) se conecta sin pedir nada.
function M.isOpen(security: string): boolean
	return security == ""
end

-- ── wifi ────────────────────────────────────────────────────────────────────

-- Lista de redes del `nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY device wifi list`.
-- Devuelve `{ ssid, signal, security, active }` por red, ordenada por señal
-- descendente. Los SSID duplicados (la misma red en dos bandas) se funden y
-- se queda el de mejor señal; la red activa gana el desempate.
function M.parseWifiList(text: any): { any }
	local out: { any } = {}
	if type(text) ~= "string" then return out end
	local bySSID: { [string]: any } = {}
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		if line ~= "" then
			local fields = splitTerse(line)
			local active = fields[1] == "*"
			local ssid = fields[2] or ""
			local signal = tonumber(fields[3]) or 0
			local security = fields[4] or ""
			if ssid ~= "" then
				local row = bySSID[ssid]
				if row == nil then
					row = { ssid = ssid, signal = signal, security = security, active = active }
					bySSID[ssid] = row
				else
					if signal > row.signal then
						row.signal = signal
						row.security = security
					end
					if active then row.active = true end
				end
			end
		end
	end
	for _, row in pairs(bySSID) do table.insert(out, row) end
	table.sort(out, function(a: any, b: any)
		if a.active ~= b.active then return a.active == true end
		if a.signal ~= b.signal then return a.signal > b.signal end
		return a.ssid < b.ssid
	end)
	return out
end

-- `nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device status`: devuelve el
-- dispositivo wifi conectado (si lo hay).
function M.parseWifiDevice(text: any): any?
	if type(text) ~= "string" then return nil end
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		if line ~= "" then
			local fields = splitTerse(line)
			local device = fields[1] or ""
			local kind = fields[2] or ""
			local state = fields[3] or ""
			local connection = fields[4] or ""
			if kind == "wifi" and state == "connected" then
				return { device = device, state = state, connection = connection }
			end
		end
	end
	return nil
end

-- Una red por su SSID (para el service: preguntar si es abierta).
function M.findNetwork(list: { any }, ssid: string): any?
	for _, row in ipairs(list) do
		if row.ssid == ssid then return row end
	end
	return nil
end

-- ── bluetooth ───────────────────────────────────────────────────────────────

-- `bluetoothctl devices`: "Device 31:92:D9:51:AF:84 Cubitt Headphones".
function M.parseBtDevices(text: any): { any }
	local out: { any } = {}
	if type(text) ~= "string" then return out end
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		local address, name = string.match(line, "^Device%s+([%x:]+)%s*(.*)$")
		if address ~= nil then
			table.insert(out, { address = address, name = name })
		end
	end
	return out
end

-- `bluetoothctl info <MAC>`: pares "Clave: valor" de las lineas con sangria.
function M.parseBtInfo(text: any): { [string]: string }
	local out: { [string]: string } = {}
	if type(text) ~= "string" then return out end
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		-- Las lineas con sangria son los pares; la primera ("Device MAC
		-- (public)") no lo es y se descarta.
		local key, value = string.match(line, "^%s+([%w][%w ]*):%s*(.*)$")
		if key ~= nil then
			out[key] = value
		end
	end
	return out
end

-- El valor de un par de `bluetoothctl info` en booleano ("yes"/"no").
function M.infoFlag(info: { [string]: string }, key: string): boolean
	local value = info[key]
	if value == nil then return false end
	return string.lower(value) == "yes"
end

-- ── rfkill ──────────────────────────────────────────────────────────────────

-- `rfkill list`: "0: ideapad_wlan: Wireless LAN" + "\tSoft blocked: no".
function M.parseRfkill(text: any): { any }
	local out: { any } = {}
	if type(text) ~= "string" then return out end
	local current: any = nil
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		local index, id, name = string.match(line, "^(%d+):%s*([%w_%-]+):%s*(.*)$")
		if index ~= nil then
			current = { index = tonumber(index) or 0, id = id, name = name, soft = false, hard = false }
			table.insert(out, current)
		elseif current ~= nil then
			local blocked, value = string.match(line, "^%s*([%w ]+) blocked:%s*(%w+)")
			if blocked ~= nil then
				local yes = string.lower(value) == "yes"
				if blocked == "Soft" then current.soft = yes end
				if blocked == "Hard" then current.hard = yes end
			end
		end
	end
	return out
end

-- Un rfkill bloqueado (soft o hard) deja el radio inutilizable.
function M.rfkillBlocked(list: { any }): any?
	for _, row in ipairs(list) do
		if row.soft == true or row.hard == true then return row end
	end
	return nil
end

-- El bloqueo de un id concreto ("ideapad_bluetooth").
function M.rfkillById(list: { any }, id: string): any?
	for _, row in ipairs(list) do
		if row.id == id then return row end
	end
	return nil
end

-- ── firewall ────────────────────────────────────────────────────────────────

-- `systemctl is-active ufw`: "active" | "inactive" | "failed" | "".
function M.parseUnitState(text: any): string
	if type(text) ~= "string" then return "" end
	return string.match(string.lower(text), "%S+") or ""
end

-- El estado del firewall segun el service: "active" | "inactive" | "unknown".
function M.firewallState(unit: string): string
	if unit == "active" then return "active" end
	if unit == "inactive" or unit == "failed" or unit == "activating" then return "inactive" end
	return "unknown"
end

-- `/etc/ufw/ufw.conf`: `ENABLED=yes|no`. El archivo es del sistema pero lo lee
-- el usuario sin root. Se ignoran comentarios y lineas vacias. `nil` si el
-- texto no trae la clave.
function M.parseUfwConf(text: any): boolean?
	if type(text) ~= "string" then return nil end
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		local trimmed = string.match(line, "^%s*(.-)%s*$")
		if trimmed ~= "" and string.sub(trimmed, 1, 1) ~= "#" then
			local key, value = string.match(trimmed, "^([%w_]+)%s*=%s*(%S+)%s*$")
			if key ~= nil and string.lower(key) == "enabled" then
				local flag = string.lower(value)
				if flag == "yes" then return true end
				if flag == "no" then return false end
			end
		end
	end
	return nil
end

-- El estado REAL del firewall. `ufw.service` es `oneshot`: queda `active` con
-- `SubState=exited` mientras las reglas esten cargadas, asi que la unidad no
-- alcanza. `/etc/ufw/ufw.conf` (`ENABLED=yes|no`) si dice la verdad: `yes`
-- deja el firewall habilitado, `no` lo deja apagado. Sin el archivo (nil) se
-- cae al estado de la unidad.
function M.firewallStatus(unit: string, enabledAtBoot: boolean?): string
	if enabledAtBoot == true then return "active" end
	if enabledAtBoot == false then return "inactive" end
	return M.firewallState(unit)
end

-- El tipo de cifrado de una red, para el `key-mgmt` del perfil. "" es una red
-- abierta: no hay contrasena que pedir.
function M.keyMgmt(security: string): string
	local value = string.lower(security or "")
	if value == "" then return "none" end
	if string.find(value, "wpa", 1, true) ~= nil then return "wpa-psk" end
	if string.find(value, "owe", 1, true) ~= nil then return "owe" end
	if string.find(value, "wep", 1, true) ~= nil then return "wep" end
	return "wpa-psk"
end

-- El tipo de cifrado admite contrasena de usuario (las abiertas y OWE no).
function M.needsPassword(security: string): boolean
	local value = string.lower(security or "")
	if value == "" then return false end
	if string.find(value, "owe", 1, true) ~= nil then return false end
	return true
end

-- ── validaciones (el service las usa antes de armar el argv) ────────────────

-- Un SSID puede tener cualquier caracter menos el control; se recorta a 32
-- (el limite de 802.11) y se rechaza el que trae salto o NUL.
function M.validSSID(ssid: any): boolean
	if type(ssid) ~= "string" then return false end
	if ssid == "" or #ssid > 32 then return false end
	if string.find(ssid, "%c") ~= nil then return false end
	return true
end

-- Una direccion MAC de bluetooth: 6 bytes hex con dos puntos.
function M.validAddress(address: any): boolean
	if type(address) ~= "string" then return false end
	return string.match(address, "^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$") ~= nil
end

-- Un nombre de dispositivo de red (wlan0, p2p-dev-wlan0): letras, digitos,
-- punto y guion.
function M.validDevice(device: any): boolean
	if type(device) ~= "string" then return false end
	if device == "" or #device > 15 then return false end
	return string.match(device, "^[%w%.%-]+$") ~= nil
end

-- ── ayuda de la vista ───────────────────────────────────────────────────────

-- La senal como barra: cuatro barras llenas sobre cinco.
function M.signalBars(signal: number): number
	if type(signal) ~= "number" then return 0 end
	local bars = math.floor(signal / 25) + 1
	if bars < 1 then bars = 1 end
	if bars > 5 then bars = 5 end
	return bars
end

-- El texto de seguridad de la red ("WPA2 WPA3", "WPA2", "WEP", "").
function M.securityLabel(security: string): string
	if security == "" then return "" end
	return security
end

return M
