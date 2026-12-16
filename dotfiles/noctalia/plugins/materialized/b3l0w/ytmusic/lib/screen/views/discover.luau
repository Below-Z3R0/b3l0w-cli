--!strict
-- Vista de discover: dos puntos de partida reales.
--
-- El backend no expone trending/mood/genres/new: esos botones no hacían nada.
-- Quedan Charts y Search, que son acciones que el service sí atiende.

local M: any = {}

function M.build(C: any, props: any): any
	return ui.column({ gap = 10, padding = 12, align = "stretch" }, {
		ui.label({
			text = C.t("panel.discover.hint"),
			fontSize = 12,
			color = C.theme.muted(),
			maxLines = 2,
			maxWidth = 360,
		}),
		ui.row({ gap = 8, align = "center" }, {
			ui.button({
				key = "discover-charts",
				text = C.t("panel.tab.charts"),
				controlSize = "sm",
				variant = "secondary",
				onClick = function()
					C.selectView("charts")
				end,
			}),
			ui.button({
				key = "discover-search",
				text = C.t("panel.tab.search"),
				controlSize = "sm",
				variant = "ghost",
				onClick = function()
					C.selectView("search")
				end,
			}),
		}),
	})
end

return M
