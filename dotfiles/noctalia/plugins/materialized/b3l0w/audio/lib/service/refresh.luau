--!nonstrict
-- Disparadores del refresco: `pactl subscribe` con debounce de pared, el tick
-- de `update()` y la suscripción al stream de eventos.
--
-- B02: el debounce usa `noctalia.nowMs()`. El reloj de CPU del intérprete no
-- sirve: dos llamadas seguidas dan el mismo número y el vencimiento no sigue al
-- reloj de pared, así que el refresco podía no llegar nunca (o llegar de golpe
-- cuando el script consumía CPU).

local DEBOUNCE_MS = 350
local DEFAULT_REFRESH_SECONDS = 5

local M = {}

-- `pactl subscribe` avisa de cada cambio real (tecla de volumen, otro cliente,
-- un dispositivo que aparece). Se debounce porque un solo cambio de sink emite
-- varias líneas seguidas y cada una sería una vuelta de shell.
function M.onEvent(ctx: any, line: any): ()
	local event = ctx.dom.parse_event(line)
	if event == nil then
		return
	end
	if event.facility == "sink" or event.facility == "source" or event.facility == "sink-input"
		or event.facility == "card" or event.facility == "server" then
		ctx.S.pendingRefreshAt = ctx.nowMs() + DEBOUNCE_MS
	end
end

function M.subscribe(ctx: any): ()
	if not ctx.has("pactl") then
		return
	end
	local ok = ctx.runStream("pactl subscribe 2>/dev/null", function(line: any)
		M.onEvent(ctx, line)
	end)
	ctx.S.subscribed = ok == true
	ctx.log("pactl subscribe: " .. tostring(ctx.S.subscribed))
end

-- El tick del host (1/s): vence el debounce o, si no, refresca cada
-- `refresh_seconds`. Nunca pisa un refresco en curso.
function M.update(ctx: any): ()
	local S = ctx.S
	if S.busy then
		return
	end

	local seconds = ctx.settingNumber("refresh_seconds", DEFAULT_REFRESH_SECONDS, 2, 120)

	if S.pendingRefreshAt ~= nil and ctx.nowMs() >= S.pendingRefreshAt then
		S.pendingRefreshAt = nil
		ctx.refresh(ctx.save)
		return
	end

	if ctx.now() - S.lastRefreshAt >= seconds then
		ctx.refresh(ctx.save)
	end
end

return M
