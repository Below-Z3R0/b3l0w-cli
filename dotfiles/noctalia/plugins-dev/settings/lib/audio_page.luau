--!strict
-- Pagina de Audio (P3): tres secciones (Dispositivos, Codecs, EasyEffects)
-- sobre una columna con scroll.
--
-- Modulo sin host: `ui`, `theme`, `tokens`, `layout`, el traductor y el modelo
-- puro llegan en `C`. NO habla con el host ni lanza procesos: cada control
-- publica un pedido (`audio`, `audio-set`, `ee-preset`, `ee-bypass`) y el
-- service es el unico que llama a `wpctl`, `pactl`, `pw-dump` o `easyeffects`.
--
-- Reglas de la pagina:
--   * el volumen se cambia de a pasos fijos (5 %) y el service lo valida: el
--     panel manda el valor absoluto, nunca una expresion de shell;
--   * la preferencia de codecs de WirePlumber es de SOLO LECTURA: se muestra
--     el valor y la ruta, y el aviso de que hay que reiniciar WirePlumber;
--   * EasyEffects apagado no se puede usar: el panel avisa y no manda
--     acciones que colgarian (el CLI espera al daemon).

local pager = require("./umbriel/pager.luau")

local M = {}

-- Estado del codec (`pactl` devuelve RUNNING/IDLE/SUSPENDED): se mapea a
-- i18n; sin valor o desconocido cae a "other"/"unknown".
local function codecStateKey(raw: any): string
	local value = string.upper(tostring(raw or ""))
	if value == "RUNNING" then return "running" end
	if value == "IDLE" then return "idle" end
	if value == "SUSPENDED" then return "suspended" end
	if value == "" then return "unknown" end
	return "other"
end

