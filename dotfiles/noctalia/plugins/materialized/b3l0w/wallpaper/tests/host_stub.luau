--!nocheck
-- Stubs mínimos del host de Noctalia para ejercitar la pantalla sin sesión
-- gráfica: `ui.*` devuelve un árbol inspeccionable y `noctalia.*` guarda el
-- estado falso que cada caso ajusta desde TEST.
--
-- Lo concatena tests/run.sh delante de lib/screen.luau y tests/panel_spec.luau.

local function mk(name)
	return function(props, children)
		if props ~= nil and type(props) ~= "table" then
			error("ui." .. name .. ": props no-table")
		end
		return { __name = name, props = props or {}, children = children or {} }
	end
end

ui = setmetatable({}, { __index = function(_, k) return mk(k) end })

local function default_store()
	return {
		version = 1,
		defaults = {},
		overrides = {},
		properties = {},
		blocklist = {},
		cycle = { active = false, minutes = 15, order = "sequential", ids = {} },
		last = {},
		source = "engine",
		sync_colors = true,
		show_compat_warning = true,
		debug = false,
		local_sort = "name",
		color = nil,
		wallhaven_max = 1200,
		wallhaven_filters = nil,
		view = {
			mode = "carousel",
			columns = 4,
			spacing = 15,
			apply_on = true,
			view_label = true,
			carousel = { layout = "full", w = 0, h = 0, progress = true, slots = 5, panel_w = 0 },
			grid = { layout = "full", w = 0, h = 0, progress = false, slots = 5, panel_w = 0 },
		},
		favorites = {},
	}
end

local function default_catalog()
	local items = {}
	for i = 1, 20 do
		items[i] = { id = "w" .. i, title = "Wallpaper " .. i, kind = "video", thumb = "/tmp/x.jpg", preview = "/tmp/x.jpg" }
	end
	return { items = items, source = "engine", loading = false, error = nil }
end

TEST = {
	store = default_store(),
	catalog = default_catalog(),
	status = { running = false, paused = false, cycle = { active = false, count = 0, minutes = 15 }, wallhaven = nil },
	config = {},
	requests = {},
	watchers = {},
	panel_entries = {},
	tree = nil,
	toggled = nil,
	settings_opened = false,
	now = 1700000000000,
	writes = {},
	bar = { glyph = nil, tooltip = nil, text = nil },
}

function TEST.reset()
	TEST.store = default_store()
	TEST.catalog = default_catalog()
	TEST.status = { running = false, paused = false, cycle = { active = false, count = 0, minutes = 15 }, wallhaven = nil }
	TEST.config = {}
	TEST.requests = {}
	TEST.panel_entries = {}
	TEST.tree = nil
	TEST.toggled = nil
	TEST.settings_opened = false
	TEST.now = 1700000000000
	TEST.writes = {}
	TEST.bar = { glyph = nil, tooltip = nil, text = nil }
end

function TEST.last_request()
	return TEST.requests[#TEST.requests]
end

-- El host puede tener varios entries residentes escuchando la misma clave; el
-- runner los carga en un solo archivo, así que `watch` acumula.
function TEST.emit(key: string, value: any): ()
	for _, fn in ipairs(TEST.watchers[key] or {}) do
		fn(value)
	end
end

noctalia = {
	state = {
		get = function(key)
			if key == "wes_store" then
				return TEST.store
			elseif key == "wes_catalog" then
				return TEST.catalog
			elseif key == "wes_status" then
				return TEST.status
			elseif key == "panel_entry" then
				return TEST.panel_entries
			elseif key == "wes_screen" or key == "wes_panel_open" then
				return TEST.writes[key]
			end
			return nil
		end,
		watch = function(key, fn)
			TEST.watchers[key] = TEST.watchers[key] or {}
			table.insert(TEST.watchers[key], fn)
		end,
		set = function(key, value)
			TEST.writes[key] = value
			if key == "wes_request" then
				TEST.requests[#TEST.requests + 1] = value
			end
		end,
	},
	getConfig = function(key)
		return TEST.config[key]
	end,
	getSetting = function()
		return true
	end,
	getColor = function()
		return nil
	end,
	isDarkMode = function()
		return true
	end,
	tr = function(key, subst)
		return key
	end,
	log = function() end,
	notify = function() end,
	notifyError = function() end,
	nowMs = function()
		TEST.now += 1000
		return TEST.now
	end,
	outputs = function()
		return { { name = "eDP-1" }, { name = "HDMI-A-1" } }
	end,
	focusedOutputName = function()
		return "eDP-1"
	end,
	readFile = function()
		return nil
	end,
	writeFile = function()
		return true
	end,
	runAsync = function() end,
	json = {
		encode = function()
			return "{}"
		end,
		decode = function()
			return TEST.panel_entries
		end,
	},
	togglePanel = function(id)
		TEST.toggled = id
	end,
	openSettings = function()
		TEST.settings_opened = true
	end,
	setWallpaper = function() end,
	setWallpaperEnabled = function() end,
	setUpdateInterval = function() end,
}

barWidget = {
	setGlyph = function(name)
		TEST.bar.glyph = name
	end,
	setText = function(text)
		TEST.bar.text = text
	end,
	setTooltip = function(text)
		TEST.bar.tooltip = text
	end,
}

panel = {
	render = function(tree)
		TEST.tree = tree
	end,
	close = function() end,
	setNeedsFrameTick = function() end,
	openContextMenu = function() end,
}
