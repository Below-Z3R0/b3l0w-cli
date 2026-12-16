--!strict
-- Pagina "Noctalia avanzado" (P1): los huecos que el Settings nativo de
-- Noctalia no expone. Cuatro secciones (plantillas de usuario, fondo/backdrop,
-- pantalla y brillo, shell avanzado) sobre una columna con scroll.
--
-- Modulo sin host: `ui`, `theme`, `tokens`, `layout`, el traductor y el modelo
-- puro llegan en `C`. NO escribe ni lanza nada: cada control delega en
-- `C.onSet` (escritura), `C.onAsk` (confirmacion), `C.onRevert` (volver al
-- valor anterior) o `C.onNative` (abrir el Settings nativo).

local pager = require("./umbriel/pager.luau")

local M = {}

local function chip(C: any, text: string, tone: string?, width: number?): any
	local tokens = C.tokens
	local theme = C.theme
	local color = theme.muted()
	if tone == "ok" then color = theme.ok()
	elseif tone == "warn" then color = theme.warn()
	elseif tone == "danger" then color = theme.danger()
	elseif tone == "accent" then color = theme.accent() end
	local maxWidth = width or tokens.noctalia.controlW
	return ui.row({
		height = tokens.noctalia.chipH,
		paddingH = tokens.space.sm,
		align = "center",
		fill = theme.alpha("surface_container_high", 0.6),
		radius = tokens.radius.pill,
		tooltip = text,
	}, {
		ui.label({ text = text, fontSize = tokens.font.micro, color = color, maxWidth = maxWidth, maxLines = 1 }),
	})
end

