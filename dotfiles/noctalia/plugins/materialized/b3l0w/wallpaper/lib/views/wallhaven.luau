--!nonstrict
-- Barra de Wallhaven: pureza, categorías, paginador, orden, proporción y los
-- estados de carga/error. La consulta la ejecuta el service; acá sólo se
-- publican los cambios por `set_wallhaven`.

local M = {}

local SORTING = { "toplist", "date_added", "relevance", "random", "favorites", "views", "hot" }
local RATIOS = { "any", "landscape", "portrait", "16x9", "16x10", "21x9", "32x9", "48x9", "9x16", "10x16", "9x18", "1x1", "3x2", "4x3", "5x4" }
local MAX_VALUES = { 120, 600, 1200, 2400 }

local function sorting_labels(ctx: any): { string }
	return {
		ctx.tr("panel.wh_sort_top"),
		ctx.tr("panel.wh_sort_date"),
		ctx.tr("panel.wh_sort_relevance"),
		ctx.tr("panel.wh_sort_random"),
		ctx.tr("panel.wh_sort_favorites"),
		ctx.tr("panel.wh_sort_views"),
		ctx.tr("panel.wh_sort_hot"),
	}
end

local function ratio_labels(ctx: any): { string }
	return {
		ctx.tr("panel.wh_any"),
		ctx.tr("panel.wh_landscape"),
		ctx.tr("panel.wh_portrait"),
		"16:9", "16:10", "21:9", "32:9", "48:9", "9:16", "10:16", "9:18", "1:1", "3:2", "4:3", "5:4",
	}
end

local function index_of(list: { string }, value: any): number
	for index, entry in ipairs(list) do
		if entry == value then
			return index - 1
		end
	end
	return 0
end

-- La API acepta la palabra o el código de tres dígitos; el store publica la
-- palabra, los chips necesitan el código.
-- Un código de Wallhaven son TRES bits ("100", "010", "001", "111"…). Un
-- string de 3 caracteres cualquiera ("1bc", "999") no es un código: cae al
-- default en vez de publicarse al backend.
local function is_code(value: any): boolean
	return type(value) == "string" and string.match(value, "^[01][01][01]$") ~= nil
end

local function purity_code(value: any): string
	if value == "sfw" then
		return "100"
	end
	if value == "sketchy" then
		return "010"
	end
	if value == "nsfw" then
		return "001"
	end
	if is_code(value) then
		return value
	end
	return "100"
end

local function categories_code(value: any): string
	if value == "general" then
		return "100"
	end
	if value == "anime" then
		return "010"
	end
	if value == "people" then
		return "001"
	end
	if is_code(value) then
		return value
	end
	return "111"
end

local function digit(code: string, position: number): string
	return string.sub(code, position, position)
end

local function toggle_digit(code: string, position: number, fallback: string): string
	if #code ~= 3 then
		code = fallback
	end
	local digits = { string.sub(code, 1, 1), string.sub(code, 2, 2), string.sub(code, 3, 3) }
	digits[position] = if digits[position] == "1" then "0" else "1"
	local out = table.concat(digits)
	if out == "000" then
		return fallback
	end
	return out
end

local function chip(ctx: any, label: string, active: boolean, on_click: () -> ()): any
	return ui.button({
		text = label,
		variant = if active then "primary" else "outline",
		controlSize = "sm",
		onClick = on_click,
	})
end

local function chips_row(ctx: any): any
	local purity = purity_code(ctx.S.wh.purity)
	local categories = categories_code(ctx.S.wh.categories)
	local total_items = #(type(ctx.catalog.items) == "table" and ctx.catalog.items or {})
	local last = math.max(1, tonumber(ctx.S.wh.lastPage) or 1)
	local page = math.max(1, tonumber(ctx.S.wh.page) or 1)
	-- Sin resultados no hay 2/2: el paginador arranca y termina en 1/1.
	if total_items == 0 then
		page, last = 1, 1
	end
	page = math.min(page, last)
	local row: { any } = {
		chip(ctx, ctx.tr("panel.wh_purity_sfw"), digit(purity, 1) == "1", function()
			ctx.sendWallhaven({ purity = toggle_digit(purity, 1, "100") })
		end),
		chip(ctx, ctx.tr("panel.wh_purity_sketchy"), digit(purity, 2) == "1", function()
			ctx.sendWallhaven({ purity = toggle_digit(purity, 2, "100") })
		end),
		chip(ctx, ctx.tr("panel.wh_purity_nsfw"), digit(purity, 3) == "1", function()
			ctx.sendWallhaven({ purity = toggle_digit(purity, 3, "100") })
		end),
		ui.label({ text = "·", fontSize = ctx.tokens.font.small, color = ctx.theme.muted() }),
		chip(ctx, ctx.tr("panel.wh_cat_general"), digit(categories, 1) == "1", function()
			ctx.sendWallhaven({ categories = toggle_digit(categories, 1, "111") })
		end),
		chip(ctx, ctx.tr("panel.wh_cat_anime"), digit(categories, 2) == "1", function()
			ctx.sendWallhaven({ categories = toggle_digit(categories, 2, "111") })
		end),
		chip(ctx, ctx.tr("panel.wh_cat_people"), digit(categories, 3) == "1", function()
			ctx.sendWallhaven({ categories = toggle_digit(categories, 3, "111") })
		end),
		ui.spacer(),
		ui.button({
			glyph = "chevron-left",
			variant = "ghost",
			controlSize = "sm",
			tooltip = ctx.tr("panel.prev"),
			enabled = page > 1,
			onClick = function()
				if page > 1 then
					ctx.sendWallhaven({ page = page - 1 })
				end
			end,
		}),
	}
	if ctx.S.pageEdit then
		row[#row + 1] = ui.input({
			key = "page-jump",
			placeholder = tostring(page),
			width = 64,
			controlSize = "sm",
			onSubmit = function(value: any)
				local wanted = tonumber(tostring(value or ""))
				ctx.S.pageEdit = false
				if wanted and wanted >= 1 then
					ctx.sendWallhaven({ page = math.floor(wanted) })
				else
					ctx.render()
				end
			end,
		})
	else
		row[#row + 1] = ui.button({
			key = "page-label",
			text = tostring(page) .. "/" .. tostring(last),
			variant = "ghost",
			controlSize = "sm",
			tooltip = ctx.tr("panel.page_jump"),
			onClick = function()
				ctx.S.pageEdit = true
				ctx.render()
			end,
		})
	end
	row[#row + 1] = ui.button({
		glyph = "chevron-right",
		variant = "ghost",
		controlSize = "sm",
		tooltip = ctx.tr("panel.next"),
		enabled = page < last,
		onClick = function()
			ctx.sendWallhaven({ page = page + 1 })
		end,
	})
	-- Lote de páginas de la misma consulta: la API rota el seed, así que esto
	-- trae resultados nuevos sin repetir los ya vistos.
	if ctx.S.wh.hasMore == true then
		row[#row + 1] = ui.button({
			key = "wh-more",
			text = ctx.tr("panel.wh_more"),
			variant = "secondary",
			controlSize = "sm",
			onClick = function()
				ctx.loadMore()
			end,
		})
	end
	return ui.row({ gap = ctx.tokens.space.sm, align = "center" }, row)
