--!nocheck
-- Spec puro del puente al CLI. El runner inlina cli.luau y acá se intercepta
-- `noctalia.runAsync` para leer la línea de comandos sin lanzar nada.

local checks = 0

local function eq(actual: any, expected: any, label: string)
	checks += 1
	if actual ~= expected then
		error(label .. ": esperaba " .. tostring(expected) .. ", obtuve " .. tostring(actual), 2)
	end
end

local function ok(condition: boolean, label: string)
	checks += 1
	if not condition then
		error(label, 2)
	end
end

local function contains(haystack: string, needle: string): boolean
	return string.find(haystack, needle, 1, true) ~= nil
end

-- ── stub del host ──────────────────────────────────────────────────────

local command: string? = nil
local result: any = { exitCode = 0, stdout = "{}", stderr = "" }
local decoded: any = {}
local encoded: string? = nil

noctalia = {
	runAsync = function(line, cb)
		command = line
		if cb then
			cb(result)
		end
		return true
	end,
	json = {
		encode = function()
			return encoded
		end,
		decode = function()
			return decoded
		end,
	},
}

-- ── citado y armado ────────────────────────────────────────────────────

eq(cli.quote("plain"), "'plain'", "quote: sin comillas internas")
eq(cli.quote("a'b"), "'a'\\''b'", "quote: apóstrofo escapado")
eq(cli.build("we", { "apply", "--id", "123" }), "b3l0w we 'apply' '--id' '123'", "build: argv citado")
eq(
	cli.build("we", { "apply", "--file", "/tmp/my wall.mp4" }),
	"b3l0w we 'apply' '--file' '/tmp/my wall.mp4'",
	"build: ruta con espacios en un solo argumento"
)

-- ── apply ──────────────────────────────────────────────────────────────

cli.apply({ id = "123", output = "eDP-1" }, function() end)
eq(command, "b3l0w we 'apply' '--kind' 'engine' '--id' '123' '--output' 'eDP-1' '--json'", "apply: motor sin opciones")

cli.apply({ kind = "video", file = "/v/a.mp4", output = "HDMI-A-1" }, function() end)
ok(contains(command, "'--kind' 'video'"), "apply: tipo video")
ok(contains(command, "'--file' '/v/a.mp4'"), "apply: archivo de video")
ok(not contains(command, "'--id'"), "apply: sin id cuando no se pasa")

encoded = '{"fps":60}'
cli.apply({ id = "9", output = "eDP-1", opts = { fps = 60 }, props = { quality = 2 } }, function() end)
ok(contains(command, "'--opts' '{\"fps\":60}'"), "apply: opciones como JSON")
ok(contains(command, "'--props'"), "apply: propiedades como JSON")
eq(select(2, string.gsub(command, "'--props'", "")), 1, "apply: un solo --props")

encoded = nil
command = nil
cli.apply({ id = "9", output = "eDP-1", opts = {} }, function() end)
ok(not contains(command or "", "'--opts'"), "apply: opciones vacías no viajan")
eq(string.sub(command or "", 1, 6), "b3l0w ", "apply: siempre arranca con el binario")

-- F2-08: si hay opciones y no se pueden serializar, no se aplica a medias.
local failure: string? = nil
command = nil
cli.apply({ id = "9", output = "eDP-1", opts = { fps = 60 } }, function(_, err)
	failure = err
end)
eq(failure, "no se pudo serializar --opts", "apply: aborta si --opts no serializa")
eq(command, nil, "apply: no lanza el comando cuando --opts falla")

failure = nil
cli.apply({ id = "9", output = "eDP-1", props = { quality = 2 } }, function(_, err)
	failure = err
end)
eq(failure, "no se pudo serializar --props", "apply: aborta si --props no serializa")
eq(command, nil, "apply: no lanza el comando cuando --props falla")

encoded = ""
failure = nil
cli.apply({ id = "9", output = "eDP-1", opts = { fps = 60 } }, function(_, err)
	failure = err
end)
eq(failure, "no se pudo serializar --opts", "apply: una cadena vacía también aborta")

encoded = nil
failure = nil
command = nil
cli.apply({ id = "9", output = "eDP-1" }, function() end)
eq(failure, nil, "apply: sin opciones no serializa nada")
ok(contains(command or "", "'--id' '9'"), "apply: sin opciones el comando sale igual")

