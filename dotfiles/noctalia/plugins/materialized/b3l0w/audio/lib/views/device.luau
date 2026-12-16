--!nonstrict
-- La card de dispositivo: la comparten las vistas de salidas y de entradas.
--
-- No lanza procesos ni lee archivos: sólo manda `send(action, payload)` con el
-- estado que publica el service. Los números salen de `tokens`/`panel_size` y
-- los colores de `theme`: acá no hay literales de padding ni de color.
--
-- Contexto (`ctx`): mode, width, data, prefs, tokens, theme, ui (el kit del
-- design system), layout, send, advanced, density, densityPad, gap, size,
-- tr, draft, fade y emptyHeight.

local M = {}

-- El volumen real de PipeWire llega en porcentaje y puede pasar de 100.
local MAX_VOLUME = 1.5

function M.percent(value: any): string
	return tostring(math.floor((tonumber(value) or 0) + 0.5)) .. "%"
end

-- ── la línea de detalle ──────────────────────────────────────────────

-- El estado, el códec, el sample rate, la latencia, la batería, el puerto, el
-- formato, los streams y el pin: una línea, sin más.
local function subtitle(ctx: any, row: any): string
	local tr = ctx.tr
	local data = ctx.data
	local parts: { string } = {}
	if row.active == true then
		table.insert(parts, tr("panel.active"))
	elseif row.bluetooth == true then
		table.insert(parts, tr("panel.bluetooth"))
	else
		table.insert(parts, tr("panel.available"))
	end
	if type(row.codec) == "string" and row.codec ~= "" then
		table.insert(parts, tr("panel.codec_now", { codec = string.upper(row.codec) }))
	end
	-- El sample rate REAL que publica el backend (no el pedido).
	local rate = tonumber(row.rate) or 0
	if rate > 0 then
		table.insert(parts, tr("panel.rate", { rate = tostring(rate) }))
	end
	if ctx.advanced == true then
		local latency = type(row.latency) == "table" and (tonumber(row.latency.actual) or 0) or 0
		if latency > 0 then
			table.insert(parts, tr("panel.latency", { latency = tostring(latency) }))
		end
	end
	if tonumber(row.battery) ~= nil and ctx.prefs.showBattery() then
		table.insert(parts, tr("panel.battery", { percent = M.percent(row.battery) }))
	end
	-- El puerto activo y el formato: sólo texto, el service no publica más.
	local port = tostring(row.activePort or "")
	if port ~= "" then
		table.insert(parts, port)
	end
	local factor = tostring(row.formFactor or "")
	if factor ~= "" then
		table.insert(parts, factor)
	end
	if row.kind == "sink" and row.active == true and (tonumber(data.streamCount) or 0) > 0 then
		table.insert(parts, tr("panel.streams", { count = tostring(data.streamCount) }))
	end
	if row.active == true and data.pinned == row.name then
		table.insert(parts, tr("panel.pinned"))
	end
	return table.concat(parts, "  ·  ")
end

-- ── selectores ───────────────────────────────────────────────────────

-- El nombre de un perfil de tarjeta.
local function profileLabel(ctx: any, profile: any): string
	local label = tostring(profile.description or profile.name)
	if profile.available == false then
		label = label .. " · " .. ctx.tr("panel.codec_unavailable")
	end
	return label
end

-- El nombre de un códec (un perfil `a2dp-sink-<codec>`).
local function codecLabel(ctx: any, profile: any): string
	local label = tostring(profile.codec or profile.name)
	if profile.telephony == true then
		label = label .. " (" .. ctx.tr("panel.codec_voice") .. ")"
	elseif profile.hires == true then
		label = label .. " (" .. ctx.tr("panel.codec_hires") .. ")"
	end
	return label
end

