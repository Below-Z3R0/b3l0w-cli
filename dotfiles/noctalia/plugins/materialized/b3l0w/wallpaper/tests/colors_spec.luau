-- Spec de la paleta por item: parseo de matugen, ruta de cache y comando.
-- Sin proceso ni host real: `noctalia.json.decode` se stubbea con fixtures.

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

-- Stub del decoder: cada fixture es el JSON crudo que devuelve matugen.
local fixtures = {}
local function decode(raw)
	local hit = fixtures[raw]
	if hit then
		return hit, nil
	end
	return nil, "json inválido"
end
noctalia = { json = { decode = decode } }

local DIR = "/data/colors"

-- ── parse: formas conocidas ─────────────────────────────────────────────

local j_modo = [==[{"colors":{"dark":{"primary":"#112233"},"light":{"primary":"#AABBCC"}}}]==]
fixtures[j_modo] = { colors = { dark = { primary = "#112233" }, light = { primary = "#AABBCC" } } }
local por_modo = colors.parse(j_modo)
ok(por_modo ~= nil, "parse: forma colors.<modo>.primary")
eq(por_modo and por_modo.dark, "#112233", "parse: dark")
eq(por_modo and por_modo.light, "#aabbcc", "parse: light en minúsculas")

local j_rol = [==[{"colors":{"primary":{"dark":{"color":"#FF0000"},"light":"#00FF00"}}}]==]
fixtures[j_rol] = { colors = { primary = { dark = { color = "#FF0000" }, light = "#00FF00" } } }
local por_rol = colors.parse(j_rol)
ok(por_rol ~= nil, "parse: forma colors.primary.<modo>")
eq(por_rol and por_rol.dark, "#ff0000", "parse: primary.<modo> objeto con color")
eq(por_rol and por_rol.light, "#00ff00", "parse: primary.<modo> string")

local j_plano = [==[{"colors":{"primary":"#ABCDEF"}}]==]
fixtures[j_plano] = { colors = { primary = "#ABCDEF" } }
local plano = colors.parse(j_plano)
eq(plano and plano.dark, "#abcdef", "parse: primary plano llena dark")
eq(plano and plano.light, "#abcdef", "parse: primary plano llena light")

-- ── parse: lo que no es una paleta ──────────────────────────────────────

eq(colors.parse("no es json"), nil, "parse: basura")
eq(colors.parse(""), nil, "parse: vacío")
eq(colors.parse(nil), nil, "parse: nil")

local j_corto = [==[{"colors":{"dark":{"primary":"#12345"}}}]==]
fixtures[j_corto] = { colors = { dark = { primary = "#12345" } } }
eq(colors.parse(j_corto), nil, "parse: hex corto no vale")

local j_sin = [==[{"otra":{"cosa":1}}]==]
fixtures[j_sin] = { otra = { cosa = 1 } }
eq(colors.parse(j_sin), nil, "parse: sin colors")

-- ── cache_path ──────────────────────────────────────────────────────────

local uno = colors.cache_path(DIR, "/pics/a.png")
local dos = colors.cache_path(DIR, "/pics/b.png")
eq(colors.cache_path(DIR, "/pics/a.png"), uno, "cache_path es estable")
ok(uno ~= dos, "cache_path distingue archivos", uno .. " vs " .. dos)
ok(string.match(uno, "^/data/colors/c%-%x+%.json$") ~= nil, "cache_path: nombre en colors", uno)

-- ── command ─────────────────────────────────────────────────────────────

local cmd = colors.command("/pics/a b.png", uno)
eq(cmd, "matugen image '/pics/a b.png' --dry-run --json hex > '" .. uno .. "' 2>/dev/null", "command: cita y redirige")
ok(string.find(colors.command("/pics/o'brien.png", uno), "'/pics/o'\\''brien.png'", 1, true) ~= nil, "command: escapa apóstrofos")

-- ── accent_for ──────────────────────────────────────────────────────────

local par = { dark = "#111111", light = "#222222" }
eq(colors.accent_for(par, true), "#111111", "accent_for: tema oscuro")
eq(colors.accent_for(par, false), "#222222", "accent_for: tema claro")
eq(colors.accent_for({ dark = "#333333" }, false), "#333333", "accent_for: cae al otro modo")
eq(colors.accent_for(nil, true), nil, "accent_for: sin paleta")
eq(colors.accent_for({ dark = "rojo" }, true), nil, "accent_for: hex inválido")

-- ── cierre ───────────────────────────────────────────────────────────────

print(string.format("  %d/%d checks OK", total - fallos, total))
if fallos > 0 then
	error(string.format("%d fallos", fallos))
end
