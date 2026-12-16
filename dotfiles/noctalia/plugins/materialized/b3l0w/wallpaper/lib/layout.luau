--!strict
-- Helpers de layout. El host mide; acá sólo se piden relaciones.
--
-- Las vistas de F3 no arman `ui.column`/`ui.row` a mano: piden `layout.page`,
-- `layout.row` o `layout.fixed` y así el padding y los gaps salen de `tokens`.

local tokens = require("./tokens.luau")

local M = {}

-- Merge superficial: `b` pisa `a`; lo que no es tabla se ignora.
function M.merge(a: any, b: any): any
	local out: any = {}
	for _, source in ipairs({ a or {}, b or {} }) do
		if type(source) == "table" then
			for key, value in pairs(source) do
				out[key] = value
			end
		end
	end
	return out
end

-- Raíz de panel: no declara width ni fill, porque el host dibuja la superficie
-- (y respeta la transparencia del usuario); sólo agrega el padding del cromo.
function M.page(props: any, children: { any }): any
	return ui.column(
		M.merge({ gap = tokens.layout.gap, padding = tokens.layout.panelPadding, align = "stretch", flexGrow = 1 }, props),
		children
	)
end

-- Columna de ancho exacto: el flex hijo reserva el ancho, un `ui.label` no.
function M.fixed(width: number, props: any, children: { any }): any
	return ui.column(M.merge({ width = width, align = "stretch", gap = 0 }, props), children)
end

-- Fila de controles con el gap corto por default.
function M.row(props: any, children: { any }): any
	return ui.row(M.merge({ gap = tokens.space.sm, align = "center" }, props), children)
end

-- Ojo: `ui.scroll` recibe (props, children); este helper recibe (children, opts).
function M.scroll(children: { any }, opts: any): any
	return ui.scroll(M.merge({ align = "stretch", gap = tokens.space.xs }, opts), children)
end

function M.spacer(): any
	return ui.spacer({ flexGrow = 1 })
end

return M
