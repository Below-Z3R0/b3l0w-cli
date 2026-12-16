--!nocheck
-- Spec de la base pura: keys, tokens, format, panel_size y workarea.
-- El runner inlina host_stub + módulos; acá sólo se afirman contratos.

local checks = 0

local function eq(actual, esperado, etiqueta)
	checks += 1
	if actual ~= esperado then
		error(etiqueta .. ": esperaba " .. tostring(esperado) .. ", obtuve " .. tostring(actual))
	end
end

-- keys: las 8 claves son únicas y el id de entry se arma una sola vez.
local vistas = {}
for _, valor in pairs(keys.state) do
	vistas[valor] = true
end
local distintas = 0
for _ in pairs(vistas) do
	distintas += 1
end
eq(distintas, 8, "ocho claves de estado únicas")
eq(keys.state.home, "b3l0w_ytmusic_home", "clave home")
eq(keys.entry("full"), "b3l0w/ytmusic:full", "entry full")

-- tokens: la escala y el fallback.
eq(tokens.gap("xl"), 16, "gap xl")
eq(tokens.gap("no-existe"), 8, "gap fallback")

-- format: reloj, conteo, recorte y plural.
eq(format.clock(0), "0:00", "clock 0")
eq(format.clock(61), "1:01", "clock 61")
eq(format.clock(3723), "1:02:03", "clock 3723")
eq(format.count(999), "999", "count 999")
eq(format.count(1500), "1.5 K", "count 1500")
eq(format.count(2500000), "2.5 M", "count 2500000")
eq(format.ellipsis("abcdef", 4), "abc…", "ellipsis")
eq(format.plural(1, "uno", "muchos"), "uno", "plural 1")
eq(format.plural(2, "uno", "muchos"), "muchos", "plural 2")

-- panel_size: los números del manifest y el cromo por partes.
eq(size.width("compact"), 740, "ancho compact")
eq(size.width("float"), 1160, "ancho float")
eq(size.width("mini"), 380, "ancho mini")
eq(size.maxHeight("compact"), 680, "max compact")
eq(size.maxHeight("float"), 840, "max float")
eq(size.bodyHeight("compact", 680), 452, "cuerpo compact")
eq(size.bodyHeight("full", 1080), 870, "cuerpo full")
eq(size.mainHeight("full", 1080), 964, "alto principal full")
eq(size.feedHeight("compact", 680), 406, "lista compact")
eq(size.inner("compact"), 716, "interno compact")
eq(size.inner("float"), 1136, "interno float")
eq(size.contentWidth("full", 1920), 1688, "ancho full")
eq(size.rowHeight("compact"), 54, "fila compacta")
eq(size.rowHeight("comfortable"), 70, "fila amplia")
eq(size.pageSize("compact", "cozy", 680), 6, "página compacta")

-- workarea: el host da la salida y, si no, el fallback queda marcado.
local real = workarea.work()
eq(real.fallback, false, "salida real")
eq(real.w, 1920, "ancho real")
noctalia.outputs = function() return {} end
local caida = workarea.work()
eq(caida.fallback, true, "fallback marcado")
eq(caida.w, 1920, "ancho fallback")

print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  OK")
