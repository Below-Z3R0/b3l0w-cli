--!strict
-- Coincidencias para el campo `match` de las reglas (B3d): junta las que ya
-- existen en la config, las VENTANAS y CAPAS vivas del compositor y el catalogo
-- b3l0w, y les da la forma plana que filtra y agrupa el picker.
--
-- Modulo PURO: no habla con el host ni ejecuta nada. Entra el JSON ya leido por
-- el service y sale una lista de entradas `{ value, field, source, detail }`.
--
-- Fuentes medidas (2026-12, umbriel 1.0.0):
--   * `umbriel windows --json` SI existe y trae `app_id` y `title` (y `class`
--     NO: el compositor no publica la clase X11);
--   * `umbriel layers --json` trae `namespace` de cada capa;
--   * `b3l0w list --json` NO existe todavia: el CLI imprime la tabla humana e
--     ignora el flag, asi que el catalogo entra por `catalog` solo si el
--     service consiguio una lista en JSON (hoy vacia). Ver bugs.md.

local M = {}

-- Campos de `match` que este picker sabe ofrecer. El orden es el del schema.
M.FIELDS = { "app_id", "title", "class", "namespace" }

-- Orden de los grupos: primero lo que el usuario ya escribio, despues lo vivo y
-- al final las sugerencias. El nombre del grupo es la fuente (i18n en la pagina).
M.SOURCES = { "config", "live", "catalog" }

local function trim(text: any): string
	if type(text) ~= "string" then return "" end
	local out = string.match(text, "^%s*(.-)%s*$")
	return out or ""
end

local function isField(name: any): boolean
	if type(name) ~= "string" then return false end
	for _, field in ipairs(M.FIELDS) do
		if field == name then return true end
	end
	return false
end

-- `match.<campo>` es el unico campo que abre el picker (el resto se escribe a
-- mano: un `layout.ratio` no sale de una lista).
function M.fieldOf(path: any): string?
	local text = trim(path)
	local name = string.match(text, "^match%.([a-z_]+)$")
	if name ~= nil and isField(name) then return name end
	if isField(text) then return text end
	return nil
end

-- `M.pickable("match.app_id") -> true`: la pagina dibuja el boton Elegir...
function M.pickable(path: any): boolean
	return M.fieldOf(path) ~= nil
end

local function push(out: any, seen: any, source: string, field: string, value: any, detail: any): ()
	local text = trim(value)
	if text == "" then return end
	if not isField(field) then return end
	-- Dedupe por campo+valor: la primera fuente que lo trae gana, y como la
	-- config se recorre primero, lo que el usuario ya tiene gana sobre lo vivo.
	local key = field .. "\0" .. text
	if seen[key] then return end
	seen[key] = true
	local note = trim(detail)
	table.insert(out, {
		value = text,
		field = field,
		source = source,
		detail = note,
		-- Clave estable para `ui.row({ key = ... })`: el host la usa para
		-- reusar nodos entre renders.
		id = source .. ":" .. field .. ":" .. text,
	})
end

-- Reglas de `window_rule` (array de items con `match`) y de `layer_rule`.
local function fromConfig(out: any, seen: any, config: any): ()
	if type(config) ~= "table" then return end
	local rules = config.window_rule
	if type(rules) == "table" then
		for index, rule in ipairs(rules) do
			if type(rule) == "table" and type(rule.match) == "table" then
				-- El detalle cita la posicion de la regla en el array (el nombre
				-- de la raiz sale del schema, no se escribe aca).
				for _, field in ipairs({ "app_id", "title", "class" }) do
					push(out, seen, "config", field, rule.match[field], "#" .. tostring(index))
				end
			end
		end
	end
	local layers = config.layer_rule
	if type(layers) == "table" then
		for index, rule in ipairs(layers) do
			if type(rule) == "table" and type(rule.match) == "table" then
				push(out, seen, "config", "namespace", rule.match.namespace, "#" .. tostring(index))
			end
		end
	end
end

-- Ventanas vivas: `app_id` y `title` (el `detail` del app_id es el titulo y
-- viceversa, para que el buscador encuentre por cualquiera de los dos).
local function fromWindows(out: any, seen: any, windows: any): ()
	if type(windows) ~= "table" then return end
	for _, window in ipairs(windows) do
		if type(window) == "table" then
			push(out, seen, "live", "app_id", window.app_id, window.title)
			push(out, seen, "live", "title", window.title, window.app_id)
		end
	end
end

local function fromLayers(out: any, seen: any, layers: any): ()
	if type(layers) ~= "table" then return end
	for _, layer in ipairs(layers) do
		if type(layer) == "table" then
			push(out, seen, "live", "namespace", layer.namespace, layer.layer)
		end
	end
end

-- Catalogo: lista de `app_id` conocidos (`b3l0w list --json`, cuando exista) o
-- de objetos `{ app_id = "..." }`.
local function fromCatalog(out: any, seen: any, catalog: any): ()
	if type(catalog) ~= "table" then return end
	if type(catalog.programs) == "table" then catalog = catalog.programs end
	for _, item in ipairs(catalog) do
		if type(item) == "string" then
			push(out, seen, "catalog", "app_id", item, "")
		elseif type(item) == "table" then
			push(out, seen, "catalog", "app_id", item.app_id or item.id, item.name)
		end
	end
end

local function byValue(a: any, b: any): boolean
	local left = string.lower(tostring(a.value or ""))
	local right = string.lower(tostring(b.value or ""))
	if left == right then return tostring(a.field or "") < tostring(b.field or "") end
	return left < right
