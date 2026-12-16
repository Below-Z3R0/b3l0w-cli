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
	local rowHeight = C.rowHeight
	local selectTarget = C.selectTarget
	local noc = noctalia

local function imageRow(imagen: any, indice: number): any
	local titulo = tostring(imagen.repository or "") .. ":" .. tostring(imagen.tag or "")
	if imagen.dangling == true then
		titulo = T("panel.dangling")
	end
	local id = tostring(imagen.id or "")
	local alpha = if S.anim.t < 1 then anim.stagger(indice, anim.ease_out(S.anim.t), 0.03) else 1
	local confirming = S.confirm == "rmi:" .. id
	-- Mismo criterio que en contenedores: dos acciones visibles y el resto
	-- en el menú nativo del host.
	local menu = {
		{ kind = "header", label = titulo },
		{ id = "tag", label = T("desktop.action.tag") },
		{ id = "pull", label = T("desktop.action.pull") },
		{ id = "push", label = T("desktop.action.push") },
		{ id = "remove", label = if confirming then T("desktop.action.confirm") else T("desktop.action.remove") },
	}
	return ui.row({
		key = "img-" .. id,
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
			ui.label(layout.text(layout.ellipsis(titulo, 56), { fontSize = 13, fontWeight = "semibold" })),
			ui.label(layout.text(string.sub(id, 1, 12) .. " · " .. tostring(imagen.size or ""), { fontSize = 11, color = theme.muted() })),
		}),
		kit.celda(tostring(imagen.createdAt or ""), 170, { fontSize = 11, color = theme.muted() }),
		ui.row({ gap = 2, align = "center" }, {
			iconButton("player-play", T("desktop.action.run"), true, function()
				S.form.runImage = titulo
				S.form.runName = ""
				S.form.runPorts = ""
				S.form.runEnv = ""
				S.section = "run"
				render()
			end),
			iconButton("history", T("desktop.action.history"), true, function()
				selectTarget(id)
				send({ action = "history", id = id })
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
							if accion == "tag" then
								selectTarget(id)
								S.form.tagRepo = tostring(imagen.repository or "")
								S.form.tagTag = "latest"
								S.section = "tag"
								render()
							elseif accion == "pull" then
								send({ action = "registry", verb = "pull", image = titulo })
							elseif accion == "push" then
								send({ action = "registry", verb = "push", image = titulo })
							elseif accion == "remove" then
								if not confirming then
									S.confirm = "rmi:" .. id
									render()
									return
								end
								S.confirm = nil
								send({ action = "rmi", id = id })
								render()
							end
						end,
					})
				end,
			}),
		}),
	})
end

local function imagesView(): any
	-- El alto del scroll es el presupuesto real de la página: así entran
	-- las filas justas y el pie no queda fuera del panel.
	local altoScroll = G.CONTENT_H - CONTENT_PAD * 2 - TOOLBAR_H - 22 - FOOTER_H - 24
	local perPage = math.max(1, math.floor(altoScroll / (rowHeight() + 4)))
	local items = filtered("images")
	local pages = math.max(1, math.ceil(#items / perPage))
	local page = math.max(1, math.min(S.page, pages))
	local first = (page - 1) * perPage + 1
	local last = math.min(#items, first + perPage - 1)
	local filas: { any } = {}
	for indice = first, last do
		table.insert(filas, imageRow(items[indice], indice - first + 1))
	end
	if #items == 0 then
		table.insert(filas, emptyState(T("desktop.empty")))
	end
	return ui.column({ height = G.CONTENT_H, gap = 8, padding = CONTENT_PAD, align = "stretch" }, {
		ui.row({ height = TOOLBAR_H, gap = 8, align = "center" }, {
			ui.input({
				key = "desk-search-img",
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
			ui.spacer({ flexGrow = 1 }),
			ui.button({
				glyph = "cloud-search",
				controlSize = "sm",
				variant = "outline",
				tooltip = T("desktop.hub_title"),
				onClick = function()
					S.section = "hub"
					render()
				end,
			}),
			ui.button({
				glyph = "hammer",
				controlSize = "sm",
				variant = "outline",
				tooltip = T("desktop.action.build"),
				onClick = function()
					S.section = "build"
					render()
				end,
			}),
		}),
		kit.tableHeader({
			{ text = T("desktop.col.name") },
			{ text = T("desktop.col.created"), ancho = 170 },
			{ text = "", ancho = 96 },
		}, G.contentWidth()),
		ui.column({ height = altoScroll, align = "stretch" }, {
			ui.scroll(layout.merge({ key = "img-scroll", align = "stretch", gap = 4 }, layout.scrollExtra(altoScroll, false)), filas),
		}),
		pageFooter(#items, pages),
	})
end

	return {
		imageRow = imageRow,
		imagesView = imagesView,
	}
end

return M
