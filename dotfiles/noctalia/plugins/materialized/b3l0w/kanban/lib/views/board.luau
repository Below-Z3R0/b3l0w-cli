--!nonstrict
-- Tablero: columnas paginadas, tarjetas con drag-and-drop y select de respaldo.

local M = {}

local DRAG_TYPE = "card"

function M.build(C: any): any
	local theme, tokens, selectors = C.theme, C.tokens, C.selectors
	local size, format, anim = C.panelSize, C.format, C.anim
	local T, S, render, send = C.tr, C.S, C.render, C.send

	local function drop(columnName: string): any
		return function(payload: any, value: any): ()
			local target = tostring(value or "")
			if target == "" or target == columnName then
				return
			end
			-- El service publica el tablero nuevo; si falla, publica el error y el
			-- snapshot sigue siendo el último bueno (no hay mutación optimista).
			send({ action = "move", id = tostring(payload or ""), target = target })
		end
	end

	local function card(cardData: any, columnData: any, names: { string }, width: number, index: number): any
		local key = "card-" .. tostring(cardData.id)
		local active = S.hovered == key
		local days = format.days_since(tostring(cardData.updatedAt or ""))
		local stale = days >= tokens.staleDays()
		local border, borderWidth = tokens.cardBorder(active, false)
		local alpha = if S.anim.t < 1 then 0.85 + 0.15 * anim.stagger(index, anim.ease_out(S.anim.t), 0.05) else 1
		local assignees = selectors.card_assignees(cardData)
		local assigneeText = ""
		if tokens.showAssignees() and #assignees > 0 then
			assigneeText = "@" .. table.concat(assignees, " @")
		end
		local current = selectors.column_index(C.board(), columnData, T)
		local meta = {
			ui.label({ text = "#" .. tostring(cardData.number or 0), fontSize = tokens.font.small, color = "on_surface_variant", maxLines = 1 }),
			ui.spacer({ flexGrow = 1 }),
		}
		if stale then
			meta[#meta + 1] = C.ui.chip(T("board.stale", { count = tostring(days) }), theme.warn(), "tertiary/0.18")
		else
			meta[#meta + 1] = ui.label({ text = format.display_time(tostring(cardData.updatedAt or ""), tokens.timeFormat()), fontSize = tokens.font.small, color = "on_surface_variant", maxLines = 1 })
		end
		local body = {
			ui.row({ gap = tokens.space.sm, align = "center" }, meta),
			ui.label({
				text = tostring(cardData.title or ""),
				fontSize = if C.prefs.density() == "compact" then tokens.font.body else tokens.font.label,
				fontWeight = "semibold",
				maxLines = 2,
				color = tokens.primaryText(active),
			}),
		}
		local labels = selectors.card_labels(cardData)
		if #labels > 0 and tokens.showLabels() then
			body[#body + 1] = C.ui.labelChips(labels, 3)
		end
		if assigneeText ~= "" then
			body[#body + 1] = ui.label({
				text = format.ellipsis(assigneeText, 34),
				fontSize = tokens.font.small,
				color = "primary",
				maxLines = 1,
			})
		end
		local ghost = ui.dragSource({
			key = "drag-" .. tostring(cardData.id),
			dragType = DRAG_TYPE,
			payload = tostring(cardData.id),
			previewAncestor = 0,
			liftFromLayout = false,
			grabCursor = true,
			width = width - tokens.pad() * 2,
			gap = tokens.card.GAP,
			align = "stretch",
			onClick = function()
				send({ action = "open", url = tostring(cardData.url or "") })
			end,
		}, body)
		return ui.column({
			align = "stretch",
			key = key,
			width = width,
			gap = tokens.card.GAP,
			padding = tokens.pad(),
			radius = tokens.radiusFor(),
			fill = tokens.hoverFill(active, false),
			border = border,
			borderWidth = borderWidth,
			opacity = alpha,
			onHover = C.ui.cardHover(key, S, render),
		}, {
			ghost,
			ui.row({ gap = tokens.space.xs, align = "center" }, {
				ui.select({
					key = "move-" .. tostring(cardData.id),
					options = names,
					selectedIndex = current,
					controlSize = tokens.control.sm,
					width = math.max(tokens.board.SELECT_MIN, width - tokens.pad() * 2 - tokens.board.CARD_RESERVED),
					onChange = function(index: any)
						local target = names[(tonumber(index) or 0) + 1]
						if target == nil or target == selectors.column_name(columnData, T) then
							return
						end
						send({ action = "move", id = tostring(cardData.id), target = target })
					end,
				}),
				ui.button({
					glyph = "external-link",
					controlSize = tokens.control.sm,
					variant = "ghost",
					tooltip = T("panel.open_browser"),
					onClick = function()
						send({ action = "open", url = tostring(cardData.url or "") })
					end,
				}),
			}),
		})
	end

	local function column(columnData: any, names: { string }, width: number, bodyH: number): any
		local cards = selectors.filtered_cards(columnData.cards, C.ctx())
		local name = selectors.column_name(columnData, T)
		local scrollH = math.max(
			tokens.board.MIN_VIEWPORT_H,
			bodyH - tokens.board.COLUMN_HEADER_H - tokens.board.SCROLL_GAP * 2 - tokens.board.COLUMN_FOOTER_H
		)
		-- El host no recorta el scroll: se muestran sólo las tarjetas que entran y
		-- el resto queda en "+N sin mostrar".
		local show = { labels = tokens.showLabels(), assignees = tokens.showAssignees() }
		local density = C.prefs.density()
		local acc = 0
		local fit = 0
		for index, cardData in ipairs(cards) do
			local alto = size.cardHeight(cardData, width - tokens.card.TEXT_INSET, density, show)
			if index > 1 then
				acc += tokens.board.SCROLL_GAP
			end
			if index > tokens.cardLimit() or acc + alto > scrollH then
				break
			end
			acc += alto
			fit = index
		end
		local limit = math.max(1, fit)
		local more = #cards > limit
		local footerH = if more then tokens.board.COLUMN_FOOTER_H else 0
		local header = ui.row({
			height = tokens.board.COLUMN_HEADER_H,
			gap = tokens.space.sm,
			align = "center",
			paddingH = tokens.space.sm,
			radius = tokens.radius.sm,
			fill = "surface_container/0.55",
		}, {
			C.ui.dot(columnData.state == "closed" and theme.ok() or theme.info(), 7),
			ui.label({ text = name, fontSize = tokens.font.small, fontWeight = "semibold", maxLines = 1 }),
			ui.spacer({ flexGrow = 1 }),
			ui.label({
				text = tostring(#cards),
				fontSize = tokens.font.small,
				color = "on_surface_variant",
				visible = tokens.showCounts(),
			}),
		})
		local rows = {}
		for index, cardData in ipairs(cards) do
			if index > limit then
				break
			end
			rows[#rows + 1] = card(cardData, columnData, names, width - tokens.space.lg, index)
		end
		if #rows == 0 then
			rows[1] = ui.column({ height = tokens.board.EMPTY_H, align = "center", justify = "center" }, {
				ui.label({ text = T("board.column_empty"), fontSize = tokens.font.small, color = "on_surface_variant" }),
			})
		end
		local children = {
			header,
			ui.scroll({
				key = "col-" .. tostring(columnData.id),
				width = width - tokens.space.lg,
				height = scrollH,
				gap = tokens.board.SCROLL_GAP,
				align = "stretch",
			}, rows),
		}
		if more then
			children[#children + 1] = ui.label({
				text = T("board.more", { count = tostring(#cards - limit) }),
				fontSize = tokens.font.small,
				color = "on_surface_variant",
				maxLines = 1,
				height = footerH,
			})
		end
		return ui.dropZone({
			key = "zone-" .. tostring(columnData.id),
			accepts = { DRAG_TYPE },
			value = name,
			onDrop = drop(name),
			direction = "column",
			width = width,
			height = bodyH,
			gap = tokens.board.SCROLL_GAP,
			padding = tokens.space.xs,
			radius = tokens.radius.md,
			fill = "surface_container/0.22",
			border = "outline_variant/0.45",
			borderWidth = 1,
		}, children)
	end

	local function renderBoard(): any
		local board = C.board()
		local columns = selectors.list(board.columns)
		local bodyH = C.bodyH()
		local st = C.status()
		local children = {}
		local error = tostring(st.error or "")
		if error ~= "" then
			local row = {
				ui.glyph({ name = "alert-triangle", size = tokens.icon.xs, color = theme.warn() }),
				ui.label({ text = format.ellipsis(error, 70), fontSize = tokens.font.small, color = "on_surface_variant", maxLines = 2 }),
				ui.spacer({ flexGrow = 1 }),
			}
			row[#row + 1] = ui.button({
				text = T("panel.refresh"),
				controlSize = tokens.control.sm,
				variant = "outline",
				onClick = function() send({ action = "refresh" }) end,
			})
			children[#children + 1] = ui.row({
				height = tokens.panel.BANNER_H,
				gap = tokens.space.sm,
				align = "center",
				paddingH = tokens.space.md,
				radius = tokens.radius.sm,
				fill = "tertiary/0.18",
			}, row)
			bodyH = bodyH - tokens.panel.BANNER_H - tokens.space.md
		end
		if #columns == 0 then
			children[#children + 1] = C.ui.emptyState(true, bodyH)
			return ui.column({ align = "stretch", gap = tokens.space.md }, children)
		end
		local inner = size.innerWidth(S.mode)
		local fit = size.columnsFit(inner, tokens.board.GAP, size.columnMin(S.mode), tokens.board.COL_MAX)
		local pages = math.max(1, math.ceil(#columns / fit))
		local page = math.clamp(tonumber(S.page) or 1, 1, pages)
		S.page = page
		local from = (page - 1) * fit + 1
		local to = math.min(#columns, page * fit)
		local shown = {}
		for index = from, to do
			shown[#shown + 1] = columns[index]
		end
		local names = selectors.column_names(board, T)
		local width = math.floor((inner - tokens.board.GAP * (#shown - 1)) / #shown)
		local nodes = {}
		for _, columnData in ipairs(shown) do
			nodes[#nodes + 1] = column(columnData, names, width, bodyH)
		end
		children[#children + 1] = ui.row({ height = bodyH, gap = tokens.board.GAP, align = "start" }, nodes)
		return ui.column({ align = "stretch", gap = tokens.space.md }, children)
	end

	return { render = renderBoard }
end

return M
