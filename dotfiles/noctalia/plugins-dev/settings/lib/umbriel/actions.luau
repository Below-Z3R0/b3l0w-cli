--!strict
-- Acciones de Umbriel: parseo de `umbriel msg --help` y busqueda del picker.
--
-- Modulo PURO: no habla con el host, no ejecuta nada y no conoce el schema.
-- Entra el texto del help y sale una lista plana de acciones con su grupo; el
-- filtro es la unica logica de busqueda del picker (B4c).
--
-- Formato real medido (umbriel 0.1, 219 lineas):
--
--     Apps
--       spawn <cmd...>           Run a command with a launch activation token
--
--     Move & size
--       column-center                                                                          Center the focused column in the viewport
--
-- Reglas del parseo:
--   * linea sin indentar y no vacia -> grupo candidato (se descarta si no
--     tiene acciones: cae asi el encabezado `Usage:`, la prosa y el pie);
--   * linea con DOS espacios -> accion; el nombre es el primer token y el
--     resto se parte por el primer hueco de 2+ espacios;
--   * los argumentos empiezan con `<` o `[` (Umbriel no usa otra forma): si no
--     empiezan asi, todo el resto es descripcion. Esto evita depender de la
--     columna de alineacion, que cambia de grupo en grupo.

local M = {}

local function trim(text: any): string
	if type(text) ~= "string" then return "" end
	local out = string.match(text, "^%s*(.-)%s*$")
	return out or ""
end

-- Parte la cola de la linea en argumentos y descripcion. La descripcion puede
-- no existir; los argumentos nunca llevan dos espacios seguidos.
local function splitTail(tail: string): (string, string)
	local body = trim(tail)
	if body == "" then return "", "" end
	local first = string.sub(body, 1, 1)
	if first ~= "<" and first ~= "[" then return "", body end
	local at = string.find(body, "  ")
	if at == nil then return body, "" end
	return trim(string.sub(body, 1, at - 1)), trim(string.sub(body, at + 2))
end

-- Una linea del help. `state` lleva el grupo abierto y lo que ya se leyo, asi
-- el parseo se puede cortar y seguir en otro callback.
local function step(line: string, state: any): ()
	if line == "" then return end
	local head = string.sub(line, 1, 1)
	if head ~= " " and head ~= "	" then
		-- Encabezado candidato: se materializa recien cuando llega una accion.
		state.current = trim(line)
		return
	end
	if state.current == nil or string.sub(line, 1, 2) ~= "  " then return end
	local body = trim(string.sub(line, 3))
	local name, tail = string.match(body, "^(%S+)(.*)$")
	if name == nil or name == "" then return end
	local args, desc = splitTail(tail or "")
	local group: any = nil
	for _, candidate in ipairs(state.groups) do
		if candidate.name == state.current then group = candidate end
	end
	if group == nil then
		group = { name = state.current, entries = {} }
		table.insert(state.groups, group)
	end
	local action = { name = name, group = state.current, args = args, desc = desc }
	table.insert(group.entries, action)
	table.insert(state.actions, action)
end

local function splitLines(text: string): { string }
	local lines: { string } = {}
	-- Sin el salto final: el help termina en "\n" y agregar otro dejaria una
	-- linea vacia de mas al final.
	local body = string.gsub(text, "\n+$", "")
	if body == "" then return lines end
	for line in string.gmatch(body .. "\n", "([^\n]*)\n") do
		table.insert(lines, line)
	end
	return lines
end

-- `M.parse(text) -> { groups = { { name, entries } }, actions = { ... } }`.
-- `actions` va en el orden del help (grupo por grupo, como lo lista Umbriel).
function M.parse(text: any): any
	if type(text) ~= "string" or text == "" then return { groups = {}, actions = {} } end
	local lines = splitLines(text)
	local state = { current = nil, groups = {}, actions = {} }
	for index = 1, #lines do
		step(lines[index], state)
	end
	return { groups = state.groups, actions = state.actions }
end

