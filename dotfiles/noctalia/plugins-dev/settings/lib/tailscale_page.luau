--!strict
-- Pagina de Tailscale (P7 + P8d-1): estado del backend, preferencias
-- editables (`tailscale get`/`set`), tarjeta de desbloqueo operator,
-- netcheck, ping por peer, copiar IP/DNS y lista de dispositivos.
--
-- Modulo sin host: `ui`, `theme`, `tokens`, `layout`, el traductor y el
-- modelo puro llegan en `C`. NO habla con el host ni lanza procesos: cada
-- control publica un pedido (`tailscale`, `tailscale-prefs`,
-- `tailscale-up`, `tailscale-down`, `tailscale-set`, `tailscale-netcheck`,
-- `tailscale-ping`, `tailscale-operator-terminal`) y el service es el unico
-- que llama a `tailscale`/`kitty`.
--
-- Reglas de la pagina:
--   * el estado y los nodos salen de `tailscale status --json` y las
--     preferencias de `tailscale get` (lecturas que funcionan como usuario);
--   * conectar/desconectar/set publican su pedido; si el service informa que
--     pide root (`rootRequired`), se muestra la tarjeta de desbloqueo con el
--     comando copiable y el boton de terminal;
--   * el panel NUNCA corre `sudo` ni un shell: `sudo` solo aparece en el texto
--     copiable; la terminal la abre el service.

local pager = require("./umbriel/pager.luau")

local M = {}

local PREF_LABEL_KEYS = {
	["accept-dns"] = "tailscale.prefs.acceptDns",
	["accept-routes"] = "tailscale.prefs.acceptRoutes",
	["advertise-exit-node"] = "tailscale.prefs.advertiseExitNode",
	["ssh"] = "tailscale.prefs.ssh",
	["shields-up"] = "tailscale.prefs.shieldsUp",
	["auto-update"] = "tailscale.prefs.autoUpdate",
	["update-check"] = "tailscale.prefs.updateCheck",
	["exit-node-allow-lan-access"] = "tailscale.prefs.exitNodeAllowLanAccess",
	["exit-node"] = "tailscale.prefs.exitNode",
	["hostname"] = "tailscale.prefs.hostname",
}

local function chip(C: any, text: string, tone: string?, width: number?): any
	local tokens = C.tokens
	local theme = C.theme
	local color = theme.muted()
	if tone == "ok" then color = theme.ok()
	elseif tone == "warn" then color = theme.warn()
	elseif tone == "danger" then color = theme.danger()
	elseif tone == "accent" then color = theme.accent() end
	local maxWidth = width or tokens.tailscale.chipW
	return ui.row({
		height = tokens.tailscale.chipH,
		paddingH = tokens.space.sm,
		align = "center",
		fill = theme.alpha("surface_container_high", 0.6),
		radius = tokens.radius.pill,
		tooltip = text,
	}, {
		ui.label({ text = text, fontSize = tokens.font.micro, color = color, maxWidth = maxWidth, maxLines = 1 }),
	})
end

local function copyButton(C: any, key: string, text: string, tooltip: string): any
	return ui.button({
		key = key,
		glyph = "copy",
		controlSize = "sm",
		variant = "ghost",
		tooltip = tooltip,
		onClick = function() C.onCopy(text) end,
	})
end

-- ── cabecera ───────────────────────────────────────────────────────────────