-- Un selector (perfil o códec). El índice elegido sale SIEMPRE del activo del
-- estado, nunca de un literal: con un índice fijo el refresco devuelve el
-- selector a la primera opción.
local function selectRow(ctx: any, row: any, items: any, title: string, action: string, prefix: string, labeler: any): any
	local tokens = ctx.tokens
	local theme = ctx.theme
	local options: { string } = {}
	local selected = 0
	for index, profile in ipairs(items) do
		table.insert(options, labeler(ctx, profile))
		if profile.active == true then
			selected = index - 1
		end
	end
	return ui.row({ gap = tokens.space.sm, align = "center" }, {
		ui.label({ text = title, fontSize = tokens.font.micro, color = theme.dim(), maxLines = 1 }),
		ui.select({
			key = prefix .. "-" .. tostring(row.name),
			options = options,
			selectedIndex = selected,
			flexGrow = 1,
			enabled = tostring(row.cardName or "") ~= "",
			onChange = function(value: any)
				local index = (math.floor(tonumber(value) or 0)) + 1
				local profile = items[index]
				if profile == nil or profile.active == true then
					return
				end
				ctx.send(action, { card = row.cardName, profile = profile.name })
			end,
		}),
	})
end

-- ── controles con borrador ──────────────────────────────────────────

-- El slider de volumen: el borrador local se dibuja y el valor viaja al
-- service SOLO al soltar (onDragEnd). Nunca una acción por tick del drag.
function M.volumeSlider(ctx: any, kind: string, name: any, shown: number, draftKey: string): any
	return ui.slider({
		key = draftKey,
		min = 0,
		max = MAX_VOLUME,
		step = 0.01,
		value = math.min(MAX_VOLUME, shown / 100),
		flexGrow = 1,
		onChange = function(next: any)
			ctx.draft[draftKey] = math.floor((tonumber(next) or 0) * 100 + 0.5)
		end,
		onDragEnd = function()
			local target = ctx.draft[draftKey]
			ctx.draft[draftKey] = nil
			if target == nil then
				return
			end
			ctx.send("set_volume", { kind = kind, name = name, value = target })
		end,
	})
end

-- El botón de mute de un dispositivo.
function M.muteButton(ctx: any, kind: string, name: any, muted: boolean, key: string?): any
	return ui.button({
		key = key,
		glyph = if muted then "volume-x" else "volume-2",
		controlSize = "sm",
		variant = if muted then "primary" else "ghost",
		tooltip = if muted then ctx.tr("panel.unmute") else ctx.tr("panel.mute"),
		onClick = function()
			ctx.send("toggle_mute", { kind = kind, name = name })
		end,
	})
end

-- Una fila de control con rango: etiqueta, slider y valor. La comparten el
-- volumen por canal y el balance estéreo: los dos son "un valor con rango".
local function controlRow(ctx: any, o: any): any
	local tokens = ctx.tokens
	local theme = ctx.theme
	local draftKey = o.key
	local draft = ctx.draft[draftKey]
	local shown = if draft ~= nil then draft else (tonumber(o.value) or 0)
	return ui.row({ gap = tokens.space.sm, align = "center" }, {
		ui.label({ text = o.label, fontSize = tokens.font.micro, color = theme.dim(), maxLines = 1 }),
		ui.slider({
			key = draftKey,
			min = o.min,
			max = o.max,
			step = 0.01,
			value = shown,
			flexGrow = 1,
			onChange = function(next: any)
				ctx.draft[draftKey] = tonumber(next) or 0
			end,
			onDragEnd = function()
				local target = ctx.draft[draftKey]
				ctx.draft[draftKey] = nil
				if target == nil then
					return
				end
				ctx.send(o.action, o.payload(target))
			end,
		}),
		ui.label({ text = o.format(shown), fontSize = tokens.font.micro, color = theme.muted(), maxLines = 1 }),
	})
end

