--!nonstrict
-- Pantalla de creación de issue.

local M = {}

function M.build(C: any): any
	local tokens = C.tokens
	local size = C.panelSize
	local T, S, render, send = C.tr, C.S, C.render, C.send

	local function renderCreate(): any
		local form = S.form
		local st = C.status()
		local inner = size.innerWidth(S.mode)
		local busy = st.busy == true and tostring(st.phase or "") == "create"
		local error = if tostring(st.phase or "") == "create" then tostring(st.error or "") else ""
		local children = {
			ui.row({ height = 32, gap = tokens.space.lg, align = "center" }, {
				ui.button({
					glyph = "arrow-left",
					controlSize = tokens.control.sm,
					variant = "ghost",
					tooltip = T("panel.board"),
					onClick = function()
						S.screen = "board"
						render()
					end,
				}),
				ui.label({ text = T("panel.create_title"), fontSize = tokens.font.title, fontWeight = "semibold" }),
				ui.spacer({ flexGrow = 1 }),
				ui.label({
					text = T("panel.create_repo", { repo = tostring(C.status().repo or "") }),
					fontSize = tokens.font.small,
					color = "on_surface_variant",
					maxLines = 1,
				}),
			}),
			ui.input({
				key = "create-title",
				value = form.title,
				placeholder = T("panel.create_issue_title"),
				controlSize = tokens.control.sm,
				width = inner - 8,
				onChange = function(value: any)
					form.title = tostring(value or "")
					render()
				end,
			}),
			ui.input({
				key = "create-body",
				value = form.body,
				placeholder = T("panel.create_issue_body"),
				multiline = true,
				height = tokens.form.BODY_H,
				width = inner - 8,
				onChange = function(value: any)
					form.body = tostring(value or "")
				end,
			}),
			ui.input({
				key = "create-labels",
				value = form.labels or tokens.cfg("create_default_labels", ""),
				placeholder = T("panel.create_labels_hint"),
				controlSize = tokens.control.sm,
				width = inner - 8,
				onChange = function(value: any)
					form.labels = tostring(value or "")
				end,
			}),
		}
		if busy then
			children[#children + 1] = ui.row({ gap = tokens.space.sm, align = "center" }, {
				ui.glyph({ name = "loader", size = tokens.icon.sm, color = "primary" }),
				ui.label({ text = T("panel.refreshing"), fontSize = tokens.font.small, color = "primary" }),
			})
		end
		local banner = C.ui.errorBanner(error)
		if banner ~= nil then
			children[#children + 1] = banner
		end
		children[#children + 1] = ui.row({ gap = tokens.space.lg, align = "center" }, {
			ui.button({
				key = "create-submit",
				text = T("panel.create_submit"),
				variant = "primary",
				controlSize = tokens.control.sm,
				enabled = tostring(form.title or "") ~= "" and not busy,
				onClick = function()
					send({
						action = "create",
						title = tostring(form.title or ""),
						body = tostring(form.body or ""),
						labels = tostring(form.labels or ""),
					})
				end,
			}),
			ui.label({ text = T("panel.create_hint"), fontSize = tokens.font.small, color = "on_surface_variant", maxLines = 2 }),
		})
		return ui.column({ height = C.bodyH(), align = "stretch", gap = tokens.space.lg, padding = tokens.space.xs }, children)
	end

	return { render = renderCreate }
end

return M
