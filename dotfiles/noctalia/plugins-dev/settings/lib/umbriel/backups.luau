--!strict
-- Backups del backend (B6): modulo PURO. Parsea la lista que devuelve
-- `b3l0w settings backup list`, ordena el historial y formatea la fecha local.
-- No conoce el host: ni `ui`, ni `noctalia`, ni procesos.
--
-- El service usa este modulo para validar y publicar la lista; la pagina usa
-- el MISMO resultado, asi la lista que se ve es la que se puede restaurar.

local M = {}

-- Tope de archivos que se listan por backup: un manifest con muchas entradas
-- no puede empujar la fila fuera del panel.
local MAX_FILES = 40

local function trim(value: string): string
	return (string.match(value, "^%s*(.-)%s*$")) or value
end

-- Una entrada del backend: { id, created_at, files, targets? }. `files` son
-- nombres de archivo y `targets` los destinos (solo con el backend B6). Un
-- manifest viejo puede traer objetos `{ name, target }` en vez de strings.
local function fileName(raw: any): string?
	if type(raw) == "string" then
		local name = trim(raw)
		if name == "" then return nil end
		return name
	end
	if type(raw) == "table" and type(raw.name) == "string" then
		local name = trim(raw.name)
		if name == "" then return nil end
		return name
	end
	return nil
end

function M.entryOf(raw: any): any?
	if type(raw) ~= "table" then return nil end
	local id = raw.id
	if type(id) ~= "string" or id == "" then return nil end
	local files: { string } = {}
	if type(raw.files) == "table" then
		for _, item in ipairs(raw.files) do
			local name = fileName(item)
			if name ~= nil and #files < MAX_FILES then table.insert(files, name) end
		end
	end
	local targets: { string } = {}
	if type(raw.targets) == "table" then
		for _, item in ipairs(raw.targets) do
			local name = fileName(item)
			if name ~= nil and #targets < MAX_FILES then table.insert(targets, name) end
		end
	end
	return {
		id = id,
		createdAt = tonumber(raw.created_at) or 0,
		files = files,
		targets = targets,
	}
end

-- Historial: mas nuevo primero. El backend ya ordena, pero el modelo no
-- confía en eso (el orden es parte del contrato de la pagina).
function M.list(payload: any): { any }
	local out: { any } = {}
	local raw = nil
	if type(payload) == "table" and type(payload.backups) == "table" then raw = payload.backups end
	if type(raw) ~= "table" then return out end
	local seen: { [string]: boolean } = {}
	for _, item in ipairs(raw) do
		local entry = M.entryOf(item)
		if entry ~= nil and seen[entry.id] ~= true then
			seen[entry.id] = true
			table.insert(out, entry)
		end
	end
	table.sort(out, function(a: any, b: any): boolean
		if a.createdAt ~= b.createdAt then return a.createdAt > b.createdAt end
		return a.id > b.id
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

-- Fecha local. `os.date` puede no existir en un stub: sin fecha se devuelve
-- "" y la pagina muestra el id a secas, no un epoch crudo.
function M.formatDate(seconds: any): string
	local value = tonumber(seconds) or 0
	if value <= 0 then return "" end
	local ok, text = pcall(function() return os.date("%Y-%m-%d %H:%M", value) end)
	if ok and type(text) == "string" then return text end
	return ""
end

-- 1 backup / N backups: el plural no se arma con un sufijo en el codigo.
function M.countKey(count: number): string
	if count == 1 then return "backups.countOne" end
	return "backups.count"
end

-- Un id de backup es un nombre de directorio: sin separadores de path.
function M.validID(id: any): boolean
	if type(id) ~= "string" or id == "" or #id > 80 then return false end
	if string.find(id, "[/\\]") ~= nil then return false end
	if id == "." or id == ".." then return false end
	return string.match(id, "^[%w%-_%.]+$") ~= nil
end

return M
