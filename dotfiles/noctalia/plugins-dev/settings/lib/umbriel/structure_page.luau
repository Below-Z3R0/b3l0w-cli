--!strict
-- Editor de estructuras de Umbriel (B3a): cabecera con volver, raiz activa,
-- contador y guardar; tres columnas: raices, items y formulario del item.
--
-- Modulo sin host: `ui`, `theme`, `tokens`, `layout`, el traductor y el modulo
-- puro de estructuras llegan en `C`. No escribe nada: cada accion delega en
-- `C.onSave`/`C.onDelete`/`C.onField`, y el service es el unico que llama al
-- backend. Los campos del formulario salen del schema, no de una lista fija.

local M = {}

local pager = require("./pager.luau")

local function label(C: any, key: string, fallback: string): string
	local text = C.tr(key)
	if text == nil or text == "" or text == key then return fallback end
	return text
end

local function chip(C: any, text: string, tone: string?, maxWidth: number?): any
	local tokens = C.tokens
	local theme = C.theme
	local color = theme.muted()
	if tone == "warn" then color = theme.warn()
	elseif tone == "danger" then color = theme.danger()
	elseif tone == "accent" then color = theme.accent() end
	local width = maxWidth or (tokens.umbriel.badgeW + tokens.space.xxl)
	return ui.row({
		height = tokens.layout.chipH,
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
			key = "st:retry",
			text = C.tr("umbriel.structure.retry"),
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

-- Pedido de descarte: cambiar de raiz o de item tira el borrador, asi que se
-- confirma antes. `Cancelar` no toca nada y el borrador sigue en pantalla.
local function discardView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local width = C.layout.innerW()
	return ui.column({
		key = "st:discard-view",
		width = width,
		height = C.layout.bodyH(),
		gap = tokens.space.sm,
		align = "center",
		justify = "center",
	}, {
		ui.glyph({ name = "alert-triangle", size = tokens.layout.iconSize, color = theme.warn() }),
		ui.label({
			text = C.tr("umbriel.structure.discard.title"),
			fontSize = tokens.font.label,
			fontWeight = "bold",
			color = theme.text(),
			maxWidth = width,
			maxLines = 2,
			textAlign = "center",
		}),
		ui.label({
			text = C.tr("umbriel.structure.discard.desc"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = width,
			maxLines = 3,
			textAlign = "center",
		}),
		ui.row({ gap = tokens.space.sm, align = "center" }, {
			ui.button({
				key = "st:discard-cancel",
				text = C.tr("umbriel.structure.discard.cancel"),
				controlSize = "sm",
				variant = "secondary",
				onClick = function() C.onCancelDiscard() end,
			}),
			ui.button({
				key = "st:discard",
				text = C.tr("umbriel.structure.discard.confirm"),
				controlSize = "sm",
				variant = "ghost",
				onClick = function() C.onDiscard() end,
			}),
		}),
	})
end

-- Cabecera: volver a Umbriel, titulo, raiz activa, contador y guardar. El
-- guardado es explicito: no hay escritura por tecla ni al cambiar de campo.
function M.header(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local count = 0
	local active = C.rootInfo
	local value = C.value
	if type(value) ~= "table" and type(C.data) == "table" then value = C.data.value end
	if type(value) == "table" and active ~= nil then
		count = C.structures.count(value, active)
	end
	local children: { any } = {
		ui.button({
			key = "st:back",
			glyph = "arrow-left",
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("umbriel.structure.back"),
			onClick = function() C.onBack() end,
		}),
		ui.label({ text = C.tr("umbriel.structure.title"), fontSize = tokens.font.title, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
	}
	if active ~= nil then
		table.insert(children, ui.label({
			text = label(C, active.labelKey, active.id),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxLines = 1,
		}))
		-- 1 item / N items: el plural no se arma con un sufijo en el codigo.
		local countKey = if count == 1 then "umbriel.structure.countOne" else "umbriel.structure.count"
		table.insert(children, chip(C, C.tr(countKey, { count = tostring(count) }), "accent"))
	end
	table.insert(children, ui.spacer({ flexGrow = 1 }))
	if C.state.dirty then
		table.insert(children, chip(C, C.tr("umbriel.structure.dirty"), "warn"))
	end
	if type(C.errorText) == "string" and C.errorText ~= "" then
		table.insert(children, chip(C, C.errorText, "danger", tokens.umbriel.searchW))
	end
	table.insert(children, ui.button({
		key = "st:save",
		text = C.tr("umbriel.structure.save"),
		controlSize = "sm",
		variant = "secondary",
		enabled = C.state.dirty == true and C.draft ~= nil,
		onClick = function() C.onSave() end,
	}))
	for _, action in ipairs(C.trailing or {}) do table.insert(children, action) end
	return ui.row({ height = C.layout.headerH, gap = tokens.space.sm, align = "center" }, children)
end

local function rootsView(C: any, roots: any): any
	local tokens = C.tokens
	local theme = C.theme
	local S = tokens.structure
	local rows: { any } = {}
	for _, root in ipairs(roots) do
		local selected = C.rootInfo ~= nil and C.rootInfo.id == root.id
		table.insert(rows, ui.row({
			key = "st:root:" .. root.id,
			width = S.rootsW,
			height = S.itemRowH,
			paddingH = tokens.space.sm,
			align = "center",
			fill = if selected then theme.alpha("primary", 0.14) else nil,
			radius = tokens.radius.sm,
			border = if selected then theme.alpha("primary", 0.35) else nil,
			borderWidth = if selected then 1 else nil,
			tooltip = root.id,
			onClick = function() C.onRoot(root.id) end,
		}, {
			ui.label({
				text = label(C, root.labelKey, root.id),
				fontSize = tokens.font.small,
				color = if selected then theme.accent() else theme.text(),
				maxWidth = S.rootsW - tokens.space.sm * 2,
				maxLines = 1,
			}),
		}))
	end
	return ui.column({ width = S.rootsW, height = C.layout.bodyH(), gap = tokens.space.xs, align = "start" }, {
		ui.label({
			text = C.tr("umbriel.structure.roots"),
			fontSize = tokens.font.micro,
			fontWeight = "bold",
			color = theme.muted(),
			height = tokens.umbriel.sidebarHeadH,
			maxLines = 1,
		}),
		rows[1] ~= nil and ui.column({ width = S.rootsW, gap = tokens.space.xxs, align = "start" }, rows) or ui.column({ width = S.rootsW }, {}),
	})
end
local function itemsView(C: any, items: any): any
	local tokens = C.tokens
	local theme = C.theme
	local S = tokens.structure
	local rows: { any } = {}
	for _, entry in ipairs(items) do
		local selected = C.state.key == entry.key
		table.insert(rows, ui.row({
			key = "st:item:" .. entry.key,
			width = S.itemW,
			height = S.itemRowH,
			paddingH = tokens.space.sm,
			align = "center",
			fill = if selected then theme.alpha("surface_container_high", 0.7) else theme.alpha("surface_container", 0.25),
			radius = tokens.radius.sm,
			onClick = function() C.onSelect(entry.key) end,
		}, {
			ui.label({
				text = C.structures.label(C.rootInfo or {}, entry.item, entry.key),
				fontSize = tokens.font.small,
				color = if selected then theme.text() else theme.muted(),
				maxWidth = S.itemW - tokens.space.sm * 2,
				maxLines = 1,
			}),
		}))
	end
	local confirm = C.state.confirm ~= nil and C.state.confirm == C.state.key
	local deleteText = C.tr("umbriel.structure.delete")
	if confirm then deleteText = C.tr("umbriel.structure.deleteConfirm") end
	local pagerH = tokens.umbriel.pagerH
	local fullH = C.layout.structureListH()
	local contentH = fullH - pagerH - S.gap
	if contentH < S.itemRowH then contentH = S.itemRowH end
	local rowGap = tokens.space.xxs
	local perPage = math.floor((contentH + rowGap) / (S.itemRowH + rowGap))
	if perPage < 1 then perPage = 1 end
	local total = #rows
	local pages = math.max(1, math.ceil(total / perPage))
	local pageNumber = pager.clamp(C.state.itemPage or 1, pages)
	local first = (pageNumber - 1) * perPage + 1
	local last = math.min(total, first + perPage - 1)
	local pageRows: { any } = {}
	for index = first, last do
		local row = rows[index]
		if row ~= nil then table.insert(pageRows, row) end
	end
	return ui.column({ width = S.itemW, height = C.layout.bodyH(), gap = S.gap, align = "start" }, {
		ui.button({
			key = "st:add",
			text = C.tr("umbriel.structure.add"),
			width = S.itemW,
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onAdd() end,
		}),
		ui.scroll({ key = "st:items", width = S.itemW, height = contentH, gap = rowGap }, pageRows),
		pager.row({
			tokens = tokens,
			theme = theme,
			tr = C.tr,
			width = S.itemW,
			height = pagerH,
			page = pageNumber,
			pages = pages,
			keyPrefix = "st:items",
			onPage = C.onItemPage,
		}),
		ui.button({
			key = "st:delete",
			text = deleteText,
			width = S.itemW,
			controlSize = "sm",
			variant = "ghost",
			enabled = C.state.key ~= nil,
			onClick = function()
				if confirm then
					C.onDelete()
				else
					C.onDeleteOnce()
				end
			end,
		}),
	})
end

-- Etiqueta visible de "(ninguno)" en el idioma activo.
local function noneText(C: any): string
	local text = C.tr("umbriel.control.none")
	if type(text) ~= "string" or text == "" or text == "umbriel.control.none" then return "(ninguno)" end
	return text
end

-- Select de `window_rule[].default_scratchpad` (P8c): "(ninguno)", "default" y
-- los nombres reales de `[[scratchpad]]`. Si el valor actual no esta en la
-- lista se agrega para no perderlo al abrir el formulario.
local function scratchpadSelect(C: any, field: any, row: any, value: any): any
	local tokens = C.tokens
	local S = tokens.structure
	local labels: { string } = { noneText(C), "default" }
	local values: { string } = { "", "default" }
	local seen: { [string]: boolean } = { [""] = true, default = true }
	if type(C.scratchpadNames) == "table" then
		for _, raw in ipairs(C.scratchpadNames) do
			local name = tostring(raw)
			if name ~= "" and not seen[name] then
				seen[name] = true
				table.insert(labels, name)
				table.insert(values, name)
			end
		end
	end
	local current = if type(value) == "string" then value else ""
	if current ~= "" and not seen[current] then
		table.insert(labels, current)
		table.insert(values, current)
	end
	local selectedIndex = 1
	for index, candidate in ipairs(values) do
		if candidate == current then selectedIndex = index break end
	end
	return ui.select({
		key = "st:select:" .. field.key,
		width = S.controlW,
		controlSize = "sm",
		options = labels,
		selectedIndex = selectedIndex,
		onChange = function(index: any, text: any)
			local position = tonumber(index)
			local nextValue: string? = nil
			if position ~= nil then nextValue = values[position] end
			if nextValue == nil then
				local raw = tostring(text or "")
				if raw == labels[1] then raw = "" end
				nextValue = raw
			end
			-- `(ninguno)` viaja como `nil`: el screen usa `clearPath` y la clave
			-- desaparece del TOML en vez de guardar un espacio.
			if nextValue == nil or nextValue == "" then
				C.onSet(row, nil)
			else
				C.onSet(row, nextValue)
			end
		end,
	})
end

-- Etiqueta descriptiva de un campo del schema (H-01): `labels.label` ya
-- cubre el ultimo segmento en es/en; si el diccionario no lo trae, se
-- humaniza el segmento (`snake_case` -> palabras) y nunca se usa el path crudo
-- como texto principal.
local function fieldLabelText(C: any, path: string): string
	local lang = tostring(C.lang or "en")
	local labelsMod = C.labels
	if type(labelsMod) == "table" and type(labelsMod.label) == "function" then
		local text = labelsMod.label(path, lang)
		if type(text) == "string" and text ~= "" and text ~= path then return text end
	end
	local segment = string.match(path, "([^%.]+)$") or path
	segment = string.gsub(segment, "^<(.+)>$", "%1")
	segment = string.gsub(segment, "%[%]$", "")
	local words = string.gsub(segment, "_", " ")
	words = string.match(words, "^%s*(.-)%s*$") or words
	if words == "" then return path end
	return string.upper(string.sub(words, 1, 1)) .. string.sub(words, 2)
end

local function fieldRow(C: any, field: any, draft: any): any
	local tokens = C.tokens
	local theme = C.theme
	local S = tokens.structure
	local value = C.structures.effective(draft, field)
	local row = {
		key = field.key,
		path = field.path,
		group = field.group,
		type = field.type,
		values = field.values,
		min = field.min,
		max = field.max,
		value = value,
	}
	-- Los campos de `match` que salen de una lista (app_id/title/class/
	-- namespace) y `scratchpad[].spawn_when_empty` llevan input + boton
	-- Elegir...; el resto sigue con el control del schema. El input NO
	-- desaparece: es el fallback para valores que la config y el compositor
	-- no tienen.
	local pickMatch = C.matches ~= nil and C.matches.pickable(field.path)
	local pickApps = field.path == "spawn_when_empty"
	local pick = pickMatch or pickApps
	local isDefaultScratchpad = field.path == "default_scratchpad"
	local control: any
	if isDefaultScratchpad then
		control = scratchpadSelect(C, field, row, value)
	elseif pick then
		local inputW = S.controlW - S.pickW - tokens.space.sm
		if inputW < 0 then inputW = 0 end
		local text = if type(value) == "string" then value else ""
		local buttonKey = "st:pick:" .. field.key
		local buttonText = label(C, if pickApps then "umbriel.apps.open" else "umbriel.match.open", "Elegir…")
		control = ui.row({ width = S.controlW, gap = tokens.space.sm, align = "center", justify = "end" }, {
			ui.input({
				key = "st:field-input:" .. field.key,
				width = inputW,
				controlSize = "sm",
				fontSize = tokens.font.small,
				value = text,
				submitOnEnter = false,
				onChange = function(next: any) C.onSet(row, tostring(next or "")) end,
				onSubmit = function(next: any) C.onSet(row, tostring(next or "")) end,
			}),
			ui.button({
				key = buttonKey,
				text = buttonText,
				width = S.pickW,
				controlSize = "sm",
				variant = "secondary",
				onClick = function()
					if pickApps then
						C.onAppsOpen(field.path)
					else
						C.onPickOpen(field.path)
					end
				end,
			}),
		})
	else
		control = C.control(row)
	end
	return ui.row({
		key = "st:field:" .. field.key,
		width = C.layout.structureFormW(),
		height = S.fieldH,
		paddingH = S.padH,
		gap = S.gap,
		align = "center",
	}, {
		ui.column({ width = C.layout.structureFieldLabelW(), align = "start", tooltip = field.path }, {
			ui.label({
				key = "st:field-label:" .. field.key,
				text = fieldLabelText(C, tostring(field.path or "")),
				fontSize = tokens.font.small,
				color = theme.text(),
				maxWidth = C.layout.structureFieldLabelW(),
				maxLines = 1,
				tooltip = field.path,
			}),
			ui.label({
				key = "st:field-path:" .. field.key,
				text = field.path,
				fontSize = tokens.font.micro,
				color = theme.dim(),
				maxWidth = C.layout.structureFieldLabelW(),
				maxLines = 1,
				tooltip = field.path,
			}),
		}),
		ui.row({ width = S.controlW, justify = "end", align = "center" }, { control }),
	})
end

-- Agrupa los campos por tabla en el orden del schema: `match`, `layout`, etc.
local function groupsOf(fields: any): (any, any)
	local order: { string } = {}
	local buckets: { [string]: { any } } = {}
	for _, field in ipairs(fields) do
		local group = tostring(field.group or "general")
		if buckets[group] == nil then
			buckets[group] = {}
			table.insert(order, group)
		end
		table.insert(buckets[group], field)
	end
	return order, buckets
end

-- ── picker de `match` (B3d) ────────────────────────────────────────────────
-- El campo match.<x> abre esta lista en la columna del formulario: mismo
-- encabezado, buscador, cuerpo agrupado y pie que el picker de acciones (B4c),
-- con los tokens de estructuras. Las entradas ya vienen filtradas y agrupadas
-- por la pantalla: aca solo se dibujan.

local function pickRowView(C: any, entry: any, highlighted: boolean, inner: number): any
	local tokens = C.tokens
	local theme = C.theme
	local S = tokens.structure
	local valueW = math.floor(inner * 0.46)
	local fieldW = math.floor(inner * 0.14)
	-- El ancho util descuenta el padding de la fila y los dos gaps: si no, el
	-- detalle se sale del panel (mismo calculo que el picker de acciones).
	local detailW = inner - valueW - fieldW - tokens.space.sm * 2 - S.padH * 2
	if detailW < 0 then detailW = 0 end
	return ui.row({
		key = "st:pick-row:" .. tostring(entry.id or entry.value),
		width = inner,
		height = S.pickRowH,
		paddingH = S.padH,
		gap = tokens.space.sm,
		align = "center",
		fill = if highlighted then theme.alpha("primary", 0.16) else theme.alpha("surface_container", 0.25),
		radius = tokens.radius.sm,
		tooltip = tostring(entry.value or "") .. " — " .. tostring(entry.field or ""),
		onClick = function() C.onPickChoose(entry) end,
	}, {
		ui.label({
			text = tostring(entry.value or ""),
			fontSize = tokens.font.small,
			color = if highlighted then theme.text() else theme.muted(),
			maxWidth = valueW,
			maxLines = 1,
		}),
		ui.label({
			text = tostring(entry.field or ""),
			fontSize = tokens.font.micro,
			color = theme.accent(),
			maxWidth = fieldW,
			maxLines = 1,
		}),
		ui.label({
			text = tostring(entry.detail or ""),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = detailW,
			maxLines = 1,
		}),
	})
end

local function pickGroupHead(C: any, text: string, inner: number): any
	local tokens = C.tokens
	local S = tokens.structure
	return ui.row({ key = "st:pick-group:" .. text, width = inner, height = S.pickGroupH, paddingH = S.padH, align = "center" }, {
		ui.label({
			text = text,
			fontSize = tokens.font.micro,
			fontWeight = "bold",
			color = C.theme.dim(),
			width = inner - S.padH * 2,
			maxWidth = inner - S.padH * 2,
			maxLines = 1,
		}),
	})
end

local function pickerView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local S = tokens.structure
	local picker = C.picker
	local width = C.layout.structureFormW()
	local inner = width - S.padH * 2
	if inner < 0 then inner = 0 end
	local isMap = C.rootInfo ~= nil and C.rootInfo.kind == "map"
	local height = C.layout.structureFormH(isMap)
	-- Alto de la lista: lo que queda despues del encabezado, el buscador, el
	-- aviso, el paginador y el pie. El picker ocupa la columna del formulario,
	-- no se dibuja encima.
	local pagerH = tokens.umbriel.pagerH
	local listH = height - S.pickHeadH - S.pickSearchH - S.pickGroupH - pagerH - S.gap * 4
	if listH < 0 then listH = 0 end
	local status = picker.status
	-- Las acciones van en el encabezado: si el host no recorta el scroll, los
	-- botones siguen visibles (misma decision que B4c).
	local head: { any } = {
		ui.label({
			text = C.tr("umbriel.match.title", { field = tostring(picker.field or "") }),
			fontSize = tokens.font.label,
			fontWeight = "bold",
			color = theme.text(),
			maxWidth = inner - S.pickW * 2,
			maxLines = 1,
		}),
	}
	if status == "ready" then
		local countKey = if picker.total == 1 then "umbriel.match.countOne" else "umbriel.match.count"
		table.insert(head, chip(C, C.tr(countKey, { count = tostring(picker.total or 0) }), "accent", S.pickW))
	end
	table.insert(head, ui.spacer({ flexGrow = 1 }))
	if status == "error" then
		table.insert(head, ui.button({
			key = "st:pick:retry",
			text = C.tr("umbriel.match.retry"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onPickRetry() end,
		}))
	end
	table.insert(head, ui.button({
		key = "st:pick:up",
		glyph = "arrow-up",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("umbriel.match.up"),
		enabled = status == "ready",
		onClick = function() C.onPickStep(-1) end,
	}))
	table.insert(head, ui.button({
		key = "st:pick:down",
		glyph = "arrow-down",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("umbriel.match.down"),
		enabled = status == "ready",
		onClick = function() C.onPickStep(1) end,
	}))
	table.insert(head, ui.button({
		key = "st:pick:manual",
		text = C.tr("umbriel.match.manual"),
		controlSize = "sm",
		variant = "secondary",
		onClick = function() C.onPickManual() end,
	}))
	table.insert(head, ui.button({
		key = "st:pick:close",
		text = C.tr("umbriel.match.back"),
		controlSize = "sm",
		variant = "ghost",
		onClick = function() C.onPickClose() end,
	}))
	local children: { any } = {
		ui.row({ key = "st:pick:head", width = width, height = S.pickHeadH, paddingH = S.padH, gap = tokens.space.sm, align = "center" }, head),
		ui.row({ key = "st:pick:search", width = width, height = S.pickSearchH, paddingH = S.padH, align = "center" }, {
			ui.input({
				key = "st:pick:input",
				width = inner,
				controlSize = "sm",
				fontSize = tokens.font.small,
				value = picker.query,
				placeholder = C.tr("umbriel.match.search"),
				submitOnEnter = true,
				onChange = function(text: any) C.onPickQuery(tostring(text or "")) end,
				onSubmit = function(text: any)
					C.onPickQuery(tostring(text or ""))
					-- Enter en el buscador elige el resaltado: es el Enter del
					-- picker sin depender de `capture_keys`.
					C.onPickConfirm()
				end,
			}),
		}),
	}
	local bodyRows: { any } = {}
	local pagerRow: any = nil
	if status == "loading" then
		table.insert(bodyRows, ui.row({ width = inner, height = S.pickRowH * 2, align = "center" }, {
			ui.label({ text = C.tr("umbriel.match.loading"), fontSize = tokens.font.small, color = theme.muted(), maxWidth = inner, maxLines = 2 }),
		}))
	elseif status == "error" then
		table.insert(bodyRows, ui.column({ width = inner, gap = tokens.space.xs, paddingH = S.padH, align = "start" }, {
			ui.label({ text = C.tr("umbriel.match.error.title"), fontSize = tokens.font.small, fontWeight = "bold", color = theme.text(), maxWidth = inner - S.padH * 2, maxLines = 2 }),
			ui.label({ text = tostring(picker.message or ""), fontSize = tokens.font.micro, color = theme.muted(), maxWidth = inner - S.padH * 2, maxLines = 3 }),
		}))
	else
		-- Picker paginado (H-04): se aplanan grupos + filas y se reparten por
		-- alto; la pagina visible sigue al resaltado. El host no recorta scroll.
		local entries: { any } = {}
		local counter = 0
		for _, group in ipairs(picker.groups or {}) do
			local name = tostring(group.name or "")
			local groupKey = "umbriel.match.group." .. name
			local groupText = C.tr(groupKey)
			if groupText == nil or groupText == "" then groupText = name end
			table.insert(entries, { kind = "group", name = name, text = groupText })
			for _, entry in ipairs(group.entries or {}) do
				counter += 1
				table.insert(entries, { kind = "row", entry = entry, counter = counter, groupName = name, groupText = groupText })
			end
		end
		if #entries == 0 then
			table.insert(bodyRows, ui.row({ width = inner, height = S.pickRowH * 2, align = "center" }, {
				ui.label({ text = C.tr("umbriel.match.empty"), fontSize = tokens.font.small, color = theme.muted(), maxWidth = inner, maxLines = 2 }),
			}))
		else
			local pages = pager.paginateRows(entries, listH, S.pickGroupH, S.pickRowH, tokens.space.xxs)
			local selectedPage = 1
			for pageIndex, page in ipairs(pages) do
				for _, item in ipairs(page) do
					if item.kind == "row" and item.counter == picker.index then selectedPage = pageIndex end
				end
			end
			for _, item in ipairs(pages[selectedPage] or {}) do
				if item.kind == "group" then
					table.insert(bodyRows, pickGroupHead(C, item.text, inner))
				else
					table.insert(bodyRows, pickRowView(C, item.entry, item.counter == picker.index, inner))
				end
			end
			local function firstRowIndex(pageNumber: number): number?
				for _, item in ipairs(pages[pageNumber] or {}) do
					if item.kind == "row" then return item.counter end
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
				keyPrefix = "st:pick",
				prevKey = "st:pick:page:prev",
				nextKey = "st:pick:page:next",
				labelNodeKey = "st:pick:page:label",
				pagerKey = "st:pick:pager",
				onPage = function(pageNumber: number)
					local target = firstRowIndex(pageNumber)
					if target ~= nil then C.onPickStep(target - picker.index) end
				end,
			})
		end
	end
	table.insert(children, ui.row({ key = "st:pick:hint", width = width, height = S.pickGroupH, paddingH = S.padH, align = "center" }, {
		ui.label({
			text = C.tr("umbriel.match.hint"),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = inner,
			maxLines = 1,
		}),
	}))
	table.insert(children, ui.scroll({ key = "st:pick:list", width = width, height = listH, gap = tokens.space.xxs }, bodyRows))
	if pagerRow ~= nil then table.insert(children, pagerRow) end
	return ui.column({ key = "st:pick", width = width, height = height, gap = S.gap, align = "start" }, children)
end

-- ── picker de apps (P8c) ──────────────────────────────────────────────────
-- El campo `spawn_when_empty` abre esta lista en la columna del formulario:
-- nombre y comando de cada `.desktop` (el service ya los parseo). Elegir
-- escribe el comando en el borrador; el input sigue siendo el fallback.

local function appRowView(C: any, entry: any, highlighted: boolean, inner: number): any
	local tokens = C.tokens
	local theme = C.theme
	local S = tokens.structure
	local nameW = math.floor(inner * 0.4)
	local cmdW = inner - nameW - tokens.space.sm - S.padH * 2
	if cmdW < 0 then cmdW = 0 end
	return ui.row({
		key = "st:app-row:" .. tostring(entry.id or entry.command),
		width = inner,
		height = S.pickRowH,
		paddingH = S.padH,
		gap = tokens.space.sm,
		align = "center",
		fill = if highlighted then theme.alpha("primary", 0.16) else theme.alpha("surface_container", 0.25),
		radius = tokens.radius.sm,
		tooltip = tostring(entry.name or "") .. " — " .. tostring(entry.command or ""),
		onClick = function() C.onAppsChoose(entry) end,
	}, {
		ui.label({
			text = tostring(entry.name or ""),
			fontSize = tokens.font.small,
			color = if highlighted then theme.text() else theme.muted(),
			maxWidth = nameW,
			maxLines = 1,
		}),
		ui.label({
			text = tostring(entry.command or ""),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = cmdW,
			maxLines = 1,
		}),
	})
end

local function appsPickerView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local S = tokens.structure
	local picker = C.appsPicker
	local width = C.layout.structureFormW()
	local inner = width - S.padH * 2
	if inner < 0 then inner = 0 end
	local isMap = C.rootInfo ~= nil and C.rootInfo.kind == "map"
	local height = C.layout.structureFormH(isMap)
	local pagerH = tokens.umbriel.pagerH
	local listH = height - S.pickHeadH - S.pickSearchH - S.pickGroupH - pagerH - S.gap * 4
	if listH < 0 then listH = 0 end
	local status = picker.status
	local head: { any } = {
		ui.label({
			text = C.tr("umbriel.apps.title", { field = tostring(picker.path or "") }),
			fontSize = tokens.font.label,
			fontWeight = "bold",
			color = theme.text(),
			maxWidth = inner - S.pickW * 2,
			maxLines = 1,
		}),
	}
	if status == "ready" then
		local countKey = if picker.total == 1 then "umbriel.apps.countOne" else "umbriel.apps.count"
		table.insert(head, chip(C, C.tr(countKey, { count = tostring(picker.total or 0) }), "accent", S.pickW))
	end
	table.insert(head, ui.spacer({ flexGrow = 1 }))
	if status == "error" then
		table.insert(head, ui.button({
			key = "st:apps:retry",
			text = C.tr("umbriel.apps.retry"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onAppsRetry() end,
		}))
	end
	table.insert(head, ui.button({
		key = "st:apps:up",
		glyph = "arrow-up",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("umbriel.apps.up"),
		enabled = status == "ready",
		onClick = function() C.onAppsStep(-1) end,
	}))
	table.insert(head, ui.button({
		key = "st:apps:down",
		glyph = "arrow-down",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("umbriel.apps.down"),
		enabled = status == "ready",
		onClick = function() C.onAppsStep(1) end,
	}))
	table.insert(head, ui.button({
		key = "st:apps:close",
		text = C.tr("umbriel.apps.back"),
		controlSize = "sm",
		variant = "ghost",
		onClick = function() C.onAppsClose() end,
	}))
	local children: { any } = {
		ui.row({ key = "st:apps:head", width = width, height = S.pickHeadH, paddingH = S.padH, gap = tokens.space.sm, align = "center" }, head),
		ui.row({ key = "st:apps:search", width = width, height = S.pickSearchH, paddingH = S.padH, align = "center" }, {
			ui.input({
				key = "st:apps:input",
				width = inner,
				controlSize = "sm",
				fontSize = tokens.font.small,
				value = picker.query,
				placeholder = C.tr("umbriel.apps.search"),
				submitOnEnter = true,
				onChange = function(text: any) C.onAppsQuery(tostring(text or "")) end,
				onSubmit = function(text: any)
					C.onAppsQuery(tostring(text or ""))
					C.onAppsConfirm()
				end,
			}),
		}),
	}
	local bodyRows: { any } = {}
	local pagerRow: any = nil
	if status == "loading" then
		table.insert(bodyRows, ui.row({ width = inner, height = S.pickRowH * 2, align = "center" }, {
			ui.label({ text = C.tr("umbriel.apps.loading"), fontSize = tokens.font.small, color = theme.muted(), maxWidth = inner, maxLines = 2 }),
		}))
	elseif status == "error" then
		table.insert(bodyRows, ui.column({ width = inner, gap = tokens.space.xs, paddingH = S.padH, align = "start" }, {
			ui.label({ text = C.tr("umbriel.apps.error.title"), fontSize = tokens.font.small, fontWeight = "bold", color = theme.text(), maxWidth = inner - S.padH * 2, maxLines = 2 }),
			ui.label({ text = tostring(picker.message or ""), fontSize = tokens.font.micro, color = theme.muted(), maxWidth = inner - S.padH * 2, maxLines = 3 }),
		}))
	else
		-- Picker de apps paginado (H-04): misma medicion que el de `match`.
		local entries: { any } = {}
		for index, entry in ipairs(picker.entries or {}) do
			table.insert(entries, { kind = "row", entry = entry, index = index })
		end
		if #entries == 0 then
			table.insert(bodyRows, ui.row({ width = inner, height = S.pickRowH * 2, align = "center" }, {
				ui.label({ text = C.tr("umbriel.apps.empty"), fontSize = tokens.font.small, color = theme.muted(), maxWidth = inner, maxLines = 2 }),
			}))
		else
			local pages = pager.paginateRows(entries, listH, S.pickRowH, S.pickRowH, tokens.space.xxs)
			local selectedPage = 1
			for pageIndex, page in ipairs(pages) do
				for _, item in ipairs(page) do
					if item.index == picker.index then selectedPage = pageIndex end
				end
			end
			for _, item in ipairs(pages[selectedPage] or {}) do
				table.insert(bodyRows, appRowView(C, item.entry, item.index == picker.index, inner))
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
				keyPrefix = "st:apps",
				prevKey = "st:apps:page:prev",
				nextKey = "st:apps:page:next",
				labelNodeKey = "st:apps:page:label",
				pagerKey = "st:apps:pager",
				onPage = function(pageNumber: number)
					local target = firstRowIndex(pageNumber)
					if target ~= nil then C.onAppsStep(target - picker.index) end
				end,
			})
		end
	end
	table.insert(children, ui.row({ key = "st:apps:hint", width = width, height = S.pickGroupH, paddingH = S.padH, align = "center" }, {
		ui.label({
			text = C.tr("umbriel.apps.hint"),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = inner,
			maxLines = 1,
		}),
	}))
	table.insert(children, ui.scroll({ key = "st:apps:list", width = width, height = listH, gap = tokens.space.xxs }, bodyRows))
	if pagerRow ~= nil then table.insert(children, pagerRow) end
	return ui.column({ key = "st:apps", width = width, height = height, gap = S.gap, align = "start" }, children)
end

local function formView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local S = tokens.structure
	local width = C.layout.structureFormW()
	local isMap = C.rootInfo ~= nil and C.rootInfo.kind == "map"
	-- Picker de apps abierto (P8c): reemplaza la columna del formulario.
	if type(C.appsPicker) == "table" and C.appsPicker.open then return appsPickerView(C) end
	-- Picker de `match` abierto (B3d): ocupa la columna del formulario con su
	-- mismo alto. La cabecera y las otras dos columnas no cambian.
	if type(C.picker) == "table" and C.picker.open then return pickerView(C) end
	-- El banner del trial es global (lo dibuja el shell), asi que el
	-- formulario usa todo el cuerpo que le queda.
	local formH = C.layout.structureFormH(isMap)
	local children: { any } = {}
	if isMap then
		table.insert(children, ui.row({
			width = width,
			height = S.nameH,
			paddingH = S.padH,
			gap = S.gap,
			align = "center",
		}, {
			ui.label({ text = C.tr("umbriel.structure.name"), fontSize = tokens.font.small, color = theme.muted(), maxWidth = C.layout.structureFieldLabelW(), maxLines = 1 }),
			ui.row({ width = S.controlW, justify = "end", align = "center" }, {
				ui.input({
					key = "st:name",
					width = S.controlW,
					controlSize = "sm",
					fontSize = tokens.font.small,
					value = C.state.name,
					submitOnEnter = false,
					onChange = function(text: any) C.onName(tostring(text or "")) end,
				}),
			}),
		}))
	end
	if C.draft == nil then
		table.insert(children, ui.column({ width = width, height = formH, gap = tokens.space.sm, align = "center", justify = "center" }, {
			ui.label({ text = C.tr("umbriel.structure.empty"), fontSize = tokens.font.small, color = theme.muted(), maxWidth = width, maxLines = 2, textAlign = "center" }),
		}))
		return ui.column({ width = width, height = C.layout.bodyH(), gap = S.gap, align = "start" }, children)
	end
	-- Filas aplanadas (grupo/campo) y paginadas por alto: dentro de un
	-- `ui.scroll` el host no reparte anchos y recorta la columna del control.
	local entries: { any } = {}
	local order, buckets = groupsOf(C.fields or {})
	for _, group in ipairs(order) do
		table.insert(entries, { kind = "group", name = group })
		for _, field in ipairs(buckets[group]) do
			table.insert(entries, { kind = "field", field = field })
		end
	end
	local pagerH = tokens.umbriel.pagerH
	local stride = S.fieldH + 2
	local perPage = math.floor((formH - pagerH) / stride)
	if perPage < 1 then perPage = 1 end
	local pages = math.max(1, math.ceil(#entries / perPage))
	local pageNumber = tonumber(C.state.fieldPage) or 1
	if pageNumber < 1 then pageNumber = 1 end
	if pageNumber > pages then pageNumber = pages end
	local first = (pageNumber - 1) * perPage + 1
	local last = math.min(#entries, first + perPage - 1)
	local rows: { any } = {}
	for index = first, last do
		local entry = entries[index]
		if entry.kind == "group" then
			table.insert(rows, ui.row({
				key = "st:group:" .. entry.name,
				width = width,
				height = S.groupH,
				paddingH = S.padH,
				align = "center",
			}, {
				ui.label({
					text = label(C, C.structures.groupLabelKey(entry.name), entry.name),
					fontSize = tokens.font.micro,
					fontWeight = "bold",
					color = theme.muted(),
					width = width - S.padH * 2,
					maxWidth = width - S.padH * 2,
					maxLines = 1,
				}),
			}))
		else
			table.insert(rows, fieldRow(C, entry.field, C.draft))
		end
	end
	table.insert(children, ui.column({ key = "st:form:" .. tostring(C.rootInfo and C.rootInfo.id or ""), width = width, height = formH - pagerH, gap = tokens.space.xxs, align = "start" }, rows))
	table.insert(children, ui.row({
		width = width,
		height = pagerH,
		align = "center",
		justify = "space_between",
	}, {
		ui.button({
			key = "st:field-prev",
			glyph = "chevron-left",
			controlSize = "sm",
			variant = "ghost",
			enabled = pageNumber > 1,
			tooltip = C.tr("umbriel.structure.page.prev"),
			onClick = function() C.onFieldPage(-1) end,
		}),
		ui.label({
			text = C.tr("umbriel.structure.page.label", { page = tostring(pageNumber), pages = tostring(pages) }),
			fontSize = tokens.font.micro,
			color = theme.muted(),
			maxLines = 1,
		}),
		ui.button({
			key = "st:field-next",
			glyph = "chevron-right",
			controlSize = "sm",
			variant = "ghost",
			enabled = pageNumber < pages,
			tooltip = C.tr("umbriel.structure.page.next"),
			onClick = function() C.onFieldPage(1) end,
		}),
	}))
	return ui.column({ width = width, height = C.layout.bodyH(), gap = S.gap, align = "start" }, children)
end

-- Cuerpo: raices + items + formulario, o el estado (cargando/error).
function M.body(C: any): any
	local tokens = C.tokens
	local data = C.data
	-- Pedido de descarte pendiente: reemplaza el cuerpo hasta que el usuario
	-- elija (Cancelar conserva el borrador).
	if type(C.state) == "table" and type(C.state.pending) == "table" then
		return discardView(C)
	end
	if type(data) ~= "table" or data.status == "loading" then
		return stateView(C, C.tr("umbriel.structure.loading"), C.tr("umbriel.structure.loadingDesc"))
	end
	if data.status == "error" then
		return stateView(C, C.tr("umbriel.structure.error.title"), tostring(data.message or ""), true)
	end
	local roots = C.roots or {}
	if #roots == 0 then
		return stateView(C, C.tr("umbriel.structure.error.schema"), C.tr("umbriel.structure.error.schemaDesc"))
	end
	local items: { any } = {}
	local value = C.value
	if type(value) ~= "table" then value = data.value end
	if type(value) == "table" and C.rootInfo ~= nil then
		items = C.structures.items(value, C.rootInfo)
	end
	return ui.row({ width = C.layout.innerW(), height = C.layout.bodyH(), gap = tokens.structure.gap, align = "start", justify = "start" }, {
		rootsView(C, roots),
		itemsView(C, items),
		formView(C),
	})
end

return M
