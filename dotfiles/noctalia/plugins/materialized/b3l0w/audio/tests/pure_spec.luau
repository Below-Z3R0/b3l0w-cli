-- Specs puros de la GEOMETRÍA, las CLAVES y el ESTADO de b3l0w/audio:
-- tokens, panel_size, keys, state y store. Sin host, sin sesión gráfica.
--
-- El runner (`tests/run.sh pure`) genera las copias de `lib/` con un stub de
-- host y concatena este archivo con un preámbulo que deja las librerías en
-- globals (igual que `panel_spec.luau` con `PANEL_APP` y `TEST`).
--
--   ./tests/run.sh pure

local tokens = TOKENS
local panel_size = PANEL_SIZE
local keys = KEYS
local state = STATE
local store = STORE
local stub = STUB
local service_actions = SERVICE_ACTIONS

local passed, failed = 0, 0

-- (ok, label, detail): el condicional primero, como en el resto de los specs.
local function check(ok, label, detail)
	if ok then
		passed += 1
		print("ok   " .. label)
	else
		failed += 1
		local extra = ""
		if detail ~= nil then
			extra = "  -> " .. tostring(detail)
		end
		print("FAIL " .. label .. extra)
	end
end

-- Comparación de igualdad: el valor real va en el detalle si falla.
local function eq(real, esperado, label)
	check(real == esperado, label, real)
end

-- ── 1. tokens: la densidad ───────────────────────────────────────────

check(type(tokens.densityFor) == "function", "tokens tiene densityFor")

for _, nombre in ipairs({ "compact", "cozy", "comfortable" }) do
	local d = tokens.densityFor(nombre)
	local referencia = ({ compact = "compact", cozy = "cozy", comfortable = "comfortable" })[nombre]
	eq(d.row, tokens.row[referencia], nombre .. ": la fila es la de " .. referencia)
	eq(d.slider, tokens.slider[referencia], nombre .. ": el slider es el de " .. referencia)
	eq(d.gap, d.pad, nombre .. ": el gap es el pad")
end

eq(tokens.densityFor("cozy").pad, tokens.space.md, "cozy: el pad es md")
eq(tokens.densityFor("compact").pad, tokens.space.sm, "compact: el pad es sm")
eq(tokens.densityFor("comfortable").pad, tokens.space.lg, "comfortable: el pad es lg")

-- El default es cozy: es lo que siembra el manifest.
eq(tokens.densityFor("raro").pad, tokens.densityFor("cozy").pad, "una densidad desconocida cae en cozy")
eq(tokens.densityFor(nil).row, tokens.densityFor("cozy").row, "sin densidad cae en cozy")
check(tokens.space.md > tokens.space.sm, "el pad crece con la densidad")
check(tokens.row.comfortable > tokens.row.cozy and tokens.row.cozy > tokens.row.compact, "la fila crece con la densidad")

-- ── 2. panel_size: el ancho y el alto de los dos modos ───────────────

eq(panel_size.width("compact"), 640, "el ancho del compacto es 640")
eq(panel_size.width("float"), 1120, "el ancho del flotante es 1120")
eq(panel_size.width("cualquiera"), 640, "un modo desconocido usa el ancho compacto")
eq(panel_size.maxHeight("compact"), 720, "el alto máximo del compacto es 720")
eq(panel_size.maxHeight("float"), 820, "el alto máximo del flotante es 820")
eq(panel_size.maxHeight("cualquiera"), 720, "un modo desconocido usa el alto compacto")
eq(panel_size.PAD_H, 12, "PAD_H es 12")
eq(panel_size.BODY_SLACK, 24, "BODY_SLACK es 24")
eq(panel_size.SIDEBAR_W, 190, "la sidebar mide 190")
eq(panel_size.HEADER_H + panel_size.TABS_H + panel_size.FOOTER_H, 104, "el cromo suma 104")

-- ── 3. panel_size: el ancho útil del contenido ───────────────────────

eq(panel_size.contentWidth("compact"), 616, "el compacto: 640 menos el padding")
eq(panel_size.contentWidth("float"), 906, "el flotante: 1120 menos la sidebar y el padding")
check(panel_size.contentWidth("float") < panel_size.contentWidth("compact") * 2, "el flotante es más ancho que el compacto")

-- ── 4. panel_size: el viewport ───────────────────────────────────────

local chrome = panel_size.chrome("compact")
eq(chrome, 104, "el cromo del compacto es 104")

