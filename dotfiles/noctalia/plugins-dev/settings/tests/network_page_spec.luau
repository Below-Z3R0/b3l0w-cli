--!nocheck
-- Spec de la pagina de Red (P2): render, navegacion entre secciones y las
-- reglas de la pagina:
--   * la contrasena va ENMASCARADA (password = true) y el panel no la
--     guarda en su estado: viaja en el pedido y el input se limpia al enviar;
--   * el firewall NO se ejecuta desde la pagina: la unica accion publica un
--     pedido de terminal;
--   * la pagina no habla con el host ni lanza procesos.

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

local function walk(node, visit)
	if type(node) ~= "table" then return end
	visit(node)
	for _, child in ipairs(node.children or {}) do
		walk(child, visit)
	end
end

local function nodesWhere(pred)
	local out = {}
	walk(captured.tree, function(node)
		if pred(node) then table.insert(out, node) end
	end)
	return out
end

local function nodeByKey(key)
	return nodesWhere(function(node) return node.props and node.props.key == key end)[1]
end

-- El input de la contrasena lleva un nonce en la `key` (el host solo siembra
-- el buffer al crear el control): se busca por prefijo.
local function passwordInput()
	return nodesWhere(function(node)
		local key = node.props and node.props.key
		return type(key) == "string" and string.find(key, "net:wifi:password:", 1, true) == 1
	end)[1]
end

local function hasText(text)
	return #nodesWhere(function(node) return node.props and node.props.text == text end) > 0
end

local function hasTextContaining(fragment)
	return #nodesWhere(function(node)
		local text = node.props and node.props.text
		return type(text) == "string" and string.find(text, fragment, 1, true) ~= nil
	end) > 0
end

local function lastRequest()
	local out = nil
	for _, item in ipairs(sent) do
		if item.key == keys.request then out = item.value end
	end
	return out
end

-- El estado publicado por el service: una red activa, una red abierta, dos
-- dispositivos bluetooth y el firewall activo.
local NET_STATE = {
	status = "ready",
	wifi = {
		list = {
			{ ssid = "Fides", signal = 85, security = "WPA2 WPA3", active = true },
			{ ssid = "CafeLibre", signal = 55, security = "", active = false },
			{ ssid = "CafePrivada", signal = 40, security = "WPA2", active = false },
		},
		device = "wlan0",
		connected = "Fides",
	},
	bluetooth = {
		devices = {
			{ address = "31:92:D9:51:AF:84", name = "Cubitt Headphones" },
			{ address = "11:22:33:44:55:66", name = "HP H23C Earbuds" },
		},
		info = {},
	},
	rfkill = { list = {}, blocked = nil },
	firewall = { state = "active", enabledAtBoot = true },
	updatedAt = 0,
}

-- ── 1. la pagina abre y muestra el estado ───────────────────────────────────

values[keys.network] = NET_STATE
screen.open({}, "float")
check("la home dibuja la grilla", hasText("home.card.kitty.title"))

