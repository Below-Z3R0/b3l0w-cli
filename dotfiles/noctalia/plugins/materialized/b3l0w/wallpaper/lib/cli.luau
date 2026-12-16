--!strict
-- Puente al CLI `b3l0w we`. El SERVICE es el único que lo llama; el panel nunca
-- (regla de arquitectura: el panel publica requests y el service ejecuta).
--
-- Contrato del backend (otro repo):
--   b3l0w we apply   --kind engine|video --id ID --file F --output OUT [--opts JSON] [--props JSON] [--json]
--   b3l0w we stop    [--output OUT]... [--json]
--   b3l0w we status  [--json]                    -> { ok, items }
--   b3l0w we wallhaven search --page N --query Q [--purity P] [--categories C] [--sorting S] [--json]

local M = {}

-- Cita un argumento para el shell: los ids de Workshop y las rutas llevan
-- espacios y apóstrofos, y una ruta con `;` no puede partirse en dos comandos.
local function quote(value: string): string
	return "'" .. string.gsub(value, "'", "'\\''") .. "'"
end

M.quote = quote

-- Arma la línea completa: `b3l0w <ext> <args citados>`.
local function build(ext: string, args: { string }): string
	local argv: { string } = { "b3l0w", ext }
	for _, value in ipairs(args) do
		table.insert(argv, quote(value))
	end
	return table.concat(argv, " ")
end

-- Expuesto para los specs puros: verifica el orden y el citado sin lanzar nada.
M.build = build

-- Serializa una tabla a JSON con el encoder del host (nil si no se puede).
local function encode(value: any): string?
	local ok, encoded = pcall(function()
		return noctalia.json.encode(value)
	end)
	if ok and type(encoded) == "string" then
		return encoded
	end
	return nil
end

local function exit_error(result: any, limit: number): string
	local code = result and result.exitCode or -1
	local stderr = result and result.stderr or ""
	return "exit " .. tostring(code) .. ": " .. string.sub(stderr, 1, limit)
end

-- Corre el comando y decodifica el JSON de stdout.
-- `cb(value, nil)` con la tabla decodificada, o `cb(nil, err)` con el exit code.
function M.json(ext: string, args: { string }, cb: (any, string?) -> ()): ()
	noctalia.runAsync(build(ext, args), function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			cb(nil, exit_error(result, 160))
			return
		end
		local ok, decoded = pcall(function()
			return noctalia.json.decode(result and result.stdout or "")
		end)
		if not ok or type(decoded) ~= "table" then
			cb(nil, "respuesta inválida")
			return
		end
		cb(decoded, nil)
	end)
end

-- Igual que `json` pero devuelve stdout crudo (para logs o errores del CLI).
function M.text(ext: string, args: { string }, cb: (string?, string?) -> ()): ()
	noctalia.runAsync(build(ext, args), function(result: any)
		local code = result and result.exitCode or -1
		if code ~= 0 then
			cb(nil, exit_error(result, 120))
			return
		end
		cb(result and result.stdout or "", nil)
	end)
end

-- Acceso directo a la extensión `we`; el resto de los helpers arman los flags.
function M.we(args: { string }, cb: (any, string?) -> ()): ()
	M.json("we", args, cb)
end

