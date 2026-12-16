--!strict
-- Modelo puro de la pagina de Tailscale (P7 + P8d-1).
--
-- Modulo sin host: no llama al sistema ni publica nada. El service decodifica
-- el JSON de `tailscale status --json`, el texto de `tailscale get` y el JSON
-- de `tailscale netcheck --format json`; este modulo los normaliza y valida
-- lo que se publica.
--
-- Formato medido (tailscale 1.106.5, wayland-1, 2026-12-15):
--
--   BackendState: "Running" | "Stopped" | "NeedsLogin" | "Starting" | "NoState"
--   Version: "1.106.5"
--   TailscaleIPs: ["100.120.59.1", "fd7a:..."]
--   Self: { HostName, DNSName, OS, Online, TailscaleIPs, Relay, KeyExpiry }
--   Peer: { "<nodekey>": { HostName, DNSName, OS, Online, LastSeen,
--                          TailscaleIPs, Relay, ExitNode, ExitNodeOption,
--                          CurAddr, KeyExpiry, Tags } }
--   CurrentTailnet: { Name, MagicDNSSuffix, MagicDNSEnabled }
--   AuthURL: "" (cuando hay login pendiente trae la URL)
--   Health: []
--
-- `tailscale get` imprime una tabla humana de 2 columnas:
--
--   NAME                           VALUE
--   accept-dns                     true
--   operator                       (vacio)
--
-- `tailscale netcheck --format json` trae UDP/IPv4/IPv6/UPnP y
-- MappingVariesByDestIP; el nombre del DERP mas cercano sale en la salida
-- humana (`Nearest DERP: Miami (mia 70.7ms)`), por eso parseNetcheck acepta
-- tambien esa salida como respaldo.
--
-- `Peer` es un MAPA por nodekey, no una lista: el modelo lo aplana y lo ordena
-- (online primero, despues por nombre) para que la vista sea determinista.
--
-- `tailscale up/down/set` escriben en la API local: como usuario sin
-- `OperatorUser` tailscaled los rechaza pidiendo root. El service detecta ese
-- error con `rootRequired` y la pagina ofrece la tarjeta de desbloqueo
-- (`sudo tailscale set --operator=$USER` copiable + terminal visible).

local M = {}

local function str(value: any): string
	if type(value) == "string" then return value end
	return ""
end

local function trim(value: string): string
	return (string.gsub(value, "^%s*(.-)%s*$", "%1"))
end

local function stripDot(value: string): string
	if value ~= "" and string.sub(value, -1) == "." then return string.sub(value, 1, -2) end
	return value
end

-- Las claves de traduccion de los estados conocidos del backend.
M.STATE_KEYS = {
	Running = "running",
	Stopped = "stopped",
	NeedsLogin = "needsLogin",
	NeedsMachineAuth = "needsMachineAuth",
	Starting = "starting",
	NoState = "noState",
}

function M.stateKey(state: any): string
	if type(state) ~= "string" then return "other" end
	return M.STATE_KEYS[state] or "other"
end

-- Tono del chip de estado: verde solo cuando el backend esta Running.
function M.stateTone(state: any): string
	if state == "Running" then return "ok" end
	if state == "Stopped" or state == "NoState" then return "muted" end
	if state == "Starting" then return "accent" end
	return "warn"
end

-- Una lista de IPs de un nodo (el backend puede traer IPv4 e IPv6).
local function ipList(value: any): { string }
	local out: { string } = {}
	if type(value) ~= "table" then return out end
	for _, ip in ipairs(value) do
		if type(ip) == "string" and ip ~= "" then table.insert(out, ip) end
	end
	return out
end

local function stringList(value: any): { string }
	local out: { string } = {}
	if type(value) ~= "table" then return out end
	for _, item in ipairs(value) do
		if type(item) == "string" and item ~= "" then table.insert(out, item) end
	end
	return out
end

