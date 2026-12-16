--!nonstrict
-- Dashboard: notificaciones con segmented, marcado y lista paginada.

local M = {}

function M.build(C: any): any
	local tokens, selectors = C.tokens, C.selectors
	local anim, format = C.anim, C.format
	local T, S, render, send = C.tr, C.S, C.render, C.send

	local function renderNotifications(): any
		local data = C.feed()
		local items = selectors.list(data.notifications)
		local readFilter = S.notifFilter ~= "" and S.notifFilter or tostring(tokens.cfg("notification_default_filter", "unread"))
		local inner = C.panelSize.innerWidth(S.mode)
		local titleW = math.max(180, inner - tokens.pad() * 2 - tokens.avatar.dot - tokens.icon.md - tokens.space.lg * 4 - tokens.width.time - 28)
		local filtered = {}
		local unreadTotal = 0
		for _, item in ipairs(items) do
			local unread = item.unread == true
			if unread then
				unreadTotal += 1
			end
			local matches = readFilter == "all" or (readFilter == "unread" and unread) or (readFilter == "read" and not unread)
			if matches then
				filtered[#filtered + 1] = item
			end
		end
		-- F7: el pitch real (medido) decide cuántas filas entran; con la
		-- estimación (63 px) entraba una de más y la última se pisaba el pie.
		local perPage = tokens.listPerPage(C.bodyH() - 32 - tokens.space.md - 34)
		local from, to, pages, page = C.ui.pageBounds(#filtered, perPage, S)
		local rows = {}
		for index = from, to do
			local item = filtered[index]
			if item ~= nil then
				local unread = item.unread == true
				local key = "notif-" .. tostring(item.id)
				local alpha = if S.anim.t < 1 then 0.85 + 0.15 * anim.stagger(index, anim.ease_out(S.anim.t), 0.03) else 1
				local opacity = if unread then 1 else tokens.int("notification_read_opacity", 100, 40, 100) / 100
				local border, borderWidth = tokens.cardBorder(S.hovered == key, unread)
				rows[#rows + 1] = ui.row({
					key = key,
					gap = tokens.space.lg,
					padding = tokens.pad(),
					radius = tokens.radiusFor(),
					fill = tokens.hoverFill(S.hovered == key, unread),
					border = border,
					borderWidth = borderWidth,
					opacity = alpha * opacity,
					align = "center",
					onClick = function()
						send({
							action = "open",
							url = tostring(item.url or ""),
							id = tostring(item.id or ""),
							mark_read = tokens.bool("notification_mark_read_on_open", false),
						})
					end,
					onHover = C.ui.cardHover(key, S, render),
				}, {
					ui.box({
						width = tokens.avatar.dot,
						height = tokens.avatar.dot,
						radius = tokens.avatar.radius,
						fill = "primary",
						visible = unread and tokens.bool("notification_unread_dot", true),
					}),
					ui.glyph({ name = "bell", size = tokens.icon.md, color = tokens.iconColor(false) }),
					ui.column({ align = "stretch", width = titleW, gap = 1 }, {
						ui.label({ text = format.ellipsis(item.title, 64), fontSize = tokens.font.label, fontWeight = "semibold", maxLines = 2 }),
						ui.label({
							text = tostring(item.repository or "") .. "  ·  " .. T("notification.reason." .. selectors.reason_group(tostring(item.reason or ""))),
							fontSize = tokens.font.small,
							color = "on_surface_variant",
							maxLines = 1,
							visible = tokens.showSecondary(),
						}),
					}),
					ui.column({ width = tokens.width.time, align = "end" }, {
						ui.label({ text = format.display_time(tostring(item.updatedAt or ""), tokens.timeFormat()), fontSize = tokens.font.small, color = "on_surface_variant", maxLines = 1 }),
					}),
					ui.button({
						key = "read-" .. tostring(item.id),
						glyph = if unread then "check" else "chevron-right",
						controlSize = tokens.control.sm,
						variant = "ghost",
						enabled = unread,
						tooltip = T("panel.mark_read"),
						onClick = function()
							send({ action = "mark_read", id = tostring(item.id or "") })
						end,
					}),
				})
			end
		end
		local strip = {}
		for _, filter in ipairs({
			{ id = "all", label = T("filter.all") },
			{ id = "unread", label = T("filter.unread") },
			{ id = "read", label = T("filter.read") },
		}) do
			local id = filter.id
			strip[#strip + 1] = ui.button({
				key = "notif-filter-" .. id,
				text = filter.label,
				controlSize = tokens.control.sm,
				variant = "ghost",
				selected = readFilter == id,
				onClick = function()
					S.notifFilter = id
					S.page = 1
					render()
				end,
			})
		end
		strip[#strip + 1] = ui.spacer({ flexGrow = 1 })
		strip[#strip + 1] = ui.button({
			key = "mark-all",
			text = T("panel.mark_all_read"),
			controlSize = tokens.control.sm,
			variant = "outline",
			enabled = unreadTotal > 0,
			onClick = function()
				send({ action = "mark_all_read" })
			end,
		})
		local children = { ui.row({ height = 32, gap = tokens.space.sm, align = "center" }, strip) }
		local error = tostring(data.notificationsError or "")
		local errorH = 0
		local banner = C.ui.errorBanner(error)
		if banner ~= nil then
			children[#children + 1] = banner
			errorH = 28 + tokens.space.md
		end
		local pager = C.ui.pager(from, to, #filtered, pages, page, S, render)
		local pagerH = 0
		if pager ~= nil then
			children[#children + 1] = pager
			pagerH = 26 + tokens.space.md
		end
		local scrollH = math.max(tokens.board.MIN_VIEWPORT_H, C.bodyH() - 32 - tokens.space.md - errorH - pagerH)
		children[#children + 1] = C.ui.scrollList(rows, inner, scrollH)
		return ui.column({ align = "stretch", height = C.bodyH(), gap = tokens.space.md }, children)
	end

	return { render = renderNotifications }
end

return M
