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

local function composefileView(): any
	local datos = state.table(COMPOSEFILE_KEY)
	-- FV-12: en Lua la cadena vacia es truthy: `S.composeName or ...`
	-- nunca caia al nombre del payload.
	local nombre = tostring((S.composeName ~= "" and S.composeName) or datos.name or "")
	local texto = tostring(datos.text or "")
	local filas: { any } = {}
	if texto == "" then
		table.insert(filas, emptyState(if datos.error then tostring(datos.error) else T("desktop.compose_loading")))
	else
		for linea in string.gmatch(texto, "[^\n]+") do
			-- El comentario con la ruta que agrega el CLI va destacado.
			local esRuta = linea:sub(1, 2) == "# "
			table.insert(filas, ui.label({
				text = layout.ellipsis(linea, 130),
				fontSize = 11,
				fontFamily = "mono",
				color = if esRuta then theme.dim() else theme.text(),
			}))
		end
	end
	return ui.column({ height = G.CONTENT_H, gap = 8, padding = 12, align = "stretch" }, {
		ui.row({ gap = 10, align = "center" }, {
			ui.button({
				glyph = "arrow-left",
				controlSize = "sm",
				variant = "ghost",
				onClick = function()
					S.section = "compose"
					render()
				end,
			}),
			ui.label({ text = T("desktop.compose_title") .. " · " .. nombre, fontSize = 16, fontWeight = "semibold" }),
			ui.spacer({ flexGrow = 1 }),
			ui.label({ text = tostring(#texto) .. " " .. T("desktop.chars"), fontSize = 10, color = theme.dim() }),
		}),
		ui.scroll(layout.merge({ key = "composefile-scroll", align = "stretch", gap = 1 }, layout.scrollExtra(viewport(36), false)), filas),
	})
end

-- El alto del scroll es el presupuesto real de la página: así entran
-- las filas justas y el pie no queda fuera del panel.
--
-- FV-01: esto era local de `hubRows` y `hubView` lo usaba sin tenerlo:
-- `perPage` era nil y la división reventaba la vista del hub. Ahora es
-- una función de módulo y las dos la consultan.
local function hubAltoScroll(): number
	return G.CONTENT_H - CONTENT_PAD * 2 - TOOLBAR_H - FOOTER_H - 24
end

local function hubPerPage(): number
	return math.max(1, math.floor(hubAltoScroll() / 56))
end

local function hubRows(): { any }
	local datos = state.table(HUB_KEY)
	local filas: { any } = {}
	for _, item in ipairs(datos.rows or {}) do
		local nombre = tostring(item.name or "")
		if nombre ~= "" then
			local hijos: { any } = {
				ui.column({ gap = 1, flexGrow = 1, align = "stretch" }, {
					ui.label(layout.text(nombre, { fontSize = 13, fontWeight = "semibold" })),
					ui.label(layout.text(tostring(item.description or ""), { fontSize = 11, color = theme.muted() })),
				}),
			}
			if item.official == true then
				table.insert(hijos, chip("official", theme.ok()))
			end
			table.insert(hijos, ui.label({ text = "★ " .. tostring(item.stars or 0), fontSize = 11, color = theme.warn() }))
			table.insert(hijos, iconButton("download", T("desktop.action.pull"), true, function()
				send({ action = "registry", verb = "pull", image = nombre })
			end))
			table.insert(filas, ui.row({
				key = "hub-" .. nombre,
				height = 48,
				gap = 10,
				padding = 8,
				align = "stretch",
				radius = 10,
				fill = theme.raised(),
			}, hijos))
		end
	end
	return filas
end

local function hubView(): any
	local datos = state.table(HUB_KEY)
	local todos = hubRows()
	local perPage = hubPerPage()
	local altoScroll = hubAltoScroll()
	local pages = math.max(1, math.ceil(#todos / perPage))
	local page = math.max(1, math.min(S.page, pages))
	local first = (page - 1) * perPage + 1
	local last = math.min(#todos, first + perPage - 1)
	local filas: { any } = {}
	for indice = first, last do
		table.insert(filas, todos[indice])
	end
	if #filas == 0 then
		table.insert(filas, emptyState(T("desktop.hub_empty")))
	end
	return ui.column({ height = G.CONTENT_H, gap = 8, padding = CONTENT_PAD, align = "stretch" }, {
		ui.row({ height = TOOLBAR_H, gap = 8, align = "center" }, {
			ui.button({
				glyph = "arrow-left",
				controlSize = "sm",
				variant = "ghost",
				onClick = function()
					S.section = "images"
					render()
				end,
			}),
			ui.label({ text = T("desktop.hub_title"), fontSize = 15, fontWeight = "semibold" }),
			ui.input({
				key = "form-hubQuery",
				value = tostring(S.form.hubQuery or ""),
				placeholder = T("desktop.hub_placeholder"),
				controlSize = "sm",
				width = 300,
				onChange = function(texto: any)
					S.form.hubQuery = tostring(texto or "")
				end,
			}),
			ui.button({
				text = T("desktop.hub_search"),
				controlSize = "sm",
				variant = "primary",
				enabled = tostring(S.form.hubQuery or "") ~= "",
				onClick = function()
					local termino = tostring(S.form.hubQuery or "")
					if termino == "" then
						return
					end
					send({ action = "hub_search", query = termino })
				end,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.label({
				text = if datos.query ~= nil then T("desktop.hub_for") .. " " .. tostring(datos.query) else "",
				fontSize = 11,
				color = theme.dim(),
			}),
			ui.button({
				glyph = "arrow-left",
				controlSize = "sm",
				variant = "ghost",
				tooltip = T("desktop.page_prev"),
				enabled = page > 1,
				onClick = function()
					S.page = math.max(1, page - 1)
					render()
				end,
			}),
			ui.button({
				glyph = "arrow-right",
				controlSize = "sm",
				variant = "ghost",
				tooltip = T("desktop.page_next"),
				enabled = page < pages,
				onClick = function()
					S.page = math.min(pages, page + 1)
					render()
				end,
			}),
		}),
		ui.column({ height = altoScroll, align = "stretch" }, {
			ui.scroll(layout.merge({ key = "hub-scroll", align = "stretch", gap = 6 }, layout.scrollExtra(altoScroll, false)), filas),
		}),
		pageFooter(#todos, pages),
	})
end

local function inspectView(): any
	local esVolumen = S.inspectKind == "volumes"
	local datos = state.table(if esVolumen then VOLINFO_KEY else NETINFO_KEY)
	local filas: { any } = {}
	-- El service aplana el JSON en pares clave/valor: una línea por dato, con
	-- el valor truncado a una línea. Así entra todo y nada se sale del ancho.
	for _, item in ipairs(datos.rows or {}) do
		local clave = tostring(item.key or "")
		local valor = tostring(item.value or "")
		table.insert(filas, ui.row({ gap = 8, align = "stretch", height = 18 }, {
			celda(clave, 260, { fontSize = 11, color = theme.muted() }),
			ui.label({
				text = layout.ellipsis(valor, 90),
				fontSize = 11,
				color = theme.text(),
				maxLines = 1,
				flexGrow = 1,
				tooltip = valor,
			}),
		}))
	end
	if #filas == 0 then
		table.insert(filas, emptyState(T("desktop.inspect_empty")))
	end
	return ui.column({ height = G.CONTENT_H, gap = 8, padding = 12, align = "stretch" }, {
		ui.row({ gap = 10, align = "stretch" }, {
			ui.button({
				glyph = "arrow-left",
				controlSize = "sm",
				variant = "ghost",
				onClick = function()
					S.section = if esVolumen then "volumes" else "networks"
					render()
				end,
			}),
			ui.label({
				text = T("desktop.inspect_title") .. " · " .. tostring(S.inspectName or ""),
				fontSize = 16,
				fontWeight = "semibold",
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.label({
				text = tostring(#filas) .. " " .. T("desktop.inspect_fields"),
				fontSize = 11,
				color = theme.dim(),
			}),
		}),
		ui.scroll(layout.merge({ key = "inspect-scroll", align = "stretch", gap = 1 }, layout.scrollExtra(viewport(36), false)), filas),
	})
end

	return {
		composefileView = composefileView,
		hubRows = hubRows,
		hubView = hubView,
		inspectView = inspectView,
	}
end

return M