local function chip(C: any, text: string, tone: string?, width: number?): any
	local tokens = C.tokens
	local theme = C.theme
	local color = theme.muted()
	if tone == "ok" then color = theme.ok()
	elseif tone == "warn" then color = theme.warn()
	elseif tone == "danger" then color = theme.danger()
	elseif tone == "accent" then color = theme.accent() end
	local maxWidth = width or tokens.audio.chipW
	return ui.row({
		height = tokens.audio.chipH,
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
			key = "aud:back",
			glyph = "arrow-left",
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.tr("audio.back"),
			onClick = function() C.onBack() end,
		}),
		ui.label({ text = C.tr("audio.title"), fontSize = tokens.font.title, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
	}
	for _, section in ipairs(C.model.SECTIONS) do
		table.insert(children, ui.button({
			key = "aud:tab:" .. section.id,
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
		key = "aud:refresh",
		glyph = "refresh",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.tr("audio.refresh"),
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
			key = "aud:retry",
			text = C.tr("audio.retry"),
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

-- ── dispositivos ───────────────────────────────────────────────────────────

-- Una fila de dispositivo: nombre, chips (default / muted) y los controles.
-- Los controles son de paso fijo: el panel manda un valor absoluto y el
-- service lo valida antes de llamar a `wpctl set-volume`.
local function deviceRow(C: any, kind: string, row: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.audio
	local children: { any } = {
		ui.label({
			text = tostring(row.name or ""),
			fontSize = tokens.font.small,
			fontWeight = if row.default == true then "bold" else "normal",
			color = if row.default == true then theme.text() else theme.muted(),
			maxWidth = T.nameW,
			maxLines = 1,
		}),
	}
	if row.default == true then
		table.insert(children, chip(C, C.tr("audio.devices.default"), "accent", T.chipW))
	end
	if row.muted == true then
		table.insert(children, chip(C, C.tr("audio.devices.muted"), "warn", T.chipW))
	end
	table.insert(children, ui.spacer({ flexGrow = 1 }))
	table.insert(children, ui.label({
		text = C.tr("audio.devices.volume", { value = C.model.percent(row.volume) }),
		fontSize = tokens.font.micro,
		color = theme.muted(),
		maxWidth = T.volW,
		maxLines = 1,
		textAlign = "end",
	}))
	table.insert(children, ui.button({
		key = "aud:vol:down:" .. kind .. ":" .. tostring(row.id),
		text = C.tr("audio.devices.down"),
		controlSize = "sm",
		variant = "ghost",
		onClick = function() C.onVolume(row, C.model.stepVolume(row.volume, -0.05)) end,
	}))
	table.insert(children, ui.button({
		key = "aud:vol:up:" .. kind .. ":" .. tostring(row.id),
		text = C.tr("audio.devices.up"),
		controlSize = "sm",
		variant = "ghost",
		onClick = function() C.onVolume(row, C.model.stepVolume(row.volume, 0.05)) end,
	}))
	table.insert(children, ui.button({
		key = "aud:mute:" .. kind .. ":" .. tostring(row.id),
		text = C.tr(if row.muted == true then "audio.devices.unmute" else "audio.devices.mute"),
		controlSize = "sm",
		variant = "ghost",
		onClick = function() C.onMute(row, row.muted ~= true) end,
	}))
	if row.default ~= true then
		table.insert(children, ui.button({
			key = "aud:default:" .. kind .. ":" .. tostring(row.id),
			text = C.tr("audio.devices.setDefault"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() C.onDefault(row) end,
		}))
	end
	return ui.row({
		key = "aud:row:" .. kind .. ":" .. tostring(row.id),
		width = C.layout.innerW(),
		height = T.rowH,
		paddingH = T.padH,
		gap = tokens.gap.row,
		align = "center",
		fill = theme.alpha("surface_container", 0.25),
		radius = tokens.radius.sm,
	}, children)
end

local function deviceGroup(C: any, id: string, title: string, rows: { any }): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.audio
	local children: { any } = {}
	if #rows == 0 then
		table.insert(children, ui.label({
			text = C.tr("audio.devices.empty"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
	end
	for _, row in ipairs(rows) do
		table.insert(children, deviceRow(C, id, row))
	end
	return C.kit.section(title, children, { width = C.layout.innerW() })
end

local function devicesView(C: any): any
	local children: { any } = {}
	table.insert(children, deviceGroup(C, "sinks", C.tr("audio.devices.sinks"), C.devices.sinks))
	table.insert(children, deviceGroup(C, "sources", C.tr("audio.devices.sources"), C.devices.sources))
	local cards = C.devices.cards
	if #cards > 0 then
		local rows: { any } = {}
		for _, card in ipairs(cards) do
			table.insert(rows, ui.row({
				key = "aud:card:" .. tostring(card.id),
				width = C.layout.innerW(),
				height = C.tokens.audio.rowH,
				paddingH = C.tokens.audio.padH,
				gap = C.tokens.gap.row,
				align = "center",
			}, {
				ui.label({
					text = tostring(card.name or ""),
					fontSize = C.tokens.font.small,
					color = C.theme.muted(),
					maxWidth = C.tokens.audio.nameW,
					maxLines = 1,
				}),
				ui.spacer({ flexGrow = 1 }),
				chip(C, tostring(card.driver or ""), "muted", C.tokens.audio.chipW),
			}))
		end
		table.insert(children, C.kit.section(C.tr("audio.devices.cards"), rows, { width = C.layout.innerW() }))
	end
	return children
end

-- ── codecs ─────────────────────────────────────────────────────────────────

-- El formato y el rate activos de cada dispositivo (pactl) y el codec de
-- bluetooth si hay un dispositivo bluez (pw-dump).
local function codecsView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.audio
	local children: { any } = {
		ui.label({
			text = C.tr("audio.codecs.title"),
			fontSize = tokens.font.label,
			fontWeight = "bold",
			color = theme.text(),
			maxWidth = C.layout.innerW(),
			maxLines = 1,
		}),
		ui.label({
			text = C.tr("audio.codecs.note"),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}),
	}
	local rows: { any } = {}
	local all: { any } = {}
	for _, row in ipairs(C.codecs.sinks) do table.insert(all, row) end
	for _, row in ipairs(C.codecs.sources) do table.insert(all, row) end
	if #all == 0 then
		table.insert(rows, ui.label({
			text = C.tr("audio.codecs.empty"),
			fontSize = tokens.font.small,
			color = theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}))
	end
	for _, row in ipairs(all) do
		table.insert(rows, ui.row({
			key = "aud:codec:" .. tostring(row.id),
			width = C.layout.innerW(),
			height = T.rowH,
			paddingH = T.padH,
			gap = tokens.gap.row,
			align = "center",
			fill = theme.alpha("surface_container", 0.25),
			radius = tokens.radius.sm,
		}, {
			ui.label({
				text = tostring(row.name or row.node or ""),
				fontSize = tokens.font.small,
				color = theme.text(),
				maxWidth = T.nameW,
				maxLines = 1,
			}),
			ui.spacer({ flexGrow = 1 }),
			chip(C, tostring(row.format or ""), "muted", T.chipW),
			chip(C, tostring(row.rate or 0) .. " Hz", "muted", T.chipW),
			chip(C, C.tr("audio.codec.state." .. codecStateKey(row.state)), "muted", T.chipW),
		}))
	end
	-- La lista va en una columna simple, NO en un `ui.scroll`: dentro de un
	-- scroll el host no reparte el ancho entre los hijos y los chips de la
	-- derecha se cortan (medido en la captura: la fila quedaba vacia).
	for _, row in ipairs(rows) do table.insert(children, row) end

	-- El codec de bluetooth: solo hay algo que mostrar si hay un nodo bluez.
	local bt = C.codecs.bluetooth
	if type(bt) == "table" and tostring(bt.codec or "") ~= "" then
		table.insert(children, C.kit.section(C.tr("audio.codecs.bt"), {
			ui.row({ width = C.layout.innerW(), gap = tokens.gap.row, align = "center" }, {
				ui.label({
					text = tostring(bt.node or ""),
					fontSize = tokens.font.small,
					color = theme.text(),
					maxWidth = T.nameW,
					maxLines = 1,
				}),
				ui.spacer({ flexGrow = 1 }),
				chip(C, tostring(bt.codec), "accent", T.chipW),
			}),
		}, { width = C.layout.innerW() }))
	else
		table.insert(children, C.kit.section(C.tr("audio.codecs.bt"), {
			ui.label({
				text = C.tr("audio.codecs.btNone"),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = C.layout.innerW(),
				maxLines = 2,
			}),
		}, { width = C.layout.innerW() }))
	end

	-- La preferencia de codecs de WirePlumber: SOLO LECTURA.
	local wp = C.codecs.wireplumber
	local wpChildren: { any } = {
		ui.label({
			text = if wp.found == true
				then C.tr("audio.codecs.wpValue", { value = tostring(wp.value or ""), file = tostring(wp.file or "") })
				else C.tr("audio.codecs.wpNone"),
			fontSize = tokens.font.small,
			color = if wp.found == true then theme.text() else theme.muted(),
			maxWidth = C.layout.innerW(),
			maxLines = 3,
		}),
		ui.label({
			text = C.tr("audio.codecs.wpPath", { path = tostring(wp.path or "") }),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxWidth = C.layout.innerW(),
			maxLines = 2,
		}),
		ui.label({
			text = C.tr("audio.codecs.wpReadOnly"),
			fontSize = tokens.font.micro,
			color = theme.warn(),
			maxWidth = C.layout.innerW(),
			maxLines = 3,
		}),
	}
	table.insert(children, C.kit.section(C.tr("audio.codecs.wp"), wpChildren, { width = C.layout.innerW() }))
	return children
end

-- ── easyeffects ────────────────────────────────────────────────────────────

-- La seccion de EasyEffects: estado, preset cargado, presets disponibles y
-- bypass. Con el daemon apagado el CLI cuelga: la pagina avisa y no manda
-- acciones (el service tambien las rechaza).
local function easyEffectsView(C: any): any
	local tokens = C.tokens
	local theme = C.theme
	local T = tokens.audio
	local ee = C.ee
	local active = ee.active == true
	local tone = if active then "ok" else "warn"
	local children: { any } = {
		ui.row({ width = C.layout.innerW(), height = T.actionH, gap = tokens.gap.row, align = "center" }, {
			ui.label({
				text = C.tr("audio.ee.title"),
				fontSize = tokens.font.label,
				fontWeight = "bold",
				color = theme.text(),
				maxWidth = T.labelW,
				maxLines = 1,
			}),
			ui.spacer({ flexGrow = 1 }),
			chip(C, C.tr("audio.ee.state." .. (if active then "on" else "off")), tone, T.chipW),
		}),
	}
	if not active then
		table.insert(children, ui.label({
			text = C.tr("audio.ee.hint"),
			fontSize = tokens.font.micro,
			color = theme.warn(),
			maxWidth = C.layout.innerW(),
			maxLines = 3,
		}))
	end
	local loaded = C.tr("audio.ee.loaded", { input = tostring(ee.loaded.input or ""), output = tostring(ee.loaded.output or "") })
	table.insert(children, ui.label({
		text = loaded,
		fontSize = tokens.font.small,
		color = theme.muted(),
		maxWidth = C.layout.innerW(),
		maxLines = 2,
	}))
	table.insert(children, ui.row({ width = C.layout.innerW(), gap = tokens.gap.row, align = "center" }, {
		ui.label({
			text = C.tr("audio.ee.bypassLabel"),
			fontSize = tokens.font.small,
			color = theme.text(),
			maxWidth = T.labelW,
			maxLines = 1,
		}),
		ui.spacer({ flexGrow = 1 }),
		chip(C, C.tr("audio.ee.bypass." .. tostring(ee.bypass or "unknown")),
			if ee.bypass == "on" then "warn" else "muted", T.chipW),
		ui.button({
			key = "aud:ee:bypass",
			text = C.tr("audio.ee.bypassToggle"),
			controlSize = "sm",
			variant = "ghost",
			enabled = active,
			tooltip = if active then nil else C.tr("audio.ee.disabledHint"),
			onClick = function()
				if not active then return end
				C.onEeBypass("toggle")
			end,
		}),
	}))

	-- Los presets: uno por fila con el boton de cargar. El kind decide si el
	-- preset es de entrada o de salida (el CLI los separa).
	for _, kind in ipairs({ "output", "input" }) do
		local list = ee.presets[kind]
		if type(list) == "table" and #list > 0 then
			local rows: { any } = {}
			for _, name in ipairs(list) do
				table.insert(rows, ui.row({
					key = "aud:ee:preset:" .. kind .. ":" .. tostring(name),
					width = C.layout.innerW(),
					height = T.rowH,
					paddingH = T.padH,
					gap = tokens.gap.row,
					align = "center",
					fill = theme.alpha("surface_container", 0.25),
					radius = tokens.radius.sm,
				}, {
					ui.label({
						text = tostring(name),
						fontSize = tokens.font.small,
						color = theme.text(),
						maxWidth = T.nameW,
						maxLines = 1,
					}),
					ui.spacer({ flexGrow = 1 }),
					ui.button({
						key = "aud:ee:load:" .. kind .. ":" .. tostring(name),
						text = C.tr("audio.ee.load"),
						controlSize = "sm",
						variant = "secondary",
						enabled = active,
						tooltip = if active then nil else C.tr("audio.ee.disabledHint"),
						onClick = function()
							if not active then return end
							C.onEePreset(kind, tostring(name))
						end,
					}),
				}))
			end
			table.insert(children, C.kit.section(C.tr("audio.ee." .. kind), rows, { width = C.layout.innerW() }))
		end
	end
	return children
end

-- ── cuerpo ─────────────────────────────────────────────────────────────────

-- Alto aproximado de un nodo para repartir secciones entre paginas: usa el
-- alto explicito cuando existe y si no suma hijos/gaps con la tipografia.
local function nodeHeight(node: any, tokens: any): number
	if type(node) ~= "table" then return 0 end
	local props = node.props or {}
	if type(props.height) == "number" then return props.height end
	local name = node.__name
	if name == "label" then return (props.fontSize or tokens.font.small) + tokens.space.xs end
	local children = node.children or {}
	if name == "column" or name == "row" then
		local gap = props.gap or tokens.gap.section
		local total = 0
		local maxChild = 0
		for index, child in ipairs(children) do
			local h = nodeHeight(child, tokens)
			if name == "column" then
				if index > 1 then total += gap end
				total += h
			else
				if h > maxChild then maxChild = h end
			end
		end
		local height = if name == "column" then total else maxChild
		if props.padding ~= nil then height += props.padding * 2 end
		if height < tokens.font.small then height = tokens.font.small end
		return height
	end
	return tokens.audio.rowH
end

-- Cuerpo en paginas de secciones: cada pagina entra en el alto del cuerpo.
local function paginateBlocks(children: { any }, available: number, tokens: any): { any }
	local pages: { any } = {}
	local current: { any } = {}
	local used = 0
	local gap = tokens.gap.section
	for _, child in ipairs(children) do
		local h = nodeHeight(child, tokens)
		local need = h + (if #current > 0 then gap else 0)
		if #current > 0 and used + need > available then
			table.insert(pages, current)
			current = {}
			used = 0
			need = h
		end
		if #current > 0 then used += gap end
		used += h
		table.insert(current, child)
	end
	if #current > 0 then table.insert(pages, current) end
	if #pages == 0 then table.insert(pages, {}) end
	return pages
end

function M.body(C: any): any
	local tokens = C.tokens
	local data = C.data
	if type(data) ~= "table" or (data.status == "loading" and not C.state.hasData) then
		return stateView(C, C.tr("audio.loading"), C.tr("audio.loadingDesc"))
	end
	if data.status == "error" then
		return stateView(C, C.tr("audio.error.title"), tostring(data.message or C.state.error or ""), true)
	end
	local children: { any } = {}
	if C.section == "devices" then
		for _, node in ipairs(devicesView(C)) do table.insert(children, node) end
	elseif C.section == "codecs" then
		for _, node in ipairs(codecsView(C)) do table.insert(children, node) end
	else
		for _, node in ipairs(easyEffectsView(C)) do table.insert(children, node) end
	end
	local pagerH = tokens.umbriel.pagerH
	local listH = C.layout.bodyH()
	local contentH = listH - pagerH - tokens.gap.section
	if contentH < tokens.audio.rowH then contentH = tokens.audio.rowH end
	local pages = paginateBlocks(children, contentH, tokens)
	local pageNumber = pager.clamp(C.state.audioPage or 1, #pages)
	local nodes: { any } = pages[pageNumber] or {}
	return ui.column({ key = "aud:body-col", width = C.layout.innerW(), height = listH, gap = tokens.gap.section, align = "start" }, {
		ui.scroll({
			key = "aud:body",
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
			keyPrefix = "aud",
			onPage = C.onAudioPage,
		}),
	})
end

return M
