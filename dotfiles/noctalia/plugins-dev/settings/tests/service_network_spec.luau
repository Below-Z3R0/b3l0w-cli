--!nocheck
-- Spec del service para Red (P2): allowlist, argv separado, timeouts, la
-- lectura del estado y las acciones de wifi, bluetooth y firewall.
--
-- El stub de host registra cada `runAsync` en `commands` y devuelve la
-- respuesta sembrada con `reply_run`.

local ok = 0
local fallas = 0

local function check(nombre, cond, detalle)
	if cond then
		ok += 1
		return
	end
	fallas += 1
	print("FALLA: " .. nombre .. (detalle ~= nil and (" — " .. tostring(detalle)) or ""))
end

local function cmdsWith(... )
	local args = { ... }
	local out = {}
	for _, cmd in ipairs(commands) do
		local hit = #cmd.argv >= #args
		for index = 1, #args do
			if cmd.argv[index] ~= args[index] then hit = false end
		end
		if hit then table.insert(out, cmd) end
	end
	return out
end

local function request(payload)
	fire(keys.request, payload)
end

local function lastNet()
	local out = nil
	for _, item in ipairs(sent) do
		if item.key == keys.network then out = item.value end
	end
	return out
end

local function lastArg(cmd, index)
	if cmd == nil then return nil end
	return cmd.argv[index]
end

-- ── 1. el contrato de acciones ──────────────────────────────────────────────

for _, name in ipairs({ "network", "wifi-scan", "wifi-connect", "wifi-disconnect",
	"bt-scan", "bt-connect", "bt-disconnect", "bt-pair", "bt-forget",
	"firewall-status", "firewall-terminal" }) do
	local found = false
	for _, action in ipairs(keys.actions) do
		if action == name then found = true end
	end
	check("keys.actions declara " .. name, found)
	check("el service implementa " .. name, ACTIONS[name] ~= nil)
end

check("la red es una pagina local", TARGETS.network ~= nil and TARGETS.network.kind == "page" and TARGETS.network.page == "network")

-- ── 2. la lectura del estado: cinco comandos, todos de lectura ─────────────

reset_replies()
reply_run({ exitCode = 0, stdout = " :Fides:85:WPA2 WPA3\n*:Fides:57:WPA2 WPA3\n" })
reply_run({ exitCode = 0, stdout = "wlan0:wifi:connected:Fides\n" })
reply_run({ exitCode = 0, stdout = "Device 31:92:D9:51:AF:84 Cubitt Headphones\n" })
reply_run({ exitCode = 0, stdout = "0: ideapad_wlan: Wireless LAN\n\tSoft blocked: no\n" })
reply_run({ exitCode = 0, stdout = "active\n" })

