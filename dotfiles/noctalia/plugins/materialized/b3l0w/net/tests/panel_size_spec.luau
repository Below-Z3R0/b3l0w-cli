--!nocheck
-- Spec de la geometría pura del panel. El runner inlina keys, tokens y
-- panel_size antes de este archivo.
--
-- La geometría es el presupuesto de píxeles: cada bloque de la vista pide su
-- alto acá y la lista de pares recibe el leftover. Si estas cuentas cambian,
-- el pie se corta.

local checks = 0
local failures = 0

local function fail(label, detail)
	failures += 1
	print("FALLA: " .. label .. (detail and (": " .. detail) or ""))
end

local function eq(actual, expected, label)
	checks += 1
	if actual ~= expected then
		fail(label, "esperaba " .. tostring(expected) .. ", obtuve " .. tostring(actual))
	end
end

local function ok(condition, label)
	checks += 1
	if not condition then
		fail(label, nil)
	end
end

-- ── la caja por modo ────────────────────────────────────────────────────

eq(size.COMPACT_W, 560, "panel_size: ancho compacto")
eq(size.FLOAT_W, 1180, "panel_size: ancho flotante")
eq(size.COMPACT_H, 720, "panel_size: alto compacto")
eq(size.FLOAT_H, 880, "panel_size: alto flotante")

eq(size.width("compact"), 560, "panel_size: width compacto")
eq(size.width("float"), 1180, "panel_size: width flotante")
eq(size.width("cualquier"), 560, "panel_size: width de un modo desconocido es el compacto")
eq(size.height("compact"), 720, "panel_size: height compacto")
eq(size.height("float"), 880, "panel_size: height flotante")

-- ── el ancho útil y el contenido ─────────────────────────────────────────

eq(size.inner("compact"), 560 - 24, "panel_size: inner descuenta el recorte del host")
eq(size.inner("float"), 1180 - 24, "panel_size: inner del flotante")
eq(size.contentWidth("compact"), 560 - 24 - 12, "panel_size: contentWidth descuenta el padding")
eq(size.contentWidth("float"), 1180 - 24 - 12, "panel_size: contentWidth del flotante")

-- ── el ancho por columna ─────────────────────────────────────────────────

-- El compacto usa todo el contenido: 524.
eq(size.columnWidth("compact"), 524, "panel_size: la columna del compacto es el contenido")
-- El flotante parte en dos: (1156 - 12 - 12) / 2 = 566.
eq(size.columnWidth("float"), 566, "panel_size: la columna del flotante son 566")
eq(size.viewWidth("compact"), 524, "panel_size: la vista del compacto mide 524")
eq(size.viewWidth("float"), 566, "panel_size: la vista del flotante mide 566")

-- Las dos columnas + el gap llenan el contenido del flotante.
eq(
	size.columnWidth("float") * 2 + size.COLUMN_GAP,
	size.contentWidth("float"),
	"panel_size: las dos columnas llenan el flotante sin sobra"
)

-- ── el presupuesto vertical ──────────────────────────────────────────────

-- El compacto: 720 - cromo - 2*padding - 3*gap.
local chrome_compact = size.HEADER_H + size.TABS_H + size.FOOTER_H
eq(chrome_compact, 32 + 30 + 24, "panel_size: el cromo del compacto")
eq(
	size.bodyHeight("compact"),
	720 - chrome_compact - 2 * tokens.layout.panelPadding - 3 * tokens.layout.gap,
	"panel_size: bodyHeight del compacto descuenta cromo, padding y gaps"
)

-- El flotante: 880 - cromo - 2*padding - 3*gap (la fila de chips, no la de tabs).
local chrome_float = size.HEADER_H + size.CHIPS_H + size.FOOTER_H
eq(chrome_float, 32 + 24 + 24, "panel_size: el cromo del flotante")
eq(
	size.bodyHeight("float"),
	880 - chrome_float - 2 * tokens.layout.panelPadding - 3 * tokens.layout.gap,
	"panel_size: bodyHeight del flotante"
)

-- La vista del flotante pierde el título de columna y su gap.
eq(
	size.viewHeight("float"),
	size.bodyHeight("float") - size.COLUMN_HEAD_H - tokens.layout.gap,
	"panel_size: viewHeight del flotante descuenta el título de columna"
)
eq(size.viewHeight("compact"), size.bodyHeight("compact"), "panel_size: viewHeight del compacto es el cuerpo")

-- ── los altos de las piezas ──────────────────────────────────────────────

eq(size.SELF_H, 78, "panel_size: alto del nodo local")
eq(size.SELF_H_HEALTH, 96, "panel_size: el nodo local con avisos de salud")
eq(size.METRIC_H, 54, "panel_size: alto de una métrica")
eq(size.NC_H, 62, "panel_size: alto del netcheck compacto con reporte")
eq(size.NC_H_FLOAT, 86, "panel_size: alto del netcheck flotante con reporte")
eq(size.NC_RUN_H, 46, "panel_size: alto del netcheck corriendo")
eq(size.NC_ERR_H, 52, "panel_size: alto del netcheck con error")
eq(size.NC_NONE_H, 50, "panel_size: alto del netcheck sin medir")
eq(size.BANNER_H, 50, "panel_size: alto del banner")
eq(size.PEERS_HEAD_H, 26, "panel_size: alto de la cabecera de pares")
eq(size.GAP, 6, "panel_size: gap")
eq(size.COLUMN_GAP, 12, "panel_size: gap entre columnas")
eq(size.COLUMN_HEAD_H, 22, "panel_size: alto del título de columna")
eq(size.MIN_VIEWPORT, 96, "panel_size: viewport mínimo de la lista")