local limit_compact = panel_size.maxHeight("compact") - panel_size.BODY_SLACK - chrome
eq(panel_size.viewport("compact", chrome, 0), 1, "contenido 0: el viewport nunca baja de 1")
eq(panel_size.viewport("compact", chrome, 100), 100, "contenido chico: el viewport es el contenido")
eq(panel_size.viewport("compact", chrome, 10000), limit_compact, "contenido grande: el viewport se corta en el límite")
eq(panel_size.viewport("compact", chrome, 0 / 0), 1, "contenido NaN: cae al mínimo")
eq(panel_size.viewport("compact", chrome, math.huge), 1, "contenido infinito: cae al mínimo")
eq(panel_size.viewport("compact", chrome, -50), 1, "contenido negativo: cae al mínimo")

local limit_float = panel_size.maxHeight("float") - panel_size.BODY_SLACK - panel_size.chrome("float")
eq(panel_size.viewport("float", panel_size.chrome("float"), 10000), limit_float, "el flotante tiene su propio límite")
check(limit_float > limit_compact, "el flotante entra más contenido que el compacto")

-- ── 5. panel_size: el alto de la card ────────────────────────────────
--
-- Los esperados van LITERALES, nunca `panel_size.CARD_BASE` ni
-- `tokens.row.cozy`: un esperado armado con el valor que se quiere probar
-- mueve los dos lados de la igualdad y la aserción no distingue nada
-- (`CARD_BASE = 200` pasaba los 89 checks anteriores).
--
-- Tabla del contrato: base = CARD_BASE (64) + la fila de la densidad, y cada
-- bloque suma filas de esa misma densidad.
--   cozy        64 + 56 = 120 (fila 56)
--   compact     64 + 48 = 112 (fila 48)
--   comfortable 64 + 64 = 128 (fila 64)

eq(panel_size.cardHeight({ density = "cozy" }), 120, "la card base cozy mide 120")
eq(panel_size.cardHeight({ density = "compact" }), 112, "la card base compacta mide 112")
eq(panel_size.cardHeight({ density = "comfortable" }), 128, "la card base cómoda mide 128")
eq(panel_size.cardHeight({ density = "raro" }), 120, "una densidad desconocida mide la base cozy")
eq(panel_size.cardHeight({}), 120, "sin opciones la card mide la base cozy")

eq(panel_size.cardHeight({ density = "cozy", profiles = 2 }), 232, "dos perfiles suman dos filas: 232")
eq(panel_size.cardHeight({ density = "cozy", codecs = 1 }), 176, "un códec suma una fila: 176")
eq(panel_size.cardHeight({ density = "cozy", channels = 3 }), 288, "tres canales suman tres filas: 288")
eq(panel_size.cardHeight({ density = "cozy", balance = true }), 176, "el balance suma una fila: 176")
eq(panel_size.cardHeight({ density = "cozy", advanced = true }), 232, "el bloque avanzado suma dos filas: 232")

local todo = panel_size.cardHeight({ density = "cozy", profiles = 1, codecs = 1, channels = 2, balance = true, advanced = true })
eq(todo, 512, "la card cozy completa mide 512")

local card_compact = panel_size.cardHeight({ density = "compact", profiles = 1, codecs = 1, channels = 2, balance = true, advanced = true })
local card_comfortable = panel_size.cardHeight({ density = "comfortable", profiles = 1, codecs = 1, channels = 2, balance = true, advanced = true })
eq(card_compact, 448, "la card compacta completa mide 448")
eq(card_comfortable, 576, "la card cómoda completa mide 576")
check(card_compact < todo, "la densidad compacta achica la card", card_compact)
check(card_comfortable > todo, "la densidad cómoda agranda la card", card_comfortable)

-- Un conteo roto no rompe la geometría.
eq(panel_size.cardHeight({ density = "cozy", profiles = 0 / 0 }), 120, "perfiles NaN: la card no cambia")
eq(panel_size.cardHeight({ density = "cozy", profiles = math.huge }), 120, "perfiles infinitos: la card no cambia")

-- ── 6. keys: la identidad y las 24 acciones ──────────────────────────