-- Una fila por canal con su propio slider. El canal se identifica por su
-- nombre real (front-left / front-right…).
local function channelRow(ctx: any, row: any, index: number, channel: any): any
	local name = string.lower(tostring(channel.name or ""))
	local short = string.upper(tostring(channel.name or "?"))
	if string.find(name, "left", 1, true) ~= nil then
		short = ctx.tr("panel.channel_left")
	elseif string.find(name, "right", 1, true) ~= nil then
		short = ctx.tr("panel.channel_right")
	end
	return controlRow(ctx, {
		key = "ch:" .. tostring(row.name) .. ":" .. tostring(index),
		label = short,
		min = 0,
		max = MAX_VOLUME,
		-- El estado publica el canal en porcentaje (0..150) y el slider
		-- trabaja en 0..1.5: se convierte acá para que el valor y el
		-- payload hablen siempre en porcentaje.
		value = (tonumber(channel.percent) or 0) / 100,
		action = "set_channel_volume",
		format = function(value: number): string
			return M.percent(value * 100)
		end,
		payload = function(value: number): any
			return { kind = row.kind, name = row.name, channel = index, value = math.floor(value * 100 + 0.5) }
		end,
	})
end

-- El balance estéreo: -1 (izquierda) a 1 (derecha).
local function balanceRow(ctx: any, row: any): any
	return controlRow(ctx, {
		key = "bal:" .. tostring(row.name),
		label = ctx.tr("panel.balance"),
		min = -1,
		max = 1,
		value = tonumber(row.balance) or 0,
		action = "set_balance",
		format = function(value: number): string
			return tostring(math.floor(value * 100) / 100)
		end,
		payload = function(value: number): any
			return { kind = row.kind, name = row.name, value = value }
		end,
	})
end

-- ── las tarjetas ─────────────────────────────────────────────────────

