--!nonstrict
-- Dashboard: repositorios en lista o grilla de dos columnas calculadas.

local M = {}

function M.build(C: any): any
	local tokens, selectors = C.tokens, C.selectors
	local size, format = C.panelSize, C.format
	local T, S, render, send = C.tr, C.S, C.render, C.send

	local function languageName(repo: any): string
		local value = repo.primaryLanguage
		if type(value) == "table" then
			return tostring(value.name or "")
		end
		return tostring(value or "")
	end

	local function repoCard(repo: any, width: number, index: number): any
		local key = "repo-card-" .. tostring(repo.nameWithOwner or index)
		local border, borderWidth = tokens.cardBorder(S.hovered == key, false)
		local meta = {
			ui.glyph({ name = "folder-code", size = tokens.icon.md, color = tokens.iconColor(false) }),
			ui.label({ text = format.ellipsis(repo.nameWithOwner, 34), fontSize = tokens.font.label, fontWeight = "semibold", maxLines = 1 }),
			ui.spacer({ flexGrow = 1 }),
			ui.label({ text = T("panel.private"), fontSize = tokens.font.small, color = "on_surface_variant", visible = repo.isPrivate == true }),
		}
		local stats = {}
		local language = languageName(repo)
		-- `repositories_show_language` / `repositories_show_stats`: cada chip
		-- se dibuja sólo si el setting lo pide y el dato vino.
		if tokens.bool("repositories_show_language", true) and language ~= "" then
			stats[#stats + 1] = C.ui.chip(language, "on_surface_variant", "surface_container/0.70")
		end
		if tokens.bool("repositories_show_stats", true) and tonumber(repo.stargazerCount) ~= nil then
			stats[#stats + 1] = C.ui.chip("★ " .. tostring(repo.stargazerCount), "on_surface_variant", "surface_container/0.70")
		end
		if tokens.bool("repositories_show_stats", true) and tonumber(repo.forkCount) ~= nil then
			stats[#stats + 1] = C.ui.chip("⑂ " .. tostring(repo.forkCount), "on_surface_variant", "surface_container/0.70")
		end
		local children = {
			ui.row({ gap = tokens.space.sm, align = "center" }, meta),
			ui.label({
				text = T("panel.updated", { when = format.display_time(tostring(repo.updatedAt or ""), tokens.timeFormat()) }),
				fontSize = tokens.font.small,
				color = "on_surface_variant",
				maxLines = 1,
			}),
		}
		if #stats > 0 then
			children[#children + 1] = ui.row({ gap = tokens.space.xs, align = "center" }, stats)
		end
		children[#children + 1] = ui.row({ gap = tokens.space.sm, align = "center" }, {
			ui.button({
				key = "repo-pick-" .. tostring(repo.nameWithOwner or index),
				text = T("panel.select"),
				controlSize = tokens.control.sm,
				variant = if tostring(repo.nameWithOwner or "") == tostring(C.status().repo or "") then "secondary" else "outline",
				onClick = function()
					send({ action = "set_repo", repo = tostring(repo.nameWithOwner or "") })
					S.tab = "board"
					S.screen = "board"
					render()
				end,
			}),
		})
		return ui.column({
			align = "stretch",
			key = key,
			width = width,
			gap = tokens.space.xs,
			padding = tokens.pad(),
			radius = tokens.radiusFor(),
			fill = tokens.hoverFill(S.hovered == key, false),
			border = border,
			borderWidth = borderWidth,
			onClick = function()
				send({ action = "open", url = "https://github.com/" .. tostring(repo.nameWithOwner or "") })
			end,
			onHover = C.ui.cardHover(key, S, render),
		}, children)
	end

	local function renderRepositories(): any
		local repos = selectors.list(C.meta().repos)
		local inner = size.innerWidth(S.mode)
		local grid = tokens.cfg("repositories_layout", "list") == "grid"
		local perRow = if grid then 2 else 1
		local cardW = math.floor((inner - tokens.board.GAP * (perRow - 1)) / perRow)
		-- La tarjeta de repo es otra geometría (no la fila de lista): su alto
		-- va aparte para no mezclarla con el pitch medido de F7.
		local rowsPerPage = math.max(1, math.floor((C.bodyH() - 20 - tokens.space.md - 34) / tokens.list.REPO_CARD_H))
		local perPage = rowsPerPage * perRow
		local from, to, pages, page = C.ui.pageBounds(#repos, perPage, S)
		local rows = {}
		local index = from
		while index <= to do
			local chunk = {}
			for offset = 0, perRow - 1 do
				local repo = repos[index + offset]
				if repo ~= nil then
					chunk[#chunk + 1] = repoCard(repo, cardW, index + offset)
				end
			end
			rows[#rows + 1] = ui.row({ key = "repo-row-" .. tostring(index), gap = tokens.board.GAP, align = "start" }, chunk)
			index += perRow
		end
		local children = {
			ui.label({ text = T("panel.repos_hint"), fontSize = tokens.font.small, color = "on_surface_variant", maxLines = 1 }),
		}
		local errorH = 0
		local reposError = C.ui.errorBanner(C.meta().reposError)
		if reposError ~= nil then
			children[#children + 1] = reposError
			errorH = 28 + tokens.space.md
		end
		local pager = C.ui.pager(from, to, #repos, pages, page, S, render)
		local pagerH = 0
		if pager ~= nil then
			children[#children + 1] = pager
			pagerH = 26 + tokens.space.md
		end
		local scrollH = math.max(tokens.board.MIN_VIEWPORT_H, C.bodyH() - 20 - tokens.space.md - errorH - pagerH)
		children[#children + 1] = C.ui.scrollList(rows, inner, scrollH)
		return ui.column({ align = "stretch", height = C.bodyH(), gap = tokens.space.md }, children)
	end

	return { render = renderRepositories }
end

return M
