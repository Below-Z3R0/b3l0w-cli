--!nonstrict
-- La vista de ENTRADAS: las cards de los sources.
--
-- No lanza procesos ni lee archivos: sólo manda `send(action, payload)` con el
-- estado que publica el service.

local device = require("./device.luau")

local M = {}

-- La vista: las cards de las entradas.
function M.build(ctx: any): { nodes: { any }, height: number }
	local rows = ctx.data.sources or {}
	if #rows == 0 then
		return {
			nodes = { ctx.ui.emptyState(ctx.tr("panel.no_inputs")) },
			height = ctx.emptyHeight,
		}
	end

	local nodes: { any } = {}
	local height = 0
	for index, row in ipairs(rows) do
		table.insert(nodes, device.card(ctx, row, index))
		height = height + device.cardHeight(ctx, row) + ctx.gap
	end
	return { nodes = nodes, height = height }
end

return M
