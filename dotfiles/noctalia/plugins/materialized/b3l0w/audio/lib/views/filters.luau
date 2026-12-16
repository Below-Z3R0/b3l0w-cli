--!nonstrict
-- La vista de FILTROS: los módulos de filtro de WirePlumber (settings
-- Boolean) y los nodos de filtro vivos en el grafo.
--
-- No hay streams de grabación: el service no los publica.

local M = {}

-- Un módulo de filtro: se habilita o se deshabilita con
-- `wpctl settings <id> true|false`.
local function moduleRow(ctx: any, module: any, index: number): any
	local tokens = ctx.tokens
	local theme = ctx.theme
	local enabled = string.lower(tostring(module.value or "")) == "true"
	return ui.row({
		gap = tokens.space.sm,
		padding = ctx.densityPad,
		align = "center",
		fill = theme.alpha("surface_container", 0.35),
		radius = tokens.radius.md,
		opacity = ctx.fade(index),
	}, {
		ui.column({ gap = 1, flexGrow = 1 }, {
			ui.label({
				text = tostring(module.name or module.id or ""),
				fontSize = tokens.font.body,
				color = theme.text(),
				maxLines = 1,
				flexGrow = 1,
			}),
			ui.label({
				text = tostring(module.id or ""),
				fontSize = tokens.font.micro,
				color = theme.dim(),
				maxLines = 1,
				flexGrow = 1,
			}),
		}),
		ui.button({
			key = "mod-" .. tostring(module.id or ""),
			text = if enabled then ctx.tr("panel.module_on") else ctx.tr("panel.module_off"),
			controlSize = "sm",
			variant = if enabled then "primary" else "outline",
			enabled = tostring(module.type or "") == "Boolean",
			tooltip = tostring(module.desc or ""),
			onClick = function()
				ctx.send("set_module", { id = module.id, value = not enabled })
			end,
		}),
	})
end

-- La vista: los módulos y, debajo, los filtros vivos.
function M.build(ctx: any): { nodes: { any }, height: number }
	local modules = ctx.data.modules or {}
	local filters = ctx.data.filters or {}
	local tokens = ctx.tokens
	local theme = ctx.theme

	local nodes: { any } = {
		ui.row({ gap = tokens.space.sm, align = "center" }, {
			ui.glyph({ name = "filter", size = tokens.icon.sm, color = theme.dim() }),
			ui.label({ text = ctx.tr("panel.filters_hint"), fontSize = tokens.font.micro, color = theme.dim(), maxLines = 1 }),
		}),
	}

	if #modules == 0 then
		table.insert(nodes, ctx.ui.emptyState(ctx.tr("panel.filters_empty")))
	else
		for index, module in ipairs(modules) do
			table.insert(nodes, moduleRow(ctx, module, index))
		end
	end

	-- Los filtros VIVOS en el grafo: son los nodos de filtro que WirePlumber
	-- tiene cargados ahora mismo.
	table.insert(nodes, ui.label({
		text = ctx.tr("panel.filters_live"),
		fontSize = tokens.font.micro,
		color = theme.dim(),
		maxLines = 1,
	}))
	if #filters == 0 then
		table.insert(nodes, ui.label({
			text = ctx.tr("panel.filters_live_empty"),
			fontSize = tokens.font.micro,
			color = theme.dim(),
			maxLines = 1,
		}))
	else
		for _, filter in ipairs(filters) do
			table.insert(nodes, ui.row({ gap = tokens.space.sm, align = "center" }, {
				ui.glyph({ name = "filter", size = tokens.icon.xs, color = theme.dim() }),
				ui.label({ text = tostring(filter.name or ""), fontSize = tokens.font.small, color = theme.text(), maxLines = 1, flexGrow = 1 }),
				ui.label({ text = tostring(filter.id or ""), fontSize = tokens.font.micro, color = theme.dim(), maxLines = 1 }),
			}))
		end
	end

	local height = #modules * (ctx.size.cardHeight({ density = ctx.density }) + ctx.gap)
		+ #filters * ctx.gap
		+ ctx.emptyHeight
	return { nodes = nodes, height = height }
end

return M
