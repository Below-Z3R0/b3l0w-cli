-- Filas del dashboard: consumo por contenedor, info del daemon y un evento.
--
-- El módulo no guarda estado: recibe el contexto del núcleo (idioma, tema,
-- design system, estado del host) y devuelve las tres funciones armadas.
local M = {}

function M.build(C: any): any
	local T, theme, ui, kit, layout = C.T, C.theme, C.ui, C.kit, C.layout
	local state, celda = C.state, kit.celda
	local SNAP_KEY, INFO_KEY = C.SNAP_KEY, C.INFO_KEY
	local enginesList = C.enginesList

	local function topContainerRow(fila: any): any
		local cpu = tonumber(fila.cpuPct) or 0
		local mem = tonumber(fila.memPct) or 0
		return ui.row({
			height = 44,
			gap = 12,
			align = "center",
			paddingH = 10,
			radius = 8,
			fill = theme.raised(),
		}, {
			ui.label(layout.text(tostring(fila.name or ""), { fontSize = 12, fontWeight = "semibold", flexGrow = 1 })),
			ui.column({ width = 140, align = "stretch" }, {
				kit.usageBar("", cpu / 100, string.format("%.1f%%", cpu), theme.info()),
			}),
			ui.column({ width = 170, align = "stretch" }, {
				kit.usageBar("", mem / 100, layout.ellipsis(tostring(fila.memUsage or ""), 22), theme.warn()),
			}),
		})
	end

	local function daemonInfo(): any
		-- El estado directo: la caché de `state` puede tener un valor viejo (o
		-- vacío) si el service todavía no publicó la info del daemon.
		-- Primero el snapshot (viaja con el daemon); INFO_KEY es el respaldo.
		local datos = state.table(SNAP_KEY)
		local info = datos.daemon
		if type(info) ~= "table" or next(info) == nil then
			info = noctalia.state.get(INFO_KEY)
		end
		if type(info) ~= "table" then
			info = {}
		end
		local filas: { any } = {}
		local function par(etiqueta: string, valor: string)
			-- El label de la etiqueta lleva `flexGrow` y el valor va pegado a la
			-- derecha: sin el flex, el row medía su contenido y el valor se
			-- salía de la columna.
			table.insert(filas, ui.row({ gap = 8, align = "center" }, {
				ui.label(layout.text(etiqueta, { fontSize = 11, color = theme.muted(), flexGrow = 1 })),
				ui.label(layout.text(valor, { fontSize = 11, color = theme.text() })),
			}))
		end
		-- Motores detectados: nombre + versión, o el aviso de que falta.
		local motores: { string } = {}
		for _, motor in ipairs(enginesList()) do
			local nombre = tostring(motor.name or "?")
			table.insert(motores, if motor.available ~= false then nombre .. " " .. tostring(motor.version or "") else nombre .. " (—)")
		end
		if #motores > 0 then
			par(T("desktop.daemon.engines"), table.concat(motores, " · "))
		end
		par(T("desktop.daemon.version"), tostring(info.serverVersion or "-"))
		par(T("desktop.daemon.driver"), tostring(info.driver or "-"))
		par(T("desktop.daemon.cpu"), tostring(info.ncpu or 0) .. " vCPU")
		par(T("desktop.daemon.memory"), string.format("%.1f GB", (tonumber(info.memTotal) or 0) / 1073741824))
		par(T("desktop.daemon.os"), tostring(info.os or "-") .. " · " .. tostring(info.arch or "-"))
		return ui.column({ gap = 6, padding = 10, radius = 10, fill = theme.surface(), align = "stretch" }, filas)
	end

	local function eventRow(evento: any): any
		-- `docker events` manda "exec_start:/bin/sh -c …": la columna muestra el
		-- verbo y el resto va al tooltip.
		local accion = tostring(evento.action or "")
		local detalle = ""
		local verbo, resto = string.match(accion, "^([^:]+):(.*)$")
		if verbo ~= nil then
			accion = verbo
			detalle = resto
		end
		-- La hora se recorta a HH:MM:SS: `docker events --json` trae el
		-- timestamp ISO completo (largo y de ancho variable) y, como el `width`
		-- de un label no se aplica, cada fila quedaba desplazada distinto: los
		-- eventos salían escalonados.
		local hora = string.match(tostring(evento.time or ""), "(%d%d:%d%d:%d%d)")
		if hora == nil then
			hora = tostring(evento.time or "")
		end
		local color = if accion == "die" or accion == "destroy" then theme.danger() elseif accion == "start" then theme.ok() else theme.dim()
		-- Las columnas van dentro de un flex con `width`: el host descarta el
		-- `width` de un label, así que con labels sueltos cada fila arrancaba
		-- en una x distinta.
		return ui.row({ gap = 10, align = "stretch", padding = 4 }, {
			celda(hora, 70, { fontSize = 11, color = theme.dim() }),
			celda(accion, 90, { fontSize = 11, color = color, tooltip = (if detalle ~= "" then detalle else nil) }),
			ui.label(layout.text(tostring(evento.name or evento.image or ""), { fontSize = 12, color = theme.text(), flexGrow = 1 })),
		})
	end

	return {
		topContainerRow = topContainerRow,
		daemonInfo = daemonInfo,
		eventRow = eventRow,
	}
end

return M
