-- Spec del catálogo de opciones del motor: los defaults de rendimiento del
-- R3 (30 fps, sin mouse) y la retirada de los flags de pausa.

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

local function has(key)
	for _, field in ipairs(engine.FIELDS) do
		if field.key == key then
			return true
		end
	end
	return false
end

-- ── catálogo ────────────────────────────────────────────────────────────

ok(has("fps"), "FIELDS conserva fps")
ok(has("disable_mouse"), "FIELDS conserva disable_mouse")
ok(not has("no_fullscreen_pause"), "FIELDS ya no ofrece no_fullscreen_pause")
ok(not has("fullscreen_pause_only_active"), "FIELDS ya no ofrece fullscreen_pause_only_active")
ok(not engine.is_valid("no_fullscreen_pause", true), "no_fullscreen_pause no valida")
ok(not engine.is_valid("fullscreen_pause_only_active", true), "fullscreen_pause_only_active no valida")

-- ── base_fps ────────────────────────────────────────────────────────────

eq(engine.base_fps(nil), 30, "base_fps sin ajuste = 30")
eq(engine.base_fps("45"), 45, "base_fps acepta string numérico")
eq(engine.base_fps(10), 15, "base_fps recorta al piso 15")
eq(engine.base_fps(90), 60, "base_fps recorta al techo 60")
eq(engine.base_fps(0 / 0), 30, "base_fps NaN = default")
eq(engine.base_fps(math.huge), 30, "base_fps infinito = default")
eq(engine.base_fps(29.7), 29, "base_fps trunca decimales")

-- ── BASE + resolve ──────────────────────────────────────────────────────

local base = engine.resolve(engine.BASE, nil)
eq(base.fps, 30, "BASE arranca en 30 fps")
eq(base.disable_mouse, true, "BASE desactiva la interacción con el mouse")
eq(base.no_fullscreen_pause, nil, "BASE no manda no_fullscreen_pause")
eq(base.fullscreen_pause_only_active, nil, "BASE no manda fullscreen_pause_only_active")

local rapido = engine.resolve(engine.BASE, { fps = 60 })
eq(rapido.fps, 60, "el override sube el fps")
eq(rapido.disable_mouse, true, "el override no borra el default de mouse")

local mouse = engine.resolve(engine.BASE, { disable_mouse = false })
eq(mouse.disable_mouse, false, "el usuario puede reactivar el mouse")
eq(mouse.fps, 30, "reactivar el mouse no toca el fps")

local roto = engine.resolve(engine.BASE, { fps = 241, no_fullscreen_pause = true })
eq(roto.fps, nil, "un fps fuera de rango se descarta")
eq(roto.no_fullscreen_pause, nil, "un flag retirado no sobrevive al resolve")

-- fill_base: lo que un override roto dejó afuera vuelve a la base del plugin.
local completo = engine.fill_base(roto)
eq(completo.fps, 30, "fill_base repone el fps de la base")
eq(completo.disable_mouse, true, "fill_base repone el mouse")
eq(completo.no_fullscreen_pause, nil, "fill_base no revive flags retirados")
eq(engine.fill_base({ fps = 60, disable_mouse = false }).fps, 60, "fill_base respeta lo válido")
eq(engine.fill_base(nil).fps, 30, "fill_base sin nada usa la base")

-- Un state.json viejo con los flags tampoco los revive al migrar.
local limpio = store.clean_opts({ fps = 60, no_fullscreen_pause = true, fullscreen_pause_only_active = true })
eq(limpio.fps, 60, "migrate conserva el fps")
eq(limpio.no_fullscreen_pause, nil, "migrate descarta no_fullscreen_pause")
eq(limpio.fullscreen_pause_only_active, nil, "migrate descarta fullscreen_pause_only_active")

-- ── cierre ───────────────────────────────────────────────────────────────

print(string.format("  %d/%d checks OK", total - fallos, total))
if fallos > 0 then
	error(string.format("%d fallos", fallos))
end
