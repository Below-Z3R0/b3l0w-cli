--!nocheck
-- Spec del service para Tailscale (P7): contrato de acciones, allowlist,
-- argv separado, timeouts, lectura de `status --json`, up/down directos y
-- fallback a terminal cuando pide root.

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

local function cmdsWith(...)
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

local function lastTs()
	local out = nil
	for _, item in ipairs(sent) do
		if item.key == keys.tailscale then out = item.value end
	end
	return out
end

local STATUS = {
	Version = "1.106.5",
	BackendState = "Running",
	AuthURL = "",
	TailscaleIPs = { "100.120.59.1", "fd7a:115c:a1e0::9301:3bd7" },
	Self = {
		HostName = "parallel-cachyos",
		DNSName = "parallel-cachyos.tail19b928.ts.net.",
		OS = "linux",
		Online = true,
		TailscaleIPs = { "100.120.59.1", "fd7a:115c:a1e0::9301:3bd7" },
		Relay = "mia",
	},
	Health = {},
	CurrentTailnet = { Name = "below-z3r0.github", MagicDNSSuffix = "tail19b928.ts.net" },
	MagicDNSSuffix = "tail19b928.ts.net",
	Peer = {
		["nodekey:a"] = {
			ID = "nHDph",
			HostName = "A17 de Aleeza",
			DNSName = "a17-de-aleeza.tail19b928.ts.net.",
			OS = "android",
			Online = false,
			LastSeen = "2026-11-12T07:02:52.1Z",
			TailscaleIPs = { "100.79.103.57", "fd7a:115c:a1e0::bc32:673a" },
		},
	},
}

-- ── 1. contrato de acciones y targets ──────────────────────────────────────

for _, name in ipairs({ "tailscale", "tailscale-up", "tailscale-down" }) do
	local found = false
	for _, action in ipairs(keys.actions) do
		if action == name then found = true end
	end
	check("keys.actions declara " .. name, found)
	check("el service implementa " .. name, ACTIONS[name] ~= nil)
end
check("tailscale es una pagina", TARGETS.tailscale ~= nil and TARGETS.tailscale.kind == "page" and TARGETS.tailscale.page == "tailscale")
check("sunshine es una pagina", TARGETS.sunshine ~= nil and TARGETS.sunshine.kind == "page" and TARGETS.sunshine.page == "sunshine")

-- ── 2. lectura: tailscale status --json, 5 s ───────────────────────────────

