--!nocheck
-- Spec de la pantalla: la raíz con el ancho/alto del modo, el cromo por modo
-- (header, tabs o chips, footer), las dos columnas del flotante, el contexto
-- de pestaña, las teclas y los wrappers.
--
-- El runner inlina el stub del host y los módulos (state, screen, vistas y los
-- dos wrappers) antes de este archivo: `captured`, `renders` y `fire` son los
-- del stub, y `state`/`screen`/`net_panel`/`net_float` los alias del bundle.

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

local function find(node, name)
	local found = nil
	walk(node, function(child)
		if found == nil and child.__name == name then
			found = child
		end
	end)
	return found
end

local function findAllButtons(node)
	local out = {}
	walk(node, function(child)
		if child.__name == "button" then
			table.insert(out, child)
		end
	end)
	return out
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

-- Un botón con un glifo: las acciones de la pantalla son sólo íconos.
local function buttonWithGlyph(node, glyph)
	local found = nil
	walk(node, function(child)
		if found == nil and child.__name == "button" and type(child.props) == "table" and child.props.glyph == glyph then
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

-- Un texto que CONTIENE la aguja: los chips y las líneas compuestas
-- concatenan la clave con su valor.
local function hasTextPart(node, needle)
	local found = false
	walk(node, function(child)
		if type(child.props) == "table" and type(child.props.text) == "string" then
			if string.find(child.props.text, needle, 1, true) ~= nil then
				found = true
			end
		end
	end)
	return found
end

local function labelWithWidth(node)
	local bad = false
	walk(node, function(child)
		if child.__name == "label" and type(child.props) == "table" and child.props.width ~= nil then
			bad = true
		end
	end)
	return bad
end

-- Snapshot realista: dos pares (uno por relay), Sunshine activo con 4 puertos.
local DATA = {
	at = os.time(),
	phase = "ready",
	local_ip = "100.64.0.1",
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
		peers = {
			{ key = "p1", id = "n1", name = "nuc", ip4 = "100.64.0.2", os = "linux", online = true, relayed = true, relay = "ams", cur = "" },
			{ key = "p2", id = "n2", name = "phone", ip4 = "100.64.0.3", os = "android", online = false, relayed = false, cur = "1.2.3.4:41641" },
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

local NETCHECK = {
	at = os.time(),
	udp = "true",
	ipv4 = "yes",
	ipv6 = "yes",
	mapping = "false",
	portmap = "yes",
	nearest = "ams",
	derps = { { code = "ams", ms = 12 } },
}

-- `open` siembra del host (vacío en el stub): el spec empuja el snapshot por
-- el watcher después de montar, que es el camino real de datos.
local function mount(mode, context)
	screen.open(context, mode)
	fire(keys.state, DATA)
	fire(keys.netcheck, NETCHECK)
end

-- ── compacto: raíz y cromo ──────────────────────────────────────────────

mount("compact", nil)
ok(captured.tree ~= nil, "compacto: renderizó")
eq(captured.tree.__name, "column", "compacto: la raíz es una column")
eq(captured.tree.props.flexGrow, 1, "compacto: la raíz crece")
eq(captured.tree.props.width, 536, "compacto: la raíz pide el ancho útil (536)")
eq(captured.tree.props.height, 720, "compacto: la raíz pide el alto del modo (720)")
eq(captured.tree.props.fill, nil, "compacto: la raíz no lleva fill")
ok(not labelWithWidth(captured.tree), "compacto: ningún label lleva width")
eq(#captured.tree.children, 4, "compacto: header, tabs, cuerpo y footer")

-- El header: una línea con título y estado, sin elipsis de 48 caracteres.
local header = captured.tree.children[1]
eq(header.__name, "row", "compacto: el header es una row")
eq(header.props.height, size.HEADER_H, "compacto: el header lleva su alto presupuestado")
local status = header.children[1].children[2]
eq(status.props.maxWidth, size.headerStatusWidth("compact"), "compacto: el estado se acota con el ancho real")
ok((status.props.maxWidth or 0) > 48 * 5, "compacto: el estado no se recorta a 48 caracteres")

-- La fila de tabs: dos pestañas y el chip del módulo que NO se ve.
local tabsRow = captured.tree.children[2]
eq(tabsRow.props.height, size.TABS_H, "compacto: la fila de tabs lleva su alto")
eq(#findAllButtons(tabsRow), 2, "compacto: la fila de tabs tiene las dos pestañas")
local tabButtons = findAllButtons(tabsRow)
eq(tabButtons[1].props.selected, true, "compacto: la pestaña activa va marcada")
eq(tabButtons[2].props.selected, false, "compacto: la pestaña inactiva no")
ok(hasTextPart(tabsRow, "panel.tab.sunshine"), "compacto: el chip muestra el módulo que no se ve")

-- El footer es una línea y NO tiene la nota de sólo lectura (segunda prioridad).
local footer = captured.tree.children[4]
eq(footer.props.height, size.FOOTER_H, "compacto: el footer lleva su alto")
ok(not hasText(footer, "panel.readonly"), "compacto: el footer no gasta una línea en la nota de sólo lectura")
ok(hasText(footer, "panel.updated"), "compacto: el footer dice cuándo se leyó")

-- ── flotante: dos columnas, sin tabs ─────────────────────────────────────

mount("float", nil)
eq(screen.geometry().mode, "float", "flotante: el modo es float")
eq(captured.tree.props.width, 1156, "flotante: la raíz pide el ancho útil (1156)")
eq(captured.tree.props.height, 880, "flotante: la raíz pide el alto del modo (880)")
eq(#captured.tree.children, 4, "flotante: header, chips, cuerpo y footer")

-- La segunda fila es el strip de chips: NO hay tabs en el flotante.
local chrome = captured.tree.children[2]
eq(chrome.props.height, size.CHIPS_H, "flotante: el strip de chips lleva su alto")
eq(#findAllButtons(chrome), 0, "flotante: el flotante no tiene fila de tabs")
ok(hasTextPart(chrome, "panel.ts.self_title"), "flotante: chip del backend")
ok(hasTextPart(chrome, "panel.tab.sunshine"), "flotante: chip de Sunshine")

-- Las dos columnas: cada una con su título de sección.
ok(hasText(captured.tree, "panel.tab.tailscale"), "flotante: título de la columna Tailscale")
ok(hasText(captured.tree, "panel.tab.sunshine"), "flotante: título de la columna Sunshine")
local body = captured.tree.children[3]
eq(body.__name, "row", "flotante: el cuerpo es una fila de columnas")
eq(#body.children, 2, "flotante: el cuerpo tiene dos columnas")
for _, column in ipairs(body.children) do
	eq(column.__name, "column", "flotante: cada columna es una column")
	eq(column.props.width, size.columnWidth("float"), "flotante: cada columna mide el ancho de columna")
	eq(column.props.height, size.bodyHeight("float"), "flotante: cada columna llena el cuerpo")
end
eq(body.props.gap, size.COLUMN_GAP, "flotante: el gap entre columnas")

-- El footer del flotante sí tiene lugar para la nota de sólo lectura.
ok(hasText(captured.tree.children[4], "panel.readonly"), "flotante: el footer conserva la nota de sólo lectura")

-- ── el header y la métrica, una sola fuente ───────────────────────────────
--
-- El subtítulo del header y la métrica de la vista se contradecían: el
-- header contaba los pares online y la métrica los totales. Ahora ambos
-- leen la misma fuente, así que el spec lo fija.
eq(screen.geometry().peers.online, 1, "header: los pares online vienen de la fuente común")
eq(screen.geometry().peers.total, 2, "header: el total de pares viene de la fuente común")
eq(screen.geometry().peers.relayed, 1, "header: los pares por relay vienen de la fuente común")

-- ── el modo float ignora las teclas de pestaña ───────────────────────────

local floatFocus = screen.geometry().focus
screen.key("Right", true)
eq(screen.geometry().tab, "tailscale", "flotante: Left/Right no cambian de pestaña")
eq(screen.geometry().focus, floatFocus, "flotante: Left/Right no mueven el foco")

-- ── pestañas ─────────────────────────────────────────────────────────────

mount("compact", nil)
screen.key("Right", true)
eq(screen.geometry().tab, "sunshine", "teclas: Right cambia a Sunshine")
screen.key("Left", true)
eq(screen.geometry().tab, "tailscale", "teclas: Left vuelve a Tailscale")

-- El contexto de apertura elige la pestaña.
screen.open("sunshine", "compact")
eq(screen.geometry().tab, "sunshine", "open: el contexto sunshine abre esa pestaña")
screen.open(nil, "compact")
eq(screen.geometry().tab, "tailscale", "open: sin contexto abre Tailscale")

-- ── compuerta de cierre ──────────────────────────────────────────────────

screen.close()
eq(screen.geometry().open, false, "close: la pantalla queda cerrada")
local before = renders.n
fire(keys.state, DATA)
eq(renders.n, before, "close: un fire posterior no renderiza")

-- ── wrappers ─────────────────────────────────────────────────────────────

local float_entry = net_float()
local panel_entry = net_panel()

float_entry.onOpen(nil)
eq(screen.geometry().mode, "float", "wrapper float: modo flotante")
eq(screen.geometry().width, 1180, "wrapper float: ancho 1180")
eq(screen.geometry().entry, "b3l0w/net:float", "wrapper float: entry de float")
ok(captured.tree ~= nil, "wrapper float: renderizó")

panel_entry.onOpen(nil)
eq(screen.geometry().mode, "compact", "wrapper panel: modo compacto")
eq(screen.geometry().width, 560, "wrapper panel: ancho 560")
eq(screen.geometry().entry, "b3l0w/net:panel", "wrapper panel: entry de panel")

print("checks: " .. tostring(checks))
print("fallas: " .. tostring(failures))