-- Normaliza el JSON ya decodificado de `tailscale status --json`.
-- Devuelve nil si no es una tabla: el service publica error en ese caso.
function M.parseStatus(data: any): any?
	if type(data) ~= "table" then return nil end
	-- Un JSON valido de `tailscale status --json` siempre trae BackendState.
	-- Una tabla vaciada (decode fallido, `{}`) se rechaza: el service publica
	-- error en vez de un estado inventado.
	if type(data.BackendState) ~= "string" or data.BackendState == "" then return nil end
	local own = if type(data.Self) == "table" then data.Self else {}
	local ips = ipList(if type(data.TailscaleIPs) == "table" then data.TailscaleIPs else own.TailscaleIPs)
	local selfIps = ipList(own.TailscaleIPs)
	if #selfIps == 0 then selfIps = ips end
	local peers: { any } = {}
	local rawPeers = if type(data.Peer) == "table" then data.Peer else {}
	for key, peer in pairs(rawPeers) do
		if type(peer) == "table" then
			local peerIps = ipList(peer.TailscaleIPs)
			table.insert(peers, {
				id = str(peer.ID or key),
				name = str(peer.HostName),
				dnsName = stripDot(str(peer.DNSName)),
				os = str(peer.OS),
				online = peer.Online == true,
				lastSeen = str(peer.LastSeen),
				ips = peerIps,
				ip = peerIps[1] or "",
				relay = str(peer.Relay),
				curAddr = str(peer.CurAddr),
				exitNode = peer.ExitNode == true,
				exitNodeOption = peer.ExitNodeOption == true,
				keyExpiry = str(peer.KeyExpiry),
				tags = stringList(peer.Tags),
			})
		end
	end
	table.sort(peers, function(a: any, b: any)
		if a.online ~= b.online then return a.online == true end
		local an = string.lower(str(a.name))
		local bn = string.lower(str(b.name))
		if an ~= bn then return an < bn end
		return str(a.id) < str(b.id)
	end)
	local online = 0
	for _, peer in ipairs(peers) do
		if peer.online then online += 1 end
	end
	local health = stringList(data.Health)
	local tailnet = if type(data.CurrentTailnet) == "table" then data.CurrentTailnet else {}
	local magic = str(data.MagicDNSSuffix or tailnet.MagicDNSSuffix)
	return {
		backendState = str(data.BackendState),
		version = str(data.Version or data.ClientVersion),
		authUrl = str(data.AuthURL),
		tailnet = str(tailnet.Name),
		magicDns = magic,
		magicDnsEnabled = tailnet.MagicDNSEnabled == true,
		ips = ips,
		self = {
			name = str(own.HostName),
			dnsName = stripDot(str(own.DNSName)),
			os = str(own.OS),
			online = own.Online == true,
			ips = selfIps,
			ip = selfIps[1] or ips[1] or "",
			relay = str(own.Relay),
			exitNode = own.ExitNode == true,
			keyExpiry = str(own.KeyExpiry),
		},
		peers = peers,
		peerCount = #peers,
		onlineCount = online,
		health = health,
	}
end

-- La version de `tailscale version` (primera linea: "1.106.5").
function M.parseVersion(text: any): string
	if type(text) ~= "string" then return "" end
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		local version = string.match(line, "^%s*([%d]+%.[%d]+%.[%d]+[%w%.%-]*)%s*$")
		if version ~= nil then return version end
	end
	return ""
end

-- `LastSeen` viene en ISO-8601 ("2026-11-12T07:02:52Z" o con offset). La
-- vista muestra "YYYY-MM-DD HH:MM"; la fecha cero de Go ("0001-...") es un
-- nodo que nunca se vio: se muestra vacio.
function M.formatLastSeen(value: any): string
	if type(value) ~= "string" or value == "" then return "" end
	local year, month, day, hour, minute = string.match(value, "^(%d%d%d%d)%-(%d%d)%-(%d%d)T(%d%d):(%d%d)")
	if year == nil then return "" end
	if year == "0001" then return "" end
	return year .. "-" .. month .. "-" .. day .. " " .. hour .. ":" .. minute
end

-- Fecha (YYYY-MM-DD) para KeyExpiry.
function M.formatDate(value: any): string
	if type(value) ~= "string" or value == "" then return "" end
	local year, month, day = string.match(value, "^(%d%d%d%d)%-(%d%d)%-(%d%d)")
	if year == nil then return "" end
	if year == "0001" then return "" end
	return year .. "-" .. month .. "-" .. day
end