reset_replies()
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode(STATUS)
local antes = #commands
request({ action = "tailscale", nonce = "t1" })
check("la lectura lanza un comando", #commands == antes + 1, #commands - antes)
local reads = cmdsWith("tailscale", "status", "--json")
check("lee tailscale status --json", #reads == 1, #reads)
check("la lectura usa un timeout de 5 s", reads[1] ~= nil and reads[1].timeout == 5000, reads[1] and reads[1].timeout)
local ts = lastTs()
check("el estado queda listo", ts ~= nil and ts.status == "ready", ts and ts.status)
check("publica el backendState", ts ~= nil and ts.data ~= nil and ts.data.backendState == "Running", ts and ts.data and ts.data.backendState)
check("publica la version", ts ~= nil and ts.data.version == "1.106.5", ts and ts.data and ts.data.version)
check("publica las IPs", ts ~= nil and #ts.data.ips == 2, ts and ts.data and #ts.data.ips)
check("publica el self", ts ~= nil and ts.data.self.name == "parallel-cachyos", ts and ts.data.self and ts.data.self.name)
check("publica los peers", ts ~= nil and #ts.data.peers == 1, ts and ts.data.peers and #ts.data.peers)
check("rootRequired arranca false", ts ~= nil and ts.rootRequired == false)
check("la lectura no pide terminal", #cmdsWith("kitty", "--hold", "-e", "tailscale") == 0)

-- Un JSON invalido (decode vacio) publica error, no un estado inventado.
reset_replies()
reply_run({ exitCode = 1, stdout = "boom" })
reply_decode({})
request({ action = "tailscale", nonce = "t2" })
local err = lastTs()
check("un status invalido publica error", err ~= nil and err.status == "error", err and err.status)
check("el error trae mensaje", err ~= nil and type(err.message) == "string" and err.message ~= "")

-- ── 3. up directo: 15 s, y relee el estado ─────────────────────────────────

reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode(STATUS)
antes = #commands
request({ action = "tailscale-up", nonce = "t3" })
check("up lanza el comando y relee", #commands == antes + 2, #commands - antes)
local ups = cmdsWith("tailscale", "up")
check("corre tailscale up", #ups == 1, #ups)
check("up usa un timeout de 15 s", ups[1] ~= nil and ups[1].timeout == 15000, ups[1] and ups[1].timeout)
check("up no abre terminal", #cmdsWith("kitty", "--hold", "-e", "tailscale", "up") == 0)
check("up directo queda listo", lastTs() ~= nil and lastTs().status == "ready", lastTs() and lastTs().status)

-- ── 4. up pide root: publica rootRequired y la pagina ofrece terminal ──────

reset_replies()
reply_run({ exitCode = 1, stdout = "", stderr = "access denied: tailscale up requires root or operator" })
request({ action = "tailscale-up", nonce = "t4" })
local root = lastTs()
check("rootRequired se publica", root ~= nil and root.rootRequired == true, root and root.rootRequired)
check("el error de root se publica", root ~= nil and root.error ~= nil)
check("el error de root menciona terminal", root ~= nil and string.find(tostring(root.error), "tailscale.error.root", 1, true) ~= nil)
check("con root no se abrio kitty solo", #cmdsWith("kitty", "--hold", "-e", "tailscale", "up") == 0)

-- ── 5. terminal: kitty --hold -e tailscale up/down con argv separado ──────
--
-- `--hold` deja la ventana abierta cuando el comando termina: sin eso kitty
-- se cierra al instante y no se lee la salida.

reset_replies()
reply_run({ exitCode = 0 })
request({ action = "tailscale-up", terminal = true, nonce = "t5" })
local termUps = cmdsWith("kitty", "--hold", "-e", "tailscale", "up")
check("terminal up abre kitty --hold -e tailscale up", #termUps == 1, #termUps)
check("terminal up usa argv separado", termUps[1] ~= nil and #termUps[1].argv == 5, termUps[1] and #termUps[1].argv)
check("terminal up publica resultado", lastTs() ~= nil and lastTs().result ~= nil)

reset_replies()
reply_run({ exitCode = 0 })
request({ action = "tailscale-down", terminal = true, nonce = "t6" })
check("terminal down abre kitty --hold -e tailscale down", #cmdsWith("kitty", "--hold", "-e", "tailscale", "down") == 1)

-- ── 6. down directo ────────────────────────────────────────────────────────

reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode(STATUS)
antes = #commands
request({ action = "tailscale-down", nonce = "t7" })
local downs = cmdsWith("tailscale", "down")
check("corre tailscale down", #downs == 1, #downs)
check("down usa un timeout de 15 s", downs[1] ~= nil and downs[1].timeout == 15000, downs[1] and downs[1].timeout)
check("down relee el estado", #commands == antes + 2, #commands - antes)

-- ── 6b. P8d-1: prefs, set, netcheck, ping, allowlist negativa, operator ────

for _, name in ipairs({ "tailscale-prefs", "tailscale-set", "tailscale-netcheck", "tailscale-ping", "tailscale-operator-terminal" }) do
	local found = false
	for _, action in ipairs(keys.actions) do if action == name then found = true end end
	check("keys.actions declara " .. name, found)
	check("el service implementa " .. name, ACTIONS[name] ~= nil)
end

-- Allowlist de subcomandos: negadas.
local NEGADAS = {
	{ "tailscale", "logout" },
	{ "tailscale", "login" },
	{ "tailscale", "switch" },
	{ "tailscale", "update" },
	{ "tailscale", "debug", "prefs" },
	{ "tailscale", "serve", "reset" },
	{ "tailscale", "funnel", "reset" },
	{ "tailscale", "serve", "unix:/tmp/x.sock" },
	{ "tailscale", "funnel", "unix:/tmp/x.sock" },
	{ "tailscale", "serve", "/etc/passwd" },
	{ "tailscale", "serve", "--bg", "--https=443", "/etc/passwd" },
	{ "tailscale", "serve", "--bg", "--https=443", "http://localhost:8080" },
	{ "tailscale", "funnel", "--bg", "--https=443", "http://0.0.0.0:8080" },
	{ "tailscale", "serve", "--bg", "--https=0", "http://127.0.0.1:8080" },
	{ "tailscale", "serve", "--bg", "--https=443", "http://127.0.0.1:70000" },
	{ "tailscale", "serve", "--bg", "--https=443", "http://127.0.0.1:8080", "--webclient=true" },
	{ "tailscale", "serve", "--https=443", "off", "extra" },
	{ "tailscale", "serve", "--webclient=true" },
	{ "tailscale", "funnel", "--webclient=true" },
	{ "tailscale", "set", "--webclient=true" },
	{ "tailscale", "set", "--accept-risk=all" },
	{ "tailscale", "set", "--force-reauth=true" },
	{ "tailscale", "set", "--advertise-routes=10.0.0.0/33" },
	{ "tailscale", "set", "--advertise-routes=10.0.0.0/8," },
	{ "tailscale", "set", "--advertise-routes=10.0.0.0/8 " },
	{ "tailscale", "set", "--netfilter-mode=maybe" },
	{ "tailscale", "set", "--snat-subnet-routes=yes" },
	{ "tailscale", "set", "--stateful-filtering=1" },
	{ "tailscale", "status", "--peers=false" },
	{ "tailscale", "ping", "100.1.1.1" },
	{ "tailscale", "get", "--json" },
}
for _, argv in ipairs(NEGADAS) do
	check("allowlist rechaza " .. table.concat(argv, " "), validTailscaleArgv(argv) == false)
end
check("allowlist acepta status --json", validTailscaleArgv({ "tailscale", "status", "--json" }) == true)
check("allowlist acepta get", validTailscaleArgv({ "tailscale", "get" }) == true)
check("allowlist acepta version", validTailscaleArgv({ "tailscale", "version" }) == true)
check("allowlist acepta netcheck json", validTailscaleArgv({ "tailscale", "netcheck", "--format", "json" }) == true)
check("allowlist acepta ping", validTailscaleArgv({ "tailscale", "ping", "--c", "1", "--timeout", "2s", "100.101.43.56" }) == true)
check("allowlist acepta set acept-dns", validTailscaleArgv({ "tailscale", "set", "--accept-dns=false" }) == true)
check("allowlist acepta set exit-node", validTailscaleArgv({ "tailscale", "set", "--exit-node=100.1.2.3" }) == true)
check("allowlist acepta set hostname", validTailscaleArgv({ "tailscale", "set", "--hostname=mi-nodo" }) == true)
check("allowlist rechaza set sin flag", validTailscaleArgv({ "tailscale", "set", "accept-dns" }) == false)
check("allowlist rechaza up extra", validTailscaleArgv({ "tailscale", "up", "--force-reauth" }) == false)

-- Lectura de prefs (`tailscale get`): 5 s.
local GET_TEXT = "NAME                           VALUE\naccept-dns                     true\naccept-routes                  true\nexit-node                      \nhostname                       \noperator                       \nupdate-check                   true\n"
reset_replies()
reply_run({ exitCode = 0, stdout = GET_TEXT })
request({ action = "tailscale-prefs", nonce = "tp1" })
local gets = cmdsWith("tailscale", "get")
check("tailscale-prefs corre tailscale get", #gets >= 1)
local lastGet = gets[#gets]
check("tailscale get usa 5 s", lastGet ~= nil and lastGet.timeout == 5000, lastGet and lastGet.timeout)
local tsPrefs = lastTs()
check("publica prefs", tsPrefs ~= nil and tsPrefs.data ~= nil and tsPrefs.data.prefs ~= nil)
check("prefs operator vacio", tsPrefs ~= nil and tsPrefs.data.prefs.operator == "")
check("prefs accept-dns true", tsPrefs ~= nil and tsPrefs.data.prefs["accept-dns"] == "true")
check("prefs update-check true", tsPrefs ~= nil and tsPrefs.data.prefs["update-check"] == "true")

-- tailscale-set booleana: argv exacto, 15 s, relee get + status.
reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = string.gsub(GET_TEXT, "accept%-dns                     true", "accept-dns                     false") })
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode(STATUS)
antes = #commands
request({ action = "tailscale-set", key = "accept-dns", value = false, nonce = "ts1" })
local sets = cmdsWith("tailscale", "set", "--accept-dns=false")
check("set booleana arma el argv exacto", #sets == 1, #sets)
check("set usa 15 s", sets[1] ~= nil and sets[1].timeout == 15000, sets[1] and sets[1].timeout)
check("set corre 3 comandos (set+get+status)", #commands == antes + 3, #commands - antes)
check("set relee y publica prefs nuevas", lastTs() ~= nil and lastTs().data.prefs["accept-dns"] == "false", lastTs() and lastTs().data and lastTs().data.prefs and lastTs().data.prefs["accept-dns"])
check("set no deja rootRequired", lastTs() ~= nil and lastTs().rootRequired == false)

-- set exit-node / hostname llegan como un solo argumento.
reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = GET_TEXT })
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode(STATUS)
request({ action = "tailscale-set", key = "exit-node", value = "100.101.43.56", nonce = "ts2" })
check("set exit-node arma argv", #cmdsWith("tailscale", "set", "--exit-node=100.101.43.56") == 1)
reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = GET_TEXT })
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode(STATUS)
request({ action = "tailscale-set", key = "hostname", value = "mi-nodo", nonce = "ts3" })
check("set hostname arma argv", #cmdsWith("tailscale", "set", "--hostname=mi-nodo") == 1)

-- Clave fuera de whitelist: no lanza nada y publica error.
reset_replies()
antes = #commands
request({ action = "tailscale-set", key = "webclient", value = true, nonce = "ts4" })
check("set con clave prohibida no lanza", #commands == antes, #commands - antes)
check("set con clave prohibida publica error", lastTs() ~= nil and lastTs().error ~= nil)
reset_replies()
antes = #commands
request({ action = "tailscale-set", key = "hostname", value = "mal nodo", nonce = "ts5" })
check("set con hostname invalido no lanza", #commands == antes, #commands - antes)

-- set pide root: publica rootRequired sin insistir.
reset_replies()
reply_run({ exitCode = 1, stdout = "", stderr = "access denied: tailscale set requires root or operator" })
antes = #commands
request({ action = "tailscale-set", key = "ssh", value = true, nonce = "ts6" })
check("set sin operator lanza solo el set", #commands == antes + 1, #commands - antes)
local tsRoot = lastTs()
check("set publica rootRequired", tsRoot ~= nil and tsRoot.rootRequired == true)
check("set root publica error", tsRoot ~= nil and tsRoot.error ~= nil)

-- Netcheck: JSON + salida humana, 10 s, derp con nombre.
local NC_JSON = { UDP = true, IPv4 = true, IPv6 = true, MappingVariesByDestIP = false, UPnP = true, PreferredDERP = 16 }
reset_replies()
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode(NC_JSON)
reply_run({ exitCode = 0, stdout = "\tUDP: true\n\tNearest DERP: Miami (mia 70.7ms)\n" })
antes = #commands
request({ action = "tailscale-netcheck", nonce = "tn1" })
local ncJson = cmdsWith("tailscale", "netcheck", "--format", "json")
local ncHuman = cmdsWith("tailscale", "netcheck")
check("netcheck corre json y humano", #ncJson >= 1 and #ncHuman >= 1)
check("netcheck json usa 10 s", ncJson[#ncJson] ~= nil and ncJson[#ncJson].timeout == 10000, ncJson[#ncJson] and ncJson[#ncJson].timeout)
check("netcheck publica resultado", lastTs() ~= nil and lastTs().data.netcheck ~= nil)
check("netcheck publica UDP", lastTs() ~= nil and lastTs().data.netcheck.udp == true)
check("netcheck publica DERP del humano", lastTs() ~= nil and lastTs().data.netcheck.derp == "Miami (mia 70.7ms)", lastTs() and lastTs().data.netcheck and lastTs().data.netcheck.derp)

-- Ping: target 100.x valido, 5 s, resultado parseado.
reset_replies()
reply_run({ exitCode = 0, stdout = "pong from redmi (100.101.43.56) via 192.168.0.40:40373 in 340ms\n" })
antes = #commands
request({ action = "tailscale-ping", target = "100.101.43.56", nonce = "tpi1" })
local pings = cmdsWith("tailscale", "ping", "--c", "1", "--timeout", "2s", "100.101.43.56")
check("ping arma argv exacto", #pings == 1, #pings)
check("ping usa 5 s", pings[1] ~= nil and pings[1].timeout == 5000, pings[1] and pings[1].timeout)
check("ping publica resultado", lastTs() ~= nil and lastTs().data.ping ~= nil)
check("ping publica ok", lastTs() ~= nil and lastTs().data.ping.ok == true)
check("ping publica pong", lastTs() ~= nil and string.find(tostring(lastTs().data.ping.text), "pong from redmi", 1, true) ~= nil)

-- Ping invalido: no lanza.
reset_replies()
antes = #commands
request({ action = "tailscale-ping", target = "192.168.0.1; rm -rf", nonce = "tpi2" })
check("ping invalido no lanza", #commands == antes, #commands - antes)
check("ping invalido publica error", lastTs() ~= nil and lastTs().error ~= nil)

-- Desbloqueo operator: kitty --hold -e sudo tailscale set --operator=<user>.
reset_replies()
env.USER = "tester"
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = GET_TEXT })
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode(STATUS)
antes = #commands
request({ action = "tailscale-operator-terminal", nonce = "top1" })
local opCmds = cmdsWith("kitty", "--hold", "-e", "sudo", "tailscale", "set", "--operator=tester")
check("operator abre kitty con sudo y --operator", #opCmds == 1, #opCmds)
check("operator usa argv separado", opCmds[1] ~= nil and #opCmds[1].argv == 7, opCmds[1] and #opCmds[1].argv)
check("operator relee prefs y estado", #commands >= antes + 3, #commands - antes)
check("operator publica resultado", lastTs() ~= nil and lastTs().result ~= nil)

-- ── 6c. P8d-2: Serve/Funnel solo lectura ──────────────────────────────────

for _, name in ipairs({ "tailscale-serve-status" }) do
	local found = false
	for _, action in ipairs(keys.actions) do if action == name then found = true end end
	check("keys.actions declara " .. name, found)
	check("el service implementa " .. name, ACTIONS[name] ~= nil)
end
check("allowlist acepta serve status --json", validTailscaleArgv({ "tailscale", "serve", "status", "--json" }) == true)
check("allowlist acepta funnel status", validTailscaleArgv({ "tailscale", "funnel", "status" }) == true)
check("allowlist acepta serve add loopback", validTailscaleArgv({ "tailscale", "serve", "--bg", "--https=443", "http://127.0.0.1:8080" }) == true)
check("allowlist acepta funnel add loopback", validTailscaleArgv({ "tailscale", "funnel", "--bg", "--https=8443", "http://127.0.0.1:9090" }) == true)
check("allowlist acepta serve off", validTailscaleArgv({ "tailscale", "serve", "--https=443", "off" }) == true)
check("allowlist acepta funnel off", validTailscaleArgv({ "tailscale", "funnel", "--https=443", "off" }) == true)
check("allowlist acepta advertise-routes", validTailscaleArgv({ "tailscale", "set", "--advertise-routes=10.0.0.0/8,192.168.0.0/24" }) == true)
check("allowlist acepta advertise-routes vacio", validTailscaleArgv({ "tailscale", "set", "--advertise-routes=" }) == true)
check("allowlist acepta netfilter-mode", validTailscaleArgv({ "tailscale", "set", "--netfilter-mode=nodivert" }) == true)
check("allowlist acepta snat-subnet-routes", validTailscaleArgv({ "tailscale", "set", "--snat-subnet-routes=false" }) == true)
check("allowlist acepta stateful-filtering", validTailscaleArgv({ "tailscale", "set", "--stateful-filtering=true" }) == true)

reset_replies()
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode({})
reply_run({ exitCode = 0, stdout = "No serve config\n" })
antes = #commands
request({ action = "tailscale-serve-status", nonce = "tserve1" })
local serveCmd = cmdsWith("tailscale", "serve", "status", "--json")
local funnelCmd = cmdsWith("tailscale", "funnel", "status")
check("serve status corre serve --json", #serveCmd == 1, #serveCmd)
check("serve status corre funnel status", #funnelCmd == 1, #funnelCmd)
check("serve status usa 5 s", serveCmd[1] ~= nil and serveCmd[1].timeout == 5000, serveCmd[1] and serveCmd[1].timeout)
check("serve status usa 5 s en funnel", funnelCmd[1] ~= nil and funnelCmd[1].timeout == 5000)
check("serve status corre 2 comandos", #commands == antes + 2, #commands - antes)
local serveTs = lastTs()
check("serve status publica serve", serveTs ~= nil and serveTs.data ~= nil and serveTs.data.serve ~= nil)
check("serve vacio configured false", serveTs ~= nil and serveTs.data.serve.configured == false)

local SERVE_JSON = {
	TCP = { ["443"] = { HTTPS = true } },
	Web = { ["host.tail.ts.net:443"] = { Handlers = { ["/"] = { Proxy = "http://127.0.0.1:8080" } } } },
	AllowFunnel = { ["host.tail.ts.net:443"] = true },
}
reset_replies()
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode(SERVE_JSON)
reply_run({ exitCode = 0, stdout = "# Funnel on:\nhttps://host.tail.ts.net:443 (Funnel on)\n" })
request({ action = "tailscale-serve-status", nonce = "tserve2" })
local serveOk = lastTs()
check("serve status publica configurado", serveOk ~= nil and serveOk.data.serve.configured == true)
check("serve status publica puerto y funnel", serveOk ~= nil and serveOk.data.serve.entries[1] ~= nil and serveOk.data.serve.entries[1].port == "443" and serveOk.data.serve.entries[1].funnel == true)

-- ── 6d. P8d-3/4: Serve/Funnel con operator y flags avanzadas ──────────────

for _, name in ipairs({ "tailscale-serve-set", "tailscale-serve-off", "tailscale-set-adv" }) do
	local found = false
	for _, action in ipairs(keys.actions) do if action == name then found = true end end
	check("keys.actions declara " .. name, found)
	check("el service implementa " .. name, ACTIONS[name] ~= nil)
end

local GET_NOOP = string.gsub(GET_TEXT, "operator                       \n", "operator                       \n")
-- Cargar prefs SIN operator para probar el gate.
reset_replies()
reply_run({ exitCode = 0, stdout = GET_TEXT })
request({ action = "tailscale-prefs", nonce = "tadv0" })
env.USER = "tester"
reset_replies()
antes = #commands
request({ action = "tailscale-serve-set", kind = "serve", port = 443, target = "http://127.0.0.1:8080", nonce = "tadv1" })
check("sin operator serve-set no ejecuta", #commands == antes, #commands - antes)
local noOp = lastTs()
check("sin operator publica error operator", noOp ~= nil and string.find(tostring(noOp.error), "tailscale.error.operator", 1, true) ~= nil, noOp and noOp.error)
reset_replies()
antes = #commands
request({ action = "tailscale-serve-off", kind = "serve", port = 443, nonce = "tadv2" })
check("sin operator serve-off no ejecuta", #commands == antes, #commands - antes)
reset_replies()
antes = #commands
request({ action = "tailscale-set-adv", key = "netfilter-mode", value = "off", nonce = "tadv3" })
check("sin operator set-adv no ejecuta", #commands == antes, #commands - antes)

-- Prefs con operator = tester.
local GET_OP = "NAME                           VALUE\nadvertise-routes               \naccept-dns                     true\nnetfilter-mode                 on\noperator                       tester\nsnat-subnet-routes             true\nstateful-filtering             false\n"
reset_replies()
reply_run({ exitCode = 0, stdout = GET_OP })
request({ action = "tailscale-prefs", nonce = "tadv4" })
check("prefs con operator cargadas", lastTs() ~= nil and lastTs().data.prefs.operator == "tester")

-- Funnel sin confirm: rechazo sin ejecutar.
reset_replies()
antes = #commands
request({ action = "tailscale-serve-set", kind = "funnel", port = 8443, target = "http://127.0.0.1:9090", nonce = "tadv5" })
check("funnel sin confirm no ejecuta", #commands == antes, #commands - antes)
local noConfirm = lastTs()
check("funnel sin confirm publica error confirm", noConfirm ~= nil and string.find(tostring(noConfirm.error), "tailscale.error.confirm", 1, true) ~= nil, noConfirm and noConfirm.error)

-- Target no loopback: rechazo.
reset_replies()
antes = #commands
request({ action = "tailscale-serve-set", kind = "serve", port = 443, target = "http://localhost:8080", nonce = "tadv6" })
check("serve-set target no loopback no ejecuta", #commands == antes, #commands - antes)
check("serve-set invalido publica error", lastTs() ~= nil and lastTs().error ~= nil)

-- Serve add con operator: argv exacto, 15 s y relectura de status.
reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode(SERVE_JSON)
reply_run({ exitCode = 0, stdout = "# Funnel on:\n" })
antes = #commands
request({ action = "tailscale-serve-set", kind = "serve", port = "443", target = "http://127.0.0.1:8080", nonce = "tadv7" })
local addServe = cmdsWith("tailscale", "serve", "--bg", "--https=443", "http://127.0.0.1:8080")
check("serve-set arma argv exacto", #addServe == 1, #addServe)
check("serve-set usa 15 s", addServe[1] ~= nil and addServe[1].timeout == 15000, addServe[1] and addServe[1].timeout)
check("serve-set relee serve y funnel status", #commands == antes + 3, #commands - antes)
check("serve-set publica serve listo", lastTs() ~= nil and lastTs().status == "ready" and lastTs().data.serve ~= nil)

-- Funnel add con confirm: argv exacto.
reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode({})
reply_run({ exitCode = 0, stdout = "No serve config\n" })
request({ action = "tailscale-serve-set", kind = "funnel", port = 8443, target = "http://127.0.0.1:9090", confirm = true, nonce = "tadv8" })
local addFunnel = cmdsWith("tailscale", "funnel", "--bg", "--https=8443", "http://127.0.0.1:9090")
check("funnel-set arma argv exacto", #addFunnel == 1, #addFunnel)
check("funnel-set usa 15 s", addFunnel[1] ~= nil and addFunnel[1].timeout == 15000)

-- Serve/Funnel off: argv exacto y relectura.
reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode({})
reply_run({ exitCode = 0, stdout = "No serve config\n" })
request({ action = "tailscale-serve-off", kind = "serve", port = 443, nonce = "tadv9" })
local offServe = cmdsWith("tailscale", "serve", "--https=443", "off")
check("serve-off arma argv exacto", #offServe == 1, #offServe)
check("serve-off usa 15 s", offServe[1] ~= nil and offServe[1].timeout == 15000)
check("serve-off relee status", #commands >= 4)

reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode({})
reply_run({ exitCode = 0, stdout = "No serve config\n" })
request({ action = "tailscale-serve-off", kind = "funnel", port = 8443, nonce = "tadv10" })
check("funnel-off arma argv exacto", #cmdsWith("tailscale", "funnel", "--https=8443", "off") == 1)

-- set-adv advertise-routes: argv exacto, 15 s, relee get + status.
reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = GET_OP })
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode(STATUS)
antes = #commands
request({ action = "tailscale-set-adv", key = "advertise-routes", value = "10.0.0.0/8,192.168.0.0/24", nonce = "tadv11" })
local advCmd = cmdsWith("tailscale", "set", "--advertise-routes=10.0.0.0/8,192.168.0.0/24")
check("set-adv advertise-routes argv exacto", #advCmd == 1, #advCmd)
check("set-adv usa 15 s", advCmd[1] ~= nil and advCmd[1].timeout == 15000)
check("set-adv corre 3 comandos (set+get+status)", #commands == antes + 3, #commands - antes)

-- set-adv netfilter-mode / toggles.
reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = GET_OP })
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode(STATUS)
request({ action = "tailscale-set-adv", key = "netfilter-mode", value = "nodivert", nonce = "tadv12" })
check("set-adv netfilter argv exacto", #cmdsWith("tailscale", "set", "--netfilter-mode=nodivert") == 1)

reset_replies()
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = GET_OP })
reply_run({ exitCode = 0, stdout = "{}" })
reply_decode(STATUS)
request({ action = "tailscale-set-adv", key = "stateful-filtering", value = true, nonce = "tadv13" })
check("set-adv stateful argv exacto", #cmdsWith("tailscale", "set", "--stateful-filtering=true") == 1)

-- set-adv invalido no ejecuta.
reset_replies()
antes = #commands
request({ action = "tailscale-set-adv", key = "netfilter-mode", value = "maybe", nonce = "tadv14" })
check("set-adv invalido no ejecuta", #commands == antes, #commands - antes)

-- set-adv pide root: publica rootRequired.
reset_replies()
reply_run({ exitCode = 1, stdout = "", stderr = "access denied: requires root or operator" })
request({ action = "tailscale-set-adv", key = "snat-subnet-routes", value = false, nonce = "tadv15" })
check("set-adv root publica rootRequired", lastTs() ~= nil and lastTs().rootRequired == true)

-- serve-set falla por root: publica rootRequired sin insistir.
reset_replies()
reply_run({ exitCode = 1, stdout = "", stderr = "permission denied" })
request({ action = "tailscale-serve-set", kind = "serve", port = 443, target = "http://127.0.0.1:8080", nonce = "tadv16" })
check("serve-set root publica rootRequired", lastTs() ~= nil and lastTs().rootRequired == true)

-- ── 7. ningun comando usa shell, sudo ni binarios fuera de la allowlist ────

for _, cmd in ipairs(commands) do
	local bin = tostring(cmd.argv[1])
	check("binario de Tailscale en allowlist: " .. bin, bin == "tailscale" or bin == "kitty" or bin == "b3l0w")
	check("ningun comando de Tailscale usa shell", bin ~= "sh" and bin ~= "bash")
	for index, arg in ipairs(cmd.argv) do
		local text = tostring(arg)
		local isElevator = bin == "kitty" and index == 4 and (text == "sudo" or text == "run0")
		check("sudo solo como elevator de kitty operator", text ~= "sudo" or isElevator, text)
		check("ningun argumento de Tailscale trae sh -c", text ~= "-c")
		check("ningun argumento de Tailscale trae separador", string.find(text, ";", 1, true) == nil, text)
	end
end

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
