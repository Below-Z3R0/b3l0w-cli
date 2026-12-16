--!nonstrict
-- Cromo de la pantalla: header (completo y compacto), toolbar, acciones del
-- header, opciones del header, nowPlaying, selector de salida, ciclo y vacío.
--
-- Todo recibe `ctx` (el mismo contrato que las vistas): acá no hay estado
-- propio ni se decide qué se dibuja. El estado, las teclas y el `render` viven
-- en `lib/screen.luau`.

local options = require("../views/options.luau")

local M = {}

-- Selector de salida: "*" aplica en cada monitor; el resto, sólo en uno.
function M.outputRow(ctx: any): any
	local names: { string } = { "*" }
	for _, entry in ipairs(noctalia.outputs() or {}) do
		names[#names + 1] = tostring(entry.name)
	end
	local index = 0
	for position, name in ipairs(names) do
		if name == (ctx.S.output or "*") then
			index = position - 1
		end
	end
	return ui.row({ align = "center", gap = ctx.tokens.space.sm }, {
		ui.label({ text = ctx.tr("panel.apply_on"), fontSize = ctx.tokens.font.body, color = ctx.theme.muted(), maxLines = 1 }),
		ui.select({
			options = names,
			selectedIndex = math.max(0, index),
			controlSize = "sm",
			width = 170,
			onChange = function(value: any)
				local picked = names[(tonumber(value) or 0) + 1]
				if picked then
					ctx.S.output = picked
					ctx.render()
				end
			end,
		}),
	})
end

-- Barra "reproduciendo ahora": sólo con ciclo activo, para no duplicar el Stop
-- del header cuando hay un wallpaper fijo.
function M.nowPlaying(ctx: any): any?
	local status = ctx.status
	local cycle = ctx.tbl(status.cycle)
	if status.running ~= true or cycle.active ~= true then
		return nil
	end
	local id = ctx.current
	local item = ctx.findItem(ctx.items, id)
	local title = if item then ctx.itemTitle(item) elseif type(status.title) == "string" then status.title else nil
	if title == nil then
		return nil
	end
	local row: { any } = {
		ui.glyph({ name = "movie", size = ctx.tokens.icon.md, color = ctx.theme.accent() }),
		ui.label({ text = title, fontSize = ctx.tokens.font.body, color = ctx.theme.text(), flexGrow = 1, maxLines = 1 }),
		ui.label({ text = tostring(status.output or ""), fontSize = ctx.tokens.font.small, color = ctx.theme.muted(), maxLines = 1 }),
	}
	if item then
		row[#row + 1] = ui.button({
			glyph = "settings",
			variant = "ghost",
			controlSize = "sm",
			tooltip = ctx.tr("panel.configure"),
			onClick = function()
				ctx.openOptions(item.id)
			end,
		})
	end
	return ui.row({
		gap = ctx.tokens.space.sm,
		align = "center",
		padding = ctx.tokens.space.md,
		radius = ctx.tokens.radius.md,
		fill = ctx.theme.alpha("surface_container", 0.35),
		border = ctx.theme.alpha("outline_variant", 0.30),
		borderWidth = 1,
	}, row)
end

-- ── header / footer ────────────────────────────────────────────────────

function M.iconButton(ctx: any, glyph: string, tooltip: string, onClick: () -> (), selected: boolean?): any
	return ui.button({
		glyph = glyph,
		variant = "ghost",
		controlSize = "sm",
		tooltip = tooltip,
		selected = selected == true,
		onClick = onClick,
	})
end

local SOURCES = { "engine", "images", "videos", "wallhaven" }
local SOURCE_KEYS = { "panel.source_engine", "panel.source_images", "panel.source_videos", "panel.source_wallhaven" }

function M.sourceSelect(ctx: any): any
	local labels: { string } = {}
	local selected = 0
	local current = ctx.activeSource()
	for index, value in ipairs(SOURCES) do
		labels[index] = ctx.tr(SOURCE_KEYS[index])
		if value == current then
			selected = index - 1
		end
	end
	return ui.select({
		options = labels,
		selectedIndex = selected,
		controlSize = "sm",
		width = 168,
		onChange = function(value: any)
			local index = tonumber(value)
			local target = index and SOURCES[index + 1]
			if target and target ~= ctx.activeSource() then
				ctx.setSource(target)
			end
		end,
	})
