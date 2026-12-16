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

local function buildView(): any
	return ui.column({ height = G.CONTENT_H, gap = 12, padding = CONTENT_PAD, align = "stretch" }, {
		sectionTitle(T("desktop.build_title")),
		ui.column({ gap = 8, padding = 12, radius = 10, fill = theme.raised(), align = "stretch" }, {
			ui.row({ gap = 10, align = "center" }, {
				celda(T("desktop.build_tag"), 150, { fontSize = 12, color = theme.muted() }),
				ui.input({
					key = "build-tag",
					value = S.form.buildTag,
					placeholder = "mi-imagen:latest",
					controlSize = "sm",
					width = 420,
					onChange = function(texto: any)
						S.form.buildTag = tostring(texto or "")
					end,
				}),
			}),
			ui.row({ gap = 10, align = "center" }, {
				celda(T("desktop.build_context"), 150, { fontSize = 12, color = theme.muted() }),
				ui.input({
					key = "build-context",
					value = S.form.buildContext,
					placeholder = ".",
					controlSize = "sm",
					width = 420,
					onChange = function(texto: any)
						S.form.buildContext = tostring(texto or "")
					end,
				}),
			}),
			ui.row({ gap = 10, align = "center" }, {
				celda(T("desktop.build_dockerfile"), 150, { fontSize = 12, color = theme.muted() }),
				ui.input({
					key = "build-dockerfile",
					value = S.form.buildDockerfile,
					placeholder = "Dockerfile",
					controlSize = "sm",
					width = 420,
					onChange = function(texto: any)
						S.form.buildDockerfile = tostring(texto or "")
					end,
				}),
				ui.spacer({ flexGrow = 1 }),
				ui.button({
					text = T("desktop.build_run"),
					controlSize = "sm",
					variant = "primary",
					enabled = S.form.buildTag ~= "",
					onClick = function()
						send({
							action = "build",
							tag = S.form.buildTag,
							context = S.form.buildContext,
							dockerfile = S.form.buildDockerfile,
						})
						render()
					end,
				}),
			}),
		}),
		ui.label(layout.text(T("desktop.build_hint"), { fontSize = 11, color = theme.muted() })),
	})
end

	return {
		buildView = buildView,
	}
end

return M
