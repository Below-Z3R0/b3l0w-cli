--!strict
-- Mini player de YouTube Music.
--
-- Panel attached de 380 × content (max 460): portada, título, scrubber y
-- transporte. No pide datos: lee PLAYER_KEY y publica requests al service.
-- La geometría sale del manifest/panel_size; acá no se fija el tamaño.

local format = require("./lib/format.luau")
local keys = require("./lib/keys.luau")
local nonce = require("./lib/nonce.luau")
local size = require("./lib/panel_size.luau")
local theme = require("./lib/theme.luau")
local tokens = require("./lib/tokens.luau")

local PLAYER_KEY = keys.state.player
local REQUEST_KEY = keys.state.request
local T = noctalia.tr

local SNAP = { player = nil :: any }
local counter = 0
local abierto = false
local seekDraft: number? = nil

local function playerTable(): { [string]: any }
	local cached = SNAP.player
	if type(cached) == "table" then
		return cached
	end
	local value = noctalia.state.get(PLAYER_KEY)
	return type(value) == "table" and value or {}
end

-- El mini no lanza procesos: publica un request y el service hace el trabajo.
local function send(action: string, extra: any?): ()
	counter += 1
	local payload: any = {
		action = action,
	nonce = nonce.next("m", counter),
	}
	if type(extra) == "table" then
		for key, value in pairs(extra) do
			payload[key] = value
		end
	end
	noctalia.state.set(REQUEST_KEY, payload)
end

-- El mismo reloj que el panel y la playerbar: `1:02:03` en pistas largas.
local clock = format.clock

local function build(): any
	local player = playerTable()
	local isPlaying = player.playing == true and player.paused ~= true
	local isLoading = player.starting == true
	local title = tostring(player.title or "")
	local artist = tostring(player.artist or "")
	local duration = tonumber(player.duration) or 0
	local position = math.min(tonumber(player.position) or 0, duration)

	if title == "" then
		title = T("panel.nothing_playing")
		artist = ""
	end

	local cover: any
	local thumbPath = player.thumb_path
	if (type(thumbPath) ~= "string" or thumbPath == "") and type(player.thumb) == "string" then
		thumbPath = player.thumb
	end
	if type(thumbPath) == "string" and thumbPath ~= "" then
		cover = ui.image({ path = thumbPath, width = tokens.layout.miniCover, height = tokens.layout.miniCover, radius = 12, fit = "cover" })
	else
		cover = ui.column({
			width = tokens.layout.miniCover,
			height = tokens.layout.miniCover,
			radius = 12,
			align = "center",
			justify = "center",
			fill = theme.chip(),
		}, {
			ui.glyph({ name = "brand-youtube", size = 64, color = theme.dim() }),
		})
	end

	local seekValue = if seekDraft ~= nil then seekDraft else math.floor(position)

	return ui.column({
		key = "mini-root",
		gap = 12,
		padding = 14,
		align = "stretch",
		width = size.inner("mini"),
	}, {
		ui.row({ key = "mini-head", align = "center", gap = 8 }, {
			ui.glyph({ name = "brand-youtube", size = 18, color = theme.accent() }),
			ui.label({
				text = "YouTube Music",
				fontSize = 12,
				fontWeight = "bold",
				color = theme.text(),
				flexGrow = 1,
			}),
			ui.button({
				key = "btn-expand-full",
				glyph = "maximize",
				controlSize = "sm",
				variant = "ghost",
				onClick = function()
					-- El panel full es otra entry: se abre directamente, no por
					-- el service (que no tiene una acción `expand`).
					noctalia.openPanel(keys.entry("full"))
				end,
			}),
		}),
		ui.row({ key = "mini-cover", align = "center", justify = "center" }, { cover }),
		ui.column({ key = "mini-title-wrap", align = "center", gap = 4 }, {
			ui.label({
				text = title,
				fontSize = 15,
				fontWeight = "bold",
				color = theme.text(),
				maxLines = 1,
				maxWidth = 320,
				textAlign = "center",
			}),
			ui.label({
				text = artist,
				fontSize = 12,
				color = if isPlaying then theme.accent() else theme.muted(),
				maxLines = 1,
				maxWidth = 320,
				textAlign = "center",
			}),
		}),
		ui.column({ key = "mini-scrub-col", gap = 4 }, {
			ui.slider({
				key = "mini-seek-slider",
				min = 0,
				max = math.max(1, duration),
				step = 1,
				value = seekValue,
				controlSize = "sm",
				enabled = (player.playing == true or player.starting == true) and duration > 0,
				onChange = function(value: any)
					seekDraft = tonumber(value)
				end,
				onDragEnd = function(value: any)
					local seconds = tonumber(value) or seekDraft or 0
					seekDraft = nil
					send("seek", { seconds = seconds })
				end,
			}),
			ui.row({ key = "mini-times", align = "center", justify = "space_between" }, {
				ui.label({ text = clock(position), fontSize = 10, color = theme.dim() }),
				ui.label({ text = clock(duration), fontSize = 10, color = theme.dim() }),
			}),
		}),
		ui.row({ key = "mini-controls", align = "center", justify = "center", gap = 10 }, {
			ui.button({
				key = "mini-prev",
				glyph = "player-skip-back",
				controlSize = "sm",
				variant = "ghost",
				onClick = function()
					send("prev")
				end,
			}),
			ui.button({
				key = "mini-play-btn",
				glyph = if isLoading then "loader" else (if isPlaying then "player-pause" else "player-play"),
				variant = "primary",
				controlSize = "lg",
				tooltip = if isPlaying then T("panel.pause") else T("panel.play"),
				onClick = function()
					-- El service decide `pause` o `resume` según el estado; mandar
					-- `stop` reiniciaba la pista.
					send("pause")
				end,
			}),
			ui.button({
				key = "mini-next",
				glyph = "player-skip-forward",
				controlSize = "sm",
				variant = "ghost",
				onClick = function()
					send("next")
				end,
			}),
		}),
	})
end

function render(): ()
	if not abierto then
		return
	end
	panel.render(build())
end

function onOpen(_context: any): ()
	abierto = true
	render()
end

function onClose(): ()
	abierto = false
	SNAP.player = nil
	seekDraft = nil
end

function onKey(_chord: string, _pressed: boolean): ()
	return
end

function onFrameTick(_delta: any): ()
	return
end

noctalia.state.watch(PLAYER_KEY, function(value: any)
	SNAP.player = value
	if not abierto then
		return
	end
	render()
end)