-- La card de un dispositivo: nombre, detalle, mute, default, pin, volumen,
-- perfiles, códec y (con `show_advanced`) canales y balance.
function M.card(ctx: any, row: any, index: number): any
	local tokens = ctx.tokens
	local theme = ctx.theme
	local tr = ctx.tr
	local kind = tostring(row.kind or "sink")
	local draftKey = "vol:" .. tostring(row.name)
	local draft = ctx.draft[draftKey]
	local shown = if draft ~= nil then draft else (tonumber(row.volume) or 0)
	local data = ctx.data

	local title: { any } = {
		ui.label({
			text = tostring(row.description or row.name),
			fontSize = tokens.font.label,
			fontWeight = "bold",
			color = theme.text(),
			maxLines = 1,
			flexGrow = 1,
		}),
	}
	if row.active == true then
		table.insert(title, ctx.ui.chip(tr("panel.active"), theme.ok()))
	end

	local icon = if row.bluetooth == true then "headphones"
		elseif kind == "source" then "microphone"
		elseif row.muted == true then "volume-x"
		else "volume-2"

	local head: { any } = {
		ui.glyph({ name = icon, size = tokens.icon.md, color = if row.active == true then theme.accent() else theme.dim() }),
		ui.column({ gap = 1, flexGrow = 1 }, {
			ui.row({ gap = tokens.space.xs, align = "center", flexGrow = 1 }, title),
			ui.label({
				text = subtitle(ctx, row),
				fontSize = tokens.font.micro,
				color = if row.active == true then theme.info() else theme.dim(),
				maxLines = 1,
				flexGrow = 1,
			}),
		}),
		ui.label({ text = M.percent(shown), fontSize = tokens.font.small, color = theme.muted(), maxLines = 1 }),
		M.muteButton(ctx, kind, row.name, row.muted == true, "mute-" .. tostring(row.name)),
	}

	local controls: { any } = {
		M.volumeSlider(ctx, kind, row.name, shown, draftKey),
		ui.button({
			key = "use-" .. tostring(row.name),
			text = if row.active == true then tr("panel.is_default") else tr("panel.use"),
			controlSize = "sm",
			variant = if row.active == true then "ghost" else "outline",
			enabled = row.active ~= true,
			onClick = function()
				ctx.send("set_default", { kind = kind, name = row.name })
			end,
		}),
	}

	-- El pin sólo tiene sentido en la salida por defecto.
	if kind == "sink" then
		local pinned = row.active == true and data.pinned == row.name
		table.insert(controls, ui.button({
			key = "pin-" .. tostring(row.name),
			glyph = if pinned then "pin" else "pinned-off",
			controlSize = "sm",
			variant = if pinned then "primary" else "ghost",
			tooltip = if pinned then tr("panel.unpin_tip") else tr("panel.pin_tip"),
			visible = row.active == true,
			onClick = function()
				if pinned then
					ctx.send("unpin_default", {})
				else
					ctx.send("pin_default", { name = row.name })
				end
			end,
		}))
		-- Mover todo lo que está sonando a esta salida.
		table.insert(controls, ui.button({
			key = "move-" .. tostring(row.name),
			text = tr("panel.move_here"),
			glyph = "corner-down-right",
			controlSize = "sm",
			variant = "ghost",
			visible = row.active ~= true,
			tooltip = tr("panel.move_here_tip"),
			onClick = function()
				ctx.send("move_streams", { sink = row.name })
			end,
		}))
	end

	local children: { any } = {
		ui.row({ gap = tokens.space.sm, align = "center" }, head),
		ui.row({ gap = tokens.space.sm, align = "center" }, controls),
	}

	-- El perfil de la tarjeta y, para bluetooth, el códec (mismo comando,
	-- otra lista: los A2DP son los perfiles `a2dp-sink-<codec>`).
	if type(row.profiles) == "table" and #row.profiles > 1 then
		table.insert(children, selectRow(ctx, row, row.profiles, tr("panel.profile"), "set_profile", "profile", profileLabel))
	end
	if type(row.codecs) == "table" and #row.codecs > 0 then
		table.insert(children, selectRow(ctx, row, row.codecs, tr("panel.codec"), "set_codec", "codec", codecLabel))
	end

	-- Los controles finos: sólo con la vista avanzada.
	local channels = row.channels or {}
	if ctx.advanced == true and #channels > 1 then
		for channelIndex, channel in ipairs(channels) do
			table.insert(children, channelRow(ctx, row, channelIndex, channel))
		end
		if #channels == 2 then
			table.insert(children, balanceRow(ctx, row))
		end
	end

	return ui.column({
		key = "dev-" .. tostring(row.name),
		align = "stretch",
		gap = tokens.space.xs,
		padding = ctx.densityPad,
		fill = theme.alpha("surface_container", 0.35),
		radius = tokens.radius.md,
		border = if row.active == true then theme.accent() else theme.border(),
		borderWidth = 1,
		opacity = ctx.fade(index),
	}, children)
end

