-- Layout automático para los plugins b3l0w.
--
-- La API de plugins de Noctalia NO expone medición: no hay `measure()` ni
-- `getSize()`. Un script no puede preguntar "¿cuánto mide esta card?".
-- Por eso el layout automático se PIDE al host, no se calcula:
--
-- = fixed-height panel =
--
--   - `align = "stretch"` encadenado: los hijos heredan el ancho del padre.
--   - el manifest declara alto numérico (640/860): la superficie NO sigue al
--     contenido, así que el cuerpo se calcula con `panel_size.bodyHeight`.
--   - los `ui.scroll` llevan un `height` numérico (el viewport): con
--     `flexGrow = 1` el viewport crece con el contenido y la rueda nunca
--     scrollea.
--
-- Este módulo NO inventa tamaños: decide si un control pide su ancho o lo
-- hereda del padre.

local M: any = {}

-- ── el alto del cromo ────────────────────────────────────────────────

-- El cromo (cabecera + pestañas + pie) es el único alto estimado que
-- queda: hay que descontarlo del viewport del scroll.
--
-- Se calcula POR PARTES y de sobra: si la estimación se queda corta, la
-- última fila queda tapada y no hay forma de llegar a ella; si sobra, hay
-- un hueco vacío abajo, que es un fallo mucho menos grave.
function M.chrome(parts: { number }): number
	local total = 0
	for _, alto in ipairs(parts) do
		total = total + alto
	end
	return total
end

-- ── el ancho ─────────────────────────────────────────────────────────

-- El ancho de la SUPERFICIE (la raíz del render): SIEMPRE explícito.
-- Sin él la raíz mide por contenido y toda la cadena de anchos se rompe:
-- las columnas miden por lo que miden sus hijos, el `flexGrow` no reparte
-- (el host sólo reparte con ancho conocido) y cada fila queda de un ancho
-- distinto.
function M.width(declarado: number): number
	return declarado
end


-- Un texto que se recorta con elipsis en vez de empujar el ancho.
function M.ellipsis(texto: any, maximo: number): string
	local t = tostring(texto or "")
	if #t <= maximo then
		return t
	end
	return t:sub(1, math.max(1, maximo - 1)) .. "…"
end

-- Un label con elipsis y sin ancho fijo: el host recorta y el padre
-- puede encojerlo (minWidth = 0 en el padre flexible).
function M.text(texto: any, props: any): any
	local p = type(props) == "table" and props or {}
	p.text = tostring(texto or "")
	p.maxLines = p.maxLines or 1
	return p
end

-- ── columnas de ancho fijo ───────────────────────────────────────────
--
-- `ui.label` NO tiene ancho fijo: el host descarta el `width` de un label
-- (`label.h`: "Flex ignores preset setSize()") y el reconciler ni siquiera
-- le aplica `minWidth` (sólo `maxWidth`). Por eso las filas con varias
-- columnas quedaban escalonadas: cada label mide su texto y la columna
-- arrancaba en una x distinta en cada fila.
--
-- La forma que SÍ funciona: un FLEX con `width`. El reconciler traduce
-- `width` de un row/column a `minWidth = maxWidth = width`
-- (`ui_tree_reconciler.cpp:1553`), así que el flex mide EXACTO ese ancho.
function M.colProps(ancho: number): any
	return { width = ancho, align = "stretch", gap = 0 }
end

-- Las props de un label dentro de una celda.
function M.celdaProps(texto: any, props: any): any
	local p = type(props) == "table" and props or {}
	p.text = tostring(texto or "")
	p.maxLines = 1
	return p
end

-- ── el scroll: viewport automático vs. declarado ──────────────────────
--
-- El síntoma "la lista no se ve completa y scrollea aunque haya espacio":
-- el scroll llevaba un `height` calculado a mano, más chico que el espacio
-- real. En automático el scroll NO lleva alto: toma el espacio sobrante
-- del padre (`flexGrow`), así que si la lista entra no hay scroll y si no
-- entra scrollea de verdad.
--
-- OJO: `flexGrow` reparte en el eje principal del padre. El padre del
-- scroll tiene que ser una `column` con alto conocido; dentro de un `row`
-- crecería en ancho.
function M.scrollExtra(base: number, alturaFija: boolean?): any
	-- El viewport del scroll, en dos modos:
	--
	-- - Panel de alto fijo: el scroll lleva SÓLO `height` numérico, el alto
	--   del cuerpo menos el cromo. Es el modo de kanban (640/860).
	-- - Un contenedor con alto conocido puede usar `flexGrow = 1` y sin
	--   `height` para llenar el espacio sobrante.
	--
	-- NO combinar `height` con `flexGrow`: el host reparte el eje principal
	-- del padre y el scroll termina con un viewport más chico que su
	-- `height` → el contenido se recorta (la última fila del contenedor
	-- salía cortada por la mitad, con los botones de acción mutilados).
	--
	-- `alturaFija` lo decide el panel, no el layout: `lib/layout.luau` es puro.
	if alturaFija == true then
		return { flexGrow = 1 }
	end
	return { height = base }
end

-- Merge de dos tablas de props (Luau no lo trae).
function M.merge(a: any, b: any): any
	local salida: any = {}
	for _, tabla in ipairs({ a, b }) do
		if type(tabla) == "table" then
			for clave, valor in pairs(tabla) do
				salida[clave] = valor
			end
		end
	end
	return salida
end

return M
