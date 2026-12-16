--!strict
-- Presets de Noctalia (B5): modulo PURO. Ordena la lista que publica el
-- backend, valida nombres, aplana TOML/JSON y calcula las claves que cambian
-- entre un preset y el state actual.
--
-- No conoce el host: ni `ui`, ni `noctalia`, ni procesos. El service lo usa
-- para validar antes de escribir y la pagina para dibujar; los dos reciben el
-- MISMO resultado, asi el diff que se ve es el que se aplica.
--
-- El TOML que devuelve `preset show` es el texto del archivo (puede tener
-- comentarios, sub-tablas y arrays multilinea); el state actual llega como
-- documento JSON de `noctalia export --json`. Las dos formas se aplanan a
-- `path -> valor textual` para comparar sin escribir un parser TOML completo.

local M = {}

local MAX_NAME = 40
local MAX_VALUE = 120
-- Mismo criterio que `secretKeyRe` del backend (noctalia.go): la palabra tiene
-- que estar delimitada por el inicio del path, `_`, `-`, `.` o el final. Asi
-- `keybinds` y `keyboard_layout` no son secretos y `client_secret` y `api_key`
-- si. En Luau no hay alternancia en un patron, asi que se busca cada palabra
-- con `find` plano y se miran los dos bordes.
-- Mismo criterio que `secretKeyRe` del backend (noctalia.go): la palabra tiene
-- que ser un SEGMENTO del path (delimitado por el inicio, `_`, `-`, `.` o el
-- final). Asi `keybinds` y `keyboard_layout` no son secretos y `client_secret`
-- y `api_key` si. Se resuelve con un set y un solo recorrido de segmentos: un
-- `string.find` por palabra, por clave, se va del presupuesto de CPU del
-- callback del host con cientos de claves.
local SECRET_SEGMENTS: { [string]: boolean } = {
	secret = true,
	token = true,
	password = true,
	api_key = true,
	access_key = true,
	private_key = true,
	client_secret = true,
}
local MASK = "***"

M.KINDS = { "shipped", "user" }
M.MASK = MASK

local function trim(value: string): string
	local first = string.sub(value, 1, 1)
	local last = string.sub(value, -1)
	if first ~= " " and first ~= "\t" and last ~= " " and last ~= "\t" then return value end
	return (string.gsub(value, "^%s*(.-)%s*$", "%1"))
end

-- ── lista ──────────────────────────────────────────────────────────────────

local function entryOf(raw: any): any?
	if type(raw) ~= "table" then return nil end
	local id = raw.id
	if type(id) ~= "string" or id == "" then return nil end
	local kind = raw.kind
	if kind ~= "shipped" and kind ~= "user" then kind = "user" end
	local updated = tonumber(raw.updated_at) or 0
	return { id = id, kind = kind, updated = updated }
end

-- Orden de la UI: primero los shipped (inmutables, el punto de partida) y
-- despues los del usuario, cada grupo por id. Un id repetido no puede pasar:
-- el backend ya resuelve la copia del usuario sobre el shipped, y aca se
-- conserva la primera aparicion para no dibujar dos filas iguales.
function M.list(payload: any): { any }
	local out: { any } = {}
	local seen: { [string]: boolean } = {}
	local raw = nil
	if type(payload) == "table" and type(payload.presets) == "table" then raw = payload.presets end
	if type(raw) ~= "table" then return out end
	for _, item in ipairs(raw) do
		local entry = entryOf(item)
		if entry ~= nil and seen[entry.id] ~= true then
			seen[entry.id] = true
			table.insert(out, entry)
		end
	end
	table.sort(out, function(a: any, b: any): boolean
		if a.kind ~= b.kind then return a.kind == "shipped" end
		return a.id < b.id
	end)
	return out
end

function M.find(list: { any }, id: string?): any?
	if type(id) ~= "string" or id == "" then return nil end
	for _, entry in ipairs(list) do
		if entry.id == id then return entry end
	end
	return nil
end

function M.count(list: { any }): number
	return #list
end

function M.kindKey(kind: string?): string
	if kind == "shipped" then return "presets.kind.shipped" end
	return "presets.kind.user"
end

-- Un shipped es inmutable: no se borra ni se pisa (el backend devuelve
-- conflicto). La pagina usa esto para no ofrecer Borrar.
function M.deletable(entry: any?): boolean
	return type(entry) == "table" and entry.kind == "user"
end

-- ── nombre ────────────────────────────────────────────────────────────────

-- Misma regla que `slugify` del backend: [a-z0-9-]. El nombre se valida ANTES
-- de lanzar el proceso; el backend vuelve a validar y es el que manda.
function M.slug(name: any): string
	if type(name) ~= "string" then return "" end
	local lowered = string.lower(trim(name))
	local slug = string.gsub(lowered, "[^a-z0-9]+", "-")
	return (string.gsub(slug, "^-+", ""):gsub("-+$", ""))
