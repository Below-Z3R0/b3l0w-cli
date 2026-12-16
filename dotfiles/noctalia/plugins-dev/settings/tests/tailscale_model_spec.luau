--!nocheck
-- Spec del modelo puro de Tailscale (P7): parseo de `tailscale status --json`
-- con la forma real medida (1.106.5), estados, tonos, ultima vez, deteccion
-- de root y validaciones.

local M = tailscaleModel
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

-- Forma real medida en wayland-1 (2026-12-14): 2 peers android offline,
-- Self Running, dos IPs, tailnet y MagicDNS.
local REAL = {
	Version = "1.106.5",
	BackendState = "Running",
	AuthURL = "",
	TailscaleIPs = { "100.120.59.1", "fd7a:115c:a1e0::9301:3bd7" },
	Self = {
		ID = "nMACAru53111CNTRL",
		HostName = "parallel-cachyos",
		DNSName = "parallel-cachyos.tail19b928.ts.net.",
		OS = "linux",
		Online = true,
		TailscaleIPs = { "100.120.59.1", "fd7a:115c:a1e0::9301:3bd7" },
		Relay = "mia",
		ExitNode = false,
	},
	Health = {},
	CurrentTailnet = { Name = "below-z3r0.github", MagicDNSSuffix = "tail19b928.ts.net", MagicDNSEnabled = true },
	MagicDNSSuffix = "tail19b928.ts.net",
	Peer = {
		["nodekey:3225"] = {
			ID = "nsQeB4wxHj11CNTRL",
			HostName = "Redmi Note 13 Pro 5G",
			DNSName = "redmi-note-13-pro-5g.tail19b928.ts.net.",
			OS = "android",
			Online = false,
			LastSeen = "2026-12-14T12:51:52.1Z",
			TailscaleIPs = { "100.101.43.56", "fd7a:115c:a1e0::ee32:2b39" },
			Relay = "mia",
			ExitNode = false,
		},
		["nodekey:4ccf"] = {
			ID = "nHDphEYaQn11CNTRL",
			HostName = "A17 de Aleeza",
			DNSName = "a17-de-aleeza.tail19b928.ts.net.",
			OS = "android",
			Online = false,
			LastSeen = "2026-11-12T07:02:52.1Z",
			TailscaleIPs = { "100.79.103.57", "fd7a:115c:a1e0::bc32:673a" },
			Relay = "mia",
			ExitNode = false,
		},
	},
}

