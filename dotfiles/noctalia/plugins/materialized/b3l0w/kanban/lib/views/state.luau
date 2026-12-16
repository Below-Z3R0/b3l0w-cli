--!nonstrict
-- Estados de carga/error/auth del panel: mensaje, causa y acción.

local M = {}

function M.build(C: any): any
	local tokens = C.tokens
	local T, S, send = C.tr, C.S, C.send

	local function renderState(fallback: string?): any
		local st = C.status()
		local message = fallback or T("status.loading")
		local glyph = "loader"
		if st.auth == "auth_error" then
			message = T("status.auth_error")
			glyph = "alert-triangle"
		elseif tostring(st.error or "") ~= "" then
			message = tostring(st.error)
			glyph = "alert-triangle"
		end
		local actions = {
			ui.button({
				text = T("panel.refresh"),
				controlSize = tokens.control.sm,
				variant = "outline",
				onClick = function() send({ action = "refresh" }) end,
			}),
			ui.button({
				key = "state-settings",
				text = T("panel.settings"),
				controlSize = tokens.control.sm,
				variant = "ghost",
				onClick = function()
					-- El botón del estado vacío abre el panel de ajustes del
					-- plugin (no el del host: los overrides viven acá).
					S.screen = "settings"
					C.render()
				end,
			}),
			ui.button({
				text = T("panel.pick_repo"),
				controlSize = tokens.control.sm,
				variant = "ghost",
				onClick = function()
					S.screen = "repos"
					C.render()
				end,
			}),
		}
		return ui.column({ height = C.bodyH(), gap = tokens.space.lg, align = "center", justify = "center", padding = tokens.space.xxl }, {
			ui.glyph({ name = glyph, size = tokens.icon.hero, color = "on_surface_variant" }),
			ui.label({ text = message, fontSize = tokens.font.label, color = "on_surface_variant", textAlign = "center", maxLines = 4 }),
			ui.row({ gap = tokens.space.md, align = "center" }, actions),
		})
	end

	return { render = renderState }
end

return M
