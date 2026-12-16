-- Spec de lib/prefs.luau: precedencia override > getConfig > default.
--
-- El host stub (tests/host_stub.luau) pone `noctalia.getConfig` sobre la
-- tabla `CONFIG`, así que el spec cambia el valor del host y después mete un
-- override para ver cuál gana.

local prefs = mod_prefs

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

-- ── precedencia ────────────────────────────────────────────────────────

CONFIG.demo = "del-host"
check("sin override gana el host", prefs.get("demo", "fallback") == "del-host", prefs.get("demo", "fallback"))

prefs.set_overrides({ demo = "del-override" })
check("con override gana el override", prefs.get("demo", "fallback") == "del-override", prefs.get("demo", "fallback"))

prefs.set_overrides({})
CONFIG.demo = nil
check("sin host ni override gana el default", prefs.get("demo", "fallback") == "fallback", prefs.get("demo", "fallback"))

prefs.set_overrides({})
check("override vacío vuelve al host", prefs.get("demo", "fallback") == "fallback", prefs.get("demo", "fallback"))

-- ── set_overrides copia ────────────────────────────────────────────────

local origen = { demo = "uno" }
prefs.set_overrides(origen)
origen.demo = "mutado"
origen.extra = "x"
check("set_overrides copia: el original no manda", prefs.get("demo", "fallback") == "uno", prefs.get("demo", "fallback"))
check("set_overrides copia: no aparecen claves nuevas", prefs.get("extra", "no") == "no", prefs.get("extra", "no"))

prefs.set_overrides(nil)
check("set_overrides(nil) limpia", prefs.get("demo", "fallback") == "fallback", prefs.get("demo", "fallback"))

-- ── is_overridden ───────────────────────────────────────────────────────

check("is_overridden: false sin override", prefs.is_overridden("demo") == false)
prefs.set_overrides({ demo = "x" })
check("is_overridden: true con override", prefs.is_overridden("demo") == true)
prefs.set_overrides({})

-- ── bool ────────────────────────────────────────────────────────────────

CONFIG.flag = true
check("bool: true del host", prefs.bool("flag", false) == true)
CONFIG.flag = false
check("bool: false del host", prefs.bool("flag", true) == false)
CONFIG.flag = "true"
check("bool: el string \"true\" cuenta", prefs.bool("flag", false) == true)
CONFIG.flag = "false"
check("bool: el string \"false\" cuenta", prefs.bool("flag", true) == false)
CONFIG.flag = nil
check("bool: sin valor usa el default", prefs.bool("flag", true) == true)
prefs.set_overrides({ flag = false })
check("bool: el override false pisa al host", prefs.bool("flag", true) == false)
prefs.set_overrides({})

-- ── int ─────────────────────────────────────────────────────────────────

CONFIG.num = 30
check("int: número del host", prefs.int("num", 7, 1, 100) == 30, prefs.int("num", 7, 1, 100))
CONFIG.num = 500
check("int: se recorta al máximo", prefs.int("num", 7, 1, 100) == 100, prefs.int("num", 7, 1, 100))
CONFIG.num = -5
check("int: se recorta al mínimo", prefs.int("num", 7, 1, 100) == 1, prefs.int("num", 7, 1, 100))
CONFIG.num = "42"
check("int: acepta string numérico", prefs.int("num", 7, 1, 100) == 42, prefs.int("num", 7, 1, 100))
CONFIG.num = nil
check("int: sin valor usa el default", prefs.int("num", 7, 1, 100) == 7, prefs.int("num", 7, 1, 100))
prefs.set_overrides({ num = 55 })
check("int: el override pisa al host", prefs.int("num", 7, 1, 100) == 55, prefs.int("num", 7, 1, 100))
prefs.set_overrides({})

-- ── string ──────────────────────────────────────────────────────────────

CONFIG.txt = "hola"
check("string: texto del host", prefs.string("txt", "def") == "hola", prefs.string("txt", "def"))
CONFIG.txt = ""
check("string: vacío usa el default", prefs.string("txt", "def") == "def", prefs.string("txt", "def"))
CONFIG.txt = nil
check("string: sin valor usa el default", prefs.string("txt", "def") == "def", prefs.string("txt", "def"))
prefs.set_overrides({ txt = "override" })
check("string: el override pisa al host", prefs.string("txt", "def") == "override", prefs.string("txt", "def"))
prefs.set_overrides({})

-- ── overrides(): la tabla viva ──────────────────────────────────────────

prefs.set_overrides({ uno = 1, dos = 2 })
local tabla = prefs.overrides()
check("overrides(): devuelve la tabla", type(tabla) == "table" and tabla.uno == 1 and tabla.dos == 2)
prefs.set_overrides({})

print("")
print(tostring(passed) .. " ok, " .. tostring(failed) .. " fallidos")
if failed > 0 then
	error(tostring(failed) .. " checks fallidos")
end
