--!strict
-- Pagina de Umbriel: cabecera (volver, titulo, contador, busqueda, filtro),
-- barra lateral por dominio y lista de escalares agrupada por subgrupo, con
-- nombre descriptivo (es/en), clave cruda como detalle, control por tipo del
-- schema, badge de origen y reset.
--
-- Modulo sin host: `ui`, `theme`, `tokens`, `layout`, el traductor y el modulo
-- puro de labels llegan por `C` (lo arma `lib/screen.luau`). No escribe ni
-- lanza nada: cada control delega en `C.onSet`/`C.onReset`, que publican un
-- pedido al service.

local labels = require("./labels.luau")
local pager = require("./pager.luau")

local M = {}

local function domainLabel(C: any, id: string): string
	local label = C.tr(C.labelKey(id))
	-- `tr` devuelve la clave cuando no hay traduccion: en ese caso se muestra
	-- el id del dominio, que es dato del schema y no un literal del codigo.
	if label == nil or label == "" or label == C.labelKey(id) then return id end
	return label
end

local function badge(C: any, text: string, tone: string?): any
	local tokens = C.tokens
	local theme = C.theme
	local color = theme.muted()
	if tone == "danger" then color = theme.danger()
	elseif tone == "accent" then color = theme.accent() end
	local width = tokens.umbriel.badgeW
	return ui.row({
		width = width,
		height = tokens.umbriel.rowH - tokens.space.lg,
		paddingH = tokens.space.sm,
		align = "center",
		justify = "center",
		fill = theme.alpha("surface_container_high", 0.55),
		radius = tokens.radius.pill,
		tooltip = text,
	}, {
		ui.label({ text = text, fontSize = tokens.font.micro, color = color, maxWidth = width - tokens.space.sm * 2, maxLines = 1 }),
	})
end

