--!strict
-- Ventana de actualizaciones (016): se dibuja como una ventana centrada
-- (`S.page == "updates"`, `S.upd.open == true`) sobre la pagina desde la que se
-- abrio (tienda o home). Cuatro vistas: disponibles (`check`), estado
-- (`status`), diagnostico (`doctor`) y canal (`channel`, con cambio
-- confirmado).
--
-- Modulo sin host: `ui`, `theme`, `tokens`, `layout`, el traductor y el modelo
-- puro `updates` llegan en `C`. El panel no ejecuta el upgrade: publica
-- `update-check` con `upgrade = true` y el service abre la terminal.

local M = {}

local pager = require("./umbriel/pager.luau")

M.SECTIONS = { "check", "status", "doctor", "channel" }

local SECTION_KEY = {
	check = "updates.tab.check",
	status = "updates.tab.status",
	doctor = "updates.tab.doctor",
	channel = "updates.tab.channel",
}

local function chip(C: any, text: string, tone: string?, maxWidth: number?): any
	local tokens = C.tokens
	local theme = C.theme
	local color = theme.muted()
	if tone == "ok" then color = theme.ok()
	elseif tone == "warn" then color = theme.warn()
	elseif tone == "danger" then color = theme.danger()
	elseif tone == "accent" then color = theme.accent() end
	local width = maxWidth or C.tokens.updates.valueW
	return ui.row({
		height = tokens.updates.chipH,
		paddingH = tokens.space.sm,
		align = "center",
		fill = theme.alpha("surface_container_high", 0.6),
		radius = tokens.radius.pill,
		tooltip = text,
	}, {
		ui.label({ text = text, fontSize = tokens.font.micro, color = color, maxWidth = width, maxLines = 1 }),
	})
end

