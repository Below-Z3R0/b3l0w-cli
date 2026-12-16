--!strict
-- Modelo puro de la pagina de Sunshine (P7 + P8d-1).
--
-- Modulo sin host: no lee archivos ni lanza procesos. El service lee
-- `~/.config/sunshine/sunshine.conf` y `~/.config/sunshine/apps.json`, y este
-- modulo normaliza lo que se muestra, valida los cambios y edita el conf
-- linea a linea (preservando comentarios, orden y claves desconocidas).
-- **Las credenciales de Sunshine NO se leen nunca**: el service solo abre
-- esos dos archivos, y la pagina ni siquiera conoce la ruta del archivo de
-- credenciales.
--
-- Formato medido (wayland-1, 2026-12-14):
--
--   sunshine.conf:
--     capture = wlr
--     encoder = vaapi
--     output_name = eDP-1
--     sunshine_name = parrallel-cachyos
--
--   apps.json:
--     { "env": { "PATH": "..." },
--       "apps": [ { "name": "Desktop", "image-path": "desktop.png" },
--                 { "name": "Steam Big Picture",
--                   "detached": ["setsid steam steam://open/bigpicture"], ... } ] }
--
--   `sunshine --version` mezcla logs y la version viene en una linea:
--     [...]: Info: Sunshine version: 2026.1127.15710 commit: 019b1ba...
--
--   `systemctl --user is-active sunshine` -> "active" | "inactive" | "failed"

local M = {}

local function str(value: any): string
	if type(value) == "string" then return value end
	return ""
end

local function trim(value: string): string
	return (string.gsub(value, "^%s*(.-)%s*$", "%1"))
end

-- Las claves de `sunshine.conf` que muestra la pagina en la fila resumen.
M.CONF_KEYS = {
	{ id = "capture", titleKey = "sunshine.config.capture" },
	{ id = "encoder", titleKey = "sunshine.config.encoder" },
	{ id = "output_name", titleKey = "sunshine.config.outputName" },
	{ id = "sunshine_name", titleKey = "sunshine.config.sunshineName" },
}

M.CONF_KEY_SET = {}
for _, item in ipairs(M.CONF_KEYS) do M.CONF_KEY_SET[item.id] = true end

-- Claves que NUNCA se exponen ni se editan desde el panel (rutas internas,
-- certificados y estado con credenciales).
M.PROHIBITED = {
	credentials_file = true,
	pkey = true,
	cert = true,
	file_state = true,
	log_path = true,
}

-- Esquema editable de `sunshine.conf` (P8d-1). Fuente de valores: doc oficial
-- de configuracion de LizardByte (medida en la investigacion P8d, §2 y §6.1).
M.CONF_SCHEMA = {
	{ key = "capture", kind = "select", titleKey = "sunshine.config.capture", choices = { "wlr", "kwin", "kms", "x11", "nvfbc" }, hintKey = "sunshine.config.hintCapture" },
	{ key = "encoder", kind = "select", titleKey = "sunshine.config.encoder", choices = { "vaapi", "nvenc", "quicksync", "amdvce", "vulkan", "software" } },
	{ key = "output_name", kind = "text", titleKey = "sunshine.config.outputName", pattern = "^[A-Za-z0-9._-]+$", hintKey = "sunshine.config.hintOutputName" },
	{ key = "sunshine_name", kind = "text", titleKey = "sunshine.config.sunshineName", minLen = 1, maxLen = 63 },
	{ key = "port", kind = "int", titleKey = "sunshine.config.port", min = 1029, max = 65514, hintKey = "sunshine.config.hintPort" },
	{ key = "origin_web_ui_allowed", kind = "select", titleKey = "sunshine.config.originWebUi", choices = { "pc", "lan", "wan" }, default = "lan", hintKey = "sunshine.config.hintOrigin" },
	{ key = "address_family", kind = "select", titleKey = "sunshine.config.addressFamily", choices = { "ipv4", "both" }, default = "ipv4" },
	{ key = "min_log_level", kind = "select", titleKey = "sunshine.config.minLogLevel", choices = { "verbose", "debug", "info", "warning", "error", "fatal", "none" }, default = "info" },
	{ key = "locale", kind = "text", titleKey = "sunshine.config.locale", pattern = "^[A-Za-z][A-Za-z0-9_%-]*$", optional = true },
	{ key = "audio_sink", kind = "text", titleKey = "sunshine.config.audioSink", pattern = "^[A-Za-z0-9._:%-]+$", optional = true, hintKey = "sunshine.config.hintAudioSink" },
	{ key = "stream_audio", kind = "toggle", titleKey = "sunshine.config.streamAudio", choices = { "enabled", "disabled" } },
	{ key = "controller", kind = "toggle", titleKey = "sunshine.config.controller", choices = { "enabled", "disabled" } },
	{ key = "keyboard", kind = "toggle", titleKey = "sunshine.config.keyboard", choices = { "enabled", "disabled" } },
	{ key = "mouse", kind = "toggle", titleKey = "sunshine.config.mouse", choices = { "enabled", "disabled" } },
	{ key = "upnp", kind = "toggle", titleKey = "sunshine.config.upnp", choices = { "enabled", "disabled" }, hintKey = "sunshine.config.hintUpnp" },
	{ key = "system_tray", kind = "toggle", titleKey = "sunshine.config.systemTray", choices = { "enabled", "disabled" } },
}