-- Dias desde 1970-01-01 para una fecha civil (algoritmo de Howard Hinnant).
local function daysFromCivil(year: number, month: number, day: number): number
	local y = year
	if month <= 2 then y -= 1 end
	local era = math.floor(y / 400)
	local yoe = y - era * 400
	local mp = if month > 2 then month - 3 else month + 9
	local doy = math.floor((153 * mp + 2) / 5) + day - 1
	local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
	return era * 146097 + doe - 719468
end

-- Dias hasta que vence la node key (`KeyExpiry` ISO-8601). nil si no hay
-- fecha valida. `nowMs` es el reloj del host (ms); 0 si no se pasa.
function M.expiryDays(value: any, nowMs: any): number?
	if type(value) ~= "string" or value == "" then return nil end
	local year, month, day = string.match(value, "^(%d%d%d%d)%-(%d%d)%-(%d%d)")
	if year == nil then return nil end
	local expiry = daysFromCivil(tonumber(year) or 0, tonumber(month) or 0, tonumber(day) or 0)
	local now = tonumber(nowMs) or 0
	local today = math.floor(now / 86400000)
	return expiry - today
end

-- El primer nombre DNS sin el punto final, listo para mostrar.
function M.shortName(value: any): string
	return stripDot(str(value))
end

-- El login esta pendiente cuando el backend publica una AuthURL.
function M.authPending(model: any): boolean
	if type(model) ~= "table" then return false end
	return str(model.authUrl) ~= ""
end

-- El backend esta conectado (Running y sin login pendiente).
function M.connected(model: any): boolean
	if type(model) ~= "table" then return false end
	return model.backendState == "Running" and not M.authPending(model)
end

-- Un fallo de `tailscale up/down/set` pide root cuando el mensaje lo dice.
-- Medido: la API local exige root u `OperatorUser` para las escrituras.
function M.rootRequired(_code: any, stdout: any, stderr: any): boolean
	local text = string.lower(str(stdout) .. "\n" .. str(stderr))
	if text == "" then return false end
	local needles = {
		"requires root",
		"must be run as root",
		"access denied",
		"permission denied",
		"operator",
		"not root",
		"needs root",
	}
	for _, needle in ipairs(needles) do
		if string.find(text, needle, 1, true) ~= nil then return true end
	end
	return false
end

-- Alias pedido por P8d-1: mismo criterio sobre el texto del error.
function M.permissionDenied(err: any): boolean
	return M.rootRequired(1, "", err)
end

-- Las acciones de escritura que la pagina puede pedir (siempre en allowlist).
M.VERBS = { up = true, down = true }

function M.validVerb(verb: any): boolean
	return type(verb) == "string" and M.VERBS[verb] == true
end

-- ── Preferencias (`tailscale get` / `tailscale set`) ───────────────────────

-- Parseo de la tabla humana de `tailscale get`:
--   NAME                           VALUE
--   accept-dns                     true
--   exit-node                      (vacio)
-- Devuelve clave -> valor ("" cuando esta vacio).
function M.parsePrefs(text: any): { [string]: string }
	local out: { [string]: string } = {}
	if type(text) ~= "string" then return out end
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		if trim(line) ~= "" then
			local name, value = string.match(line, "^%s*([^%s]+)%s*(.*)$")
			if name ~= nil and name ~= "NAME" then
				out[name] = trim(value or "")
			end
		end
	end
	return out
end

-- Flags editables desde el panel (P8d-1). El service solo acepta estas
-- claves al armar `tailscale set --<flag>=<valor>`.
M.PREF_KINDS = {
	["accept-dns"] = "bool",
	["accept-routes"] = "bool",
	["advertise-exit-node"] = "bool",
	["ssh"] = "bool",
	["shields-up"] = "bool",
	["auto-update"] = "bool",
	["update-check"] = "bool",
	["exit-node-allow-lan-access"] = "bool",
	["exit-node"] = "value",
	["hostname"] = "value",
}

-- Orden estable para la pagina (toggles primero, despues valores).
M.PREF_BOOLS = {
	"accept-dns",
	"accept-routes",
	"advertise-exit-node",
	"ssh",
	"shields-up",
	"auto-update",
	"update-check",
}

M.PREF_VALUE_KEYS = { "exit-node", "hostname" }

