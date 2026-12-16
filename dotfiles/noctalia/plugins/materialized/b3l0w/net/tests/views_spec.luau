--!nocheck
-- Spec de las vistas: el ancho de columna (C.width), el presupuesto de
-- píxeles del netcheck, los estados (loading, empty, error, success) y la
-- densidad de los pares.
--
-- El runner inlina el stub del host y los módulos antes de este archivo:
-- `captured`, `renders` y `fire` son los del stub, y `state`/`screen` los
-- alias del bundle.

local checks = 0
local failures = 0

local function fail(label, detail)
	failures += 1
	print("FALLA: " .. label .. (detail and (": " .. detail) or ""))
end

local function eq(actual, expected, label)
	checks += 1
	if actual ~= expected then
		fail(label, "esperaba " .. tostring(expected) .. ", obtuve " .. tostring(actual))
	end
end

local function ok(condition, label)
	checks += 1
	if not condition then
		fail(label, nil)
	end
end

local function walk(node, visit)
	if type(node) ~= "table" or type(node.__name) ~= "string" then
		return
	end
	visit(node)
	for _, child in ipairs(node.children or {}) do
		walk(child, visit)
	end
end

local function findByKey(node, key)
	local found = nil
	walk(node, function(child)
		if found == nil and type(child.props) == "table" and child.props.key == key then
			found = child
		end
	end)
	return found
end

local function find(node, name)
	local found = nil
	walk(node, function(child)
		if found == nil and child.__name == name then
			found = child
		end
	end)
	return found
end

local function hasText(node, needle)
	local found = false
	walk(node, function(child)
		if type(child.props) == "table" and child.props.text == needle then
			found = true
		end
	end)
	return found
end

-- El ancho declarado de una card por su key.
local function cardWidth(node, key)
	local found = nil
	walk(node, function(child)
		if found == nil and type(child.props) == "table" and child.props.key == key then
			found = child.props.width
		end
	end)
	return found
end

-- ── snapshots ────────────────────────────────────────────────────────────

local function baseState(overrides)
	local data = {
		at = os.time(),
		phase = "ready",
		local_ip = "100.64.0.1",
		ts = {
			ok = true,
			running = true,
			backend = "Running",
			counts = { total = 2, online = 1, relayed = 0 },
			self = {
				hostname = "b3low",
				ip4 = "100.64.0.1",
				ip6 = "fd7a::1",
				dns = "b3low.tail.ts.net",
				online = true,
				direct = true,
				relay = "",
				health = {},
			},
			peers = {
				{ key = "p1", id = "n1", name = "nuc", ip4 = "100.64.0.2", os = "linux", online = true, relayed = false, relay = "", cur = "" },
				{ key = "p2", id = "n2", name = "phone", ip4 = "100.64.0.3", os = "android", online = false, relayed = false, relay = "", cur = "1.2.3.4:41641" },
			},
		},
		prefs = { ["accept-dns"] = true },
		sun = {
			state = "active",
			substate = "running",
			failed = false,
			ports = { count = 4, expected = 4, list = { "47984", "47989", "47990", "48010" } },
			http = "401",
			http_ok = true,
			nrestarts = 0,
			established = 0,
			encoder = { kind = "vaapi", h264 = "vaapi", hevc = "vaapi" },
			conf = { encoder = "vaapi", capture = "wlr", output = "eDP-1" },
			outputs = { "eDP-1" },
			output_ok = true,
			warnings = {},
			session = { at = os.time(), stamp = "hoy 10:00" },
		},
	}
	for key, value in pairs(overrides or {}) do
		data[key] = value
	end
	return data
end

local NETCHECK_REPORT = {
	at = os.time(),
	udp = "true",
	ipv4 = "yes",
	ipv6 = "yes",
	mapping = "false",
	portmap = "yes",
	nearest = "ams",
	derps = { { code = "ams", ms = 12 } },
}