end

function M.searchInput(ctx: any): any?
	local source = ctx.activeSource()
	if source == "wallhaven" then
		return ui.input({
			key = "search-input",
			value = ctx.S.whQuery ~= "" and ctx.S.whQuery or ctx.S.wh.query,
			placeholder = ctx.tr("panel.search"),
			controlSize = "sm",
			width = 320,
			onChange = function(value: any)
				ctx.S.whQuery = tostring(value or "")
				ctx.S.searchDirty = true
			end,
			onSubmit = function(value: any)
				ctx.S.whQuery = tostring(value or "")
				ctx.S.searchDirty = false
				ctx.sendWallhaven({ query = ctx.S.whQuery })
			end,
		})
	end
	if ctx.viewMode() == "grid" then
		return ui.input({
			key = "search-input",
			value = ctx.S.search,
			placeholder = ctx.tr("panel.search"),
			controlSize = "sm",
			width = 320,
			onChange = function(value: any)
				ctx.S.search = tostring(value or "")
				ctx.S.searchDirty = true
				ctx.S.focus, ctx.S.focusFrom, ctx.S.focusTo, ctx.S.focusT = 0, 0, 0, 1
				ctx.resetGrid()
				ctx.render()
			end,
			onSubmit = function(value: any)
				ctx.S.search = tostring(value or "")
				ctx.focusTo(0)
			end,
		})
	end
	return nil
end

function M.toolbar(ctx: any): any
	local left: { any } = { M.sourceSelect(ctx) }
	local text = ctx.tr("panel.toggle_view")
	local mode = ctx.viewMode()
	left[#left + 1] = ui.button({
		glyph = if mode == "carousel" then "layout-grid" else "layout-list",
		text = if ctx.viewFlag("view_label") then ctx.tr(if mode == "carousel" then "panel.view_carousel" else "panel.view_grid") else nil,
		variant = "ghost",
		controlSize = "sm",
		tooltip = text,
		onClick = function()
			ctx.setView(if mode == "carousel" then "grid" else "carousel")
		end,
	})
	local input = M.searchInput(ctx)
	if input then
		table.insert(left, input)
	end
	if ctx.activeSource() == "wallhaven" then
		left[#left + 1] = M.iconButton(ctx, "search", ctx.tr("panel.search_go"), function()
			ctx.sendWallhaven({ query = ctx.S.whQuery ~= "" and ctx.S.whQuery or ctx.S.wh.query })
		end)
	end
	if ctx.viewFlag("apply_on") and not (ctx.layoutFor(mode).layout == "minimal") then
		left[#left + 1] = M.outputRow(ctx)
	end
	return ui.row({ gap = ctx.tokens.space.sm, align = "center" }, left)
end

function M.headerActions(ctx: any): { any }
	local list: { any } = {
		M.iconButton(ctx, "refresh", ctx.tr("panel.refresh"), ctx.refresh),
		M.iconButton(ctx, "star", ctx.tr("panel.only_favorites"), function()
			ctx.S.onlyFav = not ctx.S.onlyFav
			ctx.S.focus, ctx.S.focusFrom, ctx.S.focusTo, ctx.S.focusT = 0, 0, 0, 1
			ctx.resetGrid()
			ctx.render()
		end, ctx.S.onlyFav),
		M.iconButton(ctx, "checks", ctx.tr("panel.select_multiple_tooltip"), function()
			ctx.S.selecting = not ctx.S.selecting
			ctx.render()
		end, ctx.S.selecting),
	}
	if ctx.activeSource() == "engine" then
		list[#list + 1] = M.iconButton(ctx, "gauge", ctx.tr("panel.diagnostics"), function()
			ctx.openOptions("gpu")
		end)
	end
	local applied_id = ctx.currentId()
	if applied_id then
		list[#list + 1] = M.iconButton(ctx, if ctx.isFavorite(applied_id) then "star-filled" else "star", ctx.tr("panel.favorite"), function()
			ctx.send({ action = "favorite", id = applied_id })
		end, ctx.isFavorite(applied_id))
	end
	list[#list + 1] = M.iconButton(ctx, "settings", ctx.tr("panel.settings"), function()
		ctx.openOptions(nil)
	end)
	local status = ctx.statusTable()
	local running = status.running == true
	local paused = status.paused == true
	if running then
		list[#list + 1] = ui.button({
			glyph = if paused then "player-play" else "player-pause",
			text = ctx.tr(if paused then "panel.resume" else "panel.pause"),
			variant = "ghost",
			controlSize = "sm",
			onClick = function()
				ctx.send({ action = if paused then "resume" else "pause" })
			end,
		})
		list[#list + 1] = ui.button({
			glyph = "player-stop",
			text = ctx.tr("panel.stop"),
			variant = "ghost",
			controlSize = "sm",
			tooltip = ctx.tr("panel.stop_tooltip"),
			onClick = function()
				ctx.send({ action = "stop" })
			end,
		})
	end
	return list
