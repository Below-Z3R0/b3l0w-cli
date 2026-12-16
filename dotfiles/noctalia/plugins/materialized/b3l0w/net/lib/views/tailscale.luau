--!nonstrict
-- Vista Tailscale: identidad del nodo, métricas, preferencias, netcheck,
-- banner de relay y la lista de pares con ping.
--
-- Sin `require`: todo llega por el contexto `C` que arma `lib/screen.luau`
-- (T, trp, theme, tokens, kit, layout, prefs, G, fmt, tail, state, keys, S,
-- send, anim, copy, diagnostic, url, render, width, height). La composición es
-- la del panel viejo: una columna.
--
-- `C.width` es el ancho de la columna donde se dibuja (524 en el compacto,
-- 566 en la columna del flotante) y `C.height` es el alto que le quedó.
--
-- El alto de cada bloque sale de `C.G` y el de la lista de pares es lo que
-- sobra: el pie nunca se corta porque el viewport es el leftover real.

local M = {}

local function tbl(value)
	return if type(value) == "table" then value else {}
end

local function ts(C)
	return tbl(C.state.get(C.keys.state).ts)
end

local function prefsData(C)
	return tbl(C.state.get(C.keys.state).prefs)
end

local function age(C, stamp)
	return C.fmt.age_text(stamp, C.T, C.trp)
end

local function netcheck(C)
	return C.state.get(C.keys.netcheck)
end

-- running | error | report | none: el mismo valor que presupuesta el alto.
--
-- El `running` que no termina es un comando trabado: el servicio publica
-- `{running = true}` y nunca el reporte, así que el panel queda en
-- "midiendo…" para siempre. Un `running` vencido (más viejo que el plazo
-- del comando) se lee como el último reporte que sí terminó.
local function netcheckKind(C)
	local nc = netcheck(C)
	if nc.running == true then
		local started = tonumber(nc.at) or 0
		local fresh = started > 0 and (os.time() - started) <= C.tokens.time.netcheckFresh
		if fresh then
			return "running", nc
		end
		-- Vencido: el último reporte que terminó, si lo hay.
		local last = C.netcheck
		if type(last) == "table" and last.udp ~= nil then
			return "report", last
		end
		return "none", nc
	end
	if nc.err ~= nil then
		return "error", nc
	end
	if nc.udp ~= nil then
		return "report", nc
	end
	return "none", nc
end

-- Los pares, de UNA fuente: el header, la métrica y la lista de pares usan
-- los mismos números. Antes cada vista contaba por su cuenta y el panel
-- decía "0/2" en un lado y "2" en el otro.
local function peerCounts(C)
	return C.peers or { online = 0, total = 0, relayed = 0 }
end

local function relayed(C)
	return peerCounts(C).relayed
end

-- Stagger de entrada: sólo mientras `S.anim.t` no llegó a 1.
local function alpha(C, index)
	local t = C.S.anim.t
	if t >= 1 then
		return 1
	end
	return 0.85 + 0.15 * C.anim.stagger(index, C.anim.ease_out(t), 0.04)
end

local function chip(C, text, color)
	return C.kit.chip(C.layout.ellipsis(text, 50), color)
end

-- ── estados ───────────────────────────────────────────────────────────

-- ¿Hay algo que leer? Sin snapshot todavía la pantalla muestra un
-- esqueleto: un empty "no hay pares" sería mentira.
local function hasData(C)
	return ts(C).backend ~= nil
end

-- El esqueleto de carga: un placeholder por bloque, del alto del bloque.
local function skeleton(C)
	return ui.column({ gap = C.G.GAP, align = "stretch", height = C.height }, {
		C.kit.skeleton(2, C.width),
		C.kit.skeleton(3, C.width),
	})
end

-- ── métricas ──────────────────────────────────────────────────────────

