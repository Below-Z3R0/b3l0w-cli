--!nonstrict
-- Dashboard: actividad (PRs, issues y runs de Actions), paginada.

local M = {}

function M.build(C: any): any
	local tokens, selectors = C.tokens, C.selectors
	local anim, format = C.anim, C.format
	local T, S, render, send = C.tr, C.S, C.render, C.send

	local function row(index: number, item: any): any
		local key = "activity-" .. tostring(item.id or item.number or index)
		local alpha = if S.anim.t < 1 then 0.85 + 0.15 * anim.stagger(index, anim.ease_out(S.anim.t), 0.03) else 1
		local title = tostring(item.title or item.name or "")
		if tostring(item.repository or "") ~= "" and tokens.bool("activity_repository_emphasis", true) then
			title = tostring(item.repository) .. " · " .. title
		end
		local inner = C.panelSize.innerWidth(S.mode)
		local titleW = math.max(180, inner - tokens.pad() * 2 - tokens.icon.md - tokens.space.lg * 4 - 76 - 76 - tokens.width.time)
		local children = {
			ui.glyph({
				name = if S.activityTab == "actions" then "player-play" else (S.activityTab == "issues" and "circle-dot" or "git-pull-request"),
				size = tokens.icon.md,
				color = tokens.iconColor(false),
				visible = tokens.bool("activity_show_type_icons", true),
			}),
			ui.column({ align = "stretch", width = titleW, gap = 1 }, {
				ui.label({ text = format.ellipsis(title, 52), fontSize = tokens.font.label, fontWeight = "semibold", maxLines = 1 }),
				ui.label({
					text = tostring(item.branch or item.repository or ""),
					fontSize = tokens.font.small,
					color = "on_surface_variant",
					maxLines = 1,
					visible = tokens.showSecondary(),
				}),
			}),
		}
		if S.activityTab == "actions" then
			children[#children + 1] = C.ui.chip(tostring(item.conclusion or item.status or ""), "on_surface_variant")
		else
			children[#children + 1] = C.ui.chip(string.upper(tostring(item.state or "")), "on_surface_variant", nil)
			if tokens.bool("activity_show_status_badges", true) then
				children[#children + 1] = C.ui.chip(tostring(item.scope or ""), "primary", "primary/0.12")
			end
		end
		children[#children + 1] = ui.label({ text = format.display_time(tostring(item.updatedAt or item.createdAt or ""), tokens.timeFormat()), fontSize = tokens.font.small, color = "on_surface_variant", maxLines = 1 })
		local border = tokens.cardBorder(S.hovered == key, false)
		return ui.row({
			key = key,
			gap = tokens.space.lg,
			padding = tokens.pad(),
			radius = tokens.radiusFor(),
			fill = tokens.hoverFill(S.hovered == key, false),
			border = border,
			borderWidth = 1,
			opacity = alpha,
			align = "center",
			onClick = function()
				send({ action = "open", url = tostring(item.url or "") })
			end,
			onHover = C.ui.cardHover(key, S, render),
		}, children)
	end

	local function renderActivity(): any
		local data = C.feed()
		local strip = {}
		for _, tab in ipairs({
			{ id = "prs", label = T("panel.pull_requests") },
			{ id = "issues", label = T("panel.issues") },
			{ id = "actions", label = T("panel.actions") },
		}) do
			local id = tab.id
			strip[#strip + 1] = ui.button({
				key = "activity-tab-" .. id,
				text = tab.label,
				controlSize = tokens.control.sm,
				variant = "ghost",
				selected = S.activityTab == id,
				onClick = function()
					S.activityTab = id
					S.page = 1
					S.anim.t = if C.prefs.animations() then 0 else 1
					render()
				end,
			})
		end
		strip[#strip + 1] = ui.spacer({ flexGrow = 1 })
		if S.activityTab ~= "actions" then
			for _, filter in ipairs({
				{ id = "all", label = T("filter.all") },
				{ id = "created", label = T("filter.created_by_me") },
				{ id = "review", label = T("filter.review_requested") },
				{ id = "assigned", label = T("filter.assigned_to_me") },
			}) do
				local id = filter.id
				strip[#strip + 1] = ui.button({
					key = "activity-filter-" .. id,
					text = filter.label,
					controlSize = tokens.control.sm,
					variant = "ghost",
					selected = S.activityState == id,
					onClick = function()
						S.activityState = id
						S.page = 1
						render()
					end,
				})
			end
		end
		local defaultScope = tokens.cfg(if S.activityTab == "issues" then "issue_default_filter" else "pr_default_filter", "all")
		local items = selectors.activity_rows(data, S.activityTab, S.activityState, tostring(defaultScope))
		-- F7: mismo pitch medido que Notificaciones (66 px a densidad cozy).
		local perPage = tokens.listPerPage(C.bodyH() - 32 - tokens.space.md - 34)
		local from, to, pages, page = C.ui.pageBounds(#items, perPage, S)
		local rows = {}
		for index = from, to do
			local item = items[index]
			if item ~= nil then
				rows[#rows + 1] = row(index, item)
			end
		end
		local inner = C.panelSize.innerWidth(S.mode)
		local children = { ui.row({ height = 32, gap = tokens.space.sm, align = "center" }, strip) }
		local feedError = C.ui.errorBanner(data.activityError)
		local errorH = 0
		if feedError ~= nil then
			children[#children + 1] = feedError
			errorH = 28 + tokens.space.md
		end
		local pager = C.ui.pager(from, to, #items, pages, page, S, render)
		local pagerH = 0
		if pager ~= nil then
			children[#children + 1] = pager
			pagerH = 26 + tokens.space.md
		end
		local scrollH = math.max(tokens.board.MIN_VIEWPORT_H, C.bodyH() - 32 - tokens.space.md - errorH - pagerH)
		children[#children + 1] = C.ui.scrollList(rows, inner, scrollH)
		return ui.column({ align = "stretch", height = C.bodyH(), gap = tokens.space.md }, children)
	end

	return { render = renderActivity }
end

return M
