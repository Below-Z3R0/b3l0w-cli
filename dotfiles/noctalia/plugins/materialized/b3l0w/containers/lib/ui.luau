--!strict
-- Primitivas visuales compartidas por el panel compacto y el desktop.
--
-- Sólo describe árboles `ui.*` con roles de `theme.*`: no conoce el estado
-- del plugin, no lanza procesos y no decide secciones. Las dos pantallas
-- dibujan igual porque salen del mismo lugar.
--
-- `ui.box` es hoja (no reconcilia hijos) y el `width` de un label lo
-- descarta el host: por eso las columnas van en un flex con `width` y los
-- chips son `row`, no `box`.

local layout = require("./layout.luau")
local theme = require("./theme.luau")

local T = noctalia.tr

local M: any = {}

-- ── estado ─────────────────────────────────────────────────────────────

function M.stateColor(estado: string): string
	if estado == "running" then
		return theme.ok()
	elseif estado == "paused" then
		return theme.warn()
	end
	return theme.dim()
end

-- Chip de texto. `onClick` lo vuelve clickeable (puertos, filtros).
function M.chip(texto: string, color: string, onClick: any?): any
	return ui.row({
		fill = theme.chip(),
		radius = 6,
		paddingH = 6,
		paddingV = 2,
		align = "center",
		onClick = onClick,
		tooltip = if onClick ~= nil then texto else nil,
	}, {
		ui.label({ text = layout.ellipsis(texto, 50), fontSize = 11, color = color }),
	})
end

-- Chip de motor: sólo aparece cuando hay más de un motor disponible; con
-- un solo binario sería ruido en cada fila. Devuelve un nodo siempre (un
-- `ui.box` invisible cuando no corresponde) para poder usarlo en literales.
function M.engineChip(engine: string, engines: { any }?): any
	local disponibles = 0
	for _, item in ipairs(engines or {}) do
		if item.available ~= false then
			disponibles += 1
		end
	end
	if disponibles < 2 or engine == nil or engine == "" then
		return ui.box({ width = 0, height = 0, opacity = 0 })
	end
	return M.chip(engine, theme.dim())
end

-- ── controles ──────────────────────────────────────────────────────────

function M.iconButton(glyph: string, tooltip: string, enabled: boolean, onClick: () -> ()): any
	return ui.button({
		glyph = glyph,
		controlSize = "sm",
		variant = "ghost",
		tooltip = tooltip,
		enabled = enabled,
		onClick = onClick,
	})
end

-- ── columnas ───────────────────────────────────────────────────────────

-- Una celda de ancho fijo: el `width` va en el flex, no en el label.
function M.celda(texto: any, ancho: number, props: any): any
	return ui.column(layout.colProps(ancho), { ui.label(layout.celdaProps(texto, props)) })
end

-- ── bloques ────────────────────────────────────────────────────────────

-- Barra con porcentaje (CPU, memoria, uso de disco).
function M.usageBar(etiqueta: string, valor: number, detalle: string, color: string): any
	return ui.column({ gap = 2, flexGrow = 1 }, {
		ui.row({ gap = 6, align = "center", justify = "space_between" }, {
			ui.label(layout.text(etiqueta, { fontSize = 11, color = theme.muted() })),
			ui.label(layout.text(detalle, { fontSize = 11, color = color })),
		}),
		ui.progress({ progress = math.min(1, math.max(0, valor)), height = 6, radius = 3, fill = color }),
	})
end

-- Tarjeta de métrica. El ancho lo fija el llamador: `flexGrow` no reparte
-- entre tarjetas cuyo contenido no encoge (la quinta se salía del panel).
-- `detalle` acepta un string o una lista de líneas.
-- Alto de una tarjeta de métrica: 12 de padding arriba y abajo, la línea del
-- valor (20 pt bold ≈ 28), la etiqueta (11 pt ≈ 16), una línea por detalle
-- (10 pt ≈ 15) y los gaps. Medido en la sesión real a 1920 con tema claro:
-- con 13 px por detalle la tarjeta de disco dejaba la última línea afuera.
function M.cardHeight(lineas: number): number
	return 24 + 28 + 16 + math.max(0, lineas) * 15 + 10
end

function M.metricCard(etiqueta: string, valor: string, detalle: any, color: string, ancho: number?, alto: number?): any
	local hijos: { any } = {
		ui.label(layout.text(valor, { fontSize = 20, fontWeight = "bold", color = color })),
		ui.label(layout.text(etiqueta, { fontSize = 11, color = theme.muted() })),
	}
	for _, parte in ipairs(if type(detalle) == "table" then detalle else { detalle }) do
		table.insert(hijos, ui.label(layout.text(tostring(parte), { fontSize = 10, color = theme.muted() })))
	end
	local lineas = if type(detalle) == "table" then #detalle else 1
	return ui.column({
		width = ancho,
		height = alto or M.cardHeight(lineas),
		gap = 1,
		padding = 12,
		radius = 10,
		fill = theme.raised(),
	}, hijos)
