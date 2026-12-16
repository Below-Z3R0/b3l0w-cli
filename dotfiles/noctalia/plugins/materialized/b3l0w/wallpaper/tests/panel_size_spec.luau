--!nocheck
-- Spec de la geometría pura. El runner inlina keys + panel_size.

local checks = 0

local function eq(actual: any, expected: any, label: string)
	checks += 1
	if actual ~= expected then
		error(label .. ": esperaba " .. tostring(expected) .. ", obtuve " .. tostring(actual), 2)
	end
end

local function ok(condition: boolean, label: string)
	checks += 1
	if not condition then
		error(label, 2)
	end
end

-- ── escalera ───────────────────────────────────────────────────────────

local tiers = size.tiers()
eq(#tiers, 12, "escalera: 12 escalones entre 800 y 1900")
eq(tiers[1], 800, "escalera: primer escalón")
eq(tiers[#tiers], 1900, "escalera: último escalón")
eq(tiers[2] - tiers[1], 100, "escalera: paso de 100 px")
eq(size.MIN_W, 800, "escalera: MIN_W")
eq(size.MAX_W, 1900, "escalera: MAX_W")
eq(size.STEP, 100, "escalera: STEP")
eq(size.BASE_W, 1500, "escalera: escalón base")

-- La copia no expone la tabla interna.
local copia = size.tiers()
copia[1] = 0
eq(size.tiers()[1], 800, "escalera: tiers() devuelve copia")

-- Todo escalón es punto fijo de tierFor.
local alineados = true
for _, width in ipairs(tiers) do
	if size.tierFor(width) ~= width then
		alineados = false
	end
end
ok(alineados, "escalera: cada escalón es punto fijo de tierFor")

-- ── tierFor ────────────────────────────────────────────────────────────

eq(size.tierFor(799), 800, "tierFor: recorte inferior")
eq(size.tierFor(800), 800, "tierFor: borde inferior")
eq(size.tierFor(801), 900, "tierFor: redondeo hacia arriba")
eq(size.tierFor(1001), 1100, "tierFor: segundo escalón superior")
eq(size.tierFor(1500), 1500, "tierFor: escalón base")
eq(size.tierFor(1501), 1600, "tierFor: apenas encima del base")
eq(size.tierFor(2500), 1900, "tierFor: recorte superior")

-- ── entryFor ───────────────────────────────────────────────────────────

eq(size.entryFor(1500), "b3l0w/wallpaper:panel", "entryFor: el base es la entrada histórica")
eq(size.entryFor(800), "b3l0w/wallpaper:panel_w800", "entryFor: escalón oculto")
eq(size.entryFor(1900), "b3l0w/wallpaper:panel_w1900", "entryFor: último escalón")

local unicos: { [string]: boolean } = {}
local distintos = true
for _, width in ipairs(tiers) do
	local entry = size.entryFor(width)
	if unicos[entry] then
		distintos = false
	end
	unicos[entry] = true
end
ok(distintos, "entryFor: una entrada distinta por escalón")
ok(unicos["b3l0w/wallpaper:panel"] == true, "entryFor: el base usa base_panel")

-- ── celdas ─────────────────────────────────────────────────────────────

eq(size.maxCellIn(1500, 5, 8), 274, "maxCellIn: 5 celdas en el panel base")
eq(size.maxCellIn(1500, 3, 8), 462, "maxCellIn: 3 celdas entran más anchas")
eq(size.maxCellIn(1500, 5, 4), 277, "maxCellIn: menos gap, más celda")
eq(size.maxCellIn(800, 5, 100), 80, "maxCellIn: piso de 80 px")
eq(size.maxCard(5, 8), 354, "maxCard: tope con 5 celdas")
eq(size.maxCard(3, 8), 596, "maxCard: tope con 3 celdas")

-- ── carrusel ───────────────────────────────────────────────────────────

-- Carrusel 2.0: la central manda y las laterales encogen con la distancia,
-- así que el panel es el que pide la TIRA (no el reparto de celdas iguales).
local w5, c5 = size.carousel(5, 8, 0, 0)
eq(w5, 1300, "carousel: 5 cartas (central 268) entran en 1300")
eq(c5, 268, "carousel: la central automática")

local w3, c3 = size.carousel(3, 8, 0, 0)
eq(w3, 900, "carousel: 3 cartas piden un panel más chico")
eq(c3, 268, "carousel: la central automática no cambia al pasar a 3")

local wide_w, wide_c = size.carousel(5, 8, 300, 0)
eq(wide_w, 1400, "carousel: central ancha estira el panel")
eq(wide_c, 300, "carousel: la central pedida se respeta")

local huge_w, huge_c = size.carousel(5, 8, 9999, 0)
eq(huge_w, 1900, "carousel: el panel no pasa del máximo")
eq(huge_c, 666, "carousel: la central se recorta al tope del panel más ancho")

local fixed_w, fixed_c = size.carousel(5, 8, 0, 1200)
eq(fixed_w, 1200, "carousel: panel_w fijado manda")
eq(fixed_c, 268, "carousel: la central se respeta en el ancho fijado")

local odd_w, odd_c = size.carousel(5, 8, 0, 1350)
eq(odd_w, 1400, "carousel: panel_w no alineado sube al escalón")
eq(odd_c, 268, "carousel: la central no cambia con el panel no alineado")

-- ── carrusel 2.0: la geometría completa ────────────────────────────────

-- La ventana: `2*half + 1` cartas, la central en el medio.
local panel, central, widths, half = size.carouselLayout(5, 15, 0, 1900, 15, 50)
eq(panel, 1900, "carouselLayout: el panel pedido manda")
eq(central, 268, "carouselLayout: la central automática")
eq(half, 2, "carouselLayout: 5 cartas = 2 a cada lado")
eq(#widths, 5, "carouselLayout: la ventana tiene 5 anchos")
eq(widths[3], central, "carouselLayout: el ancho del medio es la central")
ok(widths[2] < widths[3] and widths[3] > widths[4], "carouselLayout: las laterales encogen con la distancia")
eq(widths[1], widths[5], "carouselLayout: la ventana es simétrica")
ok(widths[1] <= widths[2], "carouselLayout: el ancho decrece con la distancia")

-- 9 slots en el panel más ancho: la tira completa entra (con caída 20).
local p9, c9, w9, h9 = size.carouselLayout(9, 15, 0, 1900, 20, 50)
eq(h9, 4, "carouselLayout: 9 cartas = 4 a cada lado")
eq(#w9, 9, "carouselLayout: la ventana de 9 cartas")
local suma9 = 0
for _, width in ipairs(w9) do
	suma9 += width
end
ok(suma9 + 8 * 15 <= size.stripBudget(1900), "carouselLayout: la tira de 9 entra en 1900")

-- 9 slots en un panel chico: se recorta la ventana (mínimo 3 cartas), NO se
-- encogen todas.
local _, c_chico, w_chico, h_chico = size.carouselLayout(9, 15, 0, 1000, 15, 50)
eq(h_chico, 1, "carouselLayout: la ventana se recorta a 1 por lado")
eq(#w_chico, 3, "carouselLayout: la ventana mínima son 3 cartas")
eq(c_chico, 268, "carouselLayout: la central no se encoge al recortar")
local suma_chica = 0
for _, width in ipairs(w_chico) do
	suma_chica += width
end
ok(suma_chica + 2 * 15 <= size.stripBudget(1000), "carouselLayout: la ventana recortada entra")

-- La central pedida manda: con `card_w` el ancho del medio es ese.
local _, c500, w500 = size.carouselLayout(3, 15, 500, 1900, 20, 50)
eq(c500, 500, "carouselLayout: la central pedida se respeta")
eq(w500[2], 500, "carouselLayout: el ancho del medio es la central pedida")

-- Caída 0: sin arco, las laterales miden igual que la central.
local _, c0, w0 = size.carouselLayout(5, 15, 0, 1900, 0, 50)
for _, width in ipairs(w0) do
	eq(width, c0, "carouselLayout: con caída 0 todas miden igual que la central")
end

-- Piso 100: sin encogimiento (aunque la caída pida más).
local _, c100, w100 = size.carouselLayout(5, 15, 0, 1900, 100, 100)
for _, width in ipairs(w100) do
	eq(width, c100, "carouselLayout: con piso 100 todas miden igual que la central")
end

-- Piso 20: es un piso real (encima de la caída, la escala no baja de 0.2).
eq(size.carouselScale(0, 100, 20), 1, "escala: la central no se encoge")
eq(size.carouselScale(20, 100, 20), 0.2, "escala: el piso 20 se respeta")
ok(size.carouselScale(3, 100, 50) >= 0.5, "escala: el piso 50 se respeta")
ok(size.carouselScale(1, 100, 50) < 1, "escala: con caída 100 la lateral encoge")

-- El tope del control de ancho: la central que entra con TODA la ventana.
eq(size.maxCentralIn(1500, 5, 15, 15, 50), 324, "maxCentralIn: 5 cartas en 1500")
eq(size.maxCentralIn(1500, 3, 15, 15, 50), 512, "maxCentralIn: 3 cartas entran más anchas")
eq(size.maxCentralIn(1500, 9, 15, 15, 50), 195, "maxCentralIn: 9 cartas entran más angostas")
local tope = size.maxCentralIn(1500, 5, 15, 15, 50)
local _, _, w_tope, h_tope = size.carouselLayout(5, 15, tope, 1500, 15, 50)
eq(h_tope, 2, "maxCentralIn: con el tope entran las 5 cartas")
local suma_tope = 0
for _, width in ipairs(w_tope) do
	suma_tope += width
end
ok(suma_tope + 4 * 15 <= size.stripBudget(1500), "maxCentralIn: la tira del tope entra")

-- El lift: la central es la más alta del arco y las laterales se levantan
-- menos (o nada, en el borde).
eq(size.carouselLift(0, 100, 20, 50, 4), 80, "lift: la central sube 80 px")
ok(size.carouselLift(1, 100, 20, 50, 4) > 0, "lift: la lateral también se levanta")
ok(size.carouselLift(1, 100, 20, 50, 4) < 80, "lift: la lateral sube menos que la central")
eq(size.carouselLift(4, 100, 20, 50, 4), 0, "lift: el borde del arco no se levanta")
eq(size.carouselLift(0, 0, 20, 50, 4), 0, "lift: sin lift no hay arco")

-- ── tira completa (sin tarjeta cortada) ────────────────────────────────

eq(size.strip(5, 8, 274), 5 * 274 + 4 * 8, "strip: celdas más gaps")
eq(size.stripBudget(1500), 1500 - 2 * 16 - 12 - 2 * 26, "stripBudget: padding, recorte y zonas")
eq(size.fits(1500, 5, 8, 274), true, "fits: 5x274 entra en 1500")
eq(size.fits(1500, 5, 8, 400), false, "fits: 5x400 no entra en 1500")

for _, width in ipairs({ 800, 1000, 1500 }) do
	for _, slots in ipairs({ 3, 5 }) do
		local cell = size.maxCellIn(width, slots, 8)
		ok(size.fits(width, slots, 8, cell), "tira: el tope de celda entra (" .. width .. "px, " .. slots .. " slots)")
		-- Un pedido absurdo se recorta hasta que la tira entra.
		local fit = size.fitStrip(width, slots, 8, 9999, 48)
		ok(size.fits(width, slots, 8, fit), "fitStrip: recorta hasta entrar (" .. width .. "px, " .. slots .. " slots)")
		ok(fit <= 9999 and fit >= 48, "fitStrip: respeta el piso de 48")
	end
end

local mid = size.fitStrip(1500, 5, 8, 268, 48)
eq(mid, 268, "fitStrip: un ancho que entra no se toca")
eq(size.fitStrip(1500, 5, 8, 300, 48), 274, "fitStrip: achica el pedido que no entra")
eq(size.fitStrip(800, 3, 8, 268, 48), 229, "fitStrip: 3 celdas se achican en 800")

-- Gap real (0 y 100) tampoco deja la tira afuera.
for _, gap in ipairs({ 0, 100 }) do
	local fit = size.fitStrip(800, 5, gap, 300, 48)
	ok(size.fits(800, 5, gap, fit), "fitStrip: gap " .. gap .. " entra")
end

-- ── alto de tarjeta ────────────────────────────────────────────────────

-- El `fixed` del usuario manda SIEMPRE, también en minimal: el recorte a 140
-- es sólo del alto automático. Si esto se rompe, el slider de alto no hace nada.
eq(size.CARD_MIN_H, 40, "alto: piso del control")
eq(size.CARD_MAX_H, 560, "alto: tope del control (Carrusel 2.0 lo sube a 560)")
eq(size.CARD_RATIO, 9 / 16, "alto: relación 16:9")
eq(size.MINIMAL_AUTO_H, 140, "alto: tope del auto en minimal")
eq(size.MINIMAL_CARD_MAX, size.MINIMAL_AUTO_H, "alto: alias histórico del tope del auto")
eq(size.cardHeight(268, 420, true), 420, "alto: fixed 420 manda en minimal")
eq(size.cardHeight(268, 420, false), 420, "alto: fixed 420 manda en full")
eq(size.cardHeight(268, 60, true), 60, "alto: fixed 60 se respeta en minimal")
eq(size.cardHeight(268, 300, true), 300, "alto: fixed intermedio se respeta en minimal")
eq(size.cardHeight(268, 561, true), 560, "alto: fixed se acota a CARD_MAX_H")
eq(size.cardHeight(268, 40, true), 40, "alto: fixed en el piso se respeta")
eq(size.cardHeight(268, 0, true), 140, "alto: auto minimal recortado a 140")
eq(size.cardHeight(800, 0, true), 140, "alto: auto ancho en minimal también recorta")
eq(size.cardHeight(268, 0, false), 150, "alto: auto full = 9:16 del ancho")
eq(size.cardHeight(48, 0, false), size.CARD_MIN_H, "alto: el auto no baja del piso")
eq(size.cardHeight(1, 0, false), size.CARD_MIN_H, "alto: ancho degenerado cae al piso")
eq(size.cardHeight(800, 0, false), 450, "alto: auto full de 800 = 9:16 (ya no llega al tope)")
eq(size.cardHeight(100, 39, true), 56, "alto: 39 no es fixed, cae al auto")

-- ── alto: matriz del `fixed` (el override manda sobre minimal) ─────────

-- `fixed >= CARD_MIN_H` manda SIEMPRE: minimal no lo recorta, porque el
-- usuario lo eligió y el slider de alto existe para eso. El único recorte es
-- el tope del control (por encima de 560 la tarjeta no entra en el panel).
for _, minimal in ipairs({ true, false }) do
	eq(size.cardHeight(268, 40, minimal), 40, "alto: fixed 40 en el piso (" .. tostring(minimal) .. ")")
	eq(size.cardHeight(268, 41, minimal), 41, "alto: fixed 41 un px sobre el piso no se recorta (" .. tostring(minimal) .. ")")
	eq(size.cardHeight(268, 560, minimal), 560, "alto: fixed 560 en el tope no se toca (" .. tostring(minimal) .. ")")
	eq(size.cardHeight(268, 561, minimal), 560, "alto: fixed 561 se acota al tope (" .. tostring(minimal) .. ")")
	eq(size.cardHeight(268, 900, minimal), 560, "alto: fixed 900 (h viejo del store) se acota (" .. tostring(minimal) .. ")")
	eq(size.cardHeight(268, 2000, minimal), 560, "alto: fixed absurdo se acota (" .. tostring(minimal) .. ")")
end
eq(size.cardHeight(268, 39, true), 140, "alto: 39 no es fixed, cae al auto minimal")

-- El alto fijado no depende del ancho de la celda.
for _, width in ipairs({ 1, 100, 800, 1900 }) do
	eq(size.cardHeight(width, 200, true), 200, "alto: fixed 200 ignora el ancho, minimal (" .. width .. ")")
	eq(size.cardHeight(width, 200, false), 200, "alto: fixed 200 ignora el ancho, full (" .. width .. ")")
end

-- Anchos degenerados: el auto nunca devuelve NaN, negativo ni 0.
for _, width in ipairs({ 0, -1, 0 / 0 }) do
	eq(size.cardHeight(width, 0, false), size.CARD_MIN_H, "alto: ancho " .. tostring(width) .. " cae al piso")
	eq(size.cardHeight(width, 0, true), size.CARD_MIN_H, "alto: ancho " .. tostring(width) .. " cae al piso en minimal")
end

-- El auto minimal queda entre el piso y el tope del auto en todo ancho.
for _, width in ipairs({ 0, 40, 100, 268, 748, 800, 1900 }) do
	local alto = size.cardHeight(width, 0, true)
	ok(alto >= size.CARD_MIN_H and alto <= size.MINIMAL_AUTO_H, "alto: minimal en [" .. size.CARD_MIN_H .. ", 140] (" .. width .. ")")
end

-- ── tope del slider de la grilla ───────────────────────────────────────

eq(size.gridCellIn(800, 0, 8), 376, "gridCellIn: 800 px, gap 0")
eq(size.gridCellIn(800, 8, 8), 372, "gridCellIn: 800 px, gap 8")
eq(size.gridCellIn(1000, 0, 8), 476, "gridCellIn: 1000 px, gap 0")
eq(size.gridCellIn(1000, 8, 8), 472, "gridCellIn: 1000 px, gap 8")
eq(size.gridCellIn(1500, 0, 8), 726, "gridCellIn: 1500 px, gap 0")
eq(size.gridCellIn(1500, 8, 8), 722, "gridCellIn: 1500 px, gap 8")

-- El tope es la celda real: dos celdas más su gap llenan el interior exacto,
-- sin el hueco de 4 px que dejaba la cuenta vieja.
for _, width in ipairs({ 800, 1000, 1500 }) do
	for _, gap in ipairs({ 0, 8 }) do
		local cell = size.gridCellIn(width, gap, 8)
		eq(2 * cell + gap, width - 2 * size.PAD_H - 2 * 8, "gridCellIn: 2 celdas llenan el interior (" .. width .. "/" .. gap .. ")")
	end
end

-- ── grilla ─────────────────────────────────────────────────────────────

eq(size.grid(0), 1500, "grid: automático usa el escalón base")
eq(size.grid(1000), 1000, "grid: respeta su propio ancho")
eq(size.grid(799), 1500, "grid: por debajo del mínimo usa el base")
eq(size.grid(2000), 1900, "grid: por encima del máximo recorta")

-- Invariante: cualquier ancho de grilla sale en la escalera.
local en_escalera = true
for _, panel_w in ipairs({ 0, 850, 1000, 1250, 1500, 1777, 1900 }) do
	local width = size.grid(panel_w)
	if size.tierFor(width) ~= width then
		en_escalera = false
	end
end
ok(en_escalera, "grid: el ancho calculado siempre existe en la escalera")

print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  OK")
