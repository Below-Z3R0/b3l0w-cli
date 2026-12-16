--!nonstrict
-- Dashboard: Feed (actividad pública y releases de repos con estrella).

local M = {}

local EVENT_KIND = {
	WatchEvent = "stars",
	PushEvent = "pushes",
	IssuesEvent = "issues",
	PullRequestEvent = "pull_requests",
	ReleaseEvent = "releases",
	ForkEvent = "forks",
}

function M.build(C: any): any
	local tokens, selectors = C.tokens, C.selectors
	local anim, format = C.anim, C.format
	local T, S, render, send = C.tr, C.S, C.render, C.send

	local function rowShell(key: string, children: { any }, alpha: number?, onClick: any): any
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
			onClick = onClick,
			onHover = C.ui.cardHover(key, S, render),
		}, children)
	end

	local function renderFollowing(): any
		local data = C.feed()
		local inner = C.panelSize.innerWidth(S.mode)
		local strip = {}
		for _, filter in ipairs({
			{ id = "all", label = T("filter.all") },
			{ id = "users", label = T("filter.users") },
			{ id = "repositories", label = T("filter.repositories") },
		}) do
			local id = filter.id
			strip[#strip + 1] = ui.button({
				key = "feed-filter-" .. id,
				text = filter.label,
				controlSize = tokens.control.sm,
				variant = "ghost",
				selected = S.feedFilter == id,
				onClick = function()
					S.feedFilter = id
					S.page = 1
					S.followLimit = 0
					render()
				end,
			})
		end
		strip[#strip + 1] = ui.spacer({ flexGrow = 1 })
		local ignoredUsers = tokens.cfg("following_ignored_users", {})
		local ignoredRepos = tokens.cfg("following_ignored_repositories", {})
		local hideBots = tokens.bool("following_hide_bots", false)
		local includePre = tokens.bool("following_include_prereleases", true)
		local allRows = {}
		local textW = math.max(200, inner - tokens.pad() * 2 - tokens.width.actor - tokens.space.lg * 2 - tokens.width.time)
		for index, item in ipairs(selectors.list(data.events)) do
			local kind = EVENT_KIND[tostring(item.type or "")] or "other"
			local keep = tokens.bool("following_show_" .. kind, true) and S.feedFilter ~= "repositories"
			if tokens.bool("following_show_other", true) then
				keep = keep or kind == "other"
			end
			if hideBots and tostring(item.actorType or "") == "Bot" then
				keep = false
			end
			if selectors.ignored(ignoredUsers, tostring(item.actor or "")) or selectors.ignored(ignoredRepos, tostring(item.repo or "")) then
				keep = false
			end
			if keep then
				local key = "event-" .. tostring(item.id or index)
				local alpha = if S.anim.t < 1 then 0.85 + 0.15 * anim.stagger(index, anim.ease_out(S.anim.t), 0.03) else 1
				allRows[#allRows + 1] = rowShell(key, {
					ui.column({ align = "stretch", width = tokens.width.actor, gap = 1 }, {
						ui.label({ text = tostring(item.actor or ""), fontSize = tokens.font.body, fontWeight = "semibold", maxLines = 1 }),
						ui.label({ text = tostring(item.type or ""), fontSize = tokens.font.small, color = "on_surface_variant", maxLines = 1 }),
					}),
					ui.column({ align = "stretch", width = textW, gap = 1 }, {
						ui.label({
							text = format.ellipsis(selectors.event_text(item, T), 88),
							fontSize = tokens.font.body,
							maxLines = tokens.int("following_content_lines", 2, 1, 5),
							visible = tokens.showSecondary(),
						}),
					}),
					ui.column({ width = tokens.width.time, align = "end" }, {
						ui.label({ text = format.display_time(tostring(item.createdAt or ""), tokens.timeFormat()), fontSize = tokens.font.small, color = "on_surface_variant", maxLines = 1 }),
					}),
				}, alpha, function()
					send({ action = "open", url = "https://github.com/" .. tostring(item.repo or "") })
				end)
			end
		end
		for _, release in ipairs(selectors.list(data.releases)) do
			if S.feedFilter ~= "users" and (includePre or not release.prerelease) then
				local key = "release-" .. tostring(release.url or release.name)
				allRows[#allRows + 1] = rowShell(key, {
					ui.glyph({ name = "tag", size = tokens.icon.sm, color = tokens.iconColor(false) }),
					ui.column({ align = "stretch", width = textW, gap = 1 }, {
						ui.label({ text = tostring(release.repo or ""), fontSize = tokens.font.body, fontWeight = "semibold", maxLines = 1 }),
						ui.label({ text = tostring(release.name or ""), fontSize = tokens.font.small, color = "on_surface_variant", maxLines = 1, visible = tokens.showSecondary() }),
					}),
					ui.column({ width = tokens.width.time, align = "end" }, {
						ui.label({ text = format.display_time(tostring(release.publishedAt or ""), tokens.timeFormat()), fontSize = tokens.font.small, color = "on_surface_variant", maxLines = 1 }),
					}),
				}, nil, function()
					send({ action = "open", url = tostring(release.url or "") })
				end)
			end
		end
		-- F7: mismo pitch medido que Notificaciones (66 px a densidad cozy).
		-- P1/P2: el alto máximo de la tarjeta y el spacing entre eventos
		-- deciden cuántos eventos entran por página; no se usa el 66 fijo.
		local maxHeight = tokens.int("following_card_max_height", 260, 140, 500)
		local spacing = tokens.int("following_event_spacing", 5, 2, 12)
		local rowHeight = tokens.pad() * 2 + tokens.font.body + tokens.font.small + spacing
		local capacity = math.max(3, math.floor(maxHeight / math.max(1, rowHeight)))
		local perPage = math.min(tokens.listPerPage(C.bodyH() - 32 - tokens.space.md - 34), capacity)
		local from, to, pages, page = C.ui.pageBounds(#allRows, perPage, S)
		local rows = {}
		for index = from, to do
			if allRows[index] ~= nil then
				rows[#rows + 1] = allRows[index]
			end
		end
		local children = { ui.row({ height = 32, gap = tokens.space.sm, align = "center" }, strip) }
		local feedError = C.ui.errorBanner(data.followingError)
		local errorH = 0
		if feedError ~= nil then
			children[#children + 1] = feedError
			errorH = 28 + tokens.space.md
		end
		local pager = C.ui.pager(from, to, #allRows, pages, page, S, render)
		local pagerH = 0
		if pager ~= nil then
			children[#children + 1] = pager
			pagerH = 26 + tokens.space.md
		end
		local scrollH = math.max(tokens.board.MIN_VIEWPORT_H, C.bodyH() - 32 - tokens.space.md - errorH - pagerH)
		children[#children + 1] = C.ui.scrollList(rows, inner, scrollH, spacing)
		return ui.column({ align = "stretch", height = C.bodyH(), gap = tokens.space.md }, children)
	end

	return { render = renderFollowing }
end

return M
