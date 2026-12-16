-- Spec del service: los fixes de la revisión 2026-12-12 que viven en el
-- orquestador (service.luau) y no en un módulo puro.
--
-- El service se carga con el stub del host (tests/service_stub.luau) y se
-- maneja por el mismo canal que el panel: `noctalia.state.watch("wes_request")`.
-- El stub responde como lo haría `b3l0w we`, así que los fixes se ven en los
-- comandos que llegan al CLI y en el estado que el service publica.
local total = 0
local fallos = 0

local function ok(cond, nombre, detalle)
	total = total + 1
	if cond then
		return
	end
	fallos = fallos + 1
	print(string.format("  FALLO %s %s", nombre, detalle or ""))
end

local function eq(a, b, nombre)
	ok(a == b, nombre, "esperado=" .. tostring(b) .. " obtenido=" .. tostring(a))
end

-- El canal del panel: un request por acción.
local function pedir(req)
	local handler = TEST.watchers["wes_request"]
	ok(type(handler) == "function", "el service escucha los requests")
	if type(handler) == "function" then
		handler(req)
	end
end

-- Los `we apply` que llegaron al CLI, en orden.
local function applies()
	local out = {}
	for _, cmd in ipairs(TEST.cmds) do
		if string.find(cmd, "'apply'", 1, true) then
			out[#out + 1] = cmd
		end
	end
	return out
end

-- La salida de cada `we apply` (el CLI la recibe como `--output`).
local function salidas()
	local out = {}
	for _, cmd in ipairs(applies()) do
		local salida = string.match(cmd, "'%-%-output' '([^']*)'")
		if salida ~= nil then
			out[#out + 1] = salida
		end
	end
	return out
end

-- ── F-review-2: el comodín se relanza en todas las salidas ──────────────
-- El `state.json` del stub tiene `last = { id = "123", output = "*" }`: al
-- arrancar hay que relanzar en TODAS las salidas, no sólo en la última.
local arranque = salidas()
eq(#arranque, 2, "arranque: relanza en todas las salidas")
eq(arranque[1], "eDP-1", "arranque: primera salida")
eq(arranque[2], "HDMI-A-1", "arranque: segunda salida")

-- ── F-review-1: un color sólido no rompe el store ───────────────────────
-- `act_color` dejaba `S.state.last = nil` y `store.copyState` indexaba
-- `state.last.id` sin guarda: toda mutación del store reventaba.
pedir({ action = "apply_color", color = "#ff0000" })
local estado = TEST.writes["wes_store"]
eq(estado.color, "#ff0000", "apply_color guarda el color")
eq(type(estado.last), "table", "apply_color deja last en tabla")
eq(estado.last.id, nil, "apply_color deja last sin id")
-- Con el bug, esta llamada reventaba en copyState.
pedir({ action = "favorite", id = "123" })
eq(TEST.writes["wes_store"].favorites["123"], true, "favorito tras un color sólido no crashea")

-- ── F-review-2: `apply output="*"` persiste el comodín ──────────────────
pedir({ action = "apply", id = "123", output = "*" })
local guardado = TEST.writes["wes_store"].last
eq(guardado.id, "123", "apply '*' guarda el id")
eq(guardado.output, "*", "apply '*' guarda el comodín")
eq(TEST.writes["wes_status"].output, "*", "apply '*' publica la salida comodín")

-- ── F-review-3: la pausa sobrevive a un sondeo sin el campo ─────────────
-- El backend no emite `paused`: si el service lo pisa con false en cada poll,
-- la pausa se apaga sola y no hay forma de reanudar.
TEST.status = {
	ok = true,
	items = { { output = "eDP-1", pid = 4242, id = "123", alive = true, started = 1700000000 } },
}
pedir({ action = "pause" })
eq(TEST.writes["wes_status"].paused, true, "la pausa se publica")
TEST.now = TEST.now + 5000
SERVICE.update()
eq(TEST.writes["wes_status"].paused, true, "la pausa sobrevive a un sondeo sin el campo")
pedir({ action = "resume" })
eq(TEST.writes["wes_status"].paused, false, "reanudar apaga la pausa")

-- ── F-review-7: la ventana de gracia no se poda ─────────────────────────
-- La poda de `S.procs` corría antes de la gracia: un apply recién lanzado
-- perdía su proceso y las opciones no lo relanzaban.
TEST.now = TEST.now + 1000
pedir({ action = "apply", id = "123", output = "eDP-1" })
pedir({ action = "apply", id = "123", output = "HDMI-A-1" })
-- El backend todavía no reporta eDP-1: el apply es asíncrono.
TEST.status = {
	ok = true,
	items = { { output = "HDMI-A-1", pid = 4243, id = "123", alive = true, started = 1700000100 } },
}
TEST.now = TEST.now + 1000
SERVICE.update()
local antes = #applies()
pedir({ action = "set_options", engine = { fps = 30 } })
eq(#applies() - antes, 2, "dentro de la gracia las opciones relanzan las dos salidas")

-- ── F-review-9: el compat del item anterior no queda pegado ─────────────
-- Si el backend no pudo resolver el índice (no vino `compat`), el compat
-- que estaba en pantalla era de otro item y no puede quedar pegado.
TEST.status = {
	ok = true,
	items = {
		{
			output = "eDP-1",
			pid = 4242,
			id = "123",
			alive = true,
			started = 1700000200,
			compat = { state = "partial", video = "/tmp/123.mp4" },
		},
	},
}
TEST.now = TEST.now + 5000
SERVICE.update()
eq(TEST.writes["wes_status"].compat.state, "partial", "el compat del item en pantalla se publica")
TEST.status = {
	ok = true,
	items = { { output = "eDP-1", pid = 4244, id = "456", alive = true, started = 1700000300 } },
}
TEST.now = TEST.now + 5000
SERVICE.update()
eq(TEST.writes["wes_status"].compat.state, "unknown", "el compat del item anterior no queda pegado")

-- ── Carrusel 2.0: el arco se persiste y se recorta ─────────────────────
pedir({ action = "set_view", carousel = { slots = 9, falloff = 40, min_scale = 30, lift = 70 } })
local vista = TEST.writes["wes_store"].view.carousel
eq(vista.slots, 9, "set_view guarda los slots")
eq(vista.falloff, 40, "set_view guarda la caída")
eq(vista.min_scale, 30, "set_view guarda el piso de encogimiento")
eq(vista.lift, 70, "set_view guarda el lift")
pedir({ action = "set_view", carousel = { slots = 4 } })
eq(TEST.writes["wes_store"].view.carousel.slots, 5, "set_view normaliza los slots a impar")
pedir({ action = "set_view", carousel = { falloff = 500, min_scale = 5, lift = -2 } })
local recortado = TEST.writes["wes_store"].view.carousel
eq(recortado.falloff, 100, "set_view recorta la caída al tope")
eq(recortado.min_scale, 20, "set_view recorta el piso al mínimo")
eq(recortado.lift, 0, "set_view recorta el lift a 0")

print(string.format("  %d/%d checks OK", total - fallos, total))
if fallos > 0 then
	error(string.format("%d fallos", fallos))
end