function M.isPrefKey(key: any): boolean
	return type(key) == "string" and M.PREF_KINDS[key] ~= nil
end

-- Mapa clave -> flag (nombre largo de `tailscale set`).
function M.prefFlags(): { [string]: string }
	local out: { [string]: string } = {}
	for key in pairs(M.PREF_KINDS) do out[key] = "--" .. key end
	return out
end

-- `^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$` (RFC-ish, sin guion inicial/final).
function M.validHostname(value: any): boolean
	if type(value) ~= "string" then return false end
	if string.match(value, "^[a-zA-Z0-9][a-zA-Z0-9-]*$") == nil then return false end
	return #value <= 63
end

function M.validHostnameOrEmpty(value: any): boolean
	if type(value) ~= "string" then return false end
	if value == "" then return true end
	return M.validHostname(value)
end

-- IP de Tailscale (100.x.y.z) para exit-node/ping.
function M.isTailscaleIP(value: any): boolean
	if type(value) ~= "string" then return false end
	return string.match(value, "^100%.%d+%.%d+%.%d+$") ~= nil
end

function M.validExitNode(value: any): boolean
	if type(value) ~= "string" then return false end
	if value == "" then return true end
	if M.isTailscaleIP(value) then return true end
	if value == "auto:any" then return true end
	return M.validHostname(value)
end

-- Argumento de `tailscale set` para una clave permitida (nil si no aplica).
-- Una bandera por llamada: el service arma `{ "tailscale", "set", arg }`.
function M.setArg(key: any, value: any): string?
	if type(key) ~= "string" then return nil end
	local kind = M.PREF_KINDS[key]
	if kind == nil then return nil end
	if kind == "bool" then
		local flag: boolean
		if value == true or value == "true" then
			flag = true
		elseif value == false or value == "false" then
			flag = false
		else
			return nil
		end
		return "--" .. key .. "=" .. (if flag then "true" else "false")
	end
	if type(value) ~= "string" then return nil end
	if string.find(value, "\n", 1, true) ~= nil or string.find(value, "\r", 1, true) ~= nil then return nil end
	if key == "hostname" then
		if not M.validHostnameOrEmpty(value) then return nil end
	elseif key == "exit-node" then
		if not M.validExitNode(value) then return nil end
	end
	return "--" .. key .. "=" .. value
end

-- Peers que ofrecen ser exit node (`ExitNodeOption == true`).
function M.exitNodes(peers: any): { any }
	local out: { any } = {}
	if type(peers) ~= "table" then return out end
	for _, peer in ipairs(peers) do
		if type(peer) == "table" and peer.exitNodeOption == true then table.insert(out, peer) end
	end
	return out
end

-- El operador esta habilitado cuando `operator` coincide con el usuario.
function M.isOperator(prefs: any, user: any): boolean
	if type(prefs) ~= "table" then return false end
	local operator = str(prefs.operator)
	local who = str(user)
	if operator == "" or who == "" then return false end
	return operator == who
end

-- Comando de desbloqueo que se muestra para copiar (el panel no corre sudo).
function M.operatorCommand(user: any): string
	local who = str(user)
	if who == "" then who = "$USER" end
	return "sudo tailscale set --operator=" .. who
end

-- Target de `tailscale ping`: IP 100.x o IP/DNSName de un peer conocido.
function M.validTarget(target: any, peers: any): boolean
	if type(target) ~= "string" or target == "" then return false end
	if string.find(target, "\n", 1, true) ~= nil or string.find(target, "\r", 1, true) ~= nil then return false end
	if M.isTailscaleIP(target) then return true end
	if type(peers) == "table" then
		for _, peer in ipairs(peers) do
			if type(peer) == "table" then
				if str(peer.ip) == target then return true end
				if str(peer.dnsName) ~= "" and str(peer.dnsName) == target then return true end
			end
		end
	end
	return false
end

-- Ultima linea util de `tailscale ping --c 1 --timeout 2s <target>`.
function M.pingResult(text: any): string
	if type(text) ~= "string" then return "" end
	local last = ""
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		local clean = trim(line)
		if clean ~= "" then last = clean end
	end
	return last
end

