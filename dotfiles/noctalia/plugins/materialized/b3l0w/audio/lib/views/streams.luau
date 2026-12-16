--!nonstrict
-- La vista de STREAMS: lo que está sonando ahora, con su volumen y el
-- selector de salida.
--
-- No hay streams de grabación: el service no los publica.

local M = {}

-- La card de un stream: la aplicación, dónde suena, su volumen y a qué
-- salida se puede mover.
local function streamCard(ctx: any, stream: any, index: number, sinks: any): any
	local tokens = ctx.tokens
	local theme = ctx.theme
	local draftKey = "s:" .. tostring(stream.id)
	local draft = ctx.draft[draftKey]
	local shown = if draft ~= nil then draft else (tonumber(stream.volume) or 0)

	local options: { string } = {}
	local selected = 0
	local where = "?"
	for position, sink in ipairs(sinks) do
		table.insert(options, tostring(sink.description or sink.name))
		if sink.index == stream.sink then
			selected = position - 1
			where = tostring(sink.description or sink.name)
		end
	end

	return ui.column({
		key = "stream-" .. tostring(stream.id),
		align = "stretch",
		gap = tokens.space.xs,
		padding = ctx.densityPad,
		fill = theme.alpha("surface_container", 0.35),
		radius = tokens.radius.md,
		opacity = ctx.fade(index),
	}, {
		ui.row({ gap = tokens.space.sm, align = "center" }, {
			ui.glyph({
				name = if stream.muted == true then "volume-x" else "music",
				size = tokens.icon.sm,
				color = theme.dim(),
			}),
			ui.column({ gap = 1, flexGrow = 1 }, {
				ui.label({
					text = tostring(stream.app),
					fontSize = tokens.font.label,
					fontWeight = "bold",
					color = theme.text(),
					maxLines = 1,
					flexGrow = 1,
				}),
				ui.label({ text = where, fontSize = tokens.font.micro, color = theme.dim(), maxLines = 1, flexGrow = 1 }),
			}),
			ui.label({
				text = tostring(math.floor(shown + 0.5)) .. "%",
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxLines = 1,
			}),
			ui.select({
				key = "stream-sink-" .. tostring(stream.id),
				options = options,
				selectedIndex = selected,
				width = math.floor(ctx.width * 0.22),
				enabled = #sinks > 1,
				onChange = function(next: any)
					local position = (math.floor(tonumber(next) or 0)) + 1
					local sink = sinks[position]
					if sink == nil then
						return
					end
					ctx.send("move_stream", { stream = stream.id, sink = sink.name })
				end,
			}),
		}),
		ui.slider({
			key = "stream-vol-" .. tostring(stream.id),
			min = 0,
			max = 1.5,
			step = 0.01,
			value = math.min(1.5, (tonumber(stream.volume) or 0) / 100),
			flexGrow = 1,
			onChange = function(next: any)
				ctx.draft[draftKey] = math.floor((tonumber(next) or 0) * 100 + 0.5)
			end,
			onDragEnd = function()
				local target = ctx.draft[draftKey]
				ctx.draft[draftKey] = nil
				if target == nil then
					return
				end
				ctx.send("set_stream_volume", { stream = stream.id, value = target })
			end,
		}),
	})
end

-- La vista: una card por stream.
function M.build(ctx: any): { nodes: { any }, height: number }
	local streams = ctx.data.streams or {}
	local sinks = ctx.data.sinks or {}
	if #streams == 0 then
		return {
			nodes = {
				ctx.ui.emptyState(ctx.tr("panel.no_streams")),
				ui.label({
					text = ctx.tr("panel.no_streams_hint"),
					fontSize = ctx.tokens.font.small,
					color = ctx.theme.dim(),
					textAlign = "center",
					maxLines = 2,
				}),
			},
			height = ctx.emptyHeight,
		}
	end

	local nodes: { any } = {}
	local height = 0
	for index, stream in ipairs(streams) do
		table.insert(nodes, streamCard(ctx, stream, index, sinks))
		height = height + ctx.size.cardHeight({ density = ctx.density }) + ctx.gap
	end
	return { nodes = nodes, height = height }
end

return M
