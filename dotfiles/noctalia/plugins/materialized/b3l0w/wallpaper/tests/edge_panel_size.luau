--!nocheck
-- Spec de borde de la geometría pura (panel_size). El runner inlina keys y
-- panel_size. Las fallas se acumulan y se reportan juntas al final.

local checks = 0
local fallas: { string } = {}

local function check(condition: boolean, label: string)
	checks += 1
	if not condition then
		fallas[#fallas + 1] = label
	end
end

local function eq(actual: any, expected: any, label: string)
	checks += 1
	if actual ~= expected then
		fallas[#fallas + 1] = label .. " (esperaba " .. tostring(expected) .. ", obtuve " .. tostring(actual) .. ")"
	end
end

-- Un número usable como ancho: finito, entero, no NaN.
local function sano(value: any, minimo: number, maximo: number): boolean
	return type(value) == "number"
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
		and math.floor(value) == value
		and value >= minimo
		and value <= maximo
end

local tiers = size.tiers()
local function en_escalera(width: number): boolean
	for _, tier in ipairs(tiers) do
		if tier == width then
			return true
		end
	end
	return false
end

-- ── escalera y tierFor ─────────────────────────────────────────────────

eq(#tiers, 12, "escalera: 12 escalones")
eq(tiers[1], 800, "escalera: arranca en 800")
eq(tiers[#tiers], 1900, "escalera: termina en 1900")

local puntos = { 0, 1, 799, 800, 801, 849, 850, 851, 899, 900, 1001, 1500, 1899, 1900, 1901, 100000, -1000 }
for _, width in ipairs(puntos) do
	local tier = size.tierFor(width)
	check(sano(tier, size.MIN_W, size.MAX_W), "tierFor(" .. width .. "): devuelve un ancho sano")
	check(en_escalera(tier), "tierFor(" .. width .. "): devuelve un escalón existente")
end

eq(size.tierFor(0), 800, "tierFor: 0 px al mínimo")
eq(size.tierFor(1), 800, "tierFor: 1 px al mínimo")
eq(size.tierFor(799), 800, "tierFor: 799 px al mínimo")
eq(size.tierFor(800), 800, "tierFor: 800 es punto fijo")
eq(size.tierFor(801), 900, "tierFor: 801 sube al escalón siguiente")
eq(size.tierFor(849), 900, "tierFor: 849 sube al escalón siguiente")
eq(size.tierFor(850), 900, "tierFor: 850 es punto fijo")
eq(size.tierFor(851), 900, "tierFor: 851 sigue en 900")
eq(size.tierFor(899), 900, "tierFor: 899 sigue en 900")
eq(size.tierFor(900), 900, "tierFor: 900 es punto fijo")
eq(size.tierFor(1001), 1100, "tierFor: 1001 sube al escalón siguiente")
eq(size.tierFor(1899), 1900, "tierFor: 1899 sube al máximo")
eq(size.tierFor(1900), 1900, "tierFor: 1900 es punto fijo")
eq(size.tierFor(1901), 1900, "tierFor: 1901 se recorta al máximo")
eq(size.tierFor(100000), 1900, "tierFor: 100000 se recorta al máximo")
eq(size.tierFor(-1000), 800, "tierFor: negativo al mínimo")
eq(size.tierFor(0 / 0), 1900, "tierFor: NaN no devuelve NaN (cae al tope)")

-- ── entryFor: un id declarado por escalón ──────────────────────────────

local declaradas: { [string]: boolean } = { ["b3l0w/wallpaper:panel"] = true }
for width = size.MIN_W, size.MAX_W, size.STEP do
	if width ~= size.BASE_W then
		declaradas["b3l0w/wallpaper:panel_w" .. tostring(width)] = true
	end
end

local total_declaradas = 0
for _ in pairs(declaradas) do
	total_declaradas += 1
end
eq(total_declaradas, 12, "entryFor: la escalera declara 12 entradas (base + 11 ocultas)")

for _, width in ipairs(tiers) do
	local entry = size.entryFor(width)
	check(declaradas[entry] == true, "entryFor(" .. width .. "): apunta a una entrada declarada")
	eq(
		entry,
		width == size.BASE_W and "b3l0w/wallpaper:panel" or ("b3l0w/wallpaper:panel_w" .. tostring(width)),
		"entryFor: id del escalón " .. tostring(width)
	)
end

for _, width in ipairs({ 0, 333, 777, 1234, 1501, 1899, 5000 }) do
	local entry = size.entryFor(size.tierFor(width))
	check(declaradas[entry] == true, "entryFor(tierFor(" .. width .. ")): entrada declarada")
end

-- ── maxCellIn / maxCard ────────────────────────────────────────────────

eq(size.maxCellIn(1500, 5, 8), 274, "maxCellIn: 5 celdas en el panel base")
eq(size.maxCellIn(1500, 3, 8), 462, "maxCellIn: 3 celdas entran más anchas")
eq(size.maxCellIn(1500, 5, -8), 287, "maxCellIn: gap negativo no rompe la cuenta")
eq(size.maxCellIn(1500, 1, 8), 1404, "maxCellIn: una celda ocupa todo el ancho útil")
eq(size.maxCellIn(800, 5, 100), 80, "maxCellIn: piso de 80 px")
eq(size.maxCellIn(800, 99, 100), 80, "maxCellIn: piso con 99 celdas")
eq(size.maxCellIn(1500, -2, 8), 80, "maxCellIn: slots negativos caen al piso")
eq(size.maxCard(5, 8), 354, "maxCard: tope con 5 celdas")
eq(size.maxCard(3, 8), 596, "maxCard: tope con 3 celdas")

-- FALLA ABIERTA (edge-size-1): `available / slots` sin guarda. Con slots = 0 la
-- división es por cero y la función devuelve infinito, que el panel usaría como
-- ancho de tarjeta. `panel.luau:925` pasa `carouselSlots()` directo.
local cero = size.maxCellIn(1500, 0, 8)
check(cero ~= math.huge and cero == cero, "maxCellIn: slots 0 no puede devolver infinito (panel_size.luau:73)")
eq(cero, 80, "maxCellIn: slots 0 cae al piso de 80 px")
check(size.maxCard(0, 8) ~= math.huge, "maxCard: slots 0 no puede devolver infinito (panel_size.luau:77)")

-- ── carousel: valores puntuales ────────────────────────────────────────
--
-- Carrusel 2.0: la central manda y las laterales encogen con la distancia.
-- El panel es el que pide la tira y el `slots` se normaliza a un impar entre
-- 3 y 9 (1 y 2 son 3 cartas; 99 es 9).

local w5, c5 = size.carousel(5, 8, 0, 0)
eq(w5, 1300, "carousel(5): panel automático")
eq(c5, 268, "carousel(5): la central automática")

local w3, c3 = size.carousel(3, 8, 0, 0)
eq(w3, 900, "carousel(3): panel más chico")
eq(c3, 268, "carousel(3): la central automática no cambia")

local w1, c1 = size.carousel(1, 8, 0, 0)
eq(w1, 900, "carousel(1): un slot se normaliza a 3")
eq(c1, 268, "carousel(1): central automática")

local w2, c2 = size.carousel(2, 8, 0, 0)
eq(w2, 900, "carousel(2): dos slots se normalizan a 3")
eq(c2, 268, "carousel(2): central automática")

local w99, c99 = size.carousel(99, 8, 0, 0)
eq(w99, 1900, "carousel(99): el panel se va al máximo")
eq(c99, 268, "carousel(99): la central no baja (la ventana se recorta)")

local wf, cf = size.carousel(5, 8, 0, 1900)
eq(wf, 1900, "carousel: panel_w en el máximo")
eq(cf, 268, "carousel: la central se respeta en 1900")

local wf2, cf2 = size.carousel(5, 8, 0, 100000)
eq(wf2, 1900, "carousel: panel_w absurdo se recorta")
eq(cf2, 268, "carousel: misma central con panel_w absurdo")

local wg, cg = size.carousel(5, -8, 0, 0)
eq(wg, 1300, "carousel: gap negativo no achica el panel")
eq(cg, 268, "carousel: gap negativo no toca la central automática")

local w0, c0 = size.carousel(5, 8, 0, 0)
eq(w0, 1300, "carousel: card_w 0 usa la central automática")
local w1c, c1c = size.carousel(5, 8, 1, 0)
eq(w1c, 1300, "carousel: card_w 1 cae bajo el mínimo de 80 y usa la automática")
eq(c1c, 268, "carousel: card_w 1 no fija la central")
local wbig, cbig = size.carousel(5, 8, 5000, 0)
eq(wbig, 1900, "carousel: card_w absurdo lleva el panel al máximo")
eq(cbig, 666, "carousel: card_w absurdo se recorta al tope")

-- FALLA ABIERTA (edge-size-1, misma causa): con panel_w fijado la rama devuelve
-- `ceiling` = maxCellIn(...) sin guarda; con slots 0 la celda sale infinita.
local wfix0, cfix0 = size.carousel(0, 8, 0, 1200)
eq(wfix0, 1200, "carousel slots 0: el panel fijado manda")
check(cfix0 ~= math.huge and cfix0 == cfix0, "carousel: la celda con slots 0 no puede ser infinita (panel_size.luau:91)")

-- ── carousel 2.0: topes y entradas degeneradas ─────────────────────────

-- Los slots se normalizan a un impar entre 3 y 9.
eq(size.carouselSlots(0), 3, "carouselSlots: 0 cae al piso de 3")
eq(size.carouselSlots(1), 3, "carouselSlots: 1 es 3")
eq(size.carouselSlots(2), 3, "carouselSlots: 2 es 3")
eq(size.carouselSlots(3), 3, "carouselSlots: 3 es 3")
eq(size.carouselSlots(4), 5, "carouselSlots: 4 sube a 5")
eq(size.carouselSlots(6), 7, "carouselSlots: 6 sube a 7")
eq(size.carouselSlots(8), 9, "carouselSlots: 8 sube a 9")
eq(size.carouselSlots(9), 9, "carouselSlots: 9 es 9")
eq(size.carouselSlots(10), 9, "carouselSlots: 10 se recorta a 9")
eq(size.carouselSlots(99), 9, "carouselSlots: 99 se recorta a 9")
eq(size.carouselSlots(-5), 3, "carouselSlots: negativo cae al piso")
eq(size.carouselSlots(0 / 0), 5, "carouselSlots: NaN es el default")
eq(size.carouselSlots(math.huge), 5, "carouselSlots: infinito es el default")

-- El arco: la caída vive entre 0 y 100 y el piso entre 20 y 100.
eq(size.carouselK(0), 0, "carouselK: caída 0 = sin arco")
check(math.abs(size.carouselK(100) - 0.8) < 1e-9, "carouselK: caída 100 = 0.8")
check(size.carouselK(15) > 0.08 and size.carouselK(15) < 0.8, "carouselK: la caída crece con el control")
eq(size.carouselK(-10), 0, "carouselK: negativa = sin arco")
check(math.abs(size.carouselK(1000) - 0.8) < 1e-9, "carouselK: se recorta al tope")
eq(size.carouselMinScale(20), 0.2, "carouselMinScale: el piso es 0.2")
eq(size.carouselMinScale(100), 1, "carouselMinScale: 100 es 1")
eq(size.carouselMinScale(5), 0.2, "carouselMinScale: se recorta al piso")
eq(size.carouselMinScale(1000), 1, "carouselMinScale: se recorta al tope")

-- El lift nunca se sale del rango ni del alto disponible.
eq(size.carouselLift(0, 0, 20, 50, 4), 0, "carouselLift: sin lift no hay arco")
eq(size.carouselLift(0, 100, 20, 50, 4), 80, "carouselLift: el lift máximo es 80 px")
check(size.carouselLift(0, 1000, 20, 50, 4) <= 80, "carouselLift: se recorta al tope")
check(size.carouselLift(0, -5, 20, 50, 4) == 0, "carouselLift: negativo no levanta")
check(size.carouselLift(0, 100, 20, 50, 0) == 0, "carouselLift: sin radio no hay arco")

-- La geometría nunca devuelve números rotos ni anchos imposibles.
local malas_layout: { string } = {}
for _, slots in ipairs({ 1, 3, 5, 9, 99 }) do
	for _, gap in ipairs({ -8, 0, 8, 100 }) do
		for _, card in ipairs({ 0, 1, 80, 268, 5000 }) do
			for _, panel in ipairs({ 0, 799, 800, 1200, 1900, 100000 }) do
				for _, falloff in ipairs({ 0, 15, 100 }) do
					for _, min_scale in ipairs({ 20, 50, 100 }) do
						local w, central, widths, half = size.carouselLayout(slots, gap, card, panel, falloff, min_scale)
						local bien = sano(w, size.MIN_W, size.MAX_W)
							and en_escalera(w)
							and sano(central, 80, size.MAX_W)
							and central <= w
							and half >= 1
							and #widths == 2 * half + 1
						if not bien and #malas_layout < 5 then
							malas_layout[#malas_layout + 1] = "s=" .. slots
								.. " g=" .. gap .. " c=" .. card .. " p=" .. panel
								.. " f=" .. falloff .. " m=" .. min_scale
								.. " -> " .. tostring(w) .. "," .. tostring(central)
						end
					end
				end
			end
		end
	end
end
check(#malas_layout == 0, "carouselLayout: la matriz es sana (" .. table.concat(malas_layout, "; ") .. ")")

-- La tira dibujada siempre entra en el panel que se dibujó.
for _, panel in ipairs({ 800, 1000, 1500, 1900 }) do
	for _, slots in ipairs({ 3, 5, 9 }) do
		local _, _, widths, half = size.carouselLayout(slots, 12, 0, panel, 15, 50)
		local suma = 0
		for _, width in ipairs(widths) do
			suma += width
		end
		check(suma + 2 * half * 12 <= size.stripBudget(panel), "carouselLayout: la tira entra (" .. panel .. " px, " .. slots .. " slots)")
	end
end

-- ── carousel: matriz de sanidad ────────────────────────────────────────

local slots_lista = { 1, 2, 3, 5, 99 }
local gaps = { -8, 0, 8, 100 }
local cards = { 0, 1, 80, 268, 5000 }
local panels = { 0, 799, 800, 1200, 1500, 1900, 100000 }
local combinaciones = 0
local malas: { string } = {}
for _, slots in ipairs(slots_lista) do
	for _, gap in ipairs(gaps) do
		for _, card in ipairs(cards) do
			for _, panel in ipairs(panels) do
				combinaciones += 1
				local width, cell = size.carousel(slots, gap, card, panel)
				local bien = sano(width, size.MIN_W, size.MAX_W)
					and en_escalera(width)
					and sano(cell, 80, size.MAX_W)
					and cell <= width
				if not bien and #malas < 5 then
					malas[#malas + 1] = "s=" .. slots .. " g=" .. gap .. " c=" .. card .. " p=" .. panel
						.. " -> " .. tostring(width) .. "," .. tostring(cell)
				end
			end
		end
	end
end
check(#malas == 0, "carousel: matriz de " .. tostring(combinaciones) .. " combinaciones sana (" .. table.concat(malas, "; ") .. ")")

-- ── grid ───────────────────────────────────────────────────────────────

eq(size.grid(0), 1500, "grid: 0 usa el escalón base")
eq(size.grid(1), 1500, "grid: 1 px usa el escalón base")
eq(size.grid(799), 1500, "grid: bajo el mínimo usa el base")
eq(size.grid(800), 800, "grid: 800 es su propio ancho")
eq(size.grid(1000), 1000, "grid: respeta el escalón pedido")
eq(size.grid(1500), 1500, "grid: base")
eq(size.grid(1900), 1900, "grid: máximo")
eq(size.grid(1901), 1900, "grid: por encima del máximo recorta")
eq(size.grid(100000), 1900, "grid: absurdo recorta al máximo")
eq(size.grid(-5), 1500, "grid: negativo usa el base")
eq(size.grid(0 / 0), 1500, "grid: NaN usa el base")

for _, panel in ipairs({ 0, 1, 799, 800, 850, 1000, 1234, 1900, 1901, 100000 }) do
	local width = size.grid(panel)
	check(sano(width, size.MIN_W, size.MAX_W), "grid(" .. panel .. "): ancho sano")
	check(en_escalera(width), "grid(" .. panel .. "): ancho de la escalera")
end

-- ── alto de tarjeta: entradas degeneradas del `fixed` ──────────────────

-- Un `fixed` que no es alto usable (NaN, negativo, bajo el piso) cae al auto;
-- nunca devuelve NaN ni deja la tarjeta en cero por culpa del override.
for _, fixed in ipairs({ 0 / 0, -1000, -1, 0, 1, 39 }) do
	local alto = size.cardHeight(268, fixed, true)
	check(alto == alto and alto > 0, "cardHeight: fixed " .. tostring(fixed) .. " cae a un auto usable")
end
eq(size.cardHeight(268, 0 / 0, true), size.MINIMAL_AUTO_H, "cardHeight: NaN en minimal da el tope del auto")
eq(size.cardHeight(268, 0 / 0, false), 150, "cardHeight: NaN en full da el 9:16")

-- El fixed se acota al rango del control: el store acepta h hasta 900, pero una
-- tarjeta de 600/900 px no entra en un panel de max_height 920 y el slider no
-- puede representarla. El tope vive en la fórmula, no en el store.
eq(size.cardHeight(268, 561, true), 560, "cardHeight: 561 se acota al tope")
eq(size.cardHeight(268, 2000, true), 560, "cardHeight: fixed absurdo se acota en minimal")
eq(size.cardHeight(268, 900, false), 560, "cardHeight: h viejo de 900 se acota")
-- El piso de 40 vive en la fórmula: una celda angosta no deja la tarjeta en 27/0
-- (el carrusel y la grilla dibujaban distinto con el piso sólo en la vista).
eq(size.cardHeight(48, 0, false), 40, "cardHeight: celda de 48 no baja del piso")
eq(size.cardHeight(1, 0, false), 40, "cardHeight: ancho 1 cae al piso de 40")
eq(size.cardHeight(0, 0, false), 40, "cardHeight: ancho 0 cae al piso de 40")

-- ── alto: matriz completa (fijo, ancho, modo) ──────────────────────────

-- Oráculo de la propiedad: fixed usable manda y se acota al control; si no es
-- usable, cae al 9:16 y (sólo en minimal) se recorta a 140. Cualquier
-- regresión de los dos topes o del piso rompe alguna celda de esta matriz.
local nan = 0 / 0
local inf = 1 / 0
for _, fixed in ipairs({ 0, 39, 40, 41, 420, 421, 900, 2000 }) do
	for _, width in ipairs({ 48, 268, 800 }) do
		for _, minimal in ipairs({ true, false }) do
			local auto = math.min(math.max(size.CARD_MIN_H, math.floor(math.max(1, width) * size.CARD_RATIO)), size.CARD_MAX_H)
			local techo = if fixed >= size.CARD_MIN_H
				then math.min(fixed, size.CARD_MAX_H)
				elseif minimal then math.min(auto, size.MINIMAL_AUTO_H)
				else auto
			local alto = size.cardHeight(width, fixed, minimal)
			eq(alto, techo, "alto: fixed " .. fixed .. " w " .. width .. " minimal=" .. tostring(minimal))
			-- El rango del control aplica al fijo y al auto: ningún alto dibujado
			-- puede quedar fuera de lo que el slider de 40..420 representa.
			if fixed >= size.CARD_MIN_H then
				check(sano(alto, size.CARD_MIN_H, size.CARD_MAX_H), "alto: fixed " .. fixed .. " w " .. width .. " en el rango del control")
			else
				check(alto == alto and alto >= size.CARD_MIN_H and alto <= size.CARD_MAX_H, "alto: " .. fixed .. " w " .. width .. " cae a un auto usable")
			end
		end
	end
end

-- El mínimo se lee como "no hay alto fijado" aun con fixed 39: el piso del
-- control (40) y el umbral de "usable" son el mismo número.
eq(size.cardHeight(268, size.CARD_MIN_H - 1, true), size.MINIMAL_AUTO_H, "alto: 39 < 40 no fija alto")
eq(size.cardHeight(268, size.CARD_MIN_H, true), size.CARD_MIN_H, "alto: 40 = el piso sí fija alto")

-- Anchos no finitos: NaN y -inf ya caen al piso, +inf no debe convertirse en
-- un alto infinito (lo dibujaría el host con math.huge).
for _, minimo in ipairs({ true, false }) do
	eq(size.cardHeight(nan, 0, minimo), size.CARD_MIN_H, "alto: ancho NaN cae al piso (minimal=" .. tostring(minimo) .. ")")
	eq(size.cardHeight(-inf, 0, minimo), size.CARD_MIN_H, "alto: ancho -inf cae al piso (minimal=" .. tostring(minimo) .. ")")
	check(size.cardHeight(inf, 0, minimo) ~= inf, "alto: ancho inf no puede dar alto inf (panel_size.luau:170, minimal=" .. tostring(minimo) .. ")")
end
eq(size.cardHeight(inf, 0, true), size.MINIMAL_AUTO_H, "alto: ancho inf en minimal queda en 140")

-- `fixed` no finito: +inf se acota, NaN cae al auto. Ninguno devuelve NaN.
eq(size.cardHeight(268, inf, true), size.CARD_MAX_H, "alto: fixed inf se acota al tope")
eq(size.cardHeight(268, inf, false), size.CARD_MAX_H, "alto: fixed inf se acota al tope en full")
eq(size.cardHeight(268, nan, false), 150, "alto: fixed NaN cae al auto full")
eq(size.cardHeight(268, nan, true), size.MINIMAL_AUTO_H, "alto: fixed NaN cae al auto minimal")

-- El auto full también se acota al rango del control: con 1500/1900 px el 9:16
-- pediría 843/1068, pero el slider de alto no pasa de 560 y una tarjeta más
-- alta no la representa ningún control.
eq(size.cardHeight(800, 0, false), 450, "alto: auto full de 800 = 9:16 (450, ya no llega al tope)")
eq(size.cardHeight(1500, 0, false), size.CARD_MAX_H, "alto: auto full de 1500 se acota a 560")
eq(size.cardHeight(1900, 0, false), size.CARD_MAX_H, "alto: auto full de 1900 se acota a 560")

if #fallas > 0 then
	for _, falla in ipairs(fallas) do
		print("   FALLA " .. falla)
	end
	error(tostring(#fallas) .. " de " .. tostring(checks) .. " checks fallaron", 0)
end
print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  OK")