local parsed = M.parseStatus(REAL)
check("parsea la tabla real", parsed ~= nil)
check("backendState Running", parsed.backendState == "Running", parsed.backendState)
check("version 1.106.5", parsed.version == "1.106.5", parsed.version)
check("sin AuthURL", parsed.authUrl == "")
check("dos IPs propias", #parsed.ips == 2, #parsed.ips)
check("IP propia IPv4", parsed.ips[1] == "100.120.59.1", parsed.ips[1])
check("Self hostname", parsed.self.name == "parallel-cachyos", parsed.self.name)
check("Self OS", parsed.self.os == "linux", parsed.self.os)
check("Self DNS sin punto final", parsed.self.dnsName == "parallel-cachyos.tail19b928.ts.net", parsed.self.dnsName)
check("Self ip", parsed.self.ip == "100.120.59.1", parsed.self.ip)
check("tailnet", parsed.tailnet == "below-z3r0.github", parsed.tailnet)
check("MagicDNS", parsed.magicDns == "tail19b928.ts.net", parsed.magicDns)
check("dos peers", #parsed.peers == 2, #parsed.peers)
check("peers ordenados por nombre (A17 primero)", parsed.peers[1].name == "A17 de Aleeza", parsed.peers[1] and parsed.peers[1].name)
check("peer ip", parsed.peers[1].ip == "100.79.103.57", parsed.peers[1].ip)
check("peer dns sin punto", parsed.peers[1].dnsName == "a17-de-aleeza.tail19b928.ts.net", parsed.peers[1].dnsName)
check("peer OS", parsed.peers[1].os == "android", parsed.peers[1].os)
check("peer offline", parsed.peers[1].online == false)
check("onlineCount 0", parsed.onlineCount == 0, parsed.onlineCount)
check("peerCount 2", parsed.peerCount == 2, parsed.peerCount)
check("connected true en Running", M.connected(parsed) == true)
check("authPending false", M.authPending(parsed) == false)

-- Un peer online se ordena primero aunque el nombre vaya despues.
REAL.Peer["nodekey:3225"].Online = true
local conOnline = M.parseStatus(REAL)
check("el peer online va primero", conOnline.peers[1].name == "Redmi Note 13 Pro 5G", conOnline.peers[1] and conOnline.peers[1].name)
check("onlineCount 1", conOnline.onlineCount == 1, conOnline.onlineCount)

-- Login pendiente: AuthURL no vacia.
local needLogin = M.parseStatus({
	BackendState = "NeedsLogin",
	AuthURL = "https://login.tailscale.com/a/abc123",
	Self = { HostName = "parallel-cachyos", OS = "linux" },
	Peer = {},
})
check("NeedsLogin parsea", needLogin ~= nil and needLogin.backendState == "NeedsLogin")
check("authPending true con AuthURL", M.authPending(needLogin) == true)
check("NeedsLogin no cuenta como conectado", M.connected(needLogin) == false)
check("authPending false si no hay tabla", M.authPending(nil) == false)

-- Una tabla vacia o sin BackendState no es un status valido.
check("tabla vacia => nil", M.parseStatus({}) == nil)
check("sin BackendState => nil", M.parseStatus({ Self = { HostName = "x" } }) == nil)
check("no tabla => nil", M.parseStatus("texto") == nil)

-- Estados y tonos.
check("stateKey Running", M.stateKey("Running") == "running")
check("stateKey Stopped", M.stateKey("Stopped") == "stopped")
check("stateKey NeedsLogin", M.stateKey("NeedsLogin") == "needsLogin")
check("stateKey NeedsMachineAuth", M.stateKey("NeedsMachineAuth") == "needsMachineAuth")
check("stateKey Starting", M.stateKey("Starting") == "starting")
check("stateKey NoState", M.stateKey("NoState") == "noState")
check("stateKey desconocido => other", M.stateKey("Raro") == "other")
check("tono Running ok", M.stateTone("Running") == "ok")
check("tono Stopped muted", M.stateTone("Stopped") == "muted")
check("tono Starting accent", M.stateTone("Starting") == "accent")
check("tono NeedsLogin warn", M.stateTone("NeedsLogin") == "warn")

-- Ultima vez: ISO con Z / offset / fecha cero / vacio.
check("formatLastSeen ISO Z", M.formatLastSeen("2026-11-12T07:02:52.1Z") == "2026-11-12 07:02", M.formatLastSeen("2026-11-12T07:02:52.1Z"))
check("formatLastSeen fecha cero => vacio", M.formatLastSeen("0001-01-01T00:00:00Z") == "")
check("formatLastSeen vacio", M.formatLastSeen("") == "")
check("formatLastSeen basura", M.formatLastSeen("ayer") == "")

-- Version del CLI (fallback) y nombre corto.
check("parseVersion primera linea", M.parseVersion("1.106.5\n  tailscale commit: abc\n") == "1.106.5")
check("parseVersion sin version", M.parseVersion("ruido") == "")
check("shortName quita punto final", M.shortName("x.ts.net.") == "x.ts.net")

-- IPs resumidas.
check("ipSummary con dos IPs", M.ipSummary({ "100.120.59.1", "fd7a::1" }) == "100.120.59.1 · fd7a::1")
check("ipSummary limitado a max", M.ipSummary({ "a", "b", "c" }, 1) == "a")
check("ipSummary vacio", M.ipSummary({}) == "")

-- rootRequired: mensajes reales de tailscaled cuando el usuario no es operador.
check("rootRequired access denied", M.rootRequired(1, "", "access denied: tailscale up requires root or operator") == true)
check("rootRequired must be run as root", M.rootRequired(1, "", "must be run as root") == true)
check("rootRequired permission denied", M.rootRequired(1, "", "permission denied") == true)
check("rootRequired falso para otro error", M.rootRequired(1, "", "network is unreachable") == false)
check("rootRequired vacio", M.rootRequired(1, "", "") == false)

check("validVerb up", M.validVerb("up") == true)
check("validVerb down", M.validVerb("down") == true)
check("validVerb invalido", M.validVerb("login") == false)
check("validVerb no string", M.validVerb(nil) == false)

-- ── P8d-1: preferencias, operator, netcheck, hostname, expiry, ping ───────

local GET_REAL = table.concat({
	"NAME                           VALUE",
	"accept-dns                     true",
	"accept-routes                  true",
	"advertise-connector            false",
	"advertise-exit-node            false",
	"advertise-routes               ",
	"auto-update                    false",
	"exit-node                      ",
	"exit-node-allow-lan-access     false",
	"hostname                       ",
	"netfilter-mode                 on",
	"nickname                       ",
	"operator                       ",
	"relay-server-port              ",
	"report-posture                 false",
	"shields-up                     false",
	"snat-subnet-routes             true",
	"ssh                            false",
	"stateful-filtering             false",
	"update-check                   true",
	"webclient                      false",
}, "\n") .. "\n"
local prefs = M.parsePrefs(GET_REAL)
check("parsePrefs acept-dns", prefs["accept-dns"] == "true", prefs["accept-dns"])
check("parsePrefs accept-routes", prefs["accept-routes"] == "true")
check("parsePrefs advertise-exit-node false", prefs["advertise-exit-node"] == "false")
check("parsePrefs exit-node vacio", prefs["exit-node"] == "", "[" .. tostring(prefs["exit-node"]) .. "]")
check("parsePrefs operator vacio", prefs["operator"] == "")
check("parsePrefs update-check true", prefs["update-check"] == "true")
check("parsePrefs netfilter-mode on", prefs["netfilter-mode"] == "on")
check("parsePrefs no mete NAME", prefs["NAME"] == nil)
check("parsePrefs nil => vacio", next(M.parsePrefs(nil)) == nil)
local prefs2 = M.parsePrefs("operator  tester\nhostname  mi-nodo\naccept-dns  false\n")
check("parsePrefs operator con valor", prefs2["operator"] == "tester", prefs2["operator"])
check("isOperator coincide", M.isOperator(prefs2, "tester") == true)
check("isOperator distinto", M.isOperator(prefs2, "otro") == false)
check("isOperator vacio", M.isOperator(prefs, "tester") == false)
check("isOperator nil", M.isOperator(nil, "tester") == false)
check("operatorCommand", M.operatorCommand("tester") == "sudo tailscale set --operator=tester", M.operatorCommand("tester"))
check("operatorCommand vacio usa $USER", M.operatorCommand("") == "sudo tailscale set --operator=$USER")

-- Flags permitidas y argv de set.
check("isPrefKey accept-dns", M.isPrefKey("accept-dns") == true)
check("isPrefKey hostname", M.isPrefKey("hostname") == true)
check("isPrefKey logout falso", M.isPrefKey("logout") == false)
check("isPrefKey webclient falso", M.isPrefKey("webclient") == false)
check("prefFlags accept-dns", M.prefFlags()["accept-dns"] == "--accept-dns")
check("setArg bool false", M.setArg("accept-dns", false) == "--accept-dns=false")
check("setArg bool true string", M.setArg("ssh", "true") == "--ssh=true")
check("setArg bool valor raro nil", M.setArg("ssh", "quizas") == nil)
check("setArg exit-node ip", M.setArg("exit-node", "100.101.43.56") == "--exit-node=100.101.43.56")
check("setArg exit-node vacio", M.setArg("exit-node", "") == "--exit-node=")
check("setArg exit-node invalido", M.setArg("exit-node", "mal;rm") == nil)
check("setArg hostname valido", M.setArg("hostname", "mi-nodo") == "--hostname=mi-nodo")
check("setArg hostname vacio", M.setArg("hostname", "") == "--hostname=")
check("setArg hostname con espacio nil", M.setArg("hostname", "mal nodo") == nil)
check("setArg clave prohibida nil", M.setArg("webclient", true) == nil)
check("setArg clave desconocida nil", M.setArg("relay-server-port", "1") == nil)
check("setArg valor con newline nil", M.setArg("exit-node", "100.1.1.1\nrm") == nil)

-- Hostname.
check("validHostname simple", M.validHostname("parallel-cachyos") == true)
check("validHostname 1 char", M.validHostname("a") == true)
check("validHostname guion inicial falso", M.validHostname("-mal") == false)
check("validHostname espacio falso", M.validHostname("mal nodo") == false)
check("validHostname 64 chars falso", M.validHostname(string.rep("a", 64)) == false)
check("validHostname 63 chars", M.validHostname(string.rep("a", 63)) == true)
check("validHostnameOrEmpty vacio", M.validHostnameOrEmpty("") == true)
check("validHostnameOrEmpty valido", M.validHostnameOrEmpty("nodo-1") == true)
check("validHostnameOrEmpty invalido", M.validHostnameOrEmpty("nodo_1") == false)

-- permissionDenied / rootRequired.
check("permissionDenied root", M.permissionDenied("access denied: requires root or operator") == true)
check("permissionDenied falso", M.permissionDenied("timeout") == false)

-- Peers con ExitNodeOption y campos nuevos.
local PEERS = {
	{ id = "a", name = "A", ip = "100.1.1.1", online = true, exitNodeOption = true, dnsName = "a.tail.ts.net", curAddr = "192.168.0.2:1", relay = "mia" },
	{ id = "b", name = "B", ip = "100.1.1.2", online = false, exitNodeOption = false, dnsName = "b.tail.ts.net", relay = "mia" },
}
local exits = M.exitNodes(PEERS)
check("exitNodes solo ExitNodeOption", #exits == 1 and exits[1].id == "a", #exits)
check("exitNodes nil => vacio", #M.exitNodes(nil) == 0)
local statusPeers = M.parseStatus({
	BackendState = "Running",
	Self = { HostName = "x", DNSName = "x.tail.ts.net.", KeyExpiry = "2027-03-15T07:34:23Z", TailscaleIPs = { "100.120.59.1" } },
	CurrentTailnet = { Name = "t", MagicDNSSuffix = "tail.ts.net", MagicDNSEnabled = true },
	Health = { "warning: something" },
	Peer = {
		["nodekey:x"] = {
			ID = "nX", HostName = "ExitNode", DNSName = "exit.tail.ts.net.",
			TailscaleIPs = { "100.9.9.9" }, Online = true, ExitNodeOption = true,
			CurAddr = "192.168.0.9:1234", Relay = "mia", KeyExpiry = "2026-01-01T00:00:00Z",
		},
	},
})
check("parseStatus self keyExpiry", statusPeers.self.keyExpiry == "2027-03-15T07:34:23Z", statusPeers.self.keyExpiry)
check("parseStatus magicDnsEnabled", statusPeers.magicDnsEnabled == true)
check("parseStatus health string", #statusPeers.health == 1 and statusPeers.health[1] == "warning: something")
check("parseStatus peer exitNodeOption", statusPeers.peers[1].exitNodeOption == true)
check("parseStatus peer curAddr", statusPeers.peers[1].curAddr == "192.168.0.9:1234", statusPeers.peers[1].curAddr)
check("parseStatus peer keyExpiry", statusPeers.peers[1].keyExpiry == "2026-01-01T00:00:00Z")
check("exitNodes del status", #M.exitNodes(statusPeers.peers) == 1)
check("formatDate keyExpiry", M.formatDate("2027-03-15T07:34:23Z") == "2027-03-15", M.formatDate("2027-03-15T07:34:23Z"))
check("formatDate fecha cero", M.formatDate("0001-01-01T00:00:00Z") == "")
-- nowMs = 0 (1970-01-01): "1970-01-11" vence en 10 dias, "1969-12-27" vencio hace 5.
local nowMs = 0
check("expiryDays futuro", M.expiryDays("1970-01-11T00:00:00Z", nowMs) == 10, M.expiryDays("1970-01-11T00:00:00Z", nowMs))
check("expiryDays vencido", M.expiryDays("1969-12-27T00:00:00Z", nowMs) == -5, M.expiryDays("1969-12-27T00:00:00Z", nowMs))
check("expiryDays invalida nil", M.expiryDays("", nowMs) == nil)
check("expiryDays basura nil", M.expiryDays("ayer", nowMs) == nil)

-- Target de ping.
check("validTarget 100.x", M.validTarget("100.101.43.56", {}) == true)
check("validTarget peer ip", M.validTarget("100.79.103.57", PEERS) == true)
check("validTarget peer dns", M.validTarget("a.tail.ts.net", PEERS) == true)
check("validTarget ajeno falso", M.validTarget("192.168.0.1", PEERS) == false)
check("validTarget vacio falso", M.validTarget("", PEERS) == false)
check("validTarget con shell falso", M.validTarget("100.1.1.1;rm", PEERS) == false)
check("pingResult ultima linea", M.pingResult("pong from x (100.1.1.1) via 1.2.3.4 in 340ms\n") == "pong from x (100.1.1.1) via 1.2.3.4 in 340ms", M.pingResult("pong from x (100.1.1.1) via 1.2.3.4 in 340ms\n"))
check("pingResult vacio", M.pingResult("") == "")

-- Netcheck: JSON real medido (sin NearestDERP) + salida humana para el nombre.
local NC = {
	UDP = true, IPv4 = true, IPv6 = true, IPv6CanSend = true, IPv4CanSend = true,
	MappingVariesByDestIP = false, UPnP = true, PMP = false, PCP = false, PreferredDERP = 16,
}
local HUMAN = "Report:\n\tUDP: true\n\tIPv4: yes, IPv6: yes\n\tNearest DERP: Miami (mia 70.7ms)\n"
local nc = M.parseNetcheck(NC, HUMAN)
check("netcheck parsea", nc ~= nil)
check("netcheck udp", nc.udp == true)
check("netcheck ipv4", nc.ipv4 == true)
check("netcheck ipv6", nc.ipv6 == true)
check("netcheck upnp", nc.upnp == true)
check("netcheck mapping false", nc.mappingVaries == false)
check("netcheck derp humano", nc.derp == "Miami (mia 70.7ms)", nc.derp)
local ncSinHumano = M.parseNetcheck(NC, "")
check("netcheck derp fallback PreferredDERP", ncSinHumano.derp == "DERP 16", ncSinHumano.derp)
local ncHumano = M.parseNetcheck(nil, "\tUDP: true; IPv4: yes; IPv6: yes; PortMapping: UPnP; CaptivePortal: false; Nearest DERP: Miami (mia 70.7ms)\n")
check("netcheck solo humano", ncHumano ~= nil and ncHumano.udp == true and ncHumano.derp == "Miami (mia 70.7ms)")
check("netcheck nil => nil", M.parseNetcheck(nil, "") == nil)

-- ── P8d-2: Serve / Funnel (solo lectura) ──────────────────────────────────

local serveEmpty = M.parseServe({}, "No serve config")
check("parseServe vacio configured false", serveEmpty.configured == false)
check("parseServe vacio sin entries", #serveEmpty.entries == 0)
check("parseServe nil no rompe", M.parseServe(nil, nil).configured == false)
local serveJson = {
	TCP = { ["443"] = { HTTPS = true } },
	Web = {
		["host.tail.ts.net:443"] = {
			Handlers = { ["/"] = { Proxy = "http://127.0.0.1:8080" } },
		},
	},
	AllowFunnel = { ["host.tail.ts.net:443"] = true },
}
local serve = M.parseServe(serveJson, "# Funnel on:\nhttps://host.tail.ts.net:443 (Funnel on)\n|-- / proxy http://127.0.0.1:8080\n")
check("parseServe con config", serve.configured == true and serve.count == 1, serve.count)
check("parseServe puerto", serve.entries[1] ~= nil and serve.entries[1].port == "443", serve.entries[1] and serve.entries[1].port)
check("parseServe target", serve.entries[1] ~= nil and serve.entries[1].target == "http://127.0.0.1:8080")
check("parseServe funnel por AllowFunnel", serve.entries[1] ~= nil and serve.entries[1].funnel == true)
check("parseServe modo https", serve.entries[1] ~= nil and serve.entries[1].mode == "https")
local plainServe = {
	TCP = { ["8443"] = { HTTPS = true } },
	Web = {
		["host.tail.ts.net:8443"] = {
			Handlers = { ["/"] = { Proxy = "http://127.0.0.1:9090" } },
		},
	},
}
local plain = M.parseServe(plainServe, "https://host.tail.ts.net:8443 (tailnet only)")
check("parseServe sin funnel", plain.configured == true and plain.entries[1].funnel == false)
check("parseServe puerto 8443", plain.entries[1].port == "8443")
local twoPorts = {
	TCP = { ["443"] = { HTTPS = true }, ["80"] = { HTTP = true } },
	Web = {
		["host.ts.net:443"] = { Handlers = { ["/a"] = { Proxy = "http://127.0.0.1:1" } } },
		["host.ts.net:80"] = { Handlers = { ["/b"] = { Proxy = "http://127.0.0.1:2" } } },
	},
}
local sortedServe = M.parseServe(twoPorts, "")
check("parseServe ordena por puerto", sortedServe.count == 2 and sortedServe.entries[1].port == "80" and sortedServe.entries[2].port == "443")
check("parseServe http en puerto 80", sortedServe.entries[1].mode == "http")

-- ── P8d-3/4: puertos Serve/Funnel, CIDR y flags avanzadas ──────────────────

check("validPort 443", M.validPort(443) == true)
check("validPort normaliza texto", select(2, M.validPort("0443")) == "443", select(2, M.validPort("0443")))
check("validPort 1", M.validPort(1) == true)
check("validPort 65535", M.validPort("65535") == true)
check("validPort 0 falso", M.validPort(0) == false)
check("validPort 65536 falso", M.validPort(65536) == false)
check("validPort negativo falso", M.validPort(-1) == false)
check("validPort texto falso", M.validPort("abc") == false)
check("validPort decimal falso", M.validPort(44.5) == false)
check("validPort vacio falso", M.validPort("") == false)

check("validServeTarget loopback ok", M.validServeTarget("http://127.0.0.1:8080") == true)
check("validServeTarget localhost falso", M.validServeTarget("http://localhost:8080") == false)
check("validServeTarget 0.0.0.0 falso", M.validServeTarget("http://0.0.0.0:8080") == false)
check("validServeTarget https falso", M.validServeTarget("https://127.0.0.1:8080") == false)
check("validServeTarget unix falso", M.validServeTarget("unix:/tmp/x.sock") == false)
check("validServeTarget archivo falso", M.validServeTarget("/etc/passwd") == false)
check("validServeTarget puerto 0 falso", M.validServeTarget("http://127.0.0.1:0") == false)
check("validServeTarget basura falso", M.validServeTarget("http://127.0.0.1:8080/x") == false)

local sa = M.serveArgs("serve", 443, "http://127.0.0.1:8080")
check("serveArgs existe", sa ~= nil and #sa == 4, sa and #sa)
check("serveArgs kind", sa ~= nil and sa[1] == "serve", sa and sa[1])
check("serveArgs --bg", sa ~= nil and sa[2] == "--bg", sa and sa[2])
check("serveArgs --https=443", sa ~= nil and sa[3] == "--https=443", sa and sa[3])
check("serveArgs target", sa ~= nil and sa[4] == "http://127.0.0.1:8080", sa and sa[4])
local saDef = M.serveArgs("serve", 8080, nil)
check("serveArgs default loopback", saDef ~= nil and saDef[4] == "http://127.0.0.1:8080", saDef and saDef[4])
check("serveArgs kind invalido", M.serveArgs("reset", 443, "http://127.0.0.1:8080") == nil)
check("serveArgs funnel ok", M.serveArgs("funnel", 8443, "http://127.0.0.1:9090") ~= nil)
check("serveArgs puerto invalido", M.serveArgs("serve", 70000, "http://127.0.0.1:8080") == nil)
check("serveArgs target invalido", M.serveArgs("serve", 443, "/etc/passwd") == nil)
local so = M.serveOffArgs("funnel", 443)
check("serveOffArgs existe", so ~= nil and #so == 3, so and #so)
check("serveOffArgs kind", so ~= nil and so[1] == "funnel", so and so[1])
check("serveOffArgs --https", so ~= nil and so[2] == "--https=443", so and so[2])
check("serveOffArgs off", so ~= nil and so[3] == "off", so and so[3])
check("serveOffArgs puerto invalido", M.serveOffArgs("serve", 0) == nil)

check("validCidrList simple", M.validCidrList("10.0.0.0/8") == true)
check("validCidrList dos", M.validCidrList("10.0.0.0/8,192.168.0.0/24") == true)
check("validCidrList host /32", M.validCidrList("192.168.1.5/32") == true)
check("validCidrList vacio", M.validCidrList("") == true)
check("validCidrList octeto 256", M.validCidrList("10.0.0.256/8") == false)
check("validCidrList prefijo 33", M.validCidrList("10.0.0.0/33") == false)
check("validCidrList coma final", M.validCidrList("10.0.0.0/8,") == false)
check("validCidrList item vacio", M.validCidrList("10.0.0.0/8,,10.0.0.0/8") == false)
check("validCidrList espacio", M.validCidrList("10.0.0.0/8, 192.168.0.0/24") == false)
check("validCidrList sin prefijo", M.validCidrList("10.0.0.0") == false)
check("validCidrList basura", M.validCidrList("rm -rf") == false)
check("validCidrList no string", M.validCidrList(nil) == false)

check("NETFILTER_MODES medido", #M.NETFILTER_MODES == 3 and M.NETFILTER_MODES[1] == "on" and M.NETFILTER_MODES[2] == "nodivert" and M.NETFILTER_MODES[3] == "off")
check("prefArgAdvanced advertise", M.prefArgAdvanced("advertise-routes", "10.0.0.0/8,192.168.0.0/24") == "--advertise-routes=10.0.0.0/8,192.168.0.0/24")
check("prefArgAdvanced advertise vacio", M.prefArgAdvanced("advertise-routes", "") == "--advertise-routes=")
check("prefArgAdvanced advertise invalido", M.prefArgAdvanced("advertise-routes", "10.0.0.0/40") == nil)
check("prefArgAdvanced netfilter on", M.prefArgAdvanced("netfilter-mode", "on") == "--netfilter-mode=on")
check("prefArgAdvanced netfilter nodivert", M.prefArgAdvanced("netfilter-mode", "nodivert") == "--netfilter-mode=nodivert")
check("prefArgAdvanced netfilter off", M.prefArgAdvanced("netfilter-mode", "off") == "--netfilter-mode=off")
check("prefArgAdvanced netfilter invalido", M.prefArgAdvanced("netfilter-mode", "maybe") == nil)
check("prefArgAdvanced snat true", M.prefArgAdvanced("snat-subnet-routes", true) == "--snat-subnet-routes=true")
check("prefArgAdvanced snat false", M.prefArgAdvanced("snat-subnet-routes", "false") == "--snat-subnet-routes=false")
check("prefArgAdvanced snat invalido", M.prefArgAdvanced("snat-subnet-routes", "si") == nil)
check("prefArgAdvanced stateful true", M.prefArgAdvanced("stateful-filtering", true) == "--stateful-filtering=true")
check("prefArgAdvanced stateful false", M.prefArgAdvanced("stateful-filtering", false) == "--stateful-filtering=false")
check("prefArgAdvanced clave prohibida", M.prefArgAdvanced("webclient", true) == nil)
check("prefArgAdvanced accept-risk", M.prefArgAdvanced("accept-risk", "all") == nil)
check("isAdvancedKey", M.isAdvancedKey("netfilter-mode") == true and M.isAdvancedKey("ssh") == false)

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