-- `tailscale netcheck --format json` (decodificado) + salida humana opcional
-- para el nombre del DERP mas cercano (`Nearest DERP: Miami (mia 70.7ms)`).
-- Devuelve nil si no hay datos.
function M.parseNetcheck(data: any, human: any): any?
	local tableData = type(data) == "table" and data or nil
	local text = if type(human) == "string" then human else ""
	if tableData == nil and text == "" then return nil end
	local derp = ""
	if text ~= "" then
		local line = string.match(text, "Nearest DERP:%s*([^\n]+)")
		if line ~= nil then derp = trim(line) end
	end
	if derp == "" and tableData ~= nil and type(tableData.PreferredDERP) == "number" then
		derp = "DERP " .. tostring(tableData.PreferredDERP)
	end
	local udp, ipv4, ipv6, upnp, mapping
	if tableData ~= nil then
		udp = tableData.UDP == true
		ipv4 = tableData.IPv4 == true
		ipv6 = tableData.IPv6 == true
		upnp = tableData.UPnP == true
		mapping = tableData.MappingVariesByDestIP == true
	else
		udp = string.find(text, "UDP: true", 1, true) ~= nil
		ipv4 = string.find(text, "IPv4: yes", 1, true) ~= nil
		ipv6 = string.find(text, "IPv6: yes", 1, true) ~= nil
		upnp = string.find(text, "PortMapping: UPnP", 1, true) ~= nil
		mapping = string.find(text, "MappingVariesByDestIP: true", 1, true) ~= nil
	end
	return {
		udp = udp == true,
		ipv4 = ipv4 == true,
		ipv6 = ipv6 == true,
		upnp = upnp == true,
		mappingVaries = mapping == true,
		derp = derp,
	}
end

-- ── Serve / Funnel (P8d-2, solo lectura) ───────────────────────────────────

-- `tailscale serve status --json` (decodificado) + texto de `tailscale funnel
-- status`. Devuelve `{ configured, entries = { {port, host, path, target,
-- mode, funnel} } }`. Forma medida del JSON con config:
--   { "TCP": { "443": { "HTTPS": true } },
--     "Web": { "host.ts.net:443": { "Handlers": { "/": { "Proxy": "http://127.0.0.1:8080" } } } },
--     "AllowFunnel": { "host.ts.net:443": true } }
-- Vacio: `{}` y `"No serve config"`.
function M.parseServe(jsonData: any, funnelText: any): any
	local entries: { any } = {}
	local data = if type(jsonData) == "table" then jsonData else {}
	local allowFunnel = if type(data.AllowFunnel) == "table" then data.AllowFunnel else {}
	local funnelString = if type(funnelText) == "string" then funnelText else ""
	local funnelLower = string.lower(funnelString)
	local function funnelFor(hostPort: string, host: string, port: string): boolean
		if allowFunnel[hostPort] == true then return true end
		if type(allowFunnel[host]) == "table" and allowFunnel[host][port] == true then return true end
		if funnelLower == "" then return false end
		if string.find(funnelLower, "no serve config", 1, true) ~= nil then return false end
		local hasFunnelWord = string.find(funnelLower, "funnel", 1, true) ~= nil
		if not hasFunnelWord then return false end
		if hostPort ~= "" and string.find(funnelLower, string.lower(hostPort), 1, true) ~= nil then return true end
		if host ~= "" and string.find(funnelLower, string.lower(host), 1, true) ~= nil then return true end
		return false
	end
	local web = if type(data.Web) == "table" then data.Web else {}
	for hostPort, site in pairs(web) do
		if type(hostPort) == "string" and type(site) == "table" then
			local host, port = string.match(hostPort, "^(.*):(%d+)$")
			if host == nil then host, port = hostPort, "" end
			local handlers = if type(site.Handlers) == "table" then site.Handlers else if type(site.handlers) == "table" then site.handlers else {}
			local mode = "https"
			local tcp = if type(data.TCP) == "table" and port ~= "" then data.TCP[port] else nil
			if type(tcp) == "table" then
				if tcp.HTTPS == false or (tcp.HTTP == true and tcp.HTTPS ~= true) then mode = "http" end
			end
			local funnel = funnelFor(hostPort, host, port)
			for path, handler in pairs(handlers) do
				if type(handler) == "table" then
					local target = str(handler.Proxy or handler.Path or handler.Text or handler.Target or handler.URL)
					table.insert(entries, {
						port = port,
						host = host,
						path = str(path),
						target = target,
						mode = mode,
						funnel = funnel,
					})
				end
			end
		end
	end
	if #entries == 0 then
		local tcpMap = if type(data.TCP) == "table" then data.TCP else {}
		for port, info in pairs(tcpMap) do
			if type(port) == "string" and type(info) == "table" then
				local mode = if info.HTTPS == true then "https" else "http"
				table.insert(entries, {
					port = port,
					host = "",
					path = "",
					target = "",
					mode = mode,
					funnel = false,
				})
			end
		end
	end
	-- Respaldo: si el JSON vino vacio pero `funnel status` lista proxies.
	if #entries == 0 and funnelString ~= "" and string.find(funnelLower, "no serve config", 1, true) == nil then
		local currentPort = ""
		local currentHost = ""
		for line in string.gmatch(funnelString .. "\n", "([^\n]*)\n") do
			local url = string.match(line, "https?://([%w%._%-]+):(%d+)")
			if url ~= nil then
				currentHost, currentPort = url, string.match(line, "https?://[%w%._%-]+:(%d+)") or ""
			else
				local onlyHost = string.match(line, "https?://([%w%._%-]+)")
				if onlyHost ~= nil then currentHost, currentPort = onlyHost, "443" end
			end
			local proxy = string.match(line, "|%s*%-%-%s*%S*%s*proxy%s+(%S+)") or string.match(line, "proxy%s+(%S+)")
			if proxy ~= nil then
				table.insert(entries, {
					port = currentPort,
					host = currentHost,
					path = "/",
					target = proxy,
					mode = "https",
					funnel = string.find(funnelLower, "funnel", 1, true) ~= nil,
				})
			end
		end
	end
	table.sort(entries, function(a: any, b: any)
		local ap, bp = tonumber(a.port) or 0, tonumber(b.port) or 0
		if ap ~= bp then return ap < bp end
		if a.host ~= b.host then return a.host < b.host end
		return tostring(a.path) < tostring(b.path)
	end)
	return {
		configured = #entries > 0,
		entries = entries,
		count = #entries,
	}
