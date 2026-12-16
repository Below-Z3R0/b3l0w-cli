--!nonstrict
-- Propiedades del proyecto de un wallpaper (`project.json`). Se editan como
-- texto: Enter guarda y relanza; vacío borra la propiedad y vuelve al valor del
-- proyecto. La escritura va al service con `set_property`/`clear_properties`.

local M = {}

local function spec_value(spec: any): (string, string)
	-- Cada propiedad es { type, value, text, order }: el valor por defecto es
	-- `value` y el nombre legible sale de `text`.
	if type(spec) == "table" then
		local label = tostring(spec.text or "")
		label = string.gsub(label, "^ui_browse_properties_", "")
		if label == "" then
			label = nil
		end
		return tostring(spec.value or ""), label
	end
	return tostring(spec or ""), nil
end

function M.card(ctx: any, item: any): any?
	if type(item) ~= "table" or type(item.props) ~= "table" or next(item.props) == nil then
		return nil
	end
	local saved = (type(ctx.store.properties) == "table" and ctx.store.properties[item.id]) or {}
	local names: { string } = {}
	for name in pairs(item.props) do
		names[#names + 1] = tostring(name)
	end
	table.sort(names)

	local rows: { any } = {}
	for _, name in ipairs(names) do
		local default_text, label = spec_value(item.props[name])
		local stored = saved[name]
		rows[#rows + 1] = ui.row({ align = "center", gap = ctx.tokens.space.sm }, {
			ui.label({
				text = label or name,
				fontSize = ctx.tokens.font.small,
				color = ctx.theme.text(),
				flexGrow = 1,
				maxLines = 1,
			}),
			ui.input({
				key = "prop-" .. name,
				value = if stored ~= nil then tostring(stored) else "",
				placeholder = default_text,
				controlSize = "sm",
				width = 150,
				onSubmit = function(value: any)
					ctx.send({ action = "set_property", id = item.id, name = name, value = tostring(value or "") })
					ctx.render()
				end,
			}),
		})
	end
	rows[#rows + 1] = ui.row({ align = "center", gap = ctx.tokens.space.sm }, {
		ui.label({
			text = ctx.tr("panel.props_hint"),
			fontSize = ctx.tokens.font.micro,
			color = ctx.theme.muted(),
			flexGrow = 1,
			maxLines = 2,
		}),
		ui.button({
			text = ctx.tr("panel.props_clear"),
			variant = "ghost",
			controlSize = "sm",
			onClick = function()
				ctx.send({ action = "clear_properties", id = item.id })
				ctx.render()
			end,
		}),
	})
	return ctx.kit.section(ctx.tr("panel.props_title"), rows)
end

return M
