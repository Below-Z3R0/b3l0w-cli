--!strict
-- Pagina de Red (P2): tres secciones (Wifi, Bluetooth, Firewall) sobre una
-- columna con scroll.
--
-- Modulo sin host: `ui`, `theme`, `tokens`, `layout`, el traductor y el modelo
-- puro llegan en `C`. NO habla con el host ni lanza procesos: cada control
-- publica un pedido (`wifi-scan`, `wifi-connect`, `bt-connect`, …) y el
-- service es el unico que llama a `nmcli`, `bluetoothctl` o `rfkill`.
--
-- Reglas de la pagina:
--   * la contrasena viaja en el input enmascarado (`password = true`) y se
--     limpia al enviar: el panel no la guarda en su estado ni la publica
--     sola; la manda en el pedido y la borra del input (el host solo siembra
--     el valor al crear el control: para limpiarlo se cambia la `key`);
--   * el firewall NO se ejecuta desde aca: la unica accion es "Abrir en
--     terminal" (el service abre kitty; el panel nunca corre `ufw` ni `sudo`);
--   * una red ABIERTA se conecta de un clic; una red con clave pide la
--     contrasena primero (el service la pasa por un archivo 0600).

local pager = require("./umbriel/pager.luau")

local M = {}

-- Pagina una lista de filas de alto uniforme (`rowH` + `rowGap`). Devuelve
-- las filas visibles y los datos del paginador.
local function slicePage(C: any, rows: { any }, listH: number, pageValue: any): (any, number, number)
	local tokens = C.tokens
	local T = tokens.network
	local pagerH = tokens.umbriel.pagerH
	local contentH = listH - pagerH - tokens.gap.section
	if contentH < T.rowH then contentH = T.rowH end
	local perPage = math.floor((contentH + tokens.space.hairline) / (T.rowH + tokens.space.hairline))
	if perPage < 1 then perPage = 1 end
	local total = #rows
	local pages = math.max(1, math.ceil(total / perPage))
	local pageNumber = pager.clamp(pageValue or 1, pages)
	local first = (pageNumber - 1) * perPage + 1
	local last = math.min(total, first + perPage - 1)
	local slice: { any } = {}
	for index = first, last do
		local row = rows[index]
		if row ~= nil then table.insert(slice, row) end
	end
	return slice, pageNumber, pages
end

local function chip(C: any, text: string, tone: string?, width: number?): any
	local tokens = C.tokens
	local theme = C.theme
	local color = theme.muted()
	if tone == "ok" then color = theme.ok()
	elseif tone == "warn" then color = theme.warn()
	elseif tone == "danger" then color = theme.danger()
	elseif tone == "accent" then color = theme.accent() end
	local maxWidth = width or tokens.network.chipW
	return ui.row({
		height = tokens.network.chipH,
		paddingH = tokens.space.sm,
		align = "center",
		fill = theme.alpha("surface_container_high", 0.6),
		radius = tokens.radius.pill,
		tooltip = text,
	}, {
		ui.label({ text = text, fontSize = tokens.font.micro, color = color, maxWidth = maxWidth, maxLines = 1 }),
	})
end

-- ── cabecera ───────────────────────────────────────────────────────────────

