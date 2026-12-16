--!strict
-- Preferencias de b3l0w/audio: la lectura de la configuración del usuario.
--
-- Cada getter tiene el default del manifest (`plugin.toml`): el getter y el
-- ajuste tienen que decir lo mismo, o la UI muestra una cosa y el host otra.
--
-- Conviven dos API: la vieja en `snake_case` (`show_label`, `panel_mode`,
-- `panel_id`) que usan el panel y el widget hoy, y la nueva en `camelCase`
-- que usa el rework. Las viejas no se tocan.
--
-- `configKeys` es el contrato con el manifest: el spec lo contrasta contra
-- `plugin.toml` para que ninguna getter lea una clave que no existe.

local M = {}

-- Las claves de `noctalia.getConfig` que este módulo lee. Toda clave del
-- manifest que el plugin usa tiene que estar acá.
M.configKeys = {
	"show_label",
	"show_percentage",
	"panel_mode",
	"animations",
	"density",
	"refresh_seconds",
	"volume_step",
	"notify_on_switch",
	"show_battery",
	"default_profile",
	"show_advanced",
}

-- ── API vieja (la usa el panel y el widget actuales) ─────────────────

function M.show_label(): boolean
	local value = noctalia.getConfig("show_label")
	return value ~= false
end

-- "compact" (attached, chico) | "float" (floating, grande)
function M.panel_mode(): string
	local value = noctalia.getConfig("panel_mode")
	if type(value) == "string" and value ~= "" then
		return value
	end
	return "compact"
end

function M.panel_id(plugin: string): string
	local suffix = if M.panel_mode() == "float" then ":float" else ":panel"
	return plugin .. suffix
end

function M.animations(): boolean
	local value = noctalia.getConfig("animations")
	return value ~= false
end

-- Densidad de la UI, para que cada plugin ajuste tamaño de card/fila.
function M.density(): string
	local value = noctalia.getConfig("density")
	if value == "compact" or value == "comfortable" then
		return value
	end
	return "cozy"
end

-- ── API nueva (camelCase) ────────────────────────────────────────────

-- El texto en la barra: default del manifest = false.
function M.showLabel(): boolean
	local value = noctalia.getConfig("show_label")
	if type(value) == "boolean" then
		return value
	end
	return false
end

-- El porcentaje junto al ícono: default del manifest = true.
function M.showPercentage(): boolean
	local value = noctalia.getConfig("show_percentage")
	if type(value) == "boolean" then
		return value
	end
	return true
end

-- "compact" | "float": default del manifest = "compact".
function M.panelMode(): string
	local value = noctalia.getConfig("panel_mode")
	if value == "float" then
		return "float"
	end
	return "compact"
end

-- Segundos entre refrescos: default 5, límites 2..120 (los del manifest).
function M.refreshSeconds(): number
	local value = tonumber(noctalia.getConfig("refresh_seconds"))
	if value == nil then
		return 5
	end
	return math.max(2, math.min(120, math.floor(value)))
end

-- Paso del volumen en porcentaje: default 5, límites 1..25.
function M.volumeStep(): number
	local value = tonumber(noctalia.getConfig("volume_step"))
	if value == nil then
		return 5
	end
	return math.max(1, math.min(25, math.floor(value)))
end

-- Avisar cuando cambia la salida: default del manifest = true.
function M.notifyOnSwitch(): boolean
	local value = noctalia.getConfig("notify_on_switch")
	if type(value) == "boolean" then
		return value
	end
	return true
end

-- Mostrar la batería del auricular: default del manifest = true.
function M.showBattery(): boolean
	local value = noctalia.getConfig("show_battery")
	if type(value) == "boolean" then
		return value
	end
	return true
end

-- El perfil de audio por defecto: "music" | "telephony" | "hires".
function M.defaultProfile(): string
	local value = noctalia.getConfig("default_profile")
	if value == "telephony" or value == "hires" then
		return value
	end
	return "music"
end

-- La vista avanzada (canales, balance, filtros): default del manifest = false.
function M.showAdvanced(): boolean
	local value = noctalia.getConfig("show_advanced")
	if type(value) == "boolean" then
		return value
	end
	return false
end

return M
