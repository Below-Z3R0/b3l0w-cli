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
	local noc = noctalia
	local selectTarget = C.selectTarget
	local rowHeight = C.rowHeight

-- Anchos de las columnas: cabecera y fila leen de acá, así no se desalinean.
local COL_PORTS, COL_CPU, COL_MEM, COL_ACTIONS = 190, 150, 180, 156

local function containerRow(container: any, indice: number, stats: { [string]: any }): any
	local estado = tostring(container.state or "")
	local corriendo = estado == "running"
	local pausado = estado == "paused"
	local fila = stats[tostring(container.name or "")]
	local cpu = tonumber(fila and fila.cpuPct or 0) or 0
	local mem = tonumber(fila and fila.memPct or 0) or 0
	local alpha = if S.anim.t < 1 then anim.stagger(indice, anim.ease_out(S.anim.t), 0.03) else 1
	local id = tostring(container.id or "")
	local nombre = tostring(container.name or "")
	local confirming = S.confirm == "remove:" .. id

	local puertos: { any } = {}
	for _, puerto in ipairs(type(container.ports) == "table" and container.ports or {}) do
		table.insert(puertos, chip(tostring(puerto.hostPort or 0) .. "→" .. tostring(puerto.containerPort or 0), theme.dim()))
		if #puertos >= 2 then
			break
		end
	end
	if #puertos == 0 then
		table.insert(puertos, ui.label(layout.text("-", { fontSize = 11, color = theme.dim() })))
	end

	-- El menú guarda las acciones secundarias: diez íconos en la fila no
	-- entran y se comen la columna del nombre. El host pone el menú nativo.
	local menu = {
		{ kind = "header", label = nombre },
		{ id = "restart", label = T("desktop.action.restart") },
		{ id = if pausado then "unpause" else "pause", label = if pausado then T("desktop.action.unpause") else T("desktop.action.pause") },
		{ id = "top", label = T("desktop.action.top") },
		{ id = "diff", label = T("desktop.action.diff") },
		{ id = "exec", label = T("desktop.action.exec") },
		{ id = "commit", label = T("desktop.action.commit") },
		{ id = "rename", label = T("desktop.action.rename") },
		{ id = "copy", label = T("desktop.action.copy") },
		{ id = "remove", label = if confirming then T("desktop.action.confirm") else T("desktop.action.remove") },
	}

	-- TF-02: la key incluia solo el id: con ids repetidos o ausentes
	-- quedaban varias filas con la misma key y el reconciler del host
	-- las fusionaba. El indice de la pagina las distingue.
	return ui.row({
		key = "cont-" .. (id ~= "" and id or nombre) .. "-" .. tostring(indice),
		height = rowHeight(),
		width = G.contentWidth(),
		gap = 10,
		padding = 4,
		align = "center",
		radius = 8,
		fill = theme.raised(),
		opacity = alpha,
	}, {
		ui.column({ gap = 1, flexGrow = 1, align = "start" }, {
			ui.row({ gap = 6, align = "center" }, {
				ui.label(layout.text(nombre, { fontSize = 13, fontWeight = "semibold" })),
				chip(estado, stateColor(estado)),
				kit.engineChip(tostring(container.engine or ""), enginesList()),
			}),
			ui.label(layout.text(layout.ellipsis(tostring(container.image or ""), 48), { fontSize = 11, color = theme.muted() })),
		}),
		ui.row({ width = COL_PORTS, gap = 4, align = "center" }, puertos),
		ui.column({ width = COL_CPU, align = "stretch" }, {
			kit.usageBar("", cpu / 100, string.format("%.1f%%", cpu), theme.info()),
		}),
		-- El tooltip de memoria sale de las stats de la fila: el snapshot no trae
		-- `memCache` ni `memUsage`, y sin stats no hay dato que mostrar.
		ui.column({ width = COL_MEM, align = "stretch", tooltip = if fila and fila.memCache then tostring(fila.memUsage) .. " (" .. tostring(fila.memCache) .. " cache)" else nil }, {
			kit.usageBar("", mem / 100, string.format("%.0f%%", mem), theme.warn()),
		}),
		ui.row({ width = COL_ACTIONS, gap = 2, align = "center" }, {
			iconButton(
				if corriendo then "player-stop" else "player-play",
				if corriendo then T("desktop.action.stop") else T("desktop.action.start"),
				true,
				function()
					send({ action = if corriendo then "stop" else "start", id = id })
				end
			),
			iconButton("file-text", T("desktop.action.logs"), true, function()
				selectTarget(id)
				S.detailTab = "logs"
				S.section = "detail"
				send({ action = "detail", id = id })
				send({ action = "logs", id = id })
				render()
			end),
			iconButton("eye", T("desktop.action.inspect"), true, function()
				selectTarget(id)
				S.detailTab = "summary"
				S.section = "detail"
				send({ action = "detail", id = id })
				render()
			end),
			ui.button({
				glyph = "dots",
				controlSize = "sm",
				variant = "ghost",
				tooltip = T("desktop.action.more"),
				onClick = function()
					if panel.openContextMenu == nil then
						return
					end
					panel.openContextMenu({
						items = menu,
						onActivate = function(accion: string)
							if accion == "remove" then
								if not confirming then
									S.confirm = "remove:" .. id
									render()
									return
								end
								S.confirm = nil
								send({ action = "remove", id = id })
								render()
							elseif accion == "restart" or accion == "pause" or accion == "unpause" then
								send({ action = accion, id = id })
							elseif accion == "top" or accion == "diff" then
								selectTarget(id)
								S.detailTab = accion
								S.section = "detail"
								-- La lista de `top`/`diff` no trae el id: se
								-- recuerda para qué contenedor se pidió, así
								-- el dato de A no aparece en el detalle de B.
								if accion == "top" then
									S.topId = id
								else
									S.diffId = id
								end
								send({ action = accion, id = id })
								render()
							elseif accion == "exec" then
								selectTarget(id)
								S.execId = id
								S.section = "terminal"
								S.page = 1
								send({ action = "detail", id = id })
								render()
							elseif accion == "commit" then
								selectTarget(id)
								S.form.commitRepo = ""
								S.form.commitTag = "latest"
								S.form.commitMessage = ""
								S.section = "commit"
								render()
							elseif accion == "rename" then
								selectTarget(id)
								S.form.rename = nombre
								S.section = "rename"
								render()
							elseif accion == "copy" then
								selectTarget(id)
								S.form.copySource = ""
								S.form.copyTarget = ""
								S.section = "copy"
								render()
							end
						end,
					})
				end,
			}),
		}),
	})