local function stateView(C: any, title: string, desc: string?, retry: boolean?): any
	local tokens = C.tokens
	local theme = C.theme
	local width = tokens.updates.cardW
	local children: { any } = {
		ui.glyph({ name = "refresh", size = tokens.layout.iconSize, color = theme.muted() }),
		ui.label({ text = title, fontSize = tokens.font.label, fontWeight = "bold", color = theme.text(), maxWidth = width, maxLines = 2, textAlign = "center" }),
	}
	if desc ~= nil and desc ~= "" then
		table.insert(children, ui.label({
			text = desc,
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = width,
			maxLines = 3,
			textAlign = "center",
		}))
	end
	if retry then
		table.insert(children, ui.button({
			key = "up:retry",
			text = C.tr("updates.retry"),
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

-- ── cabecera ───────────────────────────────────────────────────────────────

function M.header(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local children: { any } = {
		ui.button({
			key = "up:back",
			glyph = "arrow-left",
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("updates.close"),
			onClick = function() C.onBack() end,
		}),
		ui.label({ text = C.tr("updates.title"), fontSize = tokens.font.title, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
	}
	local sectionKey = SECTION_KEY[C.state.section] or SECTION_KEY.check
	table.insert(children, chip(C, C.tr(sectionKey), "accent", tokens.updates.labelW))
	if C.state.busy == true then
		table.insert(children, chip(C, C.tr("updates.running"), "warn"))
	end
	table.insert(children, ui.spacer({ flexGrow = 1 }))
	if type(C.state.error) == "string" and C.state.error ~= "" then
		table.insert(children, chip(C, C.state.error, "danger"))
	end
	table.insert(children, ui.button({
		key = "up:refresh",
		glyph = "refresh",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("updates.refresh"),
		onClick = function() C.onRefresh() end,
	}))
	for _, action in ipairs(C.trailing or {}) do table.insert(children, action) end
	return ui.row({ height = C.layout.headerH, gap = tokens.space.sm, align = "center" }, children)
end

-- ── pestanas de seccion ────────────────────────────────────────────────────

local function tabsView(C: any): any
	local tokens = C.tokens
	local cells: { any } = {}
	for _, section in ipairs(M.SECTIONS) do
		local active = C.state.section == section
		table.insert(cells, ui.button({
			key = "up:tab:" .. section,
			text = C.tr(SECTION_KEY[section]),
			controlSize = "sm",
			variant = if active then "secondary" else "ghost",
			onClick = function() C.onSection(section) end,
		}))
	end
	return ui.row({ height = tokens.store.tabsH, gap = tokens.gap.inline, align = "center" }, cells)
end

-- ── vistas ─────────────────────────────────────────────────────────────────

local function row(C: any, key: string, children: { any }): any
	return ui.row({
		key = key,
		width = C.tokens.updates.cardW - C.tokens.updates.padH * 2,
		height = C.tokens.updates.rowH,
		gap = C.tokens.space.sm,
		align = "center",
	}, children)
end

local function checkView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local U = tokens.updates
	local parsed = C.updates.check(C.data and C.data.check)
	local children: { any } = {}
	if parsed.count == 0 then
		table.insert(children, ui.label({
			key = "up:check:none",
			text = C.tr("updates.check.none"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = U.cardW - U.padH * 2,
			maxLines = 2,
		}))
		return children
	end
	for _, item in ipairs(parsed.items) do
		local summary = item.name
		if item.count ~= nil and item.count > 0 then
			summary = item.name .. " · " .. C.tr("updates.item.count", { count = tostring(item.count) })
		elseif item.current ~= "" and item.target ~= "" then
			summary = item.name .. "  " .. item.current .. " → " .. item.target
		elseif item.target ~= "" then
			summary = item.name .. "  → " .. item.target
		elseif item.current ~= "" then
			summary = item.name .. "  " .. item.current
		end
		local rowChildren: { any } = {
			ui.glyph({ name = "arrow-up-circle", size = tokens.font.label, color = theme.accent() }),
		}
		local kindText = ""
		if type(item.kind) == "string" and item.kind ~= "" then
			local key = "updates.kind." .. item.kind
			local text = C.tr(key)
			if text == nil or text == "" or text == key then text = item.kind end
			kindText = tostring(text)
			table.insert(rowChildren, chip(C, kindText, "muted", U.labelW * 0.5))
		end
		local summaryW = U.cardW - U.padH * 2 - tokens.font.label - tokens.space.sm
		if kindText ~= "" then summaryW -= U.labelW * 0.5 + tokens.space.sm end
		table.insert(rowChildren, ui.label({
			text = summary,
			fontSize = tokens.font.small,
			color = theme.text(),
			maxWidth = summaryW,
			maxLines = 1,
		}))
		table.insert(children, row(C, "up:row:" .. item.name, rowChildren))
	end
	return children
end

local function statusView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local U = tokens.updates
	local rows = C.updates.statusRows(C.data and C.data.statusInfo)
	local children: { any } = {}
	for _, entry in ipairs(rows) do
		local labelText = C.tr(entry.label)
		if labelText == nil or labelText == "" or labelText == entry.label then labelText = entry.label end
		local valueText = entry.value
		if type(entry.valueKey) == "string" and entry.valueKey ~= "" then
			valueText = C.tr(entry.valueKey, entry.args)
		end
		table.insert(children, row(C, "up:status:" .. tostring(entry.key or entry.label), {
			ui.label({
				key = "up:status-label:" .. tostring(entry.key or entry.label),
				text = labelText,
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = U.labelW,
				maxLines = 1,
			}),
			ui.label({
				key = "up:status-value:" .. tostring(entry.key or entry.label),
				text = valueText,
				fontSize = tokens.font.small,
				color = theme.text(),
				maxWidth = U.valueW,
				maxLines = 1,
			}),
		}))
	end
	if #rows == 0 then
		table.insert(children, ui.label({
			key = "up:status:none",
			text = C.tr("updates.status.empty"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = U.cardW - U.padH * 2,
			maxLines = 2,
		}))
	end
	return children
end

local function doctorView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local U = tokens.updates
	local parsed = C.updates.doctor(C.data and C.data.doctor)
	local children: { any } = {}
	if #parsed.checks == 0 then
		table.insert(children, ui.label({
			key = "up:doctor:none",
			text = C.tr("updates.doctor.empty"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = U.cardW - U.padH * 2,
			maxLines = 2,
		}))
		return children
	end
	for index, check in ipairs(parsed.checks) do
		local warn = check.warn == true or check.level == "warn" or check.level == "warning"
		local glyph = if warn then "alert-triangle" elseif check.ok then "circle-check" else "circle-x"
		local color = if warn then theme.warn() elseif check.ok then theme.ok() else theme.danger()
		local textColor = if warn then theme.warn() elseif check.ok then theme.text() else theme.danger()
		local text = check.name
		if check.detail ~= "" then text = text .. " — " .. check.detail end
		table.insert(children, row(C, "up:doctor:" .. tostring(index) .. ":" .. check.name, {
			ui.glyph({ name = glyph, size = tokens.font.label, color = color }),
			ui.label({
				text = text,
				fontSize = tokens.font.small,
				color = textColor,
				maxWidth = U.cardW - U.padH * 2 - tokens.font.label - tokens.space.sm,
				maxLines = 1,
			}),
		}))
	end
	return children
end

local function pagedRows(C: any, nodes: { any }, listH: number, pagerH: number): any
	local tokens = C.tokens
	local U = tokens.updates
	local contentH = listH - pagerH - U.rowGap
	if contentH < U.rowH then contentH = U.rowH end
	local perPage = math.floor((contentH + U.rowGap) / (U.rowH + U.rowGap))
	if perPage < 1 then perPage = 1 end
	local pages = math.max(1, math.ceil(#nodes / perPage))
	local page = pager.clamp(C.state.page or 1, pages)
	local first = (page - 1) * perPage + 1
	local last = math.min(#nodes, first + perPage - 1)
	local slice: { any } = {}
	for index = first, last do
		local node = nodes[index]
		if node ~= nil then table.insert(slice, node) end
	end
	return ui.column({ width = U.cardW - U.padH * 2, height = listH, gap = U.rowGap, align = "start" }, {
		ui.scroll({ key = "up:list", width = U.cardW - U.padH * 2, height = contentH, gap = U.rowGap }, slice),
		pager.row({
			tokens = tokens,
			theme = C.theme,
			tr = C.tr,
			width = U.cardW - U.padH * 2,
			height = pagerH,
			page = page,
			pages = pages,
			keyPrefix = "up",
			onPage = C.onPage,
		}),
	})
end

local function confirmView(C: any): any?
	local tokens = C.tokens
	local theme = C.theme
	local U = tokens.updates
	local confirm = C.state.confirm
	if type(confirm) ~= "table" or confirm.kind ~= "channel" then return nil end
	local target = tostring(confirm.channel or "")
	local children: { any } = {
		ui.label({
			text = C.tr("updates.channelAsk", { channel = target }),
			fontSize = tokens.font.small,
			color = theme.text(),
			maxWidth = U.cardW - U.padH * 2 - U.labelW * 2,
			maxLines = 2,
		}),
		ui.button({
			key = "up:channel-confirm",
			text = C.tr("updates.channelConfirm"),
			controlSize = "sm",
			variant = "secondary",
			enabled = C.state.busy ~= true,
			onClick = function() C.onChannelConfirm(target) end,
		}),
		ui.button({
			key = "up:channel-cancel",
			text = C.tr("updates.cancel"),
			controlSize = "sm",
			variant = "ghost",
			onClick = function() C.onChannelCancel() end,
		}),
	}
	return C.kit.toolbar(children, {
		key = "up:confirm",
		width = U.cardW - U.padH * 2,
		height = U.confirmH,
		paddingH = U.padH,
		fill = theme.alpha("surface_container_high", 0.6),
		radius = tokens.radius.sm,
		border = theme.alpha(C.theme.warnRole(), 0.35),
		borderWidth = 1,
	})
end

local function channelView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local U = tokens.updates
	local current = C.updates.channelOf(C.data and (C.data.channelResult or C.data.statusInfo))
	if current == "" then current = C.updates.channelOf(C.data and C.data.channel) end
	local children: { any } = {
		row(C, "up:channel:current", {
			ui.label({ text = C.tr("updates.channel.current"), fontSize = tokens.font.small, color = theme.muted(), maxWidth = U.labelW, maxLines = 1 }),
			chip(C, if current == "" then C.tr("updates.channel.unknown") else current, if current == "" then "muted" else "accent", U.valueW),
		}),
		ui.row({ height = U.buttonH, gap = tokens.gap.inline, align = "center" }, {
			ui.button({
				key = "up:channel:stable",
				text = C.tr("updates.channelStable"),
				controlSize = "sm",
				variant = if current == "stable" then "secondary" else "ghost",
				enabled = C.state.busy ~= true,
				onClick = function() C.onChannelAsk("stable") end,
			}),
			ui.button({
				key = "up:channel:edge",
				text = C.tr("updates.channelEdge"),
				controlSize = "sm",
				variant = if current == "edge" then "secondary" else "ghost",
				enabled = C.state.busy ~= true,
				onClick = function() C.onChannelAsk("edge") end,
			}),
		}),
	}
	return ui.column({ gap = U.gap, align = "start" }, children)
end

local function sectionContent(C: any, listH: number, pagerH: number): any
	local section = C.state.section
	if section == "status" then return pagedRows(C, statusView(C), listH, pagerH) end
	if section == "doctor" then return pagedRows(C, doctorView(C), listH, pagerH) end
	if section == "channel" then return channelView(C) end
	return pagedRows(C, checkView(C), listH, pagerH)
end

local function actionsView(C: any): any
	local tokens = C.tokens
	local U = tokens.updates
	local width = U.cardW - U.padH * 2
	local section = C.state.section
	local children: { any } = {}
	if section == "check" then
		local parsedCheck = C.updates.check(C.data and C.data.check)
		local hasUpdates = parsedCheck.count > 0
		table.insert(children, ui.button({
			key = "up:upgrade",
			text = C.tr("updates.upgrade"),
			controlSize = "sm",
			variant = "secondary",
			enabled = hasUpdates,
			tooltip = if hasUpdates then C.tr("updates.upgradeHint") else C.tr("updates.upgradeNone"),
			onClick = function() C.onUpgrade() end,
		}))
	end
	table.insert(children, ui.spacer({ flexGrow = 1 }))
	table.insert(children, ui.label({
		text = C.tr("updates.hint"),
		fontSize = tokens.font.micro,
		color = C.theme.dim(),
		maxWidth = width - U.labelW * 2,
		maxLines = 1,
	}))
	return C.kit.toolbar(children, { key = "up:actions", width = width, height = U.buttonH })
end

-- ── cuerpo ─────────────────────────────────────────────────────────────────

function M.body(C: any): any
	local tokens = C.tokens
	local U = tokens.updates
	local data = C.data
	if type(data) ~= "table" or (data.status == "loading" and C.state.busy == true) then
		return stateView(C, C.tr("updates.loading"), C.tr("updates.loadingDesc"))
	end
	if data.status == "error" then
		return stateView(C, C.tr("updates.error.title"), tostring(data.message or C.state.error or ""), true)
	end
	local headChildren: { any } = { tabsView(C) }
	local parsedCheck = C.updates.check(data.check)
	if C.state.section == "check" then
		table.insert(headChildren, chip(C, C.tr("updates.availableCount", { count = tostring(parsedCheck.count) }), if parsedCheck.count > 0 then "warn" else "ok", U.labelW))
	end
	if C.state.section == "doctor" then
		local parsedDoctor = C.updates.doctor(data.doctor)
		local tone = if parsedDoctor.allOk then "ok" elseif parsedDoctor.failCount > 0 then "danger" else "warn"
		table.insert(headChildren, chip(C, C.tr("updates.doctor.summary", { ok = tostring(parsedDoctor.okCount), fail = tostring(parsedDoctor.failCount) }), tone, U.labelW))
	end
	local children: { any } = { ui.row({ height = U.headH, gap = tokens.space.sm, align = "center" }, headChildren) }
	local confirm = confirmView(C)
	if confirm ~= nil then table.insert(children, confirm) end
	local listH = C.layout.updatesListH()
	local pagerH = tokens.umbriel.pagerH
	table.insert(children, sectionContent(C, listH, pagerH))
	table.insert(children, actionsView(C))
	return ui.column({ width = C.layout.innerW(), height = C.layout.bodyH(), gap = tokens.space.sm, align = "center", justify = "center" }, {
		C.kit.card(children, { key = "up:window", width = U.cardW }),
	})
end

return M
