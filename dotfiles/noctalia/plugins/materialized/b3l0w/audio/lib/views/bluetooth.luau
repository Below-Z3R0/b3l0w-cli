--!nonstrict
-- La vista de BLUETOOTH: los equipos que conoce `bluetoothctl` y su acción
-- de conectar o desconectar.
--
-- No hay streams de grabación: el service no los publica.

local M = {}

-- Una fila de equipo: nombre, estado, batería y el botón.
local function btRow(ctx: any, deviceRow: any, index: number): any
	local tokens = ctx.tokens
	local theme = ctx.theme
	local connected = deviceRow.connected == true

	local tags: { string } = {}
	if connected then
		table.insert(tags, ctx.tr("panel.bt_connected"))
	elseif deviceRow.paired == true then
		table.insert(tags, ctx.tr("panel.bt_paired"))
	else
		table.insert(tags, ctx.tr("panel.bt_unpaired"))
	end
	if tonumber(deviceRow.battery) ~= nil then
		table.insert(tags, ctx.tr("panel.battery", { percent = tostring(math.floor((tonumber(deviceRow.battery) or 0) + 0.5)) .. "%" }))
	end

	return ui.row({
		gap = tokens.space.sm,
		padding = ctx.densityPad,
		align = "center",
		fill = theme.alpha("surface_container", 0.35),
		radius = tokens.radius.md,
		opacity = ctx.fade(index),
	}, {
		ui.glyph({
			name = if connected then "bluetooth" else "bluetooth-off",
			size = tokens.icon.sm,
			color = if connected then theme.accent() else theme.dim(),
		}),
		ui.column({ gap = 1, flexGrow = 1 }, {
			ui.label({
				text = tostring(deviceRow.name or deviceRow.mac or ""),
				fontSize = tokens.font.body,
				color = theme.text(),
				maxLines = 1,
				flexGrow = 1,
			}),
			ui.label({
				text = table.concat(tags, "  ·  "),
				fontSize = tokens.font.micro,
				color = theme.dim(),
				maxLines = 1,
				flexGrow = 1,
			}),
		}),
		ui.button({
			key = "bt-" .. tostring(deviceRow.mac or ""),
			text = if connected then ctx.tr("panel.bt_disconnect") else ctx.tr("panel.bt_connect"),
			controlSize = "sm",
			variant = if connected then "outline" else "primary",
			enabled = deviceRow.paired == true,
			onClick = function()
				ctx.send(
					if connected then "bt_disconnect" else "bt_connect",
					{ mac = deviceRow.mac }
				)
			end,
		}),
	})
end

-- La vista: una fila por equipo conocido.
function M.build(ctx: any): { nodes: { any }, height: number }
	local devices = ctx.data.btList or {}
	if #devices == 0 then
		return {
			nodes = { ctx.ui.emptyState(ctx.tr("panel.bt_empty")) },
			height = ctx.emptyHeight,
		}
	end

	local nodes: { any } = {}
	local height = 0
	for index, deviceRow in ipairs(devices) do
		table.insert(nodes, btRow(ctx, deviceRow, index))
		height = height + ctx.size.cardHeight({ density = ctx.density }) + ctx.gap
	end
	return { nodes = nodes, height = height }
end

return M
