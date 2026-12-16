--!nocheck
-- Stub del host para ejercitar el service (el orquestador) sin sesión gráfica.
--
-- El service es el único que habla con el CLI: el stub intercepta
-- `noctalia.runAsync` y responde como lo haría `b3l0w we`. Lo que el service
-- publica (`noctalia.state.set`) y el canal de pedidos (`noctalia.state.watch`)
-- quedan registrados para que el spec los lea y los use, igual que el panel.
--
-- El JSON es mínimo a propósito: el stub sólo codifica lo que devuelve y
-- recupera lo que él mismo codificó (no es un parser).

local function escapa(s)
	local out = string.gsub(s, "\\", "\\\\")
	out = string.gsub(out, '"', '\\"')
	out = string.gsub(out, "\n", "\\n")
	out = string.gsub(out, "\r", "\\r")
	out = string.gsub(out, "\t", "\\t")
	return out
end

local function json(valor)
	local t = type(valor)
	if valor == nil then
		return "null"
	elseif t == "boolean" then
		return tostring(valor)
	elseif t == "number" then
		if valor ~= valor or valor == math.huge or valor == -math.huge then
			return "null"
		end
		return string.format("%.14g", valor)
	elseif t == "string" then
		return '"' .. escapa(valor) .. '"'
	elseif t == "table" then
		local cantidad = 0
		for _ in pairs(valor) do
			cantidad = cantidad + 1
		end
		local partes = {}
		if cantidad == #valor then
			for _, item in ipairs(valor) do
				partes[#partes + 1] = json(item)
			end
			return "[" .. table.concat(partes, ",") .. "]"
		end
		for key, item in pairs(valor) do
			if type(key) == "string" then
				partes[#partes + 1] = '"' .. escapa(key) .. '":' .. json(item)
			end
		end
		return "{" .. table.concat(partes, ",") .. "}"
	end
	return "null"
end

-- Lo que responde el CLI según el comando.
local function responde(cmd)
	if string.find(cmd, "'solid'", 1, true) then
		-- `we solid --color #x --out RUTA`: el CLI escribe el PNG.
		local out = string.match(cmd, "'%-%-out' '([^']*)'")
		if out ~= nil then
			TEST.files[out] = true
		end
		return { ok = true }
	end
	if string.find(cmd, "'list'", 1, true) then
		return { ok = true, items = TEST.catalog }
	end
	if string.find(cmd, "'status'", 1, true) then
		return TEST.status
	end
	return { ok = true }
end

TEST = {
	now = 1700000000000,
	config = {},
	files = {},
	writes = {},
	watchers = {},
	cmds = {},
	logs = {},
	outputs = { { name = "eDP-1" }, { name = "HDMI-A-1" } },
	focused = "eDP-1",
	interval = nil,
	-- `we status --json`: { ok, items } con un renglón por proceso vivo.
	status = { ok = true, items = {} },
	-- `we list --json`: el catálogo del workshop.
	catalog = {
		{
			id = "123",
			title = "Ciudad",
			type = "scene",
			preview = "/tmp/123.jpg",
			thumb = "/tmp/123.jpg",
			compat = { state = "partial", video = "/tmp/123.mp4", duration = 12 },
		},
	},
	json_cache = {},
}

-- El estado con el que arranca el plugin: `last.output` es el comodín "*",
-- o sea "se aplicó a todas las salidas".
TEST.state_raw = '{"version":1,"last":{"id":"123","output":"*"}}'
TEST.state_table = { version = 1, last = { id = "123", output = "*" } }
TEST.json_cache[TEST.state_raw] = TEST.state_table

noctalia = {
	state = {
		get = function(key)
			return TEST.writes[key]
		end,
		set = function(key, value)
			TEST.writes[key] = value
		end,
		watch = function(key, fn)
			TEST.watchers[key] = fn
		end,
	},
	getConfig = function(key)
		return TEST.config[key]
	end,
	log = function(msg)
		TEST.logs[#TEST.logs + 1] = tostring(msg)
	end,
	notify = function() end,
	notifyError = function() end,
	tr = function(key)
		return key
	end,
	nowMs = function()
		return TEST.now
	end,
	setUpdateInterval = function(ms)
		TEST.interval = ms
	end,
	pluginDataDir = function()
		return "/data"
	end,
	outputs = function()
		return TEST.outputs
	end,
	focusedOutputName = function()
		return TEST.focused
	end,
	setWallpaper = function(out, path)
		TEST.writes["__wallpaper"] = { output = out, path = path }
	end,
	setWallpaperEnabled = function(out, enabled)
		TEST.writes["__wallpaper_enabled"] = { output = out, enabled = enabled }
	end,
	fileExists = function(path)
		return TEST.files[path] == true
	end,
	readFile = function(path)
		local contenido = TEST.files[path]
		if contenido ~= nil then
			return contenido
		end
		if path == "/data/state.json" then
			return TEST.state_raw
		end
		return nil
	end,
	writeFile = function(path, contenido)
		TEST.files[path] = contenido
		return true
	end,
	download = function(url, dest, cb)
		TEST.files[dest] = true
		if cb then
			cb(true)
		end
	end,
	expandPath = function(path)
		return path
	end,
	runAsync = function(cmd, cb)
		TEST.cmds[#TEST.cmds + 1] = cmd
		local result = { exitCode = 0, stdout = "", stderr = "" }
		-- Sólo el CLI (`b3l0w we`) responde JSON; el resto son comandos de
		-- shell (ls, mkdir, kill, pgrep).
		if string.find(cmd, "b3l0w we", 1, true) then
			local payload = responde(cmd)
			local stdout = json(payload)
			TEST.json_cache[stdout] = payload
			result.stdout = stdout
		end
		if cb then
			cb(result)
		end
	end,
	json = {
		encode = json,
		decode = function(raw)
			if type(raw) ~= "string" then
				return nil
			end
			return TEST.json_cache[raw]
		end,
	},
}
