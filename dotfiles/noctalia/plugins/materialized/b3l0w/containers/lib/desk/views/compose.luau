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
	local selectTarget = C.selectTarget

-- Las filas reales de un proyecto: los contenedores que lo componen
-- (más la cabecera de tabla si hay alguno). El alto de la pagina se
-- estima con esto y no con la cantidad de servicios: un proyecto con
-- mas contenedores que servicios se pasaba del viewport.
local function filasProyecto(nombre: string): number
	local total = 0
	for _, container in ipairs(list("containers")) do
		if tostring(container.project or "") == nombre then
			total += 1
		end
	end
	return total
end

local function projectRow(project: any, indice: number): any
	local nombre = tostring(project.name or "")
	local estado = tostring(project.state or "stopped")
	local color = if estado == "running" then theme.ok() elseif estado == "partial" then theme.warn() else theme.dim()
	local servicios: { string } = {}
	for _, servicio in ipairs(type(project.services) == "table" and project.services or {}) do
		table.insert(servicios, tostring(servicio))
	end
	local corriendo = tonumber(project.running) or 0
	local total = tonumber(project.containers) or 0
	local alpha = if S.anim.t < 1 then anim.stagger(indice, anim.ease_out(S.anim.t), 0.03) else 1
	-- Igual que en contenedores: tres acciones visibles y el resto al menú.
	local menu = {
		{ kind = "header", label = nombre },
		{ id = "restart", label = T("desktop.action.restart") },
		{ id = "pull", label = T("desktop.action.pull") },
		{ id = "yaml", label = T("desktop.action.yaml") },
	}
	local hijos: { any } = {
		ui.row({ gap = 10, align = "center" }, {
			ui.label(layout.text(nombre, { fontSize = 13, fontWeight = "semibold" })),
			chip(estado, color),
			ui.label(layout.text(tostring(corriendo) .. "/" .. tostring(total) .. " " .. T("panel.detail.running"), { fontSize = 11, color = theme.muted() })),
			ui.label(layout.text(layout.ellipsis(table.concat(servicios, ", "), 52), { fontSize = 11, color = theme.dim(), flexGrow = 1 })),
			iconButton("player-play", T("desktop.action.up"), corriendo < total, function()
				send({ action = "compose", project = nombre, verb = "up" })
			end),
			iconButton("player-stop", T("desktop.action.down"), true, function()
				send({ action = "compose", project = nombre, verb = "down" })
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
							if accion == "yaml" then
								S.composeName = nombre
								S.section = "composefile"
								send({ action = "compose_file", name = nombre })
								render()
							elseif accion == "restart" or accion == "pull" then
								send({ action = "compose", project = nombre, verb = accion })
							end
						end,
					})
				end,
			}),
		}),
	}
	local contenedores: { any } = {}
	for _, container in ipairs(list("containers")) do
		if tostring(container.project or "") == nombre then
			local cid = tostring(container.id or "")
			local cestado = tostring(container.state or "")
			table.insert(contenedores, ui.row({ gap = 8, align = "center" }, {
				ui.box({ width = 3, height = 18, radius = 2, fill = stateColor(cestado) }),
				celda(tostring(container.name or ""), 190, { fontSize = 12 }),
				celda(tostring(container.service or ""), 120, { fontSize = 11, color = theme.muted() }),
				ui.label(layout.text(layout.ellipsis(tostring(container.image or ""), 44), { fontSize = 11, color = theme.muted(), flexGrow = 1 })),
				chip(cestado, stateColor(cestado)),
				iconButton(
					if cestado == "running" then "player-stop" else "player-play",
					if cestado == "running" then T("desktop.action.stop") else T("desktop.action.start"),
					true,
					function()
						send({ action = if cestado == "running" then "stop" else "start", id = cid })
					end
				),
				iconButton("file-text", T("desktop.action.logs"), true, function()
					selectTarget(cid)
					S.detailTab = "logs"
					S.section = "detail"
					send({ action = "detail", id = cid })
					send({ action = "logs", id = cid })
					render()
				end),
			}))
		end
	end
	if #contenedores > 0 then
		table.insert(hijos, kit.tableHeader({
			{ text = T("desktop.col.name"), ancho = 190 },
			{ text = T("desktop.col.detail"), ancho = 120 },
			{ text = T("desktop.col.image") },
			{ text = T("desktop.col.state"), ancho = 96 },
		}))
		for _, fila in ipairs(contenedores) do
			table.insert(hijos, fila)
		end
	end
	return ui.column({
		key = "stack-" .. nombre,
		gap = 4,
		padding = 10,
		radius = 10,
		fill = theme.raised(),
		opacity = alpha,
		align = "stretch",
	}, hijos)
end

local function composeView(): any
	local proyectos = list("projects")
	-- El host no recorta un `ui.scroll`: si las tarjetas suman más que el alto
	-- disponible se dibujan encima del borde del panel. Por eso se pagina por
	-- alto medido de cada proyecto (cabecera + una fila por servicio).
	local ALTO_CAB, ALTO_SERVICIO = 56, 30
	local function altoProyecto(project: any): number
		local nombre = tostring(project.name or "")
		local cantidad = filasProyecto(nombre)
		-- La cabecera de tabla se dibuja solo si hay contenedores.
		local cabecera = if cantidad > 0 then 1 else 0
		return 24 + ALTO_CAB + (cantidad + cabecera) * ALTO_SERVICIO + 8
	end
	local altoScroll = G.CONTENT_H - CONTENT_PAD * 2 - TOOLBAR_H - FOOTER_H - 24
	local paginas: { { any } } = {}
	local paginaActual, altoActual = {}, 0
	for _, project in ipairs(proyectos) do
		local alto = altoProyecto(project) + 8
		if #paginaActual > 0 and altoActual + alto > altoScroll then
			table.insert(paginas, paginaActual)
			paginaActual, altoActual = {}, 0
		end
		table.insert(paginaActual, project)
		altoActual = altoActual + alto
	end
	if #paginaActual > 0 then
		table.insert(paginas, paginaActual)
	end
	local totalPaginas = math.max(1, #paginas)
	local pagina = math.max(1, math.min(S.page, totalPaginas))
	local filas: { any } = {}
	for indice, project in ipairs(paginas[pagina] or {}) do
		table.insert(filas, projectRow(project, indice))
	end
	if #proyectos == 0 then
		table.insert(filas, emptyState(T("desktop.no_stacks")))
	end
	return ui.column({ height = G.CONTENT_H, gap = 8, padding = CONTENT_PAD, align = "stretch" }, {
		ui.row({ height = TOOLBAR_H, gap = 8, align = "center" }, {
			kit.chip(tostring(#proyectos), theme.muted()),
			ui.spacer({ flexGrow = 1 }),
		}),
		ui.column({ height = altoScroll, align = "stretch" }, {
			ui.scroll(layout.merge({ key = "compose-scroll", align = "stretch", gap = 8 }, layout.scrollExtra(altoScroll, false)), filas),
		}),
		pageFooter(#proyectos, totalPaginas),
	})
end

	return {
		projectRow = projectRow,
		composeView = composeView,
	}
end

return M
