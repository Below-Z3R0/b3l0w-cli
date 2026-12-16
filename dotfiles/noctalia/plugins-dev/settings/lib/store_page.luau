--!strict
-- Pagina de la tienda b3l0w (016): pestanas Apps / Plugins / Servicios /
-- Sistema, buscador en memoria, lista con nombre/version/estado y detalle con
-- Instalar / Desinstalar (confirmacion) y "Abrir en terminal" para lo que
-- necesita sudo.
--
-- Modulo sin host: `ui`, `theme`, `tokens`, `layout`, el traductor y el modelo
-- puro `store` llegan en `C`. El panel NUNCA lanza procesos (`pacman`, `docker`
-- ni `sudo`): cada accion publica un pedido y el service es el unico que llama
-- a `b3l0w settings catalog ...` con argv separado.

local M = {}

local pager = require("./umbriel/pager.luau")

local function chip(C: any, text: string, tone: string?, maxWidth: number?): any
	local tokens = C.tokens
	local theme = C.theme
	local color = theme.muted()
	if tone == "ok" then color = theme.ok()
	elseif tone == "warn" then color = theme.warn()
	elseif tone == "danger" then color = theme.danger()
	elseif tone == "accent" then color = theme.accent() end
	local width = maxWidth or C.tokens.store.pathW
	return ui.row({
		height = tokens.store.chipH,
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
	local width = C.layout.innerW()
	local children: { any } = {
		ui.glyph({ name = "apps", size = tokens.layout.iconSize, color = theme.muted() }),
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
			key = "st:retry",
			text = C.tr("store.retry"),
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
			key = "st:back",
			glyph = "arrow-left",
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("store.back"),
			onClick = function() C.onBack() end,
		}),
		ui.label({ text = C.tr("store.title"), fontSize = tokens.font.title, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
	}
	local count = C.store.count(C.list)
	if count == 1 then
		table.insert(children, chip(C, C.tr("store.countOne", { count = tostring(count) }), "accent"))
	else
		table.insert(children, chip(C, C.tr("store.count", { count = tostring(count) }), "accent"))
	end
	if C.state.busy == true then
		table.insert(children, chip(C, C.tr("store.running"), "warn", tokens.store.pathW))
	end
	if type(C.state.result) == "string" and C.state.result ~= "" then
		table.insert(children, chip(C, C.state.result, "ok", tokens.store.pathW))
	end
	table.insert(children, ui.spacer({ flexGrow = 1 }))
	if type(C.state.error) == "string" and C.state.error ~= "" then
		table.insert(children, chip(C, C.state.error, "danger", tokens.store.pathW))
	end
	table.insert(children, ui.button({
		key = "st:refresh",
		glyph = "refresh",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("store.refresh"),
		onClick = function() C.onRefresh() end,
	}))
	for _, action in ipairs(C.trailing or {}) do table.insert(children, action) end
	return ui.row({ height = C.layout.headerH, gap = tokens.space.sm, align = "center" }, children)
end

-- ── pestanas y buscador ────────────────────────────────────────────────────

local function tabsView(C: any): any
	local tokens = C.tokens
	local cells: { any } = {}
	for _, category in ipairs(C.store.CATEGORIES) do
		local active = C.category == category
		table.insert(cells, ui.button({
			key = "st:tab:" .. category,
			text = C.tr(C.store.tabKey(category)),
			controlSize = "sm",
			variant = if active then "secondary" else "ghost",
			onClick = function() C.onTab(category) end,
		}))
	end
	return ui.row({ height = tokens.store.tabsH, gap = tokens.gap.inline, align = "center" }, cells)
end

local function searchView(C: any): any
	local tokens = C.tokens
	local T = tokens.store
	local width = T.listW - T.padH * 2
	return ui.input({
		key = "st:search",
		width = width,
		controlSize = "sm",
		fontSize = tokens.font.small,
		value = C.state.query or "",
		placeholder = C.tr("store.search"),
		submitOnEnter = false,
		onChange = function(text: any) C.onSearch(tostring(text or "")) end,
		onSubmit = function(text: any) C.onSearch(tostring(text or "")) end,
	})
end

-- ── lista ──────────────────────────────────────────────────────────────────

local function listRow(C: any, item: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.store
	local selected = C.state.id == item.id
	local stateText = C.tr(C.store.stateKey(item))
	local stateTone = if item.installed then "ok" else "muted"
	local stateW = tokens.space.xxl * 3
	local versionW = tokens.space.xxl * 2
	local showUpdate = item.updateAvailable == true
	local showBehind = item.catalogBehind == true
	local hasFlag = showUpdate or showBehind
	local flagW = if hasFlag then tokens.space.xxl * 4 + tokens.space.sm else 0
	local nameW = T.listW - T.padH * 2 - stateW - versionW - flagW - tokens.space.sm * 2
	if nameW < 60 then nameW = 60 end
	local versionText = if item.version ~= "" then item.version else "—"
	if item.catalogVersion ~= "" and item.installedVersion ~= ""
		and item.catalogVersion ~= item.installedVersion then
		versionText = item.catalogVersion .. " / " .. item.installedVersion
	end
	local children: { any } = {
		ui.label({
			text = item.name,
			fontSize = tokens.font.small,
			color = if selected then theme.text() else theme.muted(),
			maxWidth = nameW,
			maxLines = 1,
		}),
		ui.label({
			text = versionText,
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = versionW,
			maxLines = 1,
			textAlign = "end",
		}),
	}
	if showUpdate then
		table.insert(children, chip(C, C.tr("store.chip.update"), "accent", flagW))
	elseif showBehind then
		table.insert(children, chip(C, C.tr("store.chip.catalogBehind"), "warn", flagW))
	end
	table.insert(children, chip(C, stateText, stateTone, stateW))
	return ui.row({
		key = "st:row:" .. item.id,
		width = T.listW,
		height = T.rowH,
		paddingH = T.padH,
		gap = tokens.space.sm,
		align = "center",
		fill = if selected then theme.alpha("surface_container_high", 0.7) else theme.alpha("surface_container", 0.25),
		radius = tokens.radius.sm,
		border = if selected then theme.alpha(theme.warnRole(), 0.35) else nil,
		borderWidth = if selected then 1 else nil,
		onClick = function() C.onSelect(item.id) end,
	}, children)
end

local function listView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.store
	local listH = C.layout.storeListH()
	local pagerH = tokens.umbriel.pagerH
	local contentH = listH - pagerH - T.gap
	if contentH < T.rowH then contentH = T.rowH end
	local perPage = math.floor((contentH + T.rowGap) / (T.rowH + T.rowGap))
	if perPage < 1 then perPage = 1 end
	local total = #C.list
	local pages = math.max(1, math.ceil(total / perPage))
	local pageNumber = pager.clamp(C.state.page or 1, pages)
	local first = (pageNumber - 1) * perPage + 1
	local last = math.min(total, first + perPage - 1)
	local rows: { any } = {}
	for index = first, last do
		local item = C.list[index]
		if item ~= nil then table.insert(rows, listRow(C, item)) end
	end
	local children: { any } = rows
	if total == 0 then
		local text = C.tr("store.empty")
		if type(C.state.query) == "string" and C.state.query ~= "" then text = C.tr("store.noResults") end
		children = {
			ui.label({
				text = text,
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = T.listW - T.padH * 2,
				maxLines = 4,
			}),
		}
	end
	return ui.column({ width = T.listW, height = C.layout.bodyH(), gap = T.gap, align = "start" }, {
		tabsView(C),
		searchView(C),
		ui.label({
			text = C.tr("store.list"),
			fontSize = tokens.font.micro,
			fontWeight = "bold",
			color = theme.muted(),
			height = T.headH,
			maxLines = 1,
		}),
		ui.scroll({ key = "st:list", width = T.listW, height = contentH, gap = T.rowGap }, children),
		pager.row({
			tokens = tokens,
			theme = theme,
			tr = C.tr,
			width = T.listW,
			height = pagerH,
			page = pageNumber,
			pages = pages,
			keyPrefix = "st",
			onPage = C.onListPage,
		}),
	})
end

-- ── detalle ────────────────────────────────────────────────────────────────

local function confirmView(C: any, item: any): any?
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.store
	local confirm = C.state.confirm
	if type(confirm) ~= "table" or confirm.id ~= item.id then return nil end
	local width = C.layout.storeDetailW()
	local key = if confirm.kind == "uninstall" then "store.uninstallAsk" else "store.installAsk"
	local children: { any } = {
		ui.label({
			text = C.tr(key, { name = item.name }),
			fontSize = tokens.font.small,
			color = theme.text(),
			maxWidth = width - T.pathW * 2 - T.padH * 2,
			maxLines = 2,
		}),
		ui.button({
			key = "st:confirm-action",
			text = C.tr("store.confirm"),
			controlSize = "sm",
			variant = "secondary",
			enabled = C.state.busy ~= true,
			onClick = function() C.onConfirmAction(item.id, tostring(confirm.kind or "install")) end,
		}),
		ui.button({
			key = "st:cancel",
			text = C.tr("store.cancel"),
			controlSize = "sm",
			variant = "ghost",
			onClick = function() C.onCancel() end,
		}),
	}
	return C.kit.toolbar(children, {
		key = "st:confirm",
		width = width,
		height = T.confirmH,
		paddingH = T.padH,
		fill = theme.alpha("surface_container_high", 0.6),
		radius = tokens.radius.sm,
		border = theme.alpha(C.theme.warnRole(), 0.35),
		borderWidth = 1,
	})
end

-- Acciones del detalle: Instalar / Desinstalar (con confirmacion) y "Abrir en
-- terminal" para lo que necesita sudo. La fila usa `kit.toolbar`.
local function actionsView(C: any, item: any): any
	local tokens = C.tokens
	local T = tokens.store
	local width = C.layout.storeDetailW()
	local busy = C.state.busy == true
	local children: { any } = {}
	if C.store.canInstall(item) then
		table.insert(children, ui.button({
			key = "st:install",
			text = C.tr("store.install"),
			controlSize = "sm",
			variant = "secondary",
			enabled = not busy,
			onClick = function() C.onConfirm("install", item.id) end,
		}))
	end
	if C.store.canUninstall(item) then
		table.insert(children, ui.button({
			key = "st:uninstall",
			text = C.tr("store.uninstall"),
			controlSize = "sm",
			variant = "secondary",
			enabled = not busy,
			onClick = function() C.onConfirm("uninstall", item.id) end,
		}))
	end
	if item.needsSudo then
		table.insert(children, ui.button({
			key = "st:terminal",
			text = C.tr("store.terminal"),
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("store.terminalHint"),
			enabled = not busy,
			onClick = function()
				local kind = if item.installed then "uninstall" else "install"
				C.onTerminal(item.id, kind)
			end,
		}))
	end
	table.insert(children, ui.spacer({ flexGrow = 1 }))
	return C.kit.toolbar(children, { key = "st:actions", width = width, height = T.buttonH })
end

local function metaView(C: any, item: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.store
	local width = C.layout.storeDetailW()
	local children: { any } = {
		ui.label({
			text = item.name,
			fontSize = tokens.font.label,
			fontWeight = "bold",
			color = theme.text(),
			maxWidth = T.pathW * 2,
			maxLines = 1,
		}),
	}
	-- El id es la identidad para instalar: si difiere del nombre se muestra.
	if item.id ~= item.name then
		table.insert(children, chip(C, item.id, "muted", T.pathW * 2))
	end
	local versionDiffers = item.catalogVersion ~= "" and item.installedVersion ~= ""
		and item.catalogVersion ~= item.installedVersion
	if versionDiffers then
		table.insert(children, chip(C, C.tr("store.versionCatalog", { version = item.catalogVersion }), "muted", T.pathW))
		table.insert(children, chip(C, C.tr("store.versionInstalled", { version = item.installedVersion }), "muted", T.pathW))
	elseif item.version ~= "" then
		table.insert(children, chip(C, C.tr("store.version", { version = item.version }), "muted", T.pathW))
	end
	if item.updateAvailable == true then
		table.insert(children, chip(C, C.tr("store.chip.update"), "accent", T.pathW))
	end
	if item.catalogBehind == true then
		table.insert(children, chip(C, C.tr("store.chip.catalogBehind"), "warn", T.pathW))
	end
	table.insert(children, chip(C, C.tr(C.store.stateKey(item)), if item.installed then "ok" else "muted"))
	if item.needsSudo then
		table.insert(children, chip(C, C.tr("store.needsSudo"), "warn", T.pathW))
	end
	return ui.row({ key = "st:meta", width = width, height = T.metaH, gap = tokens.space.sm, align = "center" }, children)
end

local function descriptionView(C: any, item: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.store
	local width = C.layout.storeDetailW()
	local desc = item.description
	if desc == "" then desc = C.tr("store.noDescription") end
	local children: { any } = {
		ui.label({
			text = C.tr("store.description"),
			fontSize = tokens.font.micro,
			fontWeight = "bold",
			color = theme.muted(),
			maxLines = 1,
		}),
		ui.label({
			text = desc,
			fontSize = tokens.font.small,
			color = theme.text(),
			maxWidth = width - T.padH * 2,
			maxLines = 5,
		}),
	}
	if item.needsSudo then
		table.insert(children, ui.label({
			text = C.tr("store.terminalHint"),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = width - T.padH * 2,
			maxLines = 2,
		}))
	end
	return C.kit.card(children, { key = "st:desc", width = width })
end

-- El detalle tecnico del item: repo, plugin_api, variantes, puertos o los
-- conteos de un perfil de sistema.
local function detailViewExtra(C: any, item: any): any?
	if type(item.detail) ~= "string" or item.detail == "" then return nil end
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.store
	local width = C.layout.storeDetailW()
	return C.kit.card({
		ui.label({
			text = C.tr("store.detail"),
			fontSize = tokens.font.micro,
			fontWeight = "bold",
			color = theme.muted(),
			maxLines = 1,
		}),
		ui.label({
			text = item.detail,
			fontSize = tokens.font.small,
			color = theme.text(),
			maxWidth = width - T.padH * 2,
			maxLines = 4,
		}),
	}, { key = "st:detail", width = width })
end

local function detailView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.store
	local width = C.layout.storeDetailW()
	local item = C.item
	if item == nil then
		return ui.column({ width = width, height = C.layout.bodyH(), gap = tokens.space.sm, align = "center", justify = "center" }, {
			ui.glyph({ name = "apps", size = tokens.layout.iconSize, color = theme.dim() }),
			ui.label({
				text = C.tr("store.pick"),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = width,
				maxLines = 2,
				textAlign = "center",
			}),
		})
	end
	local children: { any } = {}
	local confirm = confirmView(C, item)
	if confirm ~= nil then table.insert(children, confirm) end
	table.insert(children, actionsView(C, item))
	table.insert(children, metaView(C, item))
	table.insert(children, descriptionView(C, item))
	local extra = detailViewExtra(C, item)
	if extra ~= nil then table.insert(children, extra) end
	return ui.column({ key = "st:detail", width = width, height = C.layout.bodyH(), gap = T.gap, align = "start" }, children)
end

-- ── cuerpo ─────────────────────────────────────────────────────────────────

function M.body(C: any): any
	local tokens = C.tokens
	local data = C.data
	if type(data) ~= "table" or (data.status == "loading" and C.state.hasData ~= true) then
		return stateView(C, C.tr("store.loading"), C.tr("store.loadingDesc"))
	end
	-- H-03: la vista de error tambien se alcanza si un payload viejo publica
	-- `status="ready"` con mensaje de error y la lista vacia (caso real que
	-- ocultaba el fallo como "no hay nada").
	local errorMessage = tostring(data.message or data.error or "")
	if data.status == "error" then
		local text = errorMessage
		if text == "" then text = tostring(C.state.error or "") end
		return stateView(C, C.tr("store.error.title"), text, true)
	end
	if #(C.list or {}) == 0 and errorMessage ~= "" then
		return stateView(C, C.tr("store.error.title"), errorMessage, true)
	end
	return ui.row({ key = "st:body", width = C.layout.innerW(), height = C.layout.bodyH(), gap = tokens.store.gap, align = "start", justify = "start" }, {
		listView(C),
		detailView(C),
	})
end

return M