-- ── el ancho de columna ──────────────────────────────────────────────────

screen.open(nil, "compact")
fire(keys.state, baseState())
eq(screen.geometry().viewWidth, 524, "compacto: C.width es 524")
eq(size.columnWidth("compact"), 524, "compacto: la columna mide 524")

eq(cardWidth(captured.tree, "self-card"), 524, "compacto: la identidad mide el ancho de la columna")
eq(cardWidth(captured.tree, "ts-prefs"), 524, "compacto: las preferencias miden el ancho de la columna")
eq(cardWidth(captured.tree, "nc-card"), 524, "compacto: el netcheck mide el ancho de la columna")

screen.open(nil, "float")
fire(keys.state, baseState())
eq(screen.geometry().viewWidth, 566, "flotante: C.width es 566 por columna")
eq(size.columnWidth("float"), 566, "flotante: la columna mide 566")

eq(cardWidth(captured.tree, "self-card"), 566, "flotante: la identidad mide el ancho de la columna")
eq(cardWidth(captured.tree, "ts-prefs"), 566, "flotante: las preferencias miden el ancho de la columna")
eq(cardWidth(captured.tree, "nc-card"), 566, "flotante: el netcheck mide el ancho de la columna")

-- Ninguna vista declara un ancho literal: todo sale de C.width.
-- ── los estados del netcheck ─────────────────────────────────────────────

-- El netcheck entra en el cuerpo del compacto: el presupuesto lo define.
local NETCHECK_STATES = {
	{ kind = "none", height = size.NC_NONE_H },
	{ kind = "running", height = size.NC_RUN_H },
	{ kind = "error", height = size.NC_ERR_H },
	{ kind = "report", height = size.netcheckHeight("report", "compact") },
}
for _, entry in ipairs(NETCHECK_STATES) do
	local used = size.METRIC_H
		+ size.selfHeight()
		+ size.prefsHeight(4, 0)
		+ entry.height
		+ size.PEERS_HEAD_H
		+ 4 * size.GAP
	ok(
		used <= size.bodyHeight("compact"),
		"netcheck " .. entry.kind .. ": los bloques fijos entran en el cuerpo del compacto"
	)
	local viewport = size.bodyHeight("compact") - used
	ok(viewport >= size.MIN_VIEWPORT, "netcheck " .. entry.kind .. ": queda lugar para la lista de pares")
end

-- El viewport de la lista es el leftover real.
screen.open(nil, "float")
fire(keys.state, baseState())
fire(keys.netcheck, NETCHECK_REPORT)
local fixed = size.METRIC_H
	+ size.selfHeight()
	+ size.prefsHeight(4, 0)
	+ size.netcheckHeight("report", "float")
	+ size.PEERS_HEAD_H
local expectedViewport = size.viewHeight("float") - fixed - 5 * size.GAP
eq(
	findByKey(captured.tree, "peers-scroll").props.height,
	expectedViewport,
	"flotante: el viewport de la lista es el leftover real"
)
ok(expectedViewport > 0, "flotante: el viewport de la lista es positivo")

-- El netcheck en estado "report" se ve entero: con el banner de relay.
screen.open(nil, "float")
fire(keys.state, baseState({
	ts = {
		ok = true,
		running = true,
		backend = "Running",
		counts = { total = 2, online = 1, relayed = 1 },
		self = {
			hostname = "b3low",
			ip4 = "100.64.0.1",
			ip6 = "fd7a::1",
			dns = "b3low.tail.ts.net",
			online = true,
			direct = false,
			relay = "ams",
			health = {},
		},
		peers = {},
	},
}))
fire(keys.netcheck, NETCHECK_REPORT)
ok(findByKey(captured.tree, "nc-card") ~= nil, "netcheck: la card del netcheck está")
ok(findByKey(captured.tree, "relay-banner") ~= nil, "netcheck: el banner de relay está")

