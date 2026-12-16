--!strict
-- Vista de la cola (Queue / Now playing).
--
-- Es una vista pura: recibe el contexto `C` y devuelve el nodo. El estado
-- vacío lo pasa el router en `props.emptyState` (esta vista no requiere a
-- las demás).

local M: any = {}

function M.build(C: any, props: any): any
	local queue = C.queueTable()
	local items = queue.items
	local cursor = tonumber(queue.cursor) or 0
	local children: { any } = {}
	if #items == 0 then
		table.insert(children, props.emptyState(C, "queue"))
		return ui.column({ gap = C.feedGap, height = C.listHeight(), align = "stretch" }, children)
	end
	local perPage = C.pageSize()
	local pages = math.max(1, math.ceil(#items / perPage))
	local page = math.min(math.max(1, C.S.pages.queue or 1), pages)
	C.S.pages.queue = page
	local first = (page - 1) * perPage + 1
	local last = math.min(#items, first + perPage - 1)
	local rows: { any } = {}
	for index = first, last do
		local item = items[index]
		local current = index - 1 == cursor
		local alpha = 1
		if C.S.anim.t < 1 then
			alpha = 0.85 + 0.15 * C.anims.stagger(index, C.anims.ease_out(C.S.anim.t), 0.03)
		end
		table.insert(rows, ui.row({
			key = "queue-" .. tostring(item.videoId) .. "-" .. tostring(index),
			width = C.rowW(),
			height = C.rowHeight(),
			gap = 10,
			padding = 6,
			align = "center",
			fill = if current then C.theme.chip() else C.theme.surface(),
			radius = 10,
			opacity = alpha,
			onClick = function()
				C.send({ action = "play_item", item = item })
			end,
		}, {
			C.celda(if current then "▶" else tostring(index), 26, { fontSize = 12,
				color = if current then C.theme.info() else C.theme.dim(),
				textAlign = "end" }),
			C.thumbnail(item, C.thumbSize),
			ui.column({ gap = 2, flexGrow = 1, minWidth = 0, align = "start" }, {
				ui.label({
					text = C.layout.ellipsis(item.title, 60),
					fontSize = 14,
					fontWeight = if current then "bold" else "semibold",
					maxLines = 1,
				}),
				ui.label({ text = C.subtitleOf(item), fontSize = 12, color = C.theme.muted(), maxLines = 1 }),
			}),
		}))
	end
	table.insert(children, ui.scroll(C.layout.merge({
		width = C.layout.row(C.rowW()),
		key = "queue-scroll",
		gap = C.feedGap,
		align = "center",
	}, C.layout.scrollExtra(C.exactListHeight())), rows))
	table.insert(children, ui.row({ gap = 8, paddingH = 6, align = "center", justify = "center" }, {
		ui.button({
			glyph = "chevron-left",
			controlSize = "sm",
			variant = "ghost",
			enabled = page > 1,
			onClick = function()
				C.S.pages.queue = page - 1
				C.restartAnim()
				C.render()
			end,
		}),
		ui.label({
			text = C.t("panel.queue_page", { page = tostring(page), pages = tostring(pages), total = tostring(#items) }),
			fontSize = 12,
			color = C.theme.muted(),
		}),
		ui.button({
			glyph = "chevron-right",
			controlSize = "sm",
			variant = "ghost",
			enabled = page < pages,
			onClick = function()
				C.S.pages.queue = page + 1
				C.restartAnim()
				C.render()
			end,
		}),
	}))
	return ui.column({ gap = C.feedGap, align = "stretch" }, children)
end

return M
