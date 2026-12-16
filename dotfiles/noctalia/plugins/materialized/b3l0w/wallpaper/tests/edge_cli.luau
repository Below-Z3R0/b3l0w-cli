--!nocheck
-- Spec de borde del puente al CLI: citado para el shell, armado de argv,
-- serialización de --opts/--props, callbacks de error y el subcomando
-- wallhaven. El runner inlina cli.luau; `noctalia.runAsync` se intercepta y
-- NUNCA se lanza un proceso.

local checks = 0
local fallas: { string } = {}

local function check(condition: boolean, label: string)
	checks += 1
	if not condition then
		fallas[#fallas + 1] = label
	end
end

local function eq(actual: any, expected: any, label: string)
	checks += 1
	if actual ~= expected then
		fallas[#fallas + 1] = label .. " (esperaba " .. tostring(expected) .. ", obtuve " .. tostring(actual) .. ")"
	end
end

local function contains(haystack: string?, needle: string): boolean
	return haystack ~= nil and string.find(haystack, needle, 1, true) ~= nil
end

-- ── stub del host ──────────────────────────────────────────────────────

local command: string? = nil
local llamadas = 0
local result: any = { exitCode = 0, stdout = "{}", stderr = "" }
local decoded: any = {}
local decode_mode = "ok"
local encode_mode = "ok"

noctalia = {
	runAsync = function(line, cb)
		command = line
		llamadas += 1
		if cb then
			cb(result)
		end
		return true
	end,
	json = {
		encode = function()
			if encode_mode == "throw" then
				error("encoder roto")
			elseif encode_mode == "nil" then
				return nil, "no serializa"
			elseif encode_mode == "tabla" then
				return {}
			elseif encode_mode == "vacio" then
				return ""
			end
			return '{"fps":60}'
		end,
		decode = function()
			if decode_mode == "throw" then
				error("decoder roto")
			end
			return decoded
		end,
	},
}

local function reset()
	command = nil
	llamadas = 0
end

-- ── citado ─────────────────────────────────────────────────────────────

eq(cli.quote(""), "''", "quote: argumento vacío se cita igual")
eq(cli.quote("plain"), "'plain'", "quote: sin comillas internas")
eq(cli.quote("a'b"), "'a'\\''b'", "quote: un apóstrofo")
eq(cli.quote("a'b'c"), "'a'\\''b'\\''c'", "quote: dos apóstrofos")
eq(cli.quote('say "hi"'), "'say \"hi\"'", "quote: comillas dobles no necesitan escape")
eq(cli.quote("line\nbreak"), "'line\nbreak'", "quote: salto de línea dentro de las comillas")
eq(cli.quote("tab\there"), "'tab\there'", "quote: tabulador dentro de las comillas")
eq(cli.quote("ñandú–壁紙"), "'ñandú–壁紙'", "quote: unicode intacto")
eq(cli.quote("100%"), "'100%'", "quote: el signo de porcentaje no es especial")
eq(cli.quote("$(id); rm -rf ~"), "'$(id); rm -rf ~'", "quote: metacaracteres quedan dentro de las comillas")
eq(cli.quote("-n"), "'-n'", "quote: un argumento que parece flag se cita")

-- ── build ──────────────────────────────────────────────────────────────

eq(cli.build("we", {}), "b3l0w we", "build: sin argumentos")
eq(cli.build("we", { "apply", "--id", "123" }), "b3l0w we 'apply' '--id' '123'", "build: cada argumento citado")
eq(
	cli.build("we", { "apply", "--file", "/tmp/my wall.mp4" }),
	"b3l0w we 'apply' '--file' '/tmp/my wall.mp4'",
	"build: ruta con espacios en un solo argumento"
)
eq(cli.build("we", { "", "x" }), "b3l0w we '' 'x'", "build: argumento vacío no desaparece")
eq(cli.build("we", { "a b;c" }), "b3l0w we 'a b;c'", "build: punto y coma citado")

reset()
check(cli.build("we", { "apply" }) ~= nil, "build: devuelve la línea")
eq(llamadas, 0, "build: no ejecuta nada")
eq(command, nil, "build: no toca runAsync")

-- ── apply ──────────────────────────────────────────────────────────────

reset()
cli.apply({ id = "123", output = "eDP-1" }, function() end)
eq(
	command,
	"b3l0w we 'apply' '--kind' 'engine' '--id' '123' '--output' 'eDP-1' '--json'",
	"apply: motor sin opciones"
)
eq(string.sub(command or "", -8), "'--json'", "apply: --json va al final")

reset()
cli.apply({ kind = "video", file = "/v/a.mp4", output = "HDMI-A-1" }, function() end)
check(contains(command, "'--kind' 'video'"), "apply: tipo video")
check(contains(command, "'--file' '/v/a.mp4'"), "apply: archivo de video")
check(not contains(command, "'--id'"), "apply: sin id cuando no se pasa")
check(not contains(command, "'--file' ''"), "apply: file vacío no viaja")

reset()
cli.apply({ file = "", id = "", output = "" }, function() end)
eq(command, "b3l0w we 'apply' '--kind' 'engine' '--json'", "apply: id/file/output vacíos no viajan")

reset()
cli.apply({ id = "9", output = "eDP-1", opts = { fps = 60 }, props = { quality = 2 } }, function() end)
check(contains(command, "'--opts' '{\"fps\":60}'"), "apply: opciones como JSON")
check(contains(command, "'--props'"), "apply: propiedades como JSON")
eq(select(2, string.gsub(command or "", "'--props'", "")), 1, "apply: un solo --props")
eq(select(2, string.gsub(command or "", "'--opts'", "")), 1, "apply: un solo --opts")

reset()
cli.apply({ id = "9", output = "eDP-1", opts = {}, props = {} }, function() end)
check(not contains(command, "'--opts'"), "apply: opts vacío no viaja")
check(not contains(command, "'--props'"), "apply: props vacío no viaja")
eq(llamadas, 1, "apply: ejecuta una sola vez")

-- F2-08: no aplicar a medias si el encoder falla.
for _, modo in ipairs({ "throw", "nil", "tabla", "vacio" }) do
	reset()
	encode_mode = modo
	local fallo: string? = nil
	cli.apply({ id = "9", output = "eDP-1", opts = { fps = 60 } }, function(_, err)
		fallo = err
	end)
	eq(fallo, "no se pudo serializar --opts", "apply: aborta --opts con encoder " .. modo)
	eq(command, nil, "apply: no lanza el comando con encoder " .. modo)
	eq(llamadas, 0, "apply: no ejecuta con encoder " .. modo)
end

reset()
encode_mode = "nil"
local fallo_props: string? = nil
cli.apply({ id = "9", output = "eDP-1", props = { quality = 2 } }, function(_, err)
	fallo_props = err
end)
eq(fallo_props, "no se pudo serializar --props", "apply: aborta --props si no serializa")
eq(command, nil, "apply: no lanza el comando si --props falla")

reset()
encode_mode = "ok"
local sin_error: string? = "sin llamar"
cli.apply({ id = "9", output = "eDP-1" }, function(_, err)
	sin_error = err
end)
eq(sin_error, nil, "apply: sin opciones no hay error de serialización")
check(contains(command, "'--id' '9'"), "apply: sin opciones el comando sale igual")

-- toggles de video: sólo el false explícito manda flag.
reset()
cli.apply({ kind = "video", file = "/v/a.mp4", video = { loop = false, mute = false, hwdec = false, extra = "--vo=gpu" } }, function() end)
check(contains(command, "'--no-video-loop'"), "apply: loop apagado explícito")
check(contains(command, "'--no-video-mute'"), "apply: mute apagado explícito")
check(contains(command, "'--no-video-hwdec'"), "apply: hwdec apagado explícito")
check(contains(command, "'--video-options' '--vo=gpu'"), "apply: opciones crudas de mpv")

reset()
cli.apply({ kind = "video", file = "/v/a.mp4", video = { loop = true, mute = true, hwdec = true } }, function() end)
check(not contains(command, "'--no-video-loop'"), "apply: loop encendido no manda flag")
check(not contains(command, "'--no-video-mute'"), "apply: mute encendido no manda flag")
check(not contains(command, "'--no-video-hwdec'"), "apply: hwdec encendido no manda flag")

reset()
cli.apply({ kind = "video", file = "/v/a.mp4", video = { loop = "false", mute = 0 } }, function() end)
check(not contains(command, "'--no-video-loop'"), "apply: loop string no es false")
check(not contains(command, "'--no-video-mute'"), "apply: mute número no es false")

reset()
cli.apply({ kind = "video", file = "/v/a.mp4", video = { extra = "" } }, function() end)
check(not contains(command, "'--video-options'"), "apply: extra vacío no viaja")

reset()
cli.apply({ kind = "video", file = "/v/a.mp4" }, function() end)
check(not contains(command, "'--no-video-loop'"), "apply: sin bloque video no manda toggles")

-- ── stop / status ──────────────────────────────────────────────────────

reset()
cli.stop("eDP-1", function() end)
eq(command, "b3l0w we 'stop' '--output' 'eDP-1' '--json'", "stop: una salida")
reset()
cli.stop({ "eDP-1", "HDMI-A-1" }, function() end)
eq(select(2, string.gsub(command or "", "'--output'", "")), 2, "stop: dos --output")
reset()
cli.stop(nil, function() end)
eq(command, "b3l0w we 'stop' '--json'", "stop: sin salidas barre todo")
reset()
cli.stop({}, function() end)
eq(command, "b3l0w we 'stop' '--json'", "stop: lista vacía equivale a todas")
reset()
cli.stop("", function() end)
eq(command, "b3l0w we 'stop' '--json'", "stop: salida vacía no viaja")
reset()
cli.stop({ "a", "", "b" }, function() end)
eq(select(2, string.gsub(command or "", "'--output'", "")), 2, "stop: salta las salidas vacías")
reset()
cli.stop({ 5, true }, function() end)
eq(command, "b3l0w we 'stop' '--json'", "stop: entradas no-string se ignoran")

reset()
cli.status(function() end)
eq(command, "b3l0w we 'status' '--json'", "status: subcomando JSON")

-- ── wallhaven ──────────────────────────────────────────────────────────

reset()
cli.wallhaven({ page = 2, query = "dog wall", purity = "sfw", categories = "111", sorting = "toplist" }, function() end)
eq(
	command,
	"b3l0w we 'wallhaven' 'search' '--page' '2' '--query' 'dog wall' '--purity' 'sfw' '--categories' '111' '--sorting' 'toplist' '--json'",
	"wallhaven: orden de flags y citado"
)

reset()
cli.wallhaven({ query = "", page = 1, extra = { "--ratios", "16x9", 5, "" } }, function() end)
check(not contains(command, "'--query'"), "wallhaven: consulta vacía no viaja")
check(contains(command, "'--ratios' '16x9'"), "wallhaven: flags extra string pasan tal cual")
check(not contains(command, "'5'"), "wallhaven: extra no-string se descarta")
eq(select(2, string.gsub(command or "", "'--ratios'", "")), 1, "wallhaven: un solo flag extra")

reset()
cli.wallhaven({ page = 2.9 }, function() end)
check(contains(command, "'--page' '2'"), "wallhaven: page decimal se trunca a entero")

reset()
cli.wallhaven({ page = "3" }, function() end)
check(contains(command, "'--page' '3'"), "wallhaven: page string pasa")

reset()
cli.wallhaven({ purity = true, sorting = {} }, function() end)
eq(command, "b3l0w we 'wallhaven' 'search' '--json'", "wallhaven: valores que no son string/number no viajan")

reset()
cli.wallhaven({}, function() end)
eq(command, "b3l0w we 'wallhaven' 'search' '--json'", "wallhaven: sin filtros sólo pide JSON")

-- FALLA ABIERTA (edge-cli-1): la rama numérica de wallhaven hace
-- `tostring(math.floor(value))` sin comprobar que sea finito, así que un NaN o
-- un infinito (que `store.migrate` deja pasar en wallhaven_filters) llega al
-- backend como `--page nan` / `--page inf`.
reset()
cli.wallhaven({ page = 0 / 0 }, function() end)
check(not contains(command, "'nan'"), "wallhaven: NaN no puede viajar como --page (cli.luau:193-196)")
reset()
cli.wallhaven({ page = 1 / 0 }, function() end)
check(not contains(command, "'inf'"), "wallhaven: infinito no puede viajar como --page (cli.luau:193-196)")

-- ── callbacks ──────────────────────────────────────────────────────────

result = { exitCode = 0, stdout = "{}", stderr = "" }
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
eq(value, nil, "cb: JSON nulo sin valor")
eq(err, "respuesta inválida", "cb: JSON nulo reporta error")

decoded = "texto"
value, err = nil, nil
cli.status(function(v, e)
	value, err = v, e
end)
eq(value, nil, "cb: JSON que no es tabla sin valor")
eq(err, "respuesta inválida", "cb: JSON que no es tabla reporta error")

decode_mode = "throw"
value, err = nil, nil
cli.status(function(v, e)
	value, err = v, e
end)
decode_mode = "ok"
eq(value, nil, "cb: decoder que lanza no entrega valor")
eq(err, "respuesta inválida", "cb: decoder que lanza reporta error")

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
local largo_error = #(err or "")
check(largo_error < 130, "text: el error se recorta a 120 caracteres (" .. tostring(largo_error) .. ")")
eq(string.sub(err or "", 1, 6), "exit 2", "text: el error empieza con el exit code")

result = { exitCode = 0, stdout = "hola", stderr = "" }
value, err = nil, nil
cli.text("we", { "status" }, function(v, e)
	value, err = v, e
end)
eq(value, "hola", "text: devuelve stdout")
eq(err, nil, "text: sin error")

result = { exitCode = 0, stdout = nil, stderr = "" }
value, err = nil, nil
cli.text("we", { "status" }, function(v, e)
	value, err = v, e
end)
eq(value, "", "text: stdout nil se normaliza a cadena vacía")
eq(err, nil, "text: stdout nil no es error")

-- Resultado nulo del host: exit -1, sin crash ni stderr inventado.
result = nil
decoded = {}
value, err = nil, nil
cli.status(function(v, e)
	value, err = v, e
end)
eq(value, nil, "cb: resultado nil sin valor")
eq(err, "exit -1: ", "cb: resultado nil reporta exit -1 con stderr vacío")

result = { exitCode = 1, stderr = nil }
value, err = nil, nil
cli.status(function(v, e)
	value, err = v, e
end)
eq(err, "exit 1: ", "cb: stderr nil no inventa texto")

if #fallas > 0 then
	for _, falla in ipairs(fallas) do
		print("   FALLA " .. falla)
	end
	error(tostring(#fallas) .. " de " .. tostring(checks) .. " checks fallaron", 0)
end
print("   " .. tostring(checks) .. "/" .. tostring(checks) .. " checks OK")
print("  OK")
