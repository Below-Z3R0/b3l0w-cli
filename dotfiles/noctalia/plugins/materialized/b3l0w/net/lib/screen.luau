--!nonstrict
-- Pantalla compartida de b3l0w/net: modo, cromo, cuerpo por vista, teclas,
-- reloj de animación y watchers.
--
-- DOS COMPOSICIONES, una por modo:
--
-- - Compacto: header + fila de tabs (Tailscale | Sunshine) + el cuerpo de UNA
--   vista + footer. Un solo cuerpo, el de la pestaña activa.
-- - Flotante: header + strip de chips + DOS columnas (Tailscale | Sunshine) +
--   footer. Sin fila de tabs: las dos columnas se ven a la vez.
--
-- No define callbacks globales: `panel.luau` y `float.luau` son wrappers que
-- pasan el modo al montar. El service es la única fuente de datos: acá sólo se
-- leen snapshots y se publican requests por `lib/state`.

local keys = require("./keys.luau")
local tokens = require("./tokens.luau")
local theme = require("./theme.luau")
local kit = require("./ui.luau")
local layout = require("./layout.luau")
local prefs = require("./prefs.luau")
local G = require("./panel_size.luau")
local fmt = require("./fmt.luau")
local tail = require("./tail.luau")
local anim = require("./anim.luau")
local state = require("./state.luau")
local sun = require("./sun.luau")
local tailscale = require("./views/tailscale.luau")
local sunshine = require("./views/sunshine.luau")

local T = noctalia.tr
local M = {}

local TABS = {
	{ value = "tailscale", key = "panel.tab.tailscale" },
	{ value = "sunshine", key = "panel.tab.sunshine" },
}

-- El estado de la pantalla: un solo módulo de lib, sin globals del host.
local S = {
	open = false,
	-- El último netcheck que terminó bien: el estado en `running` pisa el
	-- reporte, así que sin esta memoria un comando trabado dejaba el panel
	-- en "midiendo…" para siempre.
	netcheck = nil,
	mode = "compact",
	width = G.COMPACT_W,
	entry = keys.panel,
	tab = "tailscale",
	confirm = nil,
	flash = nil,
	flashAt = 0,
	exitPicker = false,
	focus = 0, -- fila de par revelada por Prior/Next dentro del scroll
	anim = { t = 1, ms = 220 },
}

local render = function() end

local function tbl(value)
	return if type(value) == "table" then value else {}
end

local function snap()
	return state.get(keys.state)
end

local function tsTable()
	return tbl(snap().ts)
end

local function sunTable()
	return tbl(snap().sun)
end

local function ageOf(stamp)
	return fmt.age_text(stamp, T, noctalia.trp)
end

local function send(payload)
	state.send(keys.request, tostring(tbl(payload).action or ""), payload)
end

local function copied(text)
	local value = tostring(text or "")
	if value == "" then
		return
	end
	noctalia.copyToClipboard(value, "text/plain")
	S.flash = T("panel.copied")
	S.flashAt = os.time()
	render()
end

-- La URL del panel web de Sunshine, con la IP local del snapshot.
local function webUrl()
	local ip = tostring(snap().local_ip or "")
	return "https://" .. (if ip ~= "" then ip else "127.0.0.1") .. ":" .. tostring(sun.WEB_PORT)
end

