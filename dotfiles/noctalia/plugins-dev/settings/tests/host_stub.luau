-- Stub de host para renderizar el panel Noctalia sin sesion grafica.
-- Se concatena al principio del archivo de test, seguido de los modulos
-- inlineados (sin sus require) y del spec. Ver references/verification.md.
--
-- Lo que el spec ve (todos `local` del mismo chunk):
--   captured.tree   arbol del ultimo panel.render
--   renders.n       cantidad de renders
--   values          estado simulado: values[clave] = valor antes de abrir
--   config          ajustes del plugin para probar los defaults
--   sent            pedidos publicados por el panel ({ key, value })
--   fire(clave, v)  dispara los watchers de esa clave, sin host

local captured = { tree = nil }
local renders = { n = 0 }
local values = {}
local config = {}
local watchers = {}
local sent = {}
-- Service: cada `runAsync` se registra en `commands`; `reply_run` siembra el
-- resultado que recibe el callback y `reply_decode` el valor que devuelve
-- `json.decode` (el stub no parsea JSON de verdad).
local commands = {}
local replies = {}
local decoded_queue = {}
-- Reloj del host: `nowMs()` devuelve este valor y el spec lo adelanta para
-- probar el vencimiento del trial sin dormir 15 s.
local clock = { now = 0 }
-- Cada `setUpdateInterval` queda registrado: el trial cambia el tick a 1 s.
local intervals = {}
-- Ultimo valor que paso por `json.encode`. El stub no serializa de verdad
-- (el texto de una tabla siempre es "{}"), asi que el spec mira el valor.
local encodedValues = {}
-- Archivos del host simulado: `readFile` devuelve lo sembrado y `writeFile`
-- lo guarda y registra en `writes` (B5 materializa el preset shipped). Un path
-- sin sembrar devuelve nil, como el host real.
local files = {}
local writes = {}
local failWrites = {}
-- Variables de entorno del host simulado (P7: el service lee HOME para
-- `~/.config/sunshine/`). Solo devuelve lo sembrado; si no, nil.
local env = {}
-- `removeFile` deja rastro: el service borra el archivo de la contrasena al
-- terminar y el spec verifica que no queda el secreto en disco.
local removed = {}

local function reply_run(result)
	table.insert(replies, result)
end

local function reply_decode(value)
	table.insert(decoded_queue, value)
end

-- Vacía las respuestas sembradas. Un spec que arranca una seccion con estado
-- propio no puede heredar un decode sin consumir de la seccion anterior: la
-- cola es FIFO y un sobrante corre el valor de todas las llamadas siguientes.
local function reset_replies()
	replies = {}
	decoded_queue = {}
end

-- Cualquier ui.* devuelve el mismo nodo generico: el spec mira props y
-- children, no la implementacion del control.
local function ctor(name)
	return function(props, children)
		return { __name = name, props = props or {}, children = children or {} }
	end
end

ui = setmetatable({}, { __index = function(_, name) return ctor(name) end })

local function noop() end

panel = setmetatable({
	render = function(tree)
		captured.tree = tree
		renders.n += 1
	end,
}, { __index = function() return noop end })

barWidget = setmetatable({}, { __index = function() return noop end })

noctalia = setmetatable({
	-- Placeholders: `{name}` se sustituye para poder medir textos con números.
	tr = function(k, args)
		local text = tostring(k)
		if type(args) == "table" then
			for name, value in pairs(args) do
				text = string.gsub(text, "{" .. name .. "}", tostring(value))
			end
		end
		return text
	end,
	trp = function(k, args) return noctalia.tr(k, args) end,
	getColor = function() return nil end,
	isDarkMode = function() return true end,
	nowMs = function(override)
		if override ~= nil then return override end
		return clock.now
	end,
	setUpdateInterval = function(ms) table.insert(intervals, ms) end,
	formatTime = function() return "00:00" end,
	-- Explicito: sin el, el metatable devuelve una funcion y
	-- `if noctalia.getConfig(clave)` queda verdadero para toda clave.
	getConfig = function(key) return config[key] end,
	getSetting = function() return nil end,
	commandExists = function() return true end,
	pluginDataDir = function() return "/tmp/noctalia-host-stub" end,
	pluginDir = function() return "/tmp/noctalia-plugin-stub" end,
	getenv = function(name) return env[name] end,
	readFile = function(path)
		if files[path] ~= nil then return files[path] end
		return nil, "no such file"
	end,
	listDir = function(path)
		local prefix = tostring(path)
		if string.sub(prefix, -1) ~= "/" then prefix = prefix .. "/" end
		local out = {}
		for name in pairs(files) do
			if string.sub(name, 1, #prefix) == prefix then
				local rest = string.sub(name, #prefix + 1)
				if string.find(rest, "/", 1, true) == nil then table.insert(out, rest) end
			end
		end
		table.sort(out)
		return out
	end,
	writeFile = function(path, text)
		table.insert(writes, { path = path, text = text })
		if failWrites[path] == true then return false, "write failed" end
		files[path] = text
		return true
	end,
	mkdirAll = function(_path) return true end,
	renameFile = function(from, to)
		if files[from] == nil then return false, "missing source" end
		files[to] = files[from]
		files[from] = nil
		return true
	end,
	removeFile = function(path)
		table.insert(removed, path)
		files[path] = nil
		return true
	end,
	json = {
		encode = function(value)
			local kind = type(value)
			if kind == "boolean" or kind == "number" then return tostring(value) end
			if kind == "string" then return '"' .. value .. '"' end
			table.insert(encodedValues, value)
			return "{}"
		end,
		decode = function(_text)
			local queued = table.remove(decoded_queue, 1)
			if queued ~= nil then return queued end
			return {}
		end,
	},
	string = { trim = function(s) return s end },
	runAsync = function(argv, onDone, timeout)
		table.insert(commands, { argv = argv, timeout = timeout })
		local queued = table.remove(replies, 1)
		if queued ~= nil and type(onDone) == "function" then onDone(queued) end
		return true
	end,
	loadFont = function() return nil, nil end,
	osd = { show = noop },
	sound = {
		load = function(_, _, onLoaded)
			if type(onLoaded) == "function" then onLoaded(true) end
			return true
		end,
		play = noop,
	},
	outputs = function()
		return { { name = "HEADLESS-1", description = "stub", width = 1920, height = 1080, x = 0, y = 0, scale = 1, pixelWidth = 1920, pixelHeight = 1080, scaleFactor = 1, focused = true } }
	end,
	state = {
		get = function(key) return values[key] end,
		set = function(key, value) table.insert(sent, { key = key, value = value }) end,
		watch = function(key, cb)
			watchers[key] = watchers[key] or {}
			table.insert(watchers[key], cb)
		end,
	},
}, { __index = function() return noop end })

-- El spec dispara los watchers a mano: prueba el camino de datos nuevo y el
-- caso "render con el panel cerrado" sin host.
local function fire(key, value)
	for _, cb in ipairs(watchers[key] or {}) do
		cb(value)
	end
end
