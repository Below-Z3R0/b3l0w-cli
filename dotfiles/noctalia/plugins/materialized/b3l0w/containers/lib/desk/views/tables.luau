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

local function diskView(): any
	local filas: { any } = {}
	local totalReclaim = 0
	for _, fila in ipairs(diskRows()) do
		local recuperable = tostring(fila.reclaimable or "0B")
		totalReclaim = totalReclaim + layout.parseBytes(recuperable)
		table.insert(filas, ui.row({ gap = 10, align = "center", width = G.contentWidth(), padding = 4, height = 44, radius = 8, fill = theme.raised() }, {
			celda(tostring(fila.type or ""), 150, { fontSize = 13, fontWeight = "semibold" }),
			celda(tostring(fila.total or 0) .. " (" .. tostring(fila.active or 0) .. ")", 120, { fontSize = 11, color = theme.muted() }),
			ui.label(layout.text(tostring(fila.size or ""), { fontSize = 12, color = theme.text(), flexGrow = 1 })),
			celda(recuperable, 150, { fontSize = 11, color = theme.warn() }),
		}))
	end
	if #filas == 0 then
		table.insert(filas, emptyState(T("desktop.empty")))
	end

	local targets: { any } = {}
	local destinos = { "containers", "images", "volumes", "builder", "system" }
	for _, destino in ipairs(destinos) do
		local confirmando = S.confirm == "prune:" .. destino
		table.insert(targets, ui.button({
			text = if confirmando then T("panel.confirm") else T("desktop.prune_" .. destino),
			controlSize = "sm",
			variant = if confirmando then "destructive" else "outline",
			onClick = function()
				if not confirmando then
					S.confirm = "prune:" .. destino
					render()
					return
				end
				S.confirm = nil
				send({ action = "prune", what = destino })
				render()
			end,
		}))
	end

	-- Alto por partes: título + header + scroll + fila de prune.
	local altoScroll = G.CONTENT_H - CONTENT_PAD * 2 - 22 - 22 - 24 - 44 - 24
	return ui.column({ height = G.CONTENT_H, gap = 8, padding = CONTENT_PAD, align = "stretch" }, {
		sectionTitle(T("desktop.disk_title")),
		kit.tableHeader({
			{ text = T("desktop.disk_type"), ancho = 150 },
			{ text = T("desktop.disk_active"), ancho = 120 },
			{ text = T("desktop.col.size") },
			{ text = T("desktop.disk_reclaimable"), ancho = 150 },
		}, G.contentWidth()),
		ui.column({ height = altoScroll, align = "stretch" }, {
			ui.scroll(layout.merge({ key = "disk-scroll", align = "stretch", gap = 4 }, layout.scrollExtra(altoScroll, false)), filas),
		}),
		ui.row({ gap = 8, align = "center" }, {
			ui.label(layout.text(
				T("desktop.disk_reclaimable") .. ": " .. layout.humanBytes(totalReclaim),
				{ fontSize = 11, color = theme.muted(), flexGrow = 1 }
			)),
			ui.row({ gap = 6, align = "center" }, targets),
		}),
	})
end

local function eventsView(): any
	-- El alto del scroll es el presupuesto real de la página: así entran
	-- las filas justas y el pie no queda fuera del panel.
	local altoScroll = G.CONTENT_H - CONTENT_PAD * 2 - 22 - FOOTER_H - 24
	-- Medido a 1280: la fila ocupa 26 px (22 + gap) y el alto declarado del
	-- scroll no es el que el host termina dando, así que el divisor va por
	-- encima del pitch real para no tocar el pie.
	local perPage = math.max(1, math.floor(altoScroll / 26))
	local eventos = eventRows()
	-- Una fila de evento mide ~24 px; con el alto de contenedor sólo
	-- entraban 10 y quedaba media pantalla sin usar.
	local pages = math.max(1, math.ceil(#eventos / perPage))
	local page = math.max(1, math.min(S.page, pages))
	local first = (page - 1) * perPage + 1
	local last = math.min(#eventos, first + perPage - 1)
	local filas: { any } = {}
	for indice = first, last do
		table.insert(filas, eventRow(eventos[indice]))
	end
	if #filas == 0 then
		table.insert(filas, emptyState(T("desktop.no_events")))
	end
	return ui.column({ height = G.CONTENT_H, gap = 8, padding = CONTENT_PAD, align = "stretch" }, {
		kit.tableHeader({
			{ text = T("desktop.col.time"), ancho = 70 },
			{ text = T("desktop.col.action"), ancho = 90 },
			{ text = T("desktop.col.container") },
		}, G.contentWidth()),
		ui.column({ height = altoScroll, align = "stretch" }, {
			ui.scroll(layout.merge({ key = "events-scroll", align = "stretch", gap = 2 }, layout.scrollExtra(altoScroll, false)), filas),
		}),
		pageFooter(#eventos, pages),
	})
end

	return {
		diskView = diskView,
		eventsView = eventsView,
	}
end

return M
