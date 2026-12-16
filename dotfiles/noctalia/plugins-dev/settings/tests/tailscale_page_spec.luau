--!nocheck
-- Spec de la pagina de Tailscale (P7): la tarjeta de la home abre la pagina,
-- render de estado/nodos, acciones de usuario y fallback a terminal para
-- root/login, estados de carga/error, Escape y reglas del panel.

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

local RUNNING = {
	status = "ready",
	rootRequired = false,
	data = {
		backendState = "Running",
		version = "1.106.5",
		authUrl = "",
		tailnet = "below-z3r0.github",
		magicDns = "tail19b928.ts.net",
		magicDnsEnabled = true,
		ips = { "100.120.59.1", "fd7a:115c:a1e0::9301:3bd7" },
		self = { name = "parallel-cachyos", dnsName = "parallel-cachyos.tail19b928.ts.net", os = "linux", ip = "100.120.59.1", keyExpiry = "2027-03-15T07:34:23Z" },
		peers = {
			{ id = "nHDph", name = "A17 de Aleeza", dnsName = "a17-de-aleeza.tail19b928.ts.net", os = "android", online = false, lastSeen = "2026-11-12T07:02:52.1Z", ip = "100.79.103.57", relay = "mia" },
			{ id = "nsQe", name = "Redmi Note 13 Pro 5G", dnsName = "redmi-note-13-pro-5g.tail19b928.ts.net", os = "android", online = true, lastSeen = "2026-12-14T12:51:52.1Z", ip = "100.101.43.56", curAddr = "192.168.0.40:40373", relay = "mia" },
		},
		onlineCount = 1,
		peerCount = 2,
		health = {},
		prefs = {
			["accept-dns"] = "true", ["accept-routes"] = "true",
			["advertise-exit-node"] = "false", ["ssh"] = "false",
			["shields-up"] = "false", ["auto-update"] = "false",
			["update-check"] = "true", ["exit-node-allow-lan-access"] = "false",
			["exit-node"] = "", hostname = "", operator = "tester",
		},
	},
	updatedAt = 0,
}

