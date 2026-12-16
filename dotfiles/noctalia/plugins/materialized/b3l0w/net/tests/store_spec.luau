--!nocheck
-- Spec del store: la API vieja (load/save/copy) y el snapshot versionado.
--
-- El disco es un diccionario en memoria: el spec no toca el filesystem real.

local checks = 0
local failures = 0

local function fail(label, detail)
	failures += 1
	print("FALLA: " .. label .. (detail and (": " .. detail) or ""))
end

local function eq(actual, expected, label)
	checks += 1
	if actual ~= expected then
		fail(label, "esperaba " .. tostring(expected) .. ", obtuve " .. tostring(actual))
	end
end

local function ok(condition, label)
	checks += 1
	if not condition then
		fail(label, nil)
	end
end

-- ── el host simulado ────────────────────────────────────────────────────

local files = {}
local encoded = nil
local decoded = nil
local dataDir = "/data"
local decodeThrows = false
local encodeThrows = false
local encodeReturnsNil = false
local writeResult = true

noctalia.pluginDataDir = function()
	return dataDir
end
noctalia.readFile = function(path)
	return files[path]
end
noctalia.writeFile = function(path, text)
	if writeResult ~= true then
		return writeResult
	end
	files[path] = text
	return true
end
noctalia.json = {
	encode = function(value)
		if encodeThrows then
			error("encode: JSON invalido")
		end
		encoded = value
		if encodeReturnsNil then
			return nil
		end
		return "json:" .. tostring(value and value.version)
	end,
	decode = function(_: string)
		if decodeThrows then
			error("decode: JSON invalido")
		end
		return decoded
	end,
}

-- ── load / save ─────────────────────────────────────────────────────────

eq(store.load("no-existe.json"), nil, "store: load de un archivo ausente")
eq(store.load("vacio.json"), nil, "store: load de un archivo vacío")
files["/data/vacio.json"] = ""
eq(store.load("vacio.json"), nil, "store: load de un archivo vacío (en disco)")

files["/data/snapshot.json"] = "json:1"
decoded = { version = 1, at = 7 }
local loaded = store.load("snapshot.json")
eq(loaded.version, 1, "store: load devuelve lo decodificado")
eq(loaded.at, 7, "store: load conserva los campos")

decoded = "no es una tabla"
eq(store.load("snapshot.json"), nil, "store: load de un JSON que no es tabla")

eq(store.save("snapshot.json", { version = 1 }), true, "store: save devuelve true")
eq(files["/data/snapshot.json"], "json:1", "store: save escribe en el directorio del plugin")
eq(encoded.version, 1, "store: save serializa lo que le pasó")

dataDir = nil
eq(store.save("snapshot.json", { version = 1 }), false, "store: save sin directorio no escribe")
eq(store.load("snapshot.json"), nil, "store: load sin directorio no lee")
dataDir = "/data"

-- ── copy ────────────────────────────────────────────────────────────────

local original = { a = 1, nested = { b = 2 } }
local copia = store.copy(original)
eq(copia.a, 1, "store: copy copia los valores")
eq(copia.nested.b, 2, "store: copy copia lo anidado")
ok(copia.nested ~= original.nested, "store: copy no comparte las tablas anidadas")
copia.nested.b = 99
eq(original.nested.b, 2, "store: copy no muta el original")
eq(store.copy(5), 5, "store: copy de un número devuelve el número")

-- ── el snapshot versionado ──────────────────────────────────────────────

local data = { at = 42, ts = { backend = "Running" }, sun = { state = "active" }, local_ip = "10.0.0.1" }
eq(store.saveSnapshot("snapshot.json", 1, data), true, "store: saveSnapshot escribe")
eq(encoded.version, 1, "store: saveSnapshot mete la versión")
eq(encoded.at, 42, "store: saveSnapshot conserva at")
eq(encoded.ts.backend, "Running", "store: saveSnapshot conserva ts")
eq(encoded.sun.state, "active", "store: saveSnapshot conserva sun")
eq(encoded.local_ip, "10.0.0.1", "store: saveSnapshot conserva local_ip")
eq(files["/data/snapshot.json"], "json:1", "store: saveSnapshot escribe el archivo del plugin")

-- La copia evita que el snapshot guardado se mute por referencia.
data.ts.backend = "Stopped"
eq(encoded.ts.backend, "Running", "store: saveSnapshot no comparte el origen")

decoded = { version = 1, at = 42 }
local snapshot = store.loadSnapshot("snapshot.json", 1)
eq(snapshot.version, 1, "store: loadSnapshot de la versión pedida")
eq(snapshot.at, 42, "store: loadSnapshot devuelve los datos")

eq(store.loadSnapshot("snapshot.json", 2), nil, "store: loadSnapshot de otra versión")
decoded = { version = "1" }
eq(store.loadSnapshot("snapshot.json", 1), nil, "store: loadSnapshot de una versión que no es número")
decoded = nil
eq(store.loadSnapshot("snapshot.json", 1), nil, "store: loadSnapshot sin archivo")
decoded = "no es una tabla"
eq(store.loadSnapshot("snapshot.json", 1), nil, "store: loadSnapshot de un JSON que no es tabla")

-- ── el host falla ───────────────────────────────────────────────────────

decodeThrows = true
eq(store.load("snapshot.json"), nil, "store: load con un decode que lanza")
eq(store.loadSnapshot("snapshot.json", 1), nil, "store: loadSnapshot con un decode que lanza")
decodeThrows = false

encodeThrows = true
eq(store.save("roto.json", { version = 1 }), false, "store: save con un encode que lanza")
encodeThrows = false

encodeReturnsNil = true
eq(store.save("roto.json", { version = 1 }), false, "store: save con un encode que devuelve nil")
encodeReturnsNil = false

writeResult = nil
eq(store.save("roto.json", { version = 1 }), false, "store: save con un writeFile que devuelve nil")
writeResult = true
eq(store.save("roto.json", { version = 1 }), true, "store: save con un writeFile que devuelve true")

print("checks: " .. tostring(checks))
print("fallas: " .. tostring(failures))
