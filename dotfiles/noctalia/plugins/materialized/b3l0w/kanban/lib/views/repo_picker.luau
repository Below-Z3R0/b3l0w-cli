--!nonstrict
-- Pantalla de selección de repositorio y proyecto, con búsqueda.

local M = {}

function M.build(C: any): any
	local theme, tokens, selectors = C.theme, C.tokens, C.selectors
	local size, format, anim = C.panelSize, C.format, C.anim
	local T, S, render, send = C.tr, C.S, C.render, C.send

	local function repoRow(repo: any, index: number, width: number, textW: number): any
		local key = "repo-" .. tostring(repo.nameWithOwner or index)
		local full = tostring(repo.nameWithOwner or "")
		local current = full == tostring(C.status().repo or "")
		local alpha = if S.anim.t < 1 then 0.85 + 0.15 * anim.stagger(index, anim.ease_out(S.anim.t), 0.03) else 1
		return ui.row({
			key = key,
			width = width,
			gap = tokens.space.lg,
			padding = tokens.pad(),
			radius = tokens.radiusFor(),
			fill = if current then "primary/0.14" else tokens.hoverFill(S.hovered == key, false),
			border = if current then "primary" else "outline_variant/0.6",
			borderWidth = 1,
			align = "center",
			opacity = alpha,
			onClick = function()
				send({ action = "set_repo", repo = full })
				S.screen = "board"
				render()
			end,
			onHover = C.ui.cardHover(key, S, render),
		}, {
			ui.glyph({ name = "folder-code", size = tokens.icon.md, color = tokens.iconColor(false) }),
			ui.column({ align = "stretch", width = textW, gap = 1 }, {
				ui.label({ text = full, fontSize = tokens.font.label, fontWeight = "semibold", maxLines = 1 }),
				ui.label({ text = format.display_time(tostring(repo.updatedAt or ""), tokens.timeFormat()), fontSize = tokens.font.small, color = "on_surface_variant", maxLines = 1 }),
			}),
			ui.label({ text = T("panel.private"), fontSize = tokens.font.small, color = "on_surface_variant", visible = repo.isPrivate == true }),
			ui.glyph({ name = if current then "check" else "chevron-right", size = tokens.icon.sm, color = "on_surface_variant" }),
		})
	end

	local function projectRow(project: any, index: number, width: number, textW: number): any
		local key = "project-" .. tostring(project.number or index)
		local number = tonumber(project.number) or 0
		local current = number == tonumber(C.status().project or 0)
		local alpha = if S.anim.t < 1 then 0.85 + 0.15 * anim.stagger(index, anim.ease_out(S.anim.t), 0.03) else 1
		return ui.row({
			key = key,
			width = width,
			gap = tokens.space.lg,
			padding = tokens.pad(),
			radius = tokens.radiusFor(),
			fill = if current then "primary/0.14" else tokens.hoverFill(S.hovered == key, false),
			border = if current then "primary" else "outline_variant/0.6",
			borderWidth = 1,
			align = "center",
			opacity = alpha,
			onClick = function()
				send({ action = "set_project", project = number, owner = tostring(project.owner or C.status().owner or "") })
				S.tab = "board"
				S.screen = "board"
				render()
			end,
			onHover = C.ui.cardHover(key, S, render),
		}, {
			ui.glyph({ name = "layout-kanban", size = tokens.icon.md, color = tokens.iconColor(false) }),
			ui.column({ align = "stretch", width = textW, gap = 1 }, {
				ui.label({ text = tostring(project.title or ""), fontSize = tokens.font.label, fontWeight = "semibold", maxLines = 1 }),
				ui.label({
					text = T("panel.project_meta", { number = tostring(number), items = tostring(project.items or 0) }),
					fontSize = tokens.font.small,
					color = "on_surface_variant",
					maxLines = 1,
				}),
			}),
			ui.glyph({ name = if current then "check" else "chevron-right", size = tokens.icon.sm, color = "on_surface_variant" }),
		})
	end

	local function renderRepoPicker(): any
		local data = C.meta()
		local st = C.status()
		local inner = size.innerWidth(S.mode)
		local textW = math.max(200, inner - tokens.pad() * 2 - tokens.icon.md - tokens.space.lg * 3 - 60 - tokens.icon.sm)
		local query = string.lower(tostring(S.repoQuery or ""))
		local repos = {}
		for _, repo in ipairs(selectors.list(data.repos)) do
			if query == "" or string.find(string.lower(tostring(repo.nameWithOwner or "")), query, 1, true) then
				repos[#repos + 1] = repo
			end
		end
		local projects = selectors.list(data.projects)
		local allRows = {}
		if #projects > 0 then
			allRows[#allRows + 1] = ui.label({ text = T("panel.projects"), fontSize = tokens.font.small, fontWeight = "semibold", color = "on_surface_variant" })
			for index, project in ipairs(projects) do
				allRows[#allRows + 1] = projectRow(project, index, inner, textW)
			end
		end
		allRows[#allRows + 1] = ui.label({ text = T("panel.repos"), fontSize = tokens.font.small, fontWeight = "semibold", color = "on_surface_variant" })
		if #repos == 0 then
			allRows[#allRows + 1] = ui.label({ text = T("status.no_repo"), fontSize = tokens.font.small, color = "on_surface_variant" })
		end
		for index, repo in ipairs(repos) do
			allRows[#allRows + 1] = repoRow(repo, index, inner, textW)
		end
		local children = {
			ui.row({ height = 32, gap = tokens.space.lg, align = "center" }, {
				ui.button({
					glyph = "arrow-left",
					controlSize = tokens.control.sm,
					variant = "ghost",
					tooltip = T("panel.board"),
					onClick = function()
						S.screen = "board"
						render()
					end,
				}),
				ui.label({ text = T("panel.pick_repo"), fontSize = tokens.font.title, fontWeight = "semibold" }),
				ui.spacer({ flexGrow = 1 }),
				ui.label({ text = T("panel.refreshing"), fontSize = tokens.font.small, color = theme.warn(), visible = st.busy == true }),
				ui.button({
					glyph = "refresh",
					controlSize = tokens.control.sm,
					variant = "ghost",
					tooltip = T("panel.refresh"),
					onClick = function() send({ action = "discover" }) end,
				}),
			}),
			ui.row({ height = 32, gap = tokens.space.md, align = "center" }, {
				ui.input({
					key = "repo-search",
					value = S.repoQuery,
					placeholder = T("panel.search"),
					controlSize = tokens.control.sm,
					width = inner - 8,
					onChange = function(value: any)
						S.repoQuery = tostring(value or "")
						render()
					end,
				}),
			}),
			ui.row({ height = 30, gap = tokens.space.md, align = "center" }, {
				ui.label({ text = T("panel.source"), fontSize = tokens.font.small, fontWeight = "semibold", color = "on_surface_variant" }),
				ui.button({
					text = T("panel.source_issues"),
					controlSize = tokens.control.sm,
					variant = "ghost",
					selected = st.source == "issues",
					onClick = function()
						send({ action = "set_source", source = "issues" })
						S.screen = "board"
						render()
					end,
				}),
				ui.button({
					text = T("panel.source_project"),
					controlSize = tokens.control.sm,
					variant = "ghost",
					selected = st.source == "project",
					onClick = function()
						send({ action = "set_source", source = "project" })
						S.screen = "board"
						render()
					end,
				}),
			}),
		}
		local errorH = 0
		if tostring(data.projectsError or "") ~= "" then
			children[#children + 1] = ui.row({ gap = tokens.space.md, align = "center", padding = tokens.space.md, radius = tokens.radius.md, fill = "tertiary/0.18" }, {
				ui.glyph({ name = "alert-triangle", size = tokens.icon.xs, color = theme.warn() }),
				ui.label({
					text = T("status.projects_scope", { error = tostring(data.projectsError) }),
					fontSize = tokens.font.small,
					color = "on_surface_variant",
					maxLines = 2,
				}),
			})
			errorH = 28 + tokens.space.md
		end
		local reposError = C.ui.errorBanner(data.reposError)
		if reposError ~= nil then
			children[#children + 1] = reposError
			errorH = errorH + 28 + tokens.space.md
		end
		local baseH = C.bodyH() - 32 - 32 - 30 - tokens.space.md * 3 - errorH
		local perPage = math.max(1, math.floor((baseH - 34) / 52))
		local from, to, pages, page = C.ui.pageBounds(#allRows, perPage, S)
		local rows = {}
		for index = from, to do
			if allRows[index] ~= nil then
				rows[#rows + 1] = allRows[index]
			end
		end
		local pager = C.ui.pager(from, to, #allRows, pages, page, S, render)
		local pagerH = 0
		if pager ~= nil then
			children[#children + 1] = pager
			pagerH = 26 + tokens.space.md
		end
		local scrollH = math.max(tokens.board.MIN_VIEWPORT_H, baseH - pagerH)
		children[#children + 1] = ui.scroll({
			width = inner,
			key = "repo-scroll",
			height = scrollH,
			gap = tokens.space.sm,
			align = "stretch",
		}, rows)
		return ui.column({ height = C.bodyH(), gap = tokens.space.md, align = "stretch" }, children)
	end

	return { render = renderRepoPicker }
end

return M
