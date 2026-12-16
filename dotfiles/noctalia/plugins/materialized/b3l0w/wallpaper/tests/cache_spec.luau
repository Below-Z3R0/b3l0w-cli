-- Spec de la poda de la caché de Wallhaven: listado, selección de víctimas,
-- protect del wallpaper aplicado y comandos. Puro: sin host ni procesos.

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

local MB = 1024 * 1024
local DIR = "/data/wh"

-- ── parse_ls ────────────────────────────────────────────────────────────

local salida = table.concat({
	"total 3",
	"-rw-r--r-- 1 u u 10485760 1700000000 thumb-abc.jpg",
	"-rw-r--r-- 1 u u 2048 1700000100 foto.jpg",
	"drwxr-xr-x 1 u u 4096 1700000200 sub",
	"basura sin formato",
}, "\n")
local files = cache.parse_ls(salida)
eq(#files, 2, "parse_ls: sólo archivos regulares")
eq(files[1].name, "thumb-abc.jpg", "parse_ls: nombre")
eq(files[1].size, 10485760, "parse_ls: tamaño")
eq(files[1].mtime, 1700000000, "parse_ls: epoch")
eq(#cache.parse_ls(nil), 0, "parse_ls: sin salida")
eq(#cache.parse_ls(""), 0, "parse_ls: vacío")

-- ── thumbs / nombres ────────────────────────────────────────────────────

local thumbs = cache.thumbs(files)
eq(#thumbs, 1, "thumbs: sólo thumb-*.jpg")
eq(thumbs[1].name, "thumb-abc.jpg", "thumbs: nombre")
eq(cache.thumb_name("abc"), "thumb-abc.jpg", "thumb_name: id normal")
eq(cache.thumb_name("a/b"), nil, "thumb_name: barra fuera")
eq(cache.thumb_name("a..b"), nil, "thumb_name: dos puntos")
eq(cache.thumb_name(""), nil, "thumb_name: vacío")

local keep = cache.keep_names({ { id = "abc" }, { id = "otro" }, { sin = "id" } })
eq(keep["thumb-abc.jpg"], true, "keep_names: id de la página")
eq(keep["thumb-otro.jpg"], true, "keep_names: segundo id")
eq(keep["thumb-nil.jpg"], nil, "keep_names: no inventa")

local protect = cache.protect_names({ id = "abc" }, thumbs)
eq(protect["thumb-abc.jpg"], true, "protect: el aplicado está en el listado")
eq(next(cache.protect_names({ id = "no-esta" }, thumbs)), nil, "protect: ausente no protege")
eq(next(cache.protect_names(nil, thumbs)), nil, "protect: sin last")

-- ── evictions ───────────────────────────────────────────────────────────

local function f(name, mtime, mb)
	return { name = name, size = (mb or 10) * MB, mtime = mtime }
end

-- Entra entero: no borra nada.
eq(#cache.evictions({ f("a", 1, 5), f("b", 2, 5) }, 20), 0, "evictions: entra en el tope")
-- Límite inválido: no borra.
eq(#cache.evictions({ f("a", 1) }, 0), 0, "evictions: limit 0")
eq(#cache.evictions({ f("a", 1) }, -5), 0, "evictions: limit negativo")
eq(#cache.evictions(nil, 10), 0, "evictions: sin archivos")

-- Fase A: borra los huérfanos viejos y respeta el keep.
local lista = { f("thumb-v1.jpg", 1), f("thumb-v2.jpg", 2), f("thumb-v3.jpg", 3), f("thumb-k.jpg", 4) }
local out = cache.evictions(lista, 20, { ["thumb-k.jpg"] = true })
eq(#out, 3, "evictions: tres huérfanos fuera")
ok(out[1] == "thumb-v1.jpg" and out[2] == "thumb-v2.jpg" and out[3] == "thumb-v3.jpg", "evictions: del más viejo al más nuevo", table.concat(out, ","))
local queda = 0
for _, name in ipairs(out) do
	if name == "thumb-k.jpg" then
		queda = 1
	end
end
eq(queda, 0, "evictions: el keep no se toca en fase A")

-- Protect: la miniatura del aplicado no se borra nunca.
local con_protect = cache.evictions({ f("thumb-a.jpg", 1), f("thumb-p.jpg", 2) }, 10, {}, { ["thumb-p.jpg"] = true })
eq(#con_protect, 1, "evictions: protect achica el set")
eq(con_protect[1], "thumb-a.jpg", "evictions: sólo cae el no protegido")

-- Fase B: si hace falta, cae un keep viejo, pero nunca el último.
local dos_keep = cache.evictions({ f("thumb-k1.jpg", 1), f("thumb-k2.jpg", 2) }, 10, {
	["thumb-k1.jpg"] = true,
	["thumb-k2.jpg"] = true,
})
eq(#dos_keep, 1, "evictions: fase B borra un keep")
eq(dos_keep[1], "thumb-k1.jpg", "evictions: cae el más viejo")

-- Determinismo: mismo mtime, orden por nombre.
local empate = cache.evictions({ f("thumb-b.jpg", 5), f("thumb-a.jpg", 5), f("thumb-c.jpg", 5) }, 20)
eq(empate[1], "thumb-a.jpg", "evictions: empate por nombre")

-- Filtro previo: sólo thumbs, las imágenes aplicadas no entran.
local mixto = cache.thumbs({ f("thumb-a.jpg", 1), f("foto.jpg", 2) })
eq(#cache.evictions(mixto, 5), 1, "evictions: sólo la caché de thumbs")

-- ── comandos ────────────────────────────────────────────────────────────

eq(cache.command(DIR), "ls -l --time-style=+%s '/data/wh' 2>/dev/null || true", "command: cita la carpeta")
local rm = cache.rm_command(DIR, { "thumb-a.jpg", "thumb-b.jpg" })
eq(rm, "rm -f '/data/wh/thumb-a.jpg' '/data/wh/thumb-b.jpg'", "rm_command: cita cada ruta")
eq(cache.rm_command(DIR, { "../etc/passwd", "a/b", "" }), "", "rm_command: descarta rutas fuera")
eq(cache.rm_command(DIR, {}), "", "rm_command: vacío")

-- ── cierre ───────────────────────────────────────────────────────────────

print(string.format("  %d/%d checks OK", total - fallos, total))
if fallos > 0 then
	error(string.format("%d fallos", fallos))
end
