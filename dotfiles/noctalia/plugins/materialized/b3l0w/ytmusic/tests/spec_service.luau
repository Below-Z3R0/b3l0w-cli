--!nocheck
-- Spec del service de b3l0w/ytmusic: requests -> estado publicado.
--
-- El runner inlina host_stub + lib/service/* + service.luau con un `cli`
-- falso (este archivo): los módulos de `lib/service` pierden su `require`
-- del CLI y leen este global, así que acá se registran los argv y se decide
-- la respuesta por comando.
--
-- Lo que se afirma son contratos, no implementación: argv exactos, claves
-- publicadas, dedupe por nonce y acción desconocida.

local checks = 0

local function eq(actual, esperado, etiqueta)
	checks += 1
	if actual ~= esperado then
		error(etiqueta .. ": esperaba " .. tostring(esperado) .. ", obtuve " .. tostring(actual))
	end
end

local function eqLista(actual, esperado, etiqueta)
	checks += 1
	if type(actual) ~= "table" then
		error(etiqueta .. ": esperaba una tabla, obtuve " .. tostring(actual))
	end
	if #actual ~= #esperado then
		error(
			etiqueta
				.. ": esperaba "
				.. tostring(#esperado)
				.. " elementos, obtuve "
				.. tostring(#actual)
		)
	end
	for i, valor in ipairs(esperado) do
		if actual[i] ~= valor then
			error(
				etiqueta
					.. " ["
					.. tostring(i)
					.. "]: esperaba "
					.. tostring(valor)
					.. ", obtuve "
					.. tostring(actual[i])
			)
		end
	end
end

-- ── cli falso ────────────────────────────────────────────────────────
-- Mismo contrato que lib/cli.luau: cb(valor, err), uno de los dos nil.
-- `CLI.responses[comando]` es el payload; si es un string, es el error.

CLI = {
	calls = {},
	responses = {},
	pending = {},
	defer = false,
}

function CLI.reset()
	CLI.calls = {}
	CLI.responses = {}
	CLI.pending = {}
	CLI.defer = false
end

function CLI.count(comando)
	local total = 0
	for _, call in ipairs(CLI.calls) do
		if call.args[1] == comando then
			total += 1
		end
	end
	return total
end

function CLI.args(indice)
	local call = CLI.calls[indice or (#CLI.calls)]
	return call and call.args or {}
end

-- Entrega las respuestas en diferido: el CLI real es asíncrono y el spec
-- necesita poder observar el estado `busy` entre la llamada y la respuesta.
function CLI.flush()
	local pendientes = CLI.pending
	CLI.pending = {}
	for _, pendiente in ipairs(pendientes) do
		pendiente.cb(pendiente.respuesta, nil)
	end
end

cli = {
	json = function(ext, args, cb)
		table.insert(CLI.calls, { ext = ext, args = args })
		local comando = args[1] or ""
		local respuesta = CLI.responses[comando]
		local valor: any = nil
		local error_ = "sin respuesta para " .. comando
		if respuesta ~= nil then
			if type(respuesta) == "string" then
				error_ = respuesta
			else
				valor = respuesta
				error_ = nil
			end
		end
		if CLI.defer then
			table.insert(CLI.pending, { cb = cb, respuesta = valor })
			return
		end
		cb(valor, error_)
	end,
}

-- ── contrato ─────────────────────────────────────────────────────────

local DATA_DIR = "/tmp/noctalia-host-stub"
local THUMBS_DIR = "/tmp/noctalia-host-stub/thumbs"

-- home: los args exactos del feed y el conteo publicado.
CLI.reset()
CLI.responses.home = {
	title = "Inicio",
	items = { { videoId = "v1", title = "Primera" } },
	continuation = "",
}
feeds.fetch("home")
eqLista(
	CLI.args(1),
	{ "home", "--json", "--data-dir", DATA_DIR, "--thumbs", THUMBS_DIR, "--limit", "24" },
	"home: argv"
)
eq(VALUES[keys.state.home].items[1].videoId, "v1", "home: item publicado")
eq(VALUES[keys.state.status].homeCount, 1, "home: homeCount")
eq(VALUES[keys.state.status].busy, false, "home: vuelve a idle")
eq(
	LOGS[#LOGS],
	"[b3l0w-ytmusic] feed=home items=1 cont=no primera=Primera",
	"home: traza"
)

-- search: la consulta va en el segundo argv.
CLI.reset()
CLI.responses.search = {
	title = "Resultados",
	items = { { videoId = "v2", title = "Canción" } },
	continuation = "tok",
}
feeds.fetch("search", "rock and roll")
eq(CLI.args(1)[2], "rock and roll", "search: query en args[2]")
eqLista(
	CLI.args(1),
	{
		"search",
		"rock and roll",
		"--json",
		"--data-dir",
		DATA_DIR,
		"--thumbs",
		THUMBS_DIR,
		"--limit",
		"24",
	},
	"search: argv"
)
eq(VALUES[keys.state.search].items[1].videoId, "v2", "search: item publicado")
eq(VALUES[keys.state.status].searchCount, 1, "search: searchCount")

-- pause: el player queda publicado.
CLI.reset()
CLI.responses.pause = { playing = true, videoId = "v1", title = "Primera", pid = 42 }
playback.togglePause()
eqLista(CLI.args(1), { "pause", "--json", "--data-dir", DATA_DIR }, "pause: argv")
eq(VALUES[keys.state.player].playing, true, "pause: player publicado")
eq(VALUES[keys.state.player].pid, 42, "pause: pid en el estado")

-- resume: con el player pausado, el mismo request elige `resume`.
CLI.reset()
state.S.player = { playing = false, paused = true }
CLI.responses.resume = { playing = true, videoId = "v1", title = "Primera", pid = 43 }
playback.togglePause()
eqLista(CLI.args(1), { "resume", "--json", "--data-dir", DATA_DIR }, "resume: argv")
eq(VALUES[keys.state.player].pid, 43, "resume: pid en el estado")
state.S.player = { playing = false }

-- screen: la pantalla se publica con el nonce del request.
CLI.reset()
actions.handle({ action = "screen", screen = "home", tab = "charts", nonce = "n1" })
local pantalla = VALUES[keys.state.screen]
eq(pantalla.screen, "home", "screen: pantalla")
eq(pantalla.tab, "charts", "screen: tab")
eq(pantalla.nonce:sub(-3), ":n1", "screen: nonce con el del request")
eq(CLI.count("home"), 0, "screen: no pide feeds")

-- nonce repetido: la segunda vez no corre la acción.
CLI.reset()
CLI.responses.home = { title = "Inicio", items = { { videoId = "v1" } }, continuation = "" }
actions.handle({ action = "home", nonce = "dup" })
eq(CLI.count("home"), 1, "nonce: la primera acción corre")
actions.handle({ action = "home", nonce = "dup" })
eq(CLI.count("home"), 1, "nonce: la repetida no corre")

-- acción desconocida: no rompe y deja rastro en el log.
CLI.reset()
actions.handle({ action = "no-existe", nonce = "n2" })
eq(CLI.count("home"), 0, "acción desconocida: no pide nada")
eq(
	LOGS[#LOGS],
	"[b3l0w-ytmusic] accion desconocida: no-existe",
	"acción desconocida: log"
)

-- cola de tareas: una acción durante un fetch no se pierde.
CLI.reset()
CLI.defer = true
CLI.responses.home = { title = "Inicio", items = { { videoId = "v1" } }, continuation = "" }
feeds.fetch("home")
eq(CLI.count("home"), 1, "cola: el fetch arrancó")
eq(VALUES[keys.state.status].busy, true, "cola: busy durante el fetch")
actions.handle({ action = "home", nonce = "n4" })
eq(CLI.count("home"), 1, "cola: la acción encolada no pide todavía")
CLI.defer = false
CLI.flush()
eq(CLI.count("home"), 2, "cola: la acción encolada se pide al terminar")
eq(VALUES[keys.state.status].busy, false, "cola: vuelve a idle")

-- radio: argv y publicación de la cola.
CLI.reset()
CLI.responses.radio = {
	id = "ses1",
	seed = "v1",
	cursor = 0,
	queue = { { videoId = "v1", title = "Primera" } },
}
actions.handle({ action = "radio", videoId = "v1", item = { videoId = "v1" }, nonce = "n5" })
eqLista(
	CLI.args(1),
	{
		"radio",
		"v1",
		"--json",
		"--limit",
		"18",
		"--data-dir",
		DATA_DIR,
		"--thumbs",
		THUMBS_DIR,
		"--limit",
		"24",
	},
	"radio: argv"
)
eq(VALUES[keys.state.queue].session, "ses1", "radio: cola publicada")
eq(VALUES[keys.state.queue].items[1].videoId, "v1", "radio: items de la cola")

-- next: la dirección viaja como primer argv.
CLI.reset()
CLI.responses.next = { cursor = 1, session = "ses1", song = { videoId = "v2" }, queueLength = 3 }
playback.step("next")
eqLista(
	CLI.args(1),
	{ "next", "--session", "ses1", "--play", "--json", "--data-dir", DATA_DIR, "--thumbs", THUMBS_DIR, "--limit", "24" },
	"next: argv"
)
eq(VALUES[keys.state.queue].cursor, 1, "next: cursor avanzado")

-- stop y seek: los dos últimos argv del service.
CLI.reset()
CLI.responses.stop = { playing = false }
playback.stopPlayback()
eqLista(CLI.args(1), { "stop", "--json", "--data-dir", DATA_DIR }, "stop: argv")

CLI.reset()
CLI.responses.seek = { playing = true, position = 42 }
playback.seekTo(42.7)
eqLista(CLI.args(1), { "seek", "42", "--json", "--data-dir", DATA_DIR }, "seek: argv")
eq(VALUES[keys.state.player].position, 42, "seek: player publicado")

-- shuffle: el id de sesión va en el argv.
CLI.reset()
CLI.responses.shuffle = { items = { { videoId = "v9" } }, cursor = 0 }
playback.shuffleQueue()
eqLista(
	CLI.args(1),
	{ "shuffle", "--session", "ses1", "--json", "--data-dir", DATA_DIR },
	"shuffle: argv"
)

-- ── cableado del entry ───────────────────────────────────────────────

eq(type(WATCHERS[keys.state.request]), "function", "watch: el request queda observado")

CLI.reset()
CLI.responses.charts = { title = "Charts", items = {}, continuation = "" }
onIpc("charts", '{"action":"charts"}')
eqLista(
	CLI.args(1),
	{ "charts", "--json", "--data-dir", DATA_DIR, "--thumbs", THUMBS_DIR, "--limit", "24" },
	"onIpc: decodifica el string"
)

CLI.reset()
CLI.responses.home = { title = "Inicio", items = {}, continuation = "" }
onIpc("home", { nonce = "n3" })
eq(CLI.count("home"), 1, "onIpc: usa el evento como acción")

ASYNC = nil
onExit(15, "reload")
eq(ASYNC, nil, "onExit: un reload no corta la música")
onExit(15, "disable")
eq(
	ASYNC,
	"b3l0w ytmusic stop --json --data-dir '" .. DATA_DIR .. "'",
	"onExit: comando de stop"
)

-- update: el polling respeta los 3 s.
CLI.reset()
CLI.responses.status = { playing = false }
state.S.playerAt = 0
update()
eq(CLI.count("status"), 1, "update: pasado el guard pregunta el status")
state.S.playerAt = state.now()
CLI.reset()
update()
eq(CLI.count("status"), 0, "update: dentro de los 3 s no pregunta")

print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  service OK")
