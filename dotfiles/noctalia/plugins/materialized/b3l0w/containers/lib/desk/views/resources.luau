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

local function resourceRow(tab: string, titulo: string, detalle: string, id: string, indice: number): any
	local alpha = if S.anim.t < 1 then anim.stagger(indice, anim.ease_out(S.anim.t), 0.03) else 1
	local accion = if tab == "volumes" then "volume-rm" else "network-rm"
	local confirming = S.confirm == accion .. ":" .. id

	-- Los hijos se arman en una tabla y se agregan con `table.insert`: un
	-- `if ... else nil end` adentro de un literal de tabla no es válido en
	-- Luau (rompe el conteo de posicionales).
	-- Dos líneas: nombre y detalle debajo. Con una sola línea el detalle del
	-- volumen (64 hex + mountpoint) empujaba las acciones fuera de la fila.
	local hijos: { any } = {
		ui.column({ gap = 1, flexGrow = 1, align = "start" }, {
			ui.label(layout.text(layout.ellipsis(titulo, 62), { fontSize = 13, fontWeight = "semibold" })),
			ui.label(layout.text(layout.ellipsis(detalle, 120), { fontSize = 11, color = theme.muted(), tooltip = detalle })),
		}),
	}
	-- Detalle: `docker volume inspect` / `network inspect`. El resultado se
	-- publica en su propia clave y se muestra en una vista aparte.
	table.insert(hijos, iconButton("eye", T("desktop.action.inspect"), true, function()
		S.inspectKind = tab
		S.inspectName = id
		S.section = "inspect"
		send({ action = if tab == "volumes" then "volume_inspect" else "network_inspect", name = id })
		render()
	end))
	-- Respaldo: sólo los volúmenes tienen datos que valga la pena guardar.
	if tab == "volumes" then
		table.insert(hijos, iconButton("download", T("desktop.action.backup"), true, function()
			S.section = "volbackup"
			S.form.volBackupName = id
			S.form.volBackupPath = "~/Documents/backups/" .. id .. ".tar.gz"
			render()
		end))
	end
	table.insert(hijos, ui.button({
		text = if confirming then T("panel.confirm") else "",
		glyph = if confirming then nil else "trash",
		controlSize = "sm",
		variant = if confirming then "destructive" else "ghost",
		onClick = function()
			if not confirming then
				S.confirm = accion .. ":" .. id
				render()
				return
			end
			S.confirm = nil
			send({ action = accion, id = id })
			render()
		end,
	}))
	return ui.row({
		key = tab .. "-" .. id,
		height = rowHeight(),
		width = G.contentWidth(),
		gap = 10,
		padding = 4,
		align = "center",
		radius = 8,
		fill = theme.raised(),
		opacity = alpha,
	}, hijos)
end

local function resourcesView(tab: string): any
	-- El alto del scroll es el presupuesto real de la página: así entran
	-- las filas justas y el pie no queda fuera del panel.
	local altoScroll = G.CONTENT_H - CONTENT_PAD * 2 - TOOLBAR_H - 22 - 24
	local perPage = math.max(1, math.floor(altoScroll / (rowHeight() + 4)))
	local items = filtered(tab)
	local filas: { any } = {}
	for indice, item in ipairs(items) do
		if tab == "volumes" then
			table.insert(filas, resourceRow(tab, tostring(item.name or ""), tostring(item.driver or "") .. " · " .. tostring(item.mountpoint or ""), tostring(item.name or ""), indice))
		else
			table.insert(filas, resourceRow(tab, tostring(item.name or ""), tostring(item.driver or "") .. " · " .. tostring(item.scope or ""), tostring(item.name or ""), indice))
		end
	end
	if #items == 0 then
		table.insert(filas, emptyState(T("desktop.empty")))
	end
	return ui.column({ height = G.CONTENT_H, gap = 8, padding = CONTENT_PAD, align = "stretch" }, {
		ui.row({ height = TOOLBAR_H, gap = 8, align = "center" }, {
			kit.chip(tostring(#items), theme.muted()),
			-- FV-03: la lista se filtra por `S.query` pero no había caja:
			-- el filtro quedaba invisible y sin forma de limpiarlo.
			ui.input({
				key = "desk-search-resources",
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
				glyph = "plus",
				controlSize = "sm",
				variant = "outline",
				tooltip = T("desktop.create.title"),
				onClick = function()
					S.form.createKind = if tab == "volumes" then "volume" else "network"
					S.form.createName = ""
					S.section = "create"
					render()
				end,
			}),
		}),
		-- El detalle va como segunda línea de la fila: la cabecera sólo lleva
		-- nombre y el hueco de las acciones.
		kit.tableHeader({
			{ text = T("desktop.col.name") },
			{ text = "", ancho = 96 },
		}, G.contentWidth()),
		ui.column({ height = altoScroll, align = "stretch" }, {
			ui.scroll(layout.merge({ key = tab .. "-scroll", align = "stretch", gap = 4 }, layout.scrollExtra(altoScroll, false)), filas),
		}),
	})
end

	return {
		resourceRow = resourceRow,
		resourcesView = resourcesView,
	}
end

return M