-- Pares online y pares por relay: los dos números que se miran primero.
-- El ancho lo calcula `panel_size`: nada de `flexGrow`, que no reparte.
local function metricsRow(C)
	local p = peerCounts(C)
	local online, total = p.online, p.total
	local width = C.G.metricWidth(C.width, 2)
	return ui.row({ gap = C.tokens.space.sm, align = "start", height = C.G.METRIC_H }, {
		C.kit.metric(C.T("panel.ts.metric_peers"), online .. "/" .. total, { width = width }),
		C.kit.metric(C.T("panel.ts.metric_relay"), tostring(relayed(C)), {
			width = width,
			color = if relayed(C) > 0 then C.theme.warn() else C.theme.text(),
		}),
	})
end

-- ── self ───────────────────────────────────────────────────────────────

-- La salud del nodo local: se agrega a la línea de datos, no como una fila
-- más (el card tiene un alto fijo y una fila más lo desborda).
local function healthText(C)
	local health = tbl(tbl(ts(C).self).health)
	if #health == 0 then
		return ""
	end
	local parts = {}
	for _, entry in ipairs(health) do
		table.insert(parts, tostring(entry))
	end
	return C.T("panel.ts.health") .. ": " .. table.concat(parts, ", ")
end

-- El nodo local en DOS filas: identidad arriba, datos en una línea abajo.
-- A 1180 la fila única dejaba 700 px muertos; a 566 la línea de datos
-- entra entera y no queda aire.
local function selfCard(C)
	local data = ts(C)
	local self_node = tbl(data.self)
	local online = data.ok == true and self_node.online == true
	local ip4 = tostring(self_node.ip4 or "")
	local dns = tostring(self_node.dns or "")
	local relay = tostring(self_node.relay or "")
	local connText = C.T("panel.ts.conn_unknown")
	if self_node.direct == true then
		connText = C.T("panel.ts.conn_direct")
	elseif relay ~= "" then
		connText = C.T("panel.ts.conn_relay", { relay = relay })
	end

	-- Los datos van en DOS líneas: en una sola, el camino de conexión (lo
	-- último) quedaba fuera del elipsis y no se veía.
	local line1 = {
		C.T("panel.ts.magic") .. ": " .. (if dns ~= "" then dns else "—"),
		C.T("panel.ts.ip") .. ": " .. (if ip4 ~= "" then ip4 else "—"),
	}
	local line2 = {
		C.T("panel.ts.ipv6") .. ": " .. tostring(self_node.ipv6 or "—"),
		connText,
	}
	local health = healthText(C)

	return C.kit.card({
		ui.row({ gap = C.tokens.space.sm, align = "center" }, {
			ui.glyph({
				name = if online then "wifi" else "wifi-off",
				size = C.tokens.icon.sm,
				color = if online then C.theme.ok() else C.theme.danger(),
			}),
			ui.label({
				text = tostring(self_node.hostname or "—"),
				fontSize = C.tokens.font.label,
				fontWeight = "semibold",
				maxLines = 1,
			}),
			chip(C, tostring(data.backend or "—"), if data.running == true then C.theme.ok() else C.theme.warn()),
			chip(C, if online then C.T("panel.ts.online") else C.T("panel.ts.offline"), if online then C.theme.ok() else C.theme.danger()),
			ui.spacer({ flexGrow = 1 }),
			ui.button({
				glyph = "copy",
				controlSize = "sm",
				variant = "ghost",
				tooltip = C.T("panel.ts.copy_ip"),
				enabled = ip4 ~= "",
				onClick = function()
					C.copy(ip4)
				end,
			}),
			ui.button({
				glyph = "copy",
				controlSize = "sm",
				variant = "ghost",
				tooltip = C.T("panel.ts.copy_dns"),
				enabled = dns ~= "",
				onClick = function()
					C.copy(dns)
				end,
			}),
		}),
		ui.label({
			text = C.layout.ellipsis(table.concat(line1, "  ·  "), C.G.SELF_LINE),
			fontSize = C.tokens.font.micro,
			color = C.theme.muted(),
			maxLines = 1,
		}),
		ui.label({
			text = C.layout.ellipsis(table.concat(line2, "  ·  "), C.G.SELF_LINE),
			fontSize = C.tokens.font.micro,
			color = C.theme.muted(),
			maxLines = 1,
		}),
	}, {
		key = "self-card",
		width = C.width,
		height = C.G.selfHeight(health ~= ""),
		gap = C.tokens.space.xs,
		fill = C.theme.surface(),
		opacity = alpha(C, 1),
	})
