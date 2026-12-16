-- Stub de host para renderizar la pantalla de b3l0w/kanban sin sesión gráfica.
-- Va al principio del bundle; los specs ven `captured`, `renders`, `values`,
-- `CONFIG`, `LOG` y `fire`.

local captured = { tree = nil }
local renders = { n = 0 }
local values = {}
local watchers = {}
local LOG = {}
local CONFIG = {
	appearance_font_scale = 100,
	appearance_density = "standard",
	board_cards_per_column = 25,
	board_stale_days = 7,
	pr_default_filter = "all",
	issue_default_filter = "all",
	default_dashboard = "board",
	animations = false,
}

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
	tr = function(key) return tostring(key) end,
	trp = function(key) return tostring(key) end,
	getColor = function() return "#808080" end,
	isDarkMode = function() return true end,
	nowMs = function() return 0 end,
	formatTime = function() return "00:00" end,
	getConfig = function(key) return CONFIG[key] end,
	getSetting = function(key) return CONFIG[key] end,
	pluginDataDir = function() return "/tmp/noctalia-kanban-stub" end,
	readFile = function() return nil end,
	writeFile = function() return true end,
	log = function(line) LOG[#LOG + 1] = tostring(line) end,
	openSettings = function() end,
	notify = function() end,
	notifyError = function() end,
	json = { encode = function() return "{}" end, decode = function() return {} end },
	outputs = function()
		return { { name = "eDP-1", width = 1920, height = 1080, focused = true } }
	end,
	state = {
		get = function(key) return values[key] end,
		set = function(key, value) values[key] = value end,
		watch = function(key, cb)
			watchers[key] = watchers[key] or {}
			table.insert(watchers[key], cb)
		end,
	},
}, { __index = function() return noop end })

local function fire(key, value)
	for _, cb in ipairs(watchers[key] or {}) do
		cb(value)
	end
end

local function walk(node, fn)
	if type(node) ~= "table" or node.__name == nil then
		return
	end
	fn(node)
	for _, child in ipairs(node.children or {}) do
		walk(child, fn)
	end
end

local function find_key(node, key)
	local found = nil
	walk(node, function(item)
		if item.props.key == key then
			found = item
		end
	end)
	return found
end

local function collect_texts(node)
	local out = {}
	walk(node, function(item)
		if type(item.props.text) == "string" then
			out[#out + 1] = item.props.text
		end
	end)
	return table.concat(out, "\n")
end

local function find_text(node, wanted)
	local found = nil
	walk(node, function(item)
		if item.props.text == wanted then
			found = item
		end
	end)
	return found
end
