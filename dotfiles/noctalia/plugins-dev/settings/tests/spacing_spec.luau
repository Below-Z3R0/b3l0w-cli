--!nocheck
-- Spec del design system de espaciado (B5c). Fija la escala de `tokens` y el
-- spacing de las primitivas de `lib/ui.luau`: una pagina no pasa `gap` ni
-- `padding` numerico, pide `kit.toolbar`/`actions`/`field`/`section`/
-- `listRow`/`card`. El complemento de este spec es `scripts/check_spacing.py`,
-- que recorre las paginas de `lib/` (el gate corre en `tests/run.sh`).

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

-- ── 1. la escala ──────────────────────────────────────────────────────────

check("space arranca en none", tokens.space.none == 0)
check("hairline existe para el stack ajustado", tokens.space.hairline == 1)
check("xxs existe para el stack ajustado", tokens.space.xxs == 2)
check("la escala es creciente", (function()
	local valores = { tokens.space.none, tokens.space.hairline, tokens.space.xxs, tokens.space.xs,
		tokens.space.sm, tokens.space.md, tokens.space.lg, tokens.space.xl, tokens.space.xxl }
	for i = 2, #valores do
		if valores[i] <= valores[i - 1] then return false end
	end
	return true
end)())

-- ── 2. gap semantico derivado de space ────────────────────────────────────

check("gap.inline sale de space.xs", tokens.gap.inline == tokens.space.xs)
check("gap.field sale de space.xs", tokens.gap.field == tokens.space.xs)
check("gap.row sale de space.sm", tokens.gap.row == tokens.space.sm)
check("gap.section sale de space.md", tokens.gap.section == tokens.space.md)
check("gap.page sale de space.lg", tokens.gap.page == tokens.space.lg)
check("los gaps no inventan numeros", (function()
	local escala = {}
	for _, valor in pairs(tokens.space) do escala[valor] = true end
	for _, nombre in ipairs({ "inline", "field", "row", "section", "page" }) do
		if not escala[tokens.gap[nombre]] then return false end
	end
	return true
end)())
check("field y row no comparten gap", tokens.gap.field ~= tokens.gap.row)

-- ── 3. toolbar / actions: la fila de trabajo y la fila de botones ─────────

local toolbar = kit.toolbar({ ui.label({ text = "a" }), ui.label({ text = "b" }) })
check("toolbar es una fila", toolbar.__name == "row", toolbar.__name)
check("toolbar usa gap.row", toolbar.props.gap == tokens.gap.row, toolbar.props.gap)
check("toolbar centra a sus hijos", toolbar.props.align == "center")
check("toolbar conserva los hijos", #toolbar.children == 2)

local sized = kit.toolbar({}, { width = 640, height = 20, key = "t:1", paddingH = tokens.space.none })
check("toolbar acepta geometria por props", sized.props.width == 640 and sized.props.height == 20)
check("toolbar conserva el key", sized.props.key == "t:1")
check("props no puede saltar el gap", sized.props.gap == tokens.gap.row)

local actions = kit.actions({ ui.button({ text = "Apply" }), ui.button({ text = "Save" }) })
check("actions es una fila", actions.__name == "row")
check("actions usa gap.inline", actions.props.gap == tokens.gap.inline, actions.props.gap)
check("actions centra a sus hijos", actions.props.align == "center")
check("actions es mas ajustada que toolbar", tokens.gap.inline < tokens.gap.row)

-- ── 4. field / section: formulario y bloque ───────────────────────────────

local field = kit.field(ui.label({ text = "label" }), ui.input({ key = "f" }))
check("field es una columna", field.__name == "column")
check("field usa gap.field", field.props.gap == tokens.gap.field)
check("field apila label y control", #field.children == 2)
check("field estira el control", field.props.align == "stretch")

local section = kit.section("Titulo", { ui.label({ text = "x" }), ui.input({ key = "s" }) })
check("section es una columna", section.__name == "column")
check("section usa gap.section", section.props.gap == tokens.gap.section)
check("section dibuja el titulo", section.children[1].props.text == "Titulo")
check("section suma sus hijos", #section.children == 3)

local bare = kit.section(nil, { ui.label({ text = "x" }) })
check("section sin titulo no agrega label", #bare.children == 1)
check("section sin titulo sigue usando gap.section", bare.props.gap == tokens.gap.section)

-- ── 5. listRow / card: lista y superficie ─────────────────────────────────

local listRow = kit.listRow({ ui.label({ text = "x" }) })
check("listRow es una fila", listRow.__name == "row")
check("listRow usa gap.row", listRow.props.gap == tokens.gap.row)
check("listRow padea a space.md", listRow.props.paddingH == tokens.space.md, listRow.props.paddingH)
check("listRow padea a space.sm", listRow.props.paddingV == tokens.space.sm, listRow.props.paddingV)
check("listRow redondea con tokens", listRow.props.radius == tokens.radius.sm)

local card = kit.card({ ui.label({ text = "x" }) })
check("card es una columna", card.__name == "column")
check("card usa gap.field", card.props.gap == tokens.gap.field)
check("card padea a space.md", card.props.padding == tokens.space.md)
check("card redondea con tokens", card.props.radius == tokens.radius.md)
check("card no lleva color literal", type(card.props.fill) == "string" and string.find(card.props.fill, "#", 1, true) == nil)

-- ── 6. la home no escapa de la escala ─────────────────────────────────────

local homeCard = kit.homeCard({ id = "x", icon = "settings", title = "t", subtitle = "s" }, 240, 64, function() end)
check("la tarjeta de la home arma 3 columnas", #homeCard.children == 3)
check("la home usa space.xxs en el stack de texto", homeCard.children[2].props.gap == tokens.space.xxs,
	homeCard.children[2].props.gap)

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then error("spacing_spec con fallas") end
