-- Spec de la búsqueda por color: hue de un hex, wrap circular, grises y el
-- filtro por segmento. Puro: sin host ni UI.

local total = 0
local fallos = 0

local function ok(cond, nombre, detalle)
	total = total + 1
	if cond then
		return
	end
	fallos = fallos + 1
	print(string.format("  FALLO %s %s", nombre, detalle or ""))
end

local function eq(a, b, nombre)
	ok(a == b, nombre, "esperado=" .. tostring(b) .. " obtenido=" .. tostring(a))
end

local function cerca(a, b, nombre)
	ok(type(a) == "number" and math.abs(a - b) < 0.0001, nombre, "esperado≈" .. tostring(b) .. " obtenido=" .. tostring(a))
end

-- ── hue_key ─────────────────────────────────────────────────────────────

cerca(color.hue_key("#ff0000"), 0.035, "rojo puro: h=0 + umbral")
cerca(color.hue_key("#00ff00"), 1 / 3 + 0.035, "verde: h=1/3")
cerca(color.hue_key("#0000ff"), 2 / 3 + 0.035, "azul: h=2/3")
ok((color.hue_key("#808080") or 0) >= 1, "gris: bucket separado")
ok((color.hue_key("#000000") or 0) >= 1, "negro: gris por saturación")
ok((color.hue_key("#ffffff") or 0) >= 1, "blanco: gris por saturación")
eq(color.hue_key("no es un color"), nil, "hex inválido")
eq(color.hue_key(nil), nil, "nil")
ok(color.hue_key("#ff000080") ~= nil, "acepta hex con alpha")

-- ── hue_diff ────────────────────────────────────────────────────────────

cerca(color.hue_diff(0.99, 0.01), 0.02, "diff circular cruza el wrap")
cerca(color.hue_diff(0.2, 0.8), 0.4, "diff sin wrap")
eq(color.hue_diff(0.2, 1.2), 999, "cromático vs gris nunca matchea")
cerca(color.hue_diff(1.1, 1.3), 0.2, "gris vs gris compara luminosidad")
eq(color.hue_diff(nil, 0.2), 999, "diff sin número")

-- ── matches por segmento ────────────────────────────────────────────────

ok(color.matches({ colors = { "#ff0000" } }, 0, false), "rojo matchea el segmento 0")
ok(not color.matches({ colors = { "#ff0000" } }, 8, false), "rojo no matchea el 8")
ok(not color.matches({ colors = { "#ff8800" } }, 0, false), "naranja no matchea el rojo")
ok(color.matches({ colors = { "#ff8800" } }, 3, false), "naranja cerca del segmento 3")
ok(color.matches({ colors = { "#808080" } }, "gray", false), "gris matchea gray")
ok(not color.matches({ colors = { "#808080" } }, 0, false), "gris no matchea un hue")
ok(color.matches({ colors = { "#ff0000" } }, nil, false), "sin filtro todo entra")
ok(not color.matches({ colors = nil }, 0, false), "sin color no entra")

-- El acento del bloque 3: {dark, light}.
ok(color.matches({ colors = { dark = "#0000ff", light = "#ff0000" } }, 22, true), "acento local en tema oscuro")
ok(color.matches({ colors = { dark = "#0000ff", light = "#ff0000" } }, 0, false), "acento local en tema claro")

-- Lista de Wallhaven: manda el más saturado, no el primero.
ok(color.matches({ colors = { "#808080", "#0000ff" } }, 22, false), "wallhaven: elige el color con saturación")

-- ── segment_hex ─────────────────────────────────────────────────────────

eq(color.segment_hex(0), "#d92626", "segmento 0: rojo")
ok(string.match(color.segment_hex(5), "^#%x%x%x%x%x%x$") ~= nil, "segmento: hex válido")
eq(color.segment_hex(32), color.segment_hex(0), "segmento: wrap")

-- ── cierre ───────────────────────────────────────────────────────────────

print(string.format("  %d/%d checks OK", total - fallos, total))
if fallos > 0 then
	error(string.format("%d fallos", fallos))
end
