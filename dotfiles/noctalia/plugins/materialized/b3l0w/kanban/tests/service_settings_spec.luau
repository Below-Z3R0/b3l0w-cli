-- Spec de lib/service/settings.luau: persistencia de los overrides.
--
-- El store es falso (guarda en memoria), el host trae `getConfig` sobre la
-- tabla `CONFIG` del stub y el estado es falso para ver qué se publica.

local settings = mod_settings
local schema = mod_schema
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

-- ── stubs ───────────────────────────────────────────────────────────────

local CONFIG = {}

local function nuevo(guardado: any, publicado: any)
	local store = {
		load = function(nombre: string)
			if nombre ~= "settings.json" then
				return nil
			end
			return guardado
		end,
		save = function(nombre: string, valor: any)
			guardado[nombre] = valor
			return true
		end,
	}
	local host = {
		getConfig = function(key: string) return CONFIG[key] end,
		log = function() end,
		notify = function() end,
		notifyError = function() end,
		publish = function(key: string, value: any) publicado[key] = value end,
	}
	local state = { S = { prefs = {} } }
	state.publishPrefs = function() publicado["prefs"] = state.S.prefs end
	local mod = settings.make({
		host = host, store = store, keys = { prefs = "k.prefs" },
		prefs = prefs, schema = schema, state = state,
	})
	return mod, guardado, publicado
end

-- ── set: valida contra el esquema ───────────────────────────────────────

CONFIG.board_cards_per_column = 25
CONFIG.board_stale_days = 7
CONFIG.density = "cozy"
CONFIG.panel_mode = "compact"

local set, guardado, publicado = nuevo({}, {})

local ok, err = set.set("board_cards_per_column", 40)
check("set: un int válido se acepta", ok == true, err)
check("set: el override queda en el store",
	type(guardado["settings.json"]) == "table" and guardado["settings.json"].board_cards_per_column == 40,
	guardado["settings.json"] and guardado["settings.json"].board_cards_per_column)
check("set: publica los overrides", publicado["prefs"] ~= nil
	and publicado["prefs"].board_cards_per_column == 40, publicado["prefs"])
check("set: prefs ve el override", prefs.get("board_cards_per_column", 25) == 40,
	prefs.get("board_cards_per_column", 25))

ok, err = set.set("clave_inventada", 1)
check("set: rechaza una clave desconocida", ok == false and err ~= nil, err)
check("set: la clave desconocida no toca el store",
	guardado["settings.json"].clave_inventada == nil)

ok, err = set.set("board_cards_per_column", "muchos")
check("set: rechaza un tipo inválido", ok == false and err ~= nil, err)
check("set: el tipo inválido no cambia el valor",
	guardado["settings.json"].board_cards_per_column == 40,
	guardado["settings.json"].board_cards_per_column)

ok, err = set.set("board_cards_per_column", 500)
check("set: rechaza un valor fuera de rango", ok == false and err ~= nil, err)
check("set: el valor fuera de rango no cambia el store",
	guardado["settings.json"].board_cards_per_column == 40)

ok, err = set.set("density", "enorme")
check("set: rechaza una opción que no existe", ok == false and err ~= nil, err)

ok, err = set.set("density", "compact")
check("set: acepta una opción válida", ok == true, err)
check("set: la opción queda guardada", guardado["settings.json"].density == "compact",
	guardado["settings.json"].density)

-- Un valor igual al default NO es un override.
ok = set.set("board_stale_days", 7)
check("set: el default no se guarda como override", ok == true
	and guardado["settings.json"].board_stale_days == nil,
	guardado["settings.json"].board_stale_days)

-- ── reset ───────────────────────────────────────────────────────────────

ok = set.set("panel_mode", "float")
check("set: el override de panel_mode queda", guardado["settings.json"].panel_mode == "float",
	guardado["settings.json"].panel_mode)

ok, err = set.reset("panel_mode")
check("reset: quita el override", ok == true and guardado["settings.json"].panel_mode == nil, err)
check("reset: publica los overrides sin la clave", publicado["prefs"].panel_mode == nil)

ok, err = set.reset("clave_inventada")
check("reset: rechaza una clave desconocida", ok == false and err ~= nil, err)

-- ── reset_all ───────────────────────────────────────────────────────────

set.set("density", "compact")
set.set("board_cards_per_column", 40)
set.reset_all()
check("reset_all: vacía la tabla", next(guardado["settings.json"]) == nil, guardado["settings.json"])
check("reset_all: publica la tabla vacía", next(publicado["prefs"]) == nil, publicado["prefs"])

-- ── load ────────────────────────────────────────────────────────────────

local crudo = { board_cards_per_column = 40, density = "compact" }
local set2, guardado2, publicado2 = nuevo(crudo, {})
local cargados = set2.load()
check("load: devuelve los overrides del archivo",
	cargados.board_cards_per_column == 40 and cargados.density == "compact", cargados)
check("load: publica lo que cargó", publicado2["prefs"].board_cards_per_column == 40, publicado2["prefs"])
check("load: prefs quedó con los overrides", prefs.get("board_cards_per_column", 25) == 40,
	prefs.get("board_cards_per_column", 25))

-- JSON roto: el store devuelve algo que no es una tabla.
local set3 = nuevo("no soy una tabla", {})
local vacios = set3.load()
check("load: un archivo inválido deja la tabla vacía", next(vacios) == nil, vacios)

-- Clave desconocida o valor inválido dentro del archivo: se ignoran.
local set4, _, publicado4 = nuevo({ clave_inventada = 1, board_cards_per_column = "muchos" }, {})
local limpios = set4.load()
check("load: ignora claves desconocidas", limpios.clave_inventada == nil, limpios)
check("load: ignora valores inválidos", limpios.board_cards_per_column == nil, limpios)
check("load: publica la tabla filtrada", next(publicado4["prefs"]) == nil, publicado4["prefs"])

-- ── el esquema: 88 ajustes, tipos y defaults del manifiesto ────────────

check("esquema: 88 ajustes", #schema.items == 88, #schema.items)
check("esquema: 11 secciones", #schema.sections == 11, #schema.sections)
check("esquema: board_cards_per_column es int",
	schema.get("board_cards_per_column").type == "int", schema.get("board_cards_per_column").type)
check("esquema: el default sale del manifiesto",
	schema.get("board_cards_per_column").default == 25, schema.get("board_cards_per_column").default)
check("esquema: una sección sin ajustes falla",
	schema.get("no_existe") == nil)

local okv, normalized = schema.validate("density", "compact")
check("esquema: valida una opción buena", okv == true and normalized == "compact", normalized)
okv, normalized = schema.validate("density", "enorme")
check("esquema: rechaza una opción mala", okv == false, normalized)
okv, normalized = schema.validate("board_cards_per_column", 40)
check("esquema: valida un int en rango", okv == true and normalized == 40, normalized)
okv, normalized = schema.validate("board_cards_per_column", 500)
check("esquema: rechaza un int fuera de rango", okv == false, normalized)
okv, normalized = schema.validate("board_cards_per_column", "40")
check("esquema: acepta el string de un int", okv == true and normalized == 40, normalized)
okv, normalized = schema.validate("show_overview", "true")
check("esquema: acepta \"true\" como bool", okv == true and normalized == true, normalized)

print("")
print(tostring(passed) .. " ok, " .. tostring(failed) .. " fallidos")
if failed > 0 then
	error(tostring(failed) .. " checks fallidos")
end
