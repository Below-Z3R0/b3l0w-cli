--!nonstrict
-- Vista Sunshine: unit, fix de dos pasos, puertos, encoder, sesión y config.
--
-- Sin `require`: todo llega por el contexto `C` que arma `lib/screen.luau`.
-- Regla dura: ninguna de estas cards escribe sobre el unit; el único botón
-- que escribe corre reset-failed + start y sólo aparece con el unit en failed.

local M = {}

-- Código de aviso del service -> clave de traducción. Explícito a propósito:
-- una clave armada por concatenación se rompe sin que el auditor la vea.
local WARN_KEY = {
	capture = "panel.sun.warn_capture",
	output = "panel.sun.warn_output",
	encoder = "panel.sun.warn_encoder",
	ports = "panel.sun.warn_ports",
	http = "panel.sun.warn_http",
	state = "panel.sun.warn_state",
}

local function tbl(value)
	return if type(value) == "table" then value else {}
end

local function sun(C)
	return tbl(C.state.get(C.keys.state).sun)
end

local function busy(C)
	return C.state.get(C.keys.status).busy == true
end

local function age(C, stamp)
	return C.fmt.age_text(stamp, C.T, C.trp)
end

local function sunStateColor(C, state)
	if state == "active" then
		return C.theme.ok()
	end
	if state == "failed" then
		return C.theme.danger()
	end
	return C.theme.warn()
end

local function chip(C, text, color)
	return C.kit.chip(C.layout.ellipsis(text, 50), color)
end

-- El código HTTP del panel web de Sunshine, Traducido: `000` no es un código
-- (es "no hubo respuesta"), `401` es "pide credenciales" y un 2xx/3xx es
-- "respondió". Mostrar el número crudo era el defecto 8 de la auditoría.
local function webText(C, data)
	local http = tostring(data.http or "")
	if http == "" or http == "000" then
		return C.T("panel.sun.no_response")
	end
	if http == "401" then
		return C.T("panel.sun.http_auth")
	end
	local code = tonumber(http)
	if code ~= nil and code >= 200 and code < 400 then
		return C.T("panel.sun.http_up")
	end
	return C.T("panel.sun.http_error", { code = http })
end

-- ── métricas ───────────────────────────────────────────────────────────

-- Puertos que escuchan y estado del panel web: los dos números del
-- streaming. El ancho lo calcula `panel_size`.
local function metricsRow(C)
	local data = sun(C)
	local ports = tbl(data.ports)
	local count = tonumber(ports.count) or 0
	local expected = tonumber(ports.expected) or 0
	local width = C.G.metricWidth(C.width, 2)
	return ui.row({ gap = C.tokens.space.sm, align = "start", height = C.G.METRIC_H }, {
		C.kit.metric(C.T("panel.sun.metric_ports"), count .. "/" .. tostring(expected), {
			width = width,
			color = if count < expected then C.theme.warn() else C.theme.text(),
		}),
		C.kit.metric(C.T("panel.sun.metric_web"), webText(C, data), {
			width = width,
			color = if data.http_ok == true then C.theme.ok() else C.theme.danger(),
		}),
	})
end

-- ── unit ────────────────────────────────────────────────────────────────