end

-- ── preferencias ───────────────────────────────────────────────────────

-- Selector de exit node: los peers online de la tailnet. `tailscale set
-- --exit-node` necesita el ID del nodo, no su nombre.
local function exitNodePicker(C)
	if C.S.exitPicker ~= true then
		return nil, 0
	end
	local peers = tbl(ts(C).peers)
	local items = {}
	local shown = 0
	for _, peer in ipairs(peers) do
		if shown >= 3 then
			break
		end
		if peer.online == true and peer.id ~= nil and peer.id ~= "" then
			shown += 1
			table.insert(items, ui.button({
				label = peer.name,
				controlSize = "sm",
				variant = "outline",
				onClick = function()
					C.S.exitPicker = false
					C.send({ action = "toggle_exit_node", node = peer.id })
					C.render()
				end,
			}))
		end
	end
	if #items == 0 then
		table.insert(items, ui.label({ text = C.T("panel.ts.exit_none"), fontSize = C.tokens.font.micro, color = C.theme.dim() }))
	end
	return ui.column({ gap = C.tokens.space.xs, align = "stretch" }, items), #items
end

-- Las preferencias que se cambian desde la interfaz de tailscale y quedaban
-- invisibles: MagicDNS, rutas, shields-up, exit node y rutas anunciadas.
--
-- Son FILAS DE AJUSTE, no una card con la etiqueta pegada a la izquierda y
-- el toggle pegado a la derecha: a 566 la etiqueta tiene un ancho acotado y
-- el valor va al lado.
local function prefsSection(C)
	local data = prefsData(C)
	if next(data) == nil then
		return nil, 0, 0
	end

	local busy = C.state.get(C.keys.status).busy == true
	local dnsOn = data["accept-dns"] == true
	local routesOn = data["accept-routes"] == true
	local shields = data["shields-up"] == true
	local exitNode = tostring(data["exit-node"] or "")
	local advertised = C.tail.advertised_routes(data)

	local function toggle(key, value)
		return ui.button({
			glyph = if value then "check" else "minus",
			controlSize = "sm",
			variant = if value then "primary" else "outline",
			enabled = not busy,
			onClick = function()
				C.send({ action = "set_pref", key = key, value = (if value then "false" else "true") })
			end,
		})
	end

	-- La etiqueta tiene un ancho fijo (un flex con `width` reserva; un label
	-- no) y el valor va al lado: el control queda pegado al valor, sin el
	-- aire de 900 px que dejaba el patrón de etiqueta a la izquierda y
	-- control a la derecha.
	local function prefRow(label, value, control)
		return ui.row({ gap = C.tokens.space.sm, align = "center", height = C.G.PREFS_ROW_H }, {
			ui.row({ width = C.tokens.layout.prefsLabelW, align = "center" }, {
				ui.label({
					text = label,
					fontSize = C.tokens.font.small,
					color = C.theme.muted(),
					maxLines = 1,
				}),
			}),
			ui.row({ width = C.tokens.layout.prefsValueW, align = "center" }, {
				ui.label({ text = value, fontSize = C.tokens.font.micro, color = C.theme.dim(), maxLines = 1 }),
			}),
			control,
		})
	end

	local children = {
		ui.row({ gap = C.tokens.space.xs, align = "center", height = C.G.PREFS_HEAD_H }, {
			ui.glyph({ name = "settings", size = C.tokens.icon.sm, color = C.theme.dim() }),
			ui.label({ text = C.T("panel.ts.prefs"), fontSize = C.tokens.font.small, fontWeight = "semibold" }),
		}),
		prefRow(C.T("panel.ts.pref_dns"), (if dnsOn then C.T("panel.ts.pref_on") else C.T("panel.ts.pref_off")),
			toggle("accept-dns", dnsOn)),
		prefRow(C.T("panel.ts.pref_routes"), (if routesOn then C.T("panel.ts.pref_on") else C.T("panel.ts.pref_off")),
			toggle("accept-routes", routesOn)),
		prefRow(C.T("panel.ts.pref_shields"), (if shields then C.T("panel.ts.pref_on") else C.T("panel.ts.pref_off")),
			toggle("shields-up", shields)),
		prefRow(C.T("panel.ts.pref_exit"), (if exitNode ~= "" then exitNode else C.T("panel.ts.pref_none")),
			ui.button({
				glyph = if exitNode ~= "" then "x" else "world",
				controlSize = "sm",
				variant = "outline",
				enabled = not busy,
				tooltip = C.T("panel.ts.pref_exit_tip"),
				onClick = function()
					if exitNode ~= "" then
						C.send({ action = "toggle_exit_node" })
					else
						-- Sin exit node: se ofrecen los peers online; `tailscale
						-- set --exit-node` necesita el ID, no el nombre.
						C.send({ action = "list_exit_nodes" })
						C.S.exitPicker = not C.S.exitPicker
						C.render()
					end
				end,
			})),
	}

	local rows = 4
	if advertised ~= "" then
		rows += 1
		table.insert(children, prefRow(C.T("panel.ts.pref_advertise"), advertised, ui.label({ text = "", fontSize = C.tokens.font.micro })))
	end

	local picker, pickerRows = exitNodePicker(C)
	if picker ~= nil then
		table.insert(children, picker)
	end

	return C.kit.card(children, {
		key = "ts-prefs",
		width = C.width,
		gap = C.tokens.space.xs,
		fill = C.theme.surface(),
	}), rows, pickerRows