end

-- ── Serve / Funnel (P8d-3: puertos con confirmacion) y avanzadas (P8d-4) ──

-- Modos de `--netfilter-mode` medidos en `tailscale set --help` (1.106.5):
-- "netfilter mode (one of on, nodivert, off)".
M.NETFILTER_MODES = { "on", "nodivert", "off" }

-- Claves avanzadas que pueden romper conectividad: se editan aparte, con
-- aviso y confirmacion en la pagina.
M.ADVANCED_KINDS = {
	["advertise-routes"] = "cidr",
	["netfilter-mode"] = "enum",
	["snat-subnet-routes"] = "bool",
	["stateful-filtering"] = "bool",
}

M.ADVANCED_KEYS = { "advertise-routes", "netfilter-mode", "snat-subnet-routes", "stateful-filtering" }

function M.isAdvancedKey(key: any): boolean
	return type(key) == "string" and M.ADVANCED_KINDS[key] ~= nil
end

-- Puerto TCP valido 1..65535. Acepta numero o texto de digitos; devuelve
-- `(ok, normalizado)` con el numero canonico sin ceros a la izquierda.
function M.validPort(value: any): (boolean, string?)
	local text = ""
	if type(value) == "number" then
		if value ~= math.floor(value) then return false, nil end
		text = tostring(math.floor(value))
	elseif type(value) == "string" then
		text = value
	else
		return false, nil
	end
	if string.match(text, "^%d+$") == nil then return false, nil end
	local number = tonumber(text)
	if number == nil or number < 1 or number > 65535 then return false, nil end
	return true, tostring(math.floor(number))
end

-- Destino de Serve/Funnel: SOLO loopback HTTP `http://127.0.0.1:<puerto>`.
-- Nunca archivos, directorios, `unix:` ni hosts distintos de 127.0.0.1.
function M.validServeTarget(target: any): boolean
	if type(target) ~= "string" then return false end
	local port = string.match(target, "^http://127%.0%.0%.1:(%d+)$")
	if port == nil then return false end
	local ok = M.validPort(port)
	return ok
end