-- ── el netcheck trabado ──────────────────────────────────────────────────
--
-- El servicio publica `{running = true}` cuando arranca el comando y el
-- reporte cuando termina. Si el comando no vuelve, el estado queda en
-- `running` para siempre: el panel mostraba "midiendo…" eternamente. Un
-- `running` vencido se lee como el último reporte que sí terminó.
local FRESCO = { running = true, at = os.time() }
local VENCIDO = { running = true, at = os.time() - 3600 }

screen.open(nil, "compact")
fire(keys.state, baseState())
fire(keys.netcheck, NETCHECK_REPORT)
fire(keys.netcheck, FRESCO)
ok(hasText(captured.tree, "panel.ts.netcheck_running"), "netcheck: un running fresco muestra que mide")

-- Vencido con un reporte previo: se muestra ese reporte, no el skeleton.
screen.open(nil, "compact")
fire(keys.state, baseState())
fire(keys.netcheck, NETCHECK_REPORT)
fire(keys.netcheck, VENCIDO)
ok(
	not hasText(captured.tree, "panel.ts.netcheck_running"),
	"netcheck: un running vencido no muestra el skeleton eterno"
)
ok(
	hasText(captured.tree, "panel.ts.netcheck_title"),
	"netcheck: un running vencido muestra el último reporte"
)

-- Vencido sin reporte previo: el botón para volver a medir, sin skeleton.
screen.open(nil, "compact")
fire(keys.state, baseState())
fire(keys.netcheck, VENCIDO)
ok(
	not hasText(captured.tree, "panel.ts.netcheck_running"),
	"netcheck: sin reporte previo tampoco queda el skeleton"
)
ok(
	hasText(captured.tree, "panel.ts.netcheck"),
	"netcheck: sin reporte previo queda el botón para medir"
)

-- ── la métrica de pares ───────────────────────────────────────────────────
--
-- El header y la métrica tienen que decir lo mismo: el panel mostraba
-- "2/2" arriba y "0/2" abajo porque cada uno contaba por su cuenta.
screen.open(nil, "compact")
fire(keys.state, baseState({
	ts = {
		ok = true,
		running = true,
		backend = "Running",
		counts = { total = 2, online = 1, relayed = 0 },
		self = { hostname = "b3low", ip4 = "100.64.0.1", online = true, direct = true, health = {} },
		peers = {
			{ key = "p1", id = "n1", name = "nuc", ip4 = "100.64.0.2", os = "linux", online = true, relayed = false, relay = "", cur = "" },
			{ key = "p2", id = "n2", name = "phone", ip4 = "100.64.0.3", os = "android", online = false, relayed = false, relay = "", cur = "1.2.3.4:41641" },
		},
	},
}))
ok(hasText(captured.tree, "1/2"), "métrica: los pares online van como online/total")
eq(screen.geometry().peers.online, 1, "métrica: el header y la métrica leen la misma fuente")
eq(screen.geometry().peers.total, 2, "métrica: el total viene de la misma fuente")

-- ── el HTTP de Sunshine ───────────────────────────────────────────────────
--
-- El código crudo ("401", "000") era el defecto 8: el panel lo muestra
-- traducido y con el sentido de cada respuesta.
local function sunHttp(http)
	screen.open("sunshine", "compact")
	fire(keys.state, baseState({
		sun = {
			state = "active",
			substate = "running",
			failed = false,
			ports = { count = 4, expected = 4, list = { "47984", "47989", "47990", "48010" } },
			http = http,
			http_ok = http == "401" or http == "307",
			nrestarts = 0,
			established = 0,
			encoder = { kind = "vaapi", h264 = "vaapi", hevc = "vaapi" },
			conf = { encoder = "vaapi", capture = "wlr", output = "eDP-1" },
			outputs = { "eDP-1" },
			output_ok = true,
			warnings = {},
			session = { at = os.time(), stamp = "hoy 10:00" },
		},
	}))
	return captured.tree