-- La tarjeta maestra de la salida o la entrada por defecto: descripción, mute
-- y volumen. Es la primera fila de la pantalla.
function M.masterCard(ctx: any, kind: string, row: any, width: number?): any
	local tokens = ctx.tokens
	local theme = ctx.theme
	local tr = ctx.tr
	local title = if kind == "source" then tr("panel.master_input") else tr("panel.master_output")

	local props: any = {
		align = "stretch",
		gap = tokens.space.xs,
		padding = ctx.densityPad,
		fill = theme.alpha("surface_container", 0.35),
		radius = tokens.radius.md,
	}
	if width ~= nil then
		props.width = width
	end

	if row == nil then
		return ui.column(props, {
			ui.label({ text = title, fontSize = tokens.font.micro, color = theme.muted(), maxLines = 1 }),
			ui.label({
				text = if kind == "source" then tr("panel.no_input") else tr("panel.no_output"),
				fontSize = tokens.font.body,
				color = theme.dim(),
				maxLines = 1,
			}),
		})
	end

	local draftKey = "master:" .. kind .. ":" .. tostring(row.name)
	local draft = ctx.draft[draftKey]
	local shown = if draft ~= nil then draft else (tonumber(row.volume) or 0)
	local icon = if row.bluetooth == true then "headphones"
		elseif kind == "source" then "microphone"
		elseif row.muted == true then "volume-x"
		else "volume-2"

	return ui.column(props, {
		ui.row({ gap = tokens.space.sm, align = "center" }, {
			ui.glyph({ name = icon, size = tokens.icon.sm, color = if row.muted == true then theme.warn() else theme.accent() }),
			ui.column({ gap = 1, flexGrow = 1 }, {
				ui.label({ text = title, fontSize = tokens.font.micro, color = theme.muted(), maxLines = 1 }),
				ui.label({
					text = tostring(row.description or row.name),
					fontSize = tokens.font.body,
					fontWeight = "medium",
					color = theme.text(),
					maxLines = 2,
					flexGrow = 1,
				}),
			}),
			M.muteButton(ctx, kind, row.name, row.muted == true, "master-mute-" .. kind),
		}),
		ui.row({ gap = tokens.space.sm, align = "center" }, {
			M.volumeSlider(ctx, kind, row.name, shown, draftKey),
			ui.label({
				text = M.percent(shown),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxLines = 1,
			}),
		}),
	})
end

-- La barra de perfiles de audio: los tres perfiles (música, telephonía,
-- Hi-Res). El que está activo sale del estado publicado por el service
-- (`audioProfile`), nunca de un literal. Muestra el sample rate REAL que
-- publica el backend.
local PROFILE_IDS = { "music", "telephony", "hires" }

function M.profileBar(ctx: any): any
	local tokens = ctx.tokens
	local theme = ctx.theme
	local tr = ctx.tr
	local data = ctx.data
	if #(data.sinks or {}) == 0 then
		return nil
	end

	local buttons: { any } = {}
	for _, profileId in ipairs(PROFILE_IDS) do
		local label = tr("panel.profile_" .. profileId)
		local active = data.audioProfile == profileId
		table.insert(buttons, ui.button({
			key = "profile-" .. profileId,
			text = label,
			controlSize = "sm",
			variant = if active then "secondary" else "ghost",
			selected = active,
			tooltip = label .. " · " .. tr("panel.profile_hint"),
			onClick = function()
				ctx.send("apply_profile", { profile = profileId })
			end,
		}))
	end

	local rate = tonumber(data.rateActual) or 0
	return ui.column({ gap = tokens.space.xs, align = "stretch" }, {
		ui.row({ gap = tokens.space.sm, align = "center" }, {
			ui.label({ text = tr("panel.audio_profile"), fontSize = tokens.font.micro, color = theme.dim(), maxLines = 1 }),
			ui.spacer({ flexGrow = 1 }),
			ui.label({
				text = if rate > 0 then tr("panel.rate", { rate = tostring(rate) }) else "",
				fontSize = tokens.font.micro,
				color = theme.dim(),
				maxLines = 1,
				flexGrow = 1,
			}),
		}),
		ui.row({ gap = tokens.space.sm, align = "center" }, buttons),
	})
end

-- El alto estimado de una card: la geometría la calcula `panel_size`.
function M.cardHeight(ctx: any, row: any): number
	local channels = row.channels or {}
	local profiles = 0
	local codecs = 0
	if type(row.profiles) == "table" and #row.profiles > 1 then
		profiles = 1
	end
	if type(row.codecs) == "table" and #row.codecs > 0 then
		codecs = 1
	end
	local channelRows = 0
	local balance = false
	if ctx.advanced == true and #channels > 1 then
		channelRows = #channels
		balance = #channels == 2
	end
	return ctx.size.cardHeight({
		density = ctx.density,
		profiles = profiles,
		codecs = codecs,
		channels = channelRows,
		balance = balance,
	})
end

return M