end

-- Fila de títulos de columna: `celdas` es una lista de `{ texto, ancho? }`.
-- Sin ancho, la celda toma el espacio restante.
function M.tableHeader(celdas: { any }, ancho: number?): any
	-- Cabecera determinista: las celdas flexibles reciben el resto exacto del
	-- ancho de la fila. Un `ui.label`/`ui.column` con flexGrow no reparte en
	-- este host (mide el contenido), así que la cabecera se desalineaba.
	local fijos, flexibles = 0, 0
	for _, celda in ipairs(celdas) do
		if celda.ancho ~= nil then
			fijos = fijos + celda.ancho
		else
			flexibles = flexibles + 1
		end
	end
	local resto = if ancho ~= nil then math.max(40, ancho - fijos - 10 * (#celdas - 1) - 8) else nil
	local anchoFlex = if resto ~= nil and flexibles > 0 then math.floor(resto / flexibles) else nil
	local hijos: { any } = {}
	for _, celda in ipairs(celdas) do
		local texto = tostring(celda.text or celda.texto or "")
		local props = { fontSize = 10, color = theme.muted(), fontWeight = "semibold" }
		local w = celda.ancho or anchoFlex
		if w ~= nil then
			table.insert(hijos, M.celda(texto, w, props))
		else
			props.flexGrow = 1
			table.insert(hijos, ui.column({ flexGrow = 1, align = "stretch", gap = 0 }, {
				ui.label(layout.text(texto, props)),
			}))
		end
	end
	return ui.row({ gap = 10, padding = 4, align = "stretch" }, hijos)
end

function M.emptyState(texto: string): any
	return ui.column({ padding = 20, align = "stretch", gap = 4 }, {
		ui.label({ text = texto, fontSize = 13, color = theme.muted() }),
	})
end

-- Mientras el service no publicó el snapshot todavía.
function M.loadingState(texto: string): any
	return ui.column({ padding = 20, align = "stretch", gap = 6 }, {
		ui.label({ text = texto, fontSize = 13, color = theme.muted() }),
	})
end

-- Error visible con reintento: el error no se queda sólo en el log.
function M.errorState(texto: string, onRetry: any): any
	local hijos: { any } = {
		ui.label({ text = texto, fontSize = 12, color = theme.danger() }),
	}
	if onRetry ~= nil then
		table.insert(hijos, ui.row({ gap = 8, align = "center" }, {
			ui.button({
				text = T("panel.retry"),
				controlSize = "sm",
				variant = "outline",
				onClick = onRetry,
			}),
		}))
	end
	return ui.column({
		gap = 8,
		padding = 14,
		radius = 10,
		border = theme.danger(),
		borderWidth = 1,
		align = "stretch",
	}, hijos)
end

function M.sectionTitle(titulo: string): any
	return ui.row({ gap = 10, align = "stretch" }, {
		ui.label({ text = titulo, fontSize = 15, fontWeight = "semibold" }),
	})
end

-- ── paginación ─────────────────────────────────────────────────────────

-- El pie no conoce el estado de la pantalla: recibe la página y devuelve la
-- elegida por callback. `key` es la clave i18n ("panel.page_of" o
-- "desktop.page_of"), así cada panel conserva su texto.
function M.pageFooter(key: string, page: number, pages: number, total: number, onPage: (number) -> (), ancho: number?): any
	local actual = math.max(1, math.min(page, pages))
	return ui.row({ gap = 8, padding = 2, align = "center", width = ancho }, {
		ui.label({
			text = T(key, { page = tostring(actual), pages = tostring(pages), total = tostring(total) }),
			flexGrow = 1,
			fontSize = 11,
			color = theme.dim(),
		}),
		ui.row({ gap = 8, align = "stretch" }, {
			ui.button({
				glyph = "chevron-left",
				controlSize = "sm",
				variant = "ghost",
				enabled = actual > 1,
				onClick = function()
					onPage(math.max(1, actual - 1))
				end,
			}),
			ui.button({
				glyph = "chevron-right",
				controlSize = "sm",
				variant = "ghost",
				enabled = actual < pages,
				onClick = function()
					onPage(math.min(pages, actual + 1))
				end,
			}),
		}),
	})
end

return M