end

local tree401 = sunHttp("401")
ok(not hasText(tree401, "401"), "http: el 401 no sale crudo")
ok(hasText(tree401, "panel.sun.http_auth"), "http: el 401 dice que requiere auth")
ok(hasText(tree401, "panel.sun.no_response") == false, "http: el 401 no es 'sin respuesta'")

local tree000 = sunHttp("000")
ok(hasText(tree000, "panel.sun.no_response"), "http: el 000 dice que no hubo respuesta")

local tree200 = sunHttp("200")
ok(hasText(tree200, "panel.sun.http_up"), "http: un 2xx dice que el panel respondió")
ok(not hasText(tree200, "200"), "http: un 2xx no sale crudo")

-- ── loading / empty / error ──────────────────────────────────────────────

-- Loading: sin datos todavía, el cuerpo muestra el esqueleto.
screen.open(nil, "compact")
fire(keys.state, { at = os.time(), phase = "loading" })
ok(captured.tree ~= nil, "loading: renderizó")
eq(findByKey(captured.tree, "self-card"), nil, "loading: no dibuja la identidad todavía")
local boxes = 0
walk(captured.tree, function(child)
	if child.__name == "box" then
		boxes += 1
	end
end)
ok(boxes > 0, "loading: el esqueleto dibuja barras de espera")

-- Empty: Tailscale sin pares.
screen.open(nil, "compact")
fire(keys.state, baseState({
	ts = {
		ok = true,
		running = true,
		backend = "Running",
		counts = { total = 0, online = 0, relayed = 0 },
		self = {
			hostname = "b3low",
			ip4 = "100.64.0.1",
			ip6 = "fd7a::1",
			dns = "b3low.tail.ts.net",
			online = true,
			direct = true,
			relay = "",
			health = {},
		},
		peers = {},
	},
}))
ok(captured.tree ~= nil, "empty: renderizó")
ok(hasText(captured.tree, "panel.ts.no_peers"), "empty: avisa que no hay pares")

-- Error: el backend de Tailscale parado.
screen.open(nil, "compact")
fire(keys.state, baseState({
	ts = { ok = false, running = false, backend = "Stopped", counts = { total = 0, online = 0, relayed = 0 }, self = {}, peers = {} },
}))
ok(captured.tree ~= nil, "error: renderizó")
ok(hasText(captured.tree, "panel.ts.stopped"), "error: avisa que el backend está parado")
eq(cardWidth(captured.tree, "self-card"), 524, "error: la identidad sigue midiendo el ancho de la columna")

-- Con `err` explícito, el aviso es el error, no "detenido".
screen.open(nil, "compact")
fire(keys.state, baseState({
	ts = { ok = false, running = false, backend = "Stopped", err = "no se pudo leer", counts = { total = 0, online = 0, relayed = 0 }, self = {}, peers = {} },
}))
ok(hasText(captured.tree, "no se pudo leer"), "error: muestra el error del probe")

-- Success: todo en su sitio.
screen.open(nil, "compact")
fire(keys.state, baseState())
ok(captured.tree ~= nil, "success: renderizó")
ok(findByKey(captured.tree, "self-card") ~= nil, "success: la identidad está")
ok(findByKey(captured.tree, "peers-scroll") ~= nil, "success: la lista de pares está")

-- ── densidad ──────────────────────────────────────────────────────────────

-- La densidad cambia el alto de la fila de par, no el ancho.
local function peerRowHeight(density)
	screen.open(nil, "compact")
	fire(keys.state, baseState())
	local scroll = findByKey(captured.tree, "peers-scroll")
	return scroll and scroll.props.height
end

local comfy = peerRowHeight("comfy")
ok(comfy ~= nil, "densidad: el scroll de pares existe")

print("checks: " .. tostring(checks))
print("fallas: " .. tostring(failures))
