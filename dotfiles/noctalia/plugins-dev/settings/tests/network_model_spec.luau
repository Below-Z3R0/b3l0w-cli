--!nocheck
-- Spec del modelo puro de Red (P2): parseo de la salida REAL medida de
-- `nmcli`, `bluetoothctl`, `rfkill` y `systemctl`, mas las validaciones que
-- el service aplica ANTES de armar un argv.
--
-- Formatos medidos en wayland-1 (2026-12-14, nmcli 1.58.1-3, bluez 5.88):
--   nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY device wifi list
--     " :Fides:85:WPA2 WPA3"     (el campo IN-USE va vacio)
--     "*:Fides:57:WPA2 WPA3"     (el campo IN-USE con "*" es la activa)
--     "::69:"                    (SSID oculto: vacio)
--   nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device status
--     "wlan0:wifi:connected:Fides"
--   bluetoothctl devices
--     "Device 31:92:D9:51:AF:84 Cubitt Headphones"
--   rfkill list
--     "0: ideapad_wlan: Wireless LAN" + "\tSoft blocked: no"
--   systemctl is-active ufw
--     "active"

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

local M = netModel

-- ── 1. la salida terse de nmcli ────────────────────────────────────────────

local lista = M.parseWifiList(" :Fides:85:WPA2 WPA3\n*:Fides:57:WPA2 WPA3\n::69:\n")
check("la lista tiene una red por SSID", #lista == 1, #lista)
check("la red activa se marca", lista[1].active == true)
check("queda la mejor senal", lista[1].signal == 85, lista[1].signal)
check("la seguridad se lee entera", lista[1].security == "WPA2 WPA3", lista[1].security)

local dos = M.parseWifiList(" :Vecino:40:WPA2\n :Fides:90:WPA2 WPA3\n")
check("dos redes distintas", #dos == 2, #dos)
check("la de mejor senal va primero", dos[1].ssid == "Fides", dos[1].ssid)
check("la segunda es la otra", dos[2].ssid == "Vecino", dos[2].ssid)

local oculta = M.parseWifiList("::69:\n")
check("una red oculta (SSID vacio) se descarta", #oculta == 0, #oculta)

-- Un SSID con ":" (muy comun: "Cafe: Sur") llega escapado en la forma terse.
local escapado = M.parseWifiList(" :Cafe\\: Sur:70:WPA2\n")
check("un SSID con dos puntos se desarma", escapado[1].ssid == "Cafe: Sur", escapado[1].ssid)

local vacio = M.parseWifiList(nil)
check("una salida que no es texto no rompe", type(vacio) == "table" and #vacio == 0)

-- Una red abierta: el campo SECURITY va vacio.
local abierta = M.parseWifiList(" :Cafe:55:\n")
check("una red abierta tiene seguridad vacia", abierta[1].security == "")
check("una red abierta se reconoce", M.isOpen(abierta[1].security) == true)
check("una red con clave no se reconoce como abierta", M.isOpen("WPA2") == false)

-- ── 2. el dispositivo wifi ──────────────────────────────────────────────────

local dev = M.parseWifiDevice("wlan0:wifi:connected:Fides\np2p-dev-wlan0:wifi-p2p:disconnected:\n")
check("el dispositivo wifi conectado se lee", dev ~= nil and dev.device == "wlan0", dev and dev.device)
check("la conexion activa se lee", dev ~= nil and dev.connection == "Fides", dev and dev.connection)
local sinWifi = M.parseWifiDevice("tailscale0:tun:connected:tailscale0\n")
check("sin dispositivo wifi no hay nada", sinWifi == nil)

-- ── 3. bluetooth ───────────────────────────────────────────────────────────

local devs = M.parseBtDevices("Device 31:92:D9:51:AF:84 Cubitt Headphones\nDevice 11:22:33:44:55:66 HP H23C Earbuds\n")
check("los dispositivos se listan", #devs == 2, #devs)
check("la MAC se lee", devs[1].address == "31:92:D9:51:AF:84", devs[1].address)
check("el nombre se lee", devs[1].name == "Cubitt Headphones", devs[1].name)
check("un dispositivo sin nombre no rompe", devs[2].name == "HP H23C Earbuds", devs[2].name)

local info = M.parseBtInfo("Device 31:92:D9:51:AF:84 (public)\n\tName: Cubitt Headphones\n\tPaired: yes\n\tConnected: no\n")
check("el info se parsea por pares", info["Name"] == "Cubitt Headphones", info["Name"])
check("el flag booleano se lee", M.infoFlag(info, "Paired") == true)
check("el flag negativo se lee", M.infoFlag(info, "Connected") == false)
check("un flag ausente es falso", M.infoFlag(info, "Trusted") == false)

-- ── 4. rfkill ──────────────────────────────────────────────────────────────

local rf = M.parseRfkill("0: ideapad_wlan: Wireless LAN\n\tSoft blocked: no\n\tHard blocked: no\n1: ideapad_bluetooth: Bluetooth\n\tSoft blocked: no\n\tHard blocked: no\n")
check("los dos radios se listan", #rf == 2, #rf)
check("el id del radio se lee", rf[1].id == "ideapad_wlan", rf[1].id)
check("sin bloqueo no hay bloqueo", M.rfkillBlocked(rf) == nil)
check("el radio se busca por id", M.rfkillById(rf, "ideapad_bluetooth") ~= nil)
check("un id que no existe no aparece", M.rfkillById(rf, "nope") == nil)

local bloqueado = M.parseRfkill("0: ideapad_wlan: Wireless LAN\n\tSoft blocked: yes\n\tHard blocked: no\n")
check("un radio bloqueado se detecta", M.rfkillBlocked(bloqueado) ~= nil)
check("el bloqueo soft se marca", bloqueado[1].soft == true)
check("el bloqueo hard no se marca", bloqueado[1].hard == false)

-- ── 5. el firewall ─────────────────────────────────────────────────────────

check("unidad activa", M.parseUnitState("active\n") == "active")
check("unidad inactiva", M.parseUnitState("inactive\n") == "inactive")
check("unidad vacia", M.parseUnitState("") == "")
check("el estado activo del firewall", M.firewallState("active") == "active")
check("el estado inactivo del firewall", M.firewallState("inactive") == "inactive")
check("el estado fallido del firewall", M.firewallState("failed") == "inactive")
check("un estado desconocido queda desconocido", M.firewallState("") == "unknown")

-- Los verbos del firewall: tres, y solo dos cambian el estado (root).
check("hay tres verbos de firewall", #M.FIREWALL_VERBS == 3, #M.FIREWALL_VERBS)
local verbos = {}
for _, verb in ipairs(M.FIREWALL_VERBS) do verbos[verb.id] = true end
check("el verbo de estado existe", verbos["status"] == true)
check("el verbo de activar existe", verbos["enable"] == true)
check("el verbo de desactivar existe", verbos["disable"] == true)
check("solo enable y disable piden root", M.FIREWALL_ROOT_VERBS["enable"] == true and M.FIREWALL_ROOT_VERBS["disable"] == true)
check("status no pide root", M.FIREWALL_ROOT_VERBS["status"] == nil)

-- ── 6. las secciones ───────────────────────────────────────────────────────

check("hay tres secciones", #M.SECTIONS == 3, #M.SECTIONS)
local ids = {}
for _, section in ipairs(M.SECTIONS) do ids[section.id] = true end
check("la seccion wifi existe", ids["wifi"] == true)
check("la seccion bluetooth existe", ids["bluetooth"] == true)
check("la seccion firewall existe", ids["firewall"] == true)
check("una seccion se busca por id", M.section("wifi") ~= nil)
check("una seccion desconocida no existe", M.section("nope") == nil)

-- ── 7. las validaciones (el service las usa antes del argv) ────────────────

check("un SSID valido", M.validSSID("Fides") == true)
check("un SSID con espacios es valido", M.validSSID("Mi Red") == true)
check("un SSID vacio no es valido", M.validSSID("") == false)
check("un SSID con salto no es valido", M.validSSID("a\nb") == false)
check("un SSID con NUL no es valido", M.validSSID("a\0b") == false)
check("un SSID de 33 caracteres no es valido", M.validSSID(string.rep("a", 33)) == false)
check("un SSID de 32 caracteres es valido", M.validSSID(string.rep("a", 32)) == true)
check("un SSID que no es texto no es valido", M.validSSID(7) == false)

check("una MAC valida", M.validAddress("31:92:D9:51:AF:84") == true)
check("una MAC con un digito de mas no es valida", M.validAddress("31:92:D9:51:AF:84:11") == false)
check("una MAC sin dos puntos no es valida", M.validAddress("3192D951AF84") == false)
check("una MAC con letras fuera de hex no es valida", M.validAddress("31:92:D9:51:AF:ZZ") == false)
check("una MAC vacia no es valida", M.validAddress("") == false)

check("un dispositivo valido", M.validDevice("wlan0") == true)
check("un dispositivo con guion es valido", M.validDevice("p2p-dev-wlan0") == true)
check("un dispositivo con espacio no es valido", M.validDevice("wlan 0") == false)
check("un dispositivo con punto y coma no es valido", M.validDevice("wlan0;rm") == false)
check("un dispositivo vacio no es valido", M.validDevice("") == false)

-- ── 8. el tipo de cifrado ───────────────────────────────────────────────────

check("WPA2 es wpa-psk", M.keyMgmt("WPA2") == "wpa-psk")
check("WPA2 WPA3 es wpa-psk", M.keyMgmt("WPA2 WPA3") == "wpa-psk")
check("WEP es wep", M.keyMgmt("WEP") == "wep")
check("una red abierta no necesita contrasena", M.needsPassword("") == false)
check("una red WPA necesita contrasena", M.needsPassword("WPA2 WPA3") == true)

-- ── 9. la senal ────────────────────────────────────────────────────────────

check("la senal maxima da 5 barras", M.signalBars(100) == 5)
check("la senal nula da 1 barra", M.signalBars(0) == 1)
check("la senal media da 3 barras", M.signalBars(50) == 3)
check("una senal que no es numero da 0 barras", M.signalBars("x") == 0)

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