-- Cabecera de la pagina. Reemplaza a la cabecera de la home: el host no tiene
-- dos barras, asi que la busqueda y el filtro viven aca.
function M.header(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local state = C.state
	local total = 0
	if type(C.data) == "table" and type(C.data.total) == "number" then total = C.data.total end
	local filters: { any } = {}
	for _, mode in ipairs(C.modes) do
		table.insert(filters, ui.button({
			key = "umb:filter:" .. mode,
			text = C.tr("umbriel.filter." .. mode),
			controlSize = "sm",
			variant = "ghost",
			selected = state.filter == mode,
			onClick = function() C.onFilter(mode) end,
		}))
	end
	local children: { any } = {
		ui.button({
			key = "umb:back",
			glyph = "arrow-left",
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("umbriel.back"),
			onClick = function() C.onBack() end,
		}),
		ui.label({ text = C.tr("umbriel.title"), fontSize = tokens.font.title, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
		badge(C, C.tr("umbriel.count", { count = tostring(total) }), "muted"),
		ui.spacer({ flexGrow = 1 }),
		ui.input({
			key = "umb:search",
			width = tokens.umbriel.searchW,
			controlSize = "sm",
			fontSize = tokens.font.small,
			value = state.query,
			placeholder = C.tr("umbriel.search"),
			onChange = function(text: any) C.onSearch(tostring(text or ""), false) end,
			onSubmit = function(text: any) C.onSearch(tostring(text or ""), true) end,
		}),
		ui.row({ gap = tokens.space.xs, align = "center" }, filters),
	}
	for _, action in ipairs(C.trailing or {}) do table.insert(children, action) end
	return ui.row({ height = C.layout.headerH, gap = tokens.space.sm, align = "center" }, children)
end

-- Estado vacio / cargando / error. Comparte alto con el cuerpo para que el pie
-- no se mueva entre estados.
local function stateView(C: any, title: string, desc: string?, retry: boolean?): any
	local tokens = C.tokens
	local theme = C.theme
	local children: { any } = {
		ui.glyph({ name = "alert-circle", size = tokens.layout.iconSize, color = theme.muted() }),
		ui.label({ text = title, fontSize = tokens.font.label, fontWeight = "bold", color = theme.text(), maxWidth = C.layout.umbrielContentW(), maxLines = 2, textAlign = "center" }),
	}
	if desc ~= nil and desc ~= "" then
		table.insert(children, ui.label({
			text = desc,
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = C.layout.umbrielContentW(),
			maxLines = 3,
			textAlign = "center",
		}))
	end
	if retry then
		table.insert(children, ui.button({
			key = "umb:retry",
			text = C.tr("umbriel.error.retry"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onRetry() end,
		}))
	end
	return ui.column({
		width = C.layout.umbrielContentW(),
		height = C.layout.bodyH(),
		gap = tokens.space.sm,
		align = "center",
		justify = "center",
	}, children)
end

local function sidebar(C: any, view: any, active: string?): any
	local tokens = C.tokens
	local theme = C.theme
	local U = tokens.umbriel
	local rows: { any } = {}
	for _, domain in ipairs(view.order) do
		local bucket = view.domains[domain]
		local selected = domain == active
		table.insert(rows, ui.row({
			key = "umb:domain:" .. domain,
			width = U.sidebarW,
			height = U.sidebarRowH,
			paddingH = tokens.space.sm,
			gap = tokens.space.xs,
			align = "center",
			fill = if selected then theme.alpha("primary", 0.14) else nil,
			radius = tokens.radius.sm,
			border = if selected then theme.alpha("primary", 0.35) else nil,
			borderWidth = if selected then 1 else nil,
			tooltip = domain,
			onClick = function() C.onDomain(domain) end,
		}, {
			ui.label({
				text = domainLabel(C, domain),
				fontSize = tokens.font.small,
				color = if selected then theme.accent() else theme.text(),
				maxWidth = U.sidebarW - tokens.space.sm * 2 - tokens.space.xxl,
				maxLines = 1,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.label({
				text = tostring(bucket.count),
				fontSize = tokens.font.micro,
				color = theme.muted(),
				maxLines = 1,
				textAlign = "end",
			}),
		}))
	end
	local listH = C.layout.bodyH() - U.sidebarHeadH - tokens.space.sm
	return ui.column({ width = U.sidebarW, height = C.layout.bodyH(), gap = tokens.space.sm, align = "start" }, {
		ui.label({
			text = C.tr("umbriel.domains.title"),
			fontSize = tokens.font.micro,
			fontWeight = "bold",
			color = theme.muted(),
			height = U.sidebarHeadH,
			maxLines = 1,
		}),
		ui.scroll({ key = "umb:domains", width = U.sidebarW, height = listH, gap = tokens.space.xxs }, rows),
	})
end

local function langOf(C: any): string
	if C.lang == "es" then return "es" end
	return "en"
end

-- Fila de un escalar: nombre descriptivo + clave cruda como detalle, badge de
-- origen, control y reset. Todas las columnas llevan ancho explicito: en una
-- fila con `width` fija el host no reparte con `flexGrow` y un spacer empuja lo
-- de atras fuera del clip.
local function scalarRow(C: any, row: any): any
	local tokens = C.tokens
	local theme = C.theme
	local U = tokens.umbriel
	local lang = langOf(C)
	local badgeSlot: any
	if row.orphan then
		badgeSlot = badge(C, C.tr("umbriel.badge.orphan"), "danger")
	elseif row.template then
		badgeSlot = badge(C, C.tr("umbriel.badge.template"), "muted")
	elseif row.source ~= "default" then
		badgeSlot = badge(C, row.source, "accent")
	else
		badgeSlot = ui.row({ width = U.badgeW }, {})
	end
	local resetSlot: any = ui.row({ width = U.resetW }, {})
	if row.default ~= nil and not row.template then
		resetSlot = ui.button({
			key = "umb:reset:" .. row.key,
			glyph = "refresh",
			width = U.resetW,
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("umbriel.reset"),
			onClick = function() C.onReset(row) end,
		})
	end
	-- Una plantilla de estructura se abre en el editor de B3a; el resto de las
	-- filas sigue con su control escalar.
	local controlSlot: any = C.control(row)
	if row.template and type(C.onStructure) == "function" then
		controlSlot = ui.button({
			key = "umb:open:" .. row.key,
			text = C.tr("umbriel.structure.open"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onStructure(row.key) end,
		})
	end
	local name = labels.label(row.key, lang)
	if name == "" then name = row.key end
	local desc = labels.description(row.key, lang)
	local tooltip = row.key
	if desc ~= nil and desc ~= "" then tooltip = row.key .. "\n" .. desc end
	return ui.row({
		key = "umb:row:" .. row.key,
		width = C.layout.umbrielContentW(),
		height = U.rowH,
		paddingH = U.rowPadH,
		gap = U.colGap,
		align = "center",
		radius = tokens.radius.sm,
		fill = if row.template then theme.alpha("surface_container", 0.25) else nil,
		tooltip = tooltip,
	}, {
		-- Columna de ancho fijo: nombre descriptivo arriba y la clave cruda
		-- diminuta abajo (nunca la clave como etiqueta principal).
		ui.column({ width = C.layout.umbrielKeyW(), gap = tokens.space.hairline, align = "start" }, {
			ui.label({
				text = name,
				fontSize = tokens.font.small,
				color = if row.template then theme.muted() else theme.text(),
				maxWidth = C.layout.umbrielKeyW(),
				maxLines = 1,
			}),
			ui.label({
				text = row.key,
				fontSize = tokens.font.micro,
				color = theme.dim(),
				maxWidth = C.layout.umbrielKeyW(),
				maxLines = 1,
			}),
		}),
		badgeSlot,
		ui.row({ width = U.controlW, justify = "end", align = "center" }, { controlSlot }),
		resetSlot,
	})
end

local function groupHeader(C: any, key: string, text: string): any
	local tokens = C.tokens
	local theme = C.theme
	local U = tokens.umbriel
	return ui.row({
		key = "umb:group:" .. key,
		width = C.layout.umbrielContentW(),
		height = U.groupH,
		paddingH = U.rowPadH,
		gap = tokens.space.xs,
		align = "center",
		tooltip = key,
	}, {
		ui.label({
			text = text,
			fontSize = tokens.font.micro,
			fontWeight = "bold",
			color = theme.muted(),
			maxWidth = C.layout.umbrielContentW() - U.rowPadH * 2,
			maxLines = 1,
		}),
	})
end

local function filtersRow(C: any, view: any, active: string, groupText: string?): any
	local tokens = C.tokens
	local theme = C.theme
	local crumb = domainLabel(C, active)
	if groupText ~= nil and groupText ~= "" then crumb = crumb .. " · " .. groupText end
	local width = C.layout.umbrielContentW()
	local rowsText = C.tr("umbriel.rows", { shown = tostring(view.total), total = tostring(C.data and C.data.total or view.total) })
	return ui.row({ width = width, height = tokens.umbriel.filterH, gap = tokens.space.sm, align = "center" }, {
		ui.label({
			key = "umb:crumb",
			text = crumb,
			fontSize = tokens.font.small,
			fontWeight = "bold",
			color = theme.text(),
			maxWidth = width - tokens.space.xxl * 3,
			maxLines = 1,
		}),
		ui.spacer({ flexGrow = 1 }),
		ui.label({
			text = rowsText,
			fontSize = tokens.font.micro,
			color = theme.muted(),
			maxLines = 1,
		}),
	})
end

-- ── Picker de acciones de un campo `format = action` ───────────────────────

local function pickRow(C: any, action: any, index: number, inner: number): any
	local tokens = C.tokens
	local theme = C.theme
	local U = tokens.umbriel
	local highlighted = index == C.picker.index
	local nameW = math.floor(inner * 0.34)
	local argsW = math.floor(inner * 0.16)
	local descW = inner - nameW - argsW - tokens.space.sm * 2 - U.rowPadH * 2
	if descW < 0 then descW = 0 end
	return ui.row({
		key = "umb:pick:row:" .. tostring(action.name),
		width = inner,
		height = U.pickRowH,
		paddingH = U.rowPadH,
		gap = tokens.space.sm,
		align = "center",
		fill = if highlighted then theme.alpha("primary", 0.16) else theme.alpha("surface_container", 0.25),
		radius = tokens.radius.sm,
		tooltip = tostring(action.name) .. " " .. tostring(action.args or "") .. " — " .. tostring(action.desc or ""),
		onClick = function() C.onPickChoose(action) end,
	}, {
		ui.label({
			text = tostring(action.name),
			fontSize = tokens.font.small,
			color = if highlighted then theme.text() else theme.muted(),
			maxWidth = nameW,
			maxLines = 1,
		}),
		ui.label({
			text = tostring(action.args or ""),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = argsW,
			maxLines = 1,
		}),
		ui.label({
			text = tostring(action.desc or ""),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = descW,
			maxLines = 1,
		}),
	})
end

local function pickerView(C: any, errorH: number): any
	local tokens = C.tokens
	local theme = C.theme
	local U = tokens.umbriel
	local picker = C.picker
	local width = C.layout.umbrielContentW()
	local listH = C.layout.umbrielListH(errorH)
	local searchH = U.pickSearchH
	local headH = U.pickHeadH
	local hintH = U.pickHintH
	local pagerH = U.pagerH
	local scrollH = listH - headH - searchH - hintH - pagerH - tokens.space.sm * 4
	if scrollH < U.pickRowH then scrollH = U.pickRowH end
	local head: { any } = {
		ui.button({
			key = "umb:pick:close",
			glyph = "arrow-left",
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("umbriel.actions.back"),
			onClick = function() C.onPickClose() end,
		}),
		ui.label({
			text = C.tr("umbriel.actions.title"),
			fontSize = tokens.font.label,
			fontWeight = "bold",
			color = theme.text(),
			maxWidth = width * 0.35,
			maxLines = 1,
		}),
		ui.label({
			text = C.tr("umbriel.actions.count", { count = tostring(picker.total or 0) }),
			fontSize = tokens.font.micro,
			color = theme.muted(),
			maxWidth = tokens.umbriel.badgeW,
			maxLines = 1,
		}),
		ui.spacer({ flexGrow = 1 }),
		ui.button({
			key = "umb:pick:up",
			glyph = "chevron-up",
			controlSize = "sm",
			variant = "ghost",
			onClick = function() C.onPickStep(-1) end,
		}),
		ui.button({
			key = "umb:pick:down",
			glyph = "chevron-down",
			controlSize = "sm",
			variant = "ghost",
			onClick = function() C.onPickStep(1) end,
		}),
		ui.button({
			key = "umb:pick:manual-toggle",
			text = C.tr("umbriel.actions.manual"),
			controlSize = "sm",
			variant = "ghost",
			selected = picker.manual == true,
			onClick = function() C.onPickManual() end,
		}),
	}
	local body: { any } = {
		ui.row({ key = "umb:pick:head", width = width, height = headH, paddingH = U.rowPadH, gap = tokens.space.sm, align = "center" }, head),
	}
	if picker.manual then
		table.insert(body, ui.row({ key = "umb:pick:manual-row", width = width, height = searchH, paddingH = U.rowPadH, align = "center" }, {
			ui.input({
				key = "umb:pick:manual",
				width = width - U.rowPadH * 2,
				controlSize = "sm",
				fontSize = tokens.font.small,
				value = tostring(picker.query or ""),
				placeholder = C.tr("umbriel.actions.search"),
				submitOnEnter = true,
				onChange = function(text: any) C.onPickQuery(tostring(text or "")) end,
				onSubmit = function(text: any) C.onPickManualSet(tostring(text or "")) end,
			}),
		}))
		table.insert(body, ui.row({ key = "umb:pick:manual-hint", width = width, height = hintH, paddingH = U.rowPadH, align = "center" }, {
			ui.label({
				text = C.tr("umbriel.actions.manualHint"),
				fontSize = tokens.font.micro,
				color = theme.muted(),
				maxWidth = width - U.rowPadH * 2,
				maxLines = 1,
			}),
		}))
		-- La lista sigue visible para volver a elegir sin cerrar el picker.
	end
	table.insert(body, ui.row({ key = "umb:pick:search-row", width = width, height = searchH, paddingH = U.rowPadH, align = "center" }, {
		ui.input({
			key = "umb:pick:input",
			width = width - U.rowPadH * 2,
			controlSize = "sm",
			fontSize = tokens.font.small,
			value = tostring(picker.query or ""),
			placeholder = C.tr("umbriel.actions.search"),
			submitOnEnter = true,
			onChange = function(text: any) C.onPickQuery(tostring(text or "")) end,
			onSubmit = function(text: any)
				C.onPickQuery(tostring(text or ""))
				if type(C.onPickConfirm) == "function" then C.onPickConfirm() end
			end,
		}),
	}))
	local status = tostring(picker.status or "loading")
	local message = tostring(picker.message or "")
	local listChildren: { any } = {}
	local pagerRow: any = nil
	if status == "loading" then
		table.insert(listChildren, ui.label({
			text = C.tr("umbriel.actions.loading"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = width - U.rowPadH * 2,
			maxLines = 2,
		}))
	elseif message ~= "" then
		table.insert(listChildren, ui.label({
			text = message,
			fontSize = tokens.font.small,
			color = theme.danger(),
			maxWidth = width - U.rowPadH * 2 - tokens.space.xxl,
			maxLines = 3,
		}))
		table.insert(listChildren, ui.button({
			key = "umb:pick:retry",
			text = C.tr("umbriel.actions.retry"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onPickRetry() end,
		}))
	elseif #(picker.actions or {}) == 0 then
		table.insert(listChildren, ui.label({
			text = C.tr("umbriel.actions.empty"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = width - U.rowPadH * 2,
			maxLines = 2,
		}))
	else
		-- Picker paginado (H-04): la lista de acciones (194 en Umbriel real)
		-- se reparte por alto; la pagina visible sigue al resaltado.
		local entries: { any } = {}
		for index, action in ipairs(picker.actions) do
			table.insert(entries, { kind = "row", action = action, index = index })
		end
		local pages = pager.paginateRows(entries, scrollH, U.pickRowH, U.pickRowH, tokens.space.xxs)
		local selectedPage = 1
		for pageIndex, page in ipairs(pages) do
			for _, item in ipairs(page) do
				if item.index == picker.index then selectedPage = pageIndex end
			end
		end
		for _, item in ipairs(pages[selectedPage] or {}) do
			table.insert(listChildren, pickRow(C, item.action, item.index, width))
		end
		local function firstRowIndex(pageNumber: number): number?
			for _, item in ipairs(pages[pageNumber] or {}) do
				if item.index ~= nil then return item.index end
			end
			return nil
		end
		pagerRow = pager.row({
			tokens = tokens,
			theme = theme,
			tr = C.tr,
			width = width,
			height = pagerH,
			page = selectedPage,
			pages = #pages,
			keyPrefix = "umb:pick",
			prevKey = "umb:pick:prev",
			nextKey = "umb:pick:next",
			labelNodeKey = "umb:pick:page",
			pagerKey = "umb:pick:pager",
			onPage = function(pageNumber: number)
				local target = firstRowIndex(pageNumber)
				if target ~= nil then C.onPickStep(target - picker.index) end
			end,
		})
	end
	table.insert(body, ui.scroll({ key = "umb:pick:list", width = width, height = scrollH, gap = tokens.space.xxs }, listChildren))
	if pagerRow ~= nil then table.insert(body, pagerRow) end
	table.insert(body, ui.row({ key = "umb:pick:hint", width = width, height = hintH, paddingH = U.rowPadH, align = "center" }, {
		ui.label({
			text = C.tr("umbriel.actions.hint"),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = width - U.rowPadH * 2,
			maxLines = 1,
		}),
	}))
	return ui.column({ key = "umb:pick", width = width, height = listH, gap = tokens.space.sm, align = "start" }, body)
end

-- Rangos de pagina por alto: cada fila ocupa `rowStride` y cada subgrupo nuevo
-- suma `headStride`. Devuelve { { first, last }, ... } con al menos una pagina.
local function pagesOf(rows: { any }, available: number, rowStride: number, headStride: number, groupOf: (any) -> string): { any }
	local ranges: { any } = {}
	local total = #rows
	if total == 0 then
		table.insert(ranges, { first = 1, last = 0 })
		return ranges
	end
	local index = 1
	while index <= total do
		local first = index
		local last = index - 1
		local used = 0
		local currentGroup: string? = nil
		while index <= total do
			local group = groupOf(rows[index])
			local add = rowStride
			if group ~= "" and group ~= currentGroup then add += headStride end
			if last >= first and used + add > available then break end
			used += add
			if group ~= "" then currentGroup = group end
			last = index
			index += 1
		end
		table.insert(ranges, { first = first, last = last })
	end
	return ranges
end

-- Cuerpo: barra lateral + lista, o el estado (cargando/error/vacio).
function M.body(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local U = tokens.umbriel
	local data = C.data
	local status = "loading"
	if type(data) == "table" and type(data.status) == "string" then status = data.status end
	if status == "loading" then
		return stateView(C, C.tr("umbriel.loading.title"), C.tr("umbriel.loading.desc"))
	end
	if status == "error" then
		local message = tostring(data and data.message or "")
		return stateView(C, C.tr("umbriel.error.title"), message, true)
	end
	local view = C.view
	if type(view) ~= "table" or view.total == 0 then
		return stateView(C, C.tr("umbriel.empty.title"), C.tr("umbriel.empty.desc"))
	end
	local active = C.state.domain
	if active == nil or view.domains[active] == nil then active = view.order[1] end
	local bucket = view.domains[active]
	local errorText = C.errorText
	local errorH = 0
	if type(errorText) == "string" and errorText ~= "" then errorH = U.errorH end
	local contentChildren: { any } = {}
	if type(C.picker) == "table" and C.picker.open then
		table.insert(contentChildren, pickerView(C, errorH))
	else
		local total = 0
		if bucket ~= nil then total = #bucket.rows end
		local lang = langOf(C)
		local groupOf: (any) -> string = function(row: any): string
			if type(row.group) == "string" and row.group ~= "" then return row.group end
			if type(C.groupKey) == "function" then return tostring(C.groupKey(row.key) or "") end
			return ""
		end
		local listH = C.layout.umbrielListH(errorH)
		local ranges = pagesOf(bucket and bucket.rows or {}, listH, U.rowH + U.colGap, U.groupH + U.colGap, groupOf)
		local pages = #ranges
		local pageNumber = tonumber(C.state.page) or 1
		if pageNumber < 1 then pageNumber = 1 end
		if pageNumber > pages then pageNumber = pages end
		local range = ranges[pageNumber] or { first = 1, last = 0 }
		local first = range.first
		local last = range.last
		-- Subgrupo visible del breadcrumb: el de la primera fila de la pagina.
		local groupText: string? = nil
		if bucket ~= nil then
			local firstRow = bucket.rows[first]
			if firstRow ~= nil and groupOf(firstRow) ~= "" then
				groupText = labels.group(firstRow.key, lang)
			end
		end
		table.insert(contentChildren, filtersRow(C, view, active, groupText))
		if errorH > 0 then
			table.insert(contentChildren, ui.row({
				width = C.layout.umbrielContentW(),
				height = errorH,
				paddingH = tokens.space.sm,
				gap = tokens.space.sm,
				align = "center",
				fill = theme.alpha("error", 0.16),
				radius = tokens.radius.sm,
			}, {
				ui.glyph({ name = "alert-triangle", size = tokens.font.label, color = theme.danger() }),
				ui.label({
					text = errorText,
					fontSize = tokens.font.small,
					color = theme.danger(),
					maxWidth = C.layout.umbrielContentW() - tokens.space.xxl,
					maxLines = 1,
				}),
			}))
		end
		local rows: { any } = {}
		local currentGroup: string? = nil
		local noResults = bucket ~= nil and #bucket.rows == 0
			and ((type(C.state.query) == "string" and C.state.query ~= "")
				or (type(C.state.filter) == "string" and C.state.filter ~= "" and C.state.filter ~= "all"))
		if noResults then
			table.insert(rows, ui.label({
				key = "umb:no-results",
				text = C.tr("umbriel.noResults"),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = C.layout.umbrielContentW(),
				maxLines = 2,
			}))
		end
		if bucket ~= nil then
			for index = first, last do
				local row = bucket.rows[index]
				if row ~= nil then
					local g = groupOf(row)
					if g ~= "" and g ~= currentGroup then
						local text = labels.group(row.key, lang)
						if text == nil or text == "" then text = g end
						table.insert(rows, groupHeader(C, g, text))
						currentGroup = g
					end
					table.insert(rows, scalarRow(C, row))
				end
			end
		end
		-- Lista paginada: las filas van en una columna (no en un scroll) para que
		-- las columnas de cada fila queden alineadas.
		table.insert(contentChildren, ui.column({
			key = "umb:list:" .. active,
			width = C.layout.umbrielContentW(),
			height = listH,
			gap = U.colGap,
			align = "stretch",
		}, rows))
		table.insert(contentChildren, ui.row({
			width = C.layout.umbrielContentW(),
			height = U.pagerH,
			align = "center",
			justify = "space_between",
		}, {
			ui.button({
				key = "umb:prev",
				glyph = "chevron-left",
				controlSize = "sm",
				variant = "ghost",
				enabled = pageNumber > 1,
				tooltip = C.tr("umbriel.page.prev"),
				onClick = function() C.onPage(-1) end,
			}),
			ui.label({
				text = C.tr("umbriel.page.label", { page = tostring(pageNumber), pages = tostring(pages) }),
				fontSize = tokens.font.micro,
				color = theme.muted(),
				maxLines = 1,
			}),
			ui.button({
				key = "umb:next",
				glyph = "chevron-right",
				controlSize = "sm",
				variant = "ghost",
				enabled = pageNumber < pages,
				tooltip = C.tr("umbriel.page.next"),
				onClick = function() C.onPage(1) end,
			}),
		}))
	end
	local content = ui.column({
		width = C.layout.umbrielContentW(),
		height = C.layout.bodyH(),
		gap = tokens.space.sm,
		align = "start",
	}, contentChildren)
	return ui.row({ width = C.layout.innerW(), height = C.layout.bodyH(), gap = tokens.layout.gap, align = "start", justify = "start" }, {
		sidebar(C, view, active),
		content,
	})
end

return M