end

-- Devuelve (slug, errorKey). Un nombre vacio o sin caracteres utiles no
-- produce id: se avisa en la UI y no se llama al backend.
function M.validName(name: any): (string?, string?)
	if type(name) ~= "string" or trim(name) == "" then return nil, "presets.error.nameEmpty" end
	local slug = M.slug(name)
	if slug == "" then return nil, "presets.error.nameInvalid" end
	if #slug > MAX_NAME then return nil, "presets.error.nameLong" end
	return slug, nil
end

-- Un id es un nombre de archivo: el backend rechaza cualquier separador de
-- path y `.`/`..`. Se valida antes de pasarlo como argumento.
function M.validID(id: any): boolean
	if type(id) ~= "string" or id == "" or #id > MAX_NAME then return false end
	if string.find(id, "[/\\]") ~= nil then return false end
	if id == "." or id == ".." then return false end
	return string.match(id, "^[%w%-_%.]+$") ~= nil
end

-- ── saneo ─────────────────────────────────────────────────────────────────

function M.isSecret(path: string): boolean
	if type(path) ~= "string" or path == "" then return false end
	local lowered = string.lower(path)
	if SECRET_SEGMENTS[lowered] == true then return true end
	local previous: string? = nil
	for segment in string.gmatch(lowered, "[^_.%-]+") do
		if SECRET_SEGMENTS[segment] == true then return true end
		if previous ~= nil and SECRET_SEGMENTS[previous .. "_" .. segment] == true then return true end
		previous = segment
	end
	return false
end

-- Valor corto y sin comillas para la columna del diff. Un secreto nunca se
-- muestra: la clave puede decir donde esta, el valor no.
function M.short(path: string, value: any): string
	if M.isSecret(path) then return MASK end
	local text = value
	if type(text) == "number" then
		-- Mismo formato que la pagina B2/estructuras: sin colas de float.
		text = (text == math.floor(text)) and string.format("%.0f", text) or string.format("%.4g", text)
	elseif type(text) ~= "string" then
		text = tostring(text)
	end
	text = string.gsub(trim(text), "%s+", " ")
	if #text > MAX_VALUE then text = string.sub(text, 1, MAX_VALUE - 1) .. "…" end
	return text
end

-- ── aplanado ──────────────────────────────────────────────────────────────

local function bracketDepth(text: string): number
	local open, close = 0, 0
	for char in string.gmatch(text, ".") do
		if char == "[" or char == "{" then
			open += 1
		elseif char == "]" or char == "}" then
			close += 1
		end
	end
	return open - close
end

-- Un array se compara por su contenido textual: `[ "a", "b" ]` y `["a","b"]`
-- son el mismo valor. Los espacios internos de un string no se tocan, las
-- comillas de los elementos si se quitan (el JSON del state no las trae) y una
-- coma final antes de `]` se descarta.
local function compact(value: string): string
	local text = trim(value)
	if text == "" then return "" end
	local first = string.sub(text, 1, 1)
	-- Camino rapido: un escalar sin espacios ni comillas se compara tal cual.
	-- El camino lento (9 `gsub`) queda para arrays, tablas inline y strings.
	if first ~= "\"" and first ~= "'" and first ~= "[" and first ~= "{" and string.find(text, "%s") == nil then
		return text
	end
	text = string.gsub(text, "%s+", " ")
	text = string.gsub(text, '"([^"]*)"', "%1")
	text = string.gsub(text, "'([^']*)'", "%1")
	if string.find(text, "[", 1, true) ~= nil then
		text = string.gsub(text, "%[ ", "[")
		text = string.gsub(text, " %]", "]")
		text = string.gsub(text, ",%]", "]")
	end
	if string.find(text, "{", 1, true) ~= nil then
		text = string.gsub(text, "{ ", "{")
		text = string.gsub(text, " }", "}")
	end
	text = string.gsub(text, ", ", ",")
	return text
end

-- TOML del preset -> path -> valor textual. Reconoce `[tabla]`/`[[tabla]]`,
-- `clave = valor` y las continuaciones de un array o tabla inline cuando los
-- corchetes no cierran en la misma linea. Un comentario o una linea que no
-- matchea se ignora: el texto puede venir de un preset de usuario guardado
-- por el backend (marshaleado) o del archivo shipped (con comentarios).
function M.parseToml(text: any): { [string]: string }
	local flat: { [string]: string } = {}
	if type(text) ~= "string" or text == "" then return flat end
	local lines: { string } = {}
	for line in string.gmatch(text .. "\n", "(.-)\n") do table.insert(lines, line) end
	local section = ""
	local index = 1
	while index <= #lines do
		local line = trim(lines[index])
		index += 1
		if line ~= "" and string.sub(line, 1, 1) ~= "#" then
			local header = string.match(line, "^%[%[?(.-)%]%]?$")
			if header ~= nil then
				section = trim(header)
			else
				local key, rest = string.match(line, "^([%w_%-%.]+)%s*=%s*(.*)$")
				if key ~= nil then
					local value = rest
					local depth = bracketDepth(value)
					while depth > 0 and index <= #lines do
						local more = trim(lines[index])
						index += 1
						value = value .. " " .. more
						depth += bracketDepth(more)
					end
					local path = key
					if section ~= "" then path = section .. "." .. key end
					flat[path] = compact(value)
				end
			end
		end
	end
	return flat