M.CONF_SCHEMA_MAP = {}
for _, item in ipairs(M.CONF_SCHEMA) do M.CONF_SCHEMA_MAP[item.key] = item end

function M.confSchema(key: any): any?
	if type(key) ~= "string" then return nil end
	return M.CONF_SCHEMA_MAP[key]
end

function M.isProhibited(key: any): boolean
	return type(key) == "string" and M.PROHIBITED[key] == true
end

-- `clave = valor` por linea; ignora comentarios (# o ;) y lineas vacias.
-- El valor puede venir entre comillas: se quitan las que envuelven todo.
function M.parseConf(text: any): { [string]: string }
	local out: { [string]: string } = {}
	if type(text) ~= "string" then return out end
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		local clean = trim(line)
		if clean ~= "" and string.sub(clean, 1, 1) ~= "#" and string.sub(clean, 1, 1) ~= ";" then
			local key, value = string.match(clean, "^([^=]+)=(.*)$")
			if key ~= nil then
				key = trim(key)
				value = trim(value)
				local quoted = string.match(value, '^"(.*)"$') or string.match(value, "^'(.*)'$")
				if quoted ~= nil then value = quoted end
				if key ~= "" then out[key] = value end
			end
		end
	end
	return out
end

-- El valor de una clave de la config ("" si no esta).
function M.confValue(conf: any, key: string): string
	if type(conf) ~= "table" then return "" end
	return str(conf[key])
end

-- La config tiene algo para mostrar (al menos una de las claves).
function M.hasConf(conf: any): boolean
	if type(conf) ~= "table" then return false end
	for _, item in ipairs(M.CONF_KEYS) do
		if str(conf[item.id]) ~= "" then return true end
	end
	for _, item in ipairs(M.CONF_SCHEMA) do
		if str(conf[item.key]) ~= "" then return true end
	end
	return false
end

-- Valida `key`/`value` contra CONF_SCHEMA. Devuelve `(ok, errKey, normalized)`.
-- Rechaza claves prohibidas, fuera del schema y valores fuera de rango/enum.
function M.validateConf(key: any, value: any): (boolean, string?, string?)
	if type(key) ~= "string" or key == "" then return false, "key" end
	if M.PROHIBITED[key] then return false, "prohibited" end
	local schema = M.CONF_SCHEMA_MAP[key]
	if schema == nil then return false, "key" end
	if type(value) == "number" then value = tostring(value) end
	if type(value) ~= "string" then return false, "value" end
	if string.find(value, "\n", 1, true) ~= nil or string.find(value, "\r", 1, true) ~= nil then return false, "value" end
	local clean = trim(value)
	if clean ~= value then return false, "value" end
	if schema.optional == true and clean == "" then return true, nil, "" end
	if schema.kind == "select" or schema.kind == "toggle" then
		for _, choice in ipairs(schema.choices or {}) do
			if clean == choice then return true, nil, clean end
		end
		return false, "choice"
	end
	if schema.kind == "int" then
		local number = tonumber(clean)
		if number == nil then return false, "int" end
		if number ~= math.floor(number) then return false, "int" end
		if schema.min ~= nil and number < schema.min then return false, "range" end
		if schema.max ~= nil and number > schema.max then return false, "range" end
		return true, nil, tostring(math.floor(number))
	end
	-- text
	if clean == "" and schema.optional ~= true then return false, "empty" end
	if schema.minLen ~= nil and #clean < schema.minLen then return false, "length" end
	if schema.maxLen ~= nil and #clean > schema.maxLen then return false, "length" end
	if schema.pattern ~= nil and string.match(clean, schema.pattern) == nil then return false, "pattern" end
	return true, nil, clean
end

-- Formato de un valor para el conf: sin espacios/riesgos va desnudo; si
-- tiene espacios o caracteres que confundirian el parser, va entre comillas.
function M.formatConfValue(value: any): string
	local text = str(value)
	if text ~= "" and string.match(text, "^[%w%._%-:/@+,%%]+$") ~= nil then return text end
	return '"' .. (string.gsub(text, '"', '\\"')) .. '"'
end

-- Edicion linea a linea de `sunshine.conf` (puro):
--   * reemplaza la linea `key = ...` si existe (preserva indentacion y el
--     resto de la linea como comentario final);
--   * agrega `key = value` al final si no existe (con salto de linea previo);
--   * preserva comentarios, lineas vacias, orden y claves desconocidas;
--   * nunca toca lineas de claves prohibidas ni claves fuera del schema.
-- Devuelve el texto nuevo (si la clave no es editable, el original intacto).
function M.editConf(text: any, key: any, value: any): string
	local source = if type(text) == "string" then text else ""
	if type(key) ~= "string" or key == "" then return source end
	if M.PROHIBITED[key] or M.CONF_SCHEMA_MAP[key] == nil then return source end
	local ok, _err, normalized = M.validateConf(key, value)
	if not ok then return source end
	local rendered = key .. " = " .. M.formatConfValue(normalized)
	if source == "" then return rendered .. "\n" end
	local out: { string } = {}
	local replaced = false
	local hadTrailingNewline = string.sub(source, -1) == "\n"
	for line in string.gmatch(source .. "\n", "([^\n]*)\n") do
		local clean = trim(line)
		local indent = string.match(line, "^(%s*)") or ""
		local matchedKey = nil
		if clean ~= "" and string.sub(clean, 1, 1) ~= "#" and string.sub(clean, 1, 1) ~= ";" then
			local rawKey, rest = string.match(clean, "^([^=]+)=(.*)$")
			if rawKey ~= nil and trim(rawKey) == key then
				matchedKey = key
				-- Conserva un comentario al final de la linea si lo hay.
				local trailing = string.match(rest or "", "%s+#(.*)$")
				local replacement = indent .. rendered
				if trailing ~= nil then replacement = replacement .. " #" .. trailing end
				table.insert(out, replacement)
				replaced = true
			end
		end
		if matchedKey == nil then table.insert(out, line) end
	end
	-- El gmatch con "\n" final agrega una ultima linea vacia: se descarta
	-- para no duplicar el salto al unir.
	if #out > 0 and out[#out] == "" and hadTrailingNewline then table.remove(out) end
	if not replaced then table.insert(out, rendered) end
	local joined = table.concat(out, "\n")
	if joined ~= "" and (not hadTrailingNewline or not replaced) then joined = joined .. "\n" end
	return joined
end

-- El comando visible de una app de `apps.json`: `cmd` (string), `detached`
-- (lista que Sunshine lanza) o el `do` de `prep-cmd`. Desktop no trae
-- ninguno: se muestra vacio (la pagina dice "sin comando").
function M.appCommand(app: any): string
	if type(app) ~= "table" then return "" end
	local cmd = trim(str(app.cmd))
	if cmd ~= "" then return cmd end
	local detached = app.detached or app["detached"]
	if type(detached) == "table" then
		local parts: { string } = {}
		for _, item in ipairs(detached) do
			if type(item) == "string" and trim(item) ~= "" then table.insert(parts, trim(item)) end
		end
		if #parts > 0 then return table.concat(parts, " ") end
	end
	local prep = app["prep-cmd"]
	if type(prep) == "table" then
		for _, item in ipairs(prep) do
			if type(item) == "table" then
				local doCmd = trim(str(item["do"]))
				if doCmd ~= "" then return doCmd end
			end
		end
	end
	return ""
end

-- Esquema editable de las apps de `apps.json` (P8d-2). Fuente: doc oficial de
-- aplicaciones de LizardByte (investigacion P8d, §6.1) y el `apps.json` real.
-- Las claves desconocidas de cada app se preservan al editar.
M.APPS_SCHEMA = {
	{ key = "name", kind = "string", titleKey = "sunshine.apps.field.name", required = true, minLen = 1, maxLen = 64 },
	{ key = "cmd", kind = "string", titleKey = "sunshine.apps.field.cmd" },
	{ key = "working-dir", kind = "string", titleKey = "sunshine.apps.field.workingDir" },
	{ key = "image-path", kind = "string", titleKey = "sunshine.apps.field.imagePath" },
	{ key = "detached", kind = "string_array", titleKey = "sunshine.apps.field.detached" },
	{ key = "prep-cmd", kind = "prep_list", titleKey = "sunshine.apps.field.prepCmd" },
	{ key = "auto-detach", kind = "bool", titleKey = "sunshine.apps.field.autoDetach" },
	{ key = "wait-all", kind = "bool", titleKey = "sunshine.apps.field.waitAll" },
	{ key = "exit-timeout", kind = "int", titleKey = "sunshine.apps.field.exitTimeout", min = 0, max = 3600 },
	{ key = "exclude-global-prep-cmd", kind = "bool", titleKey = "sunshine.apps.field.excludeGlobalPrepCmd" },
}

M.APPS_SCHEMA_MAP = {}
for _, item in ipairs(M.APPS_SCHEMA) do M.APPS_SCHEMA_MAP[item.key] = item end

M.APPS_KNOWN_ORDER = {
	"name", "cmd", "working-dir", "image-path", "detached", "prep-cmd",
	"auto-detach", "wait-all", "exit-timeout", "exclude-global-prep-cmd",
}

M.LOG_DEFAULT_LINES = 50
M.LOG_MAX_LINES = 300

function M.appsSchema(key: any): any?
	if type(key) ~= "string" then return nil end
	return M.APPS_SCHEMA_MAP[key]
end

local function copyValue(value: any): any
	if type(value) ~= "table" then return value end
	local out: any = {}
	for key, item in pairs(value) do out[key] = copyValue(item) end
	return out
end

local function stringItems(value: any): { string }
	local out: { string } = {}
	if type(value) == "string" then
		for line in string.gmatch(value .. "\n", "([^\n]*)\n") do
			local clean = trim(line)
			if clean ~= "" then table.insert(out, clean) end
		end
		return out
	end
	if type(value) ~= "table" then return out end
	for _, item in ipairs(value) do
		if type(item) == "string" and trim(item) ~= "" then table.insert(out, trim(item)) end
	end
	return out
end

local function prepItems(value: any): { any }
	local out: { any } = {}
	if type(value) ~= "table" then return out end
	for _, item in ipairs(value) do
		if type(item) == "table" then
			table.insert(out, { ["do"] = trim(str(item["do"])), undo = trim(str(item.undo)) })
		end
	end
	return out
end

local function boolValue(value: any): boolean
	return value == true or value == "true"
end

local function exitTimeoutValue(value: any): any
	if type(value) == "number" then return value end
	if type(value) == "string" and trim(value) ~= "" then
		local number = tonumber(trim(value))
		if number ~= nil then return number end
		return trim(value)
	end
	return nil
end

local function normalizeAppView(app: any): any
	return {
		name = str(app.name),
		command = M.appCommand(app),
		image = str(app["image-path"]),
		cmd = trim(str(app.cmd)),
		workingDir = trim(str(app["working-dir"])),
		imagePath = trim(str(app["image-path"])),
		detached = stringItems(app.detached),
		prep = prepItems(app["prep-cmd"]),
		autoDetach = app["auto-detach"] == true,
		waitAll = app["wait-all"] == true,
		exitTimeout = exitTimeoutValue(app["exit-timeout"]),
		excludeGlobalPrepCmd = app["exclude-global-prep-cmd"] == true,
	}
end

local function buildDoc(envRaw: any, appsRaw: any): any
	local envView: { any } = {}
	local envKeys: { string } = {}
	local rawEnv = if type(envRaw) == "table" then copyValue(envRaw) else {}
	for key, value in pairs(rawEnv) do
		if type(key) == "string" and type(value) == "string" then table.insert(envKeys, key) end
	end
	table.sort(envKeys)
	for _, key in ipairs(envKeys) do
		table.insert(envView, { name = key, value = rawEnv[key] })
	end
	local rawApps: { any } = {}
	local appsView: { any } = {}
	if type(appsRaw) == "table" then
		for _, app in ipairs(appsRaw) do
			if type(app) == "table" then
				local raw = copyValue(app)
				table.insert(rawApps, raw)
				table.insert(appsView, normalizeAppView(raw))
			end
		end
	end
	return {
		ok = true,
		err = nil,
		env = envView,
		envRaw = rawEnv,
		apps = appsView,
		appsRaw = rawApps,
		envCount = #envView,
		appCount = #appsView,
	}
end

-- Normaliza el JSON ya decodificado de `apps.json`: env como lista de pares
-- ordenada, apps como lista con nombre/comando y los campos editables, y
-- conserva `envRaw`/`appsRaw` crudos para serializar sin perder nada.
function M.parseApps(data: any): any
	if type(data) ~= "table" then
		local empty = buildDoc({}, {})
		empty.ok = false
		empty.err = "decode"
		return empty
	end
	local doc = buildDoc(if type(data.env) == "table" then data.env else {}, if type(data.apps) == "table" then data.apps else {})
	if type(data.apps) ~= "table" then
		doc.ok = false
		doc.err = "shape"
	elseif type(data.env) ~= "nil" and type(data.env) ~= "table" then
		doc.ok = false
		doc.err = "shape"
	end
	return doc
end

-- Borrador de formulario de una app (campos del schema como strings/bools).
function M.newAppDraft(): any
	return {
		name = "",
		cmd = "",
		["working-dir"] = "",
		["image-path"] = "",
		detachedText = "",
		prep = { { ["do"] = "", undo = "" } },
		["auto-detach"] = false,
		["wait-all"] = false,
		["exit-timeout"] = "",
		["exclude-global-prep-cmd"] = false,
	}
end

-- Borrador desde una app normalizada o cruda.
function M.draftFromApp(app: any): any
	local draft = M.newAppDraft()
	if type(app) ~= "table" then return draft end
	draft.name = str(app.name)
	draft.cmd = str(app.cmd)
	draft["working-dir"] = str(app.workingDir or app["working-dir"])
	draft["image-path"] = str(app.imagePath or app["image-path"] or app.image)
	local detached = stringItems(app.detached)
	if #detached > 0 then draft.detachedText = table.concat(detached, "\n") end
	local prep = app.prep or app["prep-cmd"]
	if type(prep) == "table" and #prep > 0 then
		local rows: { any } = {}
		for _, item in ipairs(prep) do
			if type(item) == "table" then
				table.insert(rows, { ["do"] = str(item["do"]), undo = str(item.undo) })
			end
		end
		if #rows > 0 then draft.prep = rows end
	end
	draft["auto-detach"] = app.autoDetach == true or app["auto-detach"] == true
	draft["wait-all"] = app.waitAll == true or app["wait-all"] == true
	draft["exclude-global-prep-cmd"] = app.excludeGlobalPrepCmd == true or app["exclude-global-prep-cmd"] == true
	local timeout = exitTimeoutValue(app.exitTimeout or app["exit-timeout"])
	if timeout ~= nil then draft["exit-timeout"] = tostring(timeout) end
	return draft
end

-- App JSON desde un borrador de formulario.
function M.draftToApp(draft: any): any
	if type(draft) ~= "table" then return { name = "" } end
	local app: any = {}
	app.name = trim(str(draft.name))
	app.cmd = trim(str(draft.cmd))
	app["working-dir"] = trim(str(draft["working-dir"]))
	app["image-path"] = trim(str(draft["image-path"]))
	local detached = stringItems(draft.detachedText)
	if type(draft.detached) == "table" then detached = stringItems(draft.detached) end
	app.detached = detached
	local prep: { any } = {}
	if type(draft.prep) == "table" then
		for _, row in ipairs(draft.prep) do
			if type(row) == "table" then
				local doCmd = trim(str(row["do"]))
				local undo = trim(str(row.undo))
				if doCmd ~= "" or undo ~= "" then
					table.insert(prep, { ["do"] = doCmd, undo = undo })
				end
			end
		end
	end
	app["prep-cmd"] = prep
	app["auto-detach"] = boolValue(draft["auto-detach"])
	app["wait-all"] = boolValue(draft["wait-all"])
	app["exclude-global-prep-cmd"] = boolValue(draft["exclude-global-prep-cmd"])
	local timeout = exitTimeoutValue(draft["exit-timeout"])
	if timeout ~= nil then app["exit-timeout"] = timeout end
	return app
end

local function existingApps(existing: any): { any }
	if type(existing) ~= "table" then return {} end
	if type(existing.appsRaw) == "table" then return existing.appsRaw end
	if type(existing.apps) == "table" then return existing.apps end
	return existing
end

-- Valida una app contra APPS_SCHEMA. Devuelve `(ok, errors)` con errores por
-- campo (`required`, `length`, `newline`, `duplicate`, `value`, `int`,
-- `range`, `bool`, `prep`). `existing` puede ser el doc o la lista de apps;
-- `index` es la posicion editada (1-based) para permitir su propio nombre.
function M.validateApp(app: any, existing: any, index: any): (boolean, any)
	local errors: any = {}
	if type(app) ~= "table" then
		errors._ = "value"
		return false, errors
	end
	local name = if type(app.name) == "string" then trim(app.name) else ""
	if type(app.name) ~= "string" or name == "" then
		errors.name = "required"
	elseif #name > 64 then
		errors.name = "length"
	elseif string.find(name, "\n", 1, true) ~= nil or string.find(name, "\r", 1, true) ~= nil then
		errors.name = "newline"
	else
		local list = existingApps(existing)
		for position, other in ipairs(list) do
			if type(other) == "table" and (index == nil or position ~= index) then
				if trim(str(other.name)) == name then
					errors.name = "duplicate"
					break
				end
			end
		end
	end
	for _, key in ipairs({ "cmd", "working-dir", "image-path" }) do
		local value = app[key]
		if value ~= nil then
			if type(value) ~= "string" then
				errors[key] = "value"
			elseif string.find(value, "\n", 1, true) ~= nil or string.find(value, "\r", 1, true) ~= nil then
				errors[key] = "newline"
			end
		end
	end
	local detached = app.detached
	if detached ~= nil then
		if type(detached) == "string" then
			if string.find(detached, "\r", 1, true) ~= nil then errors.detached = "value" end
		elseif type(detached) == "table" then
			for _, item in ipairs(detached) do
				if type(item) ~= "string" then
					errors.detached = "value"
				elseif string.find(item, "\n", 1, true) ~= nil or string.find(item, "\r", 1, true) ~= nil then
					errors.detached = "newline"
				end
			end
		else
			errors.detached = "value"
		end
	end
	local prep = app["prep-cmd"]
	if prep ~= nil then
		if type(prep) ~= "table" then
			errors["prep-cmd"] = "prep"
		else
			for _, row in ipairs(prep) do
				if type(row) ~= "table" then
					errors["prep-cmd"] = "prep"
				else
					for _, key in ipairs({ "do", "undo" }) do
						local value = row[key]
						if value ~= nil then
							if type(value) ~= "string" then
								errors["prep-cmd"] = "prep"
							elseif string.find(value, "\r", 1, true) ~= nil or string.find(value, "\n", 1, true) ~= nil then
								errors["prep-cmd"] = "newline"
							end
						end
					end
				end
			end
		end
	end
	for _, key in ipairs({ "auto-detach", "wait-all", "exclude-global-prep-cmd" }) do
		local value = app[key]
		if value ~= nil and type(value) ~= "boolean" and value ~= "true" and value ~= "false" then
			errors[key] = "bool"
		end
	end
	local timeout = app["exit-timeout"]
	if timeout ~= nil and timeout ~= "" then
		if type(timeout) ~= "number" and type(timeout) ~= "string" then
			errors["exit-timeout"] = "int"
		else
			local number = tonumber(timeout)
			if number == nil then
				errors["exit-timeout"] = "int"
			elseif number ~= math.floor(number) then
				errors["exit-timeout"] = "int"
			elseif number < 0 or number > 3600 then
				errors["exit-timeout"] = "range"
			end
		end
	end
	if next(errors) ~= nil then return false, errors end
	return true, errors
end

local function normalizedField(key: string, app: any): any
	if key == "name" then
		local value = if type(app.name) == "string" then trim(app.name) else ""
		if value == "" then return nil end
		return value
	end
	if key == "cmd" or key == "working-dir" or key == "image-path" then
		local value = if type(app[key]) == "string" then trim(app[key]) else ""
		if value == "" then return nil end
		return value
	end
	if key == "detached" then
		local list = stringItems(app.detached)
		if #list == 0 then return nil end
		return list
	end
	if key == "prep-cmd" then
		local rows: { any } = {}
		if type(app["prep-cmd"]) == "table" then
			for _, row in ipairs(app["prep-cmd"]) do
				if type(row) == "table" then
					local doCmd = trim(str(row["do"]))
					local undo = trim(str(row.undo))
					if doCmd ~= "" or undo ~= "" then
						table.insert(rows, { ["do"] = doCmd, undo = undo })
					end
				end
			end
		end
		if #rows == 0 then return nil end
		return rows
	end
	if key == "auto-detach" or key == "wait-all" or key == "exclude-global-prep-cmd" then
		if boolValue(app[key]) then return true end
		return nil
	end
	if key == "exit-timeout" then
		local timeout = exitTimeoutValue(app["exit-timeout"])
		if type(timeout) == "number" then return timeout end
		if type(timeout) == "string" and tonumber(timeout) ~= nil then return tonumber(timeout) end
		return nil
	end
	return nil
end

-- Aplica un cambio de app (alta si `index` es nil, edicion si es 1-based).
-- Preserva `env`, las demas apps y las claves desconocidas de la app editada.
-- Devuelve `(doc, ok, errors)`; si la validacion falla devuelve el doc igual.
function M.upsertApp(doc: any, index: any, app: any): (any, boolean, any)
	local base = if type(doc) == "table" and type(doc.appsRaw) == "table" then doc else buildDoc({}, {})
	local rawList: { any } = {}
	for _, item in ipairs(base.appsRaw) do table.insert(rawList, copyValue(item)) end
	local position = nil
	if index ~= nil then
		position = tonumber(index)
		if position == nil or position ~= math.floor(position) or position < 1 or position > #rawList then
			return base, false, { index = "range" }
		end
	end
	local ok, errors = M.validateApp(app, base, position)
	if not ok then return base, false, errors end
	local target: any = if position ~= nil then rawList[position] else {}
	for _, key in ipairs(M.APPS_KNOWN_ORDER) do
		-- En edicion, una clave ausente (nil) conserva la que ya estaba; una
		-- cadena/lista vacia o false la borra (el borrador manda todo).
		if position == nil or app[key] ~= nil then
			local value = normalizedField(key, app)
			if value == nil then
				target[key] = nil
			else
				target[key] = value
			end
		end
	end
	if position ~= nil then
		rawList[position] = target
	else
		table.insert(rawList, target)
	end
	return buildDoc(base.envRaw, rawList), true, {}
end

-- Borra la app en `index` (1-based). Devuelve `(doc, ok)`.
function M.deleteApp(doc: any, index: any): (any, boolean)
	local base = if type(doc) == "table" and type(doc.appsRaw) == "table" then doc else buildDoc({}, {})
	local position = tonumber(index)
	if position == nil or position ~= math.floor(position) or position < 1 or position > #base.appsRaw then
		return base, false
	end
	local rawList: { any } = {}
	for positionIndex, item in ipairs(base.appsRaw) do
		if positionIndex ~= position then table.insert(rawList, copyValue(item)) end
	end
	return buildDoc(base.envRaw, rawList), true
end

local function quoteJson(text: string): string
	local out = string.gsub(text, "\\", "\\\\")
	out = string.gsub(out, '"', '\\"')
	out = string.gsub(out, "\n", "\\n")
	out = string.gsub(out, "\r", "\\r")
	out = string.gsub(out, "	", "\	")
	out = string.gsub(out, "[%z\1-\31]", function(char)
		return string.format("\\u%04x", string.byte(char))
	end)
	return '"' .. out .. '"'
end

local function isJsonArray(value: any): boolean
	local count = 0
	for key in pairs(value) do
		if type(key) ~= "number" or key < 1 or key ~= math.floor(key) then return false end
		count += 1
	end
	return count == #value
end

local function sortedObjectKeys(value: any): { string }
	local keys: { string } = {}
	for key in pairs(value) do
		if type(key) == "string" then table.insert(keys, key) end
	end
	table.sort(keys)
	return keys
end

local encodeJson: (any, number) -> string

local function encodeObject(value: any, level: number, ordered: { string }?): string
	local keys = ordered or sortedObjectKeys(value)
	if #keys == 0 then return "{}" end
	local parts: { string } = {}
	local pad = string.rep("  ", level + 1)
	for _, key in ipairs(keys) do
		local item = value[key]
		if item ~= nil then
			table.insert(parts, pad .. quoteJson(key) .. ": " .. encodeJson(item, level + 1))
		end
	end
	return "{\n" .. table.concat(parts, ",\n") .. "\n" .. string.rep("  ", level) .. "}"
end

local function encodeArray(value: any, level: number): string
	if #value == 0 then return "[]" end
	local parts: { string } = {}
	local pad = string.rep("  ", level + 1)
	for _, item in ipairs(value) do
		table.insert(parts, pad .. encodeJson(item, level + 1))
	end
	return "[\n" .. table.concat(parts, ",\n") .. "\n" .. string.rep("  ", level) .. "]"
end

local function encodeApp(app: any, level: number): string
	local ordered: { string } = {}
	local seen: any = {}
	for _, key in ipairs(M.APPS_KNOWN_ORDER) do
		if app[key] ~= nil then
			table.insert(ordered, key)
			seen[key] = true
		end
	end
	local rest: { string } = {}
	for key in pairs(app) do
		if type(key) == "string" and not seen[key] then table.insert(rest, key) end
	end
	table.sort(rest)
	for _, key in ipairs(rest) do table.insert(ordered, key) end
	return encodeObject(app, level, ordered)
end

encodeJson = function(value: any, level: number): string
	local kind = type(value)
	if kind == "string" then return quoteJson(value) end
	if kind == "boolean" then return if value then "true" else "false" end
	if kind == "number" then
		if value == math.floor(value) then return string.format("%d", value) end
		return tostring(value)
	end
	if kind == "table" then
		if isJsonArray(value) then return encodeArray(value, level) end
		return encodeObject(value, level)
	end
	return "null"
end

-- JSON legible (indent 2) de `apps.json`: preserva `env` y las claves
-- desconocidas de cada app, con las conocidas en orden canonico.
function M.serializeApps(doc: any): string
	local envRaw = if type(doc) == "table" and type(doc.envRaw) == "table" then doc.envRaw else {}
	local appsRaw = if type(doc) == "table" and type(doc.appsRaw) == "table" then doc.appsRaw else {}
	local lines: { string } = { "{" }
	table.insert(lines, '  "env": ' .. encodeObject(envRaw, 1))
	local appTexts: { string } = {}
	for _, app in ipairs(appsRaw) do
		if type(app) == "table" then table.insert(appTexts, encodeApp(app, 2)) end
	end
	local appsBlock = if #appTexts == 0 then "[]" else "[\n    " .. table.concat(appTexts, ",\n    ") .. "\n  ]"
	table.insert(lines, '  "apps": ' .. appsBlock)
	table.insert(lines, "}")
	return table.concat(lines, "\n") .. "\n"
end

-- Ultimas `lines` lineas de un log (default 50, tope 300) y total de lineas.
function M.parseLogs(text: any, requested: any): any
	local linesOut: { string } = {}
	local wanted = tonumber(requested)
	if wanted == nil then wanted = M.LOG_DEFAULT_LINES end
	wanted = math.floor(wanted)
	if wanted < 1 then wanted = 1 end
	if wanted > M.LOG_MAX_LINES then wanted = M.LOG_MAX_LINES end
	if type(text) ~= "string" then
		return { lines = linesOut, total = 0, shown = 0, requested = wanted }
	end
	local all: { string } = {}
	local source = text
	if string.sub(source, -1) == "\n" then source = string.sub(source, 1, #source - 1) end
	if source ~= "" then
		for line in string.gmatch(source .. "\n", "([^\n]*)\n") do table.insert(all, line) end
	end
	local total = #all
	local first = math.max(1, total - wanted + 1)
	for index = first, total do table.insert(linesOut, all[index]) end
	return { lines = linesOut, total = total, shown = #linesOut, requested = wanted }
end

-- La version de `sunshine --version`. La salida mezcla logs; la linea real
-- medida es `[...]: Info: Sunshine version: 2026.1127.15710 commit: ...`.
function M.parseVersion(text: any): string
	if type(text) ~= "string" then return "" end
	local version = string.match(text, "Sunshine version:%s*([%w%.%-]+)")
	if version ~= nil then return version end
	return ""
end

-- `systemctl --user is-active sunshine` -> "active" | "inactive" | "unknown".
function M.serviceState(text: any): string
	if type(text) ~= "string" then return "unknown" end
	local raw = string.lower(string.match(text, "%S+") or "")
	if raw == "active" or raw == "activating" or raw == "reloading" then return "active" end
	if raw == "inactive" or raw == "failed" or raw == "deactivating" then return "inactive" end
	return "unknown"
end

function M.serviceActive(text: any): boolean
	return M.serviceState(text) == "active"
end

function M.serviceTone(state: any): string
	if state == "active" then return "ok" end
	if state == "inactive" then return "warn" end
	return "muted"
end

-- El servicio expone start/stop/restart de la unidad de USUARIO
-- (`systemctl --user`): no piden root y son reversibles. El service valida
-- que el argv sea exactamente `systemctl --user <verbo> sunshine`.
M.UNIT_OPS = { start = true, stop = true, restart = true }

function M.validUnitOp(op: any): boolean
	return type(op) == "string" and M.UNIT_OPS[op] == true
end

-- Comando `systemctl --user <op> sunshine` (solo para mostrar/copiar).
function M.systemctlCommand(op: any): string
	if not M.validUnitOp(op) then return "" end
	return "systemctl --user " .. tostring(op) .. " sunshine"
end

return M