eq(size.selfHeight(), 78, "panel_size: selfHeight")
eq(size.selfHeight(true), 96, "panel_size: selfHeight con avisos de salud")
eq(size.metricHeight(), 54, "panel_size: metricHeight")
eq(size.bannerHeight(false), 0, "panel_size: sin banner no hay alto")
eq(size.bannerHeight(true), 50, "panel_size: con banner, el alto del banner")
eq(size.netcheckHeight("none"), 50, "panel_size: netcheck sin medir")
eq(size.netcheckHeight("running"), 46, "panel_size: netcheck corriendo")
eq(size.netcheckHeight("error"), 52, "panel_size: netcheck con error")
eq(size.netcheckHeight("report", "compact"), 62, "panel_size: netcheck con reporte en el compacto")
eq(size.netcheckHeight("report", "float"), 86, "panel_size: netcheck con reporte en el flotante")

-- ── las preferencias ─────────────────────────────────────────────────────

-- 4 filas: cabecera 16 + 4*22 + 4 gaps de 4 + 2*8 de padding.
eq(size.prefsHeight(4, 0), 16 + 4 * 22 + 4 * 4 + 16, "panel_size: prefsHeight de cuatro filas")
eq(size.prefsHeight(4, 0), 136, "panel_size: prefsHeight de cuatro filas, número")
eq(size.prefsHeight(5, 0), 16 + 5 * 22 + 5 * 4 + 16, "panel_size: prefsHeight con rutas anunciadas")
-- El selector de salida agrega filas de botón, no de ajuste.
eq(size.prefsHeight(4, 2), 16 + 4 * 22 + 2 * 26 + 6 * 4 + 16, "panel_size: prefsHeight con el selector de salida")

-- ── la fila de par ──────────────────────────────────────────────────────

-- La densidad cambia el alto de la fila Y el gap de la lista.
ok(size.peerHeight("compact") < size.peerHeight("cozy"), "panel_size: la densidad cambia el alto del par")
ok(size.peerHeight("cozy") < size.peerHeight("comfortable"), "panel_size: la densidad cómoda+ es más alta")
ok(size.peerGap("compact") < size.peerGap("comfortable"), "panel_size: la densidad cambia el gap de la lista")
eq(size.peerHeight("desconocida"), size.peerHeight("cozy"), "panel_size: densidad desconocida cae a la cómoda")
eq(size.peerGap("desconocida"), size.peerGap("cozy"), "panel_size: gap desconocido cae a la cómoda")
eq(size.peerHeight(nil), size.peerHeight("cozy"), "panel_size: sin densidad, la cómoda")

-- El alto del par sale de su contenido, no de una constante.
eq(
	size.peerHeight("cozy"),
	size.peerRowHeight("cozy") + 2 * size.LINE_H + 2 * size.peerCardGap("cozy") + 2 * tokens.layout.cardPaddingV,
	"panel_size: el alto del par se deriva de su contenido"
)

-- ── el alto de las cards de Sunshine ─────────────────────────────────────

eq(size.sunUnitHeight("compact"), size.SUN_UNIT_H, "panel_size: la unit compacta")
eq(size.sunUnitHeight("float"), size.SUN_UNIT_H_FLOAT, "panel_size: la unit del flotante")
eq(size.sunPortsHeight("float"), size.SUN_PORTS_H_FLOAT, "panel_size: los puertos del flotante")
eq(size.sunEncoderHeight("float"), size.SUN_ENCODER_H_FLOAT, "panel_size: el encoder del flotante")
eq(size.sunSessionHeight("float"), size.SUN_SESSION_H_FLOAT, "panel_size: la sesión del flotante")
ok(size.sunConfigHeight(0, "compact") < size.sunConfigHeight(4, "compact"), "panel_size: la config crece con los avisos")

-- ── el leftover ──────────────────────────────────────────────────────────

-- Lo que queda después de los bloques fijos: el viewport de la lista.
eq(size.remaining(600, 300, 4), 600 - 300 - 4 * size.GAP, "panel_size: remaining descuenta los gaps")
eq(size.remaining(600, 590, 4), 0, "panel_size: remaining nunca es negativo")

-- ── el ancho de una métrica ──────────────────────────────────────────────

eq(size.metricWidth(524, 2), math.floor((524 - 6) / 2), "panel_size: dos métricas en el compacto")
eq(size.metricWidth(566, 2), math.floor((566 - 6) / 2), "panel_size: dos métricas en la columna")
eq(size.metricWidth(524, 0), 524, "panel_size: sin métricas, el ancho entero")

-- ── el saneo de números ─────────────────────────────────────────────────

eq(size.clampNumber(5, 1, 10), 5, "panel_size: clamp deja el valor dentro")
eq(size.clampNumber(50, 1, 10), 10, "panel_size: clamp recorta por arriba")
eq(size.clampNumber(-5, 1, 10), 1, "panel_size: clamp recorta por abajo")
eq(size.clampNumber(0 / 0, 1, 10), 1, "panel_size: clamp de un NaN cae al mínimo")
eq(size.clampNumber(math.huge, 1, 10), 1, "panel_size: clamp de un infinito cae al mínimo")
eq(size.clampNumber(-math.huge, 1, 10), 1, "panel_size: clamp de un infinito negativo cae al mínimo")
eq(size.clampNumber(7, 1), 7, "panel_size: clamp sin máximo")

print("checks: " .. tostring(checks))
print("fallas: " .. tostring(failures))
