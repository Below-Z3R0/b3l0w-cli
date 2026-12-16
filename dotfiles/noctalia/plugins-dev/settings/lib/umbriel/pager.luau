--!strict
-- Paginacion por alto (P8f): helpers puros compartidos por listas y pickers.
--
-- El host no recorta `ui.scroll` ni dibuja barra: una lista larga se dibuja
-- sobre el pie. Las paginas se arman midiendo el alto disponible y cada fila
-- (y encabezado de grupo si hay) para que entradas, salidas y cancelaciones
-- queden siempre dentro del contenedor. `M.row` dibuja el paginador
-- `< n / m >` con los mismos tokens que el resto de las pantallas.

local M = {}

-- Agrupa `entries` en paginas por alto. Cada pagina ocupa a lo sumo
-- `available`: la primera fila no se descarta nunca (pagina de una sola fila
-- cuando el alto es minimo) y un encabezado de grupo (`kind == "group"`) no
-- queda solo al pie: exige lugar para la fila que lo sigue.
function M.paginateRows(entries: { any }, available: number, groupH: number, rowH: number, gap: number): { any }
	local pages: { any } = {}
	local current: { any } = {}
	local used = 0
	local index = 1
	local function heightOf(entry: any): number
		if entry.kind == "group" then return groupH end
		return rowH
	end
	while index <= #entries do
		local entry = entries[index]
		local height = heightOf(entry)
		local need = height + (if #current > 0 then gap else 0)
		if entry.kind == "group" and index < #entries then
			need += heightOf(entries[index + 1]) + gap
		end
		if #current > 0 and used + need > available then
			table.insert(pages, current)
			current = {}
			used = 0
		else
			if #current > 0 then used += gap end
			used += height
			table.insert(current, entry)
			index += 1
		end
	end
	if #current > 0 then table.insert(pages, current) end
	if #pages == 0 then table.insert(pages, {}) end
	return pages
end

-- Rangos de pagina por alto sobre filas planas con subgrupos opcionales:
-- cada fila ocupa `rowStride` y un subgrupo nuevo suma `headStride`.
-- Devuelve `{ { first, last }, ... }` con al menos una pagina.
function M.pagesOf(rows: { any }, available: number, rowStride: number, headStride: number, groupOf: (any) -> string): { any }
	local ranges: { any } = {}
	local total = #rows
	if total == 0 then
		table.insert(ranges, { first = 1, last = 0 })
		return ranges
	end
	local index = 1
	while index <= total do
		local first = index
		local last = index - 1
		local used = 0
		local currentGroup: string? = nil
		while index <= total do
			local group = groupOf(rows[index])
			local add = rowStride
			if group ~= "" and group ~= currentGroup then add += headStride end
			if last >= first and used + add > available then break end
			used += add
			if group ~= "" then currentGroup = group end
			last = index
			index += 1
		end
		table.insert(ranges, { first = first, last = last })
	end
	return ranges
end

-- Alto aproximado de un nodo (secciones con filas) para paginar cuerpos.
function M.nodeHeight(node: any, tokens: any): number
	if type(node) ~= "table" then return 0 end
	local props = node.props or {}
	if type(props.height) == "number" then return props.height end
	local name = node.__name
	if name == "label" then return (props.fontSize or tokens.font.small) + tokens.space.xs end
	local children = node.children or {}
	if name == "column" or name == "row" then
		local gap = props.gap or tokens.gap.section
		local total = 0
		local maxChild = 0
		for index, child in ipairs(children) do
			local h = M.nodeHeight(child, tokens)
			if name == "column" then
				if index > 1 then total += gap end
				total += h
			elseif h > maxChild then
				maxChild = h
			end
		end
		local height = if name == "column" then total else maxChild
		if props.padding ~= nil then height += props.padding * 2 end
		if height < tokens.font.small then height = tokens.font.small end
		return height
	end
	return tokens.audio.rowH
end

-- Reparte nodos de primer nivel en paginas por alto disponible.
function M.splitBlocks(children: { any }, available: number, gap: number, heightOf: (any) -> number): { any }
	local pages: { any } = {}
	local current: { any } = {}
	local used = 0
	for _, child in ipairs(children) do
		local h = heightOf(child)
		local need = h + (if #current > 0 then gap else 0)
		if #current > 0 and used + need > available then
			table.insert(pages, current)
			current = {}
			used = 0
			need = h
		end
		if #current > 0 then used += gap end
		used += h
		table.insert(current, child)
	end
	if #current > 0 then table.insert(pages, current) end
	if #pages == 0 then table.insert(pages, {}) end
	return pages
end

-- Numero de pagina (1-based) que contiene la fila `index` de la lista original.
function M.pageOfRange(ranges: { any }, index: number): number
	for page, range in ipairs(ranges) do
		if index >= range.first and index <= range.last then return page end
	end
	return 1
end

function M.clamp(page: any, total: number): number
	local number = tonumber(page) or 1
	local pages = tonumber(total) or 1
	if pages < 1 then pages = 1 end
	if number < 1 then number = 1 end
	if number > pages then number = pages end
	return number
end

-- Paginador `< n / m >` con botones habilitados solo si hay pagina a ese lado.
-- `o` lleva: tokens, theme, tr, width, height, page, pages, onPage,
-- prevKey, nextKey, labelKey, prevTooltip, nextTooltip, pagerKey y opcional
-- labelNodeKey, gap, y opcional keyPrefix (para claves legibles).
function M.row(o: any): any
	local tokens = o.tokens
	local theme = o.theme
	local tr = o.tr
	local page = tonumber(o.page) or 1
	local pages = tonumber(o.pages) or 1
	if pages < 1 then pages = 1 end
	if page < 1 then page = 1 end
	if page > pages then page = pages end
	local prefix = tostring(o.keyPrefix or "pager")
	local gap = o.gap or tokens.space.sm
	return ui.row({
		key = o.pagerKey or (prefix .. ":pager"),
		width = o.width,
		height = o.height,
		align = "center",
		justify = "space_between",
		gap = gap,
	}, {
		ui.button({
			key = o.prevKey or (prefix .. ":page:prev"),
			glyph = "chevron-left",
			controlSize = "sm",
			variant = "ghost",
			enabled = page > 1,
			tooltip = tr(o.prevTooltip or "umbriel.page.prev"),
			onClick = function()
				if page > 1 and type(o.onPage) == "function" then o.onPage(page - 1) end
			end,
		}),
		ui.label({
			key = o.labelNodeKey or (prefix .. ":page:label"),
			text = tr(o.labelKey or "umbriel.page.label", { page = tostring(page), pages = tostring(pages) }),
			fontSize = tokens.font.micro,
			color = theme.muted(),
			maxLines = 1,
		}),
		ui.button({
			key = o.nextKey or (prefix .. ":page:next"),
			glyph = "chevron-right",
			controlSize = "sm",
			variant = "ghost",
			enabled = page < pages,
			tooltip = tr(o.nextTooltip or "umbriel.page.next"),
			onClick = function()
				if page < pages and type(o.onPage) == "function" then o.onPage(page + 1) end
			end,
		}),
	})
end

return M
