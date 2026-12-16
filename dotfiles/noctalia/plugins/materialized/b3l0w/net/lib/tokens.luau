--!strict
-- Escala única de la UI: espacios, radios, tipografías y alturas de fila.
--
-- Si un número no está acá, no va en un panel: una vista no repite literales.

local M = {}

M.space = { none = 0, xs = 4, sm = 6, md = 8, lg = 12, xl = 16, xxl = 24 }
M.radius = { sm = 6, md = 8, lg = 10, xl = 12, pill = 999 }
M.font = { micro = 10, small = 11, body = 12, label = 13, title = 16, hero = 20 }
M.icon = { xs = 12, sm = 14, md = 16, lg = 20, xl = 24 }
M.row = { compact = 48, cozy = 56, comfortable = 64 }

-- Los tiempos que el panel usa para decidir si un estado es fresco. El
-- netcheck tarda unos segundos: pasado ese plazo el "midiendo…" es un
-- comando que no volvió, no una medición en curso.
--
-- 60 s es más que el timeout del comando (25 s) y más que dos veces el
-- intervalo de refresco por defecto (20 s): una medición viva nunca se
-- confunde con una trabada.
M.time = { netcheckFresh = 60 }

-- Geometría del panel: el padding de la raíz, el cromo y los cortes de alto.
--
-- Los altos del cromo son una RESERVA: si el header o los tabs reales miden
-- menos, sobra aire abajo (fallo menor); si miden más, el pie se sale del
-- panel (fallo grave). Por eso se calculan con margen.
M.layout = {
	panelPadding = 6,
	gap = 4,
	cardGap = 6,
	cardPaddingH = 10,
	cardPaddingV = 8,
	headerH = 32,
	tabsH = 30,
	chipsH = 24,
	footerH = 24,
	peersHeadH = 26,
	-- La separación entre las dos columnas del flotante.
	columnGap = 12,
	-- El alto del título de cada columna del flotante.
	columnHeadH = 22,
	-- El host recorta 12 px del ancho pedido: es el margen real del contenido.
	hostInset = 12,
	-- El ancho de la etiqueta de una fila de preferencias: evita que el
	-- control quede pegado al borde de una columna ancha.
	prefsLabelW = 150,
	-- El ancho de la columna del valor: los controles quedan alineados.
	prefsValueW = 96,
	-- Lo que ocupa el título y las acciones del header: el estado usa el
	-- resto y nunca se recorta.
	headerTitleW = 96,
	headerActionsW = 132,
	-- El esqueleto de carga: barras de placeholder.
	skeletonTall = 62,
	skeletonShort = 24,
}

-- Espacio por nombre con fallback a `md`: un token inexistente no rompe el árbol.
function M.gap(key: string?): number
	return M.space[key or "md"] or M.space.md
end

return M