end

-- ── netcheck ───────────────────────────────────────────────────────────

-- El netcheck como resumen de dos líneas en el compacto y con la lista de
-- DERP en el flotante: en 720 el reporte entero empujaba la lista de pares
-- y el pie se salía del panel.
local function netcheckCard(C)
	local kind, nc = netcheckKind(C)
	if kind == "running" then
		return C.kit.card({
			ui.row({ gap = C.tokens.space.sm, align = "center" }, {
				ui.glyph({ name = "activity", size = C.tokens.icon.sm, color = C.theme.warn() }),
				ui.label({
					text = C.T("panel.ts.netcheck_running"),
					fontSize = C.tokens.font.small,
					color = C.theme.warn(),
					maxLines = 1,
				}),
				ui.spacer({ flexGrow = 1 }),
			}),
		}, { key = "nc-card", width = C.width, height = C.G.NC_RUN_H, paddingH = C.tokens.layout.cardPaddingH })
	end
	if kind == "error" then
		return C.kit.card({
			ui.row({ gap = C.tokens.space.sm, align = "center" }, {
				ui.glyph({ name = "alert-triangle", size = C.tokens.icon.sm, color = C.theme.danger() }),
				ui.label({
					text = C.layout.ellipsis(tostring(nc.err), C.G.SELF_LINE),
					fontSize = C.tokens.font.micro,
					color = C.theme.danger(),
					maxLines = 1,
				}),
				ui.spacer({ flexGrow = 1 }),
			}),
		}, { key = "nc-card", width = C.width, height = C.G.NC_ERR_H, paddingH = C.tokens.layout.cardPaddingH, fill = C.theme.chip() })
	end
	if kind == "none" then
		-- Todavía no se midió: el botón para correrlo, con la pista.
		return C.kit.card({
			ui.row({ gap = C.tokens.space.sm, align = "center" }, {
				ui.button({
					text = C.T("panel.ts.netcheck"),
					glyph = "radar",
					controlSize = "sm",
					variant = "outline",
					tooltip = C.T("panel.ts.netcheck_tip"),
					enabled = C.state.get(C.keys.status).busy ~= true,
					onClick = function()
						C.send({ action = "netcheck" })
					end,
				}),
				ui.label({
					text = C.T("panel.ts.netcheck_idle"),
					fontSize = C.tokens.font.micro,
					color = C.theme.dim(),
					maxLines = 1,
				}),
			}),
		}, { key = "nc-card", width = C.width, height = C.G.NC_NONE_H, paddingH = C.tokens.layout.cardPaddingH })
	end

	local udpOk = tostring(nc.udp) == "true"
	local mappingFlat = tostring(nc.mapping) == "false"
	local derps = {}
	for index = 1, math.min(#(nc.derps or {}), 3) do
		local entry = nc.derps[index]
		table.insert(derps, tostring(entry.code) .. " " .. tostring(math.floor(tonumber(entry.ms) or 0)) .. "ms")
	end

	local children = {
		ui.row({ gap = C.tokens.space.sm, align = "center" }, {
			ui.label({ text = C.T("panel.ts.netcheck_title"), fontSize = C.tokens.font.small, fontWeight = "semibold" }),
			ui.label({ text = age(C, nc.at), fontSize = C.tokens.font.micro, color = C.theme.dim() }),
			ui.spacer({ flexGrow = 1 }),
			chip(C, tostring(nc.nearest or "—"), C.theme.muted()),
			-- Volver a medir: la acción vive en la card del netcheck, no en
			-- una fila de acciones aparte que empujaba el cuerpo.
			ui.button({
				glyph = "radar",
				controlSize = "sm",
				variant = "ghost",
				tooltip = C.T("panel.ts.netcheck_tip"),
				enabled = C.state.get(C.keys.status).busy ~= true,
				onClick = function()
					C.send({ action = "netcheck" })
				end,
			}),
		}),
		ui.row({ gap = C.tokens.space.xs, align = "center" }, {
			chip(C, "UDP " .. tostring(nc.udp or "—"), if udpOk then C.theme.ok() else C.theme.danger()),
			chip(C, "IPv4 " .. tostring(nc.ipv4 or "—"), if tostring(nc.ipv4):sub(1, 3) == "yes" then C.theme.ok() else C.theme.warn()),
			chip(C, "IPv6 " .. tostring(nc.ipv6 or "—"), if tostring(nc.ipv6):sub(1, 3) == "yes" then C.theme.ok() else C.theme.muted()),
			chip(C, "Map " .. tostring(nc.mapping or "—"), if mappingFlat then C.theme.ok() else C.theme.warn()),
			chip(C, "Port " .. tostring(nc.portmap or "—"), if tostring(nc.portmap) ~= "" then C.theme.ok() else C.theme.warn()),
		}),
	}
	if C.S.mode == "float" then
		table.insert(children, ui.label({
			text = "DERP: " .. (if #derps > 0 then table.concat(derps, "  ·  ") else "—"),
			fontSize = C.tokens.font.micro,
			color = C.theme.dim(),
			maxLines = 1,
		}))
	end

	return C.kit.card(children, {
		key = "nc-card",
		width = C.width,
		height = C.G.netcheckHeight(kind, C.S.mode),
		gap = C.tokens.space.xs,
		fill = C.theme.surface(),
	})
end

local function relayBanner(C)
	local total = relayed(C)
	if total == 0 then
		return nil
	end
	return C.kit.card({
		ui.row({ gap = C.tokens.space.sm, align = "center" }, {
			ui.glyph({ name = "world", size = C.tokens.icon.md, color = C.theme.warn() }),
			ui.column({ gap = 1, flexGrow = 1, minWidth = 0, align = "start" }, {
				ui.label({
					text = C.T("panel.ts.relay_banner_title", { count = tostring(total) }),
					fontSize = C.tokens.font.small,
					fontWeight = "semibold",
					color = C.theme.warn(),
					maxLines = 1,
				}),
				ui.label({
					text = C.T("panel.ts.relay_banner_body"),
					fontSize = C.tokens.font.micro,
					color = C.theme.warn(),
					maxLines = 2,
				}),
			}),
		}),
	}, {
		key = "relay-banner",
		width = C.width,
		height = C.G.BANNER_H,
		gap = C.tokens.space.sm,
		paddingV = C.tokens.space.sm,
		fill = C.theme.chip(),
	})
end

-- ── pares ──────────────────────────────────────────────────────────────

local function peerRow(C, peer, index)
	local online = peer.online == true
	local isRelayed = peer.relayed == true
	local lastPing = C.state.get(C.keys.ping)
	local pingMine = type(lastPing) == "table" and tostring(lastPing.ip) == tostring(peer.ip4)

	local sub = tostring(peer.os or "")
	if sub == "" then
		sub = "—"
	end
	sub = sub .. "  ·  " .. tostring(peer.ip4)
	if peer.last_seen ~= nil then
		sub = sub .. "  ·  " .. C.T("panel.ts.last_seen", { age = age(C, peer.last_seen) })
	end

	local pingColor = C.theme.muted()
	if pingMine and lastPing.state == "ok" then
		pingColor = if lastPing.relay ~= "" and lastPing.relay ~= nil then C.theme.warn() else C.theme.ok()
		sub = C.T("panel.ts.ping_ok", {
			ms = tostring(tonumber(lastPing.latency) or 0),
			via = tostring(lastPing.via or "—"),
		})
	elseif pingMine and lastPing.state == "running" then
		pingColor = C.theme.warn()
		sub = C.T("panel.ts.pinging")
	elseif pingMine and lastPing.state == "fail" then
		pingColor = C.theme.danger()
		sub = C.T("panel.ts.ping_fail", { detail = tostring(lastPing.detail or "—") })
	end

	-- Sin CurAddr no hay camino directo; si además hay Relay, el peer sale por
	-- DERP y se nombra siempre, aunque esté offline.
	local cur = tostring(peer.cur or "")
	local relayName = tostring(peer.relay or "")
	local detail = cur
	if detail == "" then
		if relayName ~= "" then
			detail = "DERP " .. relayName .. " · " .. C.T("panel.ts.cur_none")
		else
			detail = C.T("panel.ts.cur_none")
		end
	end
	local transport = C.T("panel.ts.no_path")
	if isRelayed then
		transport = C.T("panel.ts.relay_chip", { relay = relayName })
	elseif cur ~= "" then
		transport = C.T("panel.ts.direct_chip")
	end
	local transportColor = if isRelayed then C.theme.warn() elseif cur ~= "" then C.theme.ok() else C.theme.dim()

	return C.kit.card({
		ui.row({ gap = C.tokens.space.sm, align = "center" }, {
			ui.box({ width = 6, height = 14, radius = 3, fill = if online then C.theme.ok() else C.theme.dim() }),
			ui.label({
				text = tostring(peer.name or "—"),
				fontSize = C.tokens.font.label,
				fontWeight = "semibold",
				maxLines = 1,
			}),
			chip(C, transport, transportColor),
			chip(C, if online then C.T("panel.ts.online") else C.T("panel.ts.offline"), if online then C.theme.ok() else C.theme.dim()),
			ui.spacer({ flexGrow = 1 }),
			ui.button({
				text = C.T("panel.ts.ping"),
				glyph = "activity",
				controlSize = "sm",
				variant = "ghost",
				tooltip = C.T("panel.ts.ping_tip"),
				enabled = tostring(peer.ip4 or "") ~= "" and C.state.get(C.keys.status).busy ~= true,
				onClick = function()
					C.send({ action = "ping", ip = tostring(peer.ip4 or "") })
				end,
			}),
			ui.button({
				glyph = "copy",
				controlSize = "sm",
				variant = "ghost",
				tooltip = C.T("panel.ts.copy_ip"),
				enabled = tostring(peer.ip4 or "") ~= "",
				onClick = function()
					C.copy(peer.ip4)
				end,
			}),
		}),
		ui.label({ text = sub, fontSize = C.tokens.font.micro, color = pingColor, maxLines = 1 }),
		ui.label({
			text = C.T("panel.ts.transport") .. ": " .. detail,
			fontSize = C.tokens.font.micro,
			color = C.theme.dim(),
			maxLines = 1,
		}),
	}, {
		key = "peer-" .. tostring(peer.key),
		width = C.width,
		height = C.G.peerHeight(C.prefs.density()),
		gap = C.G.peerCardGap(C.prefs.density()),
		-- El peer relayed se distingue por el fondo: es la causa de la latencia.
		fill = if isRelayed then C.theme.raised() else C.theme.surface(),
		opacity = alpha(C, index),
	})
end

-- El alto que queda para la lista de pares: el alto de la vista menos los
-- bloques fijos que van arriba y los gaps entre ellos. Nunca un mínimo
-- impuesto: un mínimo mayor que el espacio real empuja el pie fuera.
local function peersViewport(C, fixed)
	local used = 0
	for _, alto in ipairs(fixed) do
		used = used + alto
	end
	return math.max(0, C.height - used - C.G.GAP * #fixed)
end

-- La lista de pares: cabecera + viewport propio. El scroll va dentro de un
-- flex de alto fijo para que una lista larga no empuje el pie fuera.
local function peersSection(C, viewport)
	local data = ts(C)
	local peers = tbl(data.peers)

	local children = {
		ui.row({ gap = C.tokens.space.sm, paddingH = C.tokens.space.sm, align = "center", height = C.G.PEERS_HEAD_H }, {
			ui.label({ text = C.T("panel.ts.peers"), fontSize = C.tokens.font.body, fontWeight = "semibold" }),
			ui.label({ text = C.trp("count.peers_total", peerCounts(C).total), fontSize = C.tokens.font.micro, color = C.theme.dim() }),
			ui.spacer({ flexGrow = 1 }),
			ui.button({
				glyph = "copy",
				controlSize = "sm",
				variant = "ghost",
				tooltip = C.T("panel.copy_diagnostic"),
				onClick = function()
					C.copy(C.diagnostic())
				end,
			}),
		}),
	}

	if #peers == 0 then
		-- El vacío sólo con `ready`: mientras el service todavía no leyó nada
		-- no hay pares, no hay red.
		local phase = tostring(C.state.get(C.keys.state).phase or "")
		if phase ~= "ready" then
			table.insert(children, ui.column({ height = viewport, align = "stretch" }, {
				C.kit.skeleton(2, C.width),
			}))
			return children
		end
		if data.err ~= nil then
			table.insert(children, ui.column({ height = viewport, align = "stretch" }, {
				C.kit.banner(tostring(data.err), "error", {
					ui.button({
						text = C.T("panel.ts.retry"),
						controlSize = "sm",
						variant = "outline",
						onClick = function()
							C.send({ action = "refresh" })
						end,
					}),
				}),
			}))
			return children
		end
		table.insert(children, C.kit.emptyState(C.T("panel.ts.no_peers"), { height = viewport }))
		return children
	end

	local rows = {}
	for position, peer in ipairs(peers) do
		table.insert(rows, peerRow(C, peer, position))
	end
	local props = {
		key = "peers-scroll",
		width = C.layout.row(C.width),
		align = "stretch",
		gap = C.G.peerGap(C.prefs.density()),
		height = viewport,
	}
	-- Sin paginación: la rueda y `revealKey` alcanzan el resto de la lista.
	local focus = tonumber(C.S.focus) or 0
	if focus >= 1 and focus <= #peers then
		props.revealKey = "peer-" .. tostring(peers[focus].key)
	end
	table.insert(children, ui.scroll(props, rows))
	return children
end

-- ── cuerpo ───────────────────────────────────────────────────────────────

function M.build(C)
	return {
		body = function()
			if not hasData(C) then
				return skeleton(C)
			end

			local kind = netcheckKind(C)
			local fixed = { C.G.METRIC_H, C.G.selfHeight() }
			local children = { metricsRow(C), selfCard(C) }

			local prefs, rows, pickerRows = prefsSection(C)
			if prefs ~= nil then
				table.insert(children, prefs)
				table.insert(fixed, C.G.prefsHeight(rows, pickerRows))
			end

			table.insert(children, netcheckCard(C))
			table.insert(fixed, C.G.netcheckHeight(kind, C.S.mode))

			-- El banner de relay es lo primero que se sacrifica: es contexto,
			-- no estado. Sin él la lista de pares tiene lugar.
			local banner = relayBanner(C)
			if banner ~= nil then
				table.insert(children, banner)
				table.insert(fixed, C.G.bannerHeight(true))
			end

			table.insert(fixed, C.G.PEERS_HEAD_H)
			local viewport = peersViewport(C, fixed)
			if viewport < C.G.MIN_VIEWPORT and banner ~= nil then
				table.remove(children, #children)
				table.remove(fixed, #fixed)
				viewport = peersViewport(C, fixed)
			end

			for _, node in ipairs(peersSection(C, viewport)) do
				table.insert(children, node)
			end

			return ui.column({ gap = C.G.GAP, align = "stretch", height = C.height }, children)
		end,
	}
end

return M