end

local function containersToolbar(): any
	local botones: { any } = {
		ui.input({
			key = "desk-search",
			value = S.query,
			placeholder = T("desktop.search"),
			controlSize = "sm",
			width = 240,
			onChange = function(texto: any)
				S.query = tostring(texto or "")
				S.page = 1
				render()
			end,
		}),
	}
	local filtros = {
		{ value = "all", key = "desktop.filter.all" },
		{ value = "running", key = "desktop.filter.running" },
		{ value = "stopped", key = "desktop.filter.stopped" },
	}
	for _, filtro in ipairs(filtros) do
		local activo = S.filter == filtro.value
		table.insert(botones, ui.button({
			text = T(filtro.key),
			controlSize = "sm",
			variant = if activo then "secondary" else "ghost",
			selected = activo,
			onClick = function()
				if S.filter == filtro.value then
					return
				end
				S.filter = filtro.value
				S.page = 1
				render()
			end,
		}))
	end
	-- Filtro por motor: sólo cuando docker y podman conviven.
	if enginesDisponibles() > 1 then
		for _, motor in ipairs({ "all", "docker", "podman" }) do
			local activo = S.engineFilter == motor
			table.insert(botones, ui.button({
				text = if motor == "all" then T("desktop.filter.all") else motor,
				controlSize = "sm",
				variant = if activo then "secondary" else "ghost",
				selected = activo,
				onClick = function()
					if S.engineFilter == motor then
						return
					end
					S.engineFilter = motor
					S.page = 1
					render()
				end,
			}))
		end
	end
	table.insert(botones, ui.spacer({ flexGrow = 1 }))
	table.insert(botones, ui.button({
		glyph = "plus",
		controlSize = "sm",
		variant = "outline",
		tooltip = T("panel.run"),
		onClick = function()
			S.form.runImage = ""
			S.form.runName = ""
			S.form.runPorts = ""
			S.form.runEnv = ""
			S.section = "run"
			render()
		end,
	}))
	return ui.row({ height = TOOLBAR_H, gap = 8, align = "center" }, botones)
end

local function containersView(): any
	-- El alto del scroll es el presupuesto real de la página: así entran
	-- las filas justas y el pie no queda fuera del panel.
	local altoScroll = G.CONTENT_H - CONTENT_PAD * 2 - TOOLBAR_H - 22 - FOOTER_H - 24
	local perPage = math.max(1, math.floor(altoScroll / (rowHeight() + 4)))
	local items = filtered("containers")
	local stats = statsByName()
	local pages = math.max(1, math.ceil(#items / perPage))
	local page = math.max(1, math.min(S.page, pages))
	local first = (page - 1) * perPage + 1
	local last = math.min(#items, first + perPage - 1)
	local filas: { any } = {}
	for indice = first, last do
		table.insert(filas, containerRow(items[indice], indice - first + 1, stats))
	end
	if #items == 0 then
		table.insert(filas, emptyState(T("desktop.empty")))
	end
	-- Alto por partes: toolbar + cabecera de tabla + scroll + pie.
	return ui.column({ height = G.CONTENT_H, gap = 8, padding = CONTENT_PAD, align = "stretch" }, {
		containersToolbar(),
		kit.tableHeader({
			{ text = T("desktop.col.name") },
			{ text = T("desktop.col.ports"), ancho = COL_PORTS },
			{ text = T("panel.detail.cpu"), ancho = COL_CPU },
			{ text = T("panel.detail.memory"), ancho = COL_MEM },
			{ text = "", ancho = COL_ACTIONS },
		}, G.contentWidth()),
		ui.column({ height = altoScroll, align = "stretch" }, {
			ui.scroll(layout.merge({ key = "cont-scroll", align = "stretch", gap = 4 }, layout.scrollExtra(altoScroll, false)), filas),
		}),
		pageFooter(#items, pages),
	})
end

	return {
		containerRow = containerRow,
		containersToolbar = containersToolbar,
		containersView = containersView,
	}
end

return M
