-- Geometría pura: anchos, altos estimados y topes de viewport.

local size = mod_panel_size

local passed, failed = 0, 0

local function check(label: string, ok: boolean, detail: any)
	if ok then
		passed += 1
		print("ok   " .. label)
	else
		failed += 1
		print("FAIL " .. label .. (detail ~= nil and ("  -> " .. tostring(detail)) or ""))
	end
end

check("ancho compacto", size.width("compact") == 880, size.width("compact"))
check("ancho flotante", size.width("float") == 1300, size.width("float"))
check("alto compacto", size.height("compact") == 640, size.height("compact"))
check("alto flotante", size.height("float") == 860, size.height("float"))
check("cromo por partes", size.chromeH() == 102, size.chromeH())
check("cromo explícito", size.chromeH({ 10, 20 }) == 30, size.chromeH({ 10, 20 }))
check("ancho interno", size.innerWidth("compact") == 860, size.innerWidth("compact"))
check("alto del cuerpo", size.bodyHeight("compact") == 518, size.bodyHeight("compact"))
check("viewports del tablero", size.boardViewport(518, 34, 6) == 478, size.boardViewport(518, 34, 6))

check("ancho de columna reparte", size.columnWidth(860, 3, 8) == 281, size.columnWidth(860, 3, 8))
check("ancho de columna respeta el mínimo", size.columnWidth(300, 5, 8) == 240, size.columnWidth(300, 5, 8))
check("mínimo de columna compacto", size.columnMin("compact") == 240, size.columnMin("compact"))
check("mínimo de columna flotante", size.columnMin("float") == 260, size.columnMin("float"))
check("columnas que entran", size.columnsFit(860, 8, 240, 4) == 3, size.columnsFit(860, 8, 240, 4))
check("columnas que entran en flotante", size.columnsFit(1280, 8, 260, 4) == 4, size.columnsFit(1280, 8, 260, 4))

check("título de una línea", size.titleLines("x", 200, 12) == 1, size.titleLines("x", 200, 12))
check("título de dos líneas", size.titleLines(string.rep("a", 80), 200, 12) == 2, size.titleLines(string.rep("a", 80), 200, 12))

local bare = { title = "x" }
local full = { title = "x", labels = { { name = "bug" } }, assignees = { "a" } }
check("alto de tarjeta mínima", size.cardHeight(bare, 200, "cozy") == 92, size.cardHeight(bare, 200, "cozy"))
check("alto de tarjeta con labels y assignees", size.cardHeight(full, 200, "cozy") == 134, size.cardHeight(full, 200, "cozy"))
check("alto de tarjeta sin adornos", size.cardHeight(full, 200, "cozy", { labels = false, assignees = false }) == 92)

check("columna vacía", size.columnContentHeight({}, 25, 200, "cozy") == 52, size.columnContentHeight({}, 25, 200, "cozy"))
check("columna de una tarjeta", size.columnContentHeight({ bare }, 25, 200, "cozy") == 92)
check("columna con gap", size.columnContentHeight({ bare, bare }, 25, 200, "cozy") == 192, size.columnContentHeight({ bare, bare }, 25, 200, "cozy"))
check("columna con '+N sin mostrar'", size.columnContentHeight({ bare, bare, bare }, 2, 200, "cozy") == 216, size.columnContentHeight({ bare, bare, bare }, 2, 200, "cozy"))

check("viewport de repos", size.reposViewportHeight(518, { 1, 2, 3 }, {}) == 152, size.reposViewportHeight(518, { 1, 2, 3 }, {}))
check("viewport de repos recortado", size.reposViewportHeight(200, { 1, 2, 3 }, {}) == 111, size.reposViewportHeight(200, { 1, 2, 3 }, {}))
check("heatmap entra en el ancho", size.heatmapFit(860, 30, 13, 1) == 56, size.heatmapFit(860, 30, 13, 1))
check("heatmap mínimo", size.heatmapFit(200, 0, 13, 1) == 11, size.heatmapFit(200, 0, 13, 1))

print("")
print(tostring(passed) .. " ok, " .. tostring(failed) .. " fallidos")
if failed > 0 then
	error(tostring(failed) .. " checks fallidos")
end
