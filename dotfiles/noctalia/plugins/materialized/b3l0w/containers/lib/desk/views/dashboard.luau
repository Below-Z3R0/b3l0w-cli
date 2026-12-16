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

local function dashboardView(): any
	local st = status()
	-- El estado directo: la caché del módulo puede tener el valor viejo.
	local disco = noctalia.state.get(DISK_KEY)
	if type(disco) ~= "table" or type(disco.rows) ~= "table" or #disco.rows == 0 then
		disco = state.table(DISK_KEY)
	end
	local stats = statsRows()
	local eventos = eventRows()

	-- El `total` del df es la salida de texto multilínea: en una tarjeta se ve
	-- vacío. Va el reclaimable (una línea) y el desglose debajo.
	-- Una línea por tipo: antes iban concatenadas con " · " y la tarjeta
	-- mostraba "Images 1.017MB · Co…" cortado.
	local detalle: { string } = {}
	local totalReclaim = 0
	for _, fila in ipairs(disco.rows or {}) do
		local valor = tostring(fila.reclaimable or "0B")
		totalReclaim = totalReclaim + layout.parseBytes(valor)
		table.insert(detalle, tostring(fila.type or "?") .. ": " .. valor)
	end
	local altoTarjetas = kit.cardHeight(if #detalle > 0 then #detalle else 1)

	local tarjetas: { any } = {}
	table.insert(tarjetas, metricCard(
		T("desktop.metric.containers"),
		tostring(tonumber(st.running) or 0) .. "/" .. tostring(tonumber(st.containers) or 0),
		T("desktop.metric.running"),
		theme.ok(),
		G.CARD_W,
		altoTarjetas
	))
	table.insert(tarjetas, metricCard(
		T("desktop.metric.images"),
		tostring(#list("images")),
		T("desktop.metric.stored"),
		theme.info(),
		G.CARD_W,
		altoTarjetas
	))
	table.insert(tarjetas, metricCard(
		T("desktop.metric.volumes"),
		tostring(#list("volumes")),
		T("desktop.metric.stored"),
		theme.info(),
		G.CARD_W,
		altoTarjetas
	))
	table.insert(tarjetas, metricCard(
		T("desktop.metric.networks"),
		tostring(#list("networks")),
		T("desktop.metric.stored"),
		theme.info(),
		G.CARD_W,
		altoTarjetas
	))
	table.insert(tarjetas, metricCard(
		T("desktop.metric.disk"),
		if totalReclaim > 0 then layout.humanBytes(totalReclaim) else "-",
		(if #detalle > 0 then detalle else T("desktop.metric.used")),
		theme.warn(),
		G.CARD_W,
		altoTarjetas
	))

	-- El dashboard reparte alto y ancho con números: el host no reparte el
	-- alto con `flexGrow` y las cinco tarjetas no entran con ancho elástico.
	local filaH = G.CONTENT_H - CONTENT_PAD * 2 - altoTarjetas - 10
	local filasDaemon = 5 + (if #enginesList() > 0 then 1 else 0)
	local altoDaemon = 20 + filasDaemon * 17 + (filasDaemon - 1) * 6
	local izquierdaH = filaH - 20 - 22 - 16
	-- 4 gaps de 8 (5 hijos): con 24 el scroll se pasaba 8 px y la última fila
	-- de eventos quedaba debajo del borde del panel.
	-- FV-08: con un monitor bajo la resta da negativa y el `ui.scroll`
	-- recibia un alto negativo (o cero). Se acota y, si no queda alto,
	-- se dibuja el estado vacio en vez de un scroll de alto 0.
	local derechaH = math.max(0, filaH - 20 - altoDaemon - 20 - 22 - 32)

	-- La lista no puede pasarse del alto de su columna: el host no recorta un
	-- `ui.scroll`, así que se recortan los elementos a los que entran.
	local filasEventos = math.max(1, math.floor((derechaH - 22) / 26))
	local filasTop = math.max(1, math.floor((izquierdaH - 22) / 52))
	local eventosVisibles = {}
	for i = 1, math.min(#eventos, filasEventos) do
		eventosVisibles[i] = eventos[i]
	end
	local topVisibles = {}
	for i = 1, math.min(#stats, filasTop) do
		topVisibles[i] = stats[i]
	end
	local top: { any } = {}
	for _, fila in ipairs(topVisibles) do
		table.insert(top, topContainerRow(fila))
	end
	if #top == 0 then
		table.insert(top, emptyState(T("desktop.no_stats")))
	end

	local listaEventos: { any } = {}
	for _, evento in ipairs(eventosVisibles) do
		table.insert(listaEventos, eventRow(evento))
	end
	if #listaEventos == 0 then
		table.insert(listaEventos, emptyState(T("desktop.no_events")))
	end

	-- FV-08: con un monitor bajo `derechaH` daba negativo y el `ui.scroll`
	-- recibia un alto negativo (o cero). Si no queda alto, se dibuja el
	-- estado vacio en vez de un scroll de alto 0.
	local bloqueEventos: any
	if derechaH > 0 then
		bloqueEventos = ui.scroll(layout.merge({ key = "dash-events", align = "stretch", gap = 2 }, layout.scrollExtra(derechaH, false)), listaEventos)
	else
		bloqueEventos = emptyState(T("desktop.no_room"))
	end

	return ui.column({ height = G.CONTENT_H, gap = 10, padding = CONTENT_PAD, align = "stretch" }, {
		ui.row({ gap = CARD_GAP, align = "stretch" }, tarjetas),
		ui.row({ height = filaH, gap = 12, align = "stretch" }, {
			ui.column({ gap = 8, flexGrow = 3, align = "stretch" }, {
				sectionTitle(T("desktop.top_containers")),
				kit.tableHeader({
					{ text = T("desktop.col.name") },
					{ text = T("panel.detail.cpu"), ancho = 140 },
					{ text = T("panel.detail.memory"), ancho = 170 },
				}),
				ui.scroll(layout.merge({ key = "dash-stats", align = "stretch", gap = 4 }, layout.scrollExtra(izquierdaH, false)), top),
			}),
			ui.column({ gap = 8, flexGrow = 2, align = "stretch" }, {
				sectionTitle(T("desktop.daemon.title")),
				daemonInfo(),
				sectionTitle(T("desktop.recent_events")),
				kit.tableHeader({
					{ text = T("desktop.col.time"), ancho = 70 },
					{ text = T("desktop.col.action"), ancho = 90 },
					{ text = T("desktop.col.container") },
				}),
				bloqueEventos,
			}),
		}),
	})
end

	return {
		dashboardView = dashboardView,
	}
end

return M
