--!strict
-- Pagina de presets de Noctalia (B5): lista shipped/usuario, detalle con el
-- diff contra el state actual, aplicar (reemplazar o mantener overrides),
-- guardar la config actual como preset propio y borrar los del usuario.
--
-- Modulo sin host para los datos: `ui`, `theme`, `tokens`, `layout`, el
-- traductor y el modulo puro `presets` llegan en `C`. No escribe ni lanza nada:
-- cada accion delega en los callbacks de `C` y el service es el unico que llama
-- al backend. Las filas de acciones salen de las primitivas de `./ui.luau`
-- (`C.kit.toolbar`/`C.kit.actions`), no de un `ui.row` con gap propio.
--
-- Un preset SHIPPED es inmutable: se puede aplicar, nunca borrar (el backend
-- responde conflicto y aca ni se ofrece el boton).

local pager = require("./umbriel/pager.luau")

local M = {}

local function label(C: any, key: string, fallback: string): string
	local text = C.tr(key)
	if text == nil or text == "" or text == key then return fallback end
	return text
end

local function chip(C: any, text: string, tone: string?, maxWidth: number?): any
	local tokens = C.tokens
	local theme = C.theme
	local color = theme.muted()
	if tone == "ok" then color = theme.ok()
	elseif tone == "warn" then color = theme.warn()
	elseif tone == "danger" then color = theme.danger()
	elseif tone == "accent" then color = theme.accent() end
	local width = maxWidth or tokens.presets.pathW
	return ui.row({
		height = tokens.presets.chipH,
		paddingH = tokens.space.sm,
		align = "center",
		fill = theme.alpha("surface_container_high", 0.6),
		radius = tokens.radius.pill,
		tooltip = text,
	}, {
		ui.label({ text = text, fontSize = tokens.font.micro, color = color, maxWidth = width, maxLines = 1 }),
	})
end

-- Fecha corta y local. `os.date` puede no estar en un stub de tests: sin
-- fecha se muestra el id a secas, no un numero crudo de epoch.
local function whenText(seconds: any): string
	local value = tonumber(seconds) or 0
	if value <= 0 then return "" end
	local ok, text = pcall(function() return os.date("%Y-%m-%d %H:%M", value) end)
	if ok and type(text) == "string" then return text end
	return ""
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
			key = "pr:retry",
			text = C.tr("presets.retry"),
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

-- Volver, titulo y contadores. Los avisos del backend (aplicado, error) viven
-- aca y no en el detalle: se ven aunque el usuario cambie de preset.
function M.header(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local children: { any } = {
		ui.button({
			key = "pr:back",
			glyph = "arrow-left",
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("presets.back"),
			onClick = function() C.onBack() end,
		}),
		ui.label({ text = C.tr("presets.title"), fontSize = tokens.font.title, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
	}
	local count = C.presets.count(C.list)
	if count == 1 then
		table.insert(children, chip(C, C.tr("presets.countOne", { count = tostring(count) }), "accent"))
	else
		table.insert(children, chip(C, C.tr("presets.count", { count = tostring(count) }), "accent"))
	end
	if C.state.applied ~= nil then
		local applied = C.state.applied
		local text = C.tr("presets.applied", { id = tostring(applied.id or "") })
		if applied.overridesKept == true then text = C.tr("presets.appliedOverrides", { id = tostring(applied.id or "") }) end
		table.insert(children, chip(C, text, "ok", tokens.presets.valueW))
	end
	if type(C.state.error) == "string" and C.state.error ~= "" then
		table.insert(children, chip(C, C.state.error, "danger", tokens.presets.valueW))
	end
	table.insert(children, ui.spacer({ flexGrow = 1 }))
	table.insert(children, ui.button({
		key = "pr:refresh",
		glyph = "refresh",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("presets.refresh"),
		onClick = function() C.onRefresh() end,
	}))
	for _, action in ipairs(C.trailing or {}) do table.insert(children, action) end
	return ui.row({ height = C.layout.headerH, gap = tokens.space.sm, align = "center" }, children)
end

-- ── lista ──────────────────────────────────────────────────────────────────

local function listRow(C: any, entry: any): any
	local tokens = C.tokens
	local theme = C.theme
	local P = tokens.presets
	local selected = C.state.id == entry.id
	local innerW = P.listW - P.padH * 2
	local kindText = C.tr(C.presets.kindKey(entry.kind))
	local kindW = 72
	local nameW = innerW - kindW - tokens.space.sm
	local children: { any } = {
		ui.label({
			text = entry.id,
			fontSize = tokens.font.small,
			color = if selected then theme.text() else theme.muted(),
			maxWidth = nameW,
			maxLines = 1,
		}),
		ui.label({
			text = kindText,
			fontSize = tokens.font.micro,
			color = if entry.kind == "shipped" then theme.accent() else theme.dim(),
			maxWidth = kindW,
			maxLines = 1,
			textAlign = "end",
		}),
	}
	return ui.row({
		key = "pr:row:" .. entry.id,
		width = P.listW,
		height = P.rowH,
		paddingH = P.padH,
		gap = tokens.space.sm,
		align = "center",
		fill = if selected then theme.alpha("surface_container_high", 0.7) else theme.alpha("surface_container", 0.25),
		radius = tokens.radius.sm,
		border = if selected then theme.alpha(C.theme.warnRole(), 0.35) else nil,
		borderWidth = if selected then 1 else nil,
		tooltip = entry.id .. " · " .. kindText,
		onClick = function() C.onSelect(entry.id) end,
	}, children)
end

local function listView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local P = tokens.presets
	local rows: { any } = {}
	for _, entry in ipairs(C.list) do table.insert(rows, listRow(C, entry)) end
	local pagerH = tokens.umbriel.pagerH
	local fullH = C.layout.presetsListH()
	local contentH = fullH - pagerH - P.gap
	if contentH < P.rowH then contentH = P.rowH end
	local perPage = math.floor((contentH + P.rowGap) / (P.rowH + P.rowGap))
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
				text = C.tr("presets.empty"),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = P.listW - P.padH * 2,
				maxLines = 4,
			}),
		}
	end
	return ui.column({ width = P.listW, height = C.layout.bodyH(), gap = P.gap, align = "start" }, {
		ui.label({
			text = C.tr("presets.list"),
			fontSize = tokens.font.micro,
			fontWeight = "bold",
			color = theme.muted(),
			height = P.headH,
			maxLines = 1,
		}),
		ui.scroll({ key = "pr:list", width = P.listW, height = contentH, gap = P.rowGap }, children),
		pager.row({
			tokens = tokens,
			theme = theme,
			tr = C.tr,
			width = P.listW,
			height = pagerH,
			page = pageNumber,
			pages = pages,
			keyPrefix = "pr:list",
			onPage = C.onListPage,
		}),
	})