-- La unit de Sunshine: estado, puertos, web, reinicios y el aviso de que el
-- plugin no toca el servicio. Nada de esto escribe.
local function unitCard(C)
	local data = sun(C)
	local state = tostring(data.state or "—")
	local ports = tbl(data.ports)
	local restarts = tonumber(data.nrestarts) or 0

	local portColor = C.theme.ok()
	if (tonumber(ports.count) or 0) < (tonumber(ports.expected) or 4) then
		portColor = C.theme.warn()
	end

	return C.kit.card({
		ui.row({ gap = C.tokens.space.sm, align = "center" }, {
			ui.glyph({ name = "screen-share", size = C.tokens.icon.sm, color = sunStateColor(C, state) }),
			ui.label({ text = C.T("panel.sun.unit_title"), fontSize = C.tokens.font.label, fontWeight = "semibold" }),
			chip(C, state, sunStateColor(C, state)),
			chip(C, C.T("panel.sun.ports") .. " " .. tostring(tonumber(ports.count) or 0) .. "/" .. tostring(tonumber(ports.expected) or 4), portColor),
			chip(C, C.T("panel.sun.web") .. " " .. webText(C, data), if data.http_ok == true then C.theme.ok() else C.theme.danger()),
			ui.spacer({ flexGrow = 1 }),
			ui.label({ text = tostring(data.substate or ""), fontSize = C.tokens.font.micro, color = C.theme.dim(), maxLines = 1 }),
		}),
		-- Reinicios del unit: Sunshine se cae y vuelve solo; con NRestarts > 0
		-- el problema es del servicio, no de la config.
		ui.label({
			text = C.T("panel.sun.nrestarts", { n = tostring(restarts) })
				.. (if restarts > 0 then "  " .. C.T("panel.sun.nrestarts_warn") else ""),
			fontSize = C.tokens.font.micro,
			color = if restarts > 0 then C.theme.warn() else C.theme.dim(),
			maxLines = 1,
		}),
		ui.label({
			text = C.T("panel.sun.no_touch"),
			fontSize = C.tokens.font.micro,
			color = C.theme.dim(),
			maxLines = 2,
		}),
		ui.row({ gap = C.tokens.space.sm, align = "center" }, {
			ui.label({
				text = C.T("panel.sun.ports_list", { list = table.concat(ports.list or {}, ", ") }),
				fontSize = C.tokens.font.micro,
				color = C.theme.muted(),
				maxLines = 1,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.button({
				text = C.T("panel.sun.open_web"),
				glyph = "external-link",
				-- Es la única acción primaria de la card: en sm se leía como
				-- un botón más y quedaba chico al lado de la lista de puertos.
				controlSize = "md",
				variant = "primary",
				tooltip = C.T("panel.sun.open_web_tip") .. " " .. C.url(),
				enabled = not busy(C),
				onClick = function()
					C.S.flash = C.T("panel.sun.opening")
					C.S.flashAt = os.time()
					C.send({ action = "open_web" })
					C.render()
				end,
			}),
			ui.button({
				glyph = "copy",
				controlSize = "sm",
				variant = "ghost",
				tooltip = C.T("panel.sun.copy_url"),
				onClick = function()
					C.copy(C.url())
				end,
			}),
		}),
	}, {
		key = "sun-card",
		width = C.width,
		height = C.G.sunUnitHeight(C.S.mode),
		gap = C.tokens.space.xs,
		fill = C.theme.surface(),
	})
end

-- reset-failed + start: el único write sobre el unit, en dos pasos.
local function fixRow(C)
	local data = sun(C)
	if data.failed ~= true then
		return nil
	end
	local confirming = C.S.confirm == "sun-fix"
	return C.kit.card({
		ui.row({ gap = C.tokens.space.sm, align = "center" }, {
			ui.glyph({ name = "alert-triangle", size = C.tokens.icon.md, color = C.theme.danger() }),
			ui.column({ gap = 2, flexGrow = 1, minWidth = 0, align = "start" }, {
				ui.label({ text = C.T("panel.sun.fix_hint"), fontSize = C.tokens.font.micro, color = C.theme.danger(), maxLines = 2 }),
				ui.label({
					text = if confirming then C.T("panel.sun.fix_confirm_text") else C.T("panel.sun.fix_cmd"),
					fontSize = C.tokens.font.micro,
					color = C.theme.danger(),
					maxLines = 2,
				}),
			}),
			ui.button({
				text = if confirming then C.T("panel.sun.fix_do") else C.T("panel.sun.fix"),
				glyph = "arrow-back-up",
				controlSize = "sm",
				variant = if confirming then "primary" else "outline",
				tooltip = C.T("panel.sun.fix_tip"),
				enabled = not busy(C),
				onClick = function()
					if C.S.confirm ~= "sun-fix" then
						C.S.confirm = "sun-fix"
						C.render()
						return
					end
					C.S.confirm = nil
					C.send({ action = "reset_failed" })
					C.render()
				end,
			}),
		}),
	}, { key = "sun-fix", width = C.width, height = C.G.SUN_FIX_H, gap = C.tokens.space.sm, fill = C.theme.chip() })
end

-- ── puertos ────────────────────────────────────────────────────────────

-- Los puertos que el producto espera, uno por uno: con Sunshine a medio
-- arrancar el conteo "3/4" no dice cuál falta.
local function portsCard(C)
	local data = sun(C)
	local listening = {}
	for _, port in ipairs(tbl(data.ports).list or {}) do
		table.insert(listening, tostring(port))
	end

	local children = {
		ui.row({ gap = C.tokens.space.sm, align = "center" }, {
			ui.label({ text = C.T("panel.sun.ports_title"), fontSize = C.tokens.font.small, fontWeight = "semibold" }),
			ui.spacer({ flexGrow = 1 }),
			ui.label({
				text = C.T("panel.sun.ports_expected", { count = tostring(tonumber(tbl(data.ports).expected) or 0) }),
				fontSize = C.tokens.font.micro,
				color = C.theme.dim(),
				maxLines = 1,
			}),
		}),
	}
	for _, port in ipairs(C.expectedPorts or {}) do
		local ok = false
		for _, live in ipairs(listening) do
			if live == port then
				ok = true
			end
		end
		table.insert(children, ui.row({ gap = C.tokens.space.sm, align = "center" }, {
			ui.glyph({
				name = if ok then "check" else "minus",
				size = C.tokens.icon.xs,
				color = if ok then C.theme.ok() else C.theme.dim(),
			}),
			ui.label({ text = port, fontSize = C.tokens.font.micro, color = if ok then C.theme.text() else C.theme.dim() }),
			ui.spacer({ flexGrow = 1 }),
			ui.label({
				text = if ok then C.T("panel.sun.port_listening") else C.T("panel.sun.port_missing"),
				fontSize = C.tokens.font.micro,
				color = if ok then C.theme.ok() else C.theme.dim(),
				maxLines = 1,
			}),
		}))
	end

	return C.kit.card(children, {
		key = "sun-ports",
		width = C.width,
		height = C.G.sunPortsHeight(C.S.mode),
		gap = C.tokens.space.xs,
		fill = C.theme.surface(),
	})
end

-- ── encoder ────────────────────────────────────────────────────────────

local function encoderCard(C)
	local data = sun(C)
	local encoder = tbl(data.encoder)
	local kind = tostring(encoder.kind or "")
	local good = kind == "vaapi"
	local bad = tostring(encoder.bad or "")

	return C.kit.card({
		ui.row({ gap = C.tokens.space.sm, align = "center" }, {
			ui.label({ text = C.T("panel.sun.encoder_title"), fontSize = C.tokens.font.small, fontWeight = "semibold" }),
			chip(C, if kind ~= "" then kind else "—", if good then C.theme.ok() else C.theme.warn()),
			ui.spacer({ flexGrow = 1 }),
			ui.label({
				text = C.T("panel.sun.encoder_conf", { value = tostring(tbl(data.conf).encoder or "—") }),
				fontSize = C.tokens.font.micro,
				color = C.theme.dim(),
				maxLines = 1,
			}),
		}),
		ui.label({
			text = "H.264: " .. (if tostring(encoder.h264 or "") ~= "" then tostring(encoder.h264) else C.T("panel.sun.encoder_none")),
			fontSize = C.tokens.font.micro,
			color = if good then C.theme.muted() else C.theme.dim(),
			maxLines = 1,
		}),
		ui.label({
			text = "HEVC: " .. (if tostring(encoder.hevc or "") ~= "" then tostring(encoder.hevc) else C.T("panel.sun.encoder_none")),
			fontSize = C.tokens.font.micro,
			color = if good then C.theme.muted() else C.theme.dim(),
			maxLines = 1,
		}),
		ui.label({
			text = if bad ~= "" then C.T("panel.sun.encoder_bad", { value = bad }) else C.T("panel.sun.encoder_ok"),
			fontSize = C.tokens.font.micro,
			color = if bad ~= "" then C.theme.danger() else C.theme.ok(),
			maxLines = 2,
		}),
	}, {
		key = "sun-encoder",
		width = C.width,
		height = C.G.sunEncoderHeight(C.S.mode),
		gap = C.tokens.space.xs,
		fill = C.theme.surface(),
	})
end

-- ── sesión ──────────────────────────────────────────────────────────────

local function sessionCard(C)
	local data = sun(C)
	local session = tbl(data.session)
	local has = tonumber(session.at) ~= nil
	-- La verdad de campo: conexiones ESTABLISHED a los puertos de Sunshine.
	-- El log no registra el cierre abrupto.
	local established = tonumber(data.established) or 0
	local live = established > 0
	local text = C.T("panel.sun.session_none")
	local color = C.theme.dim()
	if has then
		if session.ended == true then
			text = C.T("panel.sun.session_ended", {
				stamp = tostring(session.stamp or "—"),
				age = age(C, session.at),
				by = tostring(session.ended_by or ""),
			})
			color = C.theme.muted()
		elseif live then
			text = C.T("panel.sun.session_active", {
				stamp = tostring(session.stamp or "—"),
				age = age(C, session.at),
			})
			color = C.theme.ok()
		else
			-- El log dice que conectó pero no hay conexión establecida: el
			-- cliente se fue sin cerrar la sesión.
			text = C.T("panel.sun.session_ended", {
				stamp = tostring(session.stamp or "—"),
				age = age(C, session.at),
				by = C.T("panel.sun.session_no_conn"),
			})
			color = C.theme.muted()
		end
	end

	return C.kit.card({
		ui.row({ gap = C.tokens.space.sm, align = "center" }, {
			ui.label({ text = C.T("panel.sun.session_title"), fontSize = C.tokens.font.small, fontWeight = "semibold" }),
			chip(C, if live then C.T("panel.sun.session_live") else C.T("panel.sun.session_idle"), if live then C.theme.ok() else C.theme.dim()),
			ui.spacer({ flexGrow = 1 }),
			ui.label({
				text = C.T("panel.sun.session_conn", { count = tostring(established) }),
				fontSize = C.tokens.font.micro,
				color = C.theme.dim(),
				maxLines = 1,
			}),
		}),
		ui.label({ text = C.layout.ellipsis(text, C.G.SELF_LINE), fontSize = C.tokens.font.micro, color = color, maxLines = 2 }),
	}, {
		key = "sun-session",
		width = C.width,
		height = C.G.sunSessionHeight(C.S.mode),
		gap = C.tokens.space.xs,
		fill = C.theme.surface(),
	})
end

-- ── config ──────────────────────────────────────────────────────────────

local function configCard(C)
	local data = sun(C)
	local conf = tbl(data.conf)
	local capture = tostring(conf.capture or "")
	local output = tostring(conf.output or "")
	local outputs = tbl(data.outputs)
	local outputOk = data.output_ok ~= false

	local warnings = {}
	for _, entry in ipairs(data.warnings or {}) do
		local key = WARN_KEY[tostring(tbl(entry).code or "")]
		if key ~= nil then
			table.insert(warnings, ui.label({
				text = C.T(key, { value = tostring(entry.value or "") }),
				fontSize = C.tokens.font.micro,
				color = C.theme.warn(),
				maxLines = 1,
			}))
		end
	end

	local children = {
		ui.row({ gap = C.tokens.space.sm, align = "center" }, {
			ui.label({ text = C.T("panel.sun.config_title"), fontSize = C.tokens.font.small, fontWeight = "semibold" }),
			chip(C, "capture " .. (if capture ~= "" then capture else "—"), if capture == "wlr" then C.theme.ok() else C.theme.warn()),
			chip(C, "output " .. (if output ~= "" then output else "—"), if outputOk then C.theme.ok() else C.theme.warn()),
			ui.spacer({ flexGrow = 1 }),
			ui.label({
				text = C.T("panel.sun.outputs", { list = if #outputs > 0 then table.concat(outputs, ", ") else "—" }),
				fontSize = C.tokens.font.micro,
				color = C.theme.dim(),
				maxLines = 1,
			}),
		}),
	}
	-- Los avisos caben en tres líneas: si hay más, el último resumen.
	for index, warning in ipairs(warnings) do
		if index <= 3 then
			table.insert(children, warning)
		end
	end
	if #warnings == 0 then
		table.insert(children, ui.label({
			text = C.T("panel.sun.config_ok"),
			fontSize = C.tokens.font.micro,
			color = C.theme.ok(),
			maxLines = 1,
		}))
	end

	return C.kit.card(children, {
		key = "sun-config",
		width = C.width,
		height = C.G.sunConfigHeight(#warnings, C.S.mode),
		gap = C.tokens.space.xs,
		fill = C.theme.surface(),
	})
end

-- ── cuerpo ───────────────────────────────────────────────────────────────

function M.build(C)
	return {
		body = function()
			if sun(C).state == nil then
				-- Todavía no hay lectura del unit: un esqueleto, no un
				-- "inactive" inventado.
				return ui.column({ gap = C.G.GAP, align = "stretch", height = C.height }, {
					C.kit.skeleton(3, C.width),
				})
			end

			local children = { metricsRow(C), unitCard(C) }
			local fix = fixRow(C)
			if fix ~= nil then
				table.insert(children, fix)
			end
			if C.S.mode == "float" then
				table.insert(children, portsCard(C))
			end
			table.insert(children, encoderCard(C))
			table.insert(children, sessionCard(C))
			table.insert(children, configCard(C))

			-- El espacio que sobra se reparte entre las cards: una columna
			-- que termina antes del pie se ve como un panel a medio llenar.
			return ui.column({ gap = C.G.GAP, align = "stretch", height = C.height }, children)
		end,
	}
end

return M
