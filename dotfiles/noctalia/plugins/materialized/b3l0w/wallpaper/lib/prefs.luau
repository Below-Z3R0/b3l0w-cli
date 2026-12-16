--!strict
-- Ajustes del plugin leídos del manifiesto (`noctalia.getConfig`).
--
-- Esta capa sólo declara los DEFAULTS: si el host no tiene el ajuste (plugin
-- recién instalado, manifiesto viejo) la UI tiene que poder dibujar igual.

local M = {}

-- getConfig puede no existir en un host viejo o devolver nil para una clave
-- desconocida; el pcall evita que un ajuste ausente tumbe el render.
local function config(key: string): any
	local ok, value = pcall(function()
		return noctalia.getConfig(key)
	end)
	if ok then
		return value
	end
	return nil
end

-- Densidad de las filas: compact | cozy | comfortable.
function M.density(): string
	local value = config("density")
	if value == "compact" or value == "comfortable" then
		return value
	end
	return "cozy"
end

-- Texto (en vez de sólo el icono) en los controles compactos.
function M.show_label(): boolean
	return config("show_label") == true
end

-- Forma del panel: `compact` (atado a la barra) o `float` (ventana 1500×820).
-- `wide` es el nombre viejo del setting y se acepta como alias.
function M.panel_mode(): string
	local value = config("panel_mode")
	if value == "float" or value == "wide" then
		return "float"
	end
	return "compact"
end

-- Apagar animaciones baja el uso de CPU en equipos modestos; encendidas por default.
function M.animations(): boolean
	local value = config("animations")
	if type(value) == "boolean" then
		return value
	end
	return true
end

return M