end

-- ── detalle ────────────────────────────────────────────────────────────────

-- Fila de metadatos: id, kind, hojas y fecha. El ancho se calcula: el host no
-- reparte anchos entre hijos de una fila.
local function metaView(C: any, entry: any, show: any): any
	local tokens = C.tokens
	local theme = C.theme
	local P = tokens.presets
	local width = C.layout.presetsDetailW()
	local keys = P.valueW
	local children: { any } = {
		ui.label({
			text = entry.id,
			fontSize = tokens.font.label,
			fontWeight = "bold",
			color = theme.text(),
			maxWidth = keys,
			maxLines = 1,
		}),
		chip(C, C.tr(C.presets.kindKey(entry.kind)), (if entry.kind == "shipped" then "accent" else "muted"), 90),
	}
	local count = 0
	if show ~= nil then count = tonumber(show.keys) or count end
	table.insert(children, chip(C, C.tr("presets.keys", { count = tostring(count) }), "muted", 110))
	local stamp = whenText(entry.updated)
	if stamp ~= "" then
		table.insert(children, chip(C, C.tr("presets.updated", { date = stamp }), "muted", P.pathW))
	end
	if entry.kind == "shipped" then
		table.insert(children, chip(C, C.tr("presets.immutable"), "warn", P.pathW))
	end
	return ui.row({ key = "pr:meta", width = width, height = P.metaH, gap = tokens.space.sm, align = "center" }, children)
end

