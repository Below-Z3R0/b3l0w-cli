--!strict
-- Pagina de atajos de Umbriel (B4): pestañas Keybinds / Global shortcuts,
-- lista agrupada, formulario de texto y guardado explicito.
--
-- Modulo sin host: `ui`, `theme`, `tokens`, `layout`, el traductor y el modulo
-- puro `keybinds` llegan en `C`. No escribe nada: cada accion delega en los
-- callbacks de `C`, y el service es el unico que habla con el backend.
--
-- B4b agrego la captura fisica del chord. B4c agrega el picker de acciones:
-- la lista sale de `umbriel msg --help` (parseada por el service en el modulo
-- puro `actions`) y el campo Accion deja de ser un nombre de memoria. El input
-- de texto sigue como "Escribir a mano" para acciones con argumentos.
--
-- Teclado del picker: la busqueda es un `ui.input` (filtrar tipeando y Enter
-- por `onSubmit`), y las flechas quedan FUERA de `capture_keys` a proposito
-- (plugin.toml:60-63: declararlas rompe el cursor de los campos de texto), por
-- eso el paso arriba/abajo tambien esta como boton.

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
	local width = maxWidth or tokens.keybinds.labelW
	return ui.row({
		height = tokens.keybinds.chipH,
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
			key = "kb:retry",
			text = C.tr("umbriel.keybinds.retry"),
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

-- Cabecera: volver a Umbriel, titulo, contador, avisos y guardar. El guardado
-- es explicito: no hay escritura por tecla ni al cambiar de campo.
function M.header(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local children: { any } = {
		ui.button({
			key = "kb:back",
			glyph = "arrow-left",
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("umbriel.keybinds.back"),
			onClick = function() C.onBack() end,
		}),
		ui.label({ text = C.tr("umbriel.keybinds.title"), fontSize = tokens.font.title, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
	}
	local count = 0
	local countKey = "umbriel.keybinds.countOne"
	if C.mode == "global" then
		count = C.keybinds.globalCount(C.gdoc)
		countKey = "umbriel.keybinds.countOne"
		if count ~= 1 then countKey = "umbriel.keybinds.count" end
	else
		count = C.keybinds.count(C.doc)
		countKey = "umbriel.keybinds.countOne"
		if count ~= 1 then countKey = "umbriel.keybinds.count" end
	end
	table.insert(children, chip(C, C.tr(countKey, { count = tostring(count) }), "accent"))
	table.insert(children, ui.spacer({ flexGrow = 1 }))
	if C.state.dirty then
		table.insert(children, chip(C, C.tr("umbriel.keybinds.dirty"), "warn"))
	end
	if type(C.errorText) == "string" and C.errorText ~= "" then
		table.insert(children, chip(C, C.errorText, "danger", tokens.umbriel.searchW))
	end
	table.insert(children, ui.button({
		key = "kb:save",
		text = C.tr("umbriel.keybinds.save"),
		controlSize = "sm",
		variant = "secondary",
		enabled = C.state.dirty == true and C.draft ~= nil,
		onClick = function() C.onSave() end,
	}))
	for _, action in ipairs(C.trailing or {}) do table.insert(children, action) end
	return ui.row({ height = C.layout.headerH, gap = tokens.space.sm, align = "center" }, children)
end

-- Pestañas: Keybinds y Global shortcuts. La activa lleva fill y borde.
local function tabsView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local K = tokens.keybinds
	local function tab(key: string, text: string): any
		local active = C.mode == key
		return ui.row({
			key = "kb:tab:" .. key,
			width = K.labelW,
			height = K.tabsH,
			align = "center",
			justify = "center",
			fill = if active then theme.alpha("primary", 0.14) else nil,
			radius = tokens.radius.sm,
			border = if active then theme.alpha("primary", 0.35) else nil,
			borderWidth = if active then 1 else nil,
			onClick = function() C.onTab(key) end,
		}, {
			ui.label({
				text = text,
				fontSize = tokens.font.small,
				color = if active then theme.accent() else theme.muted(),
				maxWidth = K.labelW,
				maxLines = 1,
				textAlign = "center",
			}),
		})
	end
	return ui.row({ key = "kb:tabs", height = K.tabsH, gap = tokens.space.sm, align = "center" }, {
		tab("keybinds", C.tr("umbriel.keybinds.tab.keybinds")),
		tab("global", C.tr("umbriel.keybinds.tab.global")),
	})
end

-- ── lista ──────────────────────────────────────────────────────────────────

local function listRow(C: any, key: string, title: string, detail: string, selected: boolean): any
	local tokens = C.tokens
	local theme = C.theme
	local K = tokens.keybinds
	local textW = K.listW - K.padH * 2
	-- Dos columnas: chord/par a la izquierda, accion/chord a la derecha. El
	-- ancho se calcula: el host no reparte anchos entre hijos de un scroll.
	local titleW = math.floor(textW * 0.44)
	local detailW = textW - titleW - tokens.space.sm
	return ui.row({
		key = key,
		width = K.listW,
		height = K.rowH,
		paddingH = K.padH,
		gap = tokens.space.sm,
		align = "center",
		fill = if selected then theme.alpha("surface_container_high", 0.7) else theme.alpha("surface_container", 0.25),
		radius = tokens.radius.sm,
		tooltip = title .. " · " .. detail,
		onClick = function() C.onSelect(key) end,
	}, {
		ui.label({
			text = title,
			fontSize = tokens.font.small,
			color = if selected then theme.text() else theme.muted(),
			maxWidth = titleW,
			maxLines = 1,
		}),
		ui.label({
			text = detail,
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = detailW,
			maxLines = 1,
		}),
	})
end

local function groupHead(C: any, text: string): any
	local tokens = C.tokens
	local theme = C.theme
	local K = tokens.keybinds
	return ui.row({ key = "kb:group:" .. text, width = K.listW, height = K.groupH, paddingH = K.padH, align = "center" }, {
		ui.label({
			text = text,
			fontSize = tokens.font.micro,
			fontWeight = "bold",
			color = theme.dim(),
			width = K.listW - K.padH * 2,
			maxWidth = K.listW - K.padH * 2,
			maxLines = 1,
		}),
	})
end

-- Filas aplanadas de la lista (encabezado de grupo + fila) para paginar por
-- alto. Cada entrada lleva su alto: el host no reparte altos dentro del scroll
-- y una pagina con las filas justas no se sale del cuerpo.
local function keybindEntries(C: any): { any }
	local entries: { any } = {}
	for _, group in ipairs(C.groups) do
		local text = group.name
		if C.keybinds.isDefaultSubmap(group.name) then text = C.tr("umbriel.keybinds.submapDefault") end
		table.insert(entries, { kind = "group", key = "kb:group:" .. text, text = text })
		for _, entry in ipairs(group.entries) do
			table.insert(entries, {
				kind = "row",
				key = "kb:row:" .. entry.chord,
				title = entry.chord,
				detail = entry.action,
				selected = C.state.selected == entry.chord,
			})
		end
	end
	return entries
end

local function globalEntries(C: any): { any }
	local entries: { any } = {}
	for _, group in ipairs(C.globalGroups) do
		table.insert(entries, { kind = "group", key = "kb:group:" .. group.app, text = group.app })
		for _, entry in ipairs(group.entries) do
			local key = entry.app .. "." .. entry.id
			table.insert(entries, {
				kind = "row",
				key = "kb:grow:" .. key,
				title = key,
				detail = entry.chord,
				selected = C.state.globalKey == key,
			})
		end
	end
	return entries
end

local function paginateRows(entries: { any }, available: number, groupH: number, rowH: number, gap: number): { any }
	local pages: { any } = {}
	local current: { any } = {}
	local used = 0
	local index = 1
	local function heightOf(entry: any): number
		if entry.kind == "group" then return groupH end
		return rowH
	end
	while index <= #entries do
		local entry = entries[index]
		local height = heightOf(entry)
		local need = height + (if #current > 0 then gap else 0)
		-- Un encabezado de grupo no queda solo al pie de la pagina: se exige
		-- lugar para el encabezado y la primera fila que lo sigue.
		if entry.kind == "group" and index < #entries then
			need += heightOf(entries[index + 1]) + gap
		end
		if #current > 0 and used + need > available then
			table.insert(pages, current)
			current = {}
			used = 0
		else
			if #current > 0 then used += gap end
			used += height
			table.insert(current, entry)
			index += 1
		end
	end
	if #current > 0 then table.insert(pages, current) end
	if #pages == 0 then table.insert(pages, {}) end
	return pages
end

local function listView(C: any): any
	local tokens = C.tokens
	local K = tokens.keybinds
	local entries = keybindEntries(C)
	if C.mode == "global" then entries = globalEntries(C) end
	local confirm = C.state.confirm == true
	local deleteText = C.tr("umbriel.keybinds.delete")
	if confirm then deleteText = C.tr("umbriel.keybinds.deleteConfirm") end
	-- La lista se pagina: el host no recorta el alto de `ui.scroll` ni dibuja
	-- barra, asi que una lista larga (~400 atajos) se salia del panel. Cada
	-- pagina entra completa en `keybindsListH` menos el paginador.
	local available = C.layout.keybindsListH() - K.pagerH - K.gap
	if available < K.rowH then available = K.rowH end
	local pages = paginateRows(entries, available, K.groupH, K.rowH, tokens.space.xxs)
	local selectedPage = 1
	for pageIndex, page in ipairs(pages) do
		for _, entry in ipairs(page) do
			if entry.kind == "row" and entry.selected then selectedPage = pageIndex end
		end
	end
	local pageNumber = tonumber(C.state.listPage)
	if pageNumber == nil then pageNumber = selectedPage end
	if pageNumber < 1 then pageNumber = 1 end
	if pageNumber > #pages then pageNumber = #pages end
	local pageRows: { any } = {}
	for _, entry in ipairs(pages[pageNumber] or {}) do
		if entry.kind == "group" then
			table.insert(pageRows, groupHead(C, entry.text))
		else
			table.insert(pageRows, listRow(C, entry.key, entry.title, entry.detail, entry.selected))
		end
	end
	if #entries == 0 then
		pageRows = { ui.label({
			text = C.tr("umbriel.keybinds.empty"),
			fontSize = tokens.font.small,
			color = C.theme.muted(),
			maxWidth = K.listW - K.padH * 2,
			maxLines = 3,
		}) }
	end
	local revealKey: string? = nil
	if C.mode == "global" then
		if C.state.globalKey ~= nil then revealKey = "kb:grow:" .. tostring(C.state.globalKey) end
	elseif C.state.selected ~= nil then
		revealKey = "kb:row:" .. tostring(C.state.selected)
	end
	return ui.column({ width = K.listW, height = C.layout.bodyH() - K.tabsH - K.gap, gap = K.gap, align = "start" }, {
		ui.label({
			text = C.tr("umbriel.keybinds.list"),
			fontSize = tokens.font.micro,
			fontWeight = "bold",
			color = C.theme.muted(),
			height = K.headH,
			maxLines = 1,
		}),
		ui.scroll({ key = "kb:list", width = K.listW, height = available, gap = tokens.space.xxs, revealKey = revealKey }, pageRows),
		ui.row({ key = "kb:pager", width = K.listW, height = K.pagerH, align = "center", justify = "space_between" }, {
			ui.button({
				key = "kb:page:prev",
				glyph = "chevron-left",
				controlSize = "sm",
				variant = "ghost",
				enabled = pageNumber > 1,
				tooltip = C.tr("umbriel.page.prev"),
				onClick = function()
					if C.onListPage ~= nil then C.onListPage(pageNumber - 1) end
				end,
			}),
			ui.label({
				key = "kb:page:label",
				text = C.tr("umbriel.page.label", { page = tostring(pageNumber), pages = tostring(#pages) }),
				fontSize = tokens.font.micro,
				color = C.theme.muted(),
				maxLines = 1,
			}),
			ui.button({
				key = "kb:page:next",
				glyph = "chevron-right",
				controlSize = "sm",
				variant = "ghost",
				enabled = pageNumber < #pages,
				tooltip = C.tr("umbriel.page.next"),
				onClick = function()
					if C.onListPage ~= nil then C.onListPage(pageNumber + 1) end
				end,
			}),
		}),
		ui.button({
			key = "kb:add",
			text = C.tr("umbriel.keybinds.add"),
			width = K.listW,
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onAdd() end,
		}),
		ui.button({
			key = "kb:delete",
			text = deleteText,
			width = K.listW,
			controlSize = "sm",
			variant = "ghost",
			enabled = C.state.selected ~= nil or C.state.globalKey ~= nil,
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

-- ── formulario ─────────────────────────────────────────────────────────────

local function fieldRow(C: any, key: string, text: string, control: any): any
	local tokens = C.tokens
	local theme = C.theme
	local K = tokens.keybinds
	return ui.row({
		key = "kb:field:" .. key,
		width = C.layout.keybindsFormW(),
		height = K.formRowH,
		paddingH = K.padH,
		gap = K.gap,
		align = "center",
	}, {
		ui.label({
			text = text,
			fontSize = tokens.font.small,
			color = theme.text(),
			maxWidth = K.labelW,
			maxLines = 1,
		}),
		ui.spacer({ flexGrow = 1 }),
		ui.row({ width = K.controlW, justify = "end", align = "center" }, { control }),
	})
end

local function input(C: any, key: string, value: string, onChange: (any) -> (), submitOnEnter: boolean?): any
	local tokens = C.tokens
	local K = tokens.keybinds
	return ui.input({
		key = "kb:input:" .. key,
		width = K.controlW,
		controlSize = "sm",
		fontSize = tokens.font.small,
		value = value,
		submitOnEnter = submitOnEnter == true,
		onChange = function(text: any) onChange(tostring(text or "")) end,
		onSubmit = function(text: any) onChange(tostring(text or "")) end,
	})
end

-- ── campo Accion + picker (B4c) ────────────────────────────────────────────
-- El campo es input + boton "Elegir...". El input NO desaparece: es el fallback
-- para acciones con argumentos, acciones nuevas y para cuando el service no
-- pudo leer el help de Umbriel.

local function actionInput(C: any, width: number): any
	local tokens = C.tokens
	return ui.input({
		key = "kb:input:action",
		width = width,
		controlSize = "sm",
		fontSize = tokens.font.small,
		value = C.draft.action,
		submitOnEnter = false,
		onChange = function(text: any) C.onAction(tostring(text or "")) end,
		onSubmit = function(text: any) C.onAction(tostring(text or "")) end,
	})
end

local function actionRow(C: any): any
	local tokens = C.tokens
	local K = tokens.keybinds
	local inputW = K.controlW - K.pickW - tokens.space.sm
	if inputW < 0 then inputW = 0 end
	local button = ui.button({
		key = "kb:pick",
		text = C.tr("umbriel.actions.open"),
		width = K.pickW,
		controlSize = "sm",
		variant = "secondary",
		onClick = function() C.onPickOpen() end,
	})
	return fieldRow(C, "action", label(C, "umbriel.keybinds.field.action", "Action"), ui.row({
		width = K.controlW,
		gap = tokens.space.sm,
		align = "center",
		justify = "end",
	}, { actionInput(C, inputW), button }))
end

-- Aviso del fallback: con "Escribir a mano" el usuario escribe el nombre y los
-- argumentos; el picker no inventa valores.
local function manualHint(C: any): any
	local tokens = C.tokens
	local K = tokens.keybinds
	return ui.row({ key = "kb:manual", width = C.layout.keybindsFormW(), height = K.headH, paddingH = K.padH, align = "center" }, {
		ui.label({
			text = C.tr("umbriel.actions.manualHint"),
			fontSize = tokens.font.micro,
			color = C.theme.muted(),
			maxWidth = C.layout.keybindsFormW() - K.padH * 2,
			maxLines = 1,
		}),
	})
end

-- Una fila del picker: nombre, argumentos (si los lleva) y descripcion. El
-- resaltado es el que mueven las flechas y el que elige Enter.
local function pickRow(C: any, action: any, index: number, highlighted: boolean, inner: number): any
	local tokens = C.tokens
	local theme = C.theme
	local K = tokens.keybinds
	local nameW = math.floor(inner * 0.34)
	local argsW = math.floor(inner * 0.16)
	-- El ancho util descuenta el padding de la fila y los dos gaps: si no,
	-- la descripcion se sale del panel (medido en wayland-1).
	local descW = inner - nameW - argsW - tokens.space.sm * 2 - K.padH * 2
	if descW < 0 then descW = 0 end
	return ui.row({
		key = "kb:pick:row:" .. tostring(action.name),
		width = inner,
		height = K.pickRowH,
		paddingH = K.padH,
		gap = tokens.space.sm,
		align = "center",
		fill = if highlighted then theme.alpha("primary", 0.16) else theme.alpha("surface_container", 0.25),
		radius = tokens.radius.sm,
		tooltip = tostring(action.name) .. " " .. tostring(action.args or "") .. " — " .. tostring(action.desc or ""),
		onClick = function() C.onPickAction(action) end,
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

local function pickGroupHead(C: any, text: string, inner: number): any
	local tokens = C.tokens
	return ui.row({ key = "kb:pick:group:" .. text, width = inner, height = tokens.keybinds.groupH, paddingH = tokens.keybinds.padH, align = "center" }, {
		ui.label({
			text = text,
			fontSize = tokens.font.micro,
			fontWeight = "bold",
			color = C.theme.dim(),
			width = inner - tokens.keybinds.padH * 2,
			maxWidth = inner - tokens.keybinds.padH * 2,
			maxLines = 1,
		}),
	})
end

-- Picker completo: encabezado con contador, buscador, lista agrupada y pie con
-- el paso arriba/abajo y el fallback de texto. Reemplaza al formulario en la
-- misma columna y con el mismo alto: nada se dibuja encima de otra pagina.
local function pickerView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local K = tokens.keybinds
	local width = C.layout.keybindsFormW()
	local inner = width - K.padH * 2
	if inner < 0 then inner = 0 end
	local height = C.layout.keybindsFormH(C.conflict ~= nil)
	-- Alto de la lista: lo que queda del formulario despues del encabezado, el
	-- buscador, el aviso de teclas, el paginador y el pie.
	local pagerH = K.pagerH
	local listH = height - K.buttonH - K.pickSearchH - K.headH - pagerH - K.gap * 4
	if listH < 0 then listH = 0 end
	local status = C.picker.status
	-- Las acciones del picker van en la CABECERA: si el host no recorta el
	-- scroll (la lista de atajos ya se sale del panel), los botones siguen
	-- visibles y el pie no queda fuera de alcance.
	local head: { any } = {
		ui.label({
			text = C.tr("umbriel.actions.title"),
			fontSize = tokens.font.label,
			fontWeight = "bold",
			color = theme.text(),
			maxWidth = inner - K.pickW * 3,
			maxLines = 1,
		}),
	}
	if status == "ready" then
		table.insert(head, chip(C, C.tr("umbriel.actions.count", { count = tostring(C.picker.total) }), "accent", K.pickW))
	end
	table.insert(head, ui.spacer({ flexGrow = 1 }))
	if status == "error" then
		table.insert(head, ui.button({
			key = "kb:pick:retry",
			text = C.tr("umbriel.actions.retry"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onActionsRetry() end,
		}))
	end
	table.insert(head, ui.button({
		key = "kb:pick:up",
		glyph = "arrow-up",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("umbriel.actions.up"),
		enabled = status == "ready",
		onClick = function() C.onPickStep(-1) end,
	}))
	table.insert(head, ui.button({
		key = "kb:pick:down",
		glyph = "arrow-down",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("umbriel.actions.down"),
		enabled = status == "ready",
		onClick = function() C.onPickStep(1) end,
	}))
	table.insert(head, ui.button({
		key = "kb:pick:manual",
		text = C.tr("umbriel.actions.manual"),
		controlSize = "sm",
		variant = "secondary",
		onClick = function() C.onPickManual() end,
	}))
	table.insert(head, ui.button({
		key = "kb:pick:close",
		text = C.tr("umbriel.actions.back"),
		controlSize = "sm",
		variant = "ghost",
		onClick = function() C.onPickClose() end,
	}))
	local children: { any } = {
		ui.row({ key = "kb:pick:head", width = width, height = K.buttonH, paddingH = K.padH, gap = tokens.space.sm, align = "center" }, head),
		ui.row({ key = "kb:pick:search", width = width, height = K.pickSearchH, paddingH = K.padH, align = "center" }, {
			ui.input({
				key = "kb:pick:input",
				width = inner,
				controlSize = "sm",
				fontSize = tokens.font.small,
				value = C.picker.query,
				placeholder = C.tr("umbriel.actions.search"),
				submitOnEnter = true,
				onChange = function(text: any) C.onPickQuery(tostring(text or "")) end,
				onSubmit = function(text: any)
					C.onPickQuery(tostring(text or ""))
					-- Enter en el buscador elige el resaltado: es el Enter del picker
					-- sin declarar Return en `capture_keys` (rompe los campos).
					C.onPickConfirm()
				end,
			}),
		}),
	}
	local bodyRows: { any } = {}
	local pagerRow: any = nil
	if status == "loading" then
		table.insert(bodyRows, ui.row({ width = inner, height = K.rowH * 2, align = "center" }, {
			ui.label({ text = C.tr("umbriel.actions.loading"), fontSize = tokens.font.small, color = theme.muted(), maxWidth = inner, maxLines = 2 }),
		}))
	elseif status == "error" then
		table.insert(bodyRows, ui.column({ width = inner, gap = tokens.space.xs, paddingH = K.padH, align = "start" }, {
			ui.label({ text = C.tr("umbriel.actions.error.title"), fontSize = tokens.font.small, fontWeight = "bold", color = theme.text(), maxWidth = inner - K.padH * 2, maxLines = 2 }),
			ui.label({ text = tostring(C.picker.message or ""), fontSize = tokens.font.micro, color = theme.muted(), maxWidth = inner - K.padH * 2, maxLines = 3 }),
		}))
	else
		-- Picker paginado (H-04): hasta 194 acciones no pueden ir en un scroll
		-- que el host no recorta. Se aplana grupo + filas y se reparte por
		-- alto; la pagina visible sigue al resaltado.
		local entries: { any } = {}
		local counter = 0
		for _, group in ipairs(C.picker.groups) do
			local name = tostring(group.name)
			table.insert(entries, { kind = "group", name = name, text = name })
			for _, action in ipairs(group.entries) do
				counter += 1
				table.insert(entries, { kind = "row", action = action, counter = counter, groupName = name })
			end
		end
		if #entries == 0 then
			table.insert(bodyRows, ui.row({ width = inner, height = K.rowH * 2, align = "center" }, {
				ui.label({ text = C.tr("umbriel.actions.empty"), fontSize = tokens.font.small, color = theme.muted(), maxWidth = inner, maxLines = 2 }),
			}))
		else
			local pages = pager.paginateRows(entries, listH, K.groupH, K.pickRowH, tokens.space.xxs)
			local selectedPage = 1
			for pageIndex, page in ipairs(pages) do
				for _, item in ipairs(page) do
					if item.kind == "row" and item.counter == C.picker.index then selectedPage = pageIndex end
				end
			end
			for _, item in ipairs(pages[selectedPage] or {}) do
				if item.kind == "group" then
					table.insert(bodyRows, pickGroupHead(C, item.text, inner))
				else
					table.insert(bodyRows, pickRow(C, item.action, item.counter, item.counter == C.picker.index, inner))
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
				keyPrefix = "kb:pick",
				prevKey = "kb:pick:prev",
				nextKey = "kb:pick:next",
				labelNodeKey = "kb:pick:page",
				pagerKey = "kb:pick:pager",
				onPage = function(pageNumber: number)
					local target = firstRowIndex(pageNumber)
					if target ~= nil then C.onPickStep(target - C.picker.index) end
				end,
			})
		end
	end
	table.insert(children, ui.row({ key = "kb:pick:hint", width = width, height = K.headH, paddingH = K.padH, align = "center" }, {
		ui.label({
			text = C.tr("umbriel.actions.hint"),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = inner,
			maxLines = 1,
		}),
	}))
	table.insert(children, ui.scroll({ key = "kb:pick:list", width = width, height = listH, gap = tokens.space.xxs }, bodyRows))
	if pagerRow ~= nil then table.insert(children, pagerRow) end
	return ui.column({ key = "kb:pick", width = width, height = height, gap = K.gap, align = "start" }, children)
end

-- ── captura fisica del chord (B4b) ─────────────────────────────────────────
-- El boton Capturar arma la espera y el boton Cancelar la desarma: el host
-- entrega la pulsacion por `onKey` (screen.onKey) y ahi se normaliza. Escape
-- NO llega por `capture_keys` (el host lo reserva para cerrar el panel), asi
-- que el boton sigue siendo la salida visible; el camino de Escape en el
-- shell queda para cuando el host lo entregue.
--
-- Mientras se captura, el input se deshabilita y muestra el texto del estado:
-- el chord que se va a guardar es el que llego del teclado, no lo que quede
-- tipeado en el campo.

local function capturing(C: any, target: string): boolean
	return C.capturing == true and C.captureTarget == target
end

-- Estado de la captura: debajo del campo, para que se lea aunque el input
-- deshabilitado recorte su placeholder.
local function captureHint(C: any): any
	local tokens = C.tokens
	local K = tokens.keybinds
	return ui.row({ key = "kb:capture-state", width = K.controlW, paddingH = K.padH, align = "center" }, {
		ui.label({
			text = C.tr("umbriel.keybinds.capturing"),
			fontSize = tokens.font.micro,
			color = C.theme.accent(),
			maxWidth = K.controlW - K.padH * 2,
			maxLines = 1,
		}),
	})
end

-- Fila del chord: input + boton Capturar/Cancelar. El ancho del input sale
-- del control y del boton, nunca de un literal.
local function chordRow(C: any, fieldKey: string, fieldLabel: string, target: string, value: string, onChange: (string) -> ()): any
	local tokens = C.tokens
	local K = tokens.keybinds
	local active = capturing(C, target)
	local inputW = K.controlW - K.captureW - tokens.space.sm
	if inputW < 0 then inputW = 0 end
	local field = ui.input({
		key = "kb:input:" .. fieldKey,
		width = inputW,
		controlSize = "sm",
		fontSize = tokens.font.small,
		value = if active then "" else value,
		placeholder = if active then C.tr("umbriel.keybinds.capturing") else nil,
		enabled = not active,
		submitOnEnter = false,
		onChange = function(text: any)
			if active then return end
			onChange(tostring(text or ""))
		end,
		onSubmit = function(text: any)
			if active then return end
			onChange(tostring(text or ""))
		end,
	})
	local button = ui.button({
		key = "kb:capture:" .. target,
		text = C.tr(if active then "umbriel.keybinds.captureCancel" else "umbriel.keybinds.capture"),
		width = K.captureW,
		controlSize = "sm",
		variant = if active then "primary" else "secondary",
		selected = active,
		onClick = function() C.onCapture(target) end,
	})
	return fieldRow(C, fieldKey, fieldLabel, ui.row({
		width = K.controlW,
		gap = tokens.space.sm,
		align = "center",
		justify = "end",
	}, { field, button }))
end

-- Conflictos: el chord ya esta tomado en el mismo submapa. Se ve arriba del
-- formulario y Guardar no escribe (lo decide el panel antes de publicar).
local function bannerView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local K = tokens.keybinds
	local width = C.layout.keybindsFormW()
	local inner = width - K.padH * 2 - tokens.font.label - tokens.space.sm * 3
	if inner < 0 then inner = 0 end
	return ui.row({
		key = "kb:conflict",
		width = width,
		height = K.bannerH,
		paddingH = K.padH,
		gap = tokens.space.sm,
		align = "center",
		fill = theme.alpha("surface_container_high", 0.7),
		radius = tokens.radius.sm,
		border = theme.alpha("error", 0.4),
		borderWidth = 1,
	}, {
		ui.glyph({ name = "alert-triangle", size = tokens.font.label, color = theme.danger() }),
		ui.label({
			text = tostring(C.conflict),
			fontSize = tokens.font.small,
			color = theme.text(),
			maxWidth = inner,
			maxLines = 1,
		}),
	})
end

-- Chips de submapa: los que ya existen en el mapa, en orden. Uno nuevo se
-- escribe en el input; el chip solo cambia el submapa del borrador.
local function submapChips(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local K = tokens.keybinds
	local maxChips = 3
	local shown: { any } = {}
	local names: { string } = {}
	for _, name in ipairs(C.submaps) do
		local active = C.keybinds.submapKey(C.draft.submap) == name
		local text = name
		if C.keybinds.isDefaultSubmap(name) then text = C.tr("umbriel.keybinds.submapDefault") end
		table.insert(names, name)
		table.insert(shown, { name = name, active = active, text = text })
	end
	if #shown > maxChips then
		-- Recorta a `maxChips` sin perder el activo; el resto va en `+N`.
		local filtered: { any } = {}
		for index = 1, maxChips - 1 do
			if shown[index] ~= nil then table.insert(filtered, shown[index]) end
		end
		local activeShown = false
		for _, item in ipairs(filtered) do
			if item.active then activeShown = true end
		end
		if not activeShown then
			for _, item in ipairs(shown) do
				if item.active then
					table.insert(filtered, item)
					break
				end
			end
		end
		shown = filtered
	end
	local hidden = #names - #shown
	local chips: { any } = {}
	for _, item in ipairs(shown) do
		table.insert(chips, ui.row({
			key = "kb:submap:" .. item.name,
			height = K.chipH,
			paddingH = tokens.space.sm,
			align = "center",
			fill = if item.active then theme.alpha("primary", 0.2) else theme.alpha("surface_container_high", 0.5),
			radius = tokens.radius.pill,
			onClick = function() C.onSubmap(item.name) end,
		}, {
			ui.label({ text = item.text, fontSize = tokens.font.micro, color = if item.active then theme.accent() else theme.muted(), maxWidth = K.labelW, maxLines = 1 }),
		}))
	end
	if hidden > 0 then
		table.insert(chips, ui.row({
			key = "kb:submap-more",
			height = K.chipH,
			paddingH = tokens.space.sm,
			align = "center",
			fill = theme.alpha("surface_container_high", 0.5),
			radius = tokens.radius.pill,
			tooltip = table.concat(names, ", "),
		}, {
			ui.label({ text = "+" .. tostring(hidden), fontSize = tokens.font.micro, color = theme.muted(), maxWidth = K.labelW, maxLines = 1 }),
		}))
	end
	return ui.row({ key = "kb:submaps", width = C.layout.keybindsFormW(), height = K.chipH, paddingH = K.padH, gap = tokens.space.xs, align = "center" }, chips)
end

local function flagRows(C: any): { any }
	local tokens = C.tokens
	local rows: { any } = {}
	for _, flag in ipairs(C.keybinds.FLAGS) do
		local value = (C.draft.flags or {})[flag.key]
		local control: any
		if flag.kind == "bool" then
			control = ui.toggle({
				key = "kb:toggle:" .. flag.key,
				checked = value == true,
				onChange = function(raw: any)
					local wanted = raw
					if type(raw) == "string" then wanted = raw == "true" end
					C.onFlag(flag.key, wanted == true)
				end,
			})
		elseif flag.kind == "int" then
			local text = ""
			if type(value) == "number" and value > 0 then text = string.format("%.0f", value) end
			control = input(C, "flag:" .. flag.key, text, function(raw: string)
				local number = tonumber(raw)
				C.onFlag(flag.key, number or 0)
			end)
		elseif flag.key == "release" then
			-- `release` es una accion (format = action): select sobre el mismo
			-- inventario del picker, con "(ninguno)" para limpiarla.
			local current = type(value) == "string" and value or ""
			local options: { string } = { C.tr("umbriel.keybinds.releaseNone") }
			local values: { string } = { "" }
			local seen: { [string]: boolean } = {}
			local actions = if type(C.picker) == "table" and type(C.picker.actions) == "table" then C.picker.actions else {}
			for _, action in ipairs(actions) do
				local name = tostring(action.name or "")
				if name ~= "" and not seen[name] then
					seen[name] = true
					table.insert(options, name)
					table.insert(values, name)
				end
			end
			local selectedIndex = 1
			for index, candidate in ipairs(values) do
				if candidate == current then selectedIndex = index break end
			end
			if current ~= "" and not seen[current] then
				table.insert(options, current)
				table.insert(values, current)
				selectedIndex = #values
			end
			control = ui.select({
				key = "kb:select:flag:" .. flag.key,
				width = tokens.keybinds.controlW,
				controlSize = "sm",
				options = options,
				selectedIndex = selectedIndex,
				onChange = function(index: any, text: any)
					local position = tonumber(index)
					local wanted = if position ~= nil then values[position] else nil
					if wanted == nil then
						local raw = tostring(text or "")
						if raw == options[1] then raw = "" end
						wanted = raw
					end
					C.onFlag(flag.key, wanted or "")
				end,
			})
		else
			local text = type(value) == "string" and value or ""
			control = input(C, "flag:" .. flag.key, text, function(raw: string) C.onFlag(flag.key, raw) end)
		end
		table.insert(rows, fieldRow(C, flag.key, label(C, "umbriel.keybinds.flag." .. flag.key, flag.key), control))
	end
	return rows
end

local function keybindForm(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local K = tokens.keybinds
	local width = C.layout.keybindsFormW()
	local children: { any } = {}
	if C.conflict ~= nil then table.insert(children, bannerView(C)) end
	table.insert(children, chordRow(C, "chord", label(C, "umbriel.keybinds.field.chord", "Chord"), "chord", C.draft.chord, function(text: string) C.onChord(text) end))
if capturing(C, "chord") then table.insert(children, captureHint(C)) end
	table.insert(children, actionRow(C))
	if C.picker.manual then table.insert(children, manualHint(C)) end
	table.insert(children, fieldRow(C, "submap", label(C, "umbriel.keybinds.field.submap", "Submap"), input(C, "submap", C.draft.submap, function(text: string) C.onSubmap(text) end)))
	table.insert(children, submapChips(C))
	for _, row in ipairs(flagRows(C)) do table.insert(children, row) end
	table.insert(children, ui.column({ width = width, gap = tokens.space.xxs, paddingH = K.padH, align = "start" }, {
		ui.label({
			text = C.tr("umbriel.keybinds.hint"),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = width - K.padH * 2,
			maxLines = 2,
		}),
	}))
	return ui.column({
		key = "kb:form",
		width = width,
		height = C.layout.keybindsFormH(C.conflict ~= nil),
		gap = tokens.space.xxs,
		align = "start",
	}, children)
end

local function globalForm(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local K = tokens.keybinds
	local width = C.layout.keybindsFormW()
	local children: { any } = {}
	if C.conflict ~= nil then table.insert(children, bannerView(C)) end
	table.insert(children, fieldRow(C, "app", label(C, "umbriel.keybinds.field.app", "App"), input(C, "app", C.draft.app, function(text: string) C.onGlobalField("app", text) end)))
	table.insert(children, fieldRow(C, "id", label(C, "umbriel.keybinds.field.id", "ID"), input(C, "gid", C.draft.id, function(text: string) C.onGlobalField("id", text) end)))
	table.insert(children, chordRow(C, "gchord", label(C, "umbriel.keybinds.field.chord", "Chord"), "gchord", C.draft.chord, function(text: string) C.onGlobalField("chord", text) end))
if capturing(C, "gchord") then table.insert(children, captureHint(C)) end
	table.insert(children, ui.column({ width = width, gap = tokens.space.xxs, paddingH = K.padH, align = "start" }, {
		ui.label({
			text = C.tr("umbriel.keybinds.globalHint"),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = width - K.padH * 2,
			maxLines = 2,
		}),
	}))
	return ui.column({
		key = "kb:form:global",
		width = width,
		height = C.layout.keybindsFormH(C.conflict ~= nil),
		gap = tokens.space.xxs,
		align = "start",
	}, children)
end

-- Cuerpo: pestañas + lista + formulario, o el estado (cargando/error).
function M.body(C: any): any
	local tokens = C.tokens
	local data = C.data
	if type(data) ~= "table" or data.status == "loading" then
		return stateView(C, C.tr("umbriel.keybinds.loading"), C.tr("umbriel.keybinds.loadingDesc"))
	end
	if data.status == "error" then
		return stateView(C, C.tr("umbriel.keybinds.error.title"), tostring(data.message or ""), true)
	end
	-- El picker ocupa la columna del formulario, con su alto: no se dibuja
	-- encima de la lista ni de los campos (nada de overlays en el host).
	local form = keybindForm(C)
	if C.mode == "global" then form = globalForm(C) end
	if C.picker.open and C.mode ~= "global" then form = pickerView(C) end
	return ui.column({ width = C.layout.innerW(), height = C.layout.bodyH(), gap = tokens.keybinds.gap, align = "start" }, {
		tabsView(C),
		ui.row({ width = C.layout.innerW(), height = C.layout.bodyH() - tokens.keybinds.tabsH - tokens.keybinds.gap, gap = tokens.keybinds.gap, align = "start", justify = "start" }, {
			listView(C),
			form,
		}),
	})
end

return M