end

-- Minimal sin `show_header`: una sola fila con la fuente, el toolbar y los
-- iconos. Sin título ni subtítulo — eso es lo que hace que el panel sea chico.
function M.compactHeader(ctx: any): any
	return ui.row({ gap = ctx.tokens.space.sm, align = "center", justify = "space_between" }, {
		M.toolbar(ctx),
		ui.row({ gap = ctx.tokens.space.xs, align = "center" }, M.headerActions(ctx)),
	})
end

function M.headerOptions(ctx: any): any
	local item = ctx.findItem(ctx.catalogItems(), ctx.S.optionsId)
	local title = if ctx.S.optionsId == "gpu" then ctx.tr("gpu.title") elseif item then ctx.tr("panel.configure") else ctx.tr("panel.defaults")
	local list: { any } = {
		ui.button({
			glyph = "arrow-left",
			variant = "ghost",
			controlSize = "sm",
			tooltip = ctx.tr("panel.back"),
			onClick = ctx.closeOptions,
		}),
	}
	list[#list + 1] = ui.label({
		text = title,
		fontSize = ctx.tokens.font.title,
		fontWeight = "bold",
		color = ctx.theme.text(),
		flexGrow = 1,
		maxLines = 1,
	})
	list[#list + 1] = ui.button({
		glyph = "check",
		text = ctx.tr("engine.apply"),
		variant = "primary",
		controlSize = "sm",
		onClick = function()
			options.apply(ctx)
		end,
	})
	list[#list + 1] = ui.button({
		glyph = "restore",
		text = ctx.tr("engine.reset"),
		variant = "ghost",
		controlSize = "sm",
		onClick = function()
			ctx.S.draft = {}
			ctx.S.cleared = {}
			ctx.render()
		end,
	})
	if type(ctx.S.optionsId) == "string" and ctx.S.optionsId ~= "gpu" then
		list[#list + 1] = ui.button({
			glyph = "trash",
			text = ctx.tr("engine.clear_overrides"),
			variant = "ghost",
			controlSize = "sm",
			onClick = function()
				ctx.S.draft = {}
				ctx.S.cleared = {}
				local payload: any = { action = "set_options", engine = {}, clear_overrides = true, id = ctx.S.optionsId }
				ctx.send(payload)
				ctx.render()
			end,
		})
	end
	local close = ctx.kit.closeAction(ctx.tr("screen.close"))
	if close ~= nil then
		list[#list + 1] = close
	end
	return ui.row({ gap = ctx.tokens.space.xs, align = "center" }, list)
end

-- ── ciclo ──────────────────────────────────────────────────────────────

function M.minutesControl(ctx: any): any
	return ui.row({ align = "center", gap = ctx.tokens.space.sm }, {
		ui.slider({
			min = 1,
			max = 120,
			step = 1,
			value = ctx.S.minutes,
			width = 200,
			onChange = function(value: any)
				local picked = tonumber(value)
				if picked then
					ctx.S.minutes = math.max(1, math.min(120, math.floor(picked + 0.5)))
				end
			end,
			onDragEnd = function()
				ctx.render()
			end,
		}),
		ui.label({ text = tostring(ctx.S.minutes) .. " " .. ctx.tr("panel.minutes"), fontSize = ctx.tokens.font.small, color = ctx.theme.muted(), maxWidth = 60 }),
	})
end

function M.orderControl(ctx: any): any
	return ui.select({
		options = { ctx.tr("panel.order_sequential"), ctx.tr("panel.order_random") },
		selectedIndex = if ctx.S.order == "random" then 1 else 0,
		controlSize = "sm",
		onChange = function(index: any)
			ctx.S.order = if (math.floor(tonumber(index) or 0) == 1) then "random" else "sequential"
			ctx.render()
		end,
	})
end

function M.cycleBar(ctx: any): any
	local cycle = ctx.tbl(ctx.statusTable().cycle)
	local running = cycle.active == true
	local count = tonumber(cycle.count) or #ctx.S.selected
	local summary = if running
		then ctx.tr("panel.cycle_running", { count = tostring(count), minutes = tostring(ctx.S.minutes) })
		else ctx.tr("panel.selected_count", { count = tostring(#ctx.S.selected) })
	local body: { any } = {
		ui.label({ text = summary, fontSize = ctx.tokens.font.body, color = ctx.theme.text(), flexGrow = 1, maxLines = 1 }),
		ui.label({ text = ctx.tr("panel.every"), fontSize = ctx.tokens.font.body, color = ctx.theme.muted() }),
		M.minutesControl(ctx),
		M.orderControl(ctx),
	}
	body[#body + 1] = ui.button({
		text = if running then ctx.tr("panel.cycle_stop") else ctx.tr("panel.cycle_start"),
		glyph = if running then "player-stop" else "player-play",
		variant = if running then "ghost" else "primary",
		controlSize = "sm",
		onClick = function()
			if running then
				ctx.send({ action = "cycle_stop" })
				return
			end
			if #ctx.S.selected == 0 then
				noctalia.notifyError(ctx.tr("panel.cycle_needs_selection"))
				return
			end
			ctx.send({ action = "cycle_start", ids = ctx.S.selected, minutes = ctx.S.minutes, order = ctx.S.order })
		end,
	})
	return ui.row({
		gap = ctx.tokens.space.md,
		align = "center",
		padding = ctx.tokens.space.md,
		radius = ctx.tokens.radius.md,
		fill = ctx.theme.alpha("surface_container", 0.45),
		border = if running then ctx.theme.alpha("primary", 0.55) else ctx.theme.alpha("outline_variant", 0.35),
		borderWidth = 1,
	}, body)
end

-- Copia del vacío por fuente: "no hay fondos del workshop" no dice nada con
-- Wallhaven abierto, y "no hay resultados" no aplica a una carpeta local.
local EMPTY_KEYS: { [string]: string } = {
	engine = "panel.no_wallpapers",
	wallhaven = "panel.no_wallhaven",
	images = "panel.no_images",
	videos = "panel.no_videos",
}

function M.emptyState(ctx: any): any
	-- Sin catálogo legible (items no es tabla) el mensaje es de fallo, no de
	-- "no hay nada". `loading`/`error` se resuelven ANTES de llegar acá.
	local sin_catalogo = type(ctx.catalogTable().items) ~= "table"
	local message = if sin_catalogo
		then ctx.tr("panel.list_failed")
		else ctx.tr(EMPTY_KEYS[ctx.activeSource()] or "panel.no_wallpapers")
	-- 180 y no 420: el vacío no tiene por qué reservar el alto de una grilla
	-- llena; el panel ya no crece al máximo cuando no hay nada que mostrar.
	return ui.column({ align = "center", justify = "center", gap = ctx.tokens.space.md, height = ctx.tokens.layout.empty }, {
		ui.glyph({ name = "photo", size = 28, color = ctx.theme.muted() }),
		ui.label({ text = message, fontSize = ctx.tokens.font.label, color = ctx.theme.muted(), maxLines = 2, textAlign = "center" }),
		ui.button({
			glyph = "refresh",
			text = ctx.tr("panel.refresh"),
			variant = "outline",
			controlSize = "sm",
			onClick = ctx.refresh,
		}),
	})
end

return M
