--!nocheck
-- Spec del paginador comun (P8f): pages por alto sin encabezados huerfanos,
-- rangos con subgrupos, clamp y fila `< n / m >` con botones habilitados.

local ok = 0
local fallas = 0

local function check(nombre, cond, detalle)
	if cond then
		ok += 1
		return
	end
	fallas += 1
	print("FALLA: " .. nombre .. (detalle ~= nil and (" — " .. tostring(detalle)) or ""))
end

local function walk(node, visit)
	if type(node) ~= "table" then return end
	visit(node)
	for _, child in ipairs(node.children or {}) do walk(child, visit) end
end

local function nodesWhere(pred)
	local out = {}
	walk(captured.tree, function(node)
		if pred(node) then table.insert(out, node) end
	end)
	return out
end

local function sumHeights(page, groupH, rowH, gap)
	local used = 0
	for index, entry in ipairs(page) do
		used += (if entry.kind == "group" then groupH else rowH)
		if index > 1 then used += gap end
	end
	return used
end

-- ── paginateRows: reparte, no deja encabezado solo y cada pagina entra ──────

local entries = {
	{ kind = "group", name = "g1" },
	{ kind = "row", index = 1 },
	{ kind = "row", index = 2 },
	{ kind = "group", name = "g2" },
	{ kind = "row", index = 3 },
	{ kind = "row", index = 4 },
	{ kind = "row", index = 5 },
}
local pages = pager.paginateRows(entries, 80, 22, 26, 4)
check("paginateRows arma mas de una pagina", #pages > 1, #pages)
local seen = 0
local fits = true
for _, page in ipairs(pages) do
	if sumHeights(page, 22, 26, 4) > 80 then fits = false end
	local last = page[#page]
	check("ninguna pagina termina en encabezado de grupo", last == nil or last.kind ~= "group")
	for _, entry in ipairs(page) do
		if entry.kind == "row" then seen += 1 end
	end
end
check("cada pagina entra en el alto disponible", fits)
check("todas las filas estan en alguna pagina", seen == 5, seen)
local empty = pager.paginateRows({}, 80, 22, 26, 4)
check("lista vacia da una pagina vacia", #empty == 1 and #empty[1] == 0)

-- ── pagesOf: rangos con subgrupo ────────────────────────────────────────────

local rows = {}
for i = 1, 10 do rows[i] = { group = if i <= 5 then "a" else "b", i = i } end
local ranges = pager.pagesOf(rows, 100, 28, 22, function(row) return row.group end)
local total = 0
for _, range in ipairs(ranges) do
	total += range.last - range.first + 1
end
check("pagesOf cubre todas las filas", total == 10, total)
check("pageOfRange ubica la fila en su pagina", pager.pageOfRange(ranges, 1) == 1 and pager.pageOfRange(ranges, 10) == #ranges)
check("pagesOf vacio da un rango vacio", (function()
	local r = pager.pagesOf({}, 100, 28, 22, function() return "" end)
	return #r == 1 and r[1].first == 1 and r[1].last == 0
end)())
check("pagesOf reparte con alto chico", #pager.pagesOf(rows, 30, 28, 22, function(row) return row.group end) > 1)

-- ── clamp ───────────────────────────────────────────────────────────────────

check("clamp acota abajo y arriba", pager.clamp(0, 4) == 1 and pager.clamp(9, 4) == 4 and pager.clamp(2, 4) == 2)
check("clamp con nil o total 0 da 1", pager.clamp(nil, 0) == 1 and pager.clamp("x", -1) == 1)

-- ── fila del paginador ──────────────────────────────────────────────────────

local calls = {}
local node = pager.row({
	tokens = tokens,
	theme = theme,
	tr = function(key, args)
		local text = tostring(key)
		if type(args) == "table" then
			for name, value in pairs(args) do
				text = string.gsub(text, "{" .. name .. "}", tostring(value))
			end
		end
		return text
	end,
	width = 320,
	height = 28,
	page = 2,
	pages = 4,
	keyPrefix = "t",
	onPage = function(pageNumber) table.insert(calls, pageNumber) end,
})
captured.tree = node
local prev = nodesWhere(function(n) return n.props and n.props.key == "t:page:prev" end)[1]
local next = nodesWhere(function(n) return n.props and n.props.key == "t:page:next" end)[1]
local label = nodesWhere(function(n) return n.props and n.props.key == "t:page:label" end)[1]
check("pager dibuja etiqueta n / m", label ~= nil and label.props.text == "umbriel.page.label", label and label.props.text)
check("pager habilita ambos botones en pagina intermedia", prev.props.enabled == true and next.props.enabled == true)
prev.props.onClick()
next.props.onClick()
check("pager llama onPage con pagina anterior y siguiente", #calls == 2 and calls[1] == 1 and calls[2] == 3, table.concat(calls, ","))
local first = pager.row({
	tokens = tokens, theme = theme, tr = function(k) return k end,
	width = 320, height = 28, page = 1, pages = 1, keyPrefix = "t",
})
captured.tree = first
local fp = nodesWhere(function(n) return n.props and n.props.key == "t:page:prev" end)[1]
local fn = nodesWhere(function(n) return n.props and n.props.key == "t:page:next" end)[1]
check("pager de una pagina deshabilita anterior y siguiente", fp.props.enabled ~= true and fn.props.enabled ~= true)

-- P8g: splitBlocks y nodeHeight para paginar cuerpos por secciones.
local blocks = { { __name = "label", props = { fontSize = 12 }, children = {} }, { __name = "column", props = { height = 40 }, children = {} }, { __name = "column", props = { height = 40 }, children = {} } }
local blockPages = pager.splitBlocks(blocks, 70, 10, function(node) return pager.nodeHeight(node, tokens) end)
check("splitBlocks reparte por alto disponible", #blockPages == 2 and #blockPages[1] == 2 and #blockPages[2] == 1, #blockPages)
check("nodeHeight usa el alto explicito", pager.nodeHeight({ __name = "column", props = { height = 40 }, children = {} }, tokens) == 40)

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
