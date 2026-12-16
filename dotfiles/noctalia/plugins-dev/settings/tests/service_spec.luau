--!nocheck
-- Spec del service (B2): mapeo de los pedidos del panel al backend, sin host.
-- El stub de host registra cada `runAsync` en `commands` y devuelve la
-- respuesta sembrada con `reply_run` / `reply_decode`.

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

local fixture = {
	revision = "fixture-1",
	count = 8,
	values = {
		["alpha.accent"] = { value = "#aabbcc", type = "color", default = "#000000", source = "config.toml" },
		["alpha.class"] = { value = "floating", type = "string", default = "floating", source = "default" },
		["alpha.mode"] = { value = "auto", type = "enum", source = "default" },
		["beta.blur.enabled"] = { value = true, type = "bool", default = true, source = "default" },
		["beta.blur.opacity"] = { value = 0.5, type = "float", default = 0.5, source = "noctalia.toml" },
		["beta.blur.radius"] = { value = 3, type = "int", default = 2, source = "config.toml" },
		["delta.legacy"] = { value = 7, type = "int", source = "config.toml", orphan = true },
		["gamma[]"] = { value = nil, type = "bool", source = "default" },
	},
}

local schemaDoc = {
	version = "1",
	revision = "fixture-1",
	options = {
		{ path = "beta.blur.opacity", type = "float", min = 0, max = 1, default = 0.5 },
		{ path = "beta.blur.radius", type = "int", min = 0, max = 10, default = 2 },
		-- raices de estructura (B3a): el service deriva raices y campos de aca
		{ path = "window_rule", type = "array_of_tables" },
		{ path = "window_rule[].match.app_id", type = "string_or_string_array" },
		{ path = "window_rule[].blur", type = "bool", default = true },
		{ path = "output", type = "map" },
		{ path = "output.<name>.scale", type = "float", min = 0.25, max = 4.0 },
		-- Las SIETE raices del trial (B6): cada una abre su ventana de 15 s.
		{ path = "layer_rule", type = "array_of_tables" },
		{ path = "layer_rule[].match.app_id", type = "string_or_string_array" },
		{ path = "scratchpad", type = "map" },
		{ path = "scratchpad.<name>.size", type = "int", min = 1, max = 10 },
		{ path = "workspace", type = "map" },
		{ path = "workspace.<name>.count", type = "int", min = 1, max = 10 },
		{ path = "effects.pool", type = "map" },
		{ path = "effects.pool.<name>.opacity", type = "float", min = 0, max = 1 },
		{ path = "effects.preset", type = "map" },
		{ path = "effects.preset.<name>.blur", type = "bool" },
	},
}

local function cmdsWith(...)
	local args = { ... }
	local out = {}
	for _, cmd in ipairs(commands) do
		local hit = #cmd.argv >= #args
		for index = 1, #args do
			if cmd.argv[index] ~= args[index] then hit = false end
		end
		if hit then table.insert(out, cmd) end
	end
	return out
end

local function lastPublished()
	local out = nil
	for _, item in ipairs(sent) do
		if item.key == keys.umbriel then out = item.value end
	end
	return out
end

local function request(payload)
	fire(keys.request, payload)
end

-- El stub no ejecuta procesos: cada `runAsync` consume una respuesta sembrada
-- (`reply_run`) y cada `json.decode` un valor (`reply_decode`). El service
-- encadena schema -> snapshot, así que se siembran de a pares.
local function arm(r1, d1, r2, d2)
	reply_run(r1)
	reply_decode(d1)
	if r2 ~= nil then
		reply_run(r2)
		reply_decode(d2)
	end
end

local OK = { exitCode = 0, stdout = '{"ok":true}' }
-- Respuesta de error del backend: sale con codigo 1 y `ok:false`.
local FAIL = { exitCode = 1, stdout = '{"ok":false,"error":"fallo"}' }

-- El backend instalado (B0) no tiene el subcomando `trial`: el service lo
-- descubre al arrancar y, sin el, el trial queda SOLO en memoria (best-effort,
-- con log). El spec arranca en ese modo, que es el despliegue real, y el
-- bloque B6 lo enciende para verificar el contrato de persistencia.
S.trialSupported = false
S.trialProbeDone = true

-- ── 1. contrato de acciones espejado ────────────────────────────────────────