-- Un bloque listo para pegar en un issue: hoy hay que juntar tres comandos a
-- mano en una terminal.
local function diagnostic()
	local ts, sunState = tsTable(), sunTable()
	local nc = state.get(keys.netcheck)
	local self_node, counts, conf = tbl(ts.self), tbl(ts.counts), tbl(sunState.conf)
	local out = {
		"== b3l0w-net diagnostic =",
		"== Tailscale =",
		"backend: " .. tostring(ts.backend or "?") .. " · host: " .. tostring(self_node.hostname or "?"),
		"ip4: " .. tostring(self_node.ip4 or "?") .. " · exit_node: " .. tostring(self_node.exit_node == true),
		"connection: " .. (if self_node.direct == true then "direct" else "relay:" .. tostring(self_node.relay or "?")),
		"peers: " .. tostring(tonumber(counts.total) or 0) .. " (online " .. tostring(tonumber(counts.online) or 0)
			.. ", relayed " .. tostring(tonumber(counts.relayed) or 0) .. ")",
		"== Netcheck =",
		"udp: " .. tostring(nc.udp or "?") .. " · derp: " .. tostring(nc.nearest or "?")
			.. " · mapping: " .. tostring(nc.mapping or "?") .. " · captive: " .. tostring(nc.captive or "?"),
		"== Sunshine =",
		"state: " .. tostring(sunState.state or "?") .. " · substate: " .. tostring(sunState.substate or "?")
			.. " · nrestarts: " .. tostring(tonumber(sunState.nrestarts) or 0),
		"ports: " .. tostring(tonumber(tbl(sunState.ports).count) or 0) .. " · http: " .. tostring(sunState.http or "?"),
		"encoder: " .. tostring(conf.encoder or "?") .. " (detectado: " .. tostring(tbl(sunState.encoder).kind or "?") .. ")",
		"established: " .. tostring(tonumber(sunState.established) or 0)
			.. " · session: " .. (if tonumber(tbl(sunState.session).at) ~= nil then tostring(sunState.session.stamp or "?") else "ninguna"),
	}
	for _, peer in ipairs(tbl(ts.peers)) do
		table.insert(out, string.format("  peer %s: online=%s relay=%s addr=%s",
			tostring(peer.name or peer.hostname or "?"), tostring(peer.online == true),
			tostring(peer.relay or "?"), tostring(peer.addr or "")))
	end
	return table.concat(out, "\n")
end

-- Una sola fuente para los números de pares: el subtítulo del header, la
-- métrica de la vista y los chips del flotante leen de acá. Antes cada uno
-- contaba por su cuenta y el panel mostraba "2/2" arriba y "0/2" abajo.
local function peerCounts()
	local counts = tbl(tsTable().counts)
	return {
		online = tonumber(counts.online) or 0,
		total = tonumber(counts.total) or 0,
		relayed = tonumber(counts.relayed) or 0,
	}
end

-- El estado del header: un texto corto con color. Con el backend de Tailscale
-- parado el panel decía "leyendo estado…" para siempre; ahora dice "detenido".
local function subtitle()
	local ts, sunState = tsTable(), sunTable()
	local text, color = T("panel.loading"), theme.muted()
	if sunState.failed == true then
		text, color = T("panel.sun_failed_sub"), theme.danger()
	elseif ts.err ~= nil then
		text, color = tostring(ts.err), theme.danger()
	elseif ts.ok == true then
		local peers = peerCounts()
		text = T("panel.subtitle", {
			online = tostring(peers.online),
			total = tostring(peers.total),
		})
	elseif ts.backend ~= nil and tostring(ts.backend) ~= "unknown" then
		-- El backend está en un estado conocido que no es Running: eso es
		-- "detenido", no una lectura en curso.
		text, color = T("panel.ts.stopped"), theme.warn()
	end
	return text, color
end

-- El header: una línea con título, estado y acciones. El estado tiene un
-- ancho acotado por `panel_size` (nunca 48 caracteres de elipsis).
local function header()
	local text, color = subtitle()
	local actions = {
		kit.iconButton("refresh", T("panel.refresh"), function() send({ action = "refresh" }) end),
		-- "document" no existe en el set de glyphs del host (el log avisa
		-- "missing glyph: document") y el botón salía vacío.
		kit.iconButton("info", T("panel.copy_diagnostic"), function() copied(diagnostic()) end),
		kit.iconButton("settings", T("panel.settings"), function() noctalia.openSettings() end),
	}
	-- El cierre se inserta condicionalmente: en una lista literal un nil
	-- corta el recorrido y se pierden los botones siguientes.
	local close = kit.closeAction(T("panel.close"))
	if close ~= nil then
		table.insert(actions, close)
	end
	return kit.header(T("panel.title"), text, actions, color, {
		height = G.HEADER_H,
		titleWidth = tokens.layout.headerTitleW,
		statusWidth = G.headerStatusWidth(S.mode),
	})