end

local function controls_row(ctx: any): any
	local wh = ctx.S.wh
	local max_index = 2
	local current_max = math.floor(tonumber(ctx.store.wallhaven_max) or 1200)
	local max_labels: { string } = {}
	for index, value in ipairs(MAX_VALUES) do
		max_labels[index] = tostring(value)
		if value == current_max then
			max_index = index
		end
	end
	return ui.row({ gap = ctx.tokens.space.sm, align = "center" }, {
		ui.select({
			options = sorting_labels(ctx),
			selectedIndex = index_of(SORTING, wh.sorting),
			controlSize = "sm",
			width = 118,
			onChange = function(value: any)
				local index = tonumber(value)
				local picked = index and SORTING[index + 1]
				if picked then
					ctx.sendWallhaven({ sorting = picked })
				end
			end,
		}),
		chip(ctx, if wh.order == "asc" then ctx.tr("panel.wh_asc") else ctx.tr("panel.wh_desc"), false, function()
			ctx.sendWallhaven({ order = if wh.order == "asc" then "desc" else "asc" })
		end),
		ui.select({
			options = ratio_labels(ctx),
			selectedIndex = index_of(RATIOS, wh.ratios),
			controlSize = "sm",
			width = 104,
			onChange = function(value: any)
				local index = tonumber(value)
				local picked = index and RATIOS[index + 1]
				if picked then
					ctx.sendWallhaven({ ratios = picked })
				end
			end,
		}),
		ui.label({ text = ctx.tr("panel.wh_results"), fontSize = ctx.tokens.font.small, color = ctx.theme.muted(), maxLines = 1 }),
		ui.select({
			options = max_labels,
			selectedIndex = max_index - 1,
			controlSize = "sm",
			width = 96,
			onChange = function(value: any)
				local index = tonumber(value)
				local picked = index and MAX_VALUES[index + 1]
				if picked then
					ctx.send({ action = "set_wh_max", value = picked })
					ctx.render()
				end
			end,
		}),
	})
end

function M.bar(ctx: any): any
	ctx.syncWh()
	local children: { any } = { chips_row(ctx), controls_row(ctx) }
	local loading = ctx.store ~= nil and type(ctx.catalog.loading) == "boolean" and ctx.catalog.loading == true
	if ctx.status.wallhaven and ctx.status.wallhaven.loading == true then
		loading = true
	end
	if loading then
		children[#children + 1] = ctx.kit.banner(ctx.tr("panel.wh_loading"), "info")
	end
	-- Sólo el error de la fuente activa: `catalog.error` es el del workshop y
	-- con Wallhaven abierto mostraba un fallo que no tiene nada que ver.
	local error = ctx.status.wallhaven and ctx.status.wallhaven.error
	if type(error) == "string" and error ~= "" then
		children[#children + 1] = ctx.kit.banner(error, "error", {
			ui.button({
				glyph = "refresh",
				text = ctx.tr("panel.refresh"),
				variant = "outline",
				controlSize = "sm",
				onClick = ctx.refresh,
			}),
		})
	end
	return ui.column({
		gap = ctx.tokens.space.sm,
		padding = ctx.tokens.space.md,
		radius = ctx.tokens.radius.md,
		fill = ctx.theme.alpha("surface_container", 0.35),
	}, children)
end

M.purity_code = purity_code
M.categories_code = categories_code
M.toggle_digit = toggle_digit

return M