-- La tarjeta de Red abre la pagina (no lanza procesos).
local antes = #sent
local redCard = nodeByKey("card:network")
check("la home tiene la tarjeta de Red", redCard ~= nil)
if redCard ~= nil then
	redCard.props.onClick()
	check("la tarjeta de Red abre la pagina", hasText("network.title"))
	check("abrir Red pide el estado al service", #sent == antes + 1, #sent - antes)
	local pedido = lastRequest()
	check("el pedido es network", pedido ~= nil and pedido.action == "network", pedido and pedido.action)
end

-- La seccion Wifi muestra la red activa y la abierta.
check("la seccion de redwifi se ve", hasText("network.wifi.title"))
check("la red activa aparece", hasText("Fides"))
check("la red abierta aparece", hasText("CafeLibre"))
check("la red abierta se marca", hasText("network.wifi.open"))
check("la red activa se marca", hasText("network.wifi.active"))
check("el dispositivo se ve", hasText("network.wifi.device"))

-- ── 2. las pestanas ────────────────────────────────────────────────────────

local btTab = nodeByKey("net:tab:bluetooth")
check("hay pestana de bluetooth", btTab ~= nil)
if btTab ~= nil then
	btTab.props.onClick()
	check("la seccion bluetooth se ve", hasText("network.bt.title"))
	check("los dispositivos se ven", hasText("Cubitt Headphones"))
	check("la direccion se ve", hasText("31:92:D9:51:AF:84"))
end

local fwTab = nodeByKey("net:tab:firewall")
check("hay pestana de firewall", fwTab ~= nil)
if fwTab ~= nil then
	fwTab.props.onClick()
	check("la seccion firewall se ve", hasText("network.firewall.title"))
	check("el firewall activo se ve", hasText("network.firewall.state.active"))
	check("el aviso de root se ve", hasText("network.firewall.note"))
	-- `/etc/ufw/ufw.conf` dice si queda habilitado al arrancar.
	check("el estado de arranque se ve", hasText("network.firewall.boot.yes"))
end

-- ── 3. el firewall NO se ejecuta: solo pide terminal ────────────────────────

antes = #sent
local fwStatus = nodeByKey("net:fw:status")
check("hay boton de estado del firewall", fwStatus ~= nil)
if fwStatus ~= nil then
	fwStatus.props.onClick()
	check("el firewall publica un pedido", #sent == antes + 1, #sent - antes)
	local pedido = lastRequest()
	check("el pedido es firewall-terminal", pedido ~= nil and pedido.action == "firewall-terminal", pedido and pedido.action)
	check("el pedido lleva el verbo", pedido ~= nil and pedido.verb == "status", pedido and pedido.verb)
	check("el pedido no lleva sudo", pedido ~= nil and pedido.sudo == nil)
	check("el pedido no lleva ufw", pedido ~= nil and pedido.ufw == nil)
end

-- Ningun pedido de la pagina trae un comando para ejecutar.
for _, item in ipairs(sent) do
	if item.key == keys.request then
		local value = item.value
		check("el pedido no lleva argv", type(value.argv) ~= "table")
		check("el pedido no lleva comando", value.command == nil and value.cmd == nil)
	end
end

-- ── 4. la contrasena: enmascarada, en el pedido y limpia ───────────────────

local wifiTab = nodeByKey("net:tab:wifi")
check("hay pestana de wifi", wifiTab ~= nil)
if wifiTab ~= nil then wifiTab.props.onClick() end

-- Elegir una red con clave muestra el bloque de contrasena.
local selectBtn = nodeByKey("net:wifi:select:CafePrivada")
check("la red con clave ofrece conectar", selectBtn ~= nil)
if selectBtn ~= nil then
	antes = #sent
	selectBtn.props.onClick()
	check("elegir una red no publica un pedido", #sent == antes, #sent - antes)
	local input = passwordInput()
	check("la red con clave pide contrasena", input ~= nil)
	if input ~= nil then
		local keyAntes = input.props.key
		check("el input de contrasena va enmascarado", input.props.password == true)
		check("el input de contrasena arranca vacio", input.props.value == "")
		-- Enviar la contrasena: viaja en el pedido y el input se limpia.
		antes = #sent
		input.props.onSubmit("clave-secreta")
		check("enviar publica un pedido", #sent == antes + 1, #sent - antes)
		local pedido = lastRequest()
		check("el pedido es wifi-connect", pedido ~= nil and pedido.action == "wifi-connect", pedido and pedido.action)
		check("el pedido lleva el SSID", pedido ~= nil and pedido.ssid == "CafePrivada", pedido and pedido.ssid)
		check("el pedido lleva la contrasena", pedido ~= nil and pedido.password == "clave-secreta", pedido and pedido.password)
		-- El input nuevo (nonce nuevo) arranca vacio: la contrasena no queda.
		local nuevo = passwordInput()
		check("el input se recrea al enviar", nuevo ~= nil and nuevo.props.key ~= keyAntes,
			nuevo and nuevo.props.key)
		check("el input nuevo va vacio", nuevo ~= nil and nuevo.props.value == "")
	end
end

-- Una red abierta se conecta de un clic, sin pedir contrasena.
local connectBtn = nodeByKey("net:wifi:connect:CafeLibre")
check("la red abierta ofrece conectar", connectBtn ~= nil)
if connectBtn ~= nil then
	antes = #sent
	connectBtn.props.onClick()
	check("conectar publica un pedido", #sent == antes + 1, #sent - antes)
	local pedido = lastRequest()
	check("el pedido es wifi-connect", pedido ~= nil and pedido.action == "wifi-connect", pedido and pedido.action)
	check("el pedido de una red abierta no lleva contrasena", pedido ~= nil and pedido.password == nil)
end

-- Desconectar pide el device: el service lo valida.
local discon = nodeByKey("net:wifi:disconnect:Fides")
check("la red activa ofrece desconectar", discon ~= nil)
if discon ~= nil then
	antes = #sent
	discon.props.onClick()
	local pedido = lastRequest()
	check("desconectar publica wifi-disconnect", pedido ~= nil and pedido.action == "wifi-disconnect", pedido and pedido.action)
	check("desconectar lleva el SSID", pedido ~= nil and pedido.ssid == "Fides", pedido and pedido.ssid)
end

-- ── 5. las acciones de bluetooth ───────────────────────────────────────────

if wifiTab ~= nil then wifiTab.props.onClick() end
local btTab2 = nodeByKey("net:tab:bluetooth")
if btTab2 ~= nil then btTab2.props.onClick() end

local btConnect = nodeByKey("net:bt:connect:31:92:D9:51:AF:84")
check("hay boton de conectar bluetooth", btConnect ~= nil)
if btConnect ~= nil then
	antes = #sent
	btConnect.props.onClick()
	local pedido = lastRequest()
	check("conectar bluetooth publica bt-connect", pedido ~= nil and pedido.action == "bt-connect", pedido and pedido.action)
	check("el pedido lleva la direccion", pedido ~= nil and pedido.address == "31:92:D9:51:AF:84", pedido and pedido.address)
end

local btForget = nodeByKey("net:bt:forget:11:22:33:44:55:66")
check("hay boton de olvidar", btForget ~= nil)
if btForget ~= nil then
	antes = #sent
	btForget.props.onClick()
	local pedido = lastRequest()
	check("olvidar publica bt-forget", pedido ~= nil and pedido.action == "bt-forget", pedido and pedido.action)
end

local btScan = nodeByKey("net:bt:scan")
check("hay boton de escanear bluetooth", btScan ~= nil)
if btScan ~= nil then
	antes = #sent
	btScan.props.onClick()
	local pedido = lastRequest()
	check("escanear bluetooth publica bt-scan", pedido ~= nil and pedido.action == "bt-scan", pedido and pedido.action)
end

-- ── 5b. P8g: contrasena con Conectar, red activa, bt.info, paginador ───────

if wifiTab ~= nil then wifiTab.props.onClick() end
-- La red activa no abre la tarjeta de contrasena al tocarla.
local cancelPwd = nodeByKey("net:wifi:cancel")
if cancelPwd ~= nil then cancelPwd.props.onClick() end
local activeRow = nodeByKey("net:wifi:row:Fides")
check("la fila de la red activa existe", activeRow ~= nil)
if activeRow ~= nil then activeRow.props.onClick() end
check("tocar la red activa no abre la tarjeta de contrasena", passwordInput() == nil)
local selectPriv = nodeByKey("net:wifi:select:CafePrivada")
check("la red con clave sigue ofreciendo conectar", selectPriv ~= nil)
if selectPriv ~= nil then selectPriv.props.onClick() end
local connectPassword = nodeByKey("net:wifi:connect")
check("la tarjeta de contrasena tiene boton Conectar", connectPassword ~= nil)
local pwdInput = passwordInput()
check("el input de contrasena tiene onChange para el borrador", pwdInput ~= nil and type(pwdInput.props.onChange) == "function")
antes = #sent
if connectPassword ~= nil then connectPassword.props.onClick() end
check("contrasena vacia no publica un pedido", #sent == antes, #sent - antes)
check("contrasena vacia muestra su mensaje propio", hasText("network.error.passwordEmpty"))
if pwdInput ~= nil then pwdInput.props.onChange("clave-boton") end
connectPassword = nodeByKey("net:wifi:connect")
if connectPassword ~= nil then connectPassword.props.onClick() end
local pwdReq = lastRequest()
check("el boton Conectar envia la contrasena escrita", pwdReq ~= nil and pwdReq.action == "wifi-connect" and pwdReq.password == "clave-boton", pwdReq and pwdReq.password)
check("el hint menciona Enter y Conectar", (function()
	local node = nodesWhere(function(n) return n.props and n.props.text == "network.wifi.passwordHint" end)[1]
	return node ~= nil
end)())
check("la lista de wifi tiene paginador", nodeByKey("net:wifi:pager") ~= nil)

-- Bluetooth con `bt.info`: chip conectado y acciones que corresponden.
local btWithInfo = {
	status = "ready",
	wifi = NET_STATE.wifi,
	bluetooth = {
		devices = NET_STATE.bluetooth.devices,
		info = {
			["31:92:D9:51:AF:84"] = { Connected = "yes", Paired = "yes" },
			["11:22:33:44:55:66"] = { Connected = "no", Paired = "no" },
		},
	},
	rfkill = { list = {}, blocked = nil },
	firewall = { state = "active", enabledAtBoot = false },
}
fire(keys.network, btWithInfo)
local btTabInfo = nodeByKey("net:tab:bluetooth")
if btTabInfo ~= nil then btTabInfo.props.onClick() end
check("bluetooth conectado muestra su chip", hasText("network.bt.connected"))
check("bluetooth conectado oculta Conectar", nodeByKey("net:bt:connect:31:92:D9:51:AF:84") == nil)
check("bluetooth conectado ofrece Desconectar", nodeByKey("net:bt:disconnect:31:92:D9:51:AF:84") ~= nil)
check("bluetooth no emparejado no ofrece Olvidar", nodeByKey("net:bt:forget:11:22:33:44:55:66") == nil)
check("la lista de bluetooth tiene paginador", nodeByKey("net:bt:pager") ~= nil)
local fwTabBoot = nodeByKey("net:tab:firewall")
if fwTabBoot ~= nil then fwTabBoot.props.onClick() end
check("el boot.no se ve", hasText("network.firewall.boot.no"))
check("el chip boot.no usa tono warn", (function()
	local labels = nodesWhere(function(n) return n.props and n.props.text == "network.firewall.boot.no" end)
	return labels[1] ~= nil and labels[1].props.color == theme.warn()
end)())
values[keys.network] = NET_STATE
fire(keys.network, NET_STATE)

-- ── 6. estados: cargando y error ───────────────────────────────────────────

screen.close()
values[keys.network] = { status = "loading" }
screen.open({}, "float")
local redCard2 = nodeByKey("card:network")
if redCard2 ~= nil then redCard2.props.onClick() end
check("sin estado la pagina dice que carga", hasText("network.loading"))

values[keys.network] = { status = "error", message = "boom" }
fire(keys.network, values[keys.network])
check("un error se ve en la pagina", hasText("network.error.title"))

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