-- Parseo INCREMENTAL (lo usa el service): procesa `first..last` de `lines`
-- arrancando con el grupo `current` y devuelve el tramo leido. Existe porque
-- el callback de `runAsync` del host tiene ~1 ms de CPU y el help completo
-- tarda 2,1 ms (medido): el service reparte el trabajo entre ticks.
function M.chunk(lines: any, first: number, last: number, current: any): any
	local state = { current = current, groups = {}, actions = {} }
	if type(lines) ~= "table" then return state end
	for index = first, last do
		step(lines[index] or "", state)
	end
	return state
end

-- Junta un tramo en el acumulador: los grupos nuevos se agregan y los que ya
-- existen suman sus entradas (el mismo orden del help).
function M.merge(acc: any, part: any): any
	if type(part) ~= "table" then return acc end
	for _, group in ipairs(part.groups or {}) do
		local target: any = nil
		for _, candidate in ipairs(acc.groups) do
			if candidate.name == group.name then target = candidate end
		end
		if target == nil then
			target = { name = group.name, entries = {} }
			table.insert(acc.groups, target)
		end
		for _, entry in ipairs(group.entries) do table.insert(target.entries, entry) end
	end
	for _, action in ipairs(part.actions or {}) do table.insert(acc.actions, action) end
	return acc
end

-- Separa el help en lineas para el parseo por tramos.
function M.lines(text: any): { string }
	if type(text) ~= "string" then return {} end
	return splitLines(text)
end

-- `M.count(list)` tolera nil: el panel dibuja el contador antes de tener datos.
function M.count(list: any): number
	if type(list) ~= "table" then return 0 end
	return #list
end

-- Busqueda por nombre, grupo, argumentos y descripcion, sin mayusculas.
-- Varios terminos se piden todos (`window focus` no matchea `workspace-next`).
function M.filter(list: any, query: any): { any }
	local out: { any } = {}
	if type(list) ~= "table" then return out end
	local needle = string.lower(trim(query))
	local terms: { string } = {}
	for term in string.gmatch(needle, "%S+") do
		table.insert(terms, term)
	end
	if #terms == 0 then
		for _, action in ipairs(list) do table.insert(out, action) end
		return out
	end
	for _, action in ipairs(list) do
		local haystack = string.lower(
			tostring(action.name or "") .. " " .. tostring(action.group or "") .. " "
				.. tostring(action.args or "") .. " " .. tostring(action.desc or "")
		)
		local hit = true
		for _, term in ipairs(terms) do
			if string.find(haystack, term, 1, true) == nil then
				hit = false
				break
			end
		end
		if hit then table.insert(out, action) end
	end
	return out
end

-- Agrupa una lista filtrada conservando el orden de aparicion de los grupos.
-- Un grupo sin coincidencias no aparece (el picker no dibuja secciones vacias).
function M.groups(list: any): { any }
	local order: { any } = {}
	local byName: { [string]: any } = {}
	if type(list) ~= "table" then return order end
	for _, action in ipairs(list) do
		local name = tostring(action.group or "")
		local group = byName[name]
		if group == nil then
			group = { name = name, entries = {} }
			byName[name] = group
			table.insert(order, group)
		end
		table.insert(group.entries, action)
	end
	return order
end

-- Accion en la posicion `index` de la lista aplanada (1-based) o nil.
function M.at(list: any, index: any): any
	if type(list) ~= "table" or type(index) ~= "number" then return nil end
	return list[index]
end

-- Siguiente indice dentro de `[1, total]`, con vuelta. `delta` puede ser -1.
-- Sirve al picker para las flechas sin que la pagina haga aritmetica.
function M.step(index: any, total: number, delta: number): number
	if total <= 0 then return 0 end
	local current = index
	if type(current) ~= "number" or current < 1 or current > total then current = 1 end
	local next = current + delta
	if next < 1 then next = total end
	if next > total then next = 1 end
	return next
end

-- Etiqueta corta de la accion para el campo: nombre solo. Los argumentos NO se
-- escriben: el picker fija el nombre y el usuario completa a mano si hace
-- falta (la accion con argumentos abre el input con el nombre puesto).
function M.label(action: any): string
	if type(action) ~= "table" then return "" end
	return tostring(action.name or "")
end

return M
