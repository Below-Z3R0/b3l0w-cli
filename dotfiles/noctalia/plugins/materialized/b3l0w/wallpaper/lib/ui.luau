--!strict
-- Primitivas visuales. Las vistas de F3 componen; acá no se repiten árboles.
--
-- Reglas: colores sólo por `theme.*` (ningún hex de superficie, texto o borde),
-- medidas sólo por `tokens.*`, y la raíz del panel nunca lleva `fill` porque el
-- host dibuja la superficie y respeta la transparencia del usuario.

local tokens = require("./tokens.luau")
local theme = require("./theme.luau")
local prefs = require("./prefs.luau")

local M = {}

-- Padding vertical de una fila según la densidad elegida en Ajustes.
local function densityPadding(): number
	local density = prefs.density()
	if density == "compact" then
		return tokens.space.sm
	elseif density == "comfortable" then
		return tokens.space.lg
	end
	return tokens.space.md
end

-- Lista densa de acciones: descarta `nil` y huecos conservando el orden.
-- `#tabla` no es confiable con huecos, así que se recorren las claves numéricas.
-- Es lo que evita que un `ui.closeAction()` nil (shell sin botón de cierre)
-- se coma los botones que vienen detrás.
local function compact(actions: { any }?): { any }
	local out: { any } = {}
	if type(actions) ~= "table" then
		return out
	end
	local indexes: { number } = {}
	for key in pairs(actions) do
		if type(key) == "number" then
			indexes[#indexes + 1] = key
		end
	end
	table.sort(indexes)
	for _, index in ipairs(indexes) do
		if actions[index] ~= nil then
			out[#out + 1] = actions[index]
		end
	end
	return out
end

-- Título (y subtítulo opcional) a la izquierda, acciones a la derecha. Las
-- acciones pasan por `compact`: una lista con huecos no pierde elementos.
function M.header(title: string, subtitle: string?, actions: { any }?): any
	local leftChildren: { any } = {
		ui.label({ text = title, fontSize = tokens.font.title, fontWeight = "bold", color = theme.text(), flexGrow = 1 }),
	}
	if subtitle and subtitle ~= "" then
		table.insert(leftChildren, ui.label({ text = subtitle, fontSize = tokens.font.small, color = theme.muted(), maxLines = 1 }))
	end
	local left = ui.column({ gap = 1, flexGrow = 1 }, leftChildren)
	return ui.row({ gap = tokens.space.sm, align = "center", justify = "space_between" }, {
		left,
		ui.row({ gap = tokens.space.xs, align = "center" }, compact(actions)),
	})
end

-- Botón de cierre: respeta el ajuste del shell que oculta los botones de cierre,
-- así que el resultado puede ser `nil`.
--
-- CONTRATO: `nil` significa "no hay botón", y por eso NUNCA va en una lista
-- literal — `{ ui.closeAction(), otro }` deja un hueco en la posición 1 y
-- `ipairs` corta ahí, perdiendo silenciosamente todo lo que sigue. Se inserta
-- con `if x then table.insert(acciones, x) end`, o se pasa la lista tal cual a
-- `ui.header`/`ui.banner`, que compactan los huecos antes de dibujar.
function M.closeAction(tooltip: string?): any
	-- El host puede no exponer `getSetting` (API vieja) o romper dentro: un
	-- ajuste ausente vale como el default (botón visible), nunca tumba el render.
	local ok, value = pcall(function()
		return noctalia.getSetting("shell.show_close_buttons")
	end)
	if ok and value == false then
		return nil
	end
	return ui.button({
		glyph = "close",
		variant = "ghost",
		tooltip = tooltip or "",
		onClick = function()
			panel.close()
		end,
	})
end

-- Bloque con título y sus hijos apilados.
function M.section(title: string, children: { any }): any
	local nodes: { any } = {
		ui.label({ text = title, fontSize = tokens.font.label, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
	}
	for _, child in ipairs(children) do
		table.insert(nodes, child)
	end
	return ui.column({ gap = tokens.space.md, align = "stretch" }, nodes)
end

-- Fila Ajustes: etiqueta + descripción a la izquierda, control a la derecha.
function M.settingRow(label: string, description: string?, control: any): any
	local text: { any } = {
		ui.label({ text = label, fontSize = tokens.font.body, fontWeight = "medium", color = theme.text(), maxLines = 1 }),
	}
	if description and description ~= "" then
		table.insert(text, ui.label({ text = description, fontSize = tokens.font.small, color = theme.muted(), maxLines = 2 }))
	end
	return ui.row({ gap = tokens.space.lg, align = "center", paddingV = densityPadding() }, {
		ui.column({ gap = 1, flexGrow = 1 }, text),
		control,
	})
end

-- Tarjeta: superficie translúcida derivada del rol, nunca un bloque sólido.
function M.card(children: { any }, opts: any?): any
	local p = opts or {}
	return ui.column({
		gap = p.gap or tokens.space.sm,
		padding = p.padding or densityPadding(),
		align = "stretch",
		width = p.width,
		onClick = p.onClick,
		fill = p.fill or theme.alpha("surface_container", 0.5),
		radius = p.radius or tokens.radius.md,
		border = p.border,
		borderWidth = p.borderWidth or 0,
		flexGrow = p.flexGrow,
	}, children)
end

-- Etiqueta corta tipo pill (resolución, purity, "en uso").
function M.chip(text: string, color: string?): any
	return ui.row({
		paddingH = tokens.space.sm,
		paddingV = 2,
		gap = 4,
		align = "center",
		fill = theme.alpha("surface_container_high", 0.6),
		radius = tokens.radius.pill,
	}, {
		ui.label({ text = text, fontSize = tokens.font.micro, color = color or theme.muted(), maxLines = 1 }),
	})
end

-- Dato grande: etiqueta, valor y detalle.
function M.metric(label: string, value: string, detail: string?): any
	return M.card({
		ui.label({ text = label, fontSize = tokens.font.small, color = theme.muted(), maxLines = 1 }),
		ui.label({ text = value, fontSize = tokens.font.hero, fontWeight = "bold", color = theme.text(), maxLines = 1 }),
		ui.label({ text = detail or "", fontSize = tokens.font.micro, color = theme.dim(), maxLines = 1 }),
	}, { padding = tokens.space.md })
end

-- Fila de lista: título, subtítulo y un texto a la derecha.
function M.listRow(title: string, subtitle: string, trailing: string?): any
	return ui.row({ gap = tokens.space.sm, align = "center", padding = densityPadding(), radius = tokens.radius.sm }, {
		ui.column({ gap = 1, flexGrow = 1 }, {
			ui.label({ text = title, fontSize = tokens.font.body, fontWeight = "medium", color = theme.text(), maxLines = 1 }),
			ui.label({ text = subtitle, fontSize = tokens.font.small, color = theme.muted(), maxLines = 1 }),
		}),
		ui.label({ text = trailing or "", fontSize = tokens.font.small, color = theme.muted(), maxLines = 1 }),
	})
end

-- Aviso con tono: sin tono es neutro; error/warning/info toman el rol semántico.
function M.banner(text: string, tone: string?, actions: { any }?): any
	local color = theme.border()
	local labelColor = theme.muted()
	if tone == "error" then
		color, labelColor = theme.danger(), theme.danger()
	elseif tone == "warning" then
		color, labelColor = theme.warn(), theme.warn()
	elseif tone == "info" then
		color, labelColor = theme.info(), theme.info()
	end
	local nodes: { any } = {
		ui.label({ text = text, fontSize = tokens.font.small, color = labelColor, maxLines = 3, flexGrow = 1 }),
	}
	if actions then
		for _, action in ipairs(compact(actions)) do
			table.insert(nodes, action)
		end
	end
	return ui.row({ gap = tokens.space.sm, align = "center", padding = tokens.space.md, radius = tokens.radius.sm, border = color, borderWidth = 1 }, nodes)
end

-- Catálogo vacío.
function M.emptyState(message: string): any
	return ui.column({ gap = tokens.space.xs, padding = tokens.space.xl, align = "center", justify = "center", flexGrow = 1 }, {
		ui.glyph({ name = "inbox", size = 28, color = theme.dim() }),
		ui.label({ text = message, fontSize = tokens.font.body, color = theme.muted(), textAlign = "center", maxLines = 2 }),
	})
end

-- Fallo del CLI o de la lectura del catálogo.
function M.errorState(message: string): any
	return ui.column({ gap = tokens.space.xs, padding = tokens.space.lg, align = "center", justify = "center", flexGrow = 1 }, {
		ui.glyph({ name = "alert-circle", size = 28, color = theme.danger() }),
		ui.label({ text = message, fontSize = tokens.font.body, color = theme.danger(), textAlign = "center", maxLines = 3 }),
	})
end

-- Espera de `we status` / `wallhaven search`.
function M.loadingState(): any
	return ui.column({ gap = tokens.space.xs, padding = tokens.space.lg, align = "center", justify = "center", flexGrow = 1 }, {
		ui.glyph({ name = "loader", size = 24, color = theme.dim() }),
		ui.label({ text = "…", fontSize = tokens.font.body, color = theme.muted() }),
	})
end

-- Pie de panel: atajos o conteo de items.
function M.footer(text: string): any
	return ui.row({ gap = tokens.space.sm, align = "center", paddingV = tokens.space.xs }, {
		ui.label({ text = text, fontSize = tokens.font.small, color = theme.muted(), maxLines = 1, flexGrow = 1 }),
	})
end

function M.spacer(): any
	return ui.spacer({ flexGrow = 1 })
end

-- Selector de vista: la pestaña activa usa la variante primaria.
function M.tabs(items: { { value: string, label: string } }, active: string, onSelect: (string) -> ()): any
	local buttons: { any } = {}
	for _, item in ipairs(items) do
		table.insert(buttons, ui.button({
			text = item.label,
			variant = if item.value == active then "primary" else "ghost",
			controlSize = "sm",
			onClick = function()
				onSelect(item.value)
			end,
		}))
	end
	return ui.row({ gap = tokens.space.xs, align = "center" }, buttons)
end

-- Miniatura + pie: la celda del carrusel, la tarjeta de la grilla y el
-- resultado de Wallhaven. Sin ruta dibuja el hueco del mismo tamaño para que la
-- tira no salte cuando la miniatura todavía no está decodificada.
function M.imageCard(path: string?, width: number, height: number, label: string): any
	local preview = path and ui.image({ path = path, width = width, height = height, radius = tokens.radius.sm, fit = "cover" })
		or ui.box({ width = width, height = height, radius = tokens.radius.sm, fill = theme.surface() })
	return ui.column({ gap = tokens.space.xs, align = "center", flexGrow = 1 }, {
		preview,
		ui.label({ text = label, fontSize = tokens.font.small, color = theme.muted(), maxWidth = width, maxLines = 1, textAlign = "center" }),
	})
end

-- Paginador de Wallhaven: `page`/`total`, deshabilitado en los extremos.
function M.pager(page: number, total: number, onPrev: () -> (), onNext: () -> ()): any
	return ui.row({ gap = tokens.space.sm, align = "center", justify = "center" }, {
		ui.button({ glyph = "chevron-left", variant = "ghost", enabled = page > 1, onClick = onPrev }),
		ui.label({ text = tostring(page) .. " / " .. tostring(total), fontSize = tokens.font.small, color = theme.muted() }),
		ui.button({ glyph = "chevron-right", variant = "ghost", enabled = page < total, onClick = onNext }),
	})
end

return M
