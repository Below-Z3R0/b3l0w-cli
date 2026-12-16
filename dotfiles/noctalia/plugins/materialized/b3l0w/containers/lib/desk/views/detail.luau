local M = {}

-- Recibe el contexto del núcleo (`C`) y devuelve las vistas ya armadas; el
-- módulo no guarda estado propio ni declara globales.
function M.build(C: any): any
	local T, theme, ui, kit, layout, anim, G = C.T, C.theme, C.ui, C.kit, C.layout, C.anim, C.G
	local S, state, prefs, send, render = C.S, C.state, C.prefs, C.send, C.render
	local list, snap, status = C.list, C.snap, C.status
	local statsRows, statsByName, eventRows, diskRows = C.statsRows, C.statsByName, C.eventRows, C.diskRows
	local findContainer, runningContainers = C.findContainer, C.runningContainers
	local pageSizeFor, pageSize, pageFooter = C.pageSizeFor, C.pageSize, C.pageFooter
	local matches, filtered = C.matches, C.filtered
	local celda, chip, iconButton, emptyState = C.celda, C.chip, C.iconButton, C.emptyState
	local sectionTitle, stateColor, metricCard = C.sectionTitle, C.stateColor, C.metricCard
	local tableHeader, usageBar = C.tableHeader, C.usageBar
	local fechaLegible = C.fechaLegible
	local topContainerRow, daemonInfo, eventRow = C.topContainerRow, C.daemonInfo, C.eventRow
	local CONTENT_PAD, CARD_GAP, TOOLBAR_H, FOOTER_H, ROW_H = G.CONTENT_PAD, G.CARD_GAP, G.TOOLBAR_H, G.FOOTER_H, G.ROW_H
	local CARD_H, BODY_PAD = G.CARD_H, G.BODY_PAD
	local viewport = G.viewport
	local enginesList, enginesDisponibles, engineChips = C.enginesList, C.enginesDisponibles, C.engineChips
	local keys = C.keys
	local SNAP_KEY, STATUS_KEY, LOGS_KEY, DETAIL_KEY = keys.SNAP, keys.STATUS, keys.LOGS, keys.DETAIL
	local DISK_KEY, INFO_KEY, EXEC_KEY, TOP_KEY, DIFF_KEY = keys.DISK, keys.INFO, keys.EXEC, keys.TOP, keys.DIFF
	local PORTS_KEY, HUB_KEY, VOLINFO_KEY, NETINFO_KEY = keys.PORTS, keys.HUB, keys.VOLINFO, keys.NETINFO
	local COMPOSEFILE_KEY, LOGSTREAM_KEY = keys.COMPOSEFILE, keys.LOGSTREAM
	local DETAIL_TABS = C.detailTabs
	local redact = C.redact