end

local function switchTab(value)
	if S.tab == value then
		return
	end
	S.tab = value
	S.confirm = nil
	S.focus = 0
	S.anim.t = if prefs.animations() then 0 else 1
	render()
end

-- El color del estado de Sunshine: activo ok, failed peligro, resto aviso.
local function sunColor()
	local sunState = sunTable()
	if sunState.failed == true then
		return theme.danger()
	end
	if sunState.state == "active" then
		return theme.ok()
	end
	return theme.warn()
end

-- El chip de un módulo: backend para Tailscale, unit para Sunshine.
local function tsChip()
	local ts = tsTable()
	return kit.chip(T("panel.ts.self_title") .. ": " .. tostring(ts.backend or "—"), theme.muted())
end

local function sunChip()
	local sunState = sunTable()
	return kit.chip(T("panel.tab.sunshine") .. ": " .. tostring(sunState.state or "—"), sunColor())
end

-- La fila de tabs del compacto: las pestañas mandan (la activa va marcada) y
-- el chip de la derecha es del módulo que NO se está viendo, para saber cómo
-- está el otro sin cambiar de pestaña.
local function tabsRow()
	local items = {}
	for _, tab in ipairs(TABS) do
		table.insert(items, { value = tab.value, label = T(tab.key) })
	end
	local other = if S.tab == "tailscale" then sunChip() else tsChip()
	return ui.row({ gap = tokens.space.md, align = "center", height = G.TABS_H }, {
		kit.tabs(items, S.tab, switchTab),
		ui.spacer({ flexGrow = 1 }),
		other,
	})
end

-- El strip de chips del flotante: los tres estados en una línea. Acá no hay
-- tabs que compitan, así que los tres pueden verse.
local function chipsRow()
	local peers = peerCounts()
	return ui.row({ gap = tokens.space.sm, align = "center", height = G.CHIPS_H }, {
		tsChip(),
		kit.chip(noctalia.trp("count.peers", peers.online), theme.muted()),
		sunChip(),
	})
end

-- El pie: una línea con la última lectura y, si hay algo, lo que está
-- pasando ahora. La nota de "sólo lectura" vive en el flotante, donde la
-- fila tiene ancho de sobra.
local function footer()
	local data = snap()
	local extras = {}
	if S.flash ~= nil then
		table.insert(extras, ui.label({ text = S.flash, fontSize = tokens.font.micro, color = theme.ok() }))
	end
	if state.get(keys.status).busy == true then
		table.insert(extras, ui.label({ text = T("panel.working"), fontSize = tokens.font.micro, color = theme.warn() }))
	end
	if S.mode == "float" then
		table.insert(extras, ui.label({ text = T("panel.readonly"), fontSize = tokens.font.micro, color = theme.dim() }))
	end
	local updated = if tonumber(data.at) ~= nil and tonumber(data.at) > 0 then ageOf(data.at) else T("time.never")
	return kit.footer(T("panel.updated", { age = updated }), extras, { height = G.FOOTER_H })
end

-- Una sola tabla por render: las vistas no hacen `require` de hermanos.
local function context()
	return {
		T = T, trp = noctalia.trp, theme = theme, tokens = tokens, kit = kit, layout = layout,
		prefs = prefs, G = G, fmt = fmt, tail = tail, state = state, keys = keys, S = S, send = send,
		anim = anim, copy = copied, url = webUrl, diagnostic = diagnostic,
		render = function() render() end,
		-- El ancho y el alto de la columna donde se dibuja la vista.
		width = G.viewWidth(S.mode),
		height = G.viewHeight(S.mode),
		-- Los pares, de una sola fuente: el header, la métrica y los chips.
		peers = peerCounts(),
		-- El último netcheck que terminó: el que se muestra si el comando
		-- quedó en `running` para siempre.
		netcheck = S.netcheck,
		-- Los puertos que el producto espera: el estado sólo dice cuáles
		-- están escuchando, no cuáles faltan.
		expectedPorts = sun.PORTS,
	}
