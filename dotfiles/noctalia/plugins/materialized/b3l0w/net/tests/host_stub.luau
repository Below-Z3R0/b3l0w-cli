-- Stub del host para correr los specs puros sin sesión gráfica.
--
-- El runner concatena este archivo con los módulos inlined y con el spec:
-- todo lo de acá queda en el mismo chunk, así que el spec ve `ui`, `panel` y
-- `noctalia` como globales, y puede pisar sus valores por caso.

local captured = { tree = nil }
local renders = { n = 0 }
local values: { [string]: any } = {}
local watchers: { [string]: { (any) -> () } } = {}

-- Cualquier `ui.*` devuelve el mismo nodo genérico: el spec mira props y
-- children, no la implementación del control.
local function ctor(name: string)
	return function(props: any, children: any)
		return { __name = name, props = props or {}, children = children or {} }
	end
end

ui = setmetatable({}, { __index = function(_, name: string) return ctor(name) end })

local function noop() end

panel = setmetatable({
	render = function(tree: any)
		captured.tree = tree
		renders.n += 1
	end,
	close = function() noop() end,
}, { __index = function() return noop end })

barWidget = setmetatable({}, { __index = function() return noop end })

noctalia = setmetatable({
	tr = function(key: string) return tostring(key) end,
	trp = function(key: string) return tostring(key) end,
	-- El spec pisa estos dos para fijar un caso (roles del tema, ajustes).
	getColor = function(_: string) return "#808080" end,
	isDarkMode = function() return true end,
	getConfig = function(_: string) return nil end,
	getSetting = function(_: string) return nil end,
	pluginDataDir = function() return "/tmp/b3l0w-net-stub" end,
	readFile = function(_: string) return nil end,
	writeFile = function(_: string) return true end,
	nowMs = function() return 0 end,
	log = function(_: string) noop() end,
	json = { encode = function(_: any) return "{}" end, decode = function(_: string) return {} end },
	state = {
		get = function(key: string) return values[key] end,
		set = function(_: string, _: any) noop() end,
		watch = function(key: string, cb: any)
			watchers[key] = watchers[key] or {}
			table.insert(watchers[key], cb)
		end,
	},
}, { __index = function() return noop end })

-- El spec dispara los watchers a mano: así prueba el camino de datos sin
-- host.
local function fire(key: string, value: any)
	for _, cb in ipairs(watchers[key] or {}) do
		cb(value)
	end
end