-- Fila de confirmacion: aplicar pregunta reemplazar o mantener overrides;
-- borrar pide un segundo click. Cancelar siempre esta.
local function confirmView(C: any): any?
	local tokens = C.tokens
	local theme = C.theme
	local kit = C.kit
	local P = tokens.presets
	local confirm = C.state.confirm
	if type(confirm) ~= "table" then return nil end
	local width = C.layout.presetsDetailW()
	local children: { any } = {}
	if confirm.kind == "delete" then
		table.insert(children, ui.label({
			text = C.tr("presets.deleteAsk", { id = tostring(confirm.id or "") }),
			fontSize = tokens.font.small,
			color = theme.text(),
			maxWidth = width - P.pathW,
			maxLines = 1,
		}))
		table.insert(children, ui.button({
			key = "pr:confirm-delete",
			text = C.tr("presets.deleteConfirm"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onDelete(tostring(confirm.id or "")) end,
		}))
	else
		table.insert(children, ui.label({
			text = C.tr("presets.applyAsk"),
			fontSize = tokens.font.small,
			color = theme.text(),
			maxWidth = P.pathW,
			maxLines = 1,
		}))
		table.insert(children, ui.button({
			key = "pr:apply-replace",
			text = C.tr("presets.applyReplace"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onApply(tostring(confirm.id or ""), false) end,
		}))
		table.insert(children, ui.button({
			key = "pr:apply-keep",
			text = C.tr("presets.applyKeep"),
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("presets.applyKeepHint"),
			onClick = function() C.onApply(tostring(confirm.id or ""), true) end,
		}))
	end
	table.insert(children, ui.button({
		key = "pr:cancel",
		text = C.tr("presets.cancel"),
		controlSize = "sm",
		variant = "ghost",
		onClick = function() C.onCancel() end,
	}))
	return kit.toolbar(children, {
		key = "pr:confirm",
		width = width,
		height = P.confirmH,
		paddingH = P.padH,
		fill = theme.alpha("surface_container_high", 0.6),
		radius = tokens.radius.sm,
		border = theme.alpha(C.theme.warnRole(), 0.35),
		borderWidth = 1,
	})
end

-- Acciones del detalle: aplicar, guardar la config actual con nombre y borrar
-- (solo un preset del usuario). Es la MISMA fila que Keybinds/Estructuras:
-- `ui.toolbar` (gap.row) con un spacer y `ui.actions` (gap.inline) a la
-- derecha; antes se armaba a mano y el gap no coincidia entre paginas.
local function actionsView(C: any, entry: any): any
	local tokens = C.tokens
	local kit = C.kit
	local P = tokens.presets
	local width = C.layout.presetsDetailW()
	local busy = C.state.busy == true
	local deletable = C.presets.deletable(entry)
	-- Dos gaps de toolbar (aplicar | spacer | acciones) mas los del bloque de
	-- acciones: el ancho del input se descuenta de esos gaps, no de un numero.
	local gaps = tokens.gap.row * 2 + tokens.gap.inline * (if deletable then 3 else 2)
	local nameW = width - P.pathW - P.padH * 2 - gaps - P.buttonH * 2
	if nameW < 120 then nameW = 120 end
	local right: { any } = {
		ui.input({
			key = "pr:name",
			width = nameW,
			controlSize = "sm",
			fontSize = tokens.font.small,
			value = C.state.name,
			onChange = function(text: any) C.onName(tostring(text or "")) end,
			onSubmit = function(text: any) C.onSave(tostring(text or "")) end,
		}),
		ui.button({
			key = "pr:save",
			text = C.tr("presets.save"),
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("presets.saveHint"),
			enabled = not busy,
			onClick = function() C.onSave(C.state.name) end,
		}),
	}
	if deletable then
		table.insert(right, ui.button({
			key = "pr:delete",
			text = C.tr("presets.delete"),
			controlSize = "sm",
			variant = "ghost",
			enabled = not busy,
			onClick = function() C.onConfirm("delete", entry.id) end,
		}))
	end
	return kit.toolbar({
		ui.button({
			key = "pr:apply",
			text = C.tr("presets.apply"),
			controlSize = "sm",
			variant = "secondary",
			enabled = not busy,
			onClick = function() C.onConfirm("apply", entry.id) end,
		}),
		ui.spacer({ flexGrow = 1 }),
		kit.actions(right),
	}, { key = "pr:actions", width = width, height = P.buttonH })
end

-- Una fila del diff: path y valores. `before` es el state actual, `after` el
-- preset; una clave que desaparece no tiene `after` y una nueva no tiene
-- `before`. Los valores sensibles ya vienen enmascarados del modulo puro.
local function diffRow(C: any, row: any): any
	local tokens = C.tokens
	local theme = C.theme
	local P = tokens.presets
	local width = C.layout.presetsDetailW()
	-- Dos columnas: el path y el valor que quedaria. El valor anterior viaja en
	-- el tooltip: en la fila no entra sin recortar el nuevo, que es lo que el
	-- usuario esta decidiendo.
	local pathW = P.pathW
	local valueW = width - P.padH * 2 - pathW - tokens.space.sm
	if valueW < 120 then valueW = 120 end
	local tone = theme.dim()
	if row.kind == "added" then tone = theme.ok()
	elseif row.kind == "removed" then tone = theme.danger()
	elseif row.kind == "changed" then tone = theme.warn() end
	local before = "—"
	if type(row.before) == "string" and row.before ~= "" then before = C.presets.short(row.path, row.before) end
	local after = "—"
	if type(row.after) == "string" and row.after ~= "" then after = C.presets.short(row.path, row.after) end
	return ui.row({
		key = "pr:diff:" .. row.path .. ":" .. tostring(row.kind),
		width = width,
		height = P.diffRowH,
		paddingH = P.padH,
		gap = tokens.space.sm,
		align = "center",
		fill = theme.alpha("surface_container", 0.2),
		radius = tokens.radius.sm,
		tooltip = row.path .. "\n" .. before .. "  →  " .. after,
	}, {
		ui.label({ text = row.path, fontSize = tokens.font.micro, color = tone, maxWidth = pathW, maxLines = 1 }),
		ui.label({ text = after, fontSize = tokens.font.micro, color = theme.text(), maxWidth = valueW, maxLines = 1 }),
	})
end

local function diffView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local P = tokens.presets
	local width = C.layout.presetsDetailW()
	local confirm = confirmView(C)
	local hasConfirm = confirm ~= nil
	local children: { any } = {}
	if confirm ~= nil then table.insert(children, confirm) end
	table.insert(children, actionsView(C, C.entry))
	local hasName = true
	local diff = C.diff
	local summary = C.tr("presets.diffEmpty")
	local rows: { any } = {}
	local more = 0
	-- El service calcula el diff en su propio tick: entre el detalle y el diff
	-- hay un instante con `show` y sin `diff` que no es "todo igual".
	local pending = type(diff) ~= "table" and C.show ~= nil
		and not (type(C.diffError) == "string" and C.diffError ~= "")
	if pending then summary = C.tr("presets.diffPending") end
	if type(C.diffError) == "string" and C.diffError ~= "" then
		summary = C.diffError
	elseif type(diff) == "table" then
		summary = C.tr("presets.diffSummary", {
			total = tostring(diff.total or 0),
			added = tostring(diff.added or 0),
			removed = tostring(diff.removed or 0),
		})
		more = tonumber(diff.truncated) or 0
		for _, row in ipairs(diff.rows or {}) do table.insert(rows, diffRow(C, row)) end
	end
	local summaryW = width - P.padH * 2
	if more > 0 then
		summaryW = summaryW - P.pathW - tokens.space.sm
		if summaryW < 120 then summaryW = 120 end
	end
	local headChildren: { any } = {
		ui.label({ text = C.tr("presets.diffTitle"), fontSize = tokens.font.micro, fontWeight = "bold", color = theme.muted(), maxLines = 1 }),
		chip(C, summary, (if type(C.diffError) == "string" and C.diffError ~= "" then "danger" else "muted"), summaryW),
	}
	if more > 0 then
		table.insert(headChildren, chip(C, C.tr("presets.diffMore", { count = tostring(more) }), "warn", P.pathW))
	end
	table.insert(children, ui.row({ key = "pr:diffhead", width = width, height = P.metaH, gap = tokens.space.sm, align = "center" }, headChildren))
	local body: any
	if #rows == 0 then
		body = ui.label({
			text = C.tr(pending and "presets.diffPending" or "presets.diffNone"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = width - P.padH * 2,
			maxLines = 2,
		})
		rows = { body }
	end
	table.insert(children, ui.scroll({
		key = "pr:diff",
		width = width,
		height = C.layout.presetsDiffH(hasConfirm, hasName),
		gap = tokens.space.xxs,
	}, rows))
	return ui.column({ key = "pr:detail", width = width, height = C.layout.bodyH(), gap = P.gap, align = "start" }, children)
end

local function detailView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local P = tokens.presets
	local width = C.layout.presetsDetailW()
	if C.entry == nil then
		return ui.column({ width = width, height = C.layout.bodyH(), gap = tokens.space.sm, align = "center", justify = "center" }, {
			ui.glyph({ name = "package", size = tokens.layout.iconSize, color = theme.dim() }),
			ui.label({
				text = C.tr("presets.pick"),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = width,
				maxLines = 2,
				textAlign = "center",
			}),
		})
	end
	return ui.column({ key = "pr:detail", width = width, height = C.layout.bodyH(), gap = P.gap, align = "start" }, {
		metaView(C, C.entry, C.show),
		diffView(C),
	})
end

-- ── cuerpo ─────────────────────────────────────────────────────────────────

function M.body(C: any): any
	local tokens = C.tokens
	local data = C.data
	if type(data) ~= "table" or (data.status == "loading" and C.state.hasList ~= true) then
		return stateView(C, C.tr("presets.loading"), C.tr("presets.loadingDesc"))
	end
	if data.status == "error" then
		return stateView(C, C.tr("presets.error.title"), tostring(data.message or C.state.error or ""), true)
	end
	return ui.row({ key = "pr:body", width = C.layout.innerW(), height = C.layout.bodyH(), gap = tokens.presets.gap, align = "start", justify = "start" }, {
		listView(C),
		detailView(C),
	})
end

return M