function M.header(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local children: { any } = {
		ui.button({
			key = "ts:back",
			glyph = "arrow-left",
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("tailscale.back"),
			onClick = function() C.onBack() end,
		}),
		ui.label({ text = C.tr("tailscale.title"), fontSize = tokens.font.title, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
		ui.spacer({ flexGrow = 1 }),
	}
	if type(C.state.error) == "string" and C.state.error ~= "" then
		table.insert(children, chip(C, C.state.error, "danger"))
	end
	if type(C.state.result) == "string" and C.state.result ~= "" then
		table.insert(children, chip(C, C.state.result, "ok"))
	end
	table.insert(children, ui.button({
		key = "ts:refresh",
		glyph = "refresh",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("tailscale.refresh"),
		onClick = function() C.onRefresh() end,
	}))
	for _, action in ipairs(C.trailing or {}) do table.insert(children, action) end
	return ui.row({ height = C.layout.headerH, gap = tokens.space.sm, align = "center" }, children)
end

-- ── estados ────────────────────────────────────────────────────────────────

local function stateView(C: any, title: string, desc: string?, retry: boolean?): any
	local tokens = C.tokens
	local theme = C.theme
	local width = C.layout.innerW()
	local children: { any } = {
		ui.glyph({ name = "alert-circle", size = tokens.layout.iconSize, color = theme.muted() }),
		ui.label({ text = title, fontSize = tokens.font.label, fontWeight = "bold", color = theme.text(), maxWidth = width, maxLines = 2, textAlign = "center" }),
	}
	if desc ~= nil and desc ~= "" then
		table.insert(children, ui.label({
			text = desc,
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = width,
			maxLines = 4,
			textAlign = "center",
		}))
	end
	if retry then
		table.insert(children, ui.button({
			key = "ts:retry",
			text = C.tr("tailscale.retry"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onRetry() end,
		}))
	end
	return ui.column({
		width = width,
		height = C.layout.bodyH(),
		gap = tokens.space.sm,
		align = "center",
		justify = "center",
	}, children)
end

-- ── filas de informacion ───────────────────────────────────────────────────

local function infoRow(C: any, label: string, value: string, extra: any?): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.tailscale
	local children: { any } = {
		ui.label({
			text = label,
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = T.labelW,
			maxLines = 1,
		}),
		ui.label({
			text = value,
			fontSize = tokens.font.small,
			color = theme.text(),
			maxWidth = T.valueW,
			maxLines = 1,
			tooltip = value,
		}),
	}
	if extra ~= nil then table.insert(children, extra) end
	return ui.row({
		width = C.layout.innerW(),
		height = T.rowH,
		paddingH = T.padH,
		gap = tokens.gap.row,
		align = "center",
	}, children)
end

-- ── tarjeta de desbloqueo operator ─────────────────────────────────────────

local function operatorCard(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local command = C.model.operatorCommand(C.user or "")
	local children: { any } = {
		ui.label({
			text = C.tr("tailscale.operator.title"),
			fontSize = tokens.font.small,
			fontWeight = "bold",
			color = theme.text(),
			maxWidth = C.layout.innerW(),
			maxLines = 1,
		}),
		ui.label({
			text = C.tr("tailscale.operator.desc"),
			fontSize = tokens.font.micro,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 3,
		}),
		ui.row({ width = C.layout.innerW() - 2 * tokens.tailscale.padH, height = tokens.tailscale.actionH, gap = tokens.gap.row, align = "center" }, {
			ui.label({
				text = command,
				fontSize = tokens.font.micro,
				color = theme.text(),
				maxWidth = tokens.tailscale.valueW,
				maxLines = 1,
				tooltip = command,
			}),
			ui.spacer({ flexGrow = 1 }),
			copyButton(C, "ts:operator-copy", command, C.tr("tailscale.operator.copy")),
			ui.button({
				key = "ts:operator-terminal",
				text = C.tr("tailscale.operator.terminal"),
				controlSize = "sm",
				variant = "secondary",
				tooltip = C.tr("tailscale.operator.terminalHint"),
				onClick = function() C.onOperatorTerminal() end,
			}),
		}),
	}
	return ui.column({
		key = "ts:operator-card",
		width = C.layout.innerW(),
		gap = tokens.gap.row,
		paddingH = tokens.tailscale.padH,
		fill = theme.alpha("surface_container_high", 0.45),
		radius = tokens.radius.sm,
	}, children)
end

-- ── estado propio ──────────────────────────────────────────────────────────

local function stateSection(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.tailscale
	local data = C.data
	local model = C.model
	local state = tostring(data.backendState or "")
	local connected = model.connected(data)
	local authPending = model.authPending(data)
	local rootRequired = C.state.rootRequired == true or data.rootRequired == true
	local own = if type(data.self) == "table" then data.self else {}
	local prefs = if type(data.prefs) == "table" then data.prefs else {}
	local prefsLoaded = next(prefs) ~= nil
	local children: { any } = {
		ui.row({ width = C.layout.innerW(), height = T.actionH, gap = tokens.gap.row, align = "center" }, {
			ui.label({
				text = C.tr("tailscale.state.backend"),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = T.labelW,
				maxLines = 1,
			}),
			ui.spacer({ flexGrow = 1 }),
			chip(C, C.tr("tailscale.state." .. model.stateKey(state)), model.stateTone(state)),
		}),
	}
	if type(data.version) == "string" and data.version ~= "" then
		table.insert(children, infoRow(C, C.tr("tailscale.state.version"), data.version))
	end
	if type(own.name) == "string" and own.name ~= "" then
		table.insert(children, infoRow(C, C.tr("tailscale.state.hostname"), own.name))
	end
	if type(own.dnsName) == "string" and own.dnsName ~= "" then
		table.insert(children, infoRow(C, C.tr("tailscale.state.dnsName"), own.dnsName))
	end
	if type(data.magicDns) == "string" and data.magicDns ~= "" then
		table.insert(children, infoRow(C, C.tr("tailscale.state.magicDns"), data.magicDns))
	end
	local ips = model.ipSummary(data.ips)
	if ips ~= "" then
		local extra = nil
		if type(own.ip) == "string" and own.ip ~= "" then
			extra = copyButton(C, "ts:copy-ip", own.ip, C.tr("tailscale.state.copyIp"))
		end
		table.insert(children, infoRow(C, C.tr("tailscale.state.ip"), ips, extra))
	end
	if type(data.tailnet) == "string" and data.tailnet ~= "" then
		table.insert(children, infoRow(C, C.tr("tailscale.state.tailnet"), data.tailnet))
	end
	if type(own.keyExpiry) == "string" and own.keyExpiry ~= "" then
		local formatted = model.formatDate(own.keyExpiry)
		if formatted ~= "" then
			table.insert(children, infoRow(C, C.tr("tailscale.state.keyExpiry"), formatted))
			local days = model.expiryDays(own.keyExpiry, C.nowMs)
			if days ~= nil and days < 15 then
				local text = if days < 0
					then C.tr("tailscale.state.keyExpired")
					else C.tr("tailscale.state.keyExpirySoon", { days = tostring(days) })
				table.insert(children, ui.label({
					key = "ts:key-expiry-warning",
					text = text,
					fontSize = tokens.font.micro,
					color = theme.warn(),
					maxWidth = C.layout.innerW(),
					maxLines = 2,
				}))
			end
		end
	end
	if authPending then
		table.insert(children, ui.label({
			text = C.tr("tailscale.authPending"),
			fontSize = tokens.font.micro,
			color = theme.warn(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
	end
	if rootRequired then
		table.insert(children, ui.label({
			text = C.tr("tailscale.rootNote"),
			fontSize = tokens.font.micro,
			color = theme.warn(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
	end
	if rootRequired or (prefsLoaded and not model.isOperator(prefs, C.user or "")) then
		table.insert(children, operatorCard(C))
	end
	local actions: { any } = {}
	if authPending then
		table.insert(actions, ui.button({
			key = "ts:login",
			text = C.tr("tailscale.action.login"),
			controlSize = "sm",
			variant = "secondary",
			tooltip = C.tr("tailscale.action.loginHint"),
			onClick = function() C.onTerminal("up") end,
		}))
	elseif connected then
		if not rootRequired then
			if C.state.confirmDown == true then
				table.insert(actions, ui.button({
					key = "ts:down-confirm",
					text = C.tr("tailscale.action.confirm"),
					controlSize = "sm",
					variant = "secondary",
					onClick = function() C.onDown() end,
				}))
				table.insert(actions, ui.button({
					key = "ts:down-cancel",
					text = C.tr("tailscale.action.cancel"),
					controlSize = "sm",
					variant = "ghost",
					onClick = function() C.onCancelDown() end,
				}))
			else
				table.insert(actions, ui.button({
					key = "ts:down",
					text = C.tr("tailscale.action.disconnect"),
					controlSize = "sm",
					variant = "secondary",
					onClick = function() C.onAskDown() end,
				}))
			end
		end
	else
		if not rootRequired then
			table.insert(actions, ui.button({
				key = "ts:up",
				text = C.tr("tailscale.action.connect"),
				controlSize = "sm",
				variant = "secondary",
				onClick = function() C.onUp() end,
			}))
		end
	end
	table.insert(actions, ui.button({
		key = "ts:netcheck",
		text = C.tr("tailscale.action.netcheck"),
		controlSize = "sm",
		variant = "secondary",
		tooltip = C.tr("tailscale.action.netcheckHint"),
		onClick = function() C.onNetcheck() end,
	}))
	table.insert(actions, ui.button({
		key = "ts:terminal",
		text = C.tr("tailscale.action.terminal"),
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("tailscale.action.terminalHint"),
		onClick = function()
			if connected then C.onTerminal("down") else C.onTerminal("up") end
		end,
	}))
	table.insert(children, ui.row({
		width = C.layout.innerW(),
		height = T.actionH,
		gap = tokens.gap.row,
		align = "center",
	}, actions))
	if C.state.confirmDown == true and connected then
		table.insert(children, ui.label({
			text = C.tr("tailscale.action.downConfirm"),
			fontSize = tokens.font.micro,
			color = theme.warn(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
	end
	if type(data.ping) == "table" then
		local ping = data.ping
		local text = tostring(ping.text or "")
		if text == "" then text = C.tr(if ping.ok == true then "tailscale.ping.ok" else "tailscale.ping.failed") end
		table.insert(children, ui.label({
			key = "ts:ping-result",
			text = text,
			fontSize = tokens.font.micro,
			color = if ping.ok == true then theme.ok() else theme.warn(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
			tooltip = tostring(ping.target or ""),
		}))
	end
	if type(data.netcheck) == "table" then
		local nc = data.netcheck
		local yes = C.tr("tailscale.yes")
		local no = C.tr("tailscale.no")
		table.insert(children, infoRow(C, C.tr("tailscale.netcheck.udp"), if nc.udp == true then yes else no))
		table.insert(children, infoRow(C, C.tr("tailscale.netcheck.ipv4"), if nc.ipv4 == true then yes else no))
		table.insert(children, infoRow(C, C.tr("tailscale.netcheck.ipv6"), if nc.ipv6 == true then yes else no))
		table.insert(children, infoRow(C, C.tr("tailscale.netcheck.upnp"), if nc.upnp == true then yes else no))
		table.insert(children, infoRow(C, C.tr("tailscale.netcheck.mapping"), if nc.mappingVaries == true then yes else no))
		if type(nc.derp) == "string" and nc.derp ~= "" then
			table.insert(children, infoRow(C, C.tr("tailscale.netcheck.derp"), nc.derp))
		end
	end
	if #(data.health or {}) > 0 then
		table.insert(children, ui.label({
			text = C.tr("tailscale.state.health"),
			fontSize = tokens.font.small,
			fontWeight = "bold",
			color = theme.warn(),
			maxWidth = C.layout.innerW(),
			maxLines = 1,
		}))
		for _, line in ipairs(data.health) do
			table.insert(children, ui.label({
				key = "ts:health:" .. tostring(line),
				text = tostring(line),
				fontSize = tokens.font.micro,
				color = theme.warn(),
				maxWidth = C.layout.innerW(),
				maxLines = 2,
			}))
		end
	end
	return C.kit.section(C.tr("tailscale.state.title"), children, { width = C.layout.innerW() })
end

-- ── preferencias de este nodo ──────────────────────────────────────────────

local function prefToggleRow(C: any, prefs: any, key: string): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.tailscale
	local checked = tostring(prefs[key] or "") == "true"
	return ui.row({
		key = "ts:pref-row:" .. key,
		width = C.layout.innerW(),
		height = T.rowH,
		paddingH = T.padH,
		gap = tokens.gap.row,
		align = "center",
	}, {
		ui.label({
			text = C.tr(PREF_LABEL_KEYS[key] or "tailscale.prefs.title"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = T.labelW,
			maxLines = 1,
		}),
		ui.spacer({ flexGrow = 1 }),
		ui.toggle({
			key = "ts:pref:" .. key,
			checked = checked,
			onChange = function(raw: any)
				local on = raw == true or raw == "true"
				C.onPrefSet(key, on)
			end,
		}),
	})
end

local function prefsSection(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.tailscale
	local data = C.data
	local model = C.model
	local prefs = if type(data.prefs) == "table" then data.prefs else {}
	local children: { any } = {}
	if next(prefs) == nil then
		table.insert(children, ui.label({
			text = C.tr("tailscale.prefs.empty"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
	else
		for _, key in ipairs(model.PREF_BOOLS) do
			table.insert(children, prefToggleRow(C, prefs, key))
		end
		-- Exit node: select "Ninguno" + peers con ExitNodeOption == true.
		local exitNodes = model.exitNodes(data.peers or {})
		local currentExit = tostring(prefs["exit-node"] or "")
		local noneLabel = C.tr("tailscale.prefs.exitNodeNone")
		local options: { string } = { noneLabel }
		local selectedIndex = 1
		for index, node in ipairs(exitNodes) do
			local label = tostring(node.name or node.ip or "")
			if tostring(node.ip or "") ~= "" then label = label .. " (" .. tostring(node.ip) .. ")" end
			table.insert(options, label)
			if currentExit ~= "" and (currentExit == tostring(node.ip or "") or currentExit == tostring(node.name or "") or currentExit == tostring(node.dnsName or "")) then
				selectedIndex = index + 1
			end
		end
		if currentExit ~= "" and selectedIndex == 1 then
			table.insert(options, currentExit)
			selectedIndex = #options
		end
		local exitRow: { any } = {
			ui.label({
				text = C.tr("tailscale.prefs.exitNode"),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = T.labelW,
				maxLines = 1,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.select({
				key = "ts:pref:exit-node",
				width = T.valueW,
				controlSize = "sm",
				options = options,
				selectedIndex = selectedIndex - 1,
				enabled = #exitNodes > 0 or currentExit ~= "",
				placeholder = C.tr("tailscale.prefs.noExitNodes"),
				onChange = function(index: any, text: any)
					local position = tonumber(index)
					local chosen = tostring(text or "")
					if chosen == "" and position ~= nil then chosen = options[position + 1] or "" end
					if position == 0 or chosen == "" or chosen == noneLabel then
						C.onPrefSet("exit-node", "")
						return
					end
					for position, node in ipairs(exitNodes) do
						local label = options[position + 1]
						if label == chosen then
							C.onPrefSet("exit-node", tostring(node.ip or node.name or ""))
							return
						end
					end
					if chosen ~= noneLabel then C.onPrefSet("exit-node", chosen) end
				end,
			}),
		}
		table.insert(children, ui.row({
			key = "ts:pref-row:exit-node",
			width = C.layout.innerW(),
			height = T.rowH,
			paddingH = T.padH,
			gap = tokens.gap.row,
			align = "center",
		}, exitRow))
		if #exitNodes == 0 and currentExit == "" then
			table.insert(children, ui.label({
				text = C.tr("tailscale.prefs.noExitNodes"),
				fontSize = tokens.font.micro,
				color = theme.dim(),
				maxWidth = C.layout.innerW(),
				maxLines = 1,
			}))
		end
		table.insert(children, prefToggleRow(C, prefs, "exit-node-allow-lan-access"))
		-- Hostname: input con validacion al confirmar (Enter).
		local hostname = tostring(prefs.hostname or "")
		table.insert(children, ui.row({
			key = "ts:pref-row:hostname",
			width = C.layout.innerW(),
			height = T.rowH,
			paddingH = T.padH,
			gap = tokens.gap.row,
			align = "center",
		}, {
			ui.label({
				text = C.tr("tailscale.prefs.hostname"),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = T.labelW,
				maxLines = 1,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.input({
				key = "ts:pref-hostname",
				width = T.valueW,
				controlSize = "sm",
				fontSize = tokens.font.small,
				value = hostname,
				placeholder = C.tr("tailscale.prefs.hostnameHint"),
				submitOnEnter = true,
				onSubmit = function(text: any)
					local wanted = tostring(text or "")
					if not model.validHostnameOrEmpty(wanted) then return end
					C.onPrefSet("hostname", wanted)
				end,
			}),
		}))
		table.insert(children, ui.label({
			text = C.tr("tailscale.prefs.hostnameNote"),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = C.layout.innerW(),
			maxLines = 1,
		}))
		-- Fila Operator.
		local operator = tostring(prefs.operator or "")
		local operatorText = C.tr("tailscale.prefs.operatorNone")
		if operator ~= "" then
			if model.isOperator(prefs, C.user or "") then
				operatorText = C.tr("tailscale.prefs.operatorEnabled")
			else
				operatorText = C.tr("tailscale.prefs.operatorOther", { user = operator })
			end
		end
		table.insert(children, ui.row({
			key = "ts:pref-row:operator",
			width = C.layout.innerW(),
			height = T.rowH,
			paddingH = T.padH,
			gap = tokens.gap.row,
			align = "center",
		}, {
			ui.label({
				text = C.tr("tailscale.prefs.operator"),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = T.labelW,
				maxLines = 1,
			}),
			ui.label({
				key = "ts:operator-state",
				text = operatorText,
				fontSize = tokens.font.small,
				color = if operator == "" then theme.warn() else theme.text(),
				maxWidth = T.valueW,
				maxLines = 1,
				tooltip = operatorText,
			}),
		}))
	end
	return C.kit.section(C.tr("tailscale.prefs.title"), children, { width = C.layout.innerW() })
end

-- ── nodos ──────────────────────────────────────────────────────────────────

local function nodeRow(C: any, peer: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.tailscale
	local online = peer.online == true
	local lastSeen = C.model.formatLastSeen(peer.lastSeen)
	local route = tostring(peer.curAddr or "")
	if route == "" then route = tostring(peer.relay or "") end
	local children: { any } = {
		ui.label({
			text = tostring(peer.name or ""),
			fontSize = tokens.font.small,
			fontWeight = if online then "bold" else "normal",
			color = if online then theme.text() else theme.muted(),
			maxWidth = T.nameW,
			maxLines = 1,
			tooltip = tostring(peer.dnsName or peer.name or ""),
		}),
		ui.label({
			text = tostring(peer.ip or ""),
			fontSize = tokens.font.micro,
			color = theme.muted(),
			maxWidth = T.ipW,
			maxLines = 1,
		}),
	}
	if type(peer.os) == "string" and peer.os ~= "" then
		table.insert(children, chip(C, peer.os, "muted", T.osW))
	end
	table.insert(children, chip(C, C.tr(if online then "tailscale.nodes.online" else "tailscale.nodes.offline"), if online then "ok" else "muted"))
	if route ~= "" then
		table.insert(children, ui.label({
			text = route,
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = T.seenW,
			maxLines = 1,
			tooltip = C.tr("tailscale.nodes.route") .. ": " .. route,
		}))
	end
	table.insert(children, ui.spacer({ flexGrow = 1 }))
	if lastSeen ~= "" then
		table.insert(children, ui.label({
			text = C.tr("tailscale.nodes.lastSeen", { time = lastSeen }),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = T.seenW,
			maxLines = 1,
			textAlign = "end",
		}))
	end
	local id = tostring(peer.id or peer.name or "")
	if type(peer.ip) == "string" and peer.ip ~= "" then
		table.insert(children, copyButton(C, "ts:copy-ip:" .. id, peer.ip, C.tr("tailscale.nodes.copyIp")))
		table.insert(children, ui.button({
			key = "ts:ping:" .. id,
			text = C.tr("tailscale.ping.ping"),
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("tailscale.ping.button", { target = peer.ip }),
			onClick = function() C.onPing(peer.ip) end,
		}))
	end
	if type(peer.dnsName) == "string" and peer.dnsName ~= "" then
		table.insert(children, copyButton(C, "ts:copy-dns:" .. id, peer.dnsName, C.tr("tailscale.nodes.copyDns")))
	end
	return ui.row({
		key = "ts:node:" .. id,
		width = C.layout.innerW(),
		height = T.rowH,
		paddingH = T.padH,
		gap = tokens.gap.row,
		align = "center",
		fill = if online then theme.alpha("surface_container_high", 0.5) else theme.alpha("surface_container", 0.25),
		radius = tokens.radius.sm,
	}, children)
end

local function nodesSection(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.tailscale
	local peers = if type(C.data.peers) == "table" then C.data.peers else {}
	local children: { any } = {
		ui.row({ width = C.layout.innerW(), height = T.headH, gap = tokens.gap.row, align = "center" }, {
			ui.spacer({ flexGrow = 1 }),
			ui.label({
				text = C.tr("tailscale.nodes.count", {
					online = tostring(C.data.onlineCount or 0),
					total = tostring(#peers),
				}),
				fontSize = tokens.font.micro,
				color = theme.dim(),
				maxWidth = T.countW,
				maxLines = 1,
			}),
		}),
	}
	if #peers == 0 then
		table.insert(children, ui.label({
			text = C.tr("tailscale.nodes.empty"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
	else
		local pagerH = tokens.umbriel.pagerH
		local rowGap = tokens.space.xxs
		local available = C.layout.bodyH() - pagerH - tokens.gap.section
		local perPage = math.floor((available + rowGap) / (T.rowH + rowGap)) - 2
		if perPage < 1 then perPage = 1 end
		local pages = math.max(1, math.ceil(#peers / perPage))
		local pageNumber = pager.clamp(C.state.nodesPage or 1, pages)
		local first = (pageNumber - 1) * perPage + 1
		local last = math.min(#peers, first + perPage - 1)
		for index = first, last do
			local peer = peers[index]
			if peer ~= nil then table.insert(children, nodeRow(C, peer)) end
		end
		table.insert(children, pager.row({
			tokens = tokens,
			theme = theme,
			tr = C.tr,
			width = C.layout.innerW(),
			height = pagerH,
			page = pageNumber,
			pages = pages,
			keyPrefix = "ts:nodes",
			onPage = C.onNodesPage,
		}))
	end
	return C.kit.section(C.tr("tailscale.nodes.title"), children, { width = C.layout.innerW() })
end

-- ── Serve / Funnel: lectura (P8d-2) y mutaciones por puerto (P8d-3) ────────

local ADV_LABEL_KEYS = {
	["advertise-routes"] = "tailscale.adv.advertiseRoutes",
	["netfilter-mode"] = "tailscale.adv.netfilterMode",
	["snat-subnet-routes"] = "tailscale.adv.snatSubnetRoutes",
	["stateful-filtering"] = "tailscale.adv.statefulFiltering",
}

local function serveSection(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.tailscale
	local model = C.model
	local serve = if type(C.data.serve) == "table" then C.data.serve else nil
	local entries = if serve ~= nil and type(serve.entries) == "table" then serve.entries else {}
	local prefs = if type(C.data.prefs) == "table" then C.data.prefs else {}
	local operatorOk = model.isOperator(prefs, C.user or "")
	local children: { any } = {
		ui.row({ width = C.layout.innerW(), height = T.headH, gap = tokens.gap.row, align = "center" }, {
			ui.label({
				text = C.tr(if operatorOk then "tailscale.serve.editable" else "tailscale.serve.readOnly"),
				fontSize = tokens.font.micro,
				color = if operatorOk then theme.text() else theme.dim(),
				maxWidth = T.labelW + T.valueW,
				maxLines = 2,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.button({
				key = "ts:serve-refresh",
				text = C.tr("tailscale.serve.refresh"),
				controlSize = "sm",
				variant = "ghost",
				tooltip = C.tr("tailscale.serve.refreshHint"),
				onClick = function() C.onServeRefresh() end,
			}),
		}),
	}
	if serve == nil or serve.configured ~= true or #entries == 0 then
		table.insert(children, ui.label({
			key = "ts:serve-empty",
			text = C.tr("tailscale.serve.empty"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
	end
	if operatorOk then
		local kind = if C.state.serveKind == "funnel" then "funnel" else "serve"
		local kindOptions = { C.tr("tailscale.serve.kindServe"), C.tr("tailscale.serve.kindFunnel") }
		table.insert(children, ui.row({
			key = "ts:serve-add-row",
			width = C.layout.innerW(),
			height = T.rowH,
			paddingH = T.padH,
			gap = tokens.gap.row,
			align = "center",
		}, {
			ui.select({
				key = "ts:serve-kind",
				width = T.osW,
				controlSize = "sm",
				options = kindOptions,
				selectedIndex = if kind == "funnel" then 1 else 0,
				onChange = function(index: any, text: any)
					local position = tonumber(index)
					local chosen = if position ~= nil and position >= 1 then "funnel" else "serve"
					C.onServeKind(chosen)
				end,
			}),
			ui.input({
				key = "ts:serve-port",
				width = T.osW,
				controlSize = "sm",
				fontSize = tokens.font.small,
				value = tostring(C.state.servePort or ""),
				placeholder = C.tr("tailscale.serve.portPlaceholder"),
				onChange = function(text: any) C.onServeDraft("port", tostring(text or "")) end,
			}),
			ui.input({
				key = "ts:serve-local",
				width = T.osW,
				controlSize = "sm",
				fontSize = tokens.font.small,
				value = tostring(C.state.serveLocal or ""),
				placeholder = C.tr("tailscale.serve.localPlaceholder"),
				onChange = function(text: any) C.onServeDraft("local", tostring(text or "")) end,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.button({
				key = "ts:serve-add",
				text = C.tr("tailscale.serve.add"),
				controlSize = "sm",
				variant = "secondary",
				tooltip = C.tr("tailscale.serve.addHint"),
				onClick = function()
					local okPort, port = model.validPort(tostring(C.state.servePort or ""))
					local okLocal, localPort = model.validPort(tostring(C.state.serveLocal or ""))
					if not okPort or not okLocal or port == nil or localPort == nil then return end
					local target = "http://127.0.0.1:" .. localPort
					if not model.validServeTarget(target) then return end
					C.onAskServeAdd(kind, port, target)
				end,
			}),
		}))
		table.insert(children, ui.label({
			key = "ts:serve-risk-note",
			text = C.tr("tailscale.serve.riskNote"),
			fontSize = tokens.font.micro,
			color = theme.warn(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
		local pendingAdd = C.state.serveConfirm
		if type(pendingAdd) == "table" then
			table.insert(children, ui.row({
				key = "ts:serve-confirm-row",
				width = C.layout.innerW(),
				height = T.actionH,
				paddingH = T.padH,
				gap = tokens.gap.row,
				align = "center",
			}, {
				ui.label({
					key = "ts:serve-confirm-text",
					text = C.tr(if pendingAdd.kind == "funnel" then "tailscale.serve.confirmFunnel" else "tailscale.serve.confirmServe", {
						port = tostring(pendingAdd.port or ""),
						target = tostring(pendingAdd.target or ""),
					}),
					fontSize = tokens.font.micro,
					color = theme.warn(),
					maxWidth = T.labelW + T.valueW,
					maxLines = 2,
				}),
				ui.spacer({ flexGrow = 1 }),
				ui.button({
					key = "ts:serve-confirm",
					text = C.tr("tailscale.action.confirm"),
					controlSize = "sm",
					variant = "secondary",
					onClick = function() C.onServeAdd(pendingAdd.kind, pendingAdd.port, pendingAdd.target) end,
				}),
				ui.button({
					key = "ts:serve-cancel",
					text = C.tr("tailscale.action.cancel"),
					controlSize = "sm",
					variant = "ghost",
					onClick = function() C.onCancelServe() end,
				}),
			}))
		end
	end
	local pendingOff = C.state.serveOff
	for index, entry in ipairs(entries) do
		if type(entry) == "table" then
			local port = tostring(entry.port or "")
			local target = tostring(entry.target or "")
			local host = tostring(entry.host or "")
			if target == "" then target = host end
			local entryKind = if entry.funnel == true then "funnel" else "serve"
			local row: { any } = {
				ui.label({
					text = ":" .. port,
					fontSize = tokens.font.small,
					color = theme.text(),
					maxWidth = T.osW,
					maxLines = 1,
					tooltip = tostring(entry.mode or "") .. " :" .. port,
				}),
				ui.label({
					text = target,
					fontSize = tokens.font.micro,
					color = theme.muted(),
					maxWidth = T.valueW,
					maxLines = 1,
					tooltip = target,
				}),
			}
			if entry.funnel == true then
				table.insert(row, chip(C, C.tr("tailscale.serve.funnel"), "warn"))
			end
			table.insert(row, ui.spacer({ flexGrow = 1 }))
			if operatorOk and port ~= "" then
				table.insert(row, ui.button({
					key = "ts:serve-off:" .. tostring(index),
					text = C.tr("tailscale.serve.off"),
					controlSize = "sm",
					variant = "ghost",
					tooltip = C.tr("tailscale.serve.offHint", { port = port }),
					onClick = function() C.onAskServeOff(entryKind, port) end,
				}))
			end
			table.insert(children, ui.row({
				key = "ts:serve:" .. tostring(index),
				width = C.layout.innerW(),
				height = T.rowH,
				paddingH = T.padH,
				gap = tokens.gap.row,
				align = "center",
			}, row))
		end
	end
	if operatorOk and type(pendingOff) == "table" then
		table.insert(children, ui.row({
			key = "ts:serve-off-confirm-row",
			width = C.layout.innerW(),
			height = T.actionH,
			paddingH = T.padH,
			gap = tokens.gap.row,
			align = "center",
		}, {
			ui.label({
				key = "ts:serve-off-confirm-text",
				text = C.tr("tailscale.serve.offConfirm", {
					port = tostring(pendingOff.port or ""),
					kind = tostring(pendingOff.kind or ""),
				}),
				fontSize = tokens.font.micro,
				color = theme.warn(),
				maxWidth = T.labelW + T.valueW,
				maxLines = 2,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.button({
				key = "ts:serve-off-confirm",
				text = C.tr("tailscale.action.confirm"),
				controlSize = "sm",
				variant = "secondary",
				onClick = function() C.onServeOff(pendingOff.kind, pendingOff.port) end,
			}),
			ui.button({
				key = "ts:serve-off-cancel",
				text = C.tr("tailscale.action.cancel"),
				controlSize = "sm",
				variant = "ghost",
				onClick = function() C.onCancelServeOff() end,
			}),
		}))
	end
	return C.kit.section(C.tr("tailscale.serve.title"), children, { width = C.layout.innerW() })
end

-- ── Avanzado (P8d-4): rutas anunciadas y filtrado (gate de operator) ──────

local function advancedSection(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.tailscale
	local model = C.model
	local prefs = if type(C.data.prefs) == "table" then C.data.prefs else {}
	local operatorOk = model.isOperator(prefs, C.user or "")
	local children: { any } = {}
	if not operatorOk then
		table.insert(children, ui.label({
			key = "ts:adv-operator-note",
			text = C.tr("tailscale.adv.operatorNeeded"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
		return C.kit.section(C.tr("tailscale.adv.title"), children, { width = C.layout.innerW() })
	end
	local routes = if type(C.state.advRoutes) == "string" then C.state.advRoutes else tostring(prefs["advertise-routes"] or "")
	table.insert(children, ui.row({
		key = "ts:adv-row:advertise-routes",
		width = C.layout.innerW(),
		height = T.rowH,
		paddingH = T.padH,
		gap = tokens.gap.row,
		align = "center",
	}, {
		ui.label({
			text = C.tr("tailscale.adv.advertiseRoutes"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = T.labelW,
			maxLines = 1,
		}),
		ui.spacer({ flexGrow = 1 }),
		ui.input({
			key = "ts:adv-routes",
			width = T.valueW,
			controlSize = "sm",
			fontSize = tokens.font.small,
			value = routes,
			placeholder = C.tr("tailscale.adv.routesPlaceholder"),
			submitOnEnter = true,
			onChange = function(text: any) C.onAdvDraft(tostring(text or "")) end,
			onSubmit = function(text: any)
				local wanted = tostring(text or "")
				if not model.validCidrList(wanted) then return end
				C.onAskAdv("advertise-routes", wanted)
			end,
		}),
		ui.button({
			key = "ts:adv-routes-save",
			text = C.tr("tailscale.adv.apply"),
			controlSize = "sm",
			variant = "ghost",
			enabled = model.validCidrList(routes),
			onClick = function()
				if not model.validCidrList(routes) then return end
				C.onAskAdv("advertise-routes", routes)
			end,
		}),
	}))
	table.insert(children, ui.label({
		key = "ts:adv-routes-note",
		text = C.tr("tailscale.adv.routesHint"),
		fontSize = tokens.font.micro,
		color = theme.dim(),
		maxWidth = C.layout.innerW(),
		maxLines = 2,
	}))
	-- netfilter-mode: select on|nodivert|off.
	local modes = model.NETFILTER_MODES
	local currentMode = tostring(prefs["netfilter-mode"] or "on")
	local modeIndex = 0
	for index, mode in ipairs(modes) do
		if mode == currentMode then modeIndex = index - 1 end
	end
	table.insert(children, ui.row({
		key = "ts:adv-row:netfilter-mode",
		width = C.layout.innerW(),
		height = T.rowH,
		paddingH = T.padH,
		gap = tokens.gap.row,
		align = "center",
	}, {
		ui.label({
			text = C.tr("tailscale.adv.netfilterMode"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = T.labelW,
			maxLines = 1,
		}),
		ui.spacer({ flexGrow = 1 }),
		ui.select({
			key = "ts:adv-netfilter",
			width = T.osW,
			controlSize = "sm",
			options = modes,
			selectedIndex = modeIndex,
			onChange = function(index: any, text: any)
				local position = tonumber(index)
				local chosen = tostring(text or "")
				if chosen == "" and position ~= nil then chosen = tostring(modes[position + 1] or "") end
				if chosen == "" then return end
				C.onAskAdv("netfilter-mode", chosen)
			end,
		}),
	}))
	for _, key in ipairs({ "snat-subnet-routes", "stateful-filtering" }) do
		table.insert(children, ui.row({
			key = "ts:adv-row:" .. key,
			width = C.layout.innerW(),
			height = T.rowH,
			paddingH = T.padH,
			gap = tokens.gap.row,
			align = "center",
		}, {
			ui.label({
				text = C.tr(ADV_LABEL_KEYS[key] or "tailscale.adv.title"),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = T.labelW,
				maxLines = 1,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.toggle({
				key = "ts:adv-toggle:" .. key,
				checked = tostring(prefs[key] or "") == "true",
				onChange = function(raw: any)
					local on = raw == true or raw == "true"
					C.onAskAdv(key, on)
				end,
			}),
		}))
	end
	table.insert(children, ui.label({
		key = "ts:adv-risk",
		text = C.tr("tailscale.adv.risk"),
		fontSize = tokens.font.micro,
		color = theme.warn(),
		maxWidth = C.layout.innerW(),
		maxLines = 2,
	}))
	local pending = C.state.advConfirm
	if type(pending) == "table" then
		local labelKey = ADV_LABEL_KEYS[tostring(pending.key or "")] or "tailscale.adv.title"
		table.insert(children, ui.row({
			key = "ts:adv-confirm-row",
			width = C.layout.innerW(),
			height = T.actionH,
			paddingH = T.padH,
			gap = tokens.gap.row,
			align = "center",
		}, {
			ui.label({
				key = "ts:adv-confirm-text",
				text = C.tr("tailscale.adv.confirm", {
					key = C.tr(labelKey),
					value = tostring(pending.value),
				}),
				fontSize = tokens.font.micro,
				color = theme.warn(),
				maxWidth = T.labelW + T.valueW,
				maxLines = 2,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.button({
				key = "ts:adv-confirm",
				text = C.tr("tailscale.action.confirm"),
				controlSize = "sm",
				variant = "secondary",
				onClick = function() C.onAdvSet(pending.key, pending.value) end,
			}),
			ui.button({
				key = "ts:adv-cancel",
				text = C.tr("tailscale.action.cancel"),
				controlSize = "sm",
				variant = "ghost",
				onClick = function() C.onCancelAdv() end,
			}),
		}))
	end
	return C.kit.section(C.tr("tailscale.adv.title"), children, { width = C.layout.innerW() })
end

-- ── cuerpo ─────────────────────────────────────────────────────────────────

function M.body(C: any): any
	local tokens = C.tokens
	local data = C.data
	if type(data) ~= "table" or (data.status == "loading" and not C.state.hasData) then
		return stateView(C, C.tr("tailscale.loading"), C.tr("tailscale.loadingDesc"))
	end
	if data.status == "error" then
		return stateView(C, C.tr("tailscale.error.title"), tostring(data.message or C.state.error or ""), true)
	end
	local payload = if type(data.data) == "table" then data.data else data
	-- Se copia el contexto del panel (callbacks incluidos) y se reemplaza solo
	-- el estado/dato que ve la vista.
	local ctx: any = {}
	for key, value in pairs(C) do ctx[key] = value end
	ctx.data = payload
	ctx.payload = payload
	local children: { any } = {
		stateSection(ctx),
		prefsSection(ctx),
		nodesSection(ctx),
		serveSection(ctx),
		advancedSection(ctx),
	}
	return ui.scroll({
		key = "ts:body",
		width = C.layout.innerW(),
		height = C.layout.bodyH(),
		gap = tokens.gap.section,
		align = "start",
	}, children)
end

return M
