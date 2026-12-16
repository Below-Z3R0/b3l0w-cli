--!nocheck
-- Spec del modulo puro de backups (B6): parseo de la lista del backend,
-- orden, formato de fecha, targets y validacion de id.

local ok = 0
local fallas = 0

local function check(nombre, cond, detalle)
	if cond then
		ok += 1
		return
	end
	fallas += 1
	print("FALLA: " .. nombre .. (detalle ~= nil and (" - " .. tostring(detalle)) or ""))
end

local B = backups

-- ── 1. lista vacia y payload invalido ──────────────────────────────────────

check("una lista sin backups queda vacia", #B.list({ backups = {} }) == 0)
check("un payload que no es tabla queda vacio", #B.list(nil) == 0)
check("un payload sin la clave backups queda vacio", #B.list({}) == 0)
check("una lista que no es tabla queda vacia", #B.list({ backups = "nope" }) == 0)

-- ── 2. parseo de una entrada ───────────────────────────────────────────────

local entrada = B.entryOf({ id = "bk-1", created_at = 1700000000, files = { "settings.toml" } })
check("la entrada conserva el id", entrada ~= nil and entrada.id == "bk-1")
check("la entrada conserva la fecha", entrada ~= nil and entrada.createdAt == 1700000000)
check("la entrada conserva los archivos", entrada ~= nil and #entrada.files == 1)
check("la entrada sin targets tiene la lista vacia", entrada ~= nil and #entrada.targets == 0)

local conTargets = B.entryOf({
	id = "bk-2",
	created_at = 1700000001,
	files = { "a.toml", "b.toml" },
	targets = { "/home/x/.config/umbriel/b3l0w/general.toml" },
})
check("la entrada lee los targets", conTargets ~= nil and #conTargets.targets == 1)

local conObjetos = B.entryOf({
	id = "bk-3",
	created_at = 1700000002,
	files = { { name = "settings.toml", target = "/x/settings.toml" } },
})
check("un archivo como objeto usa su name", conObjetos ~= nil and conObjetos.files[1] == "settings.toml")

check("una entrada sin id no existe", B.entryOf({ created_at = 1 }) == nil)
check("una entrada sin tabla no existe", B.entryOf("bk") == nil)
check("una entrada con id numerico no existe", B.entryOf({ id = 7 }) == nil)

-- ── 3. orden: mas nuevo primero ────────────────────────────────────────────

local lista = B.list({
	backups = {
		{ id = "viejo", created_at = 100 },
		{ id = "nuevo", created_at = 300 },
		{ id = "medio", created_at = 200 },
	},
})
check("la lista trae los tres backups", #lista == 3)
check("la lista ordena de mas nuevo a mas viejo", lista[1].id == "nuevo" and lista[3].id == "viejo",
	lista[1].id .. "/" .. lista[3].id)
check("la lista ordena los del mismo instante por id", (function()
	local mismo = B.list({ backups = { { id = "b", created_at = 5 }, { id = "a", created_at = 5 } } })
	return mismo[1].id == "b"
end)())

check("un id repetido aparece una sola vez", (function()
	local dup = B.list({ backups = { { id = "x", created_at = 1 }, { id = "x", created_at = 2 } } })
	return #dup == 1
end)())

-- ── 4. conteo y busqueda ────────────────────────────────────────────────────

check("el conteo es el largo de la lista", B.count(lista) == 3)
check("find devuelve la entrada", B.find(lista, "medio") ~= nil and B.find(lista, "medio").id == "medio")
check("find de un id ausente devuelve nil", B.find(lista, "no-existe") == nil)
check("find de un id vacio devuelve nil", B.find(lista, "") == nil)
check("find de un id nil devuelve nil", B.find(lista, nil) == nil)

-- ── 5. formato de fecha ────────────────────────────────────────────────────

check("una fecha 0 no se formatea", B.formatDate(0) == "")
check("una fecha negativa no se formatea", B.formatDate(-5) == "")
check("una fecha valida se formatea", B.formatDate(1700000000) ~= "")
check("una fecha no numerica no se formatea", B.formatDate("nope") == "")

-- ── 6. plural ──────────────────────────────────────────────────────────────

check("1 backup usa el singular", B.countKey(1) == "backups.countOne")
check("0 backups usa el plural", B.countKey(0) == "backups.count")
check("N backups usa el plural", B.countKey(7) == "backups.count")

-- ── 7. validacion de id ────────────────────────────────────────────────────

check("un id normal es valido", B.validID("bk-2024-01-01-120000"))
check("un id con separador de path no es valido", not B.validID("../etc/passwd"))
check("un id con barra no es valido", not B.validID("a/b"))
check("un id con barra invertida no es valido", not B.validID("a\\b"))
check("los puntos sueltos no son validos", not B.validID(".") and not B.validID(".."))
check("un id vacio no es valido", not B.validID(""))
check("un id no string no es valido", not B.validID(7))
check("un id con espacios no es valido", not B.validID("a b"))

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
