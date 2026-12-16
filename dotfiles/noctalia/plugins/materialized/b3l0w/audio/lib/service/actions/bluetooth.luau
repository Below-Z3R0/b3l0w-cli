--!nonstrict
-- Acciones de bluetooth: conectar y desconectar un equipo por MAC.
--
-- El listado de equipos y su detalle NO son acciones: los lee `collect.detail`
-- (`bluetoothctl devices` + `bluetoothctl info <mac>`) y el estado publicado
-- los lleva en `btList`. Acá sólo se escribe.

local MAX_ERROR_CHARS = 180

local M = {}

function M.build(ctx: any): any
	local tr = ctx.tr
	local report = ctx.report
	local refresh = ctx.refresh
	local write = ctx.write
	local proc = ctx.proc

	local function btAction(mac: any, verb: string, cb: () -> ()): ()
		local address = tostring(mac or "")
		if address == "" then
			report(tr("service.error.unknown_device"), true)
			cb()
			return
		end
		write("bluetoothctl " .. verb .. " " .. proc.quote(address), function(ok: boolean, detail: string)
			if not ok then
				report(tr("service.error.bt_failed", { detail = tostring(detail):sub(1, MAX_ERROR_CHARS) }), true)
				cb()
				return
			end
			report(tr("service.bt_done", { verb = verb }), false)
			refresh(cb)
		end)
	end

	return {
		connect = function(req: any, done: () -> ()): ()
			btAction(req.mac, "connect", done)
		end,

		disconnect = function(req: any, done: () -> ()): ()
			btAction(req.mac, "disconnect", done)
		end,
	}
end

return M
