--!nonstrict
-- Vista de Opciones: ajustes del engine (FIELDS), propiedades del wallpaper,
-- filtros de Wallhaven, disposición por modo, ajustes generales y diagnóstico
-- de GPU (bloqueados, medición y reporte).

local properties = require("./properties.luau")
local grid = require("./grid.luau")

local M = {}
-- Viewport del scroll de Opciones. El manifiesto da `max_height = 920` a los
-- paneles compactos; el chrome (header de la pestaña, footer y padding del
-- panel) se come ~132 px. Pedir 820 fijos hacía que el host recortara el final
-- de la lista: el viewport se calcula y nunca supera lo que queda.
local OPTIONS_MAX_H = 820
local PANEL_MAX_H = 920
local OPTIONS_CHROME_H = 132
local MINUTES = { min = 1, max = 120 }
local PANEL_MIN_W = 800
local PANEL_MAX_W = 1900
local PANEL_STEP = 100
local COLUMNS_MAX = 8

-- ── helpers de formulario ──────────────────────────────────────────────

local function section_card(ctx: any, title: string, group: string, rows: { any }): any
	-- Cerrado por defecto: sólo se abre lo que el usuario pidió o el bloque que
	-- la pantalla sembró abierto (`playback`/`gpu`). Un estado ausente es cerrado.
	local open = ctx.S.sections[group] == true
	local children: { any } = {
		ui.row({
			align = "center",
			gap = ctx.tokens.space.md,
			onClick = function()
				ctx.S.sections[group] = not open
				ctx.render()
			end,
		}, {
			ui.glyph({ name = if open then "chevron-down" else "chevron-right", size = ctx.tokens.icon.sm, color = ctx.theme.muted() }),
			ui.label({ text = title, fontSize = ctx.tokens.font.body, fontWeight = "bold", color = ctx.theme.muted(), flexGrow = 1, maxLines = 1 }),
			ui.label({ text = tostring(#rows), fontSize = ctx.tokens.font.micro, color = ctx.theme.dim(), maxLines = 1 }),
		}),
	}
	if open then
		for _, row in ipairs(rows) do
			children[#children + 1] = row
		end
	end
	return ui.column({
		gap = ctx.tokens.space.md,
		padding = ctx.tokens.space.md,
		radius = ctx.tokens.radius.lg,
		fill = ctx.theme.alpha("surface_container", 0.30),
		border = ctx.theme.alpha("outline_variant", 0.25),
		borderWidth = 1,
	}, children)
end

local function form_row(ctx: any, label: string, control: any, modified: boolean?): any
	return ui.row({ align = "center", gap = ctx.tokens.space.md }, {
		ui.glyph({ name = if modified then "circle-filled" else "circle", size = 7, color = if modified then ctx.theme.accent() else ctx.theme.dim() }),
		ui.label({ text = label, fontSize = ctx.tokens.font.body, color = ctx.theme.text(), flexGrow = 1, maxLines = 2 }),
		control,
	})
end

local function switch_row(ctx: any, label: string, description: string?, value: boolean, on_toggle: () -> ()): any
	local texts: { any } = {
		ui.label({ text = label, fontSize = ctx.tokens.font.body, color = ctx.theme.text(), maxLines = 1 }),
	}
	if description and description ~= "" then
		texts[#texts + 1] = ui.label({ text = description, fontSize = ctx.tokens.font.micro, color = ctx.theme.muted(), maxLines = 2 })
	end
	return ui.row({ align = "center", gap = ctx.tokens.space.md }, {
		ui.column({ gap = 2, flexGrow = 1 }, texts),
		ui.toggle({
			checked = value,
			onChange = function()
				on_toggle()
			end,
		}),
	})
end

-- ── engine ─────────────────────────────────────────────────────────────

local GROUPS = {
	{ key = "playback", fields = { "volume", "silent", "noautomute", "no_audio_processing" } },
	{ key = "image", fields = { "scaling", "clamp", "layer" } },
	-- El fps vive acá: es lo que más pesa en el iGPU y lo primero que se toca
	-- cuando el motor calienta. El default sale de `engine_fps`.
	{ key = "performance", fields = { "fps", "disable_particles", "disable_parallax" } },
	{ key = "input", fields = { "disable_mouse" } },
}

-- El bloque Avanzado va al final de la vista, después de Ajustes.
local ADVANCED = { key = "advanced", fields = { "no_fullscreen_pause", "fullscreen_pause_only_active" } }

local function inherited(ctx: any): any
	local merged: any = {}
	local store = ctx.store
	for key, value in pairs(type(store.defaults) == "table" and store.defaults or {}) do
		merged[key] = value
	end
	local id = ctx.S.optionsId
	if type(id) == "string" and id ~= "gpu" and type(store.overrides) == "table" then
		for key, value in pairs(type(store.overrides[id]) == "table" and store.overrides[id] or {}) do
			merged[key] = value
		end
	end
	return merged
end

local function current_value(ctx: any, base: any, key: string): (any, boolean)
	if ctx.S.cleared[key] == true then
		return nil, false
	end
	local mine = ctx.S.draft[key]
	if mine ~= nil then
		return mine, mine ~= base[key]
	end
	return base[key], false
end

local function number_row(ctx: any, field: any, base: any, with_unset: boolean): any
	local value, modified = current_value(ctx, base, field.key)
	local lo = tonumber(field.min) or 0
	local hi = tonumber(field.max) or 100
	local shown = math.floor(tonumber(value) or lo)
	local controls: { any } = {
		ui.slider({
			min = lo,
			max = hi,
			step = 1,
			value = shown,
			width = ctx.tokens.layout.slider,
			onChange = function(next: any)
				local picked = tonumber(next)
				if picked then
					ctx.S.draft[field.key] = math.floor(picked + 0.5)
					ctx.S.cleared[field.key] = nil
				end
			end,
			onDragEnd = function()
				ctx.render()
			end,
		}),
		ui.label({ text = tostring(shown), fontSize = ctx.tokens.font.small, color = ctx.theme.muted(), maxWidth = 48, textAlign = "end" }),
	}
	if with_unset then
		table.insert(controls, 1, ui.button({
			glyph = "x",
			variant = "ghost",
			controlSize = "sm",
			tooltip = ctx.tr("engine.inherit"),
			onClick = function()
				ctx.S.draft[field.key] = nil
				ctx.S.cleared[field.key] = true
				ctx.render()
			end,
		}))
	end
	return form_row(ctx, ctx.tr("engine." .. field.key), ui.row({ gap = ctx.tokens.space.sm, align = "center" }, controls), modified)
end

local function enum_row(ctx: any, field: any, base: any, with_unset: boolean): any
	local value, modified = current_value(ctx, base, field.key)
	local values = field.values or {}
	local labels: { string } = { ctx.tr(if with_unset then "engine.inherit" else "engine.unset") }
	local selected = 0
	for index, entry in ipairs(values) do
		labels[#labels + 1] = ctx.tr("engine." .. field.key .. "_" .. entry)
		if value == entry then
			selected = index
		end
	end
	return form_row(ctx, ctx.tr("engine." .. field.key), ui.select({
		options = labels,
		selectedIndex = selected,
		controlSize = "sm",
		width = ctx.tokens.layout.slider_sm,
		onChange = function(index: any)
			local position = math.floor(tonumber(index) or 0)
			if position == 0 then
				ctx.S.draft[field.key] = nil
				ctx.S.cleared[field.key] = true
			else
				ctx.S.draft[field.key] = values[position]
				ctx.S.cleared[field.key] = nil
			end
			ctx.render()
		end,
	}), modified)
end

local function bool_row(ctx: any, field: any, base: any): any
	local value, modified = current_value(ctx, base, field.key)
	local checked = value == true
	return form_row(ctx, ctx.tr("engine." .. field.key), ui.toggle({
		checked = checked,
		onChange = function()
			ctx.S.draft[field.key] = not checked
			ctx.S.cleared[field.key] = nil
			ctx.render()
		end,
	}), modified)
end

local function engine_card(ctx: any, group: any, base: any, with_unset: boolean): any?
	local rows: { any } = {}
	for _, field in ipairs(ctx.engine.FIELDS) do
		local wanted = false
		for _, key in ipairs(group.fields) do
			if key == field.key then
				wanted = true
			end
		end
		if wanted then
			if field.kind == "enum" then
				rows[#rows + 1] = enum_row(ctx, field, base, with_unset)
			elseif field.kind == "number" or field.kind == "int" then
				rows[#rows + 1] = number_row(ctx, field, base, with_unset)
			else
				rows[#rows + 1] = bool_row(ctx, field, base)
			end
		end
	end
	if #rows == 0 then
		return nil
	end
	if group.key == "performance" then
		-- La base del manifiesto (`engine_fps`) no se edita acá, pero el usuario
		-- tiene que saber de dónde sale el valor con el que arranca el motor.
		rows[#rows + 1] = ui.label({
			text = ctx.tr("settings.engine_fps.description"),
			fontSize = ctx.tokens.font.micro,
			color = ctx.theme.muted(),
			maxLines = 2,
		})
	end
	return section_card(ctx, ctx.tr("engine.section_" .. group.key), group.key, rows)
end

-- ── wallhaven ──────────────────────────────────────────────────────────

local SORTING = { "toplist", "date_added", "relevance", "random", "favorites", "views", "hot" }
local MAX_VALUES = { 120, 600, 1200, 2400 }

-- Alto real del scroll: lo que queda del panel después del chrome, con el
-- tope histórico de 820 como máximo. Pura para poder testearla sin host.
function M.viewport(available: number): number
	local height = (tonumber(available) or PANEL_MAX_H) - OPTIONS_CHROME_H
	return math.max(200, math.min(OPTIONS_MAX_H, height))
end

M.OPTIONS_MAX_H = OPTIONS_MAX_H
M.PANEL_MAX_H = PANEL_MAX_H
M.OPTIONS_CHROME_H = OPTIONS_CHROME_H

local function index_of(list: { any }, value: any): number
	for index, entry in ipairs(list) do
		if entry == value then
			return index - 1
		end
	end
	return 0
end

local function wallhaven_card(ctx: any): any
	local wh = ctx.S.wh
	local max_index = 2
	local max_labels: { string } = {}
	local current_max = math.floor(tonumber(ctx.store.wallhaven_max) or 1200)
	for index, value in ipairs(MAX_VALUES) do
		max_labels[index] = tostring(value)
		if value == current_max then
			max_index = index
		end
	end
	local purity_values = { "100", "010", "001" }
	local purity_labels = { ctx.tr("panel.wh_purity_sfw"), ctx.tr("panel.wh_purity_sketchy"), ctx.tr("panel.wh_purity_nsfw") }
	local category_values = { "111", "100", "010", "001" }
	local rows: { any } = {
		form_row(ctx, ctx.tr("panel.wh_sorting"), ui.select({
			options = {
				ctx.tr("panel.wh_sort_top"),
				ctx.tr("panel.wh_sort_date"),
				ctx.tr("panel.wh_sort_relevance"),
				ctx.tr("panel.wh_sort_random"),
				ctx.tr("panel.wh_sort_favorites"),
				ctx.tr("panel.wh_sort_views"),
				ctx.tr("panel.wh_sort_hot"),
			},
			selectedIndex = index_of(SORTING, wh.sorting),
			controlSize = "sm",
			width = 190,
			onChange = function(value: any)
				local picked = SORTING[(tonumber(value) or 0) + 1]
				if picked then
					ctx.sendWallhaven({ sorting = picked })
				end
			end,
		})),
		form_row(ctx, ctx.tr("panel.wh_purity"), ui.select({
			options = purity_labels,
			selectedIndex = index_of(purity_values, wh.purity),
			controlSize = "sm",
			width = 190,
			onChange = function(value: any)
				local picked = purity_values[(tonumber(value) or 0) + 1]
				if picked then
					ctx.sendWallhaven({ purity = picked })
				end
			end,
		})),
		form_row(ctx, ctx.tr("panel.wh_categories"), ui.select({
			options = { ctx.tr("panel.wh_any"), ctx.tr("panel.wh_cat_general"), ctx.tr("panel.wh_cat_anime"), ctx.tr("panel.wh_cat_people") },
			selectedIndex = index_of(category_values, wh.categories),
			controlSize = "sm",
			width = 190,
			onChange = function(value: any)
				local picked = category_values[(tonumber(value) or 0) + 1]
				if picked then
					ctx.sendWallhaven({ categories = picked })
				end
			end,
		})),
		form_row(ctx, ctx.tr("panel.wh_results"), ui.select({
			options = max_labels,
			selectedIndex = max_index - 1,
			controlSize = "sm",
			width = 190,
			onChange = function(value: any)
				local picked = MAX_VALUES[(tonumber(value) or 0) + 1]
				if picked then
					ctx.send({ action = "set_wh_max", value = picked })
					ctx.render()
				end
			end,
		})),
		ui.row({ align = "center", gap = ctx.tokens.space.sm }, {
			ui.label({ text = ctx.tr("panel.wh_resolution"), fontSize = ctx.tokens.font.body, color = ctx.theme.text(), flexGrow = 1, maxLines = 1 }),
			ui.select({
				options = { ctx.tr("panel.wh_res_atleast"), ctx.tr("panel.wh_res_exact") },
				selectedIndex = if wh.resmode == "exact" then 1 else 0,
				controlSize = "sm",
				width = 130,
				onChange = function(value: any)
					ctx.S.wh.resmode = if (tonumber(value) or 0) == 1 then "exact" else "atleast"
					ctx.sendWallhaven({ resmode = ctx.S.wh.resmode })
				end,
			}),
			ui.input({
				key = "wh-width",
				value = wh.width or "",
				placeholder = ctx.tr("panel.wh_width"),
				controlSize = "sm",
				width = 74,
				onChange = function(value: any)
					ctx.S.wh.width = string.gsub(tostring(value or ""), "%D", "")
				end,
			}),
			ui.input({
				key = "wh-height",
				value = wh.height or "",
				placeholder = ctx.tr("panel.wh_height"),
				controlSize = "sm",
				width = 74,
				onChange = function(value: any)
					ctx.S.wh.height = string.gsub(tostring(value or ""), "%D", "")
				end,
			}),
			ui.button({
				text = ctx.tr("panel.apply"),
				variant = "secondary",
				controlSize = "sm",
				onClick = function()
					local w = tonumber(ctx.S.wh.width or "")
					local h = tonumber(ctx.S.wh.height or "")
					if w and h and w > 0 and h > 0 then
						ctx.sendWallhaven({ res = tostring(w) .. "x" .. tostring(h), resmode = ctx.S.wh.resmode })
					else
						ctx.S.wh.width, ctx.S.wh.height = "", ""
						ctx.sendWallhaven({ res = "", resmode = ctx.S.wh.resmode })
					end
				end,
			}),
			ui.button({
				glyph = "x",
				variant = "ghost",
				controlSize = "sm",
				tooltip = ctx.tr("panel.wh_clear"),
				onClick = function()
					ctx.S.wh.width, ctx.S.wh.height = "", ""
					ctx.sendWallhaven({ res = "", resmode = ctx.S.wh.resmode })
				end,
			}),
		}),
	}
	return section_card(ctx, ctx.tr("panel.options_wallhaven"), "wallhaven", rows)
end

-- ── disposición ────────────────────────────────────────────────────────

local function slider_row(ctx: any, label: string, lo: number, hi: number, step: number, value: number, on_change: (number) -> (), on_commit: () -> (), zero_label: string?): any
	return ui.row({ align = "center", gap = ctx.tokens.space.md }, {
		ui.label({ text = label, fontSize = ctx.tokens.font.body, color = ctx.theme.text(), flexGrow = 1, maxLines = 1 }),
		ui.slider({
			min = lo,
			max = hi,
			step = step,
			value = value,
			width = ctx.tokens.layout.slider,
			onChange = function(next: any)
				local picked = tonumber(next)
				if picked then
					on_change(math.max(lo, math.min(hi, math.floor(picked + 0.5))))
				end
			end,
			onDragEnd = on_commit,
		}),
		ui.label({
			text = if value == 0 then (zero_label or ctx.tr("settings.layout.auto")) else tostring(value),
			fontSize = ctx.tokens.font.small,
			color = ctx.theme.muted(),
			maxWidth = 48,
			textAlign = "end",
		}),
	})
end

-- Las opciones del carrusel: 3, 5, 7 o 9 cartas (siempre impar).
local SLOT_OPTIONS = { 3, 5, 7, 9 }

local function slot_index(slots: number): number
	for index, value in ipairs(SLOT_OPTIONS) do
		if value == slots then
			return index - 1
		end
	end
	return 1
end

local function layout_block(ctx: any, mode: string, with_progress: boolean): { any }
	local conf = ctx.layoutFor(mode)
	local w = tonumber(conf.w) or 0
	local h = tonumber(conf.h) or 0
	local minimal = conf.layout == "minimal"
	local slots = tonumber(conf.slots) or 5
	-- El arco del carrusel: caída, piso de encogimiento y lift.
	local falloff = tonumber(conf.falloff) or ctx.size.CAROUSEL_FALLOFF_DEFAULT
	local min_scale = tonumber(conf.min_scale) or ctx.size.CAROUSEL_MIN_SCALE_DEFAULT
	local lift = tonumber(conf.lift) or ctx.size.CAROUSEL_LIFT_DEFAULT
	-- El tope del ancho de tarjeta es el que entra en el panel ABIERTO (no en el
	-- máximo del manifiesto) y, en la grilla, la celda real con su relleno y gap.
	-- En el carrusel manda la carta central: las laterales encogen con la
	-- distancia, así que el tope sale de `maxCentralIn`.
	local max_w = if mode == "carousel"
		then ctx.size.maxCentralIn(ctx.width, slots, ctx.spacing(), falloff, min_scale)
		else ctx.size.gridCellIn(ctx.width, grid.GAP, grid.GRID_PAD_H)
	local rows: { any } = {
		ui.row({ align = "center", gap = ctx.tokens.space.md }, {
			ui.glyph({ name = if mode == "carousel" then "gallery-horizontal" else "layout-grid", size = ctx.tokens.icon.md, color = ctx.theme.accent() }),
			ui.label({ text = ctx.tr("settings.layout." .. mode), fontSize = ctx.tokens.font.body, color = ctx.theme.text(), flexGrow = 1, maxLines = 1 }),
			ui.button({
				text = ctx.tr(if minimal then "settings.layout.minimal" else "settings.layout.full"),
				variant = if minimal then "outline" else "primary",
				controlSize = "sm",
				tooltip = ctx.tr("settings.layout.style_hint"),
				onClick = function()
					ctx.setLayout(mode, "layout", if minimal then "full" else "minimal")
				end,
			}),
		}),
		slider_row(ctx, ctx.tr("settings.layout." .. mode .. "_w"), 80, max_w, 10, w, function(picked)
			ctx.S.pendingLayout = ctx.S.pendingLayout or {}
			ctx.S.pendingLayout[mode .. ".w"] = picked
			ctx.render()
		end, function()
			local value = (ctx.S.pendingLayout or {})[mode .. ".w"]
			if value ~= nil then
				ctx.send({ action = "set_view", [mode] = { w = value } })
			end
			ctx.render()
		end),
		slider_row(ctx, ctx.tr("settings.layout." .. mode .. "_h"), ctx.size.CARD_MIN_H, ctx.size.CARD_MAX_H, 10, h, function(picked)
			ctx.S.pendingLayout = ctx.S.pendingLayout or {}
			ctx.S.pendingLayout[mode .. ".h"] = picked
			ctx.render()
		end, function()
			local value = (ctx.S.pendingLayout or {})[mode .. ".h"]
			if value ~= nil then
				ctx.send({ action = "set_view", [mode] = { h = value } })
			end
			ctx.render()
		end),
		slider_row(ctx, ctx.tr("settings.layout." .. mode .. "_panel_w"), 0, PANEL_MAX_W, PANEL_STEP, math.floor(tonumber(conf.panel_w) or 0), function(picked)
			local rounded = if picked < PANEL_MIN_W then 0 else picked
			ctx.S.pendingLayout = ctx.S.pendingLayout or {}
			ctx.S.pendingLayout[mode .. ".panel_w"] = rounded
			ctx.render()
		end, function()
			local value = (ctx.S.pendingLayout or {})[mode .. ".panel_w"]
			if value ~= nil then
				ctx.send({ action = "set_view", [mode] = { panel_w = value } })
			end
			ctx.render()
		end),
		ui.label({ text = ctx.tr("screen.width_reopen"), fontSize = ctx.tokens.font.micro, color = ctx.theme.dim(), maxLines = 2 }),
	}
	if mode == "carousel" then
		rows[#rows + 1] = ui.row({ align = "center", gap = ctx.tokens.space.md }, {
			ui.label({ text = ctx.tr("settings.layout.carousel_slots"), fontSize = ctx.tokens.font.body, color = ctx.theme.text(), flexGrow = 1, maxLines = 1 }),
			ui.select({
				key = "carousel-slots",
				options = { "3", "5", "7", "9" },
				selectedIndex = slot_index(slots),
				width = ctx.tokens.layout.select,
				controlSize = "sm",
				onChange = function(value: any)
					local index = math.floor(tonumber(value) or 0)
					local picked = SLOT_OPTIONS[math.max(1, math.min(#SLOT_OPTIONS, index + 1))]
					ctx.setLayout("carousel", "slots", picked)
				end,
			}),
		})
		-- El arco: caída, piso de encogimiento y lift de las laterales.
		rows[#rows + 1] = slider_row(ctx, ctx.tr("settings.layout.carousel_falloff"), 0, 100, 5, falloff, function(picked)
			ctx.S.pendingLayout = ctx.S.pendingLayout or {}
			ctx.S.pendingLayout[mode .. ".falloff"] = picked
			ctx.render()
		end, function()
			local value = (ctx.S.pendingLayout or {})[mode .. ".falloff"]
			if value ~= nil then
				ctx.send({ action = "set_view", [mode] = { falloff = value } })
			end
			ctx.render()
		end, ctx.tr("settings.layout.carousel_flat"))
		rows[#rows + 1] = slider_row(ctx, ctx.tr("settings.layout.carousel_min_scale"), 20, 100, 5, min_scale, function(picked)
			ctx.S.pendingLayout = ctx.S.pendingLayout or {}
			ctx.S.pendingLayout[mode .. ".min_scale"] = picked
			ctx.render()
		end, function()
			local value = (ctx.S.pendingLayout or {})[mode .. ".min_scale"]
			if value ~= nil then
				ctx.send({ action = "set_view", [mode] = { min_scale = value } })
			end
			ctx.render()
		end)
		rows[#rows + 1] = slider_row(ctx, ctx.tr("settings.layout.carousel_lift"), 0, 100, 5, lift, function(picked)
			ctx.S.pendingLayout = ctx.S.pendingLayout or {}
			ctx.S.pendingLayout[mode .. ".lift"] = picked
			ctx.render()
		end, function()
			local value = (ctx.S.pendingLayout or {})[mode .. ".lift"]
			if value ~= nil then
				ctx.send({ action = "set_view", [mode] = { lift = value } })
			end
			ctx.render()
		end, ctx.tr("settings.layout.carousel_flat"))
	end
	if with_progress then
		rows[#rows + 1] = switch_row(ctx, ctx.tr("settings.layout.progress"), ctx.tr("settings.layout.progress_desc"), conf.progress ~= false, function()
			ctx.setLayout("carousel", "progress", not (conf.progress ~= false))
		end)
	end
	return rows
end

local function layout_card(ctx: any): any
	local rows: { any } = {
		switch_row(ctx, ctx.tr("settings.layout.apply_on"), ctx.tr("settings.layout.apply_on_desc"), ctx.viewFlag("apply_on"), function()
			local next_value = not ctx.viewFlag("apply_on")
			ctx.S.pendingFlags = ctx.S.pendingFlags or {}
			ctx.S.pendingFlags.apply_on = next_value
			ctx.send({ action = "set_view", apply_on = next_value })
			ctx.render()
		end),
		switch_row(ctx, ctx.tr("settings.layout.view_label"), ctx.tr("settings.layout.view_label_desc"), ctx.viewFlag("view_label"), function()
			local next_value = not ctx.viewFlag("view_label")
			ctx.S.pendingFlags = ctx.S.pendingFlags or {}
			ctx.S.pendingFlags.view_label = next_value
			ctx.send({ action = "set_view", view_label = next_value })
			ctx.render()
		end),
	}
	for _, row in ipairs(layout_block(ctx, "carousel", true)) do
		rows[#rows + 1] = row
	end
	for _, row in ipairs(layout_block(ctx, "grid", false)) do
		rows[#rows + 1] = row
	end
	return section_card(ctx, ctx.tr("panel.options_layout"), "layout", rows)
end

-- ── ajustes generales ──────────────────────────────────────────────────

local function settings_card(ctx: any): any
	local store = ctx.store
	local sorts = { "name", "date", "random" }
	local sort_labels = { ctx.tr("settings.local_sort.name"), ctx.tr("settings.local_sort.date"), ctx.tr("settings.local_sort.random") }
	local color = ctx.S.colorDraft or tostring(store.color or ctx.theme.surface())
	local rows: { any } = {
		slider_row(ctx, ctx.tr("settings.grid_columns.label"), 0, COLUMNS_MAX, 1, ctx.columns(), function(picked)
			ctx.setViewField("columns", picked)
		end, function()
			ctx.commitViewField("columns", ctx.columns())
		end),
		slider_row(ctx, ctx.tr("settings.carousel_spacing.label"), 0, 100, 1, ctx.spacing(), function(picked)
			ctx.setViewField("spacing", picked)
		end, function()
			ctx.commitViewField("spacing", ctx.spacing())
		end),
		switch_row(ctx, ctx.tr("settings.sync_colors.label"), nil, store.sync_colors ~= false, function()
			ctx.send({ action = "set_theme", enabled = not (store.sync_colors ~= false) })
			ctx.render()
		end),
		switch_row(ctx, ctx.tr("settings.compat_warning.label"), ctx.tr("settings.compat_warning.description"), store.show_compat_warning ~= false, function()
			ctx.send({ action = "set_compat_warning", enabled = not (store.show_compat_warning ~= false) })
			ctx.render()
		end),
		form_row(ctx, ctx.tr("settings.local_sort.label"), ui.select({
			options = sort_labels,
			selectedIndex = index_of(sorts, store.local_sort),
			controlSize = "sm",
			width = 190,
			onChange = function(value: any)
				local picked = sorts[(tonumber(value) or 0) + 1]
				if picked then
					ctx.send({ action = "set_local_sort", sort = picked })
					ctx.render()
				end
			end,
		})),
		ui.row({ align = "center", gap = ctx.tokens.space.md }, {
			ui.label({ text = ctx.tr("settings.color.label"), fontSize = ctx.tokens.font.body, color = ctx.theme.text(), flexGrow = 1, maxLines = 1 }),
			ui.box({ width = 28, height = 28, radius = ctx.tokens.radius.sm, fill = color }),
			ui.input({
				key = "color-hex",
				value = color,
				placeholder = ctx.theme.surface(),
				controlSize = "sm",
				width = 110,
				onChange = function(value: any)
					ctx.S.colorDraft = tostring(value or "")
				end,
				onSubmit = function(value: any)
					local hex = tostring(value or "")
					if string.match(hex, "^#%x%x%x%x%x%x$") then
						ctx.send({ action = "apply_color", color = hex })
						ctx.render()
					end
				end,
			}),
			ui.button({
				text = ctx.tr("panel.apply"),
				variant = "secondary",
				controlSize = "sm",
				onClick = function()
					local hex = ctx.S.colorDraft or color
					if string.match(hex, "^#%x%x%x%x%x%x$") then
						ctx.send({ action = "apply_color", color = hex })
						ctx.render()
					end
				end,
			}),
		}),
		switch_row(ctx, ctx.tr("settings.debug.label"), ctx.tr("settings.debug.description"), store.debug == true, function()
			ctx.send({ action = "set_debug", enabled = store.debug ~= true })
			ctx.render()
		end),
		ui.row({ align = "center", gap = ctx.tokens.space.md }, {
			ui.column({ gap = 2, flexGrow = 1 }, {
				ui.label({ text = ctx.tr("settings.wallhaven_api_key.label"), fontSize = ctx.tokens.font.body, color = ctx.theme.text(), maxLines = 1 }),
				ui.label({ text = ctx.tr("settings.wallhaven_api_key.description"), fontSize = ctx.tokens.font.micro, color = ctx.theme.muted(), maxLines = 2 }),
			}),
			ui.button({
				glyph = "settings",
				text = ctx.tr("panel.settings"),
				variant = "outline",
				controlSize = "sm",
				onClick = function()
					noctalia.openSettings()
				end,
			}),
		}),
		ui.row({ align = "center", gap = ctx.tokens.space.md }, {
			ui.column({ gap = 2, flexGrow = 1 }, {
				ui.label({ text = ctx.tr("settings.family.label"), fontSize = ctx.tokens.font.body, color = ctx.theme.text(), maxLines = 1 }),
				ui.label({ text = ctx.tr("settings.family.description"), fontSize = ctx.tokens.font.micro, color = ctx.theme.muted(), maxLines = 2 }),
			}),
			ui.button({
				glyph = "settings",
				text = ctx.tr("panel.settings"),
				variant = "ghost",
				controlSize = "sm",
				onClick = function()
					noctalia.openSettings()
				end,
			}),
		}),
	}
	return section_card(ctx, ctx.tr("panel.settings"), "settings", rows)
end

-- ── GPU ────────────────────────────────────────────────────────────────

local function probe_done(ctx: any): number
	local done = if type(ctx.status.probe) == "table" and type(ctx.status.probe.done) == "table" then ctx.status.probe.done else {}
	local count = 0
	for _ in pairs(done) do
		count += 1
	end
	return count
end

local function pending_count(ctx: any): number
	local pending = 0
	for _, item in ipairs(ctx.items) do
		if item.load == nil and ctx.blocked(tostring(item.id)) == nil then
			pending += 1
		end
	end
	return pending
end

local function gpu_card(ctx: any): any
	local probe = if type(ctx.status.probe) == "table" then ctx.status.probe else {}
	local phase = if type(probe.phase) == "string" then probe.phase else "idle"
	local done = probe_done(ctx)
	local total = math.max(ctx.S.probeTotal, done, 1)
	local queued = pending_count(ctx)
	local rows: { any } = {
		ui.row({ align = "center", gap = ctx.tokens.space.sm }, {
			ui.glyph({ name = "activity", size = ctx.tokens.icon.md, color = ctx.theme.accent() }),
			ui.label({
				text = if phase == "idle" then ctx.tr("gpu.probe_all") else ctx.tr("gpu.probe_running", { name = tostring(probe.id or "") }),
				fontSize = ctx.tokens.font.body,
				color = ctx.theme.text(),
				flexGrow = 1,
				maxLines = 1,
			}),
			ui.label({ text = ctx.tr("gpu.probe_progress", { done = tostring(done), total = tostring(total) }), fontSize = ctx.tokens.font.small, color = ctx.theme.muted() }),
		}),
		ui.progress({ progress = done / total, height = 5, radius = 2 }),
		ui.row({ align = "center", gap = ctx.tokens.space.sm }, {
			ui.label({
				text = ctx.tr("gpu.explainer", {
					sample = tostring(math.floor(tonumber(noctalia.getConfig("probe_sample_ms")) or 4000)),
					warmup = tostring(math.floor(tonumber(noctalia.getConfig("probe_warmup_ms")) or 3000)),
				}),
				fontSize = ctx.tokens.font.small,
				color = ctx.theme.muted(),
				flexGrow = 1,
				maxLines = 3,
			}),
			ui.button({
				glyph = "activity",
				text = ctx.tr("gpu.probe_all"),
				variant = "outline",
				controlSize = "sm",
				enabled = queued > 0,
				onClick = function()
					ctx.S.probeTotal = math.max(queued, 1)
					ctx.send({ action = "probe_all" })
					ctx.render()
				end,
			}),
		}),
	}
	if phase == "idle" and ctx.S.probeTotal > 0 and done > 0 then
		rows[#rows + 1] = ui.label({ text = ctx.tr("gpu.probe_done"), fontSize = ctx.tokens.font.small, color = ctx.theme.accent() })
	end

	-- Bloqueados: ordenados por carga medida.
	local blocklist = if type(ctx.store.blocklist) == "table" then ctx.store.blocklist else {}
	local ids: { string } = {}
	for id in pairs(blocklist) do
		ids[#ids + 1] = tostring(id)
	end
	table.sort(ids, function(a: string, b: string): boolean
		return (tonumber(blocklist[a].busy_pct) or 0) > (tonumber(blocklist[b].busy_pct) or 0)
	end)
	if #ids == 0 then
		rows[#rows + 1] = ui.label({ text = ctx.tr("gpu.empty"), fontSize = ctx.tokens.font.body, color = ctx.theme.muted() })
	else
		for _, id in ipairs(ids) do
			local entry = blocklist[id]
			local item = ctx.findItem(ctx.items, id)
			local title = if item then ctx.itemTitle(item) else id
			local busy = math.floor(tonumber(entry.busy_pct) or 0)
			rows[#rows + 1] = ui.row({
				key = "blocked-" .. id,
				align = "center",
				gap = ctx.tokens.space.sm,
				padding = ctx.tokens.space.sm,
				radius = ctx.tokens.radius.md,
				fill = ctx.theme.alpha("error", 0.06),
			}, {
				ui.glyph({ name = "alert-triangle", size = ctx.tokens.icon.sm, color = ctx.theme.danger() }),
				ui.label({ text = title, fontSize = ctx.tokens.font.body, color = ctx.theme.text(), maxWidth = 260, maxLines = 1 }),
				ui.label({ text = ctx.tr("gpu.busy", { pct = tostring(busy) }), fontSize = ctx.tokens.font.small, color = ctx.theme.danger(), maxWidth = 90 }),
				ui.label({
					text = ctx.tr(if entry.reason == "manual" then "gpu.reason_manual" else "gpu.reason_gpu"),
					fontSize = ctx.tokens.font.small,
					color = ctx.theme.muted(),
					flexGrow = 1,
					maxLines = 2,
				}),
				ui.button({
					glyph = "check",
					text = ctx.tr("gpu.allow"),
					variant = "outline",
					controlSize = "sm",
					onClick = function()
						ctx.send({ action = "unblock", id = id })
						noctalia.notify(ctx.tr("panel.title"), ctx.tr("gpu.allowed", { name = title }))
					end,
				}),
			})
		end
	end

	-- Reporte autocontenido.
	rows[#rows + 1] = ui.row({ align = "center", gap = ctx.tokens.space.sm, padding = ctx.tokens.space.md, radius = ctx.tokens.radius.md, fill = ctx.theme.alpha("surface_container", 0.35) }, {
		ui.column({ gap = 2, flexGrow = 1 }, {
			ui.label({ text = ctx.tr("gpu.dump_title"), fontSize = ctx.tokens.font.body, color = ctx.theme.text() }),
			ui.label({ text = ctx.tr("gpu.dump_desc"), fontSize = ctx.tokens.font.micro, color = ctx.theme.muted(), maxLines = 2 }),
		}),
		ui.button({
			text = ctx.tr("gpu.dump_button"),
			variant = "secondary",
			controlSize = "sm",
			onClick = function()
				ctx.send({ action = "report" })
			end,
		}),
	})
	return section_card(ctx, ctx.tr("gpu.title"), "gpu", rows)
end

-- ── aplicación ─────────────────────────────────────────────────────────

function M.resolve(ctx: any): any
	local base = inherited(ctx)
	local out: any = {}
	for _, field in ipairs(ctx.engine.FIELDS) do
		if ctx.S.cleared[field.key] ~= true then
			local value = ctx.S.draft[field.key]
			if value == nil then
				value = base[field.key]
			end
			if value ~= nil and value ~= "" then
				out[field.key] = value
			end
		end
	end
	return out
end

function M.apply(ctx: any): ()
	local payload: any = { action = "set_options", engine = M.resolve(ctx) }
	local id = ctx.S.optionsId
	if type(id) == "string" and id ~= "gpu" then
		payload.id = id
	end
	ctx.send(payload)
end

-- ── cuerpo ─────────────────────────────────────────────────────────────

local function scroll_props(ctx: any): any
	local props: any = { key = "options-scroll", gap = ctx.tokens.space.md, paddingH = 2, align = "stretch" }
	if ctx.mode == "float" then
		props.flexGrow = 1
	else
		-- Alto calculado, no el 820 fijo: el host recortaba el final.
		props.height = M.viewport(PANEL_MAX_H)
	end
	-- Rueda del host: se recuerda el offset para que un repintado (watcher,
	-- tecla) no rebobine la lista a la posición de `revealKey`.
	props.onScroll = function(offset: any, max_offset: any)
		local pos = math.max(0, tonumber(offset) or 0)
		local limit = math.max(0, tonumber(max_offset) or 0)
		ctx.S.optOffset = math.min(pos, limit)
	end
	return props
end

function M.body(ctx: any): any
	local id = ctx.S.optionsId
	local item = ctx.findItem(ctx.items, id)
	local base = inherited(ctx)
	local sections: { any } = {}

	if id == "gpu" then
		sections[#sections + 1] = gpu_card(ctx)
	else
		local props = if item then properties.card(ctx, item) else nil
		if props then
			sections[#sections + 1] = props
		elseif item then
			sections[#sections + 1] = ui.label({
				text = ctx.tr("panel.no_properties"),
				fontSize = ctx.tokens.font.body,
				color = ctx.theme.muted(),
				maxLines = 2,
			})
		end
		local with_unset = type(id) == "string"
		for _, group in ipairs(GROUPS) do
			local card = engine_card(ctx, group, base, with_unset)
			if card then
				sections[#sections + 1] = card
			end
		end
		sections[#sections + 1] = ui.label({
			text = ctx.tr("panel.engine_scope"),
			fontSize = ctx.tokens.font.small,
			color = ctx.theme.muted(),
			maxLines = 3,
		})
		sections[#sections + 1] = wallhaven_card(ctx)
		if id == nil then
			sections[#sections + 1] = layout_card(ctx)
			sections[#sections + 1] = settings_card(ctx)
		end
		local advanced = engine_card(ctx, ADVANCED, base, with_unset)
		if advanced then
			sections[#sections + 1] = advanced
		end
	end

	ctx.S.optRows = #sections
	if (ctx.S.optPage or 1) > #sections then
		ctx.S.optPage = math.max(1, #sections)
	end
	local keyed: { any } = {}
	for index, node in ipairs(sections) do
		keyed[index] = ui.column({ key = "opt-r" .. tostring(index) }, { node })
	end
	local props = scroll_props(ctx)
	props.revealKey = "opt-r" .. tostring(ctx.S.optPage or 1)
	return ui.scroll(props, keyed)
end

return M
