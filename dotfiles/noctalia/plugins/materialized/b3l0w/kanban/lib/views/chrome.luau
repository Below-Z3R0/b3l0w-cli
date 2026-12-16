--!nonstrict
-- Cabecera, pestañas, toolbar, pager y pie del panel.
-- `build(C)` recibe el contexto de la pantalla y devuelve las funciones.

local M = {}

local TABS = {
	{ id = "board", key = "panel.board", glyph = "layout-kanban", setting = "show_board" },
	{ id = "overview", key = "panel.overview", glyph = "layout-dashboard", setting = "show_overview" },
	{ id = "notifications", key = "panel.notifications", glyph = "bell", setting = "show_notifications" },
	{ id = "activity", key = "panel.activity", glyph = "git-pull-request", setting = "show_activity" },
	{ id = "following", key = "panel.feed", glyph = "rss", setting = "show_following" },
	{ id = "repositories", key = "panel.repositories", glyph = "folder-code", setting = "show_repositories" },
}

local ASSIGNEE_OPTIONS = { "all", "mine", "unassigned" }

function M.build(C: any): any
	local theme, tokens, selectors, size = C.theme, C.tokens, C.selectors, C.panelSize
	local format = C.format
	local T, S, render, send = C.tr, C.S, C.render, C.send

	local function enabledTabs(): { any }
		local out = {}
		for _, tab in ipairs(TABS) do
			if tokens.bool(tab.setting, true) then
				out[#out + 1] = tab
			end
		end
		return out
	end

	local function closeVisible(): boolean
		local ok, value = pcall(function() return noctalia.getSetting("shell.show_close_buttons") end)
		if ok then
			return value ~= false
		end
		return true
	end

	local function header(): any
		local st = C.status()
		local repoName = tostring(st.repo or "")
		if repoName == "" then
			repoName = T("panel.pick_repo")
		else
			repoName = format.ellipsis(repoName, 26)
		end
		local actions = {
			ui.button({
				key = "header-refresh",
				glyph = "refresh",
				controlSize = tokens.control.sm,
				variant = "ghost",
				tooltip = T("panel.refresh"),
				onClick = function() send({ action = "refresh" }) end,
			}),
			ui.button({
				key = "header-settings",
				glyph = "settings",
				controlSize = tokens.control.sm,
				variant = "ghost",
				tooltip = T("panel.settings"),
				onClick = function()
					-- El gear alterna entre el tablero y el panel de ajustes.
					S.screen = if S.screen == "settings" then "board" else "settings"
					S.settingsArmed = false
					render()
				end,
			}),
		}
		if closeVisible() then
			actions[#actions + 1] = ui.button({
				key = "header-close",
				glyph = "close",
				controlSize = tokens.control.sm,
				variant = "ghost",
				tooltip = T("panel.close"),
				onClick = function() panel.close() end,
			})
		end
		return ui.row({ height = tokens.panel.HEADER_H, gap = tokens.space.md, align = "center", paddingH = 4 }, {
			ui.glyph({ name = tokens.glyphName(), size = tokens.icon.lg, color = "primary" }),
			ui.label({ text = T("panel.title"), fontSize = tokens.font.title, fontWeight = "bold", maxLines = 1 }),
			ui.button({
				key = "header-repo",
				text = repoName,
				glyph = "folder-code",
				controlSize = tokens.control.sm,
				variant = "ghost",
				tooltip = T("panel.pick_repo"),
				onClick = function()
					S.screen = "repos"
					S.page = 1
					render()
				end,
			}),
			C.ui.chip(
				if tostring(st.source or "issues") == "project" then T("panel.source_project") else T("panel.source_issues"),
				"on_surface_variant",
				"surface_container/0.55"
			),
			ui.spacer({ flexGrow = 1 }),
			ui.row({
				gap = tokens.space.xs,
				align = "center",
				paddingH = 5,
				paddingV = 1,
				radius = tokens.radius.pill,
				fill = "primary/0.16",
				visible = (tonumber(st.unread) or 0) > 0,
				tooltip = T("panel.unread"),
			}, {
				C.ui.dot("primary", tokens.labelChip.dot),
				ui.label({ text = tostring(tonumber(st.unread) or 0), fontSize = tokens.font.small, color = "primary" }),
			}),
			ui.row({ gap = 2, align = "center" }, actions),
		})
	end

	local function tabBar(): any
		local buttons = {}
		local compact = S.mode ~= "float"
		for _, tab in ipairs(enabledTabs()) do
			local id = tab.id
			local active = S.tab == id and S.screen == "board"
			buttons[#buttons + 1] = ui.button({
				key = "tab-" .. id,
				text = if compact then nil else T(tab.key),
				glyph = tab.glyph,
				controlSize = tokens.control.sm,
				variant = "ghost",
				selected = active,
				tooltip = T(tab.key),
				onClick = function()
					if S.tab == id and S.screen == "board" then
						return
					end
					S.tab = id
					S.screen = "board"
					S.page = 1
					S.anim.t = if C.prefs.animations() then 0 else 1
					render()
				end,
			})
		end
		return ui.row({ height = tokens.panel.TABS_H, gap = tokens.space.xs, align = "center", paddingH = 4 }, buttons)
	end

	local function assigneeIndex(): number
		for index, value in ipairs(ASSIGNEE_OPTIONS) do
			if value == S.assignee then
				return index - 1
			end
		end
		return 0
	end

	local function labelOptions(): { string }
		local board = C.board()
		local options = selectors.label_options(board, T)
		local index = 0
		for position, name in ipairs(options) do
			if name == S.label then
				index = position - 1
			end
		end
		-- Cambiar de repo cambia el set de labels: el filtro viejo deja la columna vacía.
		if index == 0 and S.label ~= "all" then
			S.label = "all"
		end
		return options
	end

	local function toolbar(): any
		local board = C.board()
		local options = labelOptions()
		local labelIndex = 0
		for index, name in ipairs(options) do
			if name == S.label then
				labelIndex = index - 1
			end
		end
		local inner = size.innerWidth(S.mode)
		local fixed = tokens.width.filter * 2 + tokens.width.stale + tokens.width.counter + 28 + tokens.space.md * 5 + 4
		local searchWidth = math.max(tokens.width.search_min, inner - fixed)
		return ui.row({ height = tokens.panel.TOOLBAR_H, gap = tokens.space.md, align = "center", paddingH = 2 }, {
			ui.input({
				key = "kanban-search",
				value = S.search,
				placeholder = T("panel.search"),
				controlSize = tokens.control.sm,
				width = searchWidth,
				onChange = function(value: any)
					S.search = tostring(value or "")
					S.page = 1
					render()
				end,
			}),
			ui.select({
				key = "kanban-assignee",
				options = { T("filter.all"), T("filter.assigned_to_me"), T("filter.unassigned") },
				selectedIndex = assigneeIndex(),
				controlSize = tokens.control.sm,
				width = tokens.width.filter,
				onChange = function(index: any)
					S.assignee = ASSIGNEE_OPTIONS[(tonumber(index) or 0) + 1] or "all"
					S.page = 1
					render()
				end,
			}),
			ui.select({
				key = "kanban-label",
				options = options,
				selectedIndex = labelIndex,
				controlSize = tokens.control.sm,
				width = tokens.width.filter,
				onChange = function(index: any)
					S.label = options[(tonumber(index) or 0) + 1] or "all"
					if S.label == T("filter.all") then
						S.label = "all"
					end
					S.page = 1
					render()
				end,
			}),
			ui.button({
				key = "kanban-stale",
				text = T("filter.stale"),
				controlSize = tokens.control.sm,
				variant = "ghost",
				selected = S.staleOnly,
				width = tokens.width.stale,
				onClick = function()
					S.staleOnly = not S.staleOnly
					render()
				end,
			}),
			ui.column({ width = tokens.width.counter, align = "end" }, {
				ui.label({
					text = T("board.counter", {
						shown = tostring(#selectors.filtered_cards(selectors.all_cards(board), C.ctx())),
						total = tostring(tonumber(board.total) or 0),
					}),
					fontSize = tokens.font.small,
					color = "on_surface_variant",
					maxLines = 1,
				}),
			}),
			ui.button({
				key = "kanban-create",
				glyph = "plus",
				controlSize = tokens.control.sm,
				variant = "primary",
				tooltip = T("panel.create_title"),
				onClick = function()
					S.screen = "create"
					S.form = { title = "", body = "", labels = tostring(tokens.cfg("create_default_labels", "")) }
					render()
				end,
			}),
		})
	end

	local function pageInfo(): (number, number, number, number)
		local count = #selectors.list(C.board().columns)
		local fit = size.columnsFit(size.innerWidth(S.mode), tokens.board.GAP, size.columnMin(S.mode), tokens.board.COL_MAX)
		local pages = math.max(1, math.ceil(count / fit))
		local page = math.clamp(tonumber(S.page) or 1, 1, pages)
		S.page = page
		return count, fit, page, pages
	end

	local function pagerVisible(): boolean
		local count, fit = pageInfo()
		return count > fit
	end

	local function pager(): any
		local count, fit, page, pages = pageInfo()
		local from = (page - 1) * fit + 1
		local to = math.min(count, page * fit)
		return ui.row({ height = tokens.panel.PAGER_H, gap = tokens.space.sm, align = "center", paddingH = 2 }, {
			ui.button({
				key = "pager-prev",
				glyph = "chevron-left",
				controlSize = tokens.control.sm,
				variant = "ghost",
				enabled = page > 1,
				tooltip = T("board.pager_prev"),
				onClick = function()
					S.page = math.max(1, page - 1)
					render()
				end,
			}),
			ui.label({
				text = T("board.pager", { from = tostring(from), to = tostring(to), total = tostring(count) }),
				fontSize = tokens.font.small,
				color = "on_surface_variant",
				maxLines = 1,
			}),
			ui.button({
				key = "pager-next",
				glyph = "chevron-right",
				controlSize = tokens.control.sm,
				variant = "ghost",
				enabled = page < pages,
				tooltip = T("board.pager_next"),
				onClick = function()
					S.page = math.min(pages, page + 1)
					render()
				end,
			}),
		})
	end

	local function footer(): any
		local board = C.board()
		local st = C.status()
		local shown = #selectors.filtered_cards(selectors.all_cards(board), C.ctx())
		local updated = ""
		if st.busy == true then
			updated = T("panel.refreshing")
		elseif (tonumber(st.at) or 0) > 0 then
			local iso = os.date("!%Y-%m-%dT%H:%M:%SZ", tonumber(st.at) or 0)
			updated = T("panel.updated", { when = format.display_time(iso, "relative") })
		end
		local ghKey = "footer.gh_checking"
		local ghColor = "on_surface_variant"
		if st.auth == "ok" then
			ghKey = "footer.gh_ok"
			ghColor = "primary"
		elseif st.auth == "auth_error" then
			ghKey = "footer.gh_no_session"
			ghColor = theme.warn()
		end
		local total = tonumber(board.total) or 0
		local cardsKey = if total == 1 then "footer.cards_one" else "footer.cards"
		return ui.row({ height = tokens.panel.FOOTER_H, gap = tokens.space.md, align = "center", paddingH = 4 }, {
			ui.label({
				text = T(cardsKey, {
					total = tostring(total),
					shown = tostring(shown),
				}),
				fontSize = tokens.font.small,
				color = "on_surface_variant",
				maxLines = 1,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.label({ text = updated, fontSize = tokens.font.small, color = "on_surface_variant", maxLines = 1 }),
			ui.spacer({ flexGrow = 1 }),
			ui.glyph({ name = "brand-github", size = tokens.icon.xs, color = ghColor }),
			ui.label({ text = T(ghKey), fontSize = tokens.font.small, color = ghColor, maxLines = 1 }),
			C.ui.chip("g", "on_surface_variant", "surface_container/0.70"),
		})
	end

	return {
		tabs = TABS,
		enabledTabs = enabledTabs,
		header = header,
		tabBar = tabBar,
		toolbar = toolbar,
		pager = pager,
		pagerVisible = pagerVisible,
		pageInfo = pageInfo,
		footer = footer,
	}
end

return M
