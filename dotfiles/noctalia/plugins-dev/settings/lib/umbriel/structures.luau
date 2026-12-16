--!strict
-- Estructuras de Umbriel (B3a): raices editables, campos por item y operaciones
-- sobre el valor completo. Modulo PURO: no toca `ui`, `noctalia` ni el host.
--
-- Las RAIces del bloque son una lista de alcance (las siete estructuras de
-- B3a); cada una se valida contra el schema y, si no esta declarada, se omite.
-- Los CAMPOS, tipos, rangos, valores de enum y defaults salen siempre del
-- schema: no hay ningun campo de Umbriel escrito a mano aca.
--
-- Operaciones inmutables: reciben el valor y devuelven uno nuevo, para que el
-- borrador del panel nunca mute el ultimo valor publicado por el service.

local M = {}

-- Raices de B3a en orden de presentacion. `keybinds` y `global_shortcuts` son
-- B4 y no entran; los campos de cada raiz no aparecen en esta lista.
local BLOCK: { string } = {
	"window_rule",
	"layer_rule",
	"scratchpad",
	"workspace",
	"output",
	"effects.pool",
	"effects.preset",
}

local ARRAYS: { [string]: string } = {
	string_array = "string",
	string_or_string_array = "string",
	int_array = "int",
	int_or_string_array = "int_or_string",
	float_array = "float",
	enum_or_array = "string",
}

local function trim(text: string): string
	return (string.match(text, "^%s*(.-)%s*$")) or text
end

local function formatNumber(value: number): string
	if value % 1 == 0 and math.abs(value) < 1e15 then
		return string.format("%.0f", value)
	end
	return string.format("%.4g", value)
end

-- Texto de un valor escalar o lista, para labels y seeds de input.
function M.format(value: any): string
	local kind = type(value)
	if kind == "boolean" then
		if value then return "true" end
		return "false"
	end
	if kind == "number" then return formatNumber(value) end
	if kind == "string" then return value end
	if kind == "table" then
		local parts: { string } = {}
		for index = 1, #value do table.insert(parts, M.format(value[index])) end
		return table.concat(parts, ", ")
	end
	return ""
end

-- Clave i18n del label de una raiz: `effects.pool` -> `...structure.effects_pool`.
function M.labelKey(id: string): string
	local flat = (string.gsub(id, "%.", "_"))
	return "umbriel.structure.label." .. flat
end

function M.groupLabelKey(group: string): string
	return "umbriel.structure.group." .. group
end

-- Raices editables: el schema decide el tipo y si la raiz existe.
function M.roots(schemaDoc: any): { any }
	local out: { any } = {}
	if type(schemaDoc) ~= "table" or type(schemaDoc.options) ~= "table" then return out end
	local types: { [string]: string } = {}
	for _, option in ipairs(schemaDoc.options) do
		if type(option) == "table" and type(option.path) == "string" then
			types[option.path] = tostring(option.type or "")
		end
	end
	for _, id in ipairs(BLOCK) do
		local kind: string? = nil
		if types[id] == "array_of_tables" then kind = "array" elseif types[id] == "map" then kind = "map" end
		if kind ~= nil then
			table.insert(out, { id = id, kind = kind, labelKey = M.labelKey(id) })
		end
	end
	return out
end

function M.rootById(roots: any, id: string?): any?
	if type(roots) ~= "table" or type(id) ~= "string" then return nil end
	for _, root in ipairs(roots) do
		if type(root) == "table" and root.id == id then return root end
	end
	return nil
end

