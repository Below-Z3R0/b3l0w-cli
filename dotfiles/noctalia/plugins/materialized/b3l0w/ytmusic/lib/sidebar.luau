--!strict
-- Menú lateral del panel full: las ocho vistas del plugin.
--
-- El sidebar NO scrollea: el full tiene altura fija y las ocho filas entran.
-- No lleva un fondo propio: el host ya pinta la superficie; sólo el ítem
-- activo se resalta con `theme.chip()`, sin rectángulo sólido.

local theme = require("./theme.luau")
local tokens = require("./tokens.luau")

local M = {}

M.WIDTH = tokens.layout.sidebar

local ITEM_W = M.WIDTH - 16

local GLYPH: { [string]: string } = {
	home = "home",
	charts = "chart-bar",
	search = "search",
	queue = "music",
	discover = "compass",
	offline = "download",
	library = "library",
	settings = "settings",
}

local function item(C: any, tab: any, active: boolean, onSelect: (string) -> ()): any
	return ui.row({
		key = "sb-" .. tab.id,
		gap = 10,
		align = "center",
		padding = 8,
		width = ITEM_W,
		radius = 8,
		fill = if active then theme.chip() else nil,
		onClick = function()
			onSelect(tab.id)
		end,
	}, {
		ui.glyph({
			name = GLYPH[tab.id] or "music",
			size = 17,
			color = if active then theme.accent() else theme.muted(),
		}),
		ui.label({
			text = tab.label,
			fontSize = 13,
			fontWeight = if active then "bold" else "medium",
			color = if active then theme.accent() else theme.text(),
			maxLines = 1,
			flexGrow = 1,
		}),
	})
end

-- `onSelect` recibe el id de la vista.
function M.build(C: any, onSelect: (string) -> ()): any
	local items: { any } = {}
	for _, tab in ipairs(C.TABS) do
		table.insert(items, item(C, tab, C.S.screen == tab.id, onSelect))
	end
	return ui.column({
		key = "sidebar",
		width = M.WIDTH,
		gap = 2,
		padding = 8,
		align = "stretch",
		radius = 10,
		border = theme.border(),
	}, items)
end

return M