end

local function flatten(node: any, prefix: string, out: { [string]: string }): ()
	if type(node) ~= "table" then return end
	for key, value in pairs(node) do
		local name = key
		if type(name) ~= "string" then name = tostring(name) end
		local path = name
		if prefix ~= "" then path = prefix .. "." .. name end
		if type(value) == "table" then
			-- Un array de escalares se compara como lista; una tabla se sigue
			-- aplanando. `{}` es ambos: se aplana sin hijos y no aporta filas.
			local isArray = #value > 0
			if isArray then
				local parts: { string } = {}
				local onlyScalars = true
				for _, item in ipairs(value) do
					if type(item) == "table" then onlyScalars = false end
					table.insert(parts, tostring(item))
				end
				if onlyScalars then
					out[path] = "[" .. table.concat(parts, ",") .. "]"
				else
					flatten(value, path, out)
				end
			else
				flatten(value, path, out)
			end
		else
			out[path] = tostring(value)
		end
	end
end

-- Documento JSON del state -> path -> valor textual (mismo formato que el
-- TOML aplanado, para que la comparacion sea de a una forma).
function M.flatten(doc: any): { [string]: string }
	local flat: { [string]: string } = {}
	flatten(doc, "", flat)
	return flat
end

-- ── diff ──────────────────────────────────────────────────────────────────

-- Tope de filas que se publican. El state real puede diferir en cientos de
-- claves: publicarlas todas cuesta memoria en el callback del service y un
-- render enorme en el panel. Los CONTADORES son completos; `truncated` dice
-- cuantas filas no entraron en la lista.
local MAX_ROWS = 200

-- Claves que cambian al aplicar el preset: `added` (el preset la trae y el
-- state no), `removed` (esta en el state y no en el preset: se pierde) y
-- `changed` (esta en los dos con otro valor). El valor de la fila es el que
-- quedaria despues del apply; `before` es el actual. Los secretos van
-- enmascarados y no se listan si el path entero es sensible.
function M.diff(presetText: any, currentDoc: any): any
	local after = M.parseToml(presetText)
	local before = M.flatten(currentDoc)
	local rows: { any } = {}
	local counts = { added = 0, removed = 0, changed = 0, same = 0 }
	local truncated = 0
	local function push(row: any): ()
		if #rows < MAX_ROWS then
			table.insert(rows, row)
		else
			truncated += 1
		end
	end
	for path, nextValue in pairs(after) do
		local previous = before[path]
		-- Un path sensible NUNCA sale del service con su valor: el estado que
		-- publica `noctalia.state` lo puede leer otro plugin. La comparacion se
		-- hace con el valor real y lo que se publica va enmascarado.
		local shownPrevious = previous
		local shownNext = nextValue
		if M.isSecret(path) then
			shownNext = MASK
			shownPrevious = MASK
		end
		if previous == nil then
			counts.added += 1
			push({ path = path, kind = "added", before = nil, after = shownNext })
		elseif previous ~= nextValue then
			counts.changed += 1
			push({ path = path, kind = "changed", before = shownPrevious, after = shownNext })
		else
			counts.same += 1
		end
	end
	for path, previous in pairs(before) do
		if after[path] == nil then
			local shown = previous
			if M.isSecret(path) then shown = MASK end
			counts.removed += 1
			push({ path = path, kind = "removed", before = shown, after = nil })
		end
	end
	table.sort(rows, function(a: any, b: any): boolean
		if a.path ~= b.path then return a.path < b.path end
		return a.kind < b.kind
	end)
	local total = counts.added + counts.removed + counts.changed
	return {
		rows = rows,
		added = counts.added,
		removed = counts.removed,
		changed = counts.changed,
		same = counts.same,
		total = total,
		shown = #rows,
		truncated = truncated,
	}
end

-- ── detalle ───────────────────────────────────────────────────────────────

-- Cabecera del detalle: lo unico que la pagina necesita del `preset show`.
function M.show(payload: any): any?
	if type(payload) ~= "table" then return nil end
	local id = payload.id
	if type(id) ~= "string" or id == "" then return nil end
	local kind = payload.kind
	if kind ~= "shipped" and kind ~= "user" then kind = "user" end
	return {
		id = id,
		kind = kind,
		keys = tonumber(payload.keys) or 0,
		toml = type(payload.toml) == "string" and payload.toml or "",
	}
end

return M