function M.header(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local children: { any } = {
		ui.button({
			key = "net:back",
			glyph = "arrow-left",
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("network.back"),
			onClick = function() C.onBack() end,
		}),
		ui.label({ text = C.tr("network.title"), fontSize = tokens.font.title, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
	}
	for _, section in ipairs(C.model.SECTIONS) do
		table.insert(children, ui.button({
			key = "net:tab:" .. section.id,
			text = C.tr(section.titleKey),
			controlSize = "sm",
			variant = if section.id == C.section then "secondary" else "ghost",
			onClick = function() C.onSection(section.id) end,
		}))
	end
	table.insert(children, ui.spacer({ flexGrow = 1 }))
	if type(C.state.error) == "string" and C.state.error ~= "" then
		table.insert(children, chip(C, C.state.error, "danger"))
	end
	if type(C.state.result) == "string" and C.state.result ~= "" then
		table.insert(children, chip(C, C.state.result, "ok"))
	end
	table.insert(children, ui.button({
		key = "net:refresh",
		glyph = "refresh",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("network.refresh"),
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
			key = "net:retry",
			text = C.tr("network.retry"),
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

-- ── wifi ───────────────────────────────────────────────────────────────────

-- La senal: un glyph de wifi + el numero. Los glyphs de barras ("signal")
-- no existen en la fuente de la casa.
local function signalView(C: any, signal: number): any
	local tokens = C.tokens
	local theme = C.theme
	local bars = C.model.signalBars(signal)
	local color = theme.dim()
	if bars >= 4 then color = theme.ok()
	elseif bars >= 2 then color = theme.accent() end
	return ui.row({ gap = tokens.space.hairline, align = "center" }, {
		ui.glyph({ name = if bars > 0 then "wifi" else "wifi-off", size = tokens.font.micro, color = color }),
	})
end

-- La red elegida: si esta abierta se conecta de un clic, si tiene clave pide
-- la contrasena (el bloque de abajo).
local function wifiRow(C: any, net: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.network
	local selected = C.state.ssid == net.ssid
	local open = C.model.isOpen(net.security)
	local children: { any } = {
		ui.label({
			text = net.ssid,
			fontSize = tokens.font.small,
			fontWeight = if net.active then "bold" else "normal",
			color = if net.active then theme.text() else theme.muted(),
			maxWidth = T.ssidW,
			maxLines = 1,
		}),
		signalView(C, net.signal),
		ui.label({
			text = tostring(net.signal),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = T.signalW,
			maxLines = 1,
			textAlign = "end",
		}),
	}
	if open then
		table.insert(children, chip(C, C.tr("network.wifi.open"), "ok", T.securityW))
	else
		table.insert(children, chip(C, net.security, "muted", T.securityW))
	end
	if net.active then
		table.insert(children, chip(C, C.tr("network.wifi.active"), "accent", T.securityW))
	end
	table.insert(children, ui.spacer({ flexGrow = 1 }))
	if net.active then
		table.insert(children, ui.button({
			key = "net:wifi:disconnect:" .. net.ssid,
			text = C.tr("network.wifi.disconnect"),
			controlSize = "sm",
			variant = "ghost",
			onClick = function() C.onDisconnect(net.ssid) end,
		}))
	elseif open then
		table.insert(children, ui.button({
			key = "net:wifi:connect:" .. net.ssid,
			text = C.tr("network.wifi.connect"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onConnect(net.ssid) end,
		}))
	else
		table.insert(children, ui.button({
			key = "net:wifi:select:" .. net.ssid,
			text = C.tr("network.wifi.connect"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onSelect(net.ssid) end,
		}))
	end
	return ui.row({
		key = "net:wifi:row:" .. net.ssid,
		width = C.layout.innerW(),
		height = T.rowH,
		paddingH = T.padH,
		gap = tokens.gap.row,
		align = "center",
		fill = if selected then theme.alpha("surface_container_high", 0.7) else theme.alpha("surface_container", 0.25),
		radius = tokens.radius.sm,
		-- La red activa ya esta conectada: tocar la fila no abre la tarjeta.
		onClick = function()
			if net.active then return end
			C.onSelect(net.ssid)
		end,
	}, children)
end

-- El campo de contrasena: enmascarado (`password = true`). El host es
-- dueño del buffer (el control es NO CONTROLADO): para limpiarlo hay que
-- cambiar la `key`, y por eso la llave lleva el nonce del envio.
local function passwordView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.network
	return C.kit.card({
		ui.label({
			text = C.tr("network.wifi.passwordLabel"),
			fontSize = tokens.font.micro,
			fontWeight = "bold",
			color = theme.muted(),
			maxWidth = C.layout.innerW() - T.padH * 2,
			maxLines = 1,
		}),
		ui.label({
			text = C.tr("network.wifi.passwordHint"),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = C.layout.innerW() - T.padH * 2,
			maxLines = 2,
		}),
		ui.row({ width = C.layout.innerW() - T.padH * 2, gap = tokens.gap.row, align = "center" }, {
			ui.input({
				key = "net:wifi:password:" .. tostring(C.state.passNonce or 0),
				width = T.passwordW,
				controlSize = "sm",
				fontSize = tokens.font.small,
				password = true,
				value = "",
				placeholder = C.tr("network.wifi.passwordPlaceholder"),
				submitOnEnter = true,
				onChange = function(text: any)
					if type(C.onPasswordDraft) == "function" then C.onPasswordDraft(tostring(text or "")) end
				end,
				onSubmit = function(text: any) C.onPassword(tostring(text or "")) end,
			}),
			ui.button({
				key = "net:wifi:connect",
				text = C.tr("network.wifi.connect"),
				controlSize = "sm",
				variant = "secondary",
				onClick = function()
					local draft = C.state.passwordDraft
					C.onPassword(if type(draft) == "string" then draft else "")
				end,
			}),
			ui.button({
				key = "net:wifi:cancel",
				text = C.tr("network.wifi.cancel"),
				controlSize = "sm",
				variant = "ghost",
				onClick = function() C.onCancel() end,
			}),
		}),
	}, { key = "net:wifi:password-card", width = C.layout.innerW() })
end

local function wifiView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.network
	local children: { any } = {
		ui.row({ width = C.layout.innerW(), height = T.actionH, gap = tokens.gap.row, align = "center" }, {
			ui.label({
				text = C.tr("network.wifi.title"),
				fontSize = tokens.font.label,
				fontWeight = "bold",
				color = theme.text(),
				maxWidth = T.labelW,
				maxLines = 1,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.button({
				key = "net:wifi:scan",
				text = C.tr("network.wifi.scan"),
				controlSize = "sm",
				variant = "secondary",
				onClick = function() C.onScan() end,
			}),
		}),
	}
	local device = C.wifi.device
	if type(device) == "string" and device ~= "" then
		table.insert(children, ui.label({
			text = C.tr("network.wifi.device", { device = device }),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = C.layout.innerW(),
			maxLines = 1,
		}))
	end
	local selected = C.model.findNetwork(C.wifi.list, C.state.ssid)
	local activeSelected = selected ~= nil and selected.active == true
	local needsPassword = C.state.ssid ~= nil and not activeSelected
		and (selected == nil or not C.model.isOpen(selected.security))
	if needsPassword then
		table.insert(children, passwordView(C))
	end
	local rows: { any } = {}
	for _, net in ipairs(C.wifi.list) do table.insert(rows, wifiRow(C, net)) end
	local listH = C.layout.networkListH(needsPassword)
	if #rows == 0 then
		table.insert(rows, ui.label({
			text = C.tr("network.wifi.empty"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
		table.insert(children, ui.scroll({
			key = "net:wifi:list",
			width = C.layout.innerW(),
			height = listH,
			gap = tokens.space.hairline,
			align = "start",
		}, rows))
		return C.kit.section(C.tr("network.wifi.title"), children, { width = C.layout.innerW() })
	end
	local pageRows, pageNumber, pages = slicePage(C, rows, listH, C.state.wifiPage)
	table.insert(children, ui.scroll({
		key = "net:wifi:list",
		width = C.layout.innerW(),
		height = listH - tokens.umbriel.pagerH - tokens.gap.section,
		gap = tokens.space.hairline,
		align = "start",
	}, pageRows))
	table.insert(children, pager.row({
		tokens = tokens,
		theme = theme,
		tr = C.tr,
		width = C.layout.innerW(),
		height = tokens.umbriel.pagerH,
		page = pageNumber,
		pages = pages,
		keyPrefix = "net:wifi",
		onPage = C.onWifiPage,
	}))
	return C.kit.section(C.tr("network.wifi.title"), children, { width = C.layout.innerW() })
end

-- ── bluetooth ──────────────────────────────────────────────────────────────

local function btRow(C: any, device: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.network
	local selected = C.state.address == device.address
	local children: { any } = {
		ui.column({ width = T.nameW, gap = tokens.space.hairline, align = "start" }, {
			ui.label({
				text = device.name,
				fontSize = tokens.font.small,
				color = theme.text(),
				maxWidth = T.nameW,
				maxLines = 1,
			}),
			ui.label({
				text = device.address,
				fontSize = tokens.font.micro,
				color = theme.dim(),
				maxWidth = T.nameW,
				maxLines = 1,
			}),
		}),
	}
	local info = nil
	if type(C.bt.info) == "table" then info = C.bt.info[device.address] end
	local known = type(info) == "table"
	local connected = known and C.model.infoFlag(info, "Connected") == true
	local paired = known and C.model.infoFlag(info, "Paired") == true
	if connected then
		table.insert(children, chip(C, C.tr("network.bt.connected"), "ok", tokens.network.securityW))
	end
	table.insert(children, ui.spacer({ flexGrow = 1 }))
	if connected then
		table.insert(children, ui.button({
			key = "net:bt:disconnect:" .. device.address,
			text = C.tr("network.bt.disconnect"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onBtDisconnect(device.address) end,
		}))
	else
		table.insert(children, ui.button({
			key = "net:bt:connect:" .. device.address,
			text = C.tr("network.bt.connect"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onBtConnect(device.address) end,
		}))
	end
	if not connected and not (known and paired) then
		table.insert(children, ui.button({
			key = "net:bt:pair:" .. device.address,
			text = C.tr("network.bt.pair"),
			controlSize = "sm",
			variant = "ghost",
			onClick = function() C.onBtPair(device.address) end,
		}))
	end
	if not known or paired then
		table.insert(children, ui.button({
			key = "net:bt:forget:" .. device.address,
			text = C.tr("network.bt.forget"),
			controlSize = "sm",
			variant = "ghost",
			onClick = function() C.onBtForget(device.address) end,
		}))
	end
	return ui.row({
		key = "net:bt:row:" .. device.address,
		width = C.layout.innerW(),
		height = T.rowH,
		paddingH = T.padH,
		gap = tokens.gap.row,
		align = "center",
		fill = if selected then theme.alpha("surface_container_high", 0.7) else theme.alpha("surface_container", 0.25),
		radius = tokens.radius.sm,
		onClick = function() C.onBtSelect(device.address) end,
	}, children)
end

local function bluetoothView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.network
	local children: { any } = {
		ui.row({ width = C.layout.innerW(), height = T.actionH, gap = tokens.gap.row, align = "center" }, {
			ui.label({
				text = C.tr("network.bt.title"),
				fontSize = tokens.font.label,
				fontWeight = "bold",
				color = theme.text(),
				maxWidth = T.labelW,
				maxLines = 1,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.button({
				key = "net:bt:scan",
				text = C.tr("network.bt.scan"),
				controlSize = "sm",
				variant = "secondary",
				onClick = function() C.onBtScan() end,
			}),
		}),
	}
	local blocked = C.rfkill.blocked
	if type(blocked) == "table" then
		table.insert(children, ui.label({
			text = C.tr("network.bt.blocked", { id = tostring(blocked.id or "") }),
			fontSize = tokens.font.micro,
			color = theme.warn(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
	end
	local rows: { any } = {}
	for _, device in ipairs(C.bt.devices) do table.insert(rows, btRow(C, device)) end
	local listH = C.layout.networkListH(false)
	if #rows == 0 then
		table.insert(rows, ui.label({
			text = C.tr("network.bt.empty"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
		table.insert(children, ui.scroll({
			key = "net:bt:list",
			width = C.layout.innerW(),
			height = listH,
			gap = tokens.space.hairline,
			align = "start",
		}, rows))
		return C.kit.section(C.tr("network.bt.title"), children, { width = C.layout.innerW() })
	end
	local pageRows, pageNumber, pages = slicePage(C, rows, listH, C.state.btPage)
	table.insert(children, ui.scroll({
		key = "net:bt:list",
		width = C.layout.innerW(),
		height = listH - tokens.umbriel.pagerH - tokens.gap.section,
		gap = tokens.space.hairline,
		align = "start",
	}, pageRows))
	table.insert(children, pager.row({
		tokens = tokens,
		theme = theme,
		tr = C.tr,
		width = C.layout.innerW(),
		height = tokens.umbriel.pagerH,
		page = pageNumber,
		pages = pages,
		keyPrefix = "net:bt",
		onPage = C.onBtPage,
	}))
	return C.kit.section(C.tr("network.bt.title"), children, { width = C.layout.innerW() })
end

-- ── firewall ───────────────────────────────────────────────────────────────

-- La seccion del firewall es de SOLO LECTURA: el estado sale de
-- `systemctl is-active ufw` y de `/etc/ufw/ufw.conf` (que dice si queda
-- habilitado), y los cambios se abren en una terminal (el panel nunca corre
-- `ufw` ni `sudo`).
local function firewallView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.network
	local state = C.firewall.state
	local tone = "muted"
	if state == "active" then tone = "ok" end
	if state == "unknown" then tone = "warn" end
	local children: { any } = {
		ui.row({ width = C.layout.innerW(), height = T.actionH, gap = tokens.gap.row, align = "center" }, {
			ui.label({
				text = C.tr("network.firewall.title"),
				fontSize = tokens.font.label,
				fontWeight = "bold",
				color = theme.text(),
				maxWidth = T.labelW,
				maxLines = 1,
			}),
			ui.spacer({ flexGrow = 1 }),
			chip(C, C.tr("network.firewall.state." .. state), tone, T.securityW),
		}),
		ui.label({
			text = C.tr("network.firewall.note"),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = C.layout.innerW(),
			maxLines = 3,
		}),
	}
	-- `ENABLED=yes|no` de /etc/ufw/ufw.conf: si el firewall queda al
	-- arrancar. Sin el archivo no se dice nada (nil).
	if C.firewall.enabledAtBoot ~= nil then
		local bootTone = if C.firewall.enabledAtBoot then "ok" else "warn"
		table.insert(children, chip(C, C.tr("network.firewall.boot." .. (if C.firewall.enabledAtBoot then "yes" else "no")), bootTone, T.securityW))
	end
	local actions: { any } = {}
	for _, verb in ipairs(C.model.FIREWALL_VERBS) do
		table.insert(children, ui.button({
			key = "net:fw:" .. verb.id,
			text = C.tr(verb.titleKey),
			controlSize = "sm",
			variant = if verb.id == "status" then "ghost" else "secondary",
			tooltip = C.tr("network.firewall.terminalHint"),
			onClick = function() C.onFirewallTerminal(verb.id) end,
		}))
	end
	return C.kit.section(C.tr("network.firewall.title"), children, { width = C.layout.innerW() })
end

-- ── cuerpo ─────────────────────────────────────────────────────────────────

function M.body(C: any): any
	local tokens = C.tokens
	local data = C.data
	if type(data) ~= "table" or (data.status == "loading" and not C.state.hasData) then
		return stateView(C, C.tr("network.loading"), C.tr("network.loadingDesc"))
	end
	if data.status == "error" then
		return stateView(C, C.tr("network.error.title"), tostring(data.message or C.state.error or ""), true)
	end
	local children: { any } = {}
	if C.section == "wifi" then
		table.insert(children, wifiView(C))
	elseif C.section == "bluetooth" then
		table.insert(children, bluetoothView(C))
	else
		table.insert(children, firewallView(C))
	end
	return ui.scroll({
		key = "net:body",
		width = C.layout.innerW(),
		height = C.layout.bodyH(),
		gap = tokens.gap.section,
		align = "start",
	}, children)
end

return M
