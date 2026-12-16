--!strict
-- Vista de búsqueda: el input, el resumen de resultados y el feed.
--
-- Es una vista pura: recibe el contexto `C` y devuelve el nodo. El feed de
-- resultados se lo pasa el router en `props.feedView` (esta vista no
-- requiere a las demás).

local M: any = {}

function M.build(C: any, props: any): any
	local data = C.feedTable("search")
	return ui.column({ gap = C.feedGap, align = "stretch" }, {
		ui.row({ gap = 8, paddingH = 6, align = "center" }, {
			ui.input({
				key = "search-input-" .. tostring(C.S.queryRev or 0),
				value = C.S.query,
				placeholder = C.t("panel.search_placeholder"),
				controlSize = "sm",
				flexGrow = 1,
				submitOnEnter = true,
				onChange = function(value: any)
					C.S.query = tostring(value or "")
				end,
				onSubmit = function(value: any)
					C.S.query = tostring(value or C.S.query)
					C.S.pages.search = 1
					C.restartAnim()
					C.send({ action = "search", query = C.S.query })
				end,
			}),
			ui.button({
				glyph = "search",
				controlSize = "sm",
				variant = "primary",
				tooltip = C.t("panel.search_action"),
				onClick = function()
					C.S.pages.search = 1
					C.restartAnim()
					C.send({ action = "search", query = C.S.query })
				end,
			}),
		}),
		ui.label({
			text = if tostring(data.title or "") ~= "" then C.t("panel.results", { query = tostring(data.title), count = tostring(#C.feedItems("search")) }) else "",
			fontSize = 12,
			color = C.theme.muted(),
			maxLines = 1,
		}),
		props.feedView(),
	})
end

return M