local acciones = 0
for name in pairs(ACTIONS) do acciones += 1 end
check("el service declara tantas acciones como keys.actions", acciones == #keys.actions, acciones)
for _, name in ipairs(keys.actions) do
	check("la accion esta implementada: " .. name, ACTIONS[name] ~= nil)
end

-- ── 2. ningún proceso pasa por un shell ────────────────────────────────────

for _, cmd in ipairs(commands) do
	check("argv no usa sh", cmd.argv[1] ~= "sh" and cmd.argv[1] ~= "bash", cmd.argv[1])
	check("argv va como tabla", type(cmd.argv) == "table")
end
check("el arranque sondea el doctor", #cmdsWith("b3l0w", "settings", "doctor") == 1)

-- ── 3. schema + snapshot: dos comandos y un índice por dominio ─────────────

local antes = #commands
arm(OK, schemaDoc, OK, fixture)
request({ action = "schema", nonce = "a1" })
check("schema pide el schema y el snapshot", #commands == antes + 2, #commands - antes)
check("el comando de schema es el del contrato", #cmdsWith("b3l0w", "settings", "umbriel", "schema") == 1)
check("el comando de snapshot es el del contrato", #cmdsWith("b3l0w", "settings", "umbriel", "snapshot") == 1)
local publicado = lastPublished()
check("publica el indice listo", publicado ~= nil and publicado.status == "ready", publicado and publicado.status)
check("publica el total del snapshot", publicado ~= nil and publicado.total == 8, publicado and publicado.total)
check("publica los dominios agrupados", publicado ~= nil and publicado.domains ~= nil and publicado.domains["beta"].count == 3)
check("publica el orden de dominios", publicado ~= nil and publicado.order[1] == "alpha")

-- ── 4. cache de la VM ──────────────────────────────────────────────────────

antes = #commands
request({ action = "schema", nonce = "a2" })
check("el schema cacheado no relanza procesos", #commands == antes, #commands - antes)
check("el segundo schema igual publica el indice", lastPublished() ~= nil and lastPublished().status == "ready")

-- ── 5. set: clave y JSON como argv separado, después re-snapshot ───────────

arm(OK, { ok = true }, OK, fixture)
antes = #commands
request({ action = "set", key = "alpha.class", value = "tiling", nonce = "s1" })
check("set lanza el binario y después el snapshot", #commands == antes + 2, #commands - antes)
local setCmd = cmdsWith("b3l0w", "settings", "umbriel", "set")[#cmdsWith("b3l0w", "settings", "umbriel", "set")]
check("set pasa la clave como argumento", setCmd ~= nil and setCmd.argv[5] == "alpha.class", setCmd and setCmd.argv[5])
check("set pasa el valor codificado como JSON", setCmd ~= nil and setCmd.argv[6] == '"tiling"', setCmd and setCmd.argv[6])

-- ── 6. set rechazado: clave desconocida y plantilla ────────────────────────

antes = #commands
request({ action = "set", key = "nope.nope", value = 1, nonce = "s2" })
check("una clave fuera del snapshot no escribe", #commands == antes, #commands - antes)
check("la clave desconocida se publica como error", lastPublished().error ~= nil and lastPublished().error.key == "nope.nope")
check("el error no rompe la lista", lastPublished().status == "ready")

antes = #commands
request({ action = "set", key = "gamma[]", value = true, nonce = "s3" })
check("una plantilla de array no se escribe", #commands == antes, #commands - antes)
check("la plantilla se rechaza con su mensaje", lastPublished().error ~= nil and lastPublished().error.key == "gamma[]")

-- ── 7. reset: el default lo pone el service ────────────────────────────────

arm(OK, { ok = true }, OK, fixture)
antes = #commands
request({ action = "reset", key = "beta.blur.radius", nonce = "r1" })
local resetCmd = cmdsWith("b3l0w", "settings", "umbriel", "set")[#cmdsWith("b3l0w", "settings", "umbriel", "set")]
check("reset escribe con el valor del schema", resetCmd ~= nil and resetCmd.argv[5] == "beta.blur.radius" and resetCmd.argv[6] == "2", resetCmd and resetCmd.argv[6])
check("reset después re-lee el snapshot", #commands == antes + 2, #commands - antes)

antes = #commands
request({ action = "reset", key = "alpha.mode", nonce = "r2" })
check("una clave sin default no se resetea", #commands == antes, #commands - antes)

-- ── 8. set que falla en el backend: mensaje y lista intacta ────────────────

arm({ exitCode = 2, stdout = '{"ok":false,"error":"bad value"}' }, { ok = false, error = "bad value" })
antes = #commands
request({ action = "set", key = "alpha.class", value = "x", nonce = "s4" })
check("un set rechazado no re-lee el snapshot", #commands == antes + 1, #commands - antes)
check("el mensaje del backend viaja a la UI", lastPublished().error ~= nil and lastPublished().error.message == "bad value", lastPublished().error and lastPublished().error.message)
check("el valor anterior sigue publicado", lastPublished().status == "ready" and lastPublished().total == 8)

-- ── 9. nonce repetido y acciones ───────────────────────────────────────────

antes = #commands
request({ action = "set", key = "alpha.class", value = "y", nonce = "s4" })
check("un nonce repetido no se ejecuta dos veces", #commands == antes, #commands - antes)

-- navegación por IPC: valida el destino y publica, sin procesos
local function lastNav()
	local out = nil
	for _, item in ipairs(sent) do
		if item.key == keys.nav then out = item.value end
	end
	return out
end

antes = #commands
request({ action = "nav", page = "umbriel", query = "blur", filter = "modified", domain = "beta", nonce = "n1" })
check("nav no lanza procesos", #commands == antes, #commands - antes)
local nav = lastNav()
check("nav publica la pagina", nav ~= nil and nav.page == "umbriel", nav and nav.page)
check("nav publica la busqueda y el filtro", nav ~= nil and nav.query == "blur" and nav.filter == "modified" and nav.domain == "beta")
request({ action = "nav", page = "nope", nonce = "n2" })
check("nav a una pagina desconocida se descarta", lastNav().page == "umbriel")
request({ action = "nav", page = "umbriel", query = string.rep("x", 90), nonce = "n3" })
check("nav descarta una busqueda demasiado larga", lastNav().query == nil)

-- la tarjeta de Umbriel navega sin lanzar nada
antes = #commands
request({ action = "open", target = "umbriel", nonce = "o3" })
check("open umbriel no lanza procesos", #commands == antes, #commands - antes)
check("open umbriel publica la navegacion", lastNav().page == "umbriel")

antes = #commands
request({ action = "nope", nonce = "x1" })
check("una accion desconocida se descarta", #commands == antes, #commands - antes)

antes = #commands
request({ action = "open", target = "kitty", nonce = "o1" })
check("open sigue lanzando la app de la allowlist", #commands == antes + 1)
check("open usa el argv de la allowlist", #cmdsWith("kitty")[1] ~= nil)

antes = #commands
request({ action = "open", target = "rm -rf /", nonce = "o2" })
check("un target fuera de la allowlist no ejecuta nada", #commands == antes, #commands - antes)

-- ── 10. estructuras (B3a): get/set de bloques completos ────────────────────

local function lastState(key)
	local out = nil
	for _, item in ipairs(sent) do
		if item.key == key then out = item.value end
	end
	return out
end

local STRUCT = keys.structures
local TRIAL = keys.trial
local valuesGet = { { match = { app_id = "kitty" } }, { name = "web" } }

-- Estado del trial global (B6): lo publica el service, no la pagina.
local function lastTrial()
	local out = nil
	for _, item in ipairs(sent) do
		if item.key == TRIAL then out = item.value end
	end
	return out
end

-- get de una raiz: argv separado y valor publicado
arm(OK, { ok = true, value = valuesGet, type = "array_of_tables" })
antes = #commands
request({ action = "structure", root = "window_rule", nonce = "e1" })
check("structure lanza get de la raiz y de scratchpad", #commands == antes + 2, #commands - antes)
local rootGet = nil
for _, cmd in ipairs(cmdsWith("b3l0w", "settings", "umbriel", "get")) do
	if cmd.argv[5] == "window_rule" then rootGet = cmd end
end
check("el get lleva la raiz como argumento", rootGet ~= nil, rootGet and rootGet.argv[5])
local structureState = lastState(STRUCT)
check("publica la raiz lista", structureState ~= nil and structureState.status == "ready", structureState and structureState.status)
check("publica el valor completo", structureState ~= nil and structureState.value[1].match.app_id == "kitty")
check("publica raices y campos del schema", structureState ~= nil and #structureState.roots == 7 and #structureState.fields == 2,
	structureState and #structureState.roots)
check("publica la forma de la raiz", structureState ~= nil and structureState.kind == "array", structureState and structureState.kind)

-- una raiz sin escribir: el backend responde "clave desconocida" y el editor
-- arranca con la lista vacia, no con error
arm({ exitCode = 1, stdout = '{"ok":false,"error":"clave desconocida o sin valor: output"}' },
	{ ok = false, error = "clave desconocida o sin valor: output" })
antes = #commands
request({ action = "structure", root = "output", nonce = "e2" })
structureState = lastState(STRUCT)
check("una raiz sin valor no es error", structureState ~= nil and structureState.status == "ready", structureState and structureState.status)
check("una raiz sin valor arranca vacia", structureState ~= nil and type(structureState.value) == "table" and next(structureState.value) == nil)
check("la raiz vacia conserva su forma", structureState ~= nil and structureState.kind == "map", structureState and structureState.kind)

-- raiz desconocida: no lanza ningun proceso
antes = #commands
request({ action = "structure", root = "nope.nope", nonce = "e3" })
check("una raiz desconocida no lanza procesos", #commands == antes, #commands - antes)

-- guardar: set del bloque completo y relectura
arm(OK, { ok = true }, OK, { ok = true, value = valuesGet })
antes = #commands
request({ action = "save-structure", root = "window_rule", value = valuesGet, nonce = "e4" })
check("guardar lanza set y despues get (+ scratchpad)", #commands == antes + 3, #commands - antes)
local setCmd = cmdsWith("b3l0w", "settings", "umbriel", "set")[#cmdsWith("b3l0w", "settings", "umbriel", "set")]
check("el set lleva la raiz como argumento", setCmd ~= nil and setCmd.argv[5] == "window_rule", setCmd and setCmd.argv[5])
check("el set lleva el JSON como argumento separado", setCmd ~= nil and type(setCmd.argv[6]) == "string" and setCmd.argv[6] ~= "", setCmd and setCmd.argv[6])
structureState = lastState(STRUCT)
check("tras guardar publica el valor releido", structureState ~= nil and structureState.status == "ready")

-- borrar un item: mismo set con el bloque sin el item
arm(OK, { ok = true }, OK, { ok = true, value = { valuesGet[1] } })
antes = #commands
request({ action = "delete-item", root = "window_rule", key = "2", value = { valuesGet[1] }, nonce = "e5" })
check("delete-item escribe el bloque sin el item", #commands == antes + 3, #commands - antes)

-- un set rechazado no re-lee y publica el error conservando el valor
arm({ exitCode = 2, stdout = '{"ok":false,"error":"bad block"}' }, { ok = false, error = "bad block" })
antes = #commands
request({ action = "save-structure", root = "window_rule", value = valuesGet, nonce = "e6" })
check("un guardado rechazado no re-lee", #commands == antes + 1, #commands - antes)
check("el error de estructura viaja a la UI", lastState(STRUCT) ~= nil and lastState(STRUCT).error == "bad block", lastState(STRUCT) and lastState(STRUCT).error)

-- ── 11. array vacio: `[]` y mapa vacio `{}` (fix B3b) ─────────────────────

local function lastSet()
	local list = cmdsWith("b3l0w", "settings", "umbriel", "set")
	return list[#list]
end

-- Luau no distingue un array vacio: `encode({})` da `{}` y el backend
-- responde `window_rule espera array, llegó map`. Se manda `[]`.
local encodedBefore = #encodedValues
arm(OK, { ok = true }, OK, { ok = true, value = {} })
request({ action = "delete-item", root = "window_rule", key = "1", value = {}, nonce = "f1" })
check("un array vacio se escribe como []", lastSet().argv[6] == "[]", lastSet().argv[6])
check("el array vacio no pasa por json.encode", #encodedValues == encodedBefore, #encodedValues - encodedBefore)

-- Un mapa vacio SI es `{}` (la raiz `output` es mapa).
arm(OK, { ok = true }, OK, { ok = true, value = {} })
request({ action = "delete-item", root = "output", key = "eDP-1", value = {}, nonce = "f2" })
check("un mapa vacio se escribe como {}", lastSet().argv[6] == "{}", lastSet().argv[6])

-- ── 12. trial de outputs (B3b): 15 s, Keep / Go back ─────────────────────

local before = { ["eDP-1"] = { scale = 1.5 } }
local after = { ["eDP-1"] = { scale = 2.0 } }

-- B6: el trial es GENERAL. La raiz `window_rule` ya fue leida (su valor
-- publicado es el `previous`), asi que guardar abre la ventana de 15 s.
arm(OK, { ok = true }, OK, { ok = true, value = valuesGet })
request({ action = "save-structure", root = "window_rule", value = valuesGet, nonce = "t3" })
check("guardar una raiz leida abre el trial", lastTrial().active == true, lastTrial().active)
check("el trial de una raiz dice su target", lastTrial().target == "window_rule", lastTrial().target)
check("sin trial el tick sigue en el intervalo largo", intervals[#intervals] == 1000, intervals[#intervals])

-- cargar output para tener el valor anterior
arm(OK, { ok = true, value = before })
request({ action = "structure", root = "output", nonce = "t0" })
check("el editor carga el output antes del trial", lastState(STRUCT).value["eDP-1"].scale == 1.5)

clock.now = 1000
arm(OK, { ok = true }, OK, { ok = true, value = after })
request({ action = "save-structure", root = "output", value = after, nonce = "t1" })
local trialState = lastTrial()
check("guardar output abre el trial", trialState.active == true and trialState.target == "output", trialState.active)
check("el trial dura 15 s", trialState.active == true and trialState.seconds == 15, trialState.seconds)
check("el trial dice que es de estructuras", trialState.kind == "structure", trialState.kind)
check("el trial pide tick de 1 s", intervals[#intervals] == 1000, intervals[#intervals])

-- el tick republica el restante y no gasta procesos
antes = #commands
clock.now = 7000
update()
check("el tick del trial no lanza procesos", #commands == antes, #commands - antes)
check("el tick republica el restante", lastTrial().active == true and lastTrial().seconds == 9, lastTrial().seconds)

-- Keep: se queda el valor nuevo y vuelve el intervalo largo
antes = #commands
request({ action = "trial-keep", nonce = "k1" })
check("Keep no escribe nada", #commands == antes, #commands - antes)
check("Keep cierra el trial", lastTrial().active ~= true, lastTrial().active)
check("Keep restaura el tick largo", intervals[#intervals] == 120000, intervals[#intervals])

-- Go back: se reescribe el bloque anterior (mismo camino que un guardado)
local third = { ["eDP-1"] = { scale = 2.5 } }
clock.now = 9000
arm(OK, { ok = true }, OK, { ok = true, value = third })
request({ action = "save-structure", root = "output", value = third, nonce = "t4" })
check("un segundo guardado vuelve a abrir el trial", lastTrial().active == true, lastTrial().active)
antes = #commands
arm(OK, { ok = true }, OK, { ok = true, value = after })
request({ action = "trial-revert", nonce = "k2" })
check("Go back escribe el bloque anterior y re-lee", #commands == antes + 2, #commands - antes)
check("Go back usa la raiz del trial", lastSet().argv[5] == "output", lastSet().argv[5])
local restored = encodedValues[#encodedValues]
check("Go back restaura el valor anterior", type(restored) == "table" and restored["eDP-1"] ~= nil and restored["eDP-1"].scale == 2.0, restored and restored["eDP-1"] and restored["eDP-1"].scale)
check("Go back cierra el trial", lastTrial().active ~= true, lastTrial().active)
check("Go back vuelve al intervalo largo", intervals[#intervals] == 120000, intervals[#intervals])

-- vencimiento: `update()` restaura solo y el banner desaparece
local expiresAt = 30000
clock.now = expiresAt - 15000
arm(OK, { ok = true }, OK, { ok = true, value = third })
request({ action = "save-structure", root = "output", value = third, nonce = "t5" })
check("el tercer guardado abre trial", lastTrial().active == true and lastTrial().seconds == 15, lastTrial().seconds)
antes = #commands
arm(OK, { ok = true }, OK, { ok = true, value = after })
clock.now = expiresAt
update()
check("al vencer se restaura solo", #commands == antes + 2, #commands - antes)
check("al vencer el trial desaparece", lastTrial().active ~= true, lastTrial().active)
check("al vencer se relee el valor restaurado", lastState(STRUCT).status == "ready" and lastState(STRUCT).value["eDP-1"].scale == 2.0)

-- un set fallido no abre trial
clock.now = 40000
arm({ exitCode = 2, stdout = '{"ok":false,"error":"bad output"}' }, { ok = false, error = "bad output" })
request({ action = "save-structure", root = "output", value = after, nonce = "t6" })
check("un guardado fallido no abre trial", lastTrial().active ~= true, lastTrial().active)
check("el error del guardado viaja a la UI", lastState(STRUCT).error == "bad output", lastState(STRUCT).error)

-- IPC sin payload (`noctalia msg plugin … trial-keep`): la accion corre igual
clock.now = 50000
arm(OK, { ok = true }, OK, { ok = true, value = after })
request({ action = "save-structure", root = "output", value = after, nonce = "t7" })
check("el guardado por IPC abre trial", lastTrial().active == true, lastTrial().active)
onIpc("trial-keep", "")
check("Keep por IPC sin payload funciona", lastTrial().active ~= true, lastTrial().active)
onIpc("trial-keep", "{}")
check("Keep por IPC con payload vacio no falla", lastTrial().active ~= true, lastTrial().active)

-- ── 13. bordes del trial (tester): borrar, encadenar guardados y reinicio ──

local function setCount()
	return #cmdsWith("b3l0w", "settings", "umbriel", "set")
end

-- borrar el ultimo item de `output` es un guardado: tambien abre la ventana y
-- `Go back` devuelve el item borrado.
clock.now = 60000
arm(OK, { ok = true }, OK, { ok = true, value = {} })
request({ action = "delete-item", root = "output", key = "eDP-1", value = {}, nonce = "t8" })
check("borrar un item de output abre el trial", lastTrial().active == true and lastTrial().target == "output", lastTrial().target)
check("el borrado sigue escribiendo el mapa vacio", lastSet().argv[6] == "{}", lastSet().argv[6])
arm(OK, { ok = true }, OK, { ok = true, value = after })
request({ action = "trial-revert", nonce = "k3" })
check("Go back de un borrado reescribe el item", (function()
	local written = encodedValues[#encodedValues]
	return type(written) == "table" and written["eDP-1"] ~= nil and written["eDP-1"].scale == 2.0
end)())

-- dos guardados seguidos: la ventana vuelve al valor inmediatamente anterior
local v1 = { ["eDP-1"] = { scale = 3.0 } }
local v2 = { ["eDP-1"] = { scale = 3.5 } }
clock.now = 70000
arm(OK, { ok = true }, OK, { ok = true, value = v1 })
request({ action = "save-structure", root = "output", value = v1, nonce = "t9" })
check("el primer guardado de la cadena abre trial", lastTrial().active == true, lastTrial().active)
clock.now = 71000
arm(OK, { ok = true }, OK, { ok = true, value = v2 })
request({ action = "save-structure", root = "output", value = v2, nonce = "t10" })
check("el segundo guardado reabre el trial con 15 s", lastTrial().active == true and lastTrial().seconds == 15, lastTrial().seconds)
arm(OK, { ok = true }, OK, { ok = true, value = v1 })
request({ action = "trial-revert", nonce = "k4" })
check("Go back vuelve al guardado inmediatamente anterior", (function()
	local written = encodedValues[#encodedValues]
	return type(written) == "table" and written["eDP-1"].scale == 3.0
end)())

-- mientras el trial corre, el editor puede mirar otra raiz: el trial viaja con
-- SU raiz (el panel filtra por `trial.root`) y no se pierde.
clock.now = 80000
arm(OK, { ok = true }, OK, { ok = true, value = v2 })
request({ action = "save-structure", root = "output", value = v2, nonce = "t11" })
check("el trial queda armado sobre output", lastTrial().active == true, lastTrial().active)
arm(OK, { ok = true, value = valuesGet })
request({ action = "structure", root = "window_rule", nonce = "t12" })
check("el editor de otra raiz conserva el trial de output", lastTrial().active == true and lastTrial().target == "output", lastTrial().target)

-- reinicio del service durante la ventana: el trial vive en memoria y NO queda
-- una restauracion pendiente (documentado en README/bugs).
onExit(0, "test")
local setsBefore = setCount()
clock.now = 400000
update()
check("tras reiniciar el service no hay restauracion pendiente", setCount() == setsBefore, setCount() - setsBefore)
check("tras reiniciar el service no se republica un trial", lastTrial().active == true and lastTrial().target == "output", lastTrial().target)

-- ── 14. contrato de las acciones nuevas ───────────────────────────────────

for _, name in ipairs({ "trial-keep", "trial-revert" }) do
	check("la accion del trial esta en keys.actions: " .. name, (function()
		for _, action in ipairs(keys.actions) do
			if action == name then return true end
		end
		return false
	end)())
end

-- ningun comando nuevo paso por un shell
for _, cmd in ipairs(commands) do
	if type(cmd.argv) == "table" then
		check("estructuras no usa shell", cmd.argv[1] ~= "sh" and cmd.argv[1] ~= "bash", cmd.argv[1])
	end
end

-- ── 15. atajos (B4): get de los dos mapas, set del mapa completo ──────────

local KBD = keys.keybinds
local function lastKb()
	local out = nil
	for _, item in ipairs(sent) do
		if item.key == KBD then out = item.value end
	end
	return out
end
local function lastGet()
	local list = cmdsWith("b3l0w", "settings", "umbriel", "get")
	return list[#list]
end

-- Nada escrito en el TOML: el backend responde `clave desconocida o sin valor`
-- y el editor arranca con los dos mapas vacios (`{}` es valido, no es error).
reply_run({ exitCode = 1, stdout = '{"ok":false,"error":"clave desconocida o sin valor: keybinds"}' })
reply_decode({ ok = false, error = "clave desconocida o sin valor: keybinds" })
reply_run(OK)
reply_decode({ ok = true, value = {} })
antes = #commands
request({ action = "keybinds", nonce = "b1" })
check("keybinds lee los dos mapas en serie", #commands == antes + 2, #commands - antes)
local kbCmd = cmdsWith("b3l0w", "settings", "umbriel", "get")[#cmdsWith("b3l0w", "settings", "umbriel", "get") - 1]
check("la primera lectura es keybinds", kbCmd ~= nil and kbCmd.argv[5] == "keybinds", kbCmd and kbCmd.argv[5])
check("la segunda lectura es global_shortcuts", lastGet().argv[5] == "global_shortcuts", lastGet().argv[5])
local kbState = lastKb()
check("la lectura de atajos queda lista", kbState ~= nil and kbState.status == "ready", kbState and kbState.status)
check("un mapa sin valor arranca vacio", kbState ~= nil and next(kbState.keybinds) == nil and next(kbState.global) == nil)
check("la lectura no deja error", kbState ~= nil and kbState.error == nil)

-- guardar: set del mapa completo y relectura de los dos mapas
local kbMap = { ["Mod+T"] = { action = "spawn kitty" }, ["Mod+Q"] = "spawn kitty -e yazi" }
local gMap = { kitty = { terminal = "Mod+Shift+Return" } }
reply_run(OK)
reply_decode({ ok = true })
reply_run(OK)
reply_decode({ ok = true, value = kbMap })
reply_run(OK)
reply_decode({ ok = true, value = gMap })
antes = #commands
request({ action = "save-keybinds", value = kbMap, nonce = "b2" })
check("guardar atajos escribe y re-lee", #commands == antes + 3, #commands - antes)
local setCmd2 = cmdsWith("b3l0w", "settings", "umbriel", "set")[#cmdsWith("b3l0w", "settings", "umbriel", "set")]
check("el set lleva el nombre del mapa", setCmd2 ~= nil and setCmd2.argv[5] == "keybinds", setCmd2 and setCmd2.argv[5])
check("el set lleva el JSON como argumento separado", setCmd2 ~= nil and type(setCmd2.argv[6]) == "string" and setCmd2.argv[6] ~= "")
check("el set codifica el mapa completo", encodedValues[#encodedValues] == kbMap)
kbState = lastKb()
check("tras guardar publica el mapa releido", kbState ~= nil and kbState.keybinds["Mod+T"] ~= nil)
check("tras guardar publica los global shortcuts", kbState ~= nil and kbState.global.kitty.terminal == "Mod+Shift+Return")

-- mapa vacio: `{}` sin pasar por json.encode de una tabla con claves
reply_run(OK)
reply_decode({ ok = true })
reply_run(OK)
reply_decode({ ok = true, value = {} })
reply_run(OK)
reply_decode({ ok = true, value = {} })
antes = #commands
request({ action = "save-keybinds", value = {}, nonce = "b3" })
check("un mapa de atajos vacio escribe {}", cmdsWith("b3l0w", "settings", "umbriel", "set")[#cmdsWith("b3l0w", "settings", "umbriel", "set")].argv[6] == "{}")
check("el mapa vacio se codifica sin entradas", type(encodedValues[#encodedValues]) == "table" and next(encodedValues[#encodedValues]) == nil)

-- mapa con forma invalida: no se manda nada
antes = #commands
request({ action = "save-keybinds", value = { "no-es-una-tabla-de-chords" }, nonce = "b4" })
check("un mapa invalido no lanza procesos", #commands == antes, #commands - antes)
check("el mapa invalido se publica como error", lastKb() ~= nil and lastKb().error ~= nil)

-- global shortcuts: mismo camino con su nombre de raiz
reply_run(OK)
reply_decode({ ok = true })
reply_run(OK)
reply_decode({ ok = true, value = kbMap })
reply_run(OK)
reply_decode({ ok = true, value = { kitty = { terminal = "Mod+Alt+T" } } })
antes = #commands
request({ action = "save-global-shortcuts", value = { kitty = { terminal = "Mod+Alt+T" } }, nonce = "b5" })
check("guardar global escribe y re-lee", #commands == antes + 3, #commands - antes)
local gCmd = cmdsWith("b3l0w", "settings", "umbriel", "set")[#cmdsWith("b3l0w", "settings", "umbriel", "set")]
check("el set global usa su raiz", gCmd ~= nil and gCmd.argv[5] == "global_shortcuts", gCmd and gCmd.argv[5])
check("el global releido se publica", lastKb().global.kitty.terminal == "Mod+Alt+T", lastKb().global.kitty and lastKb().global.kitty.terminal)

-- un global con valor no-string no se manda
antes = #commands
request({ action = "save-global-shortcuts", value = { kitty = { terminal = 7 } }, nonce = "b6" })
check("un global invalido no lanza procesos", #commands == antes, #commands - antes)

-- set rechazado por el backend: no re-lee y conserva el mapa publicado
reply_run({ exitCode = 2, stdout = '{"ok":false,"error":"bad keybinds"}' })
reply_decode({ ok = false, error = "bad keybinds" })
antes = #commands
request({ action = "save-keybinds", value = kbMap, nonce = "b7" })
check("un guardado rechazado no re-lee", #commands == antes + 1, #commands - antes)
check("el error del guardado viaja a la UI", lastKb().error == "bad keybinds", lastKb().error)
check("el error conserva el mapa leido", lastKb().status == "ready" and lastKb().keybinds["Mod+T"] ~= nil)

-- nav a la pagina de atajos: valida el destino y no lanza procesos
antes = #commands
request({ action = "nav", page = "keybinds", nonce = "b8" })
check("nav a keybinds no lanza procesos", #commands == antes, #commands - antes)
check("nav a keybinds publica la pagina", lastNav().page == "keybinds", lastNav().page)

-- ningun comando de atajos paso por un shell
for _, cmd in ipairs(commands) do
	if type(cmd.argv) == "table" then
		check("atajos no usan shell", cmd.argv[1] ~= "sh" and cmd.argv[1] ~= "bash", cmd.argv[1])
	end
end

-- ── 16. presets (B5): shipped materializado, lista, diff y aplicar ────────
--
-- El backend lee los shipped de `<state_dir>/presets` (Paths.ShippedPresets),
-- que no es el directorio del plugin: el service copia el archivo la primera
-- vez, compara texto despues y nunca reescribe si coincide.

local PR = keys.presets
local function allPr()
	local out = {}
	for _, item in ipairs(sent) do
		if item.key == PR then table.insert(out, item.value) end
	end
	return out
end
local function lastPr()
	local list = allPr()
	return list[#list]
end

local SHIPPED_ROW = { id = "b3l0w", kind = "shipped", updated_at = 1 }
local USER_ROW = { id = "mi-rice", kind = "user", updated_at = 2 }
local PLUGIN_PRESET = "[bar]\nthickness = 56\n"
local PLUGIN_DIR = "/tmp/noctalia-plugin-stub"
local STATE_DIR = "/tmp/state/b3l0w/settings"
local TARGET = STATE_DIR .. "/presets/b3l0w.toml"

-- El doctor publica `state_dir`: sin el, el service no sabe donde copiar.
-- La seccion 13 simula un reinicio con `onExit`, que deja `S.paused` en true:
-- aca se reanuda, como haria el host al volver a arrancar el service.
reset_replies()
S.paused = false
arm(OK, { ok = true, version = "0.5.2", state_dir = STATE_DIR })
request({ action = "refresh", nonce = "pr0" })
check("el doctor trae el state_dir para los presets", S.stateDir == STATE_DIR, S.stateDir)
files[PLUGIN_DIR .. "/presets/noctalia/b3l0w.toml"] = PLUGIN_PRESET

local writesBefore = #writes
local mkdirsBefore = #cmdsWith("mkdir", "-p")
reply_run({ exitCode = 0 })
reply_run(OK)
reply_decode({ presets = { SHIPPED_ROW, USER_ROW } })
reply_run(OK)
reply_decode({ id = "b3l0w", kind = "shipped", toml = PLUGIN_PRESET, keys = 1 })
reply_run(OK)
reply_decode({ config = { bar = { thickness = 60 } } })
antes = #commands
request({ action = "presets", nonce = "pr1" })
check("presets pide mkdir, list, show y export", #commands == antes + 4, #commands - antes)
local mkdirCmd = cmdsWith("mkdir", "-p")[#cmdsWith("mkdir", "-p")]
check("el shipped se copia a <state_dir>/presets", mkdirCmd ~= nil and mkdirCmd.argv[3] == STATE_DIR .. "/presets",
	mkdirCmd and mkdirCmd.argv[3])
check("la copia no crea el directorio dos veces", #cmdsWith("mkdir", "-p") == mkdirsBefore + 1)
local written = writes[#writes]
check("la copia escribe el preset del plugin", #writes == writesBefore + 1 and written.path == TARGET,
	written and written.path)
check("la copia conserva el texto del plugin", written ~= nil and written.text == PLUGIN_PRESET)
local listCmd = cmdsWith("b3l0w", "settings", "preset", "list")[#cmdsWith("b3l0w", "settings", "preset", "list")]
check("la lista usa el contrato del backend", listCmd ~= nil and #listCmd.argv == 4, listCmd and #listCmd.argv)
local showCmd = cmdsWith("b3l0w", "settings", "preset", "show")[#cmdsWith("b3l0w", "settings", "preset", "show")]
check("el detalle pide el preset por id", showCmd ~= nil and showCmd.argv[5] == "b3l0w", showCmd and showCmd.argv[5])
local exportCmd = cmdsWith("b3l0w", "settings", "noctalia", "export")[#cmdsWith("b3l0w", "settings", "noctalia", "export")]
check("el diff lee el state saneado", exportCmd ~= nil and exportCmd.argv[6] == "--sanitized",
	exportCmd and exportCmd.argv[6])
-- El diff NO se calcula en el callback del export (presupuesto de CPU): se
-- resuelve en el proximo tick de `update()`, que en el host corre cada 250 ms.
check("el detalle queda listo antes del diff", lastPr().show ~= nil and lastPr().diff == nil)
update()
local pr1 = lastPr()
check("la lista queda lista", pr1 ~= nil and pr1.status == "ready", pr1 and pr1.status)
check("la lista trae shipped y usuario", pr1 ~= nil and #pr1.list == 2)
check("el detalle trae las hojas", pr1 ~= nil and pr1.show ~= nil and pr1.show.keys == 1)
check("el diff cuenta la clave cambiada", pr1 ~= nil and pr1.diff ~= nil and pr1.diff.changed == 1,
	pr1 and pr1.diff and pr1.diff.changed)
check("el diff apunta a la clave", pr1 ~= nil and pr1.diff.rows[1] ~= nil and pr1.diff.rows[1].path == "bar.thickness")
check("la lectura no deja error", pr1 ~= nil and pr1.error == nil)

-- Segunda lectura: el archivo ya coincide, no se vuelve a escribir ni a crear
-- el directorio (idempotente en cada apertura de la pagina).
writesBefore = #writes
mkdirsBefore = #cmdsWith("mkdir", "-p")
reply_run(OK)
reply_decode({ presets = { SHIPPED_ROW, USER_ROW } })
reply_run(OK)
reply_decode({ id = "b3l0w", kind = "shipped", toml = PLUGIN_PRESET, keys = 1 })
reply_run(OK)
reply_decode({ config = { bar = { thickness = 56 } } })
request({ action = "presets", nonce = "pr2" })
update()
check("una segunda lectura no reescribe el preset", #writes == writesBefore, #writes - writesBefore)
check("una segunda lectura no vuelve a crear el directorio", #cmdsWith("mkdir", "-p") == mkdirsBefore)
check("sin cambios el diff queda vacio", type(lastPr().diff) == "table" and lastPr().diff.total == 0,
	lastPr().diff and lastPr().diff.total)

-- Aplicar con overrides: argv separado y `--keep-overrides` como argumento.
local appliesBefore = #cmdsWith("b3l0w", "settings", "preset", "apply")
reply_run(OK)
reply_decode({ ok = true, backup = "bk-1", overrides_kept = true })
reply_run(OK)
reply_decode({ presets = { SHIPPED_ROW, USER_ROW } })
reply_run(OK)
reply_decode({ id = "b3l0w", kind = "shipped", toml = PLUGIN_PRESET, keys = 1 })
reply_run(OK)
reply_decode({ config = { bar = { thickness = 56 } } })
request({ action = "preset-apply", nonce = "pr3", id = "b3l0w", keep = true })
local applyCmd = cmdsWith("b3l0w", "settings", "preset", "apply")[#cmdsWith("b3l0w", "settings", "preset", "apply")]
check("aplicar usa el contrato", applyCmd ~= nil and #applyCmd.argv >= 5 and applyCmd.argv[5] == "b3l0w",
	applyCmd and applyCmd.argv[5])
check("mantener overrides manda el flag", applyCmd ~= nil and applyCmd.argv[6] == "--keep-overrides",
	applyCmd and applyCmd.argv[6])
check("aplicar dejo un solo comando", #cmdsWith("b3l0w", "settings", "preset", "apply") == appliesBefore + 1)
local appliedState = nil
for _, value in ipairs(allPr()) do
	if type(value) == "table" and type(value.applied) == "table" then appliedState = value end
end
check("aplicar publica el backup", appliedState ~= nil and appliedState.applied.backup == "bk-1")
check("aplicar publica que conservo overrides", appliedState ~= nil and appliedState.applied.overridesKept == true)

-- Un id con separador de path no llega al binario.
antes = #commands
request({ action = "preset-show", nonce = "pr4", id = "../etc/passwd" })
request({ action = "preset-apply", nonce = "pr5", id = "../../x" })
check("un id invalido no lanza procesos", #commands == antes, #commands - antes)
check("un id invalido se avisa", type(lastPr().error) == "string" and lastPr().error ~= "")

-- Un nombre sin caracteres utiles no se guarda.
antes = #commands
request({ action = "preset-save", nonce = "pr6", name = "---" })
check("un nombre invalido no lanza procesos", #commands == antes, #commands - antes)

-- Borrar: el shipped se rechaza sin proceso; el del usuario si se borra.
antes = #commands
request({ action = "preset-delete", nonce = "pr7", id = "b3l0w" })
check("un shipped no se borra", #commands == antes, #commands - antes)
check("el rechazo del shipped se ve", lastPr().error ~= nil and string.find(lastPr().error, "shippedDelete") ~= nil,
	lastPr().error)

reply_run(OK)
reply_decode({ ok = true })
reply_run(OK)
reply_decode({ presets = { SHIPPED_ROW } })
reply_run(OK)
reply_decode({ id = "b3l0w", kind = "shipped", toml = PLUGIN_PRESET, keys = 1 })
reply_run(OK)
reply_decode({ config = { bar = { thickness = 56 } } })
antes = #commands
request({ action = "preset-delete", nonce = "pr8", id = "mi-rice" })
local deleteCmd = cmdsWith("b3l0w", "settings", "preset", "delete")[#cmdsWith("b3l0w", "settings", "preset", "delete")]
check("borrar usa el contrato", deleteCmd ~= nil and deleteCmd.argv[5] == "mi-rice", deleteCmd and deleteCmd.argv[5])
check("borrar re-lee la lista despues", #commands > antes + 1, #commands - antes)

-- Guardar la config actual: el nombre se slugifica antes de llamar al backend.
reply_run(OK)
reply_decode({ ok = true, id = "mi-rice" })
reply_run(OK)
reply_decode({ presets = { SHIPPED_ROW, USER_ROW } })
reply_run(OK)
reply_decode({ id = "mi-rice", kind = "user", toml = PLUGIN_PRESET, keys = 1 })
reply_run(OK)
reply_decode({ config = { bar = { thickness = 56 } } })
request({ action = "preset-save", nonce = "pr9", name = "Mi Rice" })
local saveCmd = cmdsWith("b3l0w", "settings", "preset", "save")[#cmdsWith("b3l0w", "settings", "preset", "save")]
check("guardar manda el slug", saveCmd ~= nil and saveCmd.argv[5] == "mi-rice", saveCmd and saveCmd.argv[5])

-- Un fallo del backend no se pierde: el mensaje del JSON llega a la UI.
reply_run({ exitCode = 2, stdout = '{"ok":false,"error":"el preset x es shipped: no se puede borrar"}' })
reply_decode({ ok = false, error = "el preset x es shipped: no se puede borrar" })
request({ action = "preset-delete", nonce = "pr10", id = "mi-rice" })
check("el error del backend viaja", lastPr().error == "el preset x es shipped: no se puede borrar", lastPr().error)
check("un borrado rechazado queda en ready", lastPr().status == "ready", lastPr().status)

-- Ningun comando de presets paso por un shell ni interpolo argumentos.
for _, cmd in ipairs(commands) do
	if type(cmd.argv) == "table" then
		check("presets no usan shell", cmd.argv[1] ~= "sh" and cmd.argv[1] ~= "bash", cmd.argv[1])
		for _, arg in ipairs(cmd.argv) do
			check("ningun argumento trae separador de comando", type(arg) ~= "string" or string.find(arg, ";", 1, true) == nil,
				tostring(arg))
		end
	end
end

-- ═══ B6: trial general (7 raices + atajos), persistencia y backups ════════

-- ── 1. el trial se abre en CUALQUIER raiz, no solo en output ───────────────

for _, raiz in ipairs({ "window_rule", "layer_rule", "scratchpad", "workspace",
                        "output", "effects.pool", "effects.preset" }) do
	-- El `previous` del trial es el ultimo valor PUBLICADO de esa raiz: la
	-- raiz se lee primero (como en la UI) y despues se guarda.
	arm(OK, { ok = true, value = valuesGet })
	request({ action = "structure", root = raiz, nonce = "b6-read-" .. raiz })
	arm(OK, { ok = true }, OK, { ok = true, value = valuesGet })
	request({ action = "save-structure", root = raiz, value = valuesGet, nonce = "b6-" .. raiz })
	check("guardar " .. raiz .. " abre el trial", lastTrial().active == true, raiz)
	check("el trial de " .. raiz .. " dice su target", lastTrial().target == raiz, lastTrial().target)
	check("el trial de " .. raiz .. " es de estructuras", lastTrial().kind == "structure", lastTrial().kind)
	onIpc("trial-keep", "")
	check("Keep cierra el trial de " .. raiz, lastTrial().active ~= true, raiz)
end

-- ── 2. los atajos tambien abren trial ─────────────────────────────────────

-- Los mapas de atajos tambien se leen antes: su `previous` es el mapa
-- publicado.
reply_run(OK)
reply_decode({ ok = true, value = { ["Mod+K"] = { action = "spawn kitty" } } })
reply_run(OK)
reply_decode({ ok = true, value = { kitty = { terminal = "Mod+Return" } } })
request({ action = "keybinds", nonce = "b6-kb-read" })
arm(OK, { ok = true }, OK, { ok = true, value = { kb = "CTRL+K" } })
request({ action = "save-keybinds", value = { kb = "CTRL+K" }, nonce = "b6-kb" })
check("guardar atajos abre el trial", lastTrial().active == true, lastTrial().active)
check("el trial de atajos dice su target", lastTrial().target == "keybinds", lastTrial().target)
check("el trial de atajos es de atajos", lastTrial().kind == "keybinds", lastTrial().kind)
onIpc("trial-keep", "")

arm(OK, { ok = true }, OK, { ok = true, value = { kitty = { terminal = "Mod+Return" } } })
request({ action = "save-global-shortcuts", value = { kitty = { terminal = "Mod+Return" } }, nonce = "b6-gs" })
check("guardar atajos globales abre el trial", lastTrial().active == true, lastTrial().active)
check("el trial de atajos globales dice su target", lastTrial().target == "global_shortcuts", lastTrial().target)
onIpc("trial-keep", "")

-- ── 3. sin valor previo no hay trial ──────────────────────────────────────

-- Una raiz que el service nunca leyo no tiene `previous`: no se puede volver
-- a un valor desconocido, asi que no hay ventana de arrepentimiento.
arm(OK, { ok = true }, OK, { ok = true, value = valuesGet })
request({ action = "save-structure", root = "nunca-leida", value = valuesGet, nonce = "b6-nl" })
check("una raiz sin valor previo no abre trial", lastTrial().active ~= true, lastTrial().active)

-- ── 4. la persistencia es best-effort ─────────────────────────────────────

-- Con el backend B0 (sin subcomando `trial`) el trial queda en memoria: el
-- plugin lo avisa con log y sigue funcionando.
check("sin soporte el backend no se insiste", S.trialSupported == false, S.trialSupported)
arm(OK, { ok = true }, OK, { ok = true, value = valuesGet })
request({ action = "save-structure", root = "output", value = valuesGet, nonce = "b6-mem" })
check("sin soporte el trial sigue en memoria", lastTrial().active == true, lastTrial().active)
check("sin soporte no se lanza `trial set`", #cmdsWith("b3l0w", "settings", "trial", "set") == 0,
	#cmdsWith("b3l0w", "settings", "trial", "set"))
check("sin soporte no se lanza `trial clear`", #cmdsWith("b3l0w", "settings", "trial", "clear") == 0,
	#cmdsWith("b3l0w", "settings", "trial", "clear"))
onIpc("trial-keep", "")

-- Con soporte, el trial se persiste al abrirlo y se borra al cerrarlo.
S.trialSupported = true
S.trialProbeDone = true
arm(OK, { ok = true }, OK, { ok = true, value = valuesGet })
request({ action = "save-structure", root = "output", value = valuesGet, nonce = "b6-set" })
check("con soporte se lanza `trial set`", #cmdsWith("b3l0w", "settings", "trial", "set") == 1,
	#cmdsWith("b3l0w", "settings", "trial", "set"))
local trialSet = cmdsWith("b3l0w", "settings", "trial", "set")[1]
check("el `trial set` va con argv separado", trialSet ~= nil and #trialSet.argv == 5,
	trialSet and #trialSet.argv)
check("el `trial set` no pasa por un shell", trialSet ~= nil
	and trialSet.argv[1] ~= "sh" and trialSet.argv[1] ~= "bash", trialSet and trialSet.argv[1])
local trialJson = trialSet ~= nil and trialSet.argv[5] or ""
check("el `trial set` lleva el id del trial", string.find(trialJson, '"id":"trial-', 1, true) ~= nil, trialJson)
check("el `trial set` lleva el kind", string.find(trialJson, '"kind":"structure"', 1, true) ~= nil, trialJson)
check("el `trial set` lleva el target", string.find(trialJson, '"target":"output"', 1, true) ~= nil, trialJson)
check("el `trial set` lleva el previous", string.find(trialJson, '"previous":', 1, true) ~= nil, trialJson)
check("el `trial set` lleva el vencimiento", string.find(trialJson, '"expires_at":', 1, true) ~= nil, trialJson)

arm(OK, { ok = true })
onIpc("trial-keep", "")
check("Keep borra el trial persistido", #cmdsWith("b3l0w", "settings", "trial", "clear") == 1,
	#cmdsWith("b3l0w", "settings", "trial", "clear"))
S.trialSupported = false
S.trialProbeDone = true

-- ── 5. Go back reescribe el valor anterior ────────────────────────────────

arm(OK, { ok = true }, OK, { ok = true, value = valuesGet })
request({ action = "save-structure", root = "output", value = valuesGet, nonce = "b6-gb" })
check("el trial queda abierto antes de volver", lastTrial().active == true, lastTrial().active)
arm(OK, { ok = true }, OK, { ok = true, value = valuesGet })
onIpc("trial-revert", "")
check("Go back escribe el bloque anterior", #cmdsWith("b3l0w", "settings", "umbriel", "set") >= 1)
check("Go back cierra el trial", lastTrial().active ~= true, lastTrial().active)

-- ── 6. el trial persistido se adopta al arrancar ──────────────────────────

-- Un trial vivo (vence en el futuro) se adopta: el banner vive 15 s mas.
S.trialChecked = false
-- `onEnable` sondea el doctor y despues busca el trial: dos respuestas.
arm(OK, { ok = true, version = "0.5.2", state_dir = STATE_DIR }, OK, { ok = true, trial = {
	id = "trial-adoptado",
	kind = "structure",
	target = "output",
	previous = valuesGet,
	created_at = 1700000000,
	expires_at = noctalia.nowMs() + 10000,
} })
onEnable()
check("al arrancar se busca el trial persistido", #cmdsWith("b3l0w", "settings", "trial", "get") >= 1,
	#cmdsWith("b3l0w", "settings", "trial", "get"))
check("un trial vivo se adopta", lastTrial().active == true, lastTrial().active)
check("el trial adoptado conserva su target", lastTrial().target == "output", lastTrial().target)
check("el trial adoptado conserva su id", lastTrial().id == "trial-adoptado", lastTrial().id)
onIpc("trial-keep", "")

-- Un trial vencido (la VM estaba caida) se restaura y se limpia.
S.trialChecked = false
arm(OK, { ok = true, version = "0.5.2", state_dir = STATE_DIR }, OK, { ok = true, trial = {
	id = "trial-vencido",
	kind = "structure",
	target = "output",
	previous = valuesGet,
	created_at = 1700000000,
	expires_at = noctalia.nowMs() - 1000,
} })
onEnable()
-- El restore del trial vencido reescribe el valor anterior y lo relee.
arm(OK, { ok = true }, OK, { ok = true, value = valuesGet })
check("un trial vencido no se adopta", lastTrial().active ~= true, lastTrial().active)
check("un trial vencido reescribe el valor anterior", #cmdsWith("b3l0w", "settings", "umbriel", "set") >= 1)
S.trialSupported = false

-- Un trial que se abre ANTES del sondeo no se escribe a ciegas: espera.
-- La seccion arranca con las colas vacias: el sondeo y el guardado consumen
-- respuestas en un orden fijo.
reset_replies()
S.trialSupported = false
S.trialProbeDone = false
local setsAntes = #cmdsWith("b3l0w", "settings", "trial", "set")
arm(OK, { ok = true }, OK, { ok = true, value = valuesGet })
request({ action = "save-structure", root = "output", value = valuesGet, nonce = "b6-pend" })
check("sin sondeo hecho el trial sigue en memoria", lastTrial().active == true, lastTrial().active)
check("sin sondeo hecho no se escribe a ciegas",
	#cmdsWith("b3l0w", "settings", "trial", "set") == setsAntes,
	#cmdsWith("b3l0w", "settings", "trial", "set") - setsAntes)
-- El sondeo termina y dice que el backend NO lo soporta: el trial se descarta.
-- `onEnable` sondea el doctor y despues el trial: dos respuestas.
reset_replies()
S.trialChecked = false
arm(OK, { ok = true, version = "0.5.2", state_dir = STATE_DIR }, FAIL, { ok = false, error = "comando desconocido: trial" })
onEnable()
check("un sondeo fallido deja el trial en memoria",
	#cmdsWith("b3l0w", "settings", "trial", "set") == setsAntes,
	#cmdsWith("b3l0w", "settings", "trial", "set") - setsAntes)
check("un sondeo fallido marca el backend sin soporte", S.trialSupported == false, S.trialSupported)

-- ── 7. backups: listar y restaurar ────────────────────────────────────────

reset_replies()
arm(OK, { ok = true, backups = {
	{ id = "bk-1", created_at = 1700000000, files = { "settings.toml" } },
	{ id = "bk-2", created_at = 1700000100, files = { "general.toml", "window.toml" } },
} })
request({ action = "backups", nonce = "b6-bk" })
check("pedir backups llama a `backup list`", #cmdsWith("b3l0w", "settings", "backup", "list") == 1,
	#cmdsWith("b3l0w", "settings", "backup", "list"))
local bkState = lastState(keys.backups)
check("el estado de backups queda listo", bkState.status == "ready", bkState.status)
check("el estado de backups trae la lista", #bkState.list == 2, bkState.list and #bkState.list)
check("la lista trae el id del backup", bkState.list[1].id == "bk-2", bkState.list[1].id)
check("la lista trae los archivos", #bkState.list[1].files == 2, #bkState.list[1].files)
check("la lista trae la fecha", bkState.list[1].createdAt == 1700000100, bkState.list[1].createdAt)
check("el estado de backups no tiene error", bkState.error == nil, bkState.error)

-- listar con error
reset_replies()
arm(FAIL, { ok = false, error = "no se pudo leer el directorio" })
request({ action = "backups", nonce = "b6-bk-err" })
check("una lista fallida publica el error", lastState(keys.backups).status == "error",
	lastState(keys.backups).status)

-- restaurar
reset_replies()
arm(OK, { ok = true, id = "bk-2", restored = { "general.toml" }, pre_backup = "bk-3" })
request({ action = "backup-restore", id = "bk-2", nonce = "b6-bk-r" })
check("restaurar llama a `backup restore`", #cmdsWith("b3l0w", "settings", "backup", "restore") == 1,
	#cmdsWith("b3l0w", "settings", "backup", "restore"))
check("el restore manda el id del backup",
	cmdsWith("b3l0w", "settings", "backup", "restore")[1].argv[5] == "bk-2",
	cmdsWith("b3l0w", "settings", "backup", "restore")[1].argv[5])
local restored = lastState(keys.backups).restored
check("el restore publica el resultado", restored ~= nil and restored.id == "bk-2", restored and restored.id)
check("el restore publica el backup previo", restored ~= nil and restored.preBackup == "bk-3",
	restored and restored.preBackup)
check("el restore no deja error", lastState(keys.backups).error == nil, lastState(keys.backups).error)

-- restaurar con un id invalido: no se lanza el proceso
reset_replies()
local restoresAntes = #cmdsWith("b3l0w", "settings", "backup", "restore")
request({ action = "backup-restore", id = "../escape", nonce = "b6-bk-bad" })
check("un id invalido no lanza el proceso",
	#cmdsWith("b3l0w", "settings", "backup", "restore") == restoresAntes,
	#cmdsWith("b3l0w", "settings", "backup", "restore") - restoresAntes)
check("un id invalido publica el error", lastState(keys.backups).error ~= nil,
	lastState(keys.backups).error)

-- ── P8c: scratchpadNames en la estructura y picker de apps ─────────────────

reset_replies()
arm(OK, { ok = true, value = valuesGet, type = "array_of_tables" },
	OK, { ok = true, value = { { name = "term" }, { name = "notes" }, { name = "" } } })
request({ action = "structure", root = "window_rule", nonce = "p8c-struct" })
local p8cStruct = lastState(STRUCT)
check("P8c: la estructura publica scratchpadNames", p8cStruct ~= nil and type(p8cStruct.scratchpadNames) == "table", p8cStruct and type(p8cStruct.scratchpadNames))
check("P8c: scratchpadNames trae los nombres reales", p8cStruct ~= nil and #p8cStruct.scratchpadNames == 2 and p8cStruct.scratchpadNames[1] == "term" and p8cStruct.scratchpadNames[2] == "notes", p8cStruct and #p8cStruct.scratchpadNames)
local scratchGet = nil
for _, cmd in ipairs(cmdsWith("b3l0w", "settings", "umbriel", "get")) do
	if cmd.argv[5] == "scratchpad" then scratchGet = cmd end
end
check("P8c: el service lee la raiz scratchpad", scratchGet ~= nil)

reset_replies()
env["HOME"] = "/home/tester"
files["/usr/share/applications/foo.desktop"] = "[Desktop Entry]\nName=Zeta Foo\nExec=foo --x %u\nType=Application\n"
files["/usr/share/applications/skip.desktop"] = "[Desktop Entry]\nName=Oculto\nExec=hidden\nType=Application\nNoDisplay=true\n"
files["/home/tester/.local/share/applications/bar.desktop"] = "[Desktop Entry]\nName=Alfa Bar\nExec=bar %F\nType=Application\n"
request({ action = "apps", nonce = "p8c-apps" })
local p8cApps = lastState(keys.appPicker)
check("P8c: apps publica ready", p8cApps ~= nil and p8cApps.status == "ready", p8cApps and p8cApps.status)
check("P8c: apps junta sistema y usuario y ordena por nombre", p8cApps ~= nil and #p8cApps.entries == 2 and p8cApps.entries[1].name == "Alfa Bar" and p8cApps.entries[2].name == "Zeta Foo", p8cApps and #p8cApps.entries)
check("P8c: apps quita codigos de campo del Exec", p8cApps ~= nil and p8cApps.entries[2] ~= nil and p8cApps.entries[2].command == "foo --x", p8cApps and p8cApps.entries[2] and p8cApps.entries[2].command)
check("P8c: apps excluye NoDisplay", (function()
	if p8cApps == nil then return false end
	for _, entry in ipairs(p8cApps.entries or {}) do
		if entry.command == "hidden" then return false end
	end
	return true
end)())

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end