values[keys.snapshot] = { backend = { available = true, version = "0.1.0" }, updatedAt = 0 }
values[keys.tailscale] = RUNNING
screen.open({}, "float")
check("la home dibuja la grilla", hasText("home.card.kitty.title"))
check("la home conserva 13 tarjetas", #nodesWhere(function(n) local k = n.props and n.props.key; return type(k) == "string" and string.sub(k, 1, 5) == "card:" end) == 13)

-- ── 1. la tarjeta abre la pagina y pide el estado ──────────────────────────

local card = nodeByKey("card:tailscale")
check("la home tiene la tarjeta de Tailscale", card ~= nil)
local antes = #sent
if card ~= nil then
	card.props.onClick()
	check("la tarjeta abre la pagina", hasText("tailscale.title"))
	check("abrir Tailscale pide estado, preferencias y serve", #sent == antes + 3, #sent - antes)
	local sawState, sawPrefs, sawServe = false, false, false
	for _, item in ipairs(sent) do
		if item.key == keys.request and item.value.action == "tailscale" then sawState = true end
		if item.key == keys.request and item.value.action == "tailscale-prefs" then sawPrefs = true end
		if item.key == keys.request and item.value.action == "tailscale-serve-status" then sawServe = true end
	end
	check("pide tailscale status", sawState)
	check("pide tailscale get", sawPrefs)
	check("pide tailscale serve status", sawServe)
	local pedido = lastRequest()
	check("el ultimo pedido es tailscale-serve-status", pedido ~= nil and pedido.action == "tailscale-serve-status", pedido and pedido.action)
	check("el pedido no lleva target", pedido ~= nil and pedido.target == nil)
end

-- Estado propio y nodos.
check("el estado Running se ve", hasText("tailscale.state.running"))
check("la version se ve", hasText("1.106.5"))
check("el hostname se ve", hasText("parallel-cachyos"))
check("la IP propia se ve", hasTextContaining("100.120.59.1"))
check("el tailnet se ve", hasText("below-z3r0.github"))
check("el nodo A17 se ve", hasText("A17 de Aleeza"))
check("la IP del nodo se ve", hasText("100.79.103.57"))
check("el SO del nodo se ve", hasText("android"))
check("el chip online se ve", hasText("tailscale.nodes.online"))
check("el chip offline se ve", hasText("tailscale.nodes.offline"))
check("la ultima vez del nodo se ve", hasText("tailscale.nodes.lastSeen"))
check("el contador de nodos se ve", hasTextContaining("tailscale.nodes.count"))

-- P8d-2: seccion Serve/Funnel solo lectura, vacia por defecto.
check("se ve la seccion Serve/Funnel", hasText("tailscale.serve.title"))
check("sin configurar muestra el vacio", hasText("tailscale.serve.empty"))
check("la seccion avisa solo lectura", hasText("tailscale.serve.readOnly"))
local serveRefresh = nodeByKey("ts:serve-refresh")
check("hay boton Refrescar de serve", serveRefresh ~= nil)
if serveRefresh ~= nil then
	serveRefresh.props.onClick()
	local pedido = lastRequest()
	check("Refrescar serve publica tailscale-serve-status", pedido ~= nil and pedido.action == "tailscale-serve-status", pedido and pedido.action)
end

-- Conectado: Desconectar y terminal.
local down = nodeByKey("ts:down")
check("conectado ofrece desconectar", down ~= nil)
if down ~= nil then
	antes = #sent
	down.props.onClick()
	check("desconectar pide confirmacion", #sent == antes, #sent - antes)
	check("aparece el aviso de desconectar", hasText("tailscale.action.downConfirm"))
	local confirmBtn = nodeByKey("ts:down-confirm")
	check("hay boton de confirmar desconexion", confirmBtn ~= nil)
	if confirmBtn ~= nil then
		confirmBtn.props.onClick()
		local pedido = lastRequest()
		check("confirmar publica tailscale-down", pedido ~= nil and pedido.action == "tailscale-down", pedido and pedido.action)
		check("desconectar no pide terminal", pedido ~= nil and pedido.terminal == nil)
	end
end
local terminal = nodeByKey("ts:terminal")
check("hay boton de terminal", terminal ~= nil)
if terminal ~= nil then
	antes = #sent
	terminal.props.onClick()
	local pedido = lastRequest()
	check("terminal de conectado publica tailscale-down con terminal", pedido ~= nil and pedido.action == "tailscale-down" and pedido.terminal == true, pedido and pedido.action)
end

-- ── 2. desconectado: Conectar publica tailscale-up ─────────────────────────

local STOPPED = {
	status = "ready",
	rootRequired = false,
	data = { backendState = "Stopped", version = "1.106.5", authUrl = "", ips = {}, self = {}, peers = {}, onlineCount = 0, health = {} },
	updatedAt = 1,
}
fire(keys.tailscale, STOPPED)
check("Stopped se ve", hasText("tailscale.state.stopped"))
check("sin peers se ve el vacio", hasText("tailscale.nodes.empty"))
local up = nodeByKey("ts:up")
check("desconectado ofrece conectar", up ~= nil)
if up ~= nil then
	up.props.onClick()
	local pedido = lastRequest()
	check("conectar publica tailscale-up", pedido ~= nil and pedido.action == "tailscale-up", pedido and pedido.action)
	check("conectar no pide terminal", pedido ~= nil and pedido.terminal == nil)
end

-- ── 3. pide root: aviso y terminal ─────────────────────────────────────────

local ROOT = {
	status = "ready",
	rootRequired = true,
	error = "tailscale.error.root",
	data = { backendState = "Stopped", version = "1.106.5", authUrl = "", ips = {}, self = {}, peers = {}, onlineCount = 0, health = {} },
	updatedAt = 2,
}
fire(keys.tailscale, ROOT)
check("el aviso de root se ve", hasText("tailscale.rootNote"))
check("el error de root se ve en la cabecera", hasText("tailscale.error.root"))
check("con root aparece la tarjeta operator", hasText("tailscale.operator.title"))
check("el comando operator es copiable", hasTextContaining("tailscale set --operator="))
local rootTerm = nodeByKey("ts:terminal")
check("con root hay boton de terminal", rootTerm ~= nil)
if rootTerm ~= nil then
	rootTerm.props.onClick()
	local pedido = lastRequest()
	check("terminal con root publica tailscale-up terminal", pedido ~= nil and pedido.action == "tailscale-up" and pedido.terminal == true, pedido and pedido.action)
end
check("con root no ofrece Conectar directo", nodeByKey("ts:up") == nil)

-- ── 4. login pendiente: AuthURL y terminal ─────────────────────────────────

local LOGIN = {
	status = "ready",
	rootRequired = false,
	data = { backendState = "NeedsLogin", version = "1.106.5", authUrl = "https://login.tailscale.com/a/x", ips = {}, self = {}, peers = {}, onlineCount = 0, health = {} },
	updatedAt = 3,
}
fire(keys.tailscale, LOGIN)
check("NeedsLogin se ve", hasText("tailscale.state.needsLogin"))
check("el aviso de login se ve", hasText("tailscale.authPending"))
check("no ofrece conectar directo con login pendiente", nodeByKey("ts:up") == nil)
local login = nodeByKey("ts:login")
check("ofrece login en terminal", login ~= nil)
if login ~= nil then
	login.props.onClick()
	local pedido = lastRequest()
	check("login publica tailscale-up terminal", pedido ~= nil and pedido.action == "tailscale-up" and pedido.terminal == true, pedido and pedido.action)
end

-- ── 4b. P8d-1: prefs, operator, netcheck, ping, copiar, KeyExpiry, health ──

local FULL = {
	status = "ready",
	rootRequired = false,
	data = {
		backendState = "Running", version = "1.106.5", authUrl = "",
		tailnet = "below-z3r0.github", magicDns = "tail19b928.ts.net", magicDnsEnabled = true,
		ips = { "100.120.59.1", "fd7a::1" },
		self = { name = "parallel-cachyos", dnsName = "parallel-cachyos.tail19b928.ts.net", os = "linux", ip = "100.120.59.1", keyExpiry = "1970-01-02T00:00:00Z" },
		peers = {
			{ id = "n1", name = "Salida", dnsName = "exit.tail.ts.net", os = "linux", online = true, ip = "100.101.43.56", exitNodeOption = true, curAddr = "192.168.0.40:1", relay = "mia" },
			{ id = "n2", name = "A17", dnsName = "a17.tail.ts.net", os = "android", online = false, ip = "100.79.103.57", relay = "mia" },
		},
		onlineCount = 1, peerCount = 2, health = { "warning: key expiring" },
		prefs = {
			["accept-dns"] = "true", ["accept-routes"] = "false",
			["advertise-exit-node"] = "false", ["ssh"] = "true",
			["shields-up"] = "false", ["auto-update"] = "false",
			["update-check"] = "true", ["exit-node-allow-lan-access"] = "false",
			["exit-node"] = "100.101.43.56", hostname = "parallel-cachyos", operator = "",
		},
		netcheck = { udp = true, ipv4 = true, ipv6 = false, upnp = true, mappingVaries = false, derp = "Miami (mia 70.7ms)" },
		ping = { target = "100.101.43.56", ok = true, text = "pong from Salida via 192.168.0.40 in 12ms" },
	},
	updatedAt = 9,
}
fire(keys.tailscale, FULL)
check("se ve la seccion de preferencias", hasText("tailscale.prefs.title"))
check("se ve DNSName", hasText("parallel-cachyos.tail19b928.ts.net"))
check("se ve KeyExpiry", hasText("1970-01-02"))
check("avisa KeyExpiry < 15 dias", nodeByKey("ts:key-expiry-warning") ~= nil)
check("banner Health visible", hasText("warning: key expiring"))
check("se ve UDP del netcheck", hasText("tailscale.netcheck.udp"))
check("se ve DERP del netcheck", hasText("Miami (mia 70.7ms)"))
check("se ve ruta directa del peer", hasText("192.168.0.40:1"))
local pingLabel = nodeByKey("ts:ping-result")
check("se ve el resultado del ping", pingLabel ~= nil and string.find(tostring(pingLabel.props.text), "pong from Salida", 1, true) ~= nil)

local sshToggle = nodeByKey("ts:pref:ssh")
check("toggle ssh existe y esta checked", sshToggle ~= nil and sshToggle.props.checked == true)
if sshToggle ~= nil then
	antes = #sent
	sshToggle.props.onChange(false)
	local pedido = lastRequest()
	check("toggle publica tailscale-set ssh", pedido ~= nil and pedido.action == "tailscale-set" and pedido.key == "ssh" and pedido.value == false, pedido and pedido.action)
	check("toggle agrego un pedido", #sent == antes + 1)
end

local exitSelect = nodeByKey("ts:pref:exit-node")
check("select de exit node existe", exitSelect ~= nil)
if exitSelect ~= nil then
	local options = exitSelect.props.options or {}
	check("select tiene Ninguno + peer", #options == 2, #options)
	check("select marca el exit actual", exitSelect.props.selectedIndex == 1, exitSelect.props.selectedIndex)
	exitSelect.props.onChange(0, "Ninguno")
	local pedido = lastRequest()
	check("elegir Ninguno limpia exit-node", pedido ~= nil and pedido.action == "tailscale-set" and pedido.key == "exit-node" and pedido.value == "", pedido and pedido.value)
	exitSelect.props.onChange(1, "Salida (100.101.43.56)")
	pedido = lastRequest()
	check("elegir peer manda su IP", pedido ~= nil and pedido.key == "exit-node" and pedido.value == "100.101.43.56", pedido and pedido.value)
end

local hostInput = nodeByKey("ts:pref-hostname")
check("input de hostname existe", hostInput ~= nil)
if hostInput ~= nil then
	antes = #sent
	hostInput.props.onSubmit("mal nodo")
	check("hostname invalido no publica", #sent == antes, #sent - antes)
	hostInput.props.onSubmit("nuevo-nodo")
	local pedido = lastRequest()
	check("hostname valido publica tailscale-set", pedido ~= nil and pedido.action == "tailscale-set" and pedido.key == "hostname" and pedido.value == "nuevo-nodo", pedido and pedido.key)
end

check("la fila operator dice sin operador", hasText("tailscale.prefs.operatorNone"))
local opTerm = nodeByKey("ts:operator-terminal")
check("hay boton de terminal de operator", opTerm ~= nil)
if opTerm ~= nil then
	opTerm.props.onClick()
	local pedido = lastRequest()
	check("operator terminal publica su accion", pedido ~= nil and pedido.action == "tailscale-operator-terminal", pedido and pedido.action)
end
local opCopy = nodeByKey("ts:operator-copy")
check("hay boton de copiar comando operator", opCopy ~= nil)
if opCopy ~= nil then
	opCopy.props.onClick()
	check("copiar comando deja resultado", hasText("tailscale.copied"))
end

local netcheckBtn = nodeByKey("ts:netcheck")
check("hay boton de analizar red", netcheckBtn ~= nil)
if netcheckBtn ~= nil then
	netcheckBtn.props.onClick()
	local pedido = lastRequest()
	check("analizar red publica tailscale-netcheck", pedido ~= nil and pedido.action == "tailscale-netcheck", pedido and pedido.action)
end

local pingBtn = nodeByKey("ts:ping:n1")
check("hay boton de ping por peer", pingBtn ~= nil)
if pingBtn ~= nil then
	pingBtn.props.onClick()
	local pedido = lastRequest()
	check("ping publica target del peer", pedido ~= nil and pedido.action == "tailscale-ping" and pedido.target == "100.101.43.56", pedido and pedido.target)
end
local copyIpBtn = nodeByKey("ts:copy-ip:n1")
check("hay boton de copiar IP del peer", copyIpBtn ~= nil)
if copyIpBtn ~= nil then
	copyIpBtn.props.onClick()
	check("copiar IP deja resultado", hasText("tailscale.copied"))
end
check("hay boton de copiar DNSName del peer", nodeByKey("ts:copy-dns:n1") ~= nil)

-- Sin exit nodes: select deshabilitado y aviso.
local NOEXIT = {
	status = "ready", rootRequired = false,
	data = {
		backendState = "Running", version = "1.106.5", authUrl = "", tailnet = "t", magicDns = "m", ips = { "100.120.59.1" },
		self = { name = "parallel-cachyos", dnsName = "x.tail.ts.net", ip = "100.120.59.1" },
		peers = {}, onlineCount = 0, peerCount = 0, health = {},
		prefs = { ["accept-dns"] = "true", ["exit-node"] = "", operator = "tester" },
	},
	updatedAt = 10,
}
fire(keys.tailscale, NOEXIT)
check("sin exit nodes se avisa", hasText("tailscale.prefs.noExitNodes"))
local noExitSelect = nodeByKey("ts:pref:exit-node")
check("sin exit nodes el select queda deshabilitado", noExitSelect ~= nil and noExitSelect.props.enabled == false)

-- P8d-2: Serve/Funnel con puertos y chip de Funnel publico (solo lectura).
local WITH_SERVE = {
	status = "ready", rootRequired = false,
	data = {
		backendState = "Running", version = "1.106.5", authUrl = "", tailnet = "t", magicDns = "m", ips = { "100.120.59.1" },
		self = { name = "parallel-cachyos", dnsName = "x.tail.ts.net", ip = "100.120.59.1" },
		peers = {}, onlineCount = 0, peerCount = 0, health = {},
		prefs = { ["accept-dns"] = "true", ["exit-node"] = "", operator = "tester" },
		serve = {
			configured = true,
			count = 2,
			entries = {
				{ port = "443", host = "host.tail.ts.net", path = "/", target = "http://127.0.0.1:8080", mode = "https", funnel = true },
				{ port = "8443", host = "host.tail.ts.net", path = "/", target = "http://127.0.0.1:9090", mode = "https", funnel = false },
			},
		},
	},
	updatedAt = 11,
}
fire(keys.tailscale, WITH_SERVE)
check("Serve configurado muestra filas", nodeByKey("ts:serve:1") ~= nil and nodeByKey("ts:serve:2") ~= nil)
check("Serve muestra puerto y destino", hasText(":443") and hasTextContaining("127.0.0.1:8080"))
check("Serve muestra chip Funnel publico", hasText("tailscale.serve.funnel"))
check("Serve configurado no muestra el vacio", not hasText("tailscale.serve.empty"))
check("Serve no tiene botones de mutacion", nodeByKey("ts:serve-reset") == nil and nodeByKey("ts:serve-add") == nil)

-- P8d-3/4: con operator aparece el alta por puerto y las avanzadas; sin
-- operator (env.USER vacio en este spec) la seccion es solo lectura.
check("sin operator la seccion serve es solo lectura", hasText("tailscale.serve.readOnly"))
check("sin operator no hay form de serve", nodeByKey("ts:serve-add") == nil)
check("sin operator avanzado pide operator", hasText("tailscale.adv.operatorNeeded"))

env.USER = "tester"
fire(keys.tailscale, WITH_SERVE)
check("con operator aparece el form de serve", nodeByKey("ts:serve-add") ~= nil)
check("con operator cada fila tiene Apagar", nodeByKey("ts:serve-off:1") ~= nil and nodeByKey("ts:serve-off:2") ~= nil)
check("con operator se ve la seccion avanzada", hasText("tailscale.adv.title"))
check("con operator hay input de rutas", nodeByKey("ts:adv-routes") ~= nil)
check("con operator hay select de netfilter", nodeByKey("ts:adv-netfilter") ~= nil)
check("con operator hay toggles avanzados", nodeByKey("ts:adv-toggle:snat-subnet-routes") ~= nil and nodeByKey("ts:adv-toggle:stateful-filtering") ~= nil)
check("con operator se ve el aviso de riesgo", hasText("tailscale.adv.risk"))

-- Funnel: select + puertos + Agregar pide confirmacion; confirmar publica confirm=true.
local kindSel = nodeByKey("ts:serve-kind")
check("select de kind existe", kindSel ~= nil)
if kindSel ~= nil then
	kindSel.props.onChange(1, "Funnel")
	check("elegir funnel cambia el kind", kindSel ~= nil and nodeByKey("ts:serve-kind") ~= nil)
	local curKind = nodeByKey("ts:serve-kind")
	check("funnel queda seleccionado", curKind ~= nil and curKind.props.selectedIndex == 1, curKind and curKind.props.selectedIndex)
	nodeByKey("ts:serve-port").props.onChange("8443")
	nodeByKey("ts:serve-local").props.onChange("9090")
	antes = #sent
	nodeByKey("ts:serve-add").props.onClick()
	check("Agregar no publica directo: pide confirmacion", #sent == antes, #sent - antes)
	check("aparece confirmacion de Funnel", nodeByKey("ts:serve-confirm") ~= nil and hasText("tailscale.serve.confirmFunnel"))
	nodeByKey("ts:serve-confirm").props.onClick()
	local pedido = lastRequest()
	check("confirmar funnel publica tailscale-serve-set", pedido ~= nil and pedido.action == "tailscale-serve-set" and pedido.kind == "funnel" and pedido.port == "8443" and pedido.target == "http://127.0.0.1:9090", pedido and pedido.action)
	check("funnel lleva confirm=true", pedido ~= nil and pedido.confirm == true)
end

-- Serve no-funnel: puerto invalido no abre confirmacion; valido confirma.
fire(keys.tailscale, WITH_SERVE)
nodeByKey("ts:serve-kind").props.onChange(0, "Serve")
nodeByKey("ts:serve-port").props.onChange("70000")
nodeByKey("ts:serve-local").props.onChange("8080")
antes = #sent
nodeByKey("ts:serve-add").props.onClick()
check("puerto invalido no pide confirmacion", #sent == antes and nodeByKey("ts:serve-confirm") == nil)
nodeByKey("ts:serve-port").props.onChange("443")
nodeByKey("ts:serve-local").props.onChange("8080")
nodeByKey("ts:serve-add").props.onClick()
check("serve pide confirmacion", nodeByKey("ts:serve-confirm") ~= nil and hasText("tailscale.serve.confirmServe"))
nodeByKey("ts:serve-confirm").props.onClick()
local servePedido = lastRequest()
check("serve-set publica kind serve", servePedido ~= nil and servePedido.action == "tailscale-serve-set" and servePedido.kind == "serve" and servePedido.port == "443" and servePedido.target == "http://127.0.0.1:8080", servePedido and servePedido.action)
check("serve no exige confirm en payload", servePedido ~= nil and servePedido.confirm == nil)

-- Apagar fila: confirmacion y accion.
fire(keys.tailscale, WITH_SERVE)
nodeByKey("ts:serve-off:1").props.onClick()
check("Apagar pide confirmacion", nodeByKey("ts:serve-off-confirm") ~= nil and hasText("tailscale.serve.offConfirm"))
antes = #sent
nodeByKey("ts:serve-off-cancel").props.onClick()
check("cancelar Apagar no publica", #sent == antes)
nodeByKey("ts:serve-off:2").props.onClick()
nodeByKey("ts:serve-off-confirm").props.onClick()
local offPedido = lastRequest()
check("confirmar Apagar publica tailscale-serve-off", offPedido ~= nil and offPedido.action == "tailscale-serve-off" and offPedido.kind == "serve" and offPedido.port == "8443", offPedido and offPedido.action)

-- Avanzado: CIDR invalido no pide confirmacion; valido confirma y publica.
fire(keys.tailscale, WITH_SERVE)
local routesInput = nodeByKey("ts:adv-routes")
check("input de rutas existe", routesInput ~= nil)
if routesInput ~= nil then
	antes = #sent
	routesInput.props.onSubmit("10.0.0.0/99")
	check("CIDR invalido no pide confirmacion", #sent == antes and nodeByKey("ts:adv-confirm") == nil)
	routesInput.props.onChange("10.0.0.0/8,192.168.0.0/24")
	routesInput = nodeByKey("ts:adv-routes")
	routesInput.props.onSubmit("10.0.0.0/8,192.168.0.0/24")
	check("CIDR valido pide confirmacion", nodeByKey("ts:adv-confirm") ~= nil and hasText("tailscale.adv.confirm"))
	nodeByKey("ts:adv-confirm").props.onClick()
	local advPedido = lastRequest()
	check("confirmar rutas publica tailscale-set-adv", advPedido ~= nil and advPedido.action == "tailscale-set-adv" and advPedido.key == "advertise-routes" and advPedido.value == "10.0.0.0/8,192.168.0.0/24", advPedido and advPedido.action)
end

local netSel = nodeByKey("ts:adv-netfilter")
check("select netfilter existe", netSel ~= nil)
if netSel ~= nil then
	netSel.props.onChange(2, "off")
	check("elegir netfilter pide confirmacion", nodeByKey("ts:adv-confirm") ~= nil)
	nodeByKey("ts:adv-confirm").props.onClick()
	local nfPedido = lastRequest()
	check("confirmar netfilter publica off", nfPedido ~= nil and nfPedido.action == "tailscale-set-adv" and nfPedido.key == "netfilter-mode" and nfPedido.value == "off", nfPedido and nfPedido.value)
end

local snatToggle = nodeByKey("ts:adv-toggle:snat-subnet-routes")
check("toggle snat existe", snatToggle ~= nil)
if snatToggle ~= nil then
	snatToggle.props.onChange(false)
	check("toggle snat pide confirmacion", nodeByKey("ts:adv-confirm") ~= nil)
	nodeByKey("ts:adv-cancel").props.onClick()
	check("cancelar avanzada cierra confirmacion", nodeByKey("ts:adv-confirm") == nil)
	nodeByKey("ts:adv-toggle:stateful-filtering").props.onChange(true)
	nodeByKey("ts:adv-confirm").props.onClick()
	local stPedido = lastRequest()
	check("confirmar stateful publica bool", stPedido ~= nil and stPedido.action == "tailscale-set-adv" and stPedido.key == "stateful-filtering" and stPedido.value == true, stPedido and stPedido.key)
end

-- ── 5. navegacion: Escape vuelve a la home ─────────────────────────────────

screen.onKey("Escape", true)
check("Escape vuelve a la home", hasText("home.card.kitty.title"))

-- ── 6. estados de carga y error ────────────────────────────────────────────

screen.close()
values[keys.tailscale] = { status = "loading" }
screen.open({}, "float")
local card2 = nodeByKey("card:tailscale")
if card2 ~= nil then card2.props.onClick() end
check("sin estado la pagina dice que carga", hasText("tailscale.loading"))

values[keys.tailscale] = { status = "error", message = "boom" }
fire(keys.tailscale, values[keys.tailscale])
check("un error se ve en la pagina", hasText("tailscale.error.title"))
check("el error trae detalle", hasText("boom"))

-- ── 7. ningun pedido lleva comando ni argv ─────────────────────────────────

for _, item in ipairs(sent) do
	if item.key == keys.request then
		local value = item.value
		check("el pedido de Tailscale no lleva argv", value.argv == nil)
		check("el pedido de Tailscale no lleva comando", value.command == nil and value.cmd == nil)
		check("el pedido de Tailscale no lleva sudo", value.sudo == nil)
	end
end

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
