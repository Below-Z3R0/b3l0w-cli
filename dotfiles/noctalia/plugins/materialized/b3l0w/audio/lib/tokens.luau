--!strict
-- Escala única de la UI de b3l0w/audio. Si un número no está acá, no va en un
-- panel: una vista que repite un literal de padding o gap ya tiene dos
-- fuentes de verdad.
--
-- `densityFor` es el único camino para el espaciado: la densidad viene de las
-- preferencias del usuario y traduce a números con nombre.

local M = {}

-- Espaciado: la escala corta de pasos.
M.space = { none = 0, xs = 4, sm = 6, md = 8, lg = 12, xl = 16, xxl = 24 }

-- Radios de esquina.
M.radius = { sm = 6, md = 8, lg = 12, xl = 16, pill = 999 }

-- Tamaños de texto.
M.font = { micro = 10, small = 11, body = 12, label = 13, title = 16, hero = 20, display = 24 }

-- Tamaños de control del host ("sm" | "md" | "lg").
M.control = { sm = "sm", md = "md", lg = "lg" }

-- Alturas de fila por densidad.
M.row = { compact = 48, cozy = 56, comfortable = 64 }

-- Tamaños de ícono.
M.icon = { xs = 12, sm = 14, md = 18, lg = 20, xl = 24 }

-- Anchos de slider por densidad.
M.slider = { compact = 140, cozy = 180, comfortable = 220 }

-- Geometría del LAYOUT (la de la ventana vive en `panel_size`).
-- `panelPadding` no está acá: el padding de la ventana es geometría.
M.layout = {
	gap = 12,
	sectionGap = 10,
}

-- La densidad, como tabla: `pad`, `gap`, `row` y `slider`.
local DENSITY: { [string]: { pad: number, gap: number, row: number, slider: number } } = {
	compact = { pad = M.space.sm, gap = M.space.sm, row = M.row.compact, slider = M.slider.compact },
	cozy = { pad = M.space.md, gap = M.space.md, row = M.row.cozy, slider = M.slider.cozy },
	comfortable = { pad = M.space.lg, gap = M.space.lg, row = M.row.comfortable, slider = M.slider.comfortable },
}

-- Los tokens de una densidad. `cozy` es el default: es lo que siembra el
-- manifest y lo que cae un valor desconocido o ausente.
function M.densityFor(density: string?): { pad: number, gap: number, row: number, slider: number }
	local found = DENSITY[density or ""]
	if found == nil then
		found = DENSITY.cozy
	end
	return {
		pad = found.pad,
		gap = found.gap,
		row = found.row,
		slider = found.slider,
	}
end

-- Un espacio por nombre; `md` si el nombre no existe.
function M.gap(key: string?): number
	return M.space[key or "md"] or M.space.md
end

-- Un radio por nombre; `md` si el nombre no existe.
function M.corner(key: string?): number
	return M.radius[key or "md"] or M.radius.md
end

-- Un tamaño de fuente por nombre; `body` si el nombre no existe.
function M.text(key: string?): number
	return M.font[key or "body"] or M.font.body
end

-- Un tamaño de ícono por nombre; `md` si el nombre no existe.
function M.glyph(key: string?): number
	return M.icon[key or "md"] or M.icon.md
end

return M