local function detailView(): any
	local id = S.target or ""
	local container = findContainer(id)
	local datos = state.table(DETAIL_KEY)
	-- FV-02: el `inspect`/`stats` publicado puede ser del contenedor
	-- ANTERIOR: `send({action="detail"})` es asíncrono y el render corre
	-- antes de la respuesta. Sin este chequeo, el detalle de B muestra los
	-- datos de A (el tab de logs ya validaba `logs.id == id`).
	local coincide = tostring(datos.id or "") == id
	local info = if coincide and type(datos.inspect) == "table" then datos.inspect else {}
	local nombre = tostring((container and container.name) or info.name or id)
	local mapa = if coincide and type(datos.stats) == "table" then datos.stats else {}
	local stats = mapa[id] or mapa[nombre]
	local tabs: { any } = {}
	for _, tab in ipairs(DETAIL_TABS) do
		local activa = S.detailTab == tab
		table.insert(tabs, ui.button({
			text = T("desktop.detail." .. tab),
			controlSize = "sm",
			variant = "ghost",
			selected = activa,
			onClick = function()
				S.detailTab = tab
				-- Las pestañas de `top`/`diff` piden su lista del
				-- contenedor que se está mirando (si no, muestran la
				-- del anterior).
				if tab == "top" then
					S.topId = id
					send({ action = "top", id = id })
				elseif tab == "diff" then
					S.diffId = id
					send({ action = "diff", id = id })
				end
				render()
			end,
		}))
	end

	local cuerpo: { any } = {}
	if S.detailTab == "summary" then
		-- Cada dato en una fila etiqueta + valor: antes eran labels sueltos
		-- con el ISO crudo, sin alinear y sin jerarquía.
		local datos: { any } = {}
		local function dato(etiqueta: string, valor: string, color: string?)
			table.insert(datos, ui.row({ gap = 8, align = "center" }, {
				celda(etiqueta, 120, { fontSize = 11, color = theme.muted() }),
				ui.label(layout.text(valor, { fontSize = 12, color = color or theme.text(), flexGrow = 1 })),
			}))
		end
		dato(T("desktop.col.image"), tostring(info.image or (container and container.image) or "-"))
		dato(T("panel.detail.started"), fechaLegible(tostring(info.startedAt or "")))
		dato(T("panel.detail.restarts"), tostring(info.restartCount or 0))
		dato(T("panel.detail.policy"), tostring(info.restartPolicy or "-"))
		if type(info.networks) == "table" and #info.networks > 0 then
			dato(T("panel.detail.networks"), table.concat(info.networks, ", "), theme.info())
		end
		dato(T("desktop.col.id"), string.sub(id, 1, 12))
		table.insert(cuerpo, ui.column({ gap = 6, padding = 12, radius = 10, fill = theme.raised(), align = "stretch" }, datos))

		-- Métricas en tarjetas: el texto plano "net · io · pids" no se leía.
		local metricas: { any } = {}
		if stats ~= nil then
			local cpuPct = tonumber(stats.cpuPct) or 0
			local memPct = tonumber(stats.memPct) or 0
			table.insert(metricas, metricCard(T("panel.detail.cpu"), string.format("%.1f%%", cpuPct), T("panel.detail.cpu"), theme.info(), 170))
			table.insert(metricas, metricCard(T("panel.detail.memory"), string.format("%.0f%%", memPct), tostring(stats.memUsage or "-"), theme.warn(), 210))
			table.insert(metricas, metricCard(T("desktop.detail.pids"), tostring(stats.pids or 0), T("desktop.detail.pids"), theme.dim(), 130))
		else
			table.insert(metricas, ui.label({ text = T("panel.detail.no_stats"), fontSize = 11, color = theme.dim() }))
		end
		table.insert(cuerpo, ui.row({ gap = 10, align = "stretch" }, metricas))
		if stats ~= nil then
			table.insert(cuerpo, ui.label(layout.text(
				T("desktop.detail.netio") .. " · " .. tostring(stats.netIo or "-") .. "     " ..
				T("desktop.detail.blockio") .. " · " .. tostring(stats.blockIo or "-"),
				{ fontSize = 11, color = theme.muted() }
			)))
		end
		-- Límites de CPU y memoria: `docker update` los aplica en caliente,
		-- sin recrear el contenedor.
		table.insert(cuerpo, ui.column({ gap = 8, padding = 12, radius = 10, fill = theme.raised(), align = "stretch" }, {
			ui.label({ text = T("desktop.limits_title"), fontSize = 12, fontWeight = "semibold" }),
			ui.row({ gap = 8, align = "center" }, {
			celda(T("desktop.limits_cpus"), 90, { fontSize = 11, color = theme.muted() }),
			ui.input({
				key = "form-limitCpus",
				value = tostring(S.form.limitCpus or ""),
				placeholder = "0.5",
				controlSize = "sm",
				width = 90,
				onChange = function(texto: any)
					S.form.limitCpus = tostring(texto or "")
				end,
			}),
			celda(T("desktop.limits_memory"), 80, { fontSize = 11, color = theme.muted() }),
			ui.input({
				key = "form-limitMemory",
				value = tostring(S.form.limitMemory or ""),
				placeholder = "512m",
				controlSize = "sm",
				width = 90,
				onChange = function(texto: any)
					S.form.limitMemory = tostring(texto or "")
				end,
			}),
			ui.button({
				text = T("desktop.limits_apply"),
				controlSize = "sm",
				variant = "primary",
				enabled = (tostring(S.form.limitCpus or "") ~= "" or tostring(S.form.limitMemory or "") ~= ""),
				onClick = function()
					if tostring(S.form.limitCpus or "") == "" and tostring(S.form.limitMemory or "") == "" then
						return
					end
					send({
						action = "update_limits",
						id = id,
						cpus = S.form.limitCpus or "",
						memory = S.form.limitMemory or "",
					})
				end,
			}),
			}),
		}))
	elseif S.detailTab == "ports" then
		-- Cada puerto publicado se abre en el navegador con un clic: es lo
		-- que hace Docker Desktop y ahorra copiar el puerto a mano.
		local abreUrl = noctalia.getConfig("open_url_on_click") ~= false
		-- FV-11: `ports` puede no ser una lista: sin la guarda, `ipairs`
		-- reventaba con un payload raro.
		local puertos = type(container and container.ports) == "table" and container.ports or {}
		for _, puerto in ipairs(puertos) do
			local hostPort = tostring(puerto.hostPort or 0)
			-- El CLI ya calcula la URL; si no viene, se arma con el puerto.
			local url = tostring(puerto.url or ("http://localhost:" .. hostPort))
			table.insert(cuerpo, ui.row({ gap = 8, align = "stretch" }, {
				ui.label({
					text = tostring(puerto.hostIp or "") .. ":" .. hostPort .. " → " .. tostring(puerto.containerPort or "") .. "/" .. tostring(puerto.protocol or "tcp"),
					fontSize = 12,
					color = theme.info(),
					flexGrow = 1,
				}),
				-- FA-09: con `open_url_on_click` apagado el botón no abre la
				-- URL (igual que en el panel compacto).
				iconButton("external-link", T("desktop.open_port"), abreUrl, function()
					if not abreUrl then
						return
					end
					-- El panel no lanza procesos: el service abre la URL.
					send({ action = "open_url", url = url })
				end),
			}))
		end
		if #cuerpo == 0 then
			table.insert(cuerpo, ui.label({ text = T("panel.no_ports"), fontSize = 12, color = theme.dim() }))
		end
	elseif S.detailTab == "mounts" then
		for _, mount in ipairs(type(info.mounts) == "table" and info.mounts or {}) do
			table.insert(cuerpo, ui.label({ text = tostring(mount.destination or "") .. "  ←  " .. tostring(mount.source or ""), fontSize = 12, color = theme.text() }))
		end
		if #cuerpo == 0 then
			table.insert(cuerpo, ui.label({ text = T("panel.detail.no_mounts"), fontSize = 12, color = theme.dim() }))
		end
	elseif S.detailTab == "env" then
		-- FA-12: los secretos (PASSWORD, TOKEN, API_KEY...) se muestran
		-- enmascarados, como en el panel compacto. La bandera de reveal es
		-- la del estado compartido, así los dos paneles coinciden.
		local revelando = redact.reveal()
		local ocultos = 0
		for _, variable in ipairs(type(info.env) == "table" and info.env or {}) do
			local texto = tostring(variable)
			if not revelando and redact.esSecreto(texto) then
				ocultos += 1
				texto = redact.enmascarar(texto)
			end
			table.insert(cuerpo, ui.label({ text = texto, fontSize = 11, color = theme.text() }))
		end
		if #cuerpo == 0 then
			table.insert(cuerpo, ui.label({ text = T("panel.detail.no_env"), fontSize = 12, color = theme.dim() }))
		elseif ocultos > 0 or revelando then
			table.insert(cuerpo, 1, ui.row({ gap = 8, align = "center" }, {
				ui.button({
					text = if revelando then T("panel.detail.hide") else T("panel.detail.reveal") .. " (" .. tostring(ocultos) .. ")",
					controlSize = "sm",
					variant = if revelando then "destructive" else "outline",
					onClick = function()
						redact.setReveal(not revelando)
						render()
					end,
				}),
				ui.label({ text = T("panel.detail.masked_hint"), fontSize = 11, color = theme.dim() }),
			}))
		end
	elseif S.detailTab == "top" then
		-- Los procesos que corren dentro del contenedor (docker top).
		-- `TOP_KEY` no trae el id: el panel recuerda para qué contenedor
		-- pidió la lista, así el dato de A no aparece en el detalle de B.
		local top = if S.topId == id then state.table(TOP_KEY) else {}
		local filas = type(top.rows) == "table" and top.rows or {}
		if #filas == 0 then
			table.insert(cuerpo, emptyState(T("desktop.detail.no_top")))
		else
			for _, fila in ipairs(filas) do
				local texto = tostring(fila)
				table.insert(cuerpo, ui.label({ text = layout.ellipsis(texto, 90), fontSize = 11, color = theme.muted() }))
			end
		end
	elseif S.detailTab == "diff" then
		-- Los cambios del sistema de archivos del contenedor (docker diff).
		-- Igual que `top`: la lista es del contenedor que la pidió.
		local diff = if S.diffId == id then state.table(DIFF_KEY) else {}
		local filas = type(diff.rows) == "table" and diff.rows or {}
		if #filas == 0 then
			table.insert(cuerpo, emptyState(T("desktop.detail.no_diff")))
		else
			for _, fila in ipairs(filas) do
				local texto = tostring(fila)
				local color = if texto:sub(1, 2) == "A " then theme.ok()
					elseif texto:sub(1, 2) == "D " then theme.danger()
					else theme.warn()
				table.insert(cuerpo, ui.label({ text = layout.ellipsis(texto, 90), fontSize = 11, color = color }))
			end
		end
	else
		-- Logs. Dos fuentes: el snapshot (`--tail 80`, una pasada) y el
		-- seguimiento en vivo. Noctalia no tiene timers, así que el "en vivo"
		-- lo mantiene un proceso externo (`b3l0w-docker logs-stream`) que
		-- escribe a un archivo; acá se lee con `readFile` al refrescar.
		local stream = state.table(LOGSTREAM_KEY)
		local activo = tostring(stream.id or "") == id and stream.active == true
		local vivo = ""
		if activo and tostring(stream.path or "") ~= "" then
			local ok, datos = pcall(noctalia.readFile, tostring(stream.path))
			if ok and type(datos) == "string" then
				vivo = datos
			end
		end
		local logs = state.table(LOGS_KEY)
		local texto = if #vivo > 0 then vivo
			elseif tostring(logs.id or "") == id then tostring(logs.text or "")
			else T("panel.logs_loading")
		-- Sólo las últimas 200 líneas: el archivo del seguimiento crece sin
		-- tope y publicarlo entero quemaría el render.
		-- El contenedor emite logs con colores ANSI: sin limpiarlos se lee
		-- `[0m[90mTRC[0m` en vez del nivel. Se quitan los escapes CSI.
		texto = texto:gsub("\27%[[%d;]*m", "")
		texto = texto:gsub("\27%[[%d;]*[A-Za-z]", "")
		local lineas: { string } = {}
		for linea in string.gmatch(texto, "[^\n]+") do
			table.insert(lineas, linea)
		end
		local desde = math.max(1, #lineas - 199)
		local visibles: { any } = {}
		for indice = desde, #lineas do
			table.insert(visibles, ui.label({
				text = layout.ellipsis(tostring(lineas[indice]), 120),
				fontSize = 10,
				color = theme.muted(),
				fontFamily = "mono",
			}))
		end
		if #visibles == 0 then
			table.insert(visibles, emptyState(T("desktop.detail.no_logs")))
		end
		table.insert(cuerpo, ui.row({ gap = 6, align = "center" }, {
			ui.button({
				text = if activo then T("desktop.logs_stop") else T("desktop.logs_follow"),
				glyph = if activo then "player-stop" else "player-play",
				controlSize = "sm",
				variant = if activo then "destructive" else "outline",
				onClick = function()
					if activo then
						send({ action = "logs_stop", id = id })
					else
						send({ action = "logs_stream", id = id })
					end
				end,
			}),
			ui.button({
				text = T("desktop.logs_refresh"),
				glyph = "refresh",
				controlSize = "sm",
				variant = "ghost",
				onClick = function() render() end,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.label({
				text = if activo then T("desktop.logs_live_on") else T("desktop.logs_live_off"),
				fontSize = 10,
				color = if activo then theme.ok() else theme.dim(),
			}),
			ui.label({ text = tostring(#lineas) .. " " .. T("desktop.logs_lines"), fontSize = 10, color = theme.dim() }),
		}))
		table.insert(cuerpo, ui.scroll({ key = "logs-scroll", align = "stretch", gap = 1, flexGrow = 1 }, visibles))
	end

	-- `height = G.CONTENT_H`: el scroll del cuerpo recibe su viewport numérico
	-- y el header/tabs quedan fijos arriba.
	return ui.column({ height = G.CONTENT_H, gap = 10, padding = 12, align = "stretch" }, {
		ui.row({ height = 40, gap = 8, align = "center" }, {
			ui.button({
				glyph = "arrow-left",
				controlSize = "sm",
				variant = "ghost",
				tooltip = T("desktop.detail.back"),
				onClick = function()
					S.target = nil
					S.section = "containers"
					render()
				end,
			}),
			ui.label({ text = nombre, fontSize = 16, fontWeight = "semibold" }),
			-- FV-13: el color usaba un fallback distinto al del texto: un
			-- contenedor "running" se veía con color de parado.
			chip(tostring(info.state or (container and container.state) or ""), stateColor(tostring(info.state or (container and container.state) or ""))),
			kit.engineChip(tostring((container and container.engine) or ""), enginesList()),
			ui.spacer({ flexGrow = 1 }),
			celda(string.sub(id, 1, 12), 110, { fontSize = 10, color = theme.dim() }),
		}),
		-- `height` + `align = "center"`: con `stretch` el botón seleccionado
		-- se estiraba al alto del row y la pestaña "Summary" salía como un
		-- bloque enorme.
		ui.row({ gap = 6, align = "center", height = 34 }, tabs),
		ui.scroll(layout.merge({ key = "detail-scroll", align = "stretch", gap = 4 }, layout.scrollExtra(viewport(82), false)), cuerpo),
	})
end

	return {
		detailView = detailView,
	}
end

return M
