--!nocheck
-- Spec del modulo puro de presets (B5): orden de la lista, validacion de
-- nombre/id, saneo de secretos, aplanado de TOML y de JSON, y el diff de
-- claves entre el preset y el state actual.
--
-- El modulo no conoce el host: sin `ui`, sin `noctalia`, sin procesos. Lo que
-- se prueba aca es exactamente lo que el service publica y la pagina dibuja.

local ok = 0
local fallas = 0

local function check(nombre, cond, detalle)
	if cond then
		ok += 1
		return
	end
	fallas += 1
	print("FALLA: " .. nombre .. (detalle ~= nil and (" — " .. tostring(detalle)) or ""))
end

local P = presets

-- ── 1. lista: shipped primero, dedupe, entradas invalidas ──────────────────

local list = P.list({
	presets = {
		{ id = "mi-rice", kind = "user", updated_at = 20 },
		{ id = "b3l0w", kind = "shipped", updated_at = 10 },
		{ id = "zzz", kind = "user", updated_at = 30 },
		{ id = "", kind = "user" },
		{ kind = "shipped" },
		{ id = "b3l0w", kind = "user", updated_at = 40 },
	},
})
check("la lista descarta entradas sin id", #list == 3, #list)
check("el shipped va primero", list[1].id == "b3l0w" and list[1].kind == "shipped", list[1] and list[1].id)
check("los del usuario van despues, por id", list[2].id == "mi-rice" and list[3].id == "zzz", list[2].id)
check("un id repetido no dibuja dos filas", P.count(P.list({ presets = { { id = "a" }, { id = "a" } } })) == 1)
check("un payload vacio no rompe", #P.list({ presets = {} }) == 0 and #P.list(nil) == 0 and #P.list({}) == 0)
check("un kind desconocido cae a user", P.list({ presets = { { id = "x", kind = "raro" } } })[1].kind == "user")
check("find encuentra por id", P.find(list, "zzz") ~= nil and P.find(list, "nope") == nil)
check("find tolera nil", P.find(list, nil) == nil)
check("kindKey de shipped", P.kindKey("shipped") == "presets.kind.shipped")
check("kindKey de user", P.kindKey("user") == "presets.kind.user")
check("solo el user es borrable", P.deletable({ id = "x", kind = "user" }) == true and P.deletable({ id = "b3l0w", kind = "shipped" }) == false)
check("nada sin entrada es borrable", P.deletable(nil) == false)

-- ── 2. nombre: misma regla que slugify del backend ────────────────────────

check("un nombre con espacios se slugifica", P.slug("Mi Rice") == "mi-rice", P.slug("Mi Rice"))
check("minusculas y acentos fuera", P.slug("  Config B3l0w!  ") == "config-b3l0w", P.slug("  Config B3l0w!  "))
local slug, err = P.validName("Mi Rice")
check("validName devuelve el slug", slug == "mi-rice" and err == nil, tostring(slug))
local empty, errEmpty = P.validName("   ")
check("un nombre vacio no produce id", empty == nil and errEmpty == "presets.error.nameEmpty", tostring(empty))
local none, errNone = P.validName("---")
check("un nombre sin caracteres utiles no produce id", none == nil and errNone == "presets.error.nameInvalid", tostring(none))
local longName = string.rep("a", 41)
local longSlug, errLong = P.validName(longName)
check("un nombre de 41 caracteres se rechaza", longSlug == nil and errLong == "presets.error.nameLong", tostring(longSlug))
check("un nombre de 40 pasa", (P.validName(string.rep("a", 40))) == string.rep("a", 40))
check("validName tolera nil", (P.validName(nil)) == nil)

check("un id normal es valido", P.validID("b3l0w") and P.validID("mi-rice-2"))
check("un id con barra no es valido", P.validID("../x") == false and P.validID("a/b") == false)
check("un id vacio no es valido", P.validID("") == false and P.validID(nil) == false)
check("un id con punto y punto-punto no es valido", P.validID(".") == false and P.validID("..") == false)

-- ── 3. secretos: misma regex de segmentos que sanitizeDoc del backend ─────

check("client_secret es secreto", P.isSecret("calendar.account.client_secret"))
check("api_key es secreto", P.isSecret("foo.api_key"))
check("password es secreto", P.isSecret("lockscreen.password"))
check("token es secreto", P.isSecret("shell.github_token"))
check("keybinds NO es secreto", P.isSecret("keybinds") == false)
check("keyboard_layout NO es secreto", P.isSecret("input.keyboard_layout") == false)
check("monkey NO es secreto", P.isSecret("theme.monkey") == false)
local masked = P.short("calendar.account.token", "abc123")
check("un secreto se enmascara", masked == P.MASK, masked)
local plain = P.short("bar.bar.thickness", 56)
check("un valor comun se muestra", plain == "56", plain)
local cut = P.short("bar.order", string.rep("x", 400))
check("un valor largo se recorta", #cut <= 122 and string.sub(cut, -3) == "…", #cut)
check("short tolera nil", P.short("bar.x", nil) == "nil")

-- ── 4. TOML -> plano ──────────────────────────────────────────────────────

local TOML = [[
# comentario
[bar]
thickness = 56
position = "left"

[bar.bar]
enabled = true
start = [ "launcher", "workspaces" ]

[shell]
panel_overlap = 0
ignored = [
  "a",
  "b",
]

[theme]
mode = 'dark'
radius = { sm = 6, md = 8 }
]]
local flat = P.parseToml(TOML)
check("una clave de la raiz", flat["bar.thickness"] == "56", flat["bar.thickness"])
check("un string pierde las comillas", flat["bar.position"] == "left", flat["bar.position"])
check("un bool", flat["bar.bar.enabled"] == "true", flat["bar.bar.enabled"])
check("un array inline se compacta", flat["bar.bar.start"] == "[launcher,workspaces]", flat["bar.bar.start"])
check("un array multilinea se junta", flat["shell.ignored"] == "[a,b]", flat["shell.ignored"])
check("un string con comilla simple", flat["theme.mode"] == "dark", flat["theme.mode"])
check("una tabla inline queda como valor", flat["theme.radius"] == "{sm = 6,md = 8}", flat["theme.radius"])
check("los comentarios no son claves", flat["# comentario"] == nil and flat["#comentario"] == nil)
check("parseToml tolera nil", next(P.parseToml(nil)) == nil)

-- ── 5. JSON del state -> plano ────────────────────────────────────────────

local doc = {
	bar = { thickness = 60, bar = { enabled = true, start = { "launcher" } } },
	shell = { panel_overlap = 0 },
	empty = {},
}
local flatDoc = P.flatten(doc)
check("un escalar anidado", flatDoc["bar.thickness"] == "60", flatDoc["bar.thickness"])
check("un array de escalares", flatDoc["bar.bar.start"] == "[launcher]", flatDoc["bar.bar.start"])
check("un bool del state", flatDoc["bar.bar.enabled"] == "true")
check("una tabla vacia no aporta filas", flatDoc["empty"] == nil)
check("flatten tolera nil", next(P.flatten(nil)) == nil)

-- ── 6. diff: agregadas, cambiadas y perdidas ──────────────────────────────

local current = {
	bar = { thickness = 60, position = "left" },
	shell = { extra = "solo en el state" },
	gone = { key = "x" },
}
local d = P.diff(TOML, current)
check("cuenta las cambiadas", d.changed >= 1, d.changed)
check("cuenta las perdidas", d.removed == 2, d.removed)
check("el total es la suma de filas", d.total == d.added + d.changed + d.removed, d.total)
local byPath = {}
for _, row in ipairs(d.rows) do byPath[row.path] = row end
check("bar.thickness cambio: 60 -> 56", byPath["bar.thickness"] ~= nil and byPath["bar.thickness"].kind == "changed"
	and byPath["bar.thickness"].before == "60" and byPath["bar.thickness"].after == "56")
check("una clave que solo esta en el state se pierde", byPath["shell.extra"] ~= nil and byPath["shell.extra"].kind == "removed",
	byPath["shell.extra"] and byPath["shell.extra"].kind)
check("una clave que solo esta en el preset se agrega", byPath["bar.bar.start"] ~= nil and byPath["bar.bar.start"].kind == "added")
check("las filas quedan ordenadas por path", (function()
	local previous = ""
	for _, row in ipairs(d.rows) do
		if row.path < previous then return false end
		previous = row.path
	end
	return true
end)())
check("un state que coincide no cambia nada", (function()
	local same = P.diff("[a]\nb = 1\n", { a = { b = 1 } })
	return same.total == 0 and same.same == 1
end)())

-- ── 7. el diff no filtra secretos ────────────────────────────────────────

local secretDiff = P.diff("[calendar]\nclient_secret = \"nuevo\"\n", { calendar = { client_secret = "viejo" } })
check("el valor del secreto no viaja", (function()
	for _, row in ipairs(secretDiff.rows) do
		if row.path == "calendar.client_secret" then
			return row.before == P.MASK and row.after == P.MASK
		end
	end
	return false
end)(), secretDiff.rows[1] and secretDiff.rows[1].after)

-- El diff no publica filas infinitas: con cientos de claves el callback del
-- service y el render del panel se van de presupuesto. Los CONTADORES quedan
-- completos y `truncated` dice cuantas filas no entraron.
local big = { "[big]" }
for index = 1, 250 do table.insert(big, "k" .. index .. " = " .. index) end
local bigDiff = P.diff(table.concat(big, "\n"), {})
check("el diff corta la lista de filas", #bigDiff.rows == 200, #bigDiff.rows)
check("el diff cuenta las filas que no entraron", bigDiff.truncated == 50, bigDiff.truncated)
check("el total del diff es completo", bigDiff.total == 250 and bigDiff.added == 250, bigDiff.total)

-- ── 8. detalle de `preset show` ──────────────────────────────────────────

local show = P.show({ id = "b3l0w", kind = "shipped", keys = 428, toml = "[bar]\n" })
check("show toma id, kind, keys y toml", show ~= nil and show.id == "b3l0w" and show.kind == "shipped"
	and show.keys == 428 and show.toml == "[bar]\n")
check("show de un kind raro cae a user", P.show({ id = "x", kind = "raro" }).kind == "user")
check("show sin id es nil", P.show({ kind = "user" }) == nil and P.show(nil) == nil)
check("show sin keys no rompe", P.show({ id = "x" }).keys == 0)
check("show sin toml no rompe", P.show({ id = "x" }).toml == "")

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then error("presets_spec con fallas") end