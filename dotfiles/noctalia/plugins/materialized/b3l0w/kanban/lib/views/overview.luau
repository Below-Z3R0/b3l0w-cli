--!nonstrict
-- Dashboard: perfil, métricas y heatmap de contribuciones.

local M = {}

function M.build(C: any): any
	local tokens, selectors = C.tokens, C.selectors
	local size = C.panelSize
	local prefs = C.prefs
	local T, S, send = C.tr, C.S, C.send

	local function palette(name: string): { string }
		local value = tokens.heat[name]
		if type(value) == "table" and value[1] ~= nil then
			return value
		end
		return tokens.heat.noctalia
	end

	local function heatColor(level: number): string
		local mode = tokens.cfg("heatmap_color_mode", "noctalia")
		if mode == "custom" then
			local custom = tostring(prefs.get("heatmap_custom_level_" .. tostring(level), "") or "")
			if string.match(custom, "^#%x%x%x%x%x%x$") then
				return custom
			end
			return tokens.heat.noctalia[level + 1]
		end
		return palette(mode)[level + 1]
	end

	local function heatLevel(count: number, maxCount: number, levels: number): number
		if count <= 0 then
			return 0
		end
		local scaled = math.ceil(count * levels / math.max(1, maxCount))
		return math.clamp(scaled, 1, levels - 1)
	end

	local function heatmap(): any
		local calendar = C.feed().calendar
		if type(calendar) ~= "table" or type(calendar.weeks) ~= "table" then
			return ui.column({ padding = tokens.space.xxl, align = "center" }, {
				ui.label({ text = T("status.preparing_calendar"), fontSize = tokens.font.small, color = "on_surface_variant" }),
			})
		end
		local cell = tokens.int("heatmap_cell_size", 13, 8, 16)
		local gap = tokens.int("heatmap_cell_gap", 1, 1, 4)
		local radius = tokens.int("heatmap_cell_radius", 2, 0, 4)
		local levels = if tokens.cfg("heatmap_levels", "5") == "4" then 4 else 5
		local weeks = selectors.list(calendar.weeks)
		local maxCount = 1
		for _, week in ipairs(weeks) do
			for _, day in ipairs(selectors.list(week)) do
				maxCount = math.max(maxCount, tonumber(day.count) or 0)
			end
		end
		local gutter = if tokens.bool("heatmap_show_weekdays", true) then 30 else 0
		local fit = size.heatmapFit(size.innerWidth(S.mode), gutter, cell, gap)
		local start = math.max(1, #weeks - fit + 1)
		local columns = {}
		local monthLabel = ""
		for index = start, #weeks do
			local week = selectors.list(weeks[index])
			local cells = {}
			local weekMonth = ""
			for dayIndex, day in ipairs(week) do
				local count = tonumber(day.count) or 0
				local level = heatLevel(count, maxCount, levels)
				if dayIndex == 1 and type(day.date) == "string" then
					weekMonth = string.sub(day.date, 6, 7)
				end
				cells[#cells + 1] = ui.box({
					width = cell,
					height = cell,
					radius = radius,
					fill = heatColor(level),
					opacity = if level == 0 then 0.40 else 1,
					border = if level == 0 and tokens.cfg("heatmap_empty_style", "background") == "outline" then "primary/0.45" else "primary/0.18",
					borderWidth = 1,
					tooltip = tostring(day.date or "") .. " · " .. tostring(count),
				})
			end
			local children = {}
			if tokens.bool("heatmap_show_months", true) then
				children[#children + 1] = ui.label({ text = if weekMonth ~= monthLabel then weekMonth else "", fontSize = tokens.font.micro, color = "on_surface_variant" })
				monthLabel = weekMonth
			end
			children[#children + 1] = ui.column({ align = "stretch", key = "week-" .. tostring(index), gap = gap }, cells)
			columns[#columns + 1] = ui.column({ gap = 2, align = "start" }, children)
		end
		local legend = { ui.label({ text = T("heatmap.less"), fontSize = tokens.font.micro, color = "on_surface_variant" }) }
		for level = 1, levels do
			legend[#legend + 1] = ui.box({ width = tokens.heat.LEGEND_CELL, height = tokens.heat.LEGEND_CELL, radius = radius, fill = heatColor(level - 1), opacity = if level == 1 then 0.40 else 1 })
		end
		legend[#legend + 1] = ui.label({ text = T("heatmap.more"), fontSize = tokens.font.micro, color = "on_surface_variant" })
		local footer = {}
		if tokens.bool("heatmap_show_total", true) then
			footer[#footer + 1] = ui.label({
				text = T("heatmap.total", { count = tostring(tonumber(calendar.total) or 0) }),
				fontSize = tokens.font.micro,
				color = "on_surface_variant",
			})
		end
		if tokens.bool("heatmap_show_legend", true) then
			footer[#footer + 1] = ui.spacer({ flexGrow = 1 })
			footer[#footer + 1] = ui.row({ gap = tokens.space.xs, align = "center" }, legend)
		end
		return ui.column({ align = "stretch", gap = tokens.space.sm, padding = tokens.pad(), radius = tokens.radiusFor(), fill = "surface/0.20" }, {
			ui.row({ gap = gap, align = "end" }, columns),
			ui.row({ gap = tokens.space.sm, align = "center" }, footer),
		})
	end

	local function renderOverview(): any
		-- `viewer` es un objeto, no una lista: un {} es "sin respuesta", no "sin sesión".
		local viewerRaw = C.meta().viewer
		local viewer = if type(viewerRaw) == "table" then viewerRaw else {}
		local calendar = C.feed().calendar
		local total = type(calendar) == "table" and tonumber(calendar.total) or 0
		local avatarSize, avatarRadius = tokens.avatarGeometry(tokens.avatar.base)
		local avatarNode = ui.glyph({ name = "user", size = tokens.fontScale(tokens.icon.xl), color = "on_surface_variant" })
		if type(viewer.avatarPath) == "string" and viewer.avatarPath ~= "" then
			avatarNode = ui.image({
				path = viewer.avatarPath,
				width = avatarSize,
				height = avatarSize,
				radius = avatarRadius,
				fit = "cover",
			})
		end
		local inner = size.innerWidth(S.mode)
		local pad = tokens.pad()
		local profileW = tokens.width.profile
		local metricW = math.floor((inner - pad * 2 - avatarSize - profileW - pad * 2 - tokens.space.md * 3) / 4)
		local statsLayout = tokens.cfg("overview_stats_layout", "columns4")
		local function stats(): any
			if statsLayout == "grid" then
				local half = math.floor((inner - pad * 2 - avatarSize - profileW - pad * 2 - tokens.space.md) / 2)
				return ui.column({ key = "overview-stats-grid", gap = tokens.space.sm, align = "stretch" }, {
					ui.row({ gap = tokens.space.md, align = "center" }, {
						C.ui.metric(T("profile.followers"), viewer.followers, "users", half),
						C.ui.metric(T("profile.following"), viewer.following, "user-plus", half),
					}),
					ui.row({ gap = tokens.space.md, align = "center" }, {
						C.ui.metric(T("profile.repositories"), viewer.public_repos, "folder-code", half),
						C.ui.metric(T("profile.contributions"), total, "chart-dots", half),
					}),
				})
			end
			if statsLayout == "compact" then
				return ui.row({ key = "overview-stats-compact", gap = tokens.space.xs, align = "center" }, {
					C.ui.metric(T("profile.followers"), viewer.followers, "users", metricW, true),
					C.ui.metric(T("profile.following"), viewer.following, "user-plus", metricW, true),
					C.ui.metric(T("profile.repositories"), viewer.public_repos, "folder-code", metricW, true),
					C.ui.metric(T("profile.contributions"), total, "chart-dots", metricW, true),
				})
			end
			return ui.row({ key = "overview-stats-row", gap = tokens.space.md, align = "center" }, {
				C.ui.metric(T("profile.followers"), viewer.followers, "users", metricW),
				C.ui.metric(T("profile.following"), viewer.following, "user-plus", metricW),
				C.ui.metric(T("profile.repositories"), viewer.public_repos, "folder-code", metricW),
				C.ui.metric(T("profile.contributions"), total, "chart-dots", metricW),
			})
		end
		local profile = ui.row({
			gap = pad,
			padding = pad,
			radius = tokens.radiusFor(),
			fill = tokens.cardFill(),
			align = "center",
			onClick = function()
				send({ action = "open", url = tostring(viewer.html_url or "") })
			end,
		}, {
			ui.column({
				width = avatarSize,
				height = avatarSize,
				radius = avatarRadius,
				fill = "primary/0.14",
				align = "center",
				justify = "center",
				border = "primary",
				borderWidth = 2,
			}, {
				avatarNode,
			}),
			ui.column({ align = "stretch", width = profileW, gap = 2 }, {
				ui.label({ text = tostring(viewer.name or viewer.login or T("panel.not_signed")), fontSize = tokens.fontScale(tokens.font.title), fontWeight = "bold", maxLines = 1 }),
				ui.label({ text = if tostring(viewer.login or "") ~= "" then "@" .. tostring(viewer.login) else "", fontSize = tokens.fontScale(tokens.font.body), color = "primary", maxLines = 1 }),
				ui.label({
					text = tostring(viewer.bio or ""),
					fontSize = tokens.fontScale(tokens.font.micro),
					color = "on_surface_variant",
					maxLines = tokens.secondaryLines(),
					visible = tokens.showSecondary() and tostring(viewer.bio or "") ~= "",
				}),
			}),
			stats(),
		})
		local content = {
			profile,
			ui.label({ text = T("panel.contributions"), fontSize = tokens.fontScale(tokens.font.label), fontWeight = "semibold" }),
			heatmap(),
		}
		if statsLayout == "grid" then
			return ui.scroll({ width = inner, height = C.bodyH(), key = "overview-scroll", gap = tokens.space.lg, align = "stretch" }, content)
		end
		return ui.column({ height = C.bodyH(), gap = tokens.space.lg, align = "stretch" }, content)
	end

	return { render = renderOverview }
end

return M
