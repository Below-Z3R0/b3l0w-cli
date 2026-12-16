--!strict
-- Cromo del panel: cabecera, pestañas y controles.
--
-- Son tres piezas fijas del panel (arriba, medio y abajo). Reciben el
-- contexto `C` que arma el engine y devuelven el nodo; no leen estado
-- global: lo único que tocan del engine es `C.S`.
--
-- El engine es el único dentro de la pantalla que llama a `panel.render`
-- (el mini es otra entry): esto devuelve nodos.

local kit = require("../ui.luau")

-- Vista → acción de refresco. Las vistas locales (biblioteca, ajustes,
-- discover, offline) no tienen acción: el botón va deshabilitado.
local REFRESH_ACTION: { [string]: string } = {
	home = "home",
	charts = "charts",
	search = "search",
	queue = "queue",
}

local M: any = {}

-- La cabecera: título, estado de la carga y las dos acciones.
function M.header(C: any): any
	local player = C.playerTable()
	local status = C.statusTable()
	local nowTitle = tostring(player.title or "")
	local refresh = REFRESH_ACTION[C.S.screen]
	local actions: { any } = {
		ui.button({
			glyph = "refresh",
			controlSize = "sm",
			variant = "ghost",
			enabled = refresh ~= nil,
			tooltip = C.t("panel.refresh"),
			onClick = function()
				if refresh ~= nil then
					C.send({ action = refresh, query = C.S.query })
				end
			end,
		}),
		ui.button({
			glyph = "settings",
			controlSize = "sm",
			variant = "ghost",
			tooltip = C.t("panel.settings"),
			onClick = function()
				noctalia.openSettings()
			end,
		}),
	}
	local close = kit.closeAction()
	if close ~= nil then
		table.insert(actions, close)
	end
	return ui.row({ key = "header", height = C.headerHeight, gap = 8, padding = 6, align = "center" }, {
		ui.glyph({ name = C.glyphName(), size = 18 }),
		ui.label({ text = "YouTube Music", fontSize = 16, fontWeight = "semibold" }),
		ui.label({
			text = if status.busy == true then C.t("panel.loading") else nowTitle,
			fontSize = 12,
			color = if status.busy == true then C.theme.warn() else C.theme.muted(),
			maxLines = 1,
		}),
		ui.spacer({ flexGrow = 1 }),
		ui.row({ gap = 4, align = "center" }, actions),
	})
end

-- Las pestañas de arriba: las vistas del sidebar.
function M.tabs(C: any): any
	local children: { any } = {}
	for _, tab in ipairs(C.primaryTabs or C.TABS) do
		local active = C.S.screen == tab.id
		table.insert(children, ui.button({
			key = "tab-" .. tab.id,
			text = tab.label,
			controlSize = "sm",
			variant = "ghost",
			selected = active,
			onClick = function()
				if C.S.screen == tab.id then
					return
				end
				C.selectView(tab.id)
			end,
		}))
	end
	table.insert(children, ui.spacer({ flexGrow = 1 }))
	return ui.row({ key = "tabs", height = C.tabsHeight, gap = 6, padding = 6, align = "center" }, children)
end

-- El pie: qué suena, el scrubber y los controles de transporte.
function M.controls(C: any): any
	local player = C.playerTable()
	local playing = player.playing == true
	local paused = player.paused == true
	local position = tonumber(player.position) or 0
	local duration = tonumber(player.duration) or 0
	local title = tostring(player.title or "")
	if title == "" then
		title = C.t("panel.nothing_playing")
	end
	local artist = tostring(player.artist or "")
	local label = if artist ~= "" then title .. " — " .. artist else title

	return ui.column({ key = "controls", height = C.controlsHeight, gap = 4, padding = 6, fill = C.theme.surface(), radius = 10, align = "stretch", width = C.panelWidth() }, {
		ui.row({ gap = 8, align = "center" }, {
			ui.label({ text = label, fontSize = 13, fontWeight = "semibold", maxLines = 1 }),
			ui.spacer({ flexGrow = 1 }),
			ui.label({ text = C.clock(position) .. " / " .. C.clock(duration), fontSize = 11, color = C.theme.muted() }),
		}),
		ui.row({ gap = 6, align = "center" }, {
			ui.slider({
				key = "seek",
				min = 0,
				max = math.max(1, duration),
				step = 1,
				value = position,
				controlSize = "sm",
				flexGrow = 1,
				enabled = duration > 0,
				onChange = function(value: any)
					C.S.seekDraft = tonumber(value) or 0
				end,
				onDragEnd = function(value: any)
					local seconds = tonumber(value) or C.S.seekDraft or 0
					C.S.seekDraft = nil
					C.send({ action = "seek", seconds = seconds })
				end,
			}),
			ui.button({
				glyph = "player-track-prev",
				controlSize = "sm",
				variant = "ghost",
				enabled = playing,
				onClick = function()
					C.send({ action = "prev" })
				end,
			}),
			ui.button({
				glyph = if paused then "player-play" else "player-pause",
				controlSize = "md",
				variant = "primary",
				enabled = playing,
				tooltip = if paused then C.t("panel.play") else C.t("panel.pause"),
				onClick = function()
					C.send({ action = "pause" })
				end,
			}),
			ui.button({
				glyph = "player-track-next",
				controlSize = "sm",
				variant = "ghost",
				enabled = playing,
				onClick = function()
					C.send({ action = "next" })
				end,
			}),
			ui.button({
				glyph = "arrows-shuffle",
				controlSize = "sm",
				variant = "ghost",
				tooltip = C.t("panel.shuffle"),
				onClick = function()
					C.send({ action = "shuffle" })
				end,
			}),
			ui.button({
				glyph = "player-stop",
				controlSize = "sm",
				variant = "ghost",
				enabled = playing,
				tooltip = C.t("panel.stop"),
				onClick = function()
					C.send({ action = "stop" })
				end,
			}),
		}),
	})
end

return M