-- `apply`: lanza el motor (workshop) o mpvpaper (video) en una salida.
-- req = { kind, id, file, output, opts, props, video = { loop, mute, hwdec, extra } }
function M.apply(req: any, cb: (any, string?) -> ()): ()
	local args: { string } = { "apply", "--kind", req.kind or "engine" }
	if type(req.id) == "string" and req.id ~= "" then
		args[#args + 1] = "--id"
		args[#args + 1] = req.id
	end
	if type(req.file) == "string" and req.file ~= "" then
		args[#args + 1] = "--file"
		args[#args + 1] = req.file
	end
	if type(req.output) == "string" and req.output ~= "" then
		args[#args + 1] = "--output"
		args[#args + 1] = req.output
	end
	-- Las opciones del engine y las propiedades del proyecto viajan como un
	-- objeto JSON en un solo argumento: el CLI las valida y las traduce a flags.
	-- Si hay algo para mandar y el encoder del host no lo puede serializar, se
	-- aborta: aplicar con los defaults del engine, sin log y sin aviso, le come
	-- al usuario el fps/scaling que pidió.
	if type(req.opts) == "table" and next(req.opts) ~= nil then
		local encoded = encode(req.opts)
		if type(encoded) ~= "string" or encoded == "" then
			cb(nil, "no se pudo serializar --opts")
			return
		end
		args[#args + 1] = "--opts"
		args[#args + 1] = encoded
	end
	if type(req.props) == "table" and next(req.props) ~= nil then
		local encoded = encode(req.props)
		if type(encoded) ~= "string" or encoded == "" then
			cb(nil, "no se pudo serializar --props")
			return
		end
		args[#args + 1] = "--props"
		args[#args + 1] = encoded
	end
	-- Los tres toggles de video van explícitos: el CLI arranca con los tres en
	-- true, así que sólo se manda el flag cuando el valor elegido es false.
	local video = type(req.video) == "table" and req.video or {}
	if video.loop == false then
		args[#args + 1] = "--no-video-loop"
	end
	if video.mute == false then
		args[#args + 1] = "--no-video-mute"
	end
	if video.hwdec == false then
		args[#args + 1] = "--no-video-hwdec"
	end
	if type(video.extra) == "string" and video.extra ~= "" then
		args[#args + 1] = "--video-options"
		args[#args + 1] = video.extra
	end
	args[#args + 1] = "--json"
	M.we(args, cb)
end

-- `stop`: baja los procesos de las salidas pedidas; sin salidas barre todas.
-- Acepta una salida suelta o una lista.
function M.stop(outputs: (string | { string })?, cb: (any, string?) -> ()): ()
	local args: { string } = { "stop" }
	local list: { string } = {}
	if type(outputs) == "string" then
		list = { outputs }
	elseif type(outputs) == "table" then
		list = outputs
	end
	for _, output in ipairs(list) do
		if type(output) == "string" and output ~= "" then
			args[#args + 1] = "--output"
			args[#args + 1] = output
		end
	end
	args[#args + 1] = "--json"
	M.we(args, cb)
end

-- `status`: { ok, items } con un renglón por salida. `ok` distingue "no hay
-- nada corriendo" de "no se pudo leer el estado".
function M.status(cb: (any, string?) -> ()): ()
	M.we({ "status", "--json" }, cb)
end

-- Filtros que el store persiste y el flag que entiende el backend para cada
-- uno. Es la ÚNICA tabla de flags de la búsqueda: `lib/sources/wallhaven`
-- arma las opciones y llama acá, así no hay dos listas que se desincronicen
-- (F3a-11).
local WALLHAVEN_FLAGS: { { key: string, flag: string } } = {
	{ key = "page", flag = "--page" },
	{ key = "query", flag = "--query" },
	{ key = "purity", flag = "--purity" },
	{ key = "categories", flag = "--categories" },
	{ key = "sorting", flag = "--sorting" },
	{ key = "order", flag = "--order" },
	{ key = "res", flag = "--res" },
	{ key = "resmode", flag = "--resmode" },
	{ key = "ratios", flag = "--ratios" },
	-- La key viaja por argv (visible en `ps`); el CLI también acepta
	-- WALLHAVEN_API_KEY cuando el host permita pasar entorno.
	{ key = "api_key", flag = "--api-key" },
}

-- Una página es un entero >= 1. NaN o infinito no son páginas: el estado los
-- descarta (edge-store-1) pero un state.json viejo o un panel con la fórmula
-- rota todavía pueden pasarlos, y `tostring(math.floor(nan))` daba "nan".
local function page_arg(value: any): string
	local number = tonumber(value)
	if type(number) ~= "number" or number ~= number or number == math.huge or number == -math.huge then
		return "1"
	end
	return tostring(math.max(1, math.floor(number)))
end

-- Argumentos de `wallhaven search`: opts = { query, page, purity, categories,
-- sorting, order, res, resmode, ratios, api_key, extra }.
-- `extra` son flags crudos que se agregan tal cual, sin recompilar el plugin.
function M.wallhaven_args(opts: any): { string }
	local args: { string } = { "wallhaven", "search" }
	local source = type(opts) == "table" and opts or {}
	for _, field in ipairs(WALLHAVEN_FLAGS) do
		local value = source[field.key]
		if type(value) == "string" and value ~= "" then
			args[#args + 1] = field.flag
			args[#args + 1] = value
		elseif type(value) == "number" then
			if field.key == "page" then
				args[#args + 1] = field.flag
				args[#args + 1] = page_arg(value)
			elseif value == value and value ~= math.huge and value ~= -math.huge then
				-- Los filtros numéricos que no son página se truncan; uno no
				-- finito se omite en vez de viajar como "nan".
				args[#args + 1] = field.flag
				args[#args + 1] = tostring(math.floor(value))
			end
		end
	end
	if type(source.extra) == "table" then
		for _, raw in ipairs(source.extra) do
			if type(raw) == "string" and raw ~= "" then
				args[#args + 1] = raw
			end
		end
	end
	args[#args + 1] = "--json"
	return args
end

function M.wallhaven(opts: any, cb: (any, string?) -> ()): ()
	M.we(M.wallhaven_args(opts), cb)
end

return M
