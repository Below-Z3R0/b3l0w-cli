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

local function ejecutarExec(): ()
	if S.execId == "" or S.execCommand == "" then
		return
	end
	table.insert(S.execHistory, S.execCommand)
	if #S.execHistory > 8 then
		table.remove(S.execHistory, 1)
	end
	send({ action = "exec", id = S.execId, command = S.execCommand })
	render()
end

local function terminalView(): any
	local exec = state.table(EXEC_KEY)
	local contenedores = runningContainers()
	local opciones: { string } = {}
	local indice = 0
	for i, container in ipairs(contenedores) do
		table.insert(opciones, tostring(container.name or ""))
		if tostring(container.id or "") == S.execId then
			indice = i - 1
		end
	end

	-- FV-09: si el contenedor elegido ya no corre (o nunca existió), el
	-- select mostraba el primero pero el exec seguía yendo al id viejo.
	local hayPuesto = false
	for _, container in ipairs(contenedores) do
		if tostring(container.id or "") == S.execId then
			hayPuesto = true
		end
	end
	if not hayPuesto then
		S.execId = if #contenedores > 0 then tostring(contenedores[1].id or "") else ""
		indice = 0
	end

	local salida = ""
	-- El exec puede venir con el id o con el nombre del contenedor (docker
	-- acepta las dos formas): se comparan los dos.
	local elegido = findContainer(S.execId)
	local nombreElegido = tostring(elegido and elegido.name or "")
	if S.execId ~= "" then
		local idExec = tostring(exec.id or "")
		if idExec == S.execId or (nombreElegido ~= "" and idExec == nombreElegido) then
			salida = tostring(exec.output or "")
		end
	end

	local rapidos: { any } = {}
	for _, comando in ipairs({ "ls -la", "ps aux", "cat /etc/os-release", "env" }) do
		table.insert(rapidos, ui.button({
			text = comando,
			controlSize = "sm",
			variant = "ghost",
			onClick = function()
				S.execCommand = comando
				render()
			end,
		}))
	end

	local altoSalida = G.CONTENT_H - CONTENT_PAD * 2 - 40 - 20 - 20 - 36
	return ui.column({ height = G.CONTENT_H, gap = 8, padding = CONTENT_PAD, align = "stretch" }, {
		ui.row({ height = 40, gap = 10, align = "center" }, {
			ui.label({ text = T("desktop.terminal_container"), fontSize = 12, color = theme.muted() }),
			ui.select({
				key = "exec-select",
				options = opciones,
				selectedIndex = indice,
				controlSize = "sm",
				width = 220,
				onChange = function(nuevo: any)
					local i = (tonumber(nuevo) or 0) + 1
					local container = contenedores[i]
					if container ~= nil then
						S.execId = tostring(container.id or "")
					end
					render()
				end,
			}),
			ui.input({
				key = "exec-cmd",
				value = S.execCommand,
				placeholder = T("desktop.terminal_command"),
				controlSize = "sm",
				flexGrow = 1,
				onChange = function(texto: any)
					S.execCommand = tostring(texto or "")
				end,
				onSubmit = function(texto: any)
					S.execCommand = tostring(texto or "")
					ejecutarExec()
				end,
			}),
			ui.button({
				text = T("desktop.terminal_run"),
				controlSize = "sm",
				variant = "primary",
				enabled = S.execId ~= "" and S.execCommand ~= "",
				onClick = function()
					ejecutarExec()
				end,
			}),
			ui.button({
				glyph = "terminal",
				controlSize = "sm",
				variant = "outline",
				tooltip = T("desktop.terminal_open"),
				enabled = S.execId ~= "",
				onClick = function()
					local container = findContainer(S.execId)
					send({ action = "shell", id = tostring(container and container.name or S.execId) })
				end,
			}),
		}),
		ui.row({ gap = 6, align = "stretch" }, {
			ui.label({ text = T("desktop.terminal_quick"), fontSize = 11, color = theme.dim() }),
			ui.spacer({ flexGrow = 1 }),
		}),
		ui.row({ gap = 6, align = "center" }, rapidos),
		-- La caja de salida ocupa el resto del panel: el `ui.scroll` no toma
		-- un alto propio (se ajusta al contenido), así que el fondo va en la
		-- columna y el texto scrollea adentro.
		ui.column({ height = altoSalida, align = "stretch", padding = 10, radius = 8, fill = theme.surface() }, {
			ui.scroll({ key = "exec-out", align = "stretch" }, {
				ui.label({
					text = if salida == "" then T("desktop.terminal_empty") else salida,
					fontSize = 12,
					fontFamily = "mono",
					color = if salida == "" then theme.dim() else theme.text(),
				}),
			}),
		}),
	})
end

	return {
		ejecutarExec = ejecutarExec,
		terminalView = terminalView,
	}
end

return M