function M.header(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local children: { any } = {
		ui.button({
			key = "nc:back",
			glyph = "arrow-left",
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("noctalia.back"),
			onClick = function() C.onBack() end,
		}),
		ui.label({ text = C.tr("noctalia.title"), fontSize = tokens.font.title, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
	}
	for _, section in ipairs(C.model.SECTIONS) do
		table.insert(children, ui.button({
			key = "nc:tab:" .. section.id,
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
	table.insert(children, ui.button({
		key = "nc:refresh",
		glyph = "refresh",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("noctalia.refresh"),
		onClick = function() C.onRefresh() end,
	}))
	for _, action in ipairs(C.trailing or {}) do table.insert(children, action) end
	return ui.row({ height = C.layout.headerH, gap = tokens.space.sm, align = "center" }, children)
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
			maxLines = 4,
			textAlign = "center",
		}))
	end
	if retry then
		table.insert(children, ui.button({
			key = "nc:retry",
			text = C.tr("noctalia.retry"),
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

-- ── filas ──────────────────────────────────────────────────────────────────

local function labelColumn(C: any, text: string, sub: string?): any
	local tokens = C.tokens
	local theme = C.theme
	local children: { any } = {
		ui.label({ text = text, fontSize = tokens.font.small, color = theme.text(), maxWidth = C.tokens.noctalia.labelW, maxLines = 1 }),
	}
	if sub ~= nil and sub ~= "" then
		table.insert(children, ui.label({ text = sub, fontSize = tokens.font.micro, color = theme.dim(), maxWidth = tokens.noctalia.labelW, maxLines = 1 }))
	end
	return ui.column({ width = tokens.noctalia.labelW, gap = tokens.space.hairline, align = "start" }, children)
end

-- Boton de volver al valor anterior (lo que habia antes del ultimo cambio).
local function revertButton(C: any, key: string): any
	if C.previous[key] == nil then return nil end
	return ui.button({
		key = "nc:revert:" .. key,
		glyph = "arrow-back-up",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("noctalia.revert"),
		onClick = function() C.onRevert(key) end,
	})
end

-- Control de una clave fija. Las filas de solo lectura muestran el valor.
local function controlFor(C: any, descriptor: any, value: any): any
	local tokens = C.tokens
	local theme = C.theme
	local width = tokens.noctalia.controlW
	if descriptor.kind == "bool" then
		if descriptor.writable ~= true then
			return ui.label({
				text = C.model.displayValue(descriptor, value),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = width,
				maxLines = 1,
				textAlign = "end",
			})
		end
		return ui.toggle({
			key = "nc:toggle:" .. descriptor.key,
			checked = value == true,
			onChange = function(raw: any)
				local wanted = raw
				if type(raw) == "string" then wanted = raw == "true" end
				C.onAsk(descriptor.key, wanted == true)
			end,
		})
	end
	if descriptor.kind == "list" then
		if descriptor.writable ~= true then
			return ui.label({
				text = C.model.displayValue(descriptor, value),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = width,
				maxLines = 1,
				textAlign = "end",
			})
		end
		if descriptor.key == "bar.order" then
			return ui.input({
				key = "nc:input:" .. descriptor.key,
				width = width,
				controlSize = "sm",
				fontSize = tokens.font.small,
				value = C.model.displayValue(descriptor, value),
				placeholder = C.tr("noctalia.listHint"),
				submitOnEnter = true,
				onSubmit = function(text: any)
					local list = C.model.splitList(tostring(text or ""))
					if type(C.onBarOrder) == "function" then
						C.onBarOrder(list)
					else
						C.onAsk(descriptor.key, list)
					end
				end,
			})
		end
		return ui.input({
			key = "nc:input:" .. descriptor.key,
			width = width,
			controlSize = "sm",
			fontSize = tokens.font.small,
			value = C.model.displayValue(descriptor, value),
			placeholder = C.tr("noctalia.listHint"),
			submitOnEnter = true,
			onSubmit = function(text: any)
				C.onAsk(descriptor.key, C.model.splitList(tostring(text or "")))
			end,
		})
	end
	-- Floats y escalares: en esta pagina son de solo lectura.
	return ui.label({
		text = C.model.displayValue(descriptor, value),
		fontSize = tokens.font.small,
		color = theme.muted(),
		maxWidth = width,
		maxLines = 1,
		textAlign = "end",
	})
end

local function keyRow(C: any, descriptor: any): any
	local tokens = C.tokens
	local theme = C.theme
	local value = C.values[descriptor.key]
	local children: { any } = {
		labelColumn(C, C.tr(descriptor.labelKey), descriptor.key),
		ui.row({ width = tokens.noctalia.controlW, justify = "end", align = "center" }, { controlFor(C, descriptor, value) }),
	}
	local revert = revertButton(C, descriptor.key)
	if revert ~= nil then table.insert(children, revert) end
	return ui.row({
		key = "nc:row:" .. descriptor.key,
		width = C.layout.innerW(),
		height = tokens.noctalia.rowH,
		paddingH = tokens.noctalia.padH,
		gap = tokens.gap.row,
		align = "center",
		fill = theme.alpha("surface_container", 0.25),
		radius = tokens.radius.sm,
	}, children)
end

-- ── seccion de plantillas de usuario (G2) ───────────────────────────────────

local function templateField(C: any, template: any, field: any): any
	local tokens = C.tokens
	local theme = C.theme
	local key = C.model.TEMPLATE_ROOT .. template.id .. "." .. field.field
	local value = template.fields[field.field]
	-- El label i18n no puede llevar punto (`input_path_modes.dark`), asi que
	-- el campo trae el suyo (`label`).
	local label = C.tr("noctalia.tpl." .. (field.label or field.field))
	if field.kind == "bool" then
		return ui.row({
			key = "nc:tplrow:" .. template.id .. ":" .. field.field,
			width = C.layout.innerW(),
			height = tokens.noctalia.rowH,
			paddingH = tokens.noctalia.padH,
			gap = tokens.gap.row,
			align = "center",
		}, {
			labelColumn(C, label, key),
			ui.row({ width = tokens.noctalia.controlW, justify = "end", align = "center" }, {
				ui.toggle({
					key = "nc:tpltoggle:" .. template.id .. ":" .. field.field,
					checked = value == true,
					onChange = function(raw: any)
						local wanted = raw
						if type(raw) == "string" then wanted = raw == "true" end
						C.onSet(key, wanted == true)
					end,
				}),
			}),
		})
	end
	local shown = if field.kind == "list" then C.model.joinList(C.model.parseList(value)) else tostring(value or "")
	return ui.row({
		key = "nc:tplrow:" .. template.id .. ":" .. field.field,
		width = C.layout.innerW(),
		height = tokens.noctalia.rowH,
		paddingH = tokens.noctalia.padH,
		gap = tokens.gap.row,
		align = "center",
	}, {
		labelColumn(C, label, key),
		ui.row({ width = tokens.noctalia.controlW, justify = "end", align = "center" }, {
			ui.input({
				key = "nc:tplinput:" .. template.id .. ":" .. field.field,
				width = tokens.noctalia.controlW,
				controlSize = "sm",
				fontSize = tokens.font.small,
				value = shown,
				placeholder = C.tr("noctalia.listHint"),
				submitOnEnter = true,
				onSubmit = function(text: any)
					if field.kind == "list" then
						C.onSet(key, C.model.splitList(tostring(text or "")))
						return
					end
					C.onSet(key, tostring(text or ""))
				end,
			}),
		}),
	})
end

local function templateCard(C: any, template: any): any
	local tokens = C.tokens
	local theme = C.theme
	local children: { any } = {
		ui.row({ width = C.layout.innerW(), height = tokens.noctalia.headH, gap = tokens.gap.row, align = "center" }, {
			ui.label({ text = template.id, fontSize = tokens.font.label, fontWeight = "bold", color = theme.text(), maxWidth = tokens.noctalia.labelW, maxLines = 1 }),
			ui.spacer({ flexGrow = 1 }),
			chip(C, C.tr("noctalia.tpl.count", { count = tostring(#C.model.TEMPLATE_FIELDS) }), "muted", tokens.noctalia.controlW),
		}),
	}
	for _, field in ipairs(C.model.TEMPLATE_FIELDS) do
		if field.field == "enabled" then
			table.insert(children, templateField(C, template, field))
		elseif template.fields[field.field] ~= nil then
			table.insert(children, templateField(C, template, field))
		end
	end
	return C.kit.card(children, { key = "nc:tpl:" .. template.id, width = C.layout.innerW() })
end

local function templatesView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	-- La nota va PRIMERO: al final de un scroll queda cortada por el borde.
	local children: { any } = {
		ui.label({
			text = C.tr("noctalia.note.plantillas"),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = C.layout.innerW(),
			maxLines = 3,
		}),
	}
	if #C.templates == 0 then
		table.insert(children, ui.label({
			text = C.tr("noctalia.empty.templates"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
	end
	for _, template in ipairs(C.templates) do
		table.insert(children, templateCard(C, template))
	end
	return C.kit.section(C.tr("noctalia.section.templates"), children, { width = C.layout.innerW() })
end

-- ── secciones simples ──────────────────────────────────────────────────────

local function noteView(C: any, text: string): any
	local tokens = C.tokens
	local theme = C.theme
	return ui.label({
		text = text,
		fontSize = tokens.font.micro,
		color = theme.dim(),
		maxWidth = C.layout.innerW(),
		maxLines = 4,
	})
end

local function nativeButton(C: any, section: string): any
	local tokens = C.tokens
	return ui.button({
		key = "nc:native:" .. section,
		text = C.tr("noctalia.native.open"),
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("noctalia.native.openHint"),
		onClick = function() C.onNative(section) end,
	})
end

local function simpleView(C: any, sectionId: string): any
	local tokens = C.tokens
	local theme = C.theme
	local section = C.model.section(sectionId)
	local children: { any } = {}
	for _, descriptor in ipairs(C.model.keysFor(sectionId)) do
		table.insert(children, keyRow(C, descriptor))
	end
	local noteKey = "noctalia.note." .. sectionId
	table.insert(children, noteView(C, C.tr(noteKey)))
	if section ~= nil and type(section.native) == "string" then
		table.insert(children, ui.row({
			key = "nc:native-row:" .. section.native,
			width = C.layout.innerW(),
			height = tokens.noctalia.buttonH,
			align = "start",
		}, { nativeButton(C, section.native) }))
	end
	return C.kit.section(C.tr(section.titleKey), children, { width = C.layout.innerW() })
end

-- ── confirmacion (G4) ──────────────────────────────────────────────────────

local function confirmView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local confirm = C.state.confirm
	if type(confirm) ~= "table" or type(confirm.key) ~= "string" then return nil end
	return C.kit.toolbar({
		ui.glyph({ name = "alert-triangle", size = tokens.font.label, color = theme.warn() }),
		ui.label({
			text = C.tr("noctalia.confirm.text", { key = confirm.key }),
			fontSize = tokens.font.small,
			color = theme.text(),
			maxWidth = C.layout.innerW() - tokens.space.xxl * 3,
			maxLines = 2,
		}),
		ui.button({
			key = "nc:confirm-ok",
			text = C.tr("noctalia.confirm.ok"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onConfirm() end,
		}),
		ui.button({
			key = "nc:confirm-cancel",
			text = C.tr("noctalia.confirm.cancel"),
			controlSize = "sm",
			variant = "ghost",
			onClick = function() C.onCancel() end,
		}),
	}, {
		key = "nc:confirm",
		width = C.layout.innerW(),
		height = tokens.noctalia.confirmH,
		paddingH = tokens.noctalia.padH,
		fill = theme.alpha("surface_container_high", 0.6),
		radius = tokens.radius.sm,
		border = theme.alpha(C.theme.warnRole(), 0.35),
		borderWidth = 1,
	})
end

-- ── cuerpo ─────────────────────────────────────────────────────────────────

function M.body(C: any): any
	local tokens = C.tokens
	local data = C.data
	if type(data) ~= "table" or (data.status == "loading" and not C.hasData) then
		return stateView(C, C.tr("noctalia.loading"), C.tr("noctalia.loadingDesc"))
	end
	if data.status == "error" then
		return stateView(C, C.tr("noctalia.error.title"), tostring(data.message or C.state.error or ""), true)
	end
	local children: { any } = {}
	local confirm = confirmView(C)
	if confirm ~= nil then table.insert(children, confirm) end
	if C.section == "plantillas" then
		table.insert(children, templatesView(C))
	else
		table.insert(children, simpleView(C, C.section))
	end
	local pagerH = tokens.umbriel.pagerH
	local listH = C.layout.bodyH()
	local contentH = listH - pagerH - tokens.gap.section
	if contentH < tokens.noctalia.rowH then contentH = tokens.noctalia.rowH end
	local pages = pager.splitBlocks(children, contentH, tokens.gap.section, function(node: any)
		return pager.nodeHeight(node, tokens)
	end)
	local pageNumber = pager.clamp(C.state.page or 1, #pages)
	local nodes: { any } = pages[pageNumber] or {}
	return ui.column({ key = "nc:body-col", width = C.layout.innerW(), height = listH, gap = tokens.gap.section, align = "start" }, {
		ui.scroll({
			key = "nc:body",
			width = C.layout.innerW(),
			height = contentH,
			gap = tokens.gap.section,
			align = "start",
		}, nodes),
		pager.row({
			tokens = tokens,
			theme = C.theme,
			tr = C.tr,
			width = C.layout.innerW(),
			height = pagerH,
			page = pageNumber,
			pages = #pages,
			keyPrefix = "nc",
			onPage = C.onPage,
		}),
	})
end

return M