end
local lastTrace = ""

-- El cuerpo del compacto: una sola vista, la de la pestaña activa.
local function compactBody(C)
	if S.tab == "sunshine" then
		return sunshine.build(C).body()
	end
	return tailscale.build(C).body()
end

-- El cuerpo del flotante: dos columnas, cada una con su título y su vista.
local function floatBody(C)
	local height = G.bodyHeight("float")
	local title = kit.columnTitle(T("panel.tab.tailscale"), G.COLUMN_HEAD_H)
	local titleSun = kit.columnTitle(T("panel.tab.sunshine"), G.COLUMN_HEAD_H)
	local width = G.viewWidth("float")
	return ui.row({ gap = G.COLUMN_GAP, align = "start", height = height }, {
		ui.column({ width = width, gap = tokens.layout.gap, align = "stretch", height = height }, {
			title,
			tailscale.build(C).body(),
		}),
		ui.column({ width = width, gap = tokens.layout.gap, align = "stretch", height = height }, {
			titleSun,
			sunshine.build(C).body(),
		}),
	})
end

render = function()
	if not S.open then
		return
	end
	local data, ts, sunState = snap(), tsTable(), sunTable()
	local nc = state.get(keys.netcheck)
	local counts = tbl(ts.counts)
	local trace = tostring(S.mode)
		.. "/phase=" .. tostring(data.phase)
		.. "/backend=" .. tostring(ts.backend) .. "/ip=" .. tostring(tbl(ts.self).ip4)
		.. "/peers=" .. tostring(tonumber(counts.total) or 0) .. "/online=" .. tostring(tonumber(counts.online) or 0)
		.. "/relayed=" .. tostring(tonumber(counts.relayed) or 0) .. "/sun=" .. tostring(sunState.state)
		.. "/ports=" .. tostring(tonumber(tbl(sunState.ports).count) or 0) .. "/http=" .. tostring(sunState.http)
		.. "/enc=" .. tostring(tbl(sunState.encoder).kind) .. "/nc=" .. tostring(nc.udp)
		.. "/focus=" .. tostring(S.focus) .. "/density=" .. prefs.density()
		-- el texto traducido va en la traza: delata una clave de i18n que no
		-- resuelve (se vería el key crudo) sin mirar la pantalla
		.. "/label=" .. noctalia.trp("count.peers", tonumber(counts.online) or 0)
	if trace ~= lastTrace then
		lastTrace = trace
		noctalia.log("[b3l0w-net] " .. trace)
	end
	local C = context()
	local body = if S.mode == "float" then floatBody(C) else compactBody(C)
	local chrome = if S.mode == "float" then chipsRow() else tabsRow()
	panel.render(layout.page({
		-- La raíz pide el ancho útil del surface: sin él mide por contenido y
		-- la fila de chips recorta el panel contra el borde de la pantalla.
		width = G.inner(S.mode),
		height = G.height(S.mode),
		flexGrow = 1,
	}, { header(), chrome, body, footer() }))
end

local function tabFrom(value)
	if type(value) ~= "string" then
		return nil
	end
	for _, tab in ipairs(TABS) do
		if tab.value == value then
			return value
		end
	end
	return nil
end

-- La pestaña que pide una orden de pantalla (`b3l0w_net_screen`).
local function pendingTab()
	local screen = state.get(keys.screen)
	return tabFrom(screen.tab) or tabFrom(screen.screen) or tabFrom(screen.name)
end

