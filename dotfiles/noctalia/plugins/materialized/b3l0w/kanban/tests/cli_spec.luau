-- Spec de lib/cli.luau: cola de reintento y descarte (B8).
-- El runner lo inlinea; el host se reemplaza por el global `noctalia`.

local passed, failed = 0, 0

local function check(label: string, ok: boolean, detail: any)
	if ok then
		passed += 1
		print("ok   " .. label)
	else
		failed += 1
		print("FAIL " .. label .. (detail ~= nil and (" -> " .. tostring(detail)) or ""))
	end
end

-- Host que rechaza todo: simula el pool de runAsync sin worker libre.
local logs = {}
noctalia = {
	runAsync = function(_cmd: string, _cb: any): boolean
		return false
	end,
	log = function(line: string): ()
		logs[#logs + 1] = line
	end,
	json = { decode = function() return {} end },
}

-- ── cola llena: no deja la orden muda ────────────────────────────────

local silencios = 0
for _ = 1, cli.MAX_PENDING do
	cli.json("kanban", { "x" }, function() silencios += 1 end)
end
check("launch: llena la cola hasta MAX_PENDING",
	cli.pendingCount() == cli.MAX_PENDING, cli.pendingCount())
check("launch: lo encolado no llama al callback todavía", silencios == 0, silencios)

local aviso = nil
cli.json("kanban", { "x" }, function(_value: any, err: string?) aviso = err end)
check("launch: cola llena llama al callback", aviso == "cola de procesos llena", aviso)
check("launch: cola llena no crece", cli.pendingCount() == cli.MAX_PENDING, cli.pendingCount())

-- ── descarte por MAX_ATTEMPTS: el llamador se entera ─────────────────

cli.pending = {}
local descartados = {}
cli.text("kanban", { "y" }, function(_value: any, err: string?)
	descartados[#descartados + 1] = err
end)
check("pump: la orden entra en la cola", cli.pendingCount() == 1, cli.pendingCount())

for _ = 1, cli.MAX_ATTEMPTS - 1 do
	cli.pump()
end
check("pump: reintenta hasta el límite sin descartar",
	cli.pendingCount() == 1 and #descartados == 0, cli.pendingCount())

cli.pump()
check("pump: al llegar a MAX_ATTEMPTS descarta", cli.pendingCount() == 0, cli.pendingCount())
check("pump: el descarte llama al callback", #descartados == 1, #descartados)
check("pump: el descarte llega con motivo",
	descartados[1] ~= nil and string.find(tostring(descartados[1]), "descartado", 1, true) ~= nil,
	descartados[1])
check("pump: deja rastro en el log",
	logs[#logs] ~= nil and string.find(logs[#logs], "descartado", 1, true) ~= nil, logs[#logs])

-- ── pump vacío ───────────────────────────────────────────────────────

check("pump: cola vacía no arranca nada", cli.pump() == 0)

-- ── quote: espacios y comillas simples ───────────────────────────────

check("quote: envuelve el string en comillas simples", cli.quote("a b") == "'a b'", cli.quote("a b"))
check("quote: escapa la comilla simple", cli.quote("O'Brien") == "'O'\\''Brien'", cli.quote("O'Brien"))
check("quote: string vacío queda como ''", cli.quote("") == "''", cli.quote(""))

-- ── exit code y stdout vacío ─────────────────────────────────────────

cli.pending = {}
local comandos = {}
local ultimo_cb: any = nil
noctalia.runAsync = function(cmd: string, cb: any): boolean
	comandos[#comandos + 1] = cmd
	ultimo_cb = cb
	return true
end
noctalia.json.decode = function(texto: string): any
	if texto == '{"a":1}' then return { a = 1 } end
	if texto == '{"error":"motivo del gh"}' then return { error = "motivo del gh" } end
	if texto == '{"output":"detalle"}' then return { output = "detalle" } end
	return nil
end

local r = {}
local function jsonbin(result: any): any
	r = {}
	cli.jsonBin("gh", { "x" }, function(value: any, err: string?)
		r.value = value
	r.err = err
	end)
	ultimo_cb(result)
	return r
end

local vacio = jsonbin({ exitCode = 0, stdout = "", stderr = "" })
check("jsonBin: exit 0 con stdout vacío avisa y reintenta",
	vacio.value == nil and vacio.err == "respuesta vacía (se reintenta)", vacio.err)
local fallo = jsonbin({ exitCode = 7, stdout = "", stderr = "" })
check("jsonBin: exit != 0 sin stderr reporta el código",
	fallo.value == nil and fallo.err == "exit 7", fallo.err)
local motivo_json = jsonbin({ exitCode = 1, stdout = '{"error":"motivo del gh"}', stderr = "" })
check("jsonBin: exit != 0 lee el motivo del stdout",
	motivo_json.err == "motivo del gh", motivo_json.err)
local ok_json = jsonbin({ exitCode = 0, stdout = '{"a":1}', stderr = "" })
check("jsonBin: exit 0 decodifica el stdout",
	ok_json.err == nil and type(ok_json.value) == "table" and ok_json.value.a == 1)
local roto = jsonbin({ exitCode = 0, stdout = "nope", stderr = "" })
check("jsonBin: stdout que no es JSON es respuesta inválida",
	roto.err == "respuesta invalida", roto.err)

local texto = {}
cli.textBin("gh", { "x" }, function(value: any, err: string?)
	texto.value = value
	texto.err = err
end)
ultimo_cb({ exitCode = 0, stdout = "", stderr = "" })
check("textBin: exit 0 con stdout vacío entrega string vacío",
	texto.value == "" and texto.err == nil, texto.err)
local texto_fallo = {}
cli.textBin("gh", { "x" }, function(value: any, err: string?)
	texto_fallo.value = value
	texto_fallo.err = err
end)
ultimo_cb({ exitCode = 3, stdout = '{"output":"detalle"}', stderr = "" })
check("textBin: exit != 0 lee el motivo del stdout", texto_fallo.err == "detalle", texto_fallo.err)

-- El comando que llega al host cita cada argumento.
cli.json("kanban", { "a b" }, function() end)
check("build: cita los argumentos con espacios",
	comandos[#comandos] == "b3l0w kanban 'a b'", comandos[#comandos])

local json_vacio = {}
cli.json("kanban", { "x" }, function(value: any, err: string?)
	json_vacio.value = value
	json_vacio.err = err
end)
ultimo_cb({ exitCode = 0, stdout = "", stderr = "" })
check("json: exit 0 con stdout vacío es respuesta inválida",
	json_vacio.err == "respuesta invalida", json_vacio.err)

print("")
print(tostring(passed) .. " ok, " .. tostring(failed) .. " fallidos")
if failed > 0 then
	error(tostring(failed) .. " checks fallidos")
end