eq(keys.id, "b3l0w/audio", "el id del plugin es b3l0w/audio")
eq(keys.state, "b3l0w_audio_state", "la clave de estado es b3l0w_audio_state")
eq(keys.request, "b3l0w_audio_request", "la clave de pedido es b3l0w_audio_request")
eq(keys.panels.compact, "b3l0w/audio:panel", "el panel compacto tiene su id")
eq(keys.panels.float, "b3l0w/audio:float", "el panel flotante tiene su id")
eq(keys.panelId("float"), keys.panels.float, "panelId devuelve el flotante")
eq(keys.panelId("compact"), keys.panels.compact, "panelId devuelve el compacto")
eq(#keys.actions, 24, "hay 24 acciones")

local unicas = {}
local repetidas = 0
for _, action in ipairs(keys.actions) do
	if unicas[action] then
		repetidas += 1
	end
	unicas[action] = true
end
eq(repetidas, 0, "no hay acciones repetidas")
check(keys.isAction("refresh"), "refresh es una acción")
check(not keys.isAction("no_existe"), "una acción inventada no es acción")

-- La lista de keys es EXACTAMENTE la tabla ACTIONS del service.
local faltan = {}
local sobran = {}
for _, action in ipairs(service_actions) do
	if not keys.isAction(action) then
		table.insert(faltan, action)
	end
end
for _, action in ipairs(keys.actions) do
	local esta = false
	for _, otra in ipairs(service_actions) do
		if otra == action then
			esta = true
		end
	end
	if not esta then
		table.insert(sobran, action)
	end
end
check(#faltan == 0, "toda acción del service está en keys", table.concat(faltan, ","))
check(#sobran == 0, "keys no inventa acciones", table.concat(sobran, ","))

-- ── 7. state: publicar, mirar y pedir ────────────────────────────────

check(type(state.publish) == "function", "state tiene publish")
check(type(state.get) == "function", "state tiene get")
check(type(state.watch) == "function", "state tiene watch")
check(type(state.send) == "function", "state tiene send")

-- Publicar copia en profundidad: el panel no puede mutar el snapshot.
local snapshot = { sinks = { { id = 55, volume = 90 } }, at = 1 }
local publicado = state.publish(snapshot)
publicado.sinks[1].volume = 10
eq(snapshot.sinks[1].volume, 90, "publish copia en profundidad")

-- El watcher se registra con la clave de estado.
stub.watchers = {}
state.watch(function() end)
eq(#stub.watchers, 1, "watch registra un watcher")
eq(stub.watchers[1].key, keys.state, "watch mira la clave de estado")

-- Dos pedidos en el MISMO milisegundo: el nonce tiene que ser distinto.
stub.sent = {}
stub.nowMsValue = 1700000000000
local primero = state.send("refresh")
local segundo = state.send("refresh")
check(primero.nonce ~= segundo.nonce, "dos pedidos en el mismo ms tienen nonces distintos",
	primero.nonce .. " vs " .. segundo.nonce)
eq(primero.action, "refresh", "el payload lleva la acción")
eq(stub.nowMsValue, 1700000000000, "el stub devuelve siempre el mismo milisegundo")
eq(#stub.sent, 2, "los dos pedidos se publicaron")
eq(stub.sent[1].key, keys.request, "el pedido va a la clave de request")

-- El nonce usa el reloj del host (nowMs), no el reloj de CPU.
check(string.find(primero.nonce, "1700000000000", 1, true) ~= nil, "el nonce lleva el reloj del host", primero.nonce)

-- El payload se copia: el que llama no lo ve mutado.
local extra = { name = "sink" }
local pedido = state.send("set_volume", extra)
extra.name = "otro"
eq(pedido.name, "sink", "send copia el payload")

-- ── 8. store: el shape persistido ───────────────────────────────────

local defaults = store.defaults()
local migrado_vacio = store.migrate({})
local migrado_basura = store.migrate("no soy una tabla")

local function shape(tabla)
	local lista = {}
	for key in pairs(tabla) do
		table.insert(lista, key)
	end
	table.sort(lista)
	return table.concat(lista, ",")
end

eq(shape(migrado_vacio), shape(defaults), "migrate devuelve el shape de defaults")
eq(shape(migrado_basura), shape(defaults), "una basura migrada devuelve el shape de defaults")
eq(defaults.version, store.SNAPSHOT_VERSION, "el default trae la versión")
check(type(defaults.sinks) == "table" and #defaults.sinks == 0, "el default trae los sinks vacíos")
check(type(defaults.sources) == "table" and #defaults.sources == 0, "el default trae las fuentes vacías")
eq(defaults.defaultSinkName, "", "el default no fija la salida")
eq(defaults.at, 0, "el default no fija la hora")

local viejo = store.migrate({ version = 1, sinks = { { id = 55 } }, defaultSinkName = "analog", at = 42 })
eq(viejo.defaultSinkName, "analog", "migrate conserva la salida")
check(#viejo.sinks == 1 and viejo.sinks[1].id == 55, "migrate conserva los sinks", #viejo.sinks)
eq(viejo.at, 42, "migrate conserva la hora")
check(type(store.migrate({ sinks = "no soy una tabla" }).sinks) == "table", "un sinks roto vuelve a la lista vacía")

-- copy es profundo.
local original = { a = { b = { c = 1 } } }
local copia = store.copy(original)
copia.a.b.c = 2
eq(original.a.b.c, 1, "copy es profundo")

-- ── resumen ──────────────────────────────────────────────────────────

print("")
print(string.format("%d checks, %d fallos", passed + failed, failed))
if failed > 0 then
	error("fallaron " .. failed .. " checks")
end
