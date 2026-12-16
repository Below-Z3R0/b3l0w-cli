--!strict
-- Preferencias comunes a todos los widgets b3l0w.
--
-- El host no deja cambiar el tamaño del panel en runtime, así que "panel
-- flotante grande" se resuelve declarando DOS paneles en el manifest y que el
-- widget elija cuál abrir según `panel_mode`.

local keys = require("./keys.luau")

local M = {}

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

-- ── los lectores nuevos (camelCase) ────────────────────────────────────
--
-- Los de arriba son la API que consume el widget y el panel viejos: no
-- cambian de nombre ni de comportamiento. Los de abajo son los que usa el
-- código nuevo: leen la MISMA clave del manifest, pero con los defaults que
-- declara el manifest (y no con los defaults históricos).

-- Etiqueta visible en la barra: apagada por defecto.
function M.showLabel(): boolean
	return noctalia.getConfig("show_label") == true
end

-- El modo del panel: "compact" | "float".
function M.panelMode(): string
	local value = noctalia.getConfig("panel_mode")
	if value == "float" then
		return "float"
	end
	return "compact"
end

-- La entrada de panel que hay que abrir, según el modo.
function M.panelId(plugin: string?): string
	if plugin == nil then
		return if M.panelMode() == "float" then keys.float else keys.panel
	end
	return if M.panelMode() == "float" then plugin .. ":float" else plugin .. ":panel"
end

-- Cada cuántos segundos se sondea la red, acotado al rango del manifest.
function M.refreshSeconds(): number
	local raw = noctalia.getConfig("refresh_seconds")
	local value: number? = nil
	if type(raw) == "number" then
		value = raw
	elseif type(raw) == "string" then
		value = tonumber(raw)
	end
	if value == nil or value ~= value then
		return 20
	end
	return math.max(5, math.min(300, value))
end

-- El glyph de la barra.
function M.glyph(): string
	local value = noctalia.getConfig("glyph")
	if type(value) == "string" and value ~= "" then
		return value
	end
	return "wifi"
end

-- Si el widget se oculta cuando la red está caída.
function M.hideWhenOffline(): boolean
	return noctalia.getConfig("hide_when_offline") == true
end

return M
