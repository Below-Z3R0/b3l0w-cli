--!strict
-- Pagina de Sunshine (P7 + P8d-1): servicio con iniciar/detener/reiniciar
-- (unidad de usuario), edicion de `sunshine.conf` con controles validados,
-- acceso al manager web https, y apps en solo lectura.
--
-- Modulo sin host: `ui`, `theme`, `tokens`, `layout`, el traductor y el
-- modelo puro llegan en `C`. NO habla con el host ni lanza procesos: publica
-- `sunshine` (leer/iniciar/detener/reiniciar), `sunshine-conf-set` (editar
-- una clave del conf) y `sunshine-open` (manager web); el service es el unico
-- que llama a `systemctl --user`, `sunshine`, `xdg-open` y escribe archivos.
--
-- Reglas de la pagina:
--   * `sunshine.conf` se edita linea a linea en el service con backup +
--     restart + rollback; la pagina solo publica el nuevo valor de una clave;
--   * las credenciales de Sunshine NO se leen ni se muestran (la pagina ni
--     conoce su ruta);
--   * las claves prohibidas (`credentials_file`, `pkey`, `cert`, `file_state`,
--     `log_path`) no estan en CONF_SCHEMA: no se dibujan.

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
	local maxWidth = width or tokens.sunshine.chipW
	return ui.row({
		height = tokens.sunshine.chipH,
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
			key = "sun:back",
			glyph = "arrow-left",
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("sunshine.back"),
			onClick = function() C.onBack() end,
		}),
		ui.label({ text = C.tr("sunshine.title"), fontSize = tokens.font.title, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
		ui.spacer({ flexGrow = 1 }),
	}
	if type(C.state.error) == "string" and C.state.error ~= "" then
		table.insert(children, chip(C, C.state.error, "danger"))
	end
	if type(C.state.result) == "string" and C.state.result ~= "" then
		table.insert(children, chip(C, C.state.result, "ok"))
	end
	table.insert(children, ui.button({
		key = "sun:refresh",
		glyph = "refresh",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("sunshine.refresh"),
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
			key = "sun:retry",
			text = C.tr("sunshine.retry"),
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

-- ── servicio ───────────────────────────────────────────────────────────────

local function serviceSection(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.sunshine
	local payload = C.payload
	local state = tostring(payload.serviceState or "unknown")
	local active = state == "active"
	local confirmOp = C.state.confirmOp
	local children: { any } = {
		ui.row({ width = C.layout.innerW(), height = T.actionH, gap = tokens.gap.row, align = "center" }, {
			ui.spacer({ flexGrow = 1 }),
			chip(C, C.tr("sunshine.service." .. state), C.model.serviceTone(state)),
		}),
	}
	if type(payload.version) == "string" and payload.version ~= "" then
		table.insert(children, ui.row({
			width = C.layout.innerW(),
			height = T.rowH,
			paddingH = T.padH,
			gap = tokens.gap.row,
			align = "center",
		}, {
			ui.label({ text = C.tr("sunshine.service.version"), fontSize = tokens.font.small, color = theme.muted(), maxWidth = T.labelW, maxLines = 1 }),
			ui.label({ text = payload.version, fontSize = tokens.font.small, color = theme.text(), maxWidth = T.valueW, maxLines = 1, tooltip = payload.version }),
		}))
	end
	local actions: { any } = {}
	if active then
		table.insert(actions, ui.button({
			key = "sun:stop",
			text = C.tr("sunshine.service.stop"),
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("sunshine.service.stopHint"),
			onClick = function() C.onAskStop() end,
		}))
		table.insert(actions, ui.button({
			key = "sun:restart",
			text = C.tr("sunshine.service.restart"),
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("sunshine.service.restartHint"),
			onClick = function() C.onAskRestart() end,
		}))
	else
		table.insert(actions, ui.button({
			key = "sun:start",
			text = C.tr("sunshine.service.start"),
			controlSize = "sm",
			variant = "secondary",
			tooltip = C.tr("sunshine.service.startHint"),
			onClick = function() C.onStart() end,
		}))
	end
	table.insert(actions, ui.button({
		key = "sun:terminal",
		text = C.tr("sunshine.action.terminal"),
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("sunshine.action.terminalHint"),
		onClick = function() C.onTerminal() end,
	}))
	table.insert(children, ui.row({
		width = C.layout.innerW(),
		height = T.actionH,
		gap = tokens.gap.row,
		align = "center",
	}, actions))
	if confirmOp == "stop" or confirmOp == "restart" then
		local text = if confirmOp == "stop" then C.tr("sunshine.confirm.stop") else C.tr("sunshine.confirm.restart")
		table.insert(children, ui.row({
			key = "sun:confirm-row",
			width = C.layout.innerW(),
			height = T.actionH,
			paddingH = T.padH,
			gap = tokens.gap.row,
			align = "center",
		}, {
			ui.label({
				text = text,
				fontSize = tokens.font.micro,
				color = theme.warn(),
				maxWidth = T.valueW,
				maxLines = 2,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.button({
				key = "sun:confirm-yes",
				text = C.tr("sunshine.confirm.yes"),
				controlSize = "sm",
				variant = "secondary",
				onClick = function()
					if confirmOp == "stop" then C.onStop() else C.onRestart() end
				end,
			}),
			ui.button({
				key = "sun:confirm-no",
				text = C.tr("sunshine.confirm.no"),
				controlSize = "sm",
				variant = "ghost",
				onClick = function() C.onCancelConfirm() end,
			}),
		}))
	end
	if state == "inactive" or state == "unknown" then
		table.insert(children, ui.label({
			text = C.tr("sunshine.service.failedHint"),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
	end
	table.insert(children, ui.label({
		text = C.tr("sunshine.service.note"),
		fontSize = tokens.font.micro,
		color = theme.dim(),
		maxWidth = C.layout.innerW(),
		maxLines = 2,
	}))
	return C.kit.section(C.tr("sunshine.service.title"), children, { width = C.layout.innerW() })
end

-- ── config editable ────────────────────────────────────────────────────────

local function controlFor(C: any, descriptor: any, current: string): any
	local tokens = C.tokens
	local T = tokens.sunshine
	if descriptor.kind == "select" then
		local options: { string } = {}
		local selectedIndex = 1
		local selected = if current ~= "" then current else tostring(descriptor.default or "")
		for _, choice in ipairs(descriptor.choices or {}) do table.insert(options, choice) end
		for index, choice in ipairs(options) do
			if choice == selected then selectedIndex = index end
		end
		if selected ~= "" and options[selectedIndex] ~= selected then
			table.insert(options, selected)
			selectedIndex = #options
		end
		return ui.select({
			key = "sun:conf-select:" .. descriptor.key,
			width = T.valueW,
			controlSize = "sm",
			options = options,
			selectedIndex = selectedIndex - 1,
			onChange = function(index: any, text: any)
				local wanted = tostring(text or "")
				if wanted == "" then
					local position = tonumber(index)
					if position ~= nil then wanted = options[position + 1] or "" end
				end
				if wanted ~= "" then C.onConfSet(descriptor.key, wanted) end
			end,
		})
	end
	if descriptor.kind == "toggle" then
		return ui.toggle({
			key = "sun:conf-toggle:" .. descriptor.key,
			checked = current == "enabled",
			onChange = function(raw: any)
				local on = raw == true or raw == "true"
				C.onConfSet(descriptor.key, if on then "enabled" else "disabled")
			end,
		})
	end
	return ui.input({
		key = "sun:conf-input:" .. descriptor.key,
		width = T.valueW,
		controlSize = "sm",
		fontSize = tokens.font.small,
		value = current,
		placeholder = descriptor.hintKey and C.tr(descriptor.hintKey) or descriptor.key,
		submitOnEnter = true,
		onSubmit = function(text: any)
			local wanted = tostring(text or "")
			local ok = C.model.validateConf(descriptor.key, wanted)
			if not ok then return end
			C.onConfSet(descriptor.key, wanted)
		end,
	})
end

local function configSection(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.sunshine
	local conf = if type(C.payload.conf) == "table" then C.payload.conf else {}
	local children: { any } = {
		ui.label({
			text = C.tr("sunshine.config.editable"),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}),
		ui.label({
			text = C.tr("sunshine.config.restartNote"),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}),
	}
	if type(C.payload.lastBackup) == "string" and C.payload.lastBackup ~= "" then
		table.insert(children, ui.label({
			key = "sun:conf-backup",
			text = C.tr("sunshine.config.backup", { path = C.payload.lastBackup }),
			fontSize = tokens.font.micro,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 1,
			tooltip = C.payload.lastBackup,
		}))
	end
	for _, descriptor in ipairs(C.model.CONF_SCHEMA) do
		local current = C.model.confValue(conf, descriptor.key)
		local hint = if descriptor.hintKey ~= nil then C.tr(descriptor.hintKey) else nil
		local labelChildren: { any } = {
			ui.label({
				text = C.tr(descriptor.titleKey),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = T.labelW,
				maxLines = 1,
				tooltip = hint,
			}),
		}
		local row: { any } = {
			ui.column({
				width = T.labelW,
				gap = tokens.gap.row,
				align = "start",
			}, labelChildren),
			ui.spacer({ flexGrow = 1 }),
			controlFor(C, descriptor, current),
		}
		table.insert(children, ui.row({
			key = "sun:conf:" .. descriptor.key,
			width = C.layout.innerW(),
			height = T.rowH,
			paddingH = T.padH,
			gap = tokens.gap.row,
			align = "center",
		}, row))
		if hint ~= nil then
			table.insert(children, ui.label({
				text = hint,
				fontSize = tokens.font.micro,
				color = theme.dim(),
				maxWidth = C.layout.innerW(),
				maxLines = 1,
			}))
		end
	end
	return C.kit.section(C.tr("sunshine.config.title"), children, { width = C.layout.innerW() })
end

-- ── acceso y pairing ───────────────────────────────────────────────────────

local function accessSection(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.sunshine
	local children: { any } = {
		ui.row({ width = C.layout.innerW(), height = T.actionH, gap = tokens.gap.row, align = "center" }, {
			ui.button({
				key = "sun:open",
				text = C.tr("sunshine.manager.open"),
				controlSize = "sm",
				variant = "secondary",
				tooltip = C.tr("sunshine.manager.openHint"),
				onClick = function() C.onOpen() end,
			}),
			ui.label({
				text = C.tr("sunshine.manager.url"),
				fontSize = tokens.font.micro,
				color = theme.dim(),
				maxWidth = T.valueW,
				maxLines = 1,
			}),
		}),
		ui.label({
			key = "sun:self-signed",
			text = C.tr("sunshine.access.selfSigned"),
			fontSize = tokens.font.micro,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}),
		ui.label({
			key = "sun:pairing",
			text = C.tr("sunshine.access.pairing"),
			fontSize = tokens.font.micro,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 3,
		}),
	}
	return C.kit.section(C.tr("sunshine.access.title"), children, { width = C.layout.innerW() })
end

-- ── apps (CRUD, P8d-2) ─────────────────────────────────────────────────────

local function appError(C: any, field: string): any?
	local form = C.state.appForm
	if type(form) ~= "table" or type(form.errors) ~= "table" then return nil end
	local code = form.errors[field]
	if code == nil then return nil end
	return ui.label({
		key = "sun:app-err:" .. field,
		text = C.tr("sunshine.apps.error." .. tostring(code)),
		fontSize = C.tokens.font.micro,
		color = C.theme.danger(),
		maxWidth = C.layout.innerW(),
		maxLines = 2,
	})
end

local FIELD_LABEL_KEYS = {
	["name"] = "name",
	["cmd"] = "cmd",
	["working-dir"] = "workingDir",
	["image-path"] = "imagePath",
	["detached"] = "detached",
	["prep-cmd"] = "prepCmd",
	["auto-detach"] = "autoDetach",
	["wait-all"] = "waitAll",
	["exit-timeout"] = "exitTimeout",
	["exclude-global-prep-cmd"] = "excludeGlobalPrepCmd",
}

local function fieldRow(C: any, field: string, control: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.sunshine
	local children: { any } = {
		ui.label({
			text = C.tr("sunshine.apps.field." .. (FIELD_LABEL_KEYS[field] or field)),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = T.labelW,
			maxLines = 1,
		}),
		ui.spacer({ flexGrow = 1 }),
		control,
	}
	local row = ui.row({
		key = "sun:app-row:" .. field,
		width = C.layout.innerW(),
		height = T.formRowH,
		paddingH = T.padH,
		gap = tokens.gap.row,
		align = "center",
	}, children)
	local err = appError(C, field)
	if err == nil then return row end
	return ui.column({ width = C.layout.innerW(), gap = tokens.space.xxs, align = "stretch" }, { row, err })
end

local function appInput(C: any, field: string, value: any, placeholder: string?, multiline: boolean?): any
	local tokens = C.tokens
	local T = tokens.sunshine
	local function set(text: any)
		C.onAppField(field, tostring(text or ""))
	end
	return ui.input({
		key = "sun:app-input:" .. field,
		width = T.valueW,
		controlSize = "sm",
		fontSize = tokens.font.small,
		value = tostring(value or ""),
		placeholder = placeholder,
		multiline = multiline == true,
		submitOnEnter = multiline ~= true,
		onChange = set,
		onSubmit = set,
	})
end

local function prepRows(C: any, draft: any): { any }
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.sunshine
	local rows: { any } = {}
	local prep = if type(draft.prep) == "table" then draft.prep else {}
	for index, row in ipairs(prep) do
		local item = if type(row) == "table" then row else {}
		table.insert(rows, ui.row({
			key = "sun:app-prep-row:" .. tostring(index),
			width = C.layout.innerW(),
			height = T.formRowH,
			paddingH = T.padH,
			gap = tokens.gap.row,
			align = "center",
		}, {
			ui.input({
				key = "sun:app-prep-do:" .. tostring(index),
				width = T.nameW,
				controlSize = "sm",
				fontSize = tokens.font.small,
				value = tostring(item["do"] or ""),
				placeholder = C.tr("sunshine.apps.prepDo"),
				onChange = function(text: any)
					local copy: { any } = {}
					for position, original in ipairs(prep) do
						copy[position] = {
							["do"] = tostring(original["do"] or ""),
							undo = tostring(original.undo or ""),
						}
					end
					copy[index]["do"] = tostring(text or "")
					C.onAppField("prep", copy)
				end,
			}),
			ui.input({
				key = "sun:app-prep-undo:" .. tostring(index),
				width = T.nameW,
				controlSize = "sm",
				fontSize = tokens.font.small,
				value = tostring(item.undo or ""),
				placeholder = C.tr("sunshine.apps.prepUndo"),
				onChange = function(text: any)
					local copy: { any } = {}
					for position, original in ipairs(prep) do
						copy[position] = {
							["do"] = tostring(original["do"] or ""),
							undo = tostring(original.undo or ""),
						}
					end
					copy[index].undo = tostring(text or "")
					C.onAppField("prep", copy)
				end,
			}),
			ui.button({
				key = "sun:app-prep-remove:" .. tostring(index),
				text = C.tr("sunshine.apps.prepRemove"),
				controlSize = "sm",
				variant = "ghost",
				enabled = #prep > 1,
				onClick = function()
					local copy: { any } = {}
					for position, original in ipairs(prep) do
						if position ~= index then
							table.insert(copy, {
								["do"] = tostring(original["do"] or ""),
								undo = tostring(original.undo or ""),
							})
						end
					end
					C.onAppField("prep", copy)
				end,
			}),
		}))
	end
	table.insert(rows, ui.row({
		width = C.layout.innerW(),
		height = T.actionH,
		paddingH = T.padH,
		gap = tokens.gap.row,
		align = "center",
	}, {
		ui.button({
			key = "sun:app-prep-add",
			text = C.tr("sunshine.apps.prepAdd"),
			controlSize = "sm",
			variant = "ghost",
			onClick = function()
				local copy: { any } = {}
				for _, original in ipairs(prep) do
					table.insert(copy, {
						["do"] = tostring(original["do"] or ""),
						undo = tostring(original.undo or ""),
					})
				end
				table.insert(copy, { ["do"] = "", undo = "" })
				C.onAppField("prep", copy)
			end,
		}),
	}))
	local err = appError(C, "prep-cmd")
	if err ~= nil then table.insert(rows, err) end
	return rows
end

local function appForm(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.sunshine
	local form = C.state.appForm
	local draft = if type(form.draft) == "table" then form.draft else C.model.newAppDraft()
	local title = if form.mode == "edit" then C.tr("sunshine.apps.formEdit") else C.tr("sunshine.apps.formAdd")
	local children: { any } = {
		ui.row({ width = C.layout.innerW(), height = T.headH, gap = tokens.gap.row, align = "center" }, {
			ui.label({ text = title, fontSize = tokens.font.small, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
		}),
		fieldRow(C, "name", appInput(C, "name", draft.name, nil)),
		fieldRow(C, "cmd", appInput(C, "cmd", draft.cmd, nil)),
		fieldRow(C, "working-dir", appInput(C, "working-dir", draft["working-dir"], nil)),
		fieldRow(C, "image-path", appInput(C, "image-path", draft["image-path"], nil)),
		fieldRow(C, "detached", appInput(C, "detachedText", draft.detachedText, C.tr("sunshine.apps.field.detachedHint"), true)),
		ui.label({
			text = C.tr("sunshine.apps.field.prepCmd"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 1,
		}),
	}
	for _, row in ipairs(prepRows(C, draft)) do table.insert(children, row) end
	for _, spec in ipairs({
		{ key = "auto-detach", title = "sunshine.apps.field.autoDetach" },
		{ key = "wait-all", title = "sunshine.apps.field.waitAll" },
		{ key = "exclude-global-prep-cmd", title = "sunshine.apps.field.excludeGlobalPrepCmd" },
	}) do
		local control = ui.toggle({
			key = "sun:app-toggle:" .. spec.key,
			checked = draft[spec.key] == true,
			onChange = function(raw: any) C.onAppField(spec.key, raw == true or raw == "true") end,
		})
		table.insert(children, ui.row({
			key = "sun:app-row:" .. spec.key,
			width = C.layout.innerW(),
			height = T.rowH,
			paddingH = T.padH,
			gap = tokens.gap.row,
			align = "center",
		}, {
			ui.label({ text = C.tr(spec.title), fontSize = tokens.font.small, color = theme.muted(), maxWidth = T.labelW, maxLines = 1 }),
			ui.spacer({ flexGrow = 1 }),
			control,
		}))
	end
	table.insert(children, fieldRow(C, "exit-timeout", appInput(C, "exit-timeout", draft["exit-timeout"], nil)))
	table.insert(children, ui.row({
		width = C.layout.innerW(),
		height = T.actionH,
		paddingH = T.padH,
		gap = tokens.gap.row,
		align = "center",
	}, {
		ui.button({
			key = "sun:app-save",
			text = C.tr("sunshine.apps.save"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onAppSave() end,
		}),
		ui.button({
			key = "sun:app-cancel",
			text = C.tr("sunshine.apps.cancel"),
			controlSize = "sm",
			variant = "ghost",
			onClick = function() C.onAppCancel() end,
		}),
	}))
	return ui.column({
		key = "sun:app-form",
		width = C.layout.innerW(),
		gap = tokens.gap.row,
		align = "stretch",
		paddingV = tokens.space.xs,
		fill = theme.alpha("surface_container_high", 0.35),
		radius = tokens.radius.sm,
	}, children)
end

local function appsSection(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.sunshine
	local apps = if type(C.payload.apps) == "table" and type(C.payload.apps.apps) == "table" then C.payload.apps.apps else {}
	local children: { any } = {
		ui.row({ width = C.layout.innerW(), height = T.actionH, paddingH = T.padH, gap = tokens.gap.row, align = "center" }, {
			ui.button({
				key = "sun:app-add",
				text = C.tr("sunshine.apps.add"),
				controlSize = "sm",
				variant = "secondary",
				onClick = function() C.onAppAdd() end,
			}),
			ui.spacer({ flexGrow = 1 }),
		}),
	}
	if type(C.state.appForm) == "table" and C.state.appForm.open then
		table.insert(children, appForm(C))
	end
	if type(C.payload.lastBackup) == "string" and C.payload.lastBackup ~= "" then
		table.insert(children, ui.label({
			key = "sun:apps-backup",
			text = C.tr("sunshine.apps.backup", { path = C.payload.lastBackup }),
			fontSize = tokens.font.micro,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 1,
			tooltip = C.payload.lastBackup,
		}))
	end
	if #apps == 0 then
		table.insert(children, ui.label({
			text = C.tr("sunshine.apps.empty"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
	else
		local pagerH = tokens.umbriel.pagerH
		local rowGap = tokens.space.xxs
		local available = C.layout.bodyH() - pagerH - tokens.gap.section
		local perPage = math.floor((available + rowGap) / (T.rowH + rowGap)) - 3
		if perPage < 1 then perPage = 1 end
		local pages = math.max(1, math.ceil(#apps / perPage))
		local pageNumber = pager.clamp(C.state.appsPage or 1, pages)
		local first = (pageNumber - 1) * perPage + 1
		local last = math.min(#apps, first + perPage - 1)
		for index = first, last do
			local app = apps[index]
			if app ~= nil then
				local command = tostring(app.command or "")
				local image = tostring(app.image or "")
				local summary = if command ~= "" then command else C.tr("sunshine.apps.noCommand")
				local rowChildren: { any } = {
					ui.label({
						text = tostring(app.name or ""),
						fontSize = tokens.font.small,
						color = theme.text(),
						maxWidth = T.nameW,
						maxLines = 1,
						tooltip = tostring(app.name or ""),
					}),
					ui.label({
						text = summary,
						fontSize = tokens.font.micro,
						color = if command ~= "" then theme.muted() else theme.dim(),
						maxWidth = T.cmdW - 170,
						maxLines = 1,
						tooltip = command ~= "" and command or image,
					}),
					ui.spacer({ flexGrow = 1 }),
					ui.button({
						key = "sun:app-edit:" .. tostring(index),
						text = C.tr("sunshine.apps.edit"),
						controlSize = "sm",
						variant = "ghost",
						onClick = function() C.onAppEdit(index) end,
					}),
					ui.button({
						key = "sun:app-delete:" .. tostring(index),
						text = C.tr("sunshine.apps.delete"),
						controlSize = "sm",
						variant = "ghost",
						onClick = function() C.onAppDeleteAsk(index) end,
					}),
				}
				table.insert(children, ui.row({
					key = "sun:app:" .. tostring(index),
					width = C.layout.innerW(),
					height = T.rowH,
					paddingH = T.padH,
					gap = tokens.gap.row,
					align = "center",
					fill = theme.alpha("surface_container", 0.25),
					radius = tokens.radius.sm,
				}, rowChildren))
			end
		end
		table.insert(children, pager.row({
			tokens = tokens,
			theme = theme,
			tr = C.tr,
			width = C.layout.innerW(),
			height = pagerH,
			page = pageNumber,
			pages = pages,
			keyPrefix = "sun:apps",
			onPage = C.onAppsPage,
		}))
	end
	if C.state.appDelete ~= nil then
		table.insert(children, ui.row({
			key = "sun:app-delete-confirm",
			width = C.layout.innerW(),
			height = T.actionH,
			paddingH = T.padH,
			gap = tokens.gap.row,
			align = "center",
		}, {
			ui.label({
				text = C.tr("sunshine.apps.deleteAsk"),
				fontSize = tokens.font.micro,
				color = theme.warn(),
				maxWidth = T.valueW,
				maxLines = 2,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.button({
				key = "sun:app-delete-yes",
				text = C.tr("sunshine.apps.deleteConfirm"),
				controlSize = "sm",
				variant = "secondary",
				onClick = function() C.onAppDeleteConfirm(C.state.appDelete) end,
			}),
			ui.button({
				key = "sun:app-delete-no",
				text = C.tr("sunshine.apps.cancel"),
				controlSize = "sm",
				variant = "ghost",
				onClick = function() C.onAppDeleteCancel() end,
			}),
		}))
	end
	return C.kit.section(C.tr("sunshine.apps.title"), children, { width = C.layout.innerW() })
end

-- ── logs (P8d-2) ───────────────────────────────────────────────────────────

local function logsSection(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.sunshine
	local logs = if type(C.payload.logs) == "table" then C.payload.logs else nil
	local lines = if logs ~= nil and type(logs.lines) == "table" then logs.lines else {}
	local total = if logs ~= nil and type(logs.total) == "number" then logs.total else #lines
	local children: { any } = {
		ui.row({ width = C.layout.innerW(), height = T.actionH, paddingH = T.padH, gap = tokens.gap.row, align = "center" }, {
			ui.button({
				key = "sun:logs-refresh",
				text = C.tr("sunshine.logs.refresh"),
				controlSize = "sm",
				variant = "secondary",
				tooltip = C.tr("sunshine.logs.refreshHint"),
				onClick = function() C.onLogsRefresh() end,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.label({
				key = "sun:logs-count",
				text = C.tr("sunshine.logs.count", { shown = tostring(#lines), total = tostring(total) }),
				fontSize = tokens.font.micro,
				color = theme.dim(),
				maxWidth = T.valueW,
				maxLines = 1,
			}),
		}),
	}
	if #lines == 0 then
		table.insert(children, ui.label({
			text = C.tr("sunshine.logs.empty"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
	else
		local pagerH = tokens.umbriel.pagerH
		local rowGap = tokens.space.xxs
		local available = C.layout.bodyH() - pagerH - tokens.gap.section
		local perPage = math.floor((available + rowGap) / (T.logRowH + rowGap)) - 2
		if perPage < 1 then perPage = 1 end
		local pages = math.max(1, math.ceil(#lines / perPage))
		local pageNumber = pager.clamp(C.state.logsPage or 1, pages)
		local first = (pageNumber - 1) * perPage + 1
		local last = math.min(#lines, first + perPage - 1)
		for index = first, last do
			local line = tostring(lines[index] or "")
			table.insert(children, ui.label({
				key = "sun:log:" .. tostring(index),
				text = line,
				fontSize = tokens.font.micro,
				color = theme.muted(),
				maxWidth = C.layout.innerW(),
				maxLines = 1,
				tooltip = line,
			}))
		end
		table.insert(children, pager.row({
			tokens = tokens,
			theme = theme,
			tr = C.tr,
			width = C.layout.innerW(),
			height = pagerH,
			page = pageNumber,
			pages = pages,
			keyPrefix = "sun:logs",
			onPage = C.onLogsPage,
		}))
	end
	return C.kit.section(C.tr("sunshine.logs.title"), children, { width = C.layout.innerW() })
end

-- ── cuerpo ─────────────────────────────────────────────────────────────────

function M.body(C: any): any
	local tokens = C.tokens
	local data = C.data
	if type(data) ~= "table" or (data.status == "loading" and not C.state.hasData) then
		return stateView(C, C.tr("sunshine.loading"), C.tr("sunshine.loadingDesc"))
	end
	if data.status == "error" then
		return stateView(C, C.tr("sunshine.error.title"), tostring(data.message or C.state.error or ""), true)
	end
	local payload = if type(data.data) == "table" then data.data else data
	local ctx: any = {}
	for key, value in pairs(C) do ctx[key] = value end
	ctx.data = payload
	ctx.payload = payload
	local children: { any } = {
		serviceSection(ctx),
		configSection(ctx),
		accessSection(ctx),
		appsSection(ctx),
		logsSection(ctx),
	}
	return ui.scroll({
		key = "sun:body",
		width = C.layout.innerW(),
		height = C.layout.bodyH(),
		gap = tokens.gap.section,
		align = "start",
	}, children)
end

return M
