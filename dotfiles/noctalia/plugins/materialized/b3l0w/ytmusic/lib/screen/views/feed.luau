--!strict
-- Vista de feed: Home, Charts y los resultados de la búsqueda.
--
-- Es una vista pura: recibe el contexto `C` y devuelve el nodo. No llama a
-- `panel.render` (eso es del engine) ni requiere el engine.

local kit = require("../../ui.luau")

local M: any = {}

-- Una fila del feed: portada, título, subtítulo y la acción de play.
local function feedRow(C: any, item: any, index: number): any
	-- La opacidad NUNCA llega a 0: `anim.stagger` vale 0 cuando la
	-- animación arranca (t = 0) y la fila quedaba invisible. Con el piso en
	-- 0.85 la animación da un fade sutil y la fila siempre se ve.
	local alpha = 1
	if C.S.anim.t < 1 then
		alpha = 0.85 + 0.15 * C.anims.stagger(index, C.anims.ease_out(C.S.anim.t), 0.04)
	end
	local rank = tonumber(item.rank) or 0
	local children: { any } = {}
	if rank > 0 then
		table.insert(children, C.celda(tostring(rank), 26, { fontSize = 12,
			color = C.theme.dim(),
			textAlign = "end" }))
	end
	table.insert(children, C.thumbnail(item, C.thumbSize))
	table.insert(children, ui.column({ gap = 2, flexGrow = 1, minWidth = 0, align = "start" }, {
		ui.label({
			text = tostring(item.title or ""),
			fontSize = 14,
			fontWeight = if C.isPlayingItem(item) then "bold" else "semibold",
			color = if C.isPlayingItem(item) then C.theme.info() else nil,
			maxLines = 1,
		}),
		ui.label({
			text = C.subtitleOf(item),
			fontSize = 12,
			color = C.theme.muted(),
			maxLines = 1,
		}),
	}))
	table.insert(children, ui.button({
		glyph = "player-play",
		controlSize = "sm",
		variant = "ghost",
		tooltip = C.t("panel.play"),
		onClick = function()
			C.send({ action = "play_item", item = item })
		end,
	}))
	return ui.row({
		key = "feed-" .. tostring(item.videoId or index),
		width = C.rowW(),
		height = C.rowHeight(),
		gap = 10,
		padding = 6,
		align = "center",
		fill = if C.isPlayingItem(item) then C.theme.chip() else C.theme.surface(),
		radius = 10,
		opacity = alpha,
		onClick = function()
			C.send({ action = "play_item", item = item })
		end,
	}, children)
end

-- El estado vacío de un feed: carga, error o vacío, con el kit del contrato.
-- La cola tiene su propio copy y su reintento (`action = "queue"`); el resto
-- usa el vacío genérico.
function M.emptyState(C: any, kind: string): any
	local status = C.statusTable()
	local data = C.feedTable(kind)
	if data.loading == true or status.busy == true then
		return kit.loadingState({ text = C.t("panel.loading") })
	end
	local retry = ui.button({
		text = C.t("panel.retry"),
		controlSize = "sm",
		variant = "secondary",
		onClick = function()
			C.send({ action = kind })
		end,
	})
	if type(data.error) == "string" and data.error ~= "" then
		return ui.column({ padding = 24, align = "center", gap = 8 }, {
			kit.errorState(data.error, { padding = 0 }),
			retry,
		})
	end
	local message = if kind == "queue" then C.t("panel.queue_empty") else C.t("panel.empty")
	return ui.column({ padding = 24, align = "center", gap = 8 }, {
		kit.emptyState(message, { padding = 0 }),
		retry,
	})
end

-- El feed de una pantalla: la lista, el scroll y el pie de paginación.
--
-- `props.kind` es la clave del feed ("home", "charts", "search").
function M.build(C: any, props: any): any
	local kind = props.kind
	local items = C.feedItems(kind)
	local data = C.feedTable(kind)
	local children: { any } = {}

	if #items == 0 then
		table.insert(children, M.emptyState(C, kind))
		return ui.column({ gap = C.feedGap, height = C.listHeight(), align = "stretch" }, children)
	end

	local perPage = C.pageSize()
	local pages = math.max(1, math.ceil(#items / perPage))
	local page = math.min(math.max(1, C.S.pages[kind] or 1), pages)
	C.S.pages[kind] = page
	local first = (page - 1) * perPage + 1
	local last = math.min(#items, first + perPage - 1)

	local rows: { any } = {}
	for index = first, last do
		table.insert(rows, feedRow(C, items[index], index - first + 1))
	end
	table.insert(children, ui.scroll(C.layout.merge({
		width = C.layout.row(C.rowW()),
		key = kind .. "-scroll",
		gap = C.feedGap,
		align = "center",
	}, C.layout.scrollExtra(C.exactListHeight())), rows))

	-- El pie va FUERA del scroll: la rueda no llega a los paneles, así que un
	-- botón adentro del scroll es inalcanzable.
	local hasMore = tostring(data.continuation or "") ~= ""
	table.insert(children, ui.row({ gap = 8, paddingH = 6, paddingV = 2, align = "center", justify = "center" }, {
		ui.button({
			glyph = "chevron-left",
			controlSize = "sm",
			variant = "ghost",
			enabled = page > 1,
			onClick = function()
				C.S.pages[kind] = page - 1
				C.restartAnim()
				C.render()
			end,
		}),
		ui.label({
			text = C.t("panel.page", { page = tostring(page), pages = tostring(pages), total = tostring(#items) }),
			fontSize = 12,
			color = C.theme.muted(),
		}),
		ui.button({
			glyph = "chevron-right",
			controlSize = "sm",
			variant = "ghost",
			enabled = page < pages,
			onClick = function()
				C.S.pages[kind] = page + 1
				C.restartAnim()
				C.render()
			end,
		}),
		ui.button({
			glyph = "download",
			text = C.t("panel.more"),
			controlSize = "sm",
			variant = "secondary",
			enabled = hasMore and data.loading ~= true,
			onClick = function()
				C.send({ action = "more", kind = kind, continuation = tostring(data.continuation or ""), query = C.S.query })
			end,
		}),
	}))
	return ui.column({ gap = C.feedGap, align = "stretch" }, children)
end

return M