-- Un CIDR IPv4 `a.b.c.d/p` con octetos 0..255 y prefijo 0..32.
local function validCidr(token: string): boolean
	local a, b, c, d, prefix = string.match(token, "^(%d+)%.(%d+)%.(%d+)%.(%d+)/(%d+)$")
	if a == nil then return false end
	for _, part in ipairs({ a, b, c, d }) do
		local number = tonumber(part)
		if number == nil or number > 255 then return false end
		if #part > 1 and string.sub(part, 1, 1) == "0" then return false end
	end
	local bits = tonumber(prefix)
	if bits == nil or bits > 32 then return false end
	if #prefix > 1 and string.sub(prefix, 1, 1) == "0" then return false end
	return true
end

-- Lista de CIDRs separada por comas (`10.0.0.0/8,192.168.0.0/24`). Vacio es
-- valido: `--advertise-routes=` deja de anunciar rutas (asi lo documenta el
-- `--help`). Rechaza elementos vacios, espacios y basura.
function M.validCidrList(text: any): boolean
	if type(text) ~= "string" then return false end
	if string.find(text, "\n", 1, true) ~= nil or string.find(text, "\r", 1, true) ~= nil then return false end
	if text == "" then return true end
	if string.find(text, " ", 1, true) ~= nil or string.find(text, "\t", 1, true) ~= nil then return false end
	local count = 0
	for token in string.gmatch(text .. ",", "([^,]*),") do
		if token == "" then return false end
		if not validCidr(token) then return false end
		count += 1
	end
	return count > 0
end

-- Argumento de `tailscale set` para las claves avanzadas (nil si no aplica).
function M.prefArgAdvanced(key: any, value: any): string?
	if type(key) ~= "string" then return nil end
	local kind = M.ADVANCED_KINDS[key]
	if kind == nil then return nil end
	if kind == "bool" then
		local flag: boolean
		if value == true or value == "true" then
			flag = true
		elseif value == false or value == "false" then
			flag = false
		else
			return nil
		end
		return "--" .. key .. "=" .. (if flag then "true" else "false")
	end
	if type(value) ~= "string" then return nil end
	if string.find(value, "\n", 1, true) ~= nil or string.find(value, "\r", 1, true) ~= nil then return nil end
	if key == "advertise-routes" then
		if not M.validCidrList(value) then return nil end
		return "--advertise-routes=" .. value
	end
	if key == "netfilter-mode" then
		for _, mode in ipairs(M.NETFILTER_MODES) do
			if value == mode then return "--netfilter-mode=" .. value end
		end
		return nil
	end
	return nil
end

function M.validServeKind(kind: any): boolean
	return kind == "serve" or kind == "funnel"
end

-- Argumentos de `tailscale serve|funnel --bg --https=<puerto> <target>`
-- (sintaxis medida con `tailscale serve --help` / `funnel --help` 1.106.5).
-- `kind` solo `serve` o `funnel`; el destino es loopback http y el puerto
-- 1..65535. Sin target se asume el mismo puerto en 127.0.0.1.
function M.serveArgs(kind: any, port: any, target: any): { string }?
	if not M.validServeKind(kind) then return nil end
	local ok, normalized = M.validPort(port)
	if not ok or normalized == nil then return nil end
	local destination = target
	if destination == nil or destination == "" then destination = "http://127.0.0.1:" .. normalized end
	if not M.validServeTarget(destination) then return nil end
	return { kind, "--bg", "--https=" .. normalized, destination }
end

-- Apagar un puerto sin tocar el resto: `serve|funnel --https=<p> off`.
function M.serveOffArgs(kind: any, port: any): { string }?
	if not M.validServeKind(kind) then return nil end
	local ok, normalized = M.validPort(port)
	if not ok or normalized == nil then return nil end
	return { kind, "--https=" .. normalized, "off" }
end

-- Texto corto de las IPs para la fila propia ("100.120.59.1 · fd7a:…").
function M.ipSummary(ips: any, max: number?): string
	if type(ips) ~= "table" then return "" end
	local limit = max or 2
	local parts: { string } = {}
	for index, ip in ipairs(ips) do
		if index > limit then break end
		table.insert(parts, tostring(ip))
	end
	return table.concat(parts, " · ")
end

return M