cli.apply({ kind = "video", file = "/v/a.mp4", output = "eDP-1", video = { loop = false, mute = false, hwdec = false, extra = "--vo=gpu" } }, function() end)
ok(contains(command, "'--no-video-loop'"), "apply: loop apagado explícito")
ok(contains(command, "'--no-video-mute'"), "apply: mute apagado explícito")
ok(contains(command, "'--no-video-hwdec'"), "apply: hwdec apagado explícito")
ok(contains(command, "'--video-options' '--vo=gpu'"), "apply: opciones crudas de mpv")

cli.apply({ kind = "video", file = "/v/a.mp4", output = "eDP-1", video = { loop = true, mute = true, hwdec = true } }, function() end)
ok(not contains(command, "'--no-video-loop'"), "apply: loop encendido no manda flag")
ok(contains(command, "'--json'"), "apply: siempre pide JSON")

-- ── stop / status ──────────────────────────────────────────────────────

cli.stop("eDP-1", function() end)
eq(command, "b3l0w we 'stop' '--output' 'eDP-1' '--json'", "stop: una salida")

cli.stop({ "eDP-1", "HDMI-A-1" }, function() end)
ok(contains(command, "'--output' 'eDP-1'"), "stop: primera salida")
ok(contains(command, "'--output' 'HDMI-A-1'"), "stop: segunda salida")

cli.stop(nil, function() end)
eq(command, "b3l0w we 'stop' '--json'", "stop: sin salidas barre todo")

cli.stop({}, function() end)
eq(command, "b3l0w we 'stop' '--json'", "stop: lista vacía equivale a todas")

cli.status(function() end)
eq(command, "b3l0w we 'status' '--json'", "status: subcomando JSON")

-- ── wallhaven ──────────────────────────────────────────────────────────

cli.wallhaven({ page = 2, query = "dog wall", purity = "sfw", categories = "111", sorting = "toplist" }, function() end)
eq(
	command,
	"b3l0w we 'wallhaven' 'search' '--page' '2' '--query' 'dog wall' '--purity' 'sfw' '--categories' '111' '--sorting' 'toplist' '--json'",
	"wallhaven: orden de flags y citado"
)

cli.wallhaven({ query = "", page = 1, extra = { "--ratios", "16x9" } }, function() end)
ok(not contains(command, "'--query'"), "wallhaven: consulta vacía no viaja")
ok(contains(command, "'--ratios' '16x9'"), "wallhaven: flags extra pasan tal cual")

cli.wallhaven({}, function() end)
eq(command, "b3l0w we 'wallhaven' 'search' '--json'", "wallhaven: sin filtros sólo pagina")

-- ── callbacks ──────────────────────────────────────────────────────────

decoded = { items = { { output = "eDP-1" } } }
local value, err = nil, "sin llamar"
cli.status(function(v, e)
	value, err = v, e
end)
eq(err, nil, "cb: éxito sin error")
eq(value.items[1].output, "eDP-1", "cb: entrega la tabla decodificada")

decoded = nil
value, err = nil, nil
cli.status(function(v, e)
	value, err = v, e
end)
eq(value, nil, "cb: JSON inválido sin valor")
eq(err, "respuesta inválida", "cb: JSON inválido reporta error")

decoded = {}
result = { exitCode = 1, stdout = "", stderr = "booooom" }
value, err = nil, nil
cli.status(function(v, e)
	value, err = v, e
end)
eq(value, nil, "cb: exit distinto de 0 sin valor")
eq(err, "exit 1: booooom", "cb: exit y stderr en el error")

result = { exitCode = 2, stdout = "", stderr = string.rep("x", 300) }
value, err = nil, nil
cli.text("we", { "status", "--json" }, function(v, e)
	value, err = v, e
end)
eq(value, nil, "text: exit distinto de 0 sin valor")
ok(#(err or "") < 140, "text: el error se recorta")

result = { exitCode = 0, stdout = "hola", stderr = "" }
value, err = nil, nil
cli.text("we", { "status" }, function(v, e)
	value, err = v, e
end)
eq(value, "hola", "text: devuelve stdout")
eq(err, nil, "text: sin error")

print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  OK")