local antes = #commands
request({ action = "network", nonce = "n1" })
check("la lectura lanza los cinco comandos", #commands == antes + 5, #commands - antes)
check("lee la lista de wifi", #cmdsWith("nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "device", "wifi", "list") == 1)
check("lee el dispositivo wifi", #cmdsWith("nmcli", "-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device", "status") == 1)
check("lee los dispositivos bluetooth", #cmdsWith("bluetoothctl", "devices") == 1)
check("lee el bloqueo por rfkill", #cmdsWith("rfkill", "list") == 1)
check("lee el estado del firewall", #cmdsWith("systemctl", "is-active", "ufw") == 1)

local net = lastNet()
check("el estado queda listo", net ~= nil and net.status == "ready", net and net.status)
check("publica las redes", net ~= nil and net.wifi ~= nil and #net.wifi.list == 1, net and net.wifi and net.wifi.list and #net.wifi.list)
check("publica el SSID", net ~= nil and net.wifi.list[1].ssid == "Fides", net and net.wifi.list[1].ssid)
check("publica la red activa", net ~= nil and net.wifi.list[1].active == true)
check("publica el dispositivo", net ~= nil and net.wifi.device == "wlan0", net and net.wifi.device)
check("publica los dispositivos bluetooth", net ~= nil and #net.bluetooth.devices == 1, net and net.bluetooth.devices and #net.bluetooth.devices)
check("publica el estado del firewall", net ~= nil and net.firewall.state == "active", net and net.firewall.state)
check("el estado no lleva la contrasena", net ~= nil and net.password == nil)
check("sin radio bloqueado no se publica una fila", net ~= nil and net.rfkill.blocked == nil, net and net.rfkill and net.rfkill.blocked)

-- El timeout de lectura es corto (5 s).
local statusCmds = cmdsWith("nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "device", "wifi", "list")
check("la lectura usa un timeout de 5 s", statusCmds[1] ~= nil and statusCmds[1].timeout == 5000,
	statusCmds[1] and statusCmds[1].timeout)

-- ── 3. la allowlist de binarios ────────────────────────────────────────────

-- Ningun comando de red puede ser un shell, ni `sudo`, ni `pacman`.
for _, cmd in ipairs(commands) do
	local bin = tostring(cmd.argv[1])
	check("el binario esta en la allowlist: " .. bin,
		bin == "nmcli" or bin == "bluetoothctl" or bin == "rfkill" or bin == "systemctl" or bin == "kitty" or bin == "b3l0w")
	check("ningun comando de red pasa por un shell", bin ~= "sh" and bin ~= "bash")
	for _, arg in ipairs(cmd.argv) do
		local text = tostring(arg)
		check("ningun argumento trae sudo", text ~= "sudo")
		check("ningun argumento trae pacman", text ~= "pacman")
		check("ningun argumento trae docker", text ~= "docker")
	end
end

-- ── 4. escanear wifi ───────────────────────────────────────────────────────

reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = " :Fides:85:WPA2 WPA3\n" })
reply_run({ exitCode = 0, stdout = "wlan0:wifi:connected:Fides\n" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "active\n" })
antes = #commands
request({ action = "wifi-scan", nonce = "s1" })
check("escanear lanza el rescan", #cmdsWith("nmcli", "device", "wifi", "rescan") == 1)
check("el rescan no lleva argumentos raros", #cmdsWith("nmcli", "device", "wifi", "rescan")[1].argv == 4,
	#cmdsWith("nmcli", "device", "wifi", "rescan")[1].argv)
check("escanear relee el estado", #commands == antes + 6, #commands - antes)

-- ── 5. conectar una red ABIERTA: el SSID va como argumento ─────────────────

reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = " :Fides:85:WPA2 WPA3\n" })
reply_run({ exitCode = 0, stdout = "wlan0:wifi:connected:CafeLibre\n" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "active\n" })
antes = #commands
request({ action = "wifi-connect", ssid = "CafeLibre", nonce = "c1" })
local connects = cmdsWith("nmcli", "device", "wifi", "connect")
check("conectar usa device wifi connect", #connects == 1, #connects)
check("el SSID va como argumento", lastArg(connects[1], 5) == "CafeLibre", lastArg(connects[1], 5))
check("conectar no pasa contrasena", #cmdsWith("nmcli", "device", "wifi", "connect", "CafeLibre", "password") == 0)

-- Un SSID invalido no lanza nada.
antes = #commands
request({ action = "wifi-connect", ssid = "malo\ncon salto", nonce = "c2" })
check("un SSID invalido no lanza procesos", #commands == antes, #commands - antes)
check("un SSID invalido publica un error", lastNet() ~= nil and lastNet().error ~= nil)

-- ── 6. conectar una red CON CLAVE: la contrasena va por archivo ────────────

reset_replies()
-- nmcli connection show (busca el perfil) -> nmcli connection up (passwd-file)
reply_run({ exitCode = 0, stdout = "CafePrivada:802-11-wireless\n" })
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = " :CafeLibre:85:WPA2 WPA3\n" })
reply_run({ exitCode = 0, stdout = "wlan0:wifi:connected:CafeLibre\n" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "active\n" })
antes = #commands
local writesAntes = #writes
request({ action = "wifi-connect", ssid = "CafePrivada", password = "clave-secreta", nonce = "c3" })
check("conectar con clave escribe un archivo", #writes == writesAntes + 1, #writes - writesAntes)
local escrito = writes[#writes]
check("el archivo va en el data dir del plugin", escrito ~= nil and string.find(escrito.path, "wifi-passwd", 1, true) ~= nil,
	escrito and escrito.path)
check("el archivo lleva la clave con el formato de nmcli",
	escrito ~= nil and string.find(escrito.text, "802-11-wireless-security.psk:", 1, true) ~= nil,
	escrito and escrito.text)
check("la contrasena no va en ningun argv", (function()
	for _, cmd in ipairs(commands) do
		for _, arg in ipairs(cmd.argv) do
			if tostring(arg) == "clave-secreta" then return false end
		end
	end
	return true
end)())
local ups = cmdsWith("nmcli", "connection", "up")
check("conectar con clave usa connection up", #ups == 1, #ups)
-- argv: nmcli connection up <perfil> passwd-file <archivo>
check("el perfil va como argumento", lastArg(ups[1], 4) == "CafePrivada", lastArg(ups[1], 4))
check("el passwd-file va como argumento separado", lastArg(ups[1], 5) == "passwd-file", lastArg(ups[1], 5))
check("el archivo va como argumento separado", lastArg(ups[1], 6) ~= nil and string.find(tostring(lastArg(ups[1], 6)), "wifi-passwd", 1, true) ~= nil,
	lastArg(ups[1], 6))
check("la contrasena no es un argumento", lastArg(ups[1], 7) ~= "clave-secreta", lastArg(ups[1], 7))

-- El archivo se borra al terminar: el secreto no queda en disco.
check("el archivo de la contrasena se borra", removed ~= nil and removed[#removed] == escrito.path,
	removed and removed[#removed])

-- ── 7. desconectar ─────────────────────────────────────────────────────────

reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = " :Fides:85:WPA2 WPA3\n" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "active\n" })
antes = #commands
request({ action = "wifi-disconnect", ssid = "Fides", nonce = "d1" })
local disc = cmdsWith("nmcli", "device", "disconnect")
check("desconectar usa device disconnect", #disc == 1, #disc)
check("desconectar lleva el device", lastArg(disc[1], 4) == "wlan0", lastArg(disc[1], 4))
check("desconectar no pasa el SSID como password", lastArg(disc[1], 5) == nil)

-- ── 8. bluetooth ───────────────────────────────────────────────────────────

reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "active\n" })
antes = #commands
request({ action = "bt-scan", nonce = "b1" })
check("escanear bluetooth usa scan on", #cmdsWith("bluetoothctl", "--timeout", "8", "scan", "on") == 1)
check("escanear bluetooth apaga el scan", #cmdsWith("bluetoothctl", "scan", "off") == 1)

reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = "Device 31:92:D9:51:AF:84 Cubitt Headphones\n" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "active\n" })
antes = #commands
request({ action = "bt-connect", address = "31:92:D9:51:AF:84", nonce = "b2" })
local btConn = cmdsWith("bluetoothctl", "--timeout", "10", "connect")
check("conectar bluetooth usa bluetoothctl connect", #btConn == 1, #btConn)
check("la MAC va como argumento", lastArg(btConn[1], 5) == "31:92:D9:51:AF:84", lastArg(btConn[1], 5))
check("conectar bluetooth lee el info del dispositivo", #cmdsWith("bluetoothctl", "info", "31:92:D9:51:AF:84") == 1)

-- Una MAC invalida no lanza nada.
antes = #commands
request({ action = "bt-connect", address = "no-es-una-mac", nonce = "b3" })
check("una MAC invalida no lanza procesos", #commands == antes, #commands - antes)
check("una MAC invalida publica un error", lastNet() ~= nil and lastNet().error ~= nil)

--olvidar y emparejar
reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "active\n" })
request({ action = "bt-forget", address = "11:22:33:44:55:66", nonce = "b4" })
check("olvidar usa bluetoothctl forget", #cmdsWith("bluetoothctl", "--timeout", "10", "forget", "11:22:33:44:55:66") == 1)

reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "" })
reply_run({ exitCode = 0, stdout = "active\n" })
request({ action = "bt-pair", address = "11:22:33:44:55:66", nonce = "b5" })
check("emparejar usa bluetoothctl pair", #cmdsWith("bluetoothctl", "--timeout", "10", "pair", "11:22:33:44:55:66") == 1)

-- ── 9. el firewall ──────────────────────────────────────────────────────────
--
-- `ufw.service` es `oneshot`: queda `active` con `SubState=exited`, asi que
-- el estado de la unidad NO dice si las reglas estan cargadas. La verdad
-- esta en `/etc/ufw/ufw.conf` (`ENABLED=yes|no`), que el usuario lee sin
-- root.

reset_replies()
reply_run({ exitCode = 0, stdout = "active\n" })
antes = #commands
request({ action = "firewall-status", nonce = "f1" })
check("el estado del firewall lee systemctl", #commands == antes + 1, #commands - antes)
check("el estado del firewall no ejecuta ufw", #cmdsWith("ufw") == 0)
check("el estado del firewall queda publicado", lastNet() ~= nil and lastNet().firewall.state == "active",
	lastNet() and lastNet().firewall and lastNet().firewall.state)

-- Sin el archivo de ufw: el estado sale de la unidad.
check("sin ufw.conf no se publica enabledAtBoot", lastNet() ~= nil and lastNet().firewall.enabledAtBoot == nil,
	lastNet() and lastNet().firewall and lastNet().firewall.enabledAtBoot)

-- Con `ENABLED=no` el firewall esta apagado, aunque la unidad diga `active`.
files["/etc/ufw/ufw.conf"] = "# comments\nENABLED=no\n"
reset_replies()
reply_run({ exitCode = 0, stdout = "active\n" })
request({ action = "firewall-status", nonce = "f2" })
check("ENABLED=no deja el firewall inactivo", lastNet() ~= nil and lastNet().firewall.state == "inactive",
	lastNet() and lastNet().firewall and lastNet().firewall.state)
check("ENABLED=no se publica como enabledAtBoot", lastNet() ~= nil and lastNet().firewall.enabledAtBoot == false,
	lastNet() and lastNet().firewall and lastNet().firewall.enabledAtBoot)

-- Con `ENABLED=yes` el firewall queda activo.
files["/etc/ufw/ufw.conf"] = "ENABLED=yes\n"
reset_replies()
reply_run({ exitCode = 0, stdout = "inactive\n" })
request({ action = "firewall-status", nonce = "f3" })
check("ENABLED=yes deja el firewall activo", lastNet() ~= nil and lastNet().firewall.state == "active",
	lastNet() and lastNet().firewall and lastNet().firewall.state)
check("ENABLED=yes se publica como enabledAtBoot", lastNet() ~= nil and lastNet().firewall.enabledAtBoot == true,
	lastNet() and lastNet().firewall and lastNet().firewall.enabledAtBoot)
files["/etc/ufw/ufw.conf"] = nil

-- Los cambios del firewall van a la TERMINAL: el service no corre `ufw`.
reset_replies()
reply_run({ exitCode = 0 })
antes = #commands
request({ action = "firewall-terminal", verb = "status", nonce = "f4" })
check("el verbo abre kitty", #cmdsWith("kitty", "--hold", "-e") == 1, #cmdsWith("kitty", "--hold", "-e"))
check("el verbo no ejecuta ufw desde el panel", #cmdsWith("ufw") == 0)
check("el verbo no ejecuta sudo desde el panel", #cmdsWith("sudo") == 0)

-- Un verbo fuera de la allowlist no abre nada.
antes = #commands
request({ action = "firewall-terminal", verb = "rm -rf /", nonce = "f3" })
check("un verbo desconocido no abre la terminal", #commands == antes, #commands - antes)
check("un verbo desconocido publica un error", lastNet() ~= nil and lastNet().error ~= nil)

-- ── 10. ningun comando de red usa shell ────────────────────────────────────

for _, cmd in ipairs(commands) do
	check("ningun comando de red usa shell", cmd.argv[1] ~= "sh" and cmd.argv[1] ~= "bash")
	for _, arg in ipairs(cmd.argv) do
		check("ningun argumento de red trae un separador de comando",
			type(arg) ~= "string" or string.find(arg, ";", 1, true) == nil, tostring(arg))
	end
end

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
