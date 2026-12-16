--!strict
-- Kit mínimo del panel: estados (carga/error/vacío) y botón de cierre.
--
-- Ninguna función lee estado global: todo entra por props explícitas. El
-- color sale de theme, que es la paleta del shell, no el estado del plugin.

local theme = require("./theme.luau")
local tokens = require("./tokens.luau")

local M = {}

-- El botón de cerrar: si el shell lo apagó, no se dibuja.
--
-- `getSetting` puede no existir (API vieja) o romper dentro: un ajuste
-- ausente vale como el default (botón visible), nunca tumba el render.
function M.closeAction(tooltip: string?): any
	local visible = true
	local ok, value = pcall(function()
		return noctalia.getSetting("shell.show_close_buttons")
	end)
	if ok and value == false then
		visible = false
	end
	if not visible then
		return nil
	end
	return ui.button({
		glyph = "close",
		variant = "ghost",
		tooltip = tooltip or "",
		onClick = function()
			if panel and panel.close then
				panel.close()
			end
		end,
	})
end

-- El vacío: glifo y mensaje.
function M.emptyState(message: string, props: any?): any
	local p = props or {}
	return ui.column({ gap = tokens.space.xs, padding = p.padding or tokens.space.xl, align = "center", justify = "center", flexGrow = 1 }, {
		ui.glyph({ name = p.glyph or "music", size = p.size or 28, color = theme.dim() }),
		ui.label({ text = message, fontSize = tokens.font.body, color = theme.muted(), textAlign = "center", maxLines = 3 }),
	})
end

-- El error: como el vacío, pero con el color de error.
function M.errorState(message: string, props: any?): any
	local p = props or {}
	return ui.column({ gap = tokens.space.xs, padding = p.padding or tokens.space.lg, align = "center", justify = "center", flexGrow = 1 }, {
		ui.glyph({ name = p.glyph or "alert-circle", size = p.size or 28, color = theme.danger() }),
		ui.label({ text = message, fontSize = tokens.font.body, color = theme.danger(), textAlign = "center", maxLines = 3 }),
	})
end

-- La carga: glifo de loader.
function M.loadingState(props: any?): any
	local p = props or {}
	return ui.column({ gap = tokens.space.xs, padding = p.padding or tokens.space.lg, align = "center", justify = "center", flexGrow = 1 }, {
		ui.glyph({ name = "loader", size = p.size or 24, color = theme.dim() }),
		ui.label({ text = p.text or "…", fontSize = tokens.font.body, color = theme.muted() }),
	})
end

return M
