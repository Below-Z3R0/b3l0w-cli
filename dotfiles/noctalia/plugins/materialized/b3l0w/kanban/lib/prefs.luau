--!nonstrict
-- Preferencias del plugin: resuelve el valor efectivo de cada ajuste.
--
-- Precedencia: override (`settings.json`) > `getConfig` del host > default.
-- `getConfig` es de sólo lectura (el host no deja escribir ajustes en
-- runtime), así que los overrides viven en el propio directorio del plugin.
--
-- El service y el panel son VMs distintas: cada una tiene su copia de este
-- módulo. El service publica los overrides en `keys.prefs` y el panel los
-- aplica con `set_overrides` antes de renderizar.
--
-- El host no deja cambiar el tamaño del panel en runtime, así que "panel
-- flotante grande" se resuelve declarando DOS paneles en el manifest y que el
-- widget elija cuál abrir según `panel_mode`.

local M = {}

-- La tabla de overrides: sólo las claves que el usuario cambió.
local overrides = {}

-- El lector del host: `getConfig` es de sólo lectura.
local function config(key: string): any
	local ok, value = pcall(function()
		return noctalia.getConfig(key)
	end)
	if not ok then
		return nil
	end
	return value
end

-- Copia de la tabla de overrides: el llamador no puede mutar el estado.
function M.set_overrides(values: any): ()
	for key in pairs(overrides) do
		overrides[key] = nil
	end
	if type(values) ~= "table" then
		return
	end
	for key, value in pairs(values) do
		if type(key) == "string" then
			overrides[key] = value
		end
	end
end

function M.overrides(): any
	return overrides
end

function M.is_overridden(key: string): boolean
	return overrides[key] ~= nil
end

-- Valor crudo con precedencia override > host > default.
function M.get(key: string, default: any): any
	local value = overrides[key]
	if value ~= nil then
		return value
	end
	value = config(key)
	if value == nil then
		return default
	end
	return value
end

function M.bool(key: string, default: boolean): boolean
	local value = M.get(key, nil)
	if type(value) == "boolean" then
		return value
	end
	-- El host serializa los bool de las opciones como "true"/"false".
	if type(value) == "string" then
		if value == "true" then
			return true
		end
		if value == "false" then
			return false
		end
	end
	return default
end

function M.int(key: string, default: number, low: number, high: number): number
	local value = tonumber(M.get(key, nil))
	if value == nil then
		value = default
	end
	return math.clamp(value, low, high)
end

function M.string(key: string, default: string): string
	local value = M.get(key, nil)
	if type(value) == "string" and value ~= "" then
		return value
	end
	return default
end

function M.show_label(): boolean
	local value = M.get("show_label", nil)
	return value ~= false
end

-- "compact" (attached, chico) | "float" (floating, grande)
function M.panel_mode(): string
	local value = M.get("panel_mode", nil)
	if type(value) == "string" and value ~= "" then
		return value
	end
	return "compact"
end

function M.panel_id(plugin: string): string
	local suffix = if M.panel_mode() == "float" then ":float" else ":panel"
	return plugin .. suffix
end

-- `animations` es el canónico; `appearance_animations` queda como fallback
-- para las configs viejas que ya lo tenían guardado.
function M.animations(): boolean
	local value = M.get("animations", nil)
	if value == nil then
		value = M.get("appearance_animations", nil)
	end
	return value ~= false
end

-- Densidad de la UI, para que cada plugin ajuste tamaño de card/fila.
function M.density(): string
	local value = M.get("density", nil)
	if value == "compact" or value == "comfortable" then
		return value
	end
	return "cozy"
end

return M
