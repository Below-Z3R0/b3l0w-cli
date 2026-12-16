-- Geometría del panel desktop, una sola fuente para todas las vistas.
--
-- El host no reparte el ALTO con `flexGrow`: con una fila `flexGrow = 1` el
-- árbol se quedó en su alto de contenido y clipeó las filas. Cada vista
-- declara su alto y cada scroll su viewport numérico.
--
-- Las medidas salen del monitor REAL (`noctalia.outputs()`, API 56): antes
-- eran 1080/1400 fijos y en un monitor de 720 el panel se cortaba abajo.
local M = {
	TOPBAR_H = 56,
	SIDEBAR_W = 208,
	TOOLBAR_H = 40,
	FOOTER_H = 32,
	ROW_H = 56,
	CONTENT_PAD = 16,
	CARD_GAP = 10,
	CARD_H = 96,
	BODY_PAD = 8,
	-- Sombra/margen que el host deja alrededor de la ventana flotante.
	BODY_SLACK = 30,
	MARGEN = 32,
	PANEL_H = 1080,
	PANEL_W = 1920,
	CARD_W = 200,
	CONTENT_H = 1080 - 56 - 8 * 2,
}

-- El alto de fila según la densidad NO vive acá: la escala es única para
-- el desktop y el compacto y está en `lib/layout.luau` (FA-10). Este módulo
-- queda con la geometría del panel (medidas del monitor y viewports).

-- Recalcula las medidas con la salida enfocada (o la primera). Si la API no
-- responde, quedan los valores de fallback.
function M.measure()
	local ok, salidas = pcall(function()
		return noctalia.outputs()
	end)
	if not ok or type(salidas) ~= "table" then
		return
	end
	local elegida: any = nil
	for _, salida in ipairs(salidas) do
		if type(salida) == "table" and salida.focused == true then
			elegida = salida
			break
		end
	end
	if elegida == nil then
		elegida = salidas[1]
	end
	if type(elegida) ~= "table" then
		return
	end
	local ancho = tonumber(elegida.width)
	local alto = tonumber(elegida.height)
	local escala = tonumber(elegida.scale) or 1
	if ancho == nil or alto == nil or ancho < 320 or alto < 240 then
		return
	end
	if escala > 0 and escala ~= 1 then
		ancho = math.floor(ancho / escala)
		alto = math.floor(alto / escala)
	end
	-- El host no da el panel en el output entero: lo coloca en el espacio que
	-- dejan las barras que reservan lugar (`bar.<nombre>.reserve_space`) y le
	-- suma un margen de ventana flotante. Con una barra arriba o a la
	-- izquierda, el panel es más chico que el monitor: sin descontarlo el pie
	-- terminaba debajo del borde (visto en la sesión real y en la headless,
	-- donde la barra de arriba mide 34).
	local izq, der, arr, aba = 0, 0, 0, 0
	local okOrden, orden = pcall(function()
		return noctalia.getSetting("bar.order")
	end)
	local nombres: { any } = {}
	if okOrden and type(orden) == "table" then
		-- TOML entrega el array 0-based; se aceptan las dos formas.
		for i = 0, #orden do
			nombres[#nombres + 1] = orden[i]
		end
		if #nombres == 0 then
			for _, n in ipairs(orden) do
				nombres[#nombres + 1] = n
			end
		end
	end
	for _, nombre in ipairs(nombres) do
		local prefijo = "bar." .. tostring(nombre) .. "."
		local okA, activa = pcall(function()
			return noctalia.getSetting(prefijo .. "enabled")
		end)
		local okR, reserva = pcall(function()
			return noctalia.getSetting(prefijo .. "reserve_space")
		end)
		local okT, grosor = pcall(function()
			return tonumber(noctalia.getSetting(prefijo .. "thickness"))
		end)
		local okP, pos = pcall(function()
			return noctalia.getSetting(prefijo .. "position")
		end)
		if (not okA or activa ~= false) and (not okR or reserva ~= false) and okT and grosor and grosor > 0 then
			local donde = tostring(okP and pos or "")
			if donde == "left" then
				izq = izq + grosor
			elseif donde == "right" then
				der = der + grosor
			elseif donde == "top" then
				arr = arr + grosor
			elseif donde == "bottom" then
				aba = aba + grosor
			end
		end
	end
	M.PANEL_W = math.max(320, ancho - M.MARGEN - izq - der)
	M.PANEL_H = math.max(240, alto - M.MARGEN - arr - aba)
		-- La ventana flotante que dibuja el host reserva ~30 px de sombra/margen
	-- que `noctalia.outputs()` no reporta: sin descontarlos, el último bloque
	-- de cada vista quedaba debajo del borde (compose, events).
	M.CONTENT_H = math.max(240, M.PANEL_H - M.TOPBAR_H - M.BODY_PAD * 2 - M.BODY_SLACK)
	M.CARD_W = math.max(150, math.floor((M.PANEL_W - M.SIDEBAR_W - M.BODY_PAD * 2 - 8 - M.CONTENT_PAD * 2 - M.CARD_GAP * 4) / 5))
end

-- Alto útil del área de contenido, descontado el padding y lo que ocupe el
-- encabezado de la vista.
function M.viewport(extra: number): number
	return math.max(160, M.CONTENT_H - M.CONTENT_PAD * 2 - extra)
end

-- Ancho del área de contenido: el scroll no acota a sus hijos, así que las
-- filas de una tabla declaran este ancho para alinear con la cabecera.
function M.contentWidth(): number
	return math.max(320, M.PANEL_W - M.SIDEBAR_W - M.BODY_PAD * 2 - 8 - M.CONTENT_PAD * 2)
end

return M