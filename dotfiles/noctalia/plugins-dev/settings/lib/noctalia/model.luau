--!strict
-- Modelo puro de los huecos del Settings nativo de Noctalia (P1).
--
-- El plugin NO reimplementa los 618 controles nativos: estas paginas cubren
-- solo las claves que el nativo no expone (G1-G4 del inventario
-- `docs/research/noctalia-gaps.md`). El service es el unico que habla con
-- `b3l0w settings noctalia get|set`; aca vive el modelo: que claves existen,
-- de que tipo son, cuales piden confirmacion y como se parsea lo que Noctalia
-- devuelve.
--
-- `b3l0w settings noctalia get <key>` devuelve JSON con `value` ya tipado
-- cuando el texto de Noctalia es JSON valido (`false`, `0`, `[]`). Los
-- valores con comillas simples (`[ 'top', 'bottom' ]`) o un bloque de tablas
-- (el caso de `theme.templates.user`) llegan como TEXTO: los parsea este
-- modulo.

local M = {}

-- Secciones de la pagina "Noctalia avanzado". `native` es la seccion del
-- Settings nativo a la que se enlaza (el plugin no la reimplementa).
M.SECTIONS = {
	{ id = "plantillas", titleKey = "noctalia.section.templates", native = "templates" },
	{ id = "backdrop", titleKey = "noctalia.section.backdrop" },
	{ id = "brillo", titleKey = "noctalia.section.brightness", native = "services" },
	{ id = "shell", titleKey = "noctalia.section.shell", native = "shell" },
}

-- Claves fijas de los huecos. `writable = false` deja la fila en solo
-- lectura: es el caso de `[backdrop]`, que Noctalia 5.7.0 solo aplica en Niri
-- (medido: `src/shell/backdrop/backdrop.cpp:25`).
M.KEYS = {
	{ key = "backdrop.enabled", section = "backdrop", kind = "bool", labelKey = "noctalia.key.backdrop.enabled", writable = false },
	{ key = "backdrop.blur_intensity", section = "backdrop", kind = "float", labelKey = "noctalia.key.backdrop.blur", writable = false },
	{ key = "backdrop.tint_intensity", section = "backdrop", kind = "float", labelKey = "noctalia.key.backdrop.tint", writable = false },
	{ key = "brightness.ignore_mmids", section = "brillo", kind = "list", labelKey = "noctalia.key.brightness.ignore", writable = true },
	{ key = "shell.disable_mipmaps", section = "shell", kind = "bool", labelKey = "noctalia.key.shell.mipmaps", writable = true, confirm = true },
	{ key = "shell.shared_gl_context", section = "shell", kind = "bool", labelKey = "noctalia.key.shell.gl", writable = true, confirm = true },
	{ key = "shell.setup_wizard_enabled", section = "shell", kind = "bool", labelKey = "noctalia.key.shell.wizard", writable = true, confirm = true },
	-- `bar.order` no aparece en ningun registro del Settings nativo (G4 del
	-- inventario): se edita aca, con confirmacion.
	{ key = "bar.order", section = "shell", kind = "list", labelKey = "noctalia.key.bar.order", writable = true, confirm = true },
}

-- Campos editables de una plantilla de usuario (`theme.templates.user.<id>`).
M.TEMPLATE_ROOT = "theme.templates.user."
M.TEMPLATE_FIELDS = {
	{ field = "enabled", kind = "bool", label = "enabled" },
	{ field = "input_path", kind = "string", label = "inputPath" },
	{ field = "output_path", kind = "list", label = "outputPath" },
	{ field = "output_path_dynamic", kind = "string", label = "outputPathDynamic" },
	{ field = "input_path_modes.dark", kind = "string", label = "modeDark" },
	{ field = "input_path_modes.light", kind = "string", label = "modeLight" },
}

-- Inventario de barras que acepta `bar.order` (posiciones de la barra de
-- Noctalia). Se valida el orden contra esta lista: un nombre desconocido se
-- rechaza con mensaje en vez de dejar la barra sin esa entrada.
M.BAR_ORDER_INVENTORY = { "bar", "top", "bottom", "left", "right" }

-- Valida una lista ordenada contra un inventario. Devuelve `ok` y el primer
-- nombre desconocido (nil si todo esta bien). Los repetidos tambien se
-- rechazan: un orden no puede tener dos veces la misma barra.
function M.validateBarOrder(list: { string }, inventory: { string }?): (boolean, string?)
	local known: { [string]: boolean } = {}
	for _, name in ipairs(inventory or M.BAR_ORDER_INVENTORY) do known[tostring(name)] = true end
	local seen: { [string]: boolean } = {}
	for _, raw in ipairs(list or {}) do
		local raw = tostring(raw)
		local name = string.match(raw, "^%s*(.-)%s*$") or raw
		if not known[name] then return false, name end
		if seen[name] then return false, name end
		seen[name] = true
	end
	if #list == 0 then return false, "" end
	return true, nil
end

-- ── secciones y claves ─────────────────────────────────────────────────────

function M.section(id: string): any
	for _, section in ipairs(M.SECTIONS) do
		if section.id == id then return section end
	end
	return nil
end

function M.sectionIndex(id: string): number
	for index, section in ipairs(M.SECTIONS) do
		if section.id == id then return index end
	end
	return 0
end

function M.keysFor(sectionId: string): { any }
	local out: { any } = {}
	for _, descriptor in ipairs(M.KEYS) do
		if descriptor.section == sectionId then table.insert(out, descriptor) end
	end
	return out
end

function M.findKey(key: string): any
	for _, descriptor in ipairs(M.KEYS) do
		if descriptor.key == key then return descriptor end
	end
	return nil
end

-- `theme.templates.user.nvim.input_path` -> "nvim", "input_path".
function M.splitTemplateKey(key: string): (string?, string?)
	if string.sub(key, 1, #M.TEMPLATE_ROOT) ~= M.TEMPLATE_ROOT then return nil, nil end
	local rest = string.sub(key, #M.TEMPLATE_ROOT + 1)
	local id, field = string.match(rest, "^([%w_%-]+)%.(.+)$")
	if id == nil or field == nil then return nil, nil end
	return id, field
end

function M.templateField(field: string): any
	for _, descriptor in ipairs(M.TEMPLATE_FIELDS) do
		if descriptor.field == field then return descriptor end
	end
	return nil
end

function M.isTemplateKey(key: string): boolean
	local id, field = M.splitTemplateKey(key)
	if id == nil or field == nil then return false end
	return M.templateField(field) ~= nil
end

-- La escritura de una clave que el modelo no conoce se corta en el service.
function M.isWritableKey(key: string): boolean
	local descriptor = M.findKey(key)
	if descriptor ~= nil then return descriptor.writable == true end
	return M.isTemplateKey(key)
end

-- G4 (flags de render) pide confirmacion explicita.
function M.requiresConfirm(key: string): boolean
	local descriptor = M.findKey(key)
	if descriptor == nil then return false end
	return descriptor.confirm == true
end

-- ── parseo de lo que devuelve Noctalia ─────────────────────────────────────

local function trim(text: string): string
	return string.match(text, "^%s*(.-)%s*$") or text
end

local function unquote(text: string): string
	local single = string.match(text, "^'(.*)'$")
	if single ~= nil then return single end
	local double = string.match(text, '^"(.*)"$')
	if double ~= nil then return double end
	return text
end

-- Una lista puede venir como tabla JSON (`[]`) o como texto TOML
-- (`[ 'top', 'bottom' ]`): las dos formas valen lo mismo.
function M.parseList(value: any): { string }
	local out: { string } = {}
	if type(value) == "table" then
		for _, item in ipairs(value) do table.insert(out, tostring(item)) end
		return out
	end
	if type(value) ~= "string" then return out end
	local inner = string.match(trim(value), "^%[(.*)%]$")
	if inner == nil then return out end
	for item in string.gmatch(inner, "[^,]+") do
		local text = trim(item)
		if text ~= "" then table.insert(out, unquote(text)) end
	end
	return out
end

local function parseScalar(text: string): any
	local value = trim(text)
	if value == "true" then return true end
	if value == "false" then return false end
	if string.match(value, "^%-?%d+%.?%d*$") ~= nil then return tonumber(value) end
	if string.sub(value, 1, 1) == "[" and string.sub(value, -1) == "]" then return M.parseList(value) end
	return unquote(value)
end

-- El bloque de `theme.templates.user` es TOML con tablas:
--
--     [nvim]
--     enabled = true
--     input_path = '/ruta/nvim.lua'
--     output_path = [ '/ruta/salida.lua' ]
--
--     [nvim.input_path_modes]
--     dark = '/ruta/oscuro.lua'
--
-- Se parsea a una lista de plantillas con sus campos (los que no esten en
-- `TEMPLATE_FIELDS` se conservan en `extra`: no se borran).
function M.parseTemplates(text: any): { any }
	local out: { any } = {}
	if type(text) ~= "string" then return out end
	local current: any = nil
	local prefix = ""
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		local content = trim(line)
		if content ~= "" and string.sub(content, 1, 1) ~= "#" then
			local header = string.match(content, "^%[(.+)%]$")
			if header ~= nil then
				local parts: { string } = {}
				for part in string.gmatch(header, "[^%.]+") do table.insert(parts, part) end
				-- `config-get theme.templates.user` imprime el subarbol: los
				-- headers son RELATIVOS (`[nvim]`, `[nvim.input_path_modes]`).
				-- Un bloque completo trae `theme.templates.user.nvim`.
				local id = nil
				local rest: { string } = {}
				if #parts >= 4 and parts[1] == "theme" and parts[2] == "templates" and parts[3] == "user" then
					id = parts[4]
					for index = 5, #parts do table.insert(rest, parts[index]) end
				elseif #parts >= 1 then
					id = parts[1]
					for index = 2, #parts do table.insert(rest, parts[index]) end
				end
				if id ~= nil then
					-- Una subtabla (`[nvim.input_path_modes]`) sigue siendo la
					-- MISMA plantilla: se busca la existente y no se crea otra.
					current = nil
					for _, template in ipairs(out) do
						if template.id == id then current = template end
					end
					if current == nil then
						current = { id = id, fields = {}, extra = {} }
						table.insert(out, current)
					end
					prefix = ""
					if #rest > 0 then prefix = table.concat(rest, ".") .. "." end
				else
					current = nil
					prefix = ""
				end
			else
				local name, value = string.match(content, "^([%w_%-]+)%s*=%s*(.*)$")
				if name ~= nil and current ~= nil then
					local field = prefix .. name
					local parsed = parseScalar(value)
					if M.templateField(field) ~= nil then
						current.fields[field] = parsed
					else
						current.extra[field] = parsed
					end
				end
			end
		end
	end
	return out
end

-- Un texto con comas se convierte en lista (para el input de MMDs y de
-- `bar.order`).
function M.splitList(text: string): { string }
	local out: { string } = {}
	for item in string.gmatch(text, "[^,]+") do
		local value = trim(item)
		if value ~= "" then table.insert(out, value) end
	end
	return out
end

function M.joinList(list: { string }): string
	return table.concat(list, ", ")
end

-- Las claves fijas de los huecos, en el orden del modelo.
function M.fixedKeys(): { string }
	local out: { string } = {}
	for _, descriptor in ipairs(M.KEYS) do table.insert(out, descriptor.key) end
	return out
end

-- El tipo con el que se escribe una clave: el de su descriptor o el del
-- campo de plantilla.
function M.kindOf(key: string): string?
	local descriptor = M.findKey(key)
	if descriptor ~= nil then return descriptor.kind end
	local _, field = M.splitTemplateKey(key)
	if field == nil then return nil end
	local fieldDescriptor = M.templateField(field)
	if fieldDescriptor == nil then return nil end
	return fieldDescriptor.kind
end

-- Lee una clave con puntos dentro del documento del `export --json`
-- (`bar.order` -> `doc.bar.order`).
function M.exportValue(doc: any, key: string): any
	local node = doc
	for part in string.gmatch(key, "[^%.]+") do
		if type(node) ~= "table" then return nil end
		node = node[part]
	end
	return node
end

-- ── codificacion para `b3l0w settings noctalia set` ────────────────────────
--
-- El backend manda el string TAL CUAL al `noctalia msg config-set`, que lo
-- parsea como TOML: una palabra suelta no es TOML valido. Por eso un string
-- viaja como literal TOML entrecomillado dentro de un JSON string
-- (medido en la sesion aislada: `noctalia msg config-set <clave> <valor>`).

local function tomlLiteral(text: string): string
	local escaped = string.gsub(text, "\\", "\\\\")
	escaped = string.gsub(escaped, '"', '\\"')
	return '"' .. escaped .. '"'
end

local function jsonString(text: string): string
	local out = '"'
	for index = 1, #text do
		local char = string.sub(text, index, index)
		if char == '"' then
			out = out .. '\\"'
		elseif char == "\\" then
			out = out .. "\\\\"
		elseif char == "\n" then
			out = out .. "\\n"
		elseif char == "\t" then
			out = out .. "\\t"
		else
			out = out .. char
		end
	end
	return out .. '"'
end

-- Devuelve el JSON del valor, listo para el argumento del backend.
function M.encodeValue(kind: string, value: any): string?
	if kind == "bool" then
		if value == true then return "true" end
		if value == false then return "false" end
		return nil
	end
	if kind == "float" or kind == "int" then
		local number = tonumber(value)
		if number == nil then return nil end
		return tostring(number)
	end
	if kind == "list" then
		if type(value) ~= "table" then return nil end
		local parts: { string } = {}
		for _, item in ipairs(value) do table.insert(parts, jsonString(tostring(item))) end
		return "[" .. table.concat(parts, ",") .. "]"
	end
	if type(value) ~= "string" then return nil end
	return jsonString(tomlLiteral(value))
end

-- El valor a mostrar de una clave, ya normalizado para la vista.
function M.displayValue(descriptor: any, value: any): string
	if value == nil then return "—" end
	if descriptor.kind == "list" then
		local list = M.parseList(value)
		if #list == 0 then return "—" end
		return M.joinList(list)
	end
	if type(value) == "boolean" then return tostring(value) end
	if type(value) == "number" then return tostring(value) end
	return tostring(value)
end

return M