end

-- `M.collect({ config = ..., live = { windows, layers }, catalog = ... })`.
-- Devuelve las entradas en el orden de las fuentes: config en el orden del
-- archivo, vivas y catalogo alfabeticos (el archivo tiene un orden propio que
-- se respeta; lo demas se ordena para que la lista sea estable).
function M.collect(input: any): { any }
	local out: { any } = {}
	if type(input) ~= "table" then return out end
	local seen: any = {}
	fromConfig(out, seen, input.config)
	local liveStart = #out + 1
	local live = input.live
	if type(live) == "table" then
		fromWindows(out, seen, live.windows)
		fromLayers(out, seen, live.layers)
	end
	local catStart = #out + 1
	fromCatalog(out, seen, input.catalog)
	-- Ordena SOLO los tramos alfabeticos: la config conserva el suyo.
	local function sortRange(first: number, last: number): ()
		if last <= first then return end
		local slice: { any } = {}
		for index = first, last do table.insert(slice, out[index]) end
		table.sort(slice, byValue)
		for offset, entry in ipairs(slice) do out[first + offset - 1] = entry end
	end
	sortRange(liveStart, catStart - 1)
	sortRange(catStart, #out)
	return out
end

-- Suma el valor del borrador (lo que el usuario esta escribiendo) al grupo de
-- la config si todavia no esta: asi el picker no le esconde su propio valor.
function M.withDraft(list: any, draft: any, field: any): { any }
	local out: { any } = {}
	if type(list) == "table" then
		for _, entry in ipairs(list) do table.insert(out, entry) end
	end
	local name = M.fieldOf(field)
	if name == nil or type(draft) ~= "table" then return out end
	-- El borrador de una regla lleva `match` como tabla propia.
	local match = draft.match
	if type(match) ~= "table" then return out end
	local value = trim(match[name])
	if value == "" then return out end
	for _, entry in ipairs(out) do
		if entry.field == name and entry.value == value then return out end
	end
	table.insert(out, 1, { value = value, field = name, source = "config", detail = "", id = "draft:" .. name .. ":" .. value })
	return out
end

-- Valor del `match` de un borrador para un campo (nil si no esta escrito).
function M.draftValue(draft: any, field: any): string?
	if type(draft) ~= "table" then return nil end
	local match = draft.match
	if type(match) ~= "table" then return nil end
	local text = trim(match[field])
	if text == "" then return nil end
	return text
end

-- Busqueda: valor, campo, detalle y fuente, sin mayusculas. Varios terminos se
-- piden todos (`hermes title` no matchea una ventana sin titulo).
function M.filter(list: any, query: any): { any }
	local out: { any } = {}
	if type(list) ~= "table" then return out end
	local needle = string.lower(trim(query))
	local terms: { string } = {}
	for term in string.gmatch(needle, "%S+") do table.insert(terms, term) end
	if #terms == 0 then
		for _, entry in ipairs(list) do table.insert(out, entry) end
		return out
	end
	for _, entry in ipairs(list) do
		local haystack = string.lower(
			tostring(entry.value or "") .. " " .. tostring(entry.field or "") .. " "
				.. tostring(entry.detail or "") .. " " .. tostring(entry.source or "")
		)
		local hit = true
		for _, term in ipairs(terms) do
			if string.find(haystack, term, 1, true) == nil then
				hit = false
				break
			end
		end
		if hit then table.insert(out, entry) end
	end
	return out
end

-- Agrupa por fuente conservando el orden de M.SOURCES (un grupo sin
-- coincidencias no se dibuja).
function M.groups(list: any): { any }
	local byName: { [string]: any } = {}
	local found: { [string]: boolean } = {}
	if type(list) == "table" then
		for _, entry in ipairs(list) do
			local name = tostring(entry.source or "")
			local group = byName[name]
			if group == nil then
				group = { name = name, entries = {} }
				byName[name] = group
			end
			table.insert(group.entries, entry)
		end
	end
	local out: { any } = {}
	for _, name in ipairs(M.SOURCES) do
		if byName[name] ~= nil then
			table.insert(out, byName[name])
			found[name] = true
		end
	end
	-- Una fuente que el modelo todavia no conoce no se pierde: se agrega al
	-- final en vez de desaparecer de la lista.
	for _, entry in ipairs(list or {}) do
		local name = tostring(entry.source or "")
		if not found[name] and byName[name] ~= nil then
			found[name] = true
			table.insert(out, byName[name])
		end
	end
	return out
end

function M.count(list: any): number
	if type(list) ~= "table" then return 0 end
	return #list
end

function M.at(list: any, index: any): any
	if type(list) ~= "table" or type(index) ~= "number" then return nil end
	return list[index]
end

-- Siguiente indice dentro de `[1, total]`, con vuelta (mismo contrato que el
-- picker de acciones: las flechas no hacen aritmetica en la pagina).
function M.step(index: any, total: number, delta: number): number
	if total <= 0 then return 0 end
	local current = index
	if type(current) ~= "number" or current < 1 or current > total then current = 1 end
	local next = current + delta
	if next < 1 then next = total end
	if next > total then next = 1 end
	return next
end

-- Lo que se escribe en el campo del borrador: el valor tal cual.
function M.label(entry: any): string
	if type(entry) ~= "table" then return "" end
	return tostring(entry.value or "")
end

return M
