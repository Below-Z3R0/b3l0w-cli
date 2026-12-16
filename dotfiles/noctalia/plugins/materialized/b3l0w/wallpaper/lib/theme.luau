--!strict
-- Colores por ROL del tema activo, nunca hex fijo de superficie/texto/borde.
--
-- El fallback se deriva MEZCLANDO `surface`/`on_surface` (los roles que todo
-- tema define), no de un hex pensado para modo oscuro: con un tema claro un
-- fallback oscuro deja texto blanco sobre blanco. Sin caché a propósito, porque
-- el usuario puede cambiar de tema en runtime.

local M = {}

-- ── utilidades de color ────────────────────────────────────────────────

local function hexToRgb(value: string): (number?, number?, number?)
	local hex = string.gsub(value, "#", "")
	if #hex == 3 then
		hex = hex:sub(1, 1) .. hex:sub(1, 1)
			.. hex:sub(2, 2) .. hex:sub(2, 2)
			.. hex:sub(3, 3) .. hex:sub(3, 3)
	end
	if #hex ~= 6 then
		return nil, nil, nil
	end
	return tonumber(hex:sub(1, 2), 16), tonumber(hex:sub(3, 4), 16), tonumber(hex:sub(5, 6), 16)
end

local function rgbToHex(r: number, g: number, b: number): string
	return string.format("#%02X%02X%02X", r, g, b)
end

-- `t` = 0 devuelve `a`, `t` = 1 devuelve `b`; si alguno no es hex, devuelve `a`.
local function mix(a: string, b: string, t: number): string
	local ar, ag, ab = hexToRgb(a)
	local br, bg, bb = hexToRgb(b)
	if ar == nil or ag == nil or ab == nil or br == nil or bg == nil or bb == nil then
		return a
	end
	return rgbToHex(
		math.floor(ar + (br - ar) * t + 0.5),
		math.floor(ag + (bg - ag) * t + 0.5),
		math.floor(ab + (bb - ab) * t + 0.5)
	)
end

-- ── resolución de roles ────────────────────────────────────────────────

-- Sólo devuelve el rol si el tema lo define; si no, nil para que el llamador derive.
local function role(name: string): string?
	local ok, value = pcall(function()
		return noctalia.getColor(name)
	end)
	if ok and type(value) == "string" and value ~= "" then
		return value
	end
	return nil
end

-- Modo oscuro del shell: única fuente para elegir el polo de texto/superficie
-- cuando el tema no declara `on_surface`/`surface`. Sin el host se asume claro,
-- que es el caso seguro (texto oscuro sobre papel).
local function dark(): boolean
	local ok, value = pcall(function()
		return noctalia.isDarkMode()
	end)
	return ok and value == true
end

-- Tinta y papel neutros del modo actual. No son "un hex pensado para oscuro":
-- el polo lo elige `isDarkMode()` y el valor es el extremo neutro.
local function ink(): string
	return if dark() then "#FFFFFF" else "#000000"
end

local function paper(): string
	return if dark() then "#000000" else "#FFFFFF"
end

-- Superficie base: la que el shell usa para tarjetas y filas. Primero los roles
-- del tema; sólo si no hay ninguno se cae al papel del modo.
local function surfaceBase(): string
	return role("surface_container") or role("surface_variant") or role("surface") or paper()
end

-- Color de texto principal del tema: `on_surface`, la variante, y recién
-- entonces la tinta del modo (nunca un blanco fijo que rompa temas claros).
local function onSurfaceBase(): string
	return role("on_surface") or role("on_surface_variant") or ink()
end

-- ── API pública ────────────────────────────────────────────────────────

function M.role(name: string): string?
	return role(name)
end

-- Rol con alfa ("surface_container/0.50"): el host resuelve el rol y el alfa.
function M.alpha(name: string, value: number): string
	return string.format("%s/%.2f", name, math.max(0, math.min(1, value)))
end

-- Texto principal.
function M.text(): string
	return role("on_surface") or onSurfaceBase()
end

-- Texto secundario.
function M.muted(): string
	return role("on_surface_variant") or mix(onSurfaceBase(), surfaceBase(), 0.35)
end

-- Texto tenue: el rol vigente en API 43+ es `outline_variant`; `outline` quedó
-- retirado (el host lo mapea con warning), así que va como segundo recurso.
function M.dim(): string
	return role("outline_variant") or role("outline") or mix(onSurfaceBase(), surfaceBase(), 0.62)
end

-- Fondo del panel (lo dibuja el host; acá sirve para comparar contrastes).
function M.background(): string
	return role("surface") or surfaceBase()
end

-- Fondo de fila / tarjeta.
function M.surface(): string
	return surfaceBase()
end

-- Superficie elevada.
function M.elevated(): string
	return role("surface_container_high") or mix(surfaceBase(), onSurfaceBase(), 0.07)
end

-- Fondo de chip (ligeramente más elevado que la superficie).
function M.chip(): string
	return role("surface_container_high") or mix(surfaceBase(), onSurfaceBase(), 0.07)
end

-- Superficie más elevada (cabecera, barra de acciones).
function M.raised(): string
	return role("surface_container_highest") or mix(surfaceBase(), onSurfaceBase(), 0.13)
end

-- Borde sutil.
function M.border(): string
	return role("outline_variant") or mix(surfaceBase(), onSurfaceBase(), 0.22)
end

-- Acento del tema (lo que el shell usa para "selected").
function M.accent(): string
	return role("primary") or "#5B8DEF"
end

-- Fondo de un ítem seleccionado.
function M.selected(): string
	return role("primary_container") or M.chip()
end

-- Semánticos: si el tema no los define se derivan del acento, así mantienen el
-- significado sin quedar fuera de paleta.
function M.ok(): string
	return role("primary") or mix(M.accent(), surfaceBase(), 0.05)
end

function M.warn(): string
	return role("tertiary") or "#C49A3A"
end

function M.danger(): string
	return role("error") or "#D9534F"
end

-- Fondo de un aviso de error: el contenedor del rol, o el error mezclado con la
-- superficie si el tema no lo declara.
function M.errorContainer(): string
	return role("error_container") or mix(surfaceBase(), role("error") or "#D9534F", 0.18)
end

function M.info(): string
	return role("secondary") or "#4C9A9A"
end

function M.isDark(): boolean
	return dark()
end

return M
