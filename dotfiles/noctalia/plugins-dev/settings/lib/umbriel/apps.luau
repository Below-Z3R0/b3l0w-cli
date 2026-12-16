--!strict
-- Apps instaladas para el picker de `scratchpad[].spawn_when_empty`: parsea
-- entradas `.desktop` de `/usr/share/applications` y
-- `~/.local/share/applications`. Modulo PURO: no toca el host ni el backend.
--
-- El `Exec` se guarda sin codigos de campo (`%u`, `%f`, `%F`, `%i`, ...): el
-- valor que se escribe en el TOML es un comando de shell, no una plantilla de
-- lanzador. El input del formulario queda como fallback.

local M = {}

-- Tope defensivo del encargo: 400 entradas y 64 KiB por archivo.
M.MAX_ENTRIES = 400
M.MAX_BYTES = 65536

local function trim(text: any): string
	if type(text) ~= "string" then return "" end
	local out = string.match(text, "^%s*(.-)%s*$")
	return out or ""
end

-- `%u %U %f %F %i %c %k ...` (codigos de campo de freedesktop) y `%%` literal.
local CODES = { u = true, U = true, f = true, F = true, i = true, I = true, c = true, C = true, k = true, K = true, d = true, D = true, n = true, N = true, m = true, M = true, v = true, V = true, e = true, E = true }
local function stripFieldCodes(text: string): string
	local out: { string } = {}
	local index = 1
	local length = #text
	while index <= length do
		local ch = string.sub(text, index, index)
		if ch == "%" then
			local nextCh = string.sub(text, index + 1, index + 1)
			if nextCh == "%" then
				table.insert(out, "%")
				index += 2
			elseif nextCh ~= "" and CODES[nextCh] then
				index += 2
			else
				index += 1
			end
		else
			table.insert(out, ch)
			index += 1
		end
	end
	local joined = table.concat(out)
	joined = string.gsub(joined, "%s+", " ")
	return trim(joined)
end

-- Parsea un `.desktop` (solo `[Desktop Entry]`) y devuelve
-- `{ id, name, command }` o nil si no es una app lanzable.
function M.parse(text: any, id: any): any?
	if type(text) ~= "string" then return nil end
	local entries = string.sub(text, 1, M.MAX_BYTES)
	local section = ""
	local name: string? = nil
	local exec: string? = nil
	local hidden = false
	local noDisplay = false
	local kind = "Application"
	for line in string.gmatch(entries .. "\n", "(.-)\n") do
		local clean = trim(line)
		if clean ~= "" and string.sub(clean, 1, 1) ~= "#" then
			local header = string.match(clean, "^%[(.+)%]$")
			if header ~= nil then
				section = header
			elseif section == "Desktop Entry" then
				local key, value = string.match(clean, "^([A-Za-z0-9_%-]+)%s*=%s*(.*)$")
				if key ~= nil then
					-- `Name[es]=...` es una variante localizada: no reemplaza a Name.
					if key == "Name" and name == nil then
						name = trim(value)
					elseif key == "Exec" and exec == nil then
						exec = stripFieldCodes(value)
					elseif key == "Type" then
						kind = trim(value)
					elseif key == "Hidden" then
						hidden = string.lower(trim(value)) == "true"
					elseif key == "NoDisplay" then
						noDisplay = string.lower(trim(value)) == "true"
					end
				end
			end
		end
	end
	if hidden or noDisplay or kind ~= "Application" then return nil end
	local command = trim(exec)
	local label = trim(name)
	if command == "" then return nil end
	if label == "" then label = trim(id) end
	if label == "" then label = command end
	return {
		id = trim(id),
		name = label,
		command = command,
	}
end

local function lower(text: any): string
	return string.lower(tostring(text or ""))
end

local function byName(a: any, b: any): boolean
	local left = lower(a.name)
	local right = lower(b.name)
	if left == right then
		local aCmd = lower(a.command)
		local bCmd = lower(b.command)
		if aCmd == bCmd then return lower(a.id) < lower(b.id) end
		return aCmd < bCmd
	end
	return left < right
end

-- `inputs` es `{ { id = "foo.desktop", text = "<contenido>" }, ... }`.
-- Deduplica por comando (gana la primera entrada, en el orden de `inputs`) y
-- ordena por nombre para que la lista sea estable entre lecturas.
function M.collect(inputs: any): { any }
	local out: { any } = {}
	if type(inputs) ~= "table" then return out end
	local seen: { [string]: boolean } = {}
	for _, input in ipairs(inputs) do
		if type(input) == "table" then
			local entry = M.parse(input.text, input.id)
			if entry ~= nil and not seen[entry.command] then
				seen[entry.command] = true
				table.insert(out, entry)
				if #out >= M.MAX_ENTRIES then break end
			end
		end
	end
	table.sort(out, byName)
	return out
end

-- Busqueda por nombre, comando o id: varios terminos se piden todos.
function M.filter(list: any, query: any): { any }
	local out: { any } = {}
	if type(list) ~= "table" then return out end
	local terms: { string } = {}
	for term in string.gmatch(lower(trim(query)), "%S+") do table.insert(terms, term) end
	if #terms == 0 then
		for _, entry in ipairs(list) do table.insert(out, entry) end
		return out
	end
	for _, entry in ipairs(list) do
		local haystack = lower(entry.name) .. " " .. lower(entry.command) .. " " .. lower(entry.id)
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

function M.count(list: any): number
	if type(list) ~= "table" then return 0 end
	return #list
end

function M.at(list: any, index: any): any
	if type(list) ~= "table" or type(index) ~= "number" then return nil end
	return list[index]
end

function M.step(index: any, total: number, delta: number): number
	if total <= 0 then return 0 end
	local current = index
	if type(current) ~= "number" or current < 1 or current > total then current = 1 end
	local nextIndex = current + delta
	if nextIndex < 1 then nextIndex = total end
	if nextIndex > total then nextIndex = 1 end
	return nextIndex
end

-- Lo que se escribe en `spawn_when_empty`: el comando limpio.
function M.label(entry: any): string
	if type(entry) ~= "table" then return "" end
	return tostring(entry.command or "")
end

return M