-- Raiz a la que pertenece una clave-plantilla del snapshot. El panel B2 pinta
-- `window_rule[]`, `window_rule[].match.app_id` o `output.<name>.scale` como
-- plantillas; cualquiera de esas abre el editor de su raiz.
function M.rootOfKey(key: string?): string?
	if type(key) ~= "string" then return nil end
	for _, id in ipairs(BLOCK) do
		if key == id then return id end
		local bracket = id .. "[]"
		if string.sub(key, 1, #bracket) == bracket then
			local nextChar = string.sub(key, #bracket + 1, #bracket + 1)
			if nextChar == "" or nextChar == "." or nextChar == "[" then return id end
		end
		local template = id .. ".<name>"
		if string.sub(key, 1, #template) == template then
			local nextChar = string.sub(key, #template + 1, #template + 1)
			if nextChar == "" or nextChar == "." then return id end
		end
	end
	return nil
end

local function base(id: string, kind: string): string
	if kind == "map" then return id .. ".<name>" end
	return id .. "[]"
end

local function groupOf(path: string): string
	local dot = string.find(path, ".", 1, true)
	if dot == nil then return "general" end
	return string.sub(path, 1, dot - 1)
end

-- Campos del item, derivados de las opciones `root[].<x>` o `root.<name>.<x>`.
-- Una opcion que es una tabla intermedia no es un campo: es el grupo.
function M.fields(schemaDoc: any, root: any): { any }
	local out: { any } = {}
	if type(schemaDoc) ~= "table" or type(schemaDoc.options) ~= "table" or type(root) ~= "table" then return out end
	local id = tostring(root.id or "")
	local kind = tostring(root.kind or "array")
	if id == "" then return out end
	local prefix = base(id, kind) .. "."
	for _, option in ipairs(schemaDoc.options) do
		if type(option) == "table" and type(option.path) == "string" then
			local path = option.path
			if string.sub(path, 1, #prefix) == prefix then
				local rel = string.sub(path, #prefix + 1)
				local type_ = tostring(option.type or "string")
				if rel ~= "" and type_ ~= "table" and string.find(rel, "<", 1, true) == nil then
					table.insert(out, {
						key = string.format("%s.%s", base(id, kind), rel),
						path = rel,
						type = type_,
						values = option.values,
						min = option.min,
						max = option.max,
						default = option.default,
						format = option.format,
						group = groupOf(rel),
					})
				end
			end
		end
	end
	return out
end

-- La `base` de una raiz (`output.<name>` / `window_rule[]`) se declara UNA vez,
-- arriba, como local: una segunda definicion como global se filtra a la VM
-- compartida del plugin (nombre generico, colision latente con otro modulo).

function M.fieldMap(fields: any): { [string]: any }
	local out: { [string]: any } = {}
	if type(fields) ~= "table" then return out end
	for _, field in ipairs(fields) do
		if type(field) == "table" and type(field.key) == "string" then out[field.key] = field end
	end
	return out
end

-- ── paths anidados ─────────────────────────────────────────────────────────

function M.getPath(item: any, path: string?): any
	if type(item) ~= "table" or type(path) ~= "string" or path == "" then return nil end
	local node = item
	for segment in string.gmatch(path, "[^%.]+") do
		if type(node) ~= "table" then return nil end
		node = node[segment]
		if node == nil then return nil end
	end
	return node
end

function M.setPath(item: any, path: string, value: any): ()
	if type(item) ~= "table" then return end
	local segments: { string } = {}
	for segment in string.gmatch(path, "[^%.]+") do table.insert(segments, segment) end
	if #segments == 0 then return end
	local node = item
	for index = 1, #segments - 1 do
		local segment = segments[index]
		local child = node[segment]
		if type(child) ~= "table" then
			child = {}
			node[segment] = child
		end
		node = child
	end
	node[segments[#segments]] = value
end

-- Borra la clave de un item (y deja el padre sin la clave, no borra el resto).
-- Se usa para "(ninguno)": limpiar un campo opcional no escribe un espacio.
function M.clearPath(item: any, path: string): ()
	if type(item) ~= "table" or type(path) ~= "string" or path == "" then return end
	local segments: { string } = {}
	for segment in string.gmatch(path, "[^%.]+") do table.insert(segments, segment) end
	if #segments == 0 then return end
	local node = item
	for index = 1, #segments - 1 do
		local segment = segments[index]
		local child = node[segment]
		if type(child) ~= "table" then return end
		node = child
	end
	node[segments[#segments]] = nil
end

-- Valor que muestra el formulario: el del item o, si falta, el default del
-- schema (los campos que el item no trae se ven con su default).
function M.effective(item: any, field: any): any
	local value = M.getPath(item, field.path)
	if value ~= nil then return value end
	return field.default
end

function M.clone(value: any): any
	if type(value) ~= "table" then return value end
	local out: any = {}
	for key, child in pairs(value) do out[key] = M.clone(child) end
	return out
end

-- ── coerción de texto a valor ───────────────────────────────────────────────

local function splitList(text: string): { string }
	local out: { string } = {}
	for part in string.gmatch(text, "([^,]+)") do
		local value = trim(part)
		if value ~= "" then table.insert(out, value) end
	end
	return out
end

local function parseElement(kind: string, text: string): any
	if kind == "int" then
		local number = tonumber(text)
		if number == nil then return nil end
		return math.floor(number)
	end
	if kind == "float" then return tonumber(text) end
	if kind == "int_or_string" then
		local number = tonumber(text)
		if number ~= nil then return math.floor(number) end
		return text
	end
	return text
end

-- Un numero de la UI o del schema se sanea antes de escribirlo: `inf`/`nan` no
-- son valores editables (el TOML no los representa) y un valor fuera de
-- `min`/`max` se clampea al borde — nunca se manda fuera de rango al backend,
-- porque Umbriel lo corrige recien al cargar y el formulario mentiria.
local function finiteNumber(number: any): number?
	if type(number) ~= "number" then return nil end
	if number ~= number then return nil end
	if number == math.huge or number == -math.huge then return nil end
	return number
end

local function clampNumber(kind: string, number: number, field: any): number
	if kind == "int" then number = math.floor(number) end
	local function bound(value: any, up: boolean): number?
		local numberValue = finiteNumber(tonumber(value))
		if numberValue == nil or kind ~= "int" then return numberValue end
		-- Un `int` se clampea a un entero: `max = 3.5` no puede devolver 3.5.
		if up then return math.floor(numberValue) end
		return math.ceil(numberValue)
	end
	local min = bound(field.min, false)
	local max = bound(field.max, true)
	if min ~= nil and number < min then number = min end
	if max ~= nil and number > max then number = max end
	return number
end

-- `(valor, ok)`: ok=false es un numero o una lista invalida; `nil, true` es un
-- campo vacio, que se guarda como clave ausente (vuelve a aplicar el default).
function M.coerce(field: any, text: any): (any?, boolean)
	local type_ = tostring(field.type or "string")
	if type(text) ~= "string" then
		-- Un toggle o un slider ya entregan el valor tipado.
		if type_ == "bool" then return text == true, true end
		if type_ == "int" or type_ == "float" then
			local number = finiteNumber(text)
			if number == nil then return nil, false end
			return clampNumber(type_, number, field), true
		end
		return text, true
	end
	local raw = trim(text)
	if raw == "" then return nil, true end
	if type_ == "bool" then
		if raw == "true" then return true, true end
		if raw == "false" then return false, true end
		return nil, false
	end
	if type_ == "int" or type_ == "float" then
		local number = finiteNumber(tonumber(raw))
		if number == nil then return nil, false end
		return clampNumber(type_, number, field), true
	end
	-- Un enum solo acepta lo que declara el schema: cualquier otro texto lo
	-- rechaza Umbriel al cargar y la config queda invalida.
	if type_ == "enum" and type(field.values) == "table" and #field.values > 0 then
		for _, allowed in ipairs(field.values) do
			if tostring(allowed) == raw then return raw, true end
		end
		return nil, false
	end
	if type_ == "int_or_string" then return parseElement("int_or_string", raw), true end
	local element = ARRAYS[type_]
	if element ~= nil then
		local parts = splitList(raw)
		if #parts == 0 then return nil, true end
		local out: { any } = {}
		for _, part in ipairs(parts) do
			local value = parseElement(element, part)
			if value == nil then return nil, false end
			table.insert(out, value)
		end
		-- Un solo valor en un tipo "X_or_array" se guarda escalar: Umbriel
		-- acepta la forma corta y el TOML queda mas legible.
		if #out == 1 and (string.find(type_, "_or_", 1, true) ~= nil) then return out[1], true end
		return out, true
	end
	return raw, true
end

-- ── items ──────────────────────────────────────────────────────────────────

function M.count(value: any, root: any): number
	local kind = type(root) == "table" and tostring(root.kind or "array") or "array"
	if type(value) ~= "table" then return 0 end
	if kind == "map" then
		local count = 0
		for _, item in pairs(value) do
			if type(item) == "table" then count += 1 end
		end
		return count
	end
	local count = 0
	for index = 1, #value do
		if type(value[index]) == "table" then count += 1 end
	end
	return count
end

-- Lista ordenada de items: array por indice; mapa por clave alfabetica.
function M.items(value: any, root: any): { any }
	local out: { any } = {}
	if type(value) ~= "table" or type(root) ~= "table" then return out end
	if root.kind == "map" then
		local keys: { string } = {}
		for key, item in pairs(value) do
			if type(item) == "table" and type(key) == "string" then table.insert(keys, key) end
		end
		table.sort(keys)
		for _, key in ipairs(keys) do
			table.insert(out, { key = key, index = key, item = value[key] })
		end
		return out
	end
	for index = 1, #value do
		local item = value[index]
		if type(item) == "table" then
			table.insert(out, { key = tostring(index), index = index, item = item })
		end
	end
	return out
end

function M.itemAt(value: any, root: any, key: string?): any?
	if key == nil then return nil end
	for _, entry in ipairs(M.items(value, root)) do
		if entry.key == key then return entry.item end
	end
	return nil
end

-- Label de la fila: `name` del item, `match.app_id` o el indice/clave.
function M.label(root: any, item: any, key: string): string
	if type(root) == "table" and root.kind == "map" then return key end
	local name = M.getPath(item, "name")
	if type(name) == "string" and name ~= "" then return name end
	local app = M.getPath(item, "match.app_id")
	if type(app) == "table" then app = app[1] end
	if type(app) == "string" and app ~= "" then return app end
	return key
end

-- Nombres reales de las `[[scratchpad]]` (campo `name` no vacio), en el orden
-- del array y sin repetidos. Los usa el select de `default_scratchpad`.
function M.scratchpadNames(value: any): { string }
	local out: { string } = {}
	if type(value) ~= "table" then return out end
	local seen: { [string]: boolean } = {}
	for _, item in ipairs(value) do
		if type(item) == "table" and type(item.name) == "string" then
			local name = trim(item.name)
			if name ~= "" and not seen[name] then
				seen[name] = true
				table.insert(out, name)
			end
		end
	end
	return out
end

function M.newItem(root: any, fields: any): any
	local item: any = {}
	if type(root) ~= "table" or root.kind == "map" then return item end
	if type(fields) ~= "table" then return item end
	for _, field in ipairs(fields) do
		if type(field) == "table" and field.default ~= nil then
			M.setPath(item, field.path, M.clone(field.default))
		end
	end
	return item
end

-- Agrega un item y devuelve (valor nuevo, item, clave). En un mapa la clave se
-- genera unica; el formulario permite renombrarla antes de guardar.
function M.add(value: any, root: any, fields: any): (any, any, string)
	local kind = type(root) == "table" and tostring(root.kind or "array") or "array"
	local item = M.newItem(root, fields)
	local base: any = value
	if type(base) ~= "table" then base = {} end
	if kind == "map" then
		local name = "item"
		local suffix = 1
		while base[name] ~= nil do
			suffix += 1
			name = "item" .. tostring(suffix)
		end
		local out: any = {}
		for key, child in pairs(base) do out[key] = child end
		out[name] = item
		return out, item, name
	end
	local out: any = {}
	for index = 1, #base do table.insert(out, base[index]) end
	table.insert(out, item)
	return out, item, tostring(#out)
end

function M.put(value: any, root: any, key: string?, item: any): any
	local kind = type(root) == "table" and tostring(root.kind or "array") or "array"
	if type(value) ~= "table" or type(key) ~= "string" then return value end
	if kind == "map" then
		local out: any = {}
		for name, child in pairs(value) do out[name] = child end
		out[key] = item
		return out
	end
	local index = tonumber(key)
	local out: any = {}
	local inserted = false
	for position = 1, #value do
		if position == index then
			table.insert(out, item)
			inserted = true
		else
			table.insert(out, value[position])
		end
	end
	if not inserted then table.insert(out, item) end
	return out
end

function M.remove(value: any, root: any, key: string?): any
	local kind = type(root) == "table" and tostring(root.kind or "array") or "array"
	if type(value) ~= "table" or type(key) ~= "string" then return value end
	if kind == "map" then
		local out: any = {}
		for name, child in pairs(value) do
			if name ~= key then out[name] = child end
		end
		return out
	end
	local index = tonumber(key)
	local out: any = {}
	for position = 1, #value do
		if position ~= index then table.insert(out, value[position]) end
	end
	return out
end

-- Renombrar la clave de un item de mapa. Devuelve (valor, ok).
function M.rename(value: any, root: any, oldKey: string?, newKey: string?): (any, boolean)
	local kind = type(root) == "table" and tostring(root.kind or "array") or "array"
	if kind ~= "map" or type(value) ~= "table" then return value, false end
	local from = oldKey or ""
	local to = newKey or ""
	if to == "" then return value, false end
	if from == to then return value, true end
	if value[to] ~= nil then return value, false end
	local out: any = {}
	local found = false
	for name, child in pairs(value) do
		if name == from then
			out[to] = child
			found = true
		else
			out[name] = child
		end
	end
	if not found then return value, false end
	return out, true
end

return M
