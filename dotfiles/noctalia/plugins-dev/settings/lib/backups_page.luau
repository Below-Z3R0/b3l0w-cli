--!strict
-- Pagina de Backups (B6): historial del backend, detalle de un backup y
-- restore con confirmacion.
--
-- Modulo sin host: `ui`, `theme`, `tokens`, `layout`, el traductor y el modulo
-- puro `backups` llegan en `C`. No escribe ni lanza nada: cada accion delega
-- en los callbacks de `C` y el service es el unico que llama al backend.
--
-- El restore NO es reversible por si mismo: el backend B6 guarda un
-- `pre_backup` antes de escribir, y la pagina lo muestra con el hint para
-- volver a Backups y deshacer.

local pager = require("./umbriel/pager.luau")

local M = {}

local function chip(C: any, text: string, tone: string?, maxWidth: number?): any
	local tokens = C.tokens
	local theme = C.theme
	local color = theme.muted()
	if tone == "ok" then color = theme.ok()
	elseif tone == "warn" then color = theme.warn()
	elseif tone == "danger" then color = theme.danger()
	elseif tone == "accent" then color = theme.accent() end
	local width = maxWidth or C.tokens.backups.pathW
	return ui.row({
		height = C.tokens.backups.chipH,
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
		ui.glyph({ name = "alert-circle", size = tokens.layout.iconSize, color = theme.muted() }),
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
			key = "bk:retry",
			text = C.tr("backups.retry"),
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
			key = "bk:back",
			glyph = "arrow-left",
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("backups.back"),
			onClick = function() C.onBack() end,
		}),
		ui.label({ text = C.tr("backups.title"), fontSize = tokens.font.title, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
	}
	local count = C.backups.count(C.list)
	table.insert(children, chip(C, C.tr(C.backups.countKey(count), { count = tostring(count) }), "accent"))
	table.insert(children, ui.spacer({ flexGrow = 1 }))
	if type(C.state.error) == "string" and C.state.error ~= "" then
		table.insert(children, chip(C, C.state.error, "danger", tokens.backups.pathW))
	end
	table.insert(children, ui.button({
		key = "bk:refresh",
		glyph = "refresh",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("backups.refresh"),
		onClick = function() C.onRefresh() end,
	}))
	for _, action in ipairs(C.trailing or {}) do table.insert(children, action) end
	return ui.row({ height = C.layout.headerH, gap = tokens.space.sm, align = "center" }, children)
end

-- ── lista ──────────────────────────────────────────────────────────────────

local function listRow(C: any, entry: any): any
	local tokens = C.tokens
	local theme = C.theme
	local B = tokens.backups
	local selected = C.state.id == entry.id
	local stamp = C.backups.formatDate(entry.createdAt)
	local dateW = B.dateW
	local idW = B.listW - B.padH * 2 - dateW - tokens.space.sm
	if idW < 60 then idW = 60 end
	return ui.row({
		key = "bk:row:" .. entry.id,
		width = B.listW,
		height = B.rowH,
		paddingH = B.padH,
		gap = tokens.space.sm,
		align = "center",
		fill = if selected then theme.alpha("surface_container_high", 0.7) else theme.alpha("surface_container", 0.25),
		radius = tokens.radius.sm,
		border = if selected then theme.alpha(theme.warnRole(), 0.35) else nil,
		borderWidth = if selected then 1 else nil,
		tooltip = entry.id,
		onClick = function() C.onSelect(entry.id) end,
	}, {
		ui.label({
			text = entry.id,
			fontSize = tokens.font.small,
			color = if selected then theme.text() else theme.muted(),
			maxWidth = idW,
			maxLines = 1,
		}),
		ui.label({
			text = stamp,
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = dateW,
			maxLines = 1,
			textAlign = "end",
		}),
	})
end

local function listView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local B = tokens.backups
	local rows: { any } = {}
	for _, entry in ipairs(C.list) do table.insert(rows, listRow(C, entry)) end
	local pagerH = tokens.umbriel.pagerH
	local fullH = C.layout.backupsListH()
	local contentH = fullH - pagerH - B.gap
	if contentH < B.rowH then contentH = B.rowH end
	local perPage = math.floor((contentH + B.rowGap) / (B.rowH + B.rowGap))
	if perPage < 1 then perPage = 1 end
	local total = #rows
	local pages = math.max(1, math.ceil(total / perPage))
	local pageNumber = pager.clamp(C.state.listPage or 1, pages)
	local first = (pageNumber - 1) * perPage + 1
	local last = math.min(total, first + perPage - 1)
	local pageRows: { any } = {}
	for index = first, last do
		local row = rows[index]
		if row ~= nil then table.insert(pageRows, row) end
	end
	local children: { any } = pageRows
	if total == 0 then
		children = {
			ui.label({
				text = C.tr("backups.empty"),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = B.listW - B.padH * 2,
				maxLines = 4,
			}),
		}
	end
	return ui.column({ width = B.listW, height = C.layout.bodyH(), gap = B.gap, align = "start" }, {
		ui.label({
			text = C.tr("backups.list"),
			fontSize = tokens.font.micro,
			fontWeight = "bold",
			color = theme.muted(),
			height = B.headH,
			maxLines = 1,
		}),
		ui.scroll({ key = "bk:list", width = B.listW, height = contentH, gap = B.rowGap }, children),
		pager.row({
			tokens = tokens,
			theme = theme,
			tr = C.tr,
			width = B.listW,
			height = pagerH,
			page = pageNumber,
			pages = pages,
			keyPrefix = "bk:list",
			onPage = C.onListPage,
		}),
	})
end

-- ── detalle ────────────────────────────────────────────────────────────────

-- Fila de metadatos: id, fecha y cuantos archivos y destinos guarda.
local function metaView(C: any, entry: any): any
	local tokens = C.tokens
	local theme = C.theme
	local B = tokens.backups
	local width = C.layout.backupsDetailW()
	local stamp = C.backups.formatDate(entry.createdAt)
	local children: { any } = {
		ui.label({
			text = entry.id,
			fontSize = tokens.font.label,
			fontWeight = "bold",
			color = theme.text(),
			maxWidth = B.pathW,
			maxLines = 1,
		}),
	}
	if stamp ~= "" then
		table.insert(children, chip(C, stamp, "muted", B.dateW + tokens.space.xl))
	end
	local filesKey = if #entry.files == 1 then "backups.filesOne" else "backups.files"
	table.insert(children, chip(C, C.tr(filesKey, { count = tostring(#entry.files) }), "muted", B.pathW))
	if #entry.targets > 0 then
		local targetsKey = if #entry.targets == 1 then "backups.targetsOne" else "backups.targets"
		table.insert(children, chip(C, C.tr(targetsKey, { count = tostring(#entry.targets) }), "muted", B.pathW))
	end
	return ui.row({ key = "bk:meta", width = width, height = B.metaH, gap = tokens.space.sm, align = "center" }, children)
end

-- Archivos y destinos del backup: el usuario tiene que saber que va a
-- pisar antes de confirmar.
local function filesView(C: any, entry: any): any
	local tokens = C.tokens
	local theme = C.theme
	local B = tokens.backups
	local width = C.layout.backupsDetailW()
	local rows: { any } = {}
	local maxRows = 6
	local hidden = 0
	local function addRow(row: any)
		if #rows >= maxRows then
			hidden += 1
			return
		end
		table.insert(rows, row)
	end
	for _, name in ipairs(entry.files) do
		addRow(ui.label({
			text = name,
			fontSize = tokens.font.micro,
			color = theme.text(),
			maxWidth = width - B.padH * 2,
			maxLines = 1,
		}))
	end
	for _, target in ipairs(entry.targets) do
		addRow(ui.label({
			text = target,
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = width - B.padH * 2,
			maxLines = 1,
		}))
	end
	if hidden > 0 then
		table.insert(rows, ui.label({
			key = "bk:files-more",
			text = C.tr("backups.filesMore", { count = tostring(hidden) }),
			fontSize = tokens.font.micro,
			color = theme.muted(),
			maxWidth = width - B.padH * 2,
			maxLines = 1,
		}))
	end
	if #rows == 0 then
		table.insert(rows, ui.label({
			text = C.tr("backups.noFiles"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = width - B.padH * 2,
			maxLines = 2,
		}))
	end
	return C.kit.card({
		ui.label({
			text = C.tr("backups.filesTitle"),
			fontSize = tokens.font.micro,
			fontWeight = "bold",
			color = theme.muted(),
			maxLines = 1,
		}),
		ui.scroll({ key = "bk:files", width = width - B.padH * 2, height = C.layout.backupsFilesH(), gap = tokens.space.xxs }, rows),
	}, { key = "bk:files-card", width = width })
end

-- Fila de confirmacion: el restore pisa archivos, asi que se avisa que se
-- guarda un backup del estado actual y se pide un segundo click.
local function confirmView(C: any): any?
	local tokens = C.tokens
	local theme = C.theme
	local kit = C.kit
	local B = tokens.backups
	if C.state.confirm ~= true then return nil end
	local width = C.layout.backupsDetailW()
	local children: { any } = {
		ui.label({
			text = C.tr("backups.restoreAsk"),
			fontSize = tokens.font.small,
			color = theme.text(),
			maxWidth = width - B.pathW - B.padH * 2,
			maxLines = 2,
		}),
		ui.button({
			key = "bk:restore-confirm",
			text = C.tr("backups.restoreConfirm"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onRestore() end,
		}),
		ui.button({
			key = "bk:cancel",
			text = C.tr("backups.cancel"),
			controlSize = "sm",
			variant = "ghost",
			onClick = function() C.onCancel() end,
		}),
	}
	return kit.toolbar(children, {
		key = "bk:confirm",
		width = width,
		height = B.confirmH,
		paddingH = B.padH,
		fill = theme.alpha("surface_container_high", 0.6),
		radius = tokens.radius.sm,
		border = theme.alpha(theme.warnRole(), 0.35),
		borderWidth = 1,
	})
end

-- Resultado del restore: que se restauro y cual es el backup previo (el
-- `pre_backup` del backend), con el hint para volver y deshacer.
local function resultView(C: any): any?
	local tokens = C.tokens
	local theme = C.theme
	local B = tokens.backups
	local result = C.result
	if type(result) ~= "table" then return nil end
	local width = C.layout.backupsDetailW()
	local children: { any } = {
		ui.label({
			text = C.tr("backups.restored", { id = tostring(result.id or "") }),
			fontSize = tokens.font.label,
			fontWeight = "bold",
			color = theme.ok(),
			maxWidth = width - B.padH * 2,
			maxLines = 1,
		}),
	}
	local pre = result.preBackup
	if type(pre) == "string" and pre ~= "" then
		table.insert(children, ui.label({
			text = C.tr("backups.preBackup", { id = pre }),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = width - B.padH * 2,
			maxLines = 1,
		}))
		table.insert(children, ui.label({
			text = C.tr("backups.undoHint"),
			fontSize = tokens.font.small,
			color = theme.dim(),
			maxWidth = width - B.padH * 2,
			maxLines = 2,
		}))
	end
	return C.kit.card(children, { key = "bk:result", width = width })
end

-- Acciones del detalle: restaurar. Un solo boton: la confirmacion vive en la
-- fila de arriba.
local function actionsView(C: any, entry: any): any
	local kit = C.kit
	local B = C.tokens.backups
	local width = C.layout.backupsDetailW()
	return kit.toolbar({
		ui.button({
			key = "bk:restore",
			text = C.tr("backups.restore"),
			controlSize = "sm",
			variant = "secondary",
			enabled = C.state.busy ~= true and entry ~= nil,
			onClick = function() C.onConfirm() end,
		}),
		ui.spacer({ flexGrow = 1 }),
	}, { key = "bk:actions", width = width, height = B.buttonH })
end

local function detailView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local B = tokens.backups
	local width = C.layout.backupsDetailW()
	if C.entry == nil then
		return ui.column({ width = width, height = C.layout.bodyH(), gap = tokens.space.sm, align = "center", justify = "center" }, {
			ui.glyph({ name = "archive", size = tokens.layout.iconSize, color = theme.dim() }),
			ui.label({
				text = C.tr("backups.pick"),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = width,
				maxLines = 2,
				textAlign = "center",
			}),
		})
	end
	local children: { any } = {}
	local confirm = confirmView(C)
	if confirm ~= nil then table.insert(children, confirm) end
	local result = resultView(C)
	if result ~= nil then table.insert(children, result) end
	table.insert(children, actionsView(C, C.entry))
	table.insert(children, metaView(C, C.entry))
	table.insert(children, filesView(C, C.entry))
	return ui.column({ key = "bk:detail", width = width, height = C.layout.bodyH(), gap = B.gap, align = "start" }, children)
end

-- ── cuerpo ─────────────────────────────────────────────────────────────────

function M.body(C: any): any
	local tokens = C.tokens
	local data = C.data
	if type(data) ~= "table" or (data.status == "loading" and C.state.hasList ~= true) then
		return stateView(C, C.tr("backups.loading"), C.tr("backups.loadingDesc"))
	end
	if data.status == "error" then
		return stateView(C, C.tr("backups.error.title"), tostring(data.message or C.state.error or ""), true)
	end
	return ui.row({ key = "bk:body", width = C.layout.innerW(), height = C.layout.bodyH(), gap = tokens.backups.gap, align = "start", justify = "start" }, {
		listView(C),
		detailView(C),
	})
end

return M
