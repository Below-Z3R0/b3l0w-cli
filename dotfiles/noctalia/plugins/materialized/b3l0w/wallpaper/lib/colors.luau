--!strict
-- Paleta por item: qué archivo se analiza, dónde se cachea la paleta y con qué
-- comando se pide. Es puro: el service lo corre y las vistas leen `item.colors`.

local M = {}

-- djb2 de la ruta: el nombre del cache es estable y no colisiona entre
-- carpetas distintas con el mismo basename.
function M.hash(path: string): string
	local value = 5381
	for index = 1, #path do
		value = (value * 33 + string.byte(path, index)) % 4294967296
	end
	return string.format("%x", value)
end

function M.cache_path(dir: string, source_path: string): string
	return dir .. "/c-" .. M.hash(source_path) .. ".json"
end

-- Comando de matugen: dry-run para no tocar templates y `--json hex` para que
-- la salida sea la paleta. El stdout va al archivo que después lee el service.
function M.command(source_path: string, dest: string): string
	local function quote(value: string): string
		return "'" .. string.gsub(value, "'", "'\\''") .. "'"
	end
	return "matugen image " .. quote(source_path) .. " --dry-run --json hex > " .. quote(dest) .. " 2>/dev/null"
end

local function hex(value: any): string?
	if type(value) == "table" then
		value = value.color
	end
	if type(value) ~= "string" then
		return nil
	end
	value = string.lower(value)
	if string.match(value, "^#%x%x%x%x%x%x$") then
		return value
	end
	return nil
end

-- Formas conocidas de matugen: `colors.<modo>.primary` (≤0.10) y
-- `colors.primary.<modo>` (v3+, string u objeto `{ color }`), con
-- `colors.primary` plano como último recurso.
local function pick(colors: any, mode: string): string?
	local por_modo = colors[mode]
	if type(por_modo) == "table" then
		local value = hex(por_modo.primary)
		if value then
			return value
		end
	end
	local por_rol = colors.primary
	if type(por_rol) == "table" then
		local value = hex(por_rol[mode])
		if value then
			return value
		end
	end
	return nil
end

-- Devuelve la paleta por modo del tema; nil si el JSON no trae un primary
-- válido (imagen ilegible, salida inesperada). No inventa colores.
function M.parse(raw: string): { dark: string?, light: string? }?
	if type(raw) ~= "string" or raw == "" then
		return nil
	end
	local data = noctalia.json.decode(raw)
	if type(data) ~= "table" or type(data.colors) ~= "table" then
		return nil
	end
	local dark = pick(data.colors, "dark")
	local light = pick(data.colors, "light")
	local plano = hex(data.colors.primary)
	if dark == nil then
		dark = plano
	end
	if light == nil then
		light = plano
	end
	if dark == nil and light == nil then
		return nil
	end
	return { dark = dark, light = light }
end

-- El acento que corresponde al tema actual. Si el modo pedido falta, usa el
-- otro; sin paleta, nil y la vista cae al borde del tema.
function M.accent_for(colors: any, dark: boolean): string?
	if type(colors) ~= "table" then
		return nil
	end
	local value = if dark then colors.dark else colors.light
	if value == nil then
		value = colors.dark or colors.light
	end
	return hex(value)
end

return M
