--!strict
-- Escala única de la UI. Si un número no está acá, no va en un panel.
--
-- Estos son los valores canónicos del front modular. Las vistas todavía
-- llevan sus literales (panel.luau, sidebar.luau, playerbar.luau): el bloque
-- B3 los migra a esta tabla y, hasta entonces, esta es la destino.

local M = {}

M.space = { none = 0, xs = 4, sm = 6, md = 8, lg = 12, xl = 16, xxl = 24 }
M.radius = { sm = 6, md = 8, lg = 10, pill = 999 }
M.font = { micro = 10, small = 11, body = 12, label = 13, title = 16, hero = 20, display = 24 }
M.control = { sm = "sm", md = "md", lg = "lg" }
M.row = { compact = 54, cozy = 62, comfortable = 70 }
M.icon = { xs = 12, sm = 14, md = 18, lg = 20, xl = 24 }

-- Medidas del panel: el alto de cada bloque y los rellenos.
M.layout = {
	panelPadding = 12,
	gap = 8,
	sectionGap = 10,
	thumb = 42,
	header = 56,
	tabs = 40,
	controls = 96,
	sidebar = 200,
	playerbar = 96,
	miniCover = 160,
}

-- Tiempos de la animación (ms) y el paso del escalonado.
M.motion = { quick = 120, normal = 200, slow = 320, stagger = 0.04 }

-- Espacio por nombre, con fallback a `md`.
function M.gap(key: string?): number
	return M.space[key or "md"] or M.space.md
end

return M