function M.open(context_, mode)
	S.open = true
	S.mode = if mode == "float" then "float" else "compact"
	S.width = G.width(S.mode)
	S.entry = if S.mode == "float" then keys.float else keys.panel
	S.confirm, S.flash, S.focus = nil, nil, 0
	-- Una orden de una sola vez (IPC) se siembra además del watcher: el entry
	-- se instancia al abrir, así que un cambio previo no existe para nadie.
	-- La memoria del netcheck es de esta sesión del panel: al abrir se
	-- reinicia y se vuelve a sembrar con lo que el host tiene.
	S.netcheck = nil
	state.seed({ keys.state, keys.status, keys.netcheck, keys.ping, keys.screen })
	-- El netcheck que ya estaba: si es un reporte, es el último que terminó.
	local seeded = state.get(keys.netcheck)
	if type(seeded) == "table" and seeded.running ~= true and seeded.udp ~= nil then
		S.netcheck = seeded
	end
	-- En el flotante las dos columnas están siempre visibles: la pestaña no
	-- decide qué se ve.
	S.tab = if S.mode == "float" then "tailscale" else (pendingTab() or tabFrom(context_) or "tailscale")
	S.anim.t = if prefs.animations() then 0 else 1
	lastTrace = ""
	panel.setNeedsFrameTick(true)
	render()
end

function M.close()
	S.open = false
	S.tab = "tailscale"
	S.confirm, S.flash, S.focus, S.exitPicker = nil, nil, 0, false
end

function M.key(chord, pressed)
	if pressed ~= true or type(chord) ~= "string" then
		return
	end
	local key = string.lower(chord)
	if (key == "left" or key == "right") and S.mode == "compact" then
		local index = 1
		for position, tab in ipairs(TABS) do
			if tab.value == S.tab then
				index = position
			end
		end
		switchTab(TABS[((index - 1 + (if key == "right" then 1 else -1)) % #TABS) + 1].value)
	elseif key == "prior" or key == "next" then
		-- Sin paginación: Prior/Next mueven la fila enfocada y el scroll la
		-- revela (`revealKey` en la vista).
		local peers = tbl(tsTable().peers)
		if #peers == 0 then
			return
		end
		S.focus = math.max(1, math.min(#peers, (tonumber(S.focus) or 0) + (if key == "next" then 1 else -1)))
		S.anim.t = if prefs.animations() then 0 else 1
		render()
	end
end

function M.frameTick(delta)
	if S.flash ~= nil and os.time() - S.flashAt >= 3 then
		S.flash = nil
		render()
	end
	if S.anim.t >= 1 or not prefs.animations() then
		return
	end
	local advance = tonumber(delta) or 16
	-- El host entrega ms; algunas versiones dan segundos (0.016).
	if advance > 0 and advance < 1 then
		advance = advance * 1000
	end
	S.anim.t = math.min(1, S.anim.t + advance / (S.anim.ms or 220))
	render()
end

function M.configChanged() render() end

-- Sólo para tests y diagnóstico: qué pantalla está montada.
function M.geometry()
	return {
		open = S.open,
		mode = S.mode,
		width = S.width,
		entry = S.entry,
		tab = S.tab,
		focus = S.focus,
		viewWidth = G.viewWidth(S.mode),
		viewHeight = G.viewHeight(S.mode),
		columnWidth = G.columnWidth(S.mode),
		peers = peerCounts(),
	}
end

state.watch(keys.state, render)
state.watch(keys.status, render)
-- El netcheck recuerda el último reporte que terminó: el estado en
-- `running` no lo trae, y sin memoria un comando trabado dejaba el panel
-- midiendo para siempre.
state.watch(keys.netcheck, function(value)
	if type(value) == "table" and value.running ~= true and value.udp ~= nil then
		S.netcheck = value
	end
	render()
end)
state.watch(keys.ping, render)

state.watch(keys.screen, function(value)
	local tab = if type(value) == "table" then tabFrom(value.tab) or tabFrom(value.screen) or tabFrom(value.name) else nil
	if tab ~= nil and tab ~= S.tab and S.mode == "compact" then
		S.tab = tab
		S.confirm, S.focus = nil, 0
		S.anim.t = if prefs.animations() then 0 else 1
	end
	render()
end)

return M
