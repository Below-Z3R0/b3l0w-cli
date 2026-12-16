--!nocheck
-- Spec de regresiones del bloque back: watchdog, decodes y ping.
--
-- Enganchado en `all` y `service`: cada caso afirma el contrato que dejó el
-- review-loop (57adabc). Antes vivían acá los tres huecos del tester; ahora
-- son regresiones que no pueden volver.

local checks = 0
local failures = 0

local function fail(label, detail)
	failures += 1
	print("FALLA: " .. label .. (detail and (": " .. detail) or ""))
end

local function eq(actual, expected, label)
	checks += 1
	if actual ~= expected then
		fail(label, "esperaba " .. tostring(expected) .. ", obtuve " .. tostring(actual))
	end
end

local function ok(condition, label)
	checks += 1
	if not condition then
		fail(label, nil)
	end
end

-- ── el reloj falso ─────────────────────────────────────────────────────────
--
-- El contrato del poll trabado se mide en segundos (patrón tailnet:
-- generación + STUCK_MS = 20 s), así que el reloj tiene que avanzar a mano.
-- `os` es una tabla de sólo lectura: se reemplaza entera y se restaura al final.

local real_os = os
local clock = real_os.time()

os = setmetatable({
	time = function()
		return clock
	end,
	date = function(format: string, stamp: number?)
		return real_os.date(format, stamp)
	end,
	clock = function()
		return clock
	end,
}, { __index = real_os })

-- ── fixtures ──────────────────────────────────────────────────────────────

local TS_BODY = '{"BackendState":"Running","Self":{"HostName":"b3low","DNSName":"b3low.tail.ts.net.","TailscaleIPs":["100.64.0.1"],"Online":true,"CurAddr":"192.168.1.12:41641"},"Peer":{}}'

local PREFS_BODY = '{"accept-dns":true,"accept-routes":false,"exit-node":"","advertise-routes":"10.0.0.0/24","shields-up":false}'

-- ── el host falso ─────────────────────────────────────────────────────────

local host = {
	runs = {},
	published = {},
	notices = {},
	errors = {},
	decode_throws = false,
	auto = false,
}

local function install_host(opts)
	opts = opts or {}
	host.runs = {}
	host.published = {}
	host.notices = {}
	host.errors = {}
	host.decode_throws = opts.decode_throws == true
	host.auto = opts.auto == true
	clock = real_os.time()
	noctalia.runAsync = function(command: string, cb: any)
		table.insert(host.runs, { command = command, cb = cb, done = false })
		if host.auto then
			local stdout = ""
			if string.find(command, "tailscale status --json", 1, true) ~= nil then
				stdout = TS_BODY .. "\n@@IP4\n100.64.0.1\n"
			else
				stdout = "active=active\nprefs=" .. PREFS_BODY .. "\n@@LOG\n"
			end
			cb({ exitCode = 0, stdout = stdout, stderr = "" })
		end
		return true
	end
	noctalia.json = {
		encode = function()
			return "{}"
		end,
		decode = function(text: string)
			if host.decode_throws then
				error("decode: JSON invalido")
			end
			return nil
		end,
	}
	noctalia.state.set = function(key: string, value: any)
		host.published[key] = value
	end
	noctalia.log = function(_: string) end
	noctalia.notify = function(_: string, body: string)
		table.insert(host.notices, body)
	end
	noctalia.notifyError = function(_: string, body: string)
		table.insert(host.errors, body)
	end
	noctalia.openSettings = function() end
	noctalia.commandExists = function()
		return true
	end
	noctalia.getConfig = function()
		return nil
	end
	noctalia.setUpdateInterval = function() end
	noctalia.readFile = function()
		return nil
	end
	noctalia.writeFile = function()
		return true
	end
	noctalia.pluginDataDir = function()
		return "/tmp/b3l0w-net-stub"
	end
	noctalia.tr = function(key: string)
		return tostring(key)
	end
	for key in pairs(watchers) do
		watchers[key] = {}
	end
end

local function new_service(opts)
	install_host(opts)
	return net_service()
end

local function request(payload: any)
	fire(keys.request, payload)
end

local function runs_with(needle: string): { string }
	local out = {}
	for _, job in ipairs(host.runs) do
		if string.find(job.command, needle, 1, true) ~= nil then
			table.insert(out, job.command)
		end
	end
	return out
end

-- ── P1 (S4): un poll trabado libera el busy a los 30 s ───────────────────
--
-- Contrato: un `run` cuyo callback nunca llega no puede dejar el poller
-- trabado. La generación descarta el callback tardío y `STUCK_SECONDS = 30`
-- libera el busy y drena la cola.

do
	local service = new_service({})
	request({ action = "refresh", nonce = "s4" })
	ok(#host.runs >= 1, "P1: el poll abrió un proceso")
	eq(host.published[keys.status].busy, true, "P1: con el callback perdido el service queda busy")

	-- El request siguiente queda en la cola del service ocupado.
	request({ action = "netcheck", nonce = "s4b" })
	eq(#host.runs, 1, "P1: el request encolado no corre mientras el service está busy")

	-- A los 29 s el trabajo sigue en vuelo: el watchdog todavía no dispara.
	clock = clock + 29
	service.update()
	eq(host.published[keys.status].busy, true, "P1: a los 29 s el trabajo sigue en vuelo")

	-- Al segundo 30 el watchdog libera el trabajo viejo y drena la cola.
	clock = clock + 1
	service.update()
	ok(#host.runs > 1, "P1: a los 30 s el watchdog abre un proceso nuevo")
	eq(#runs_with("tailscale netcheck"), 1, "P1: el request encolado corre después de recuperar")
	eq(host.published[keys.status].busy, true, "P1: el trabajo encolado queda en vuelo")

	-- El callback tardío del proceso viejo no puede cerrar el trabajo nuevo
	-- (puede terminar su propia secuencia; el próximo poll pisa el dato).
	host.runs[1].cb({ exitCode = 0, stdout = "", stderr = "" })
	eq(host.published[keys.status].busy, true, "P1: el callback viejo no cierra el trabajo nuevo")
end

-- ── P2 (S6): destinos de ping que no son direcciones ─────────────────────
--
-- Contrato: un destino que no es IPv4, IPv6 ni hostname no corre proceso y
-- avisa el error. El regex de IPv6 (`^[%x:%.]+$`) acepta cualquier cosa con
-- dígitos y puntos, así que "1.2.3" pasa como IPv6; y el de IPv4 no chequea
-- el rango de los octetos, así que "999.999.999.999" pasa como IPv4.

do
	local service = new_service({})
	request({ action = "ping", ip = "1.2.3", nonce = "p1" })
	eq(#runs_with("tailscale ping"), 0, "P2: '1.2.3' no corre proceso")
	eq(#host.errors, 1, "P2: '1.2.3' avisa el error de destino")
end

do
	local service = new_service({})
	request({ action = "ping", ip = "999.999.999.999", nonce = "p2" })
	eq(#runs_with("tailscale ping"), 0, "P2: '999.999.999.999' no corre proceso")
	eq(#host.errors, 1, "P2: '999.999.999.999' avisa el error de destino")
end

-- ── P3 (S1): onIpc sin pcall alrededor del decode ─────────────────────────
--
-- Contrato: un payload roto no puede tirar el handler de IPC. `store.luau`
-- ya está endurecido con `pcall` (R01), pero `service.luau` llama al decode
-- sin protección: si el decode del host lanza, el error sale del handler.

do
	local service = new_service({ decode_throws = true })
	local alive = pcall(service.onIpc, "evento-desconocido", "{esto no es json")
	eq(alive, true, "P3: onIpc con un decode que lanza no propaga el error")
end

-- ── P4 (S11): el probe de Tailscale sin pcall alrededor del decode ────────
--
-- Contrato: un JSON de Tailscale roto deja `ts.err` y `ok = false`, sin
-- lanzar. El decode del probe tampoco está protegido y, además, el error
-- deja el poll a medio camino: `finish()` nunca llega y el busy queda prendido.

do
	local service = new_service({ auto = true, decode_throws = true })
	local alive = pcall(function()
		request({ action = "refresh", nonce = "p4" })
	end)
	eq(alive, true, "P4: el probe con un decode que lanza no propaga el error")
	eq(host.published[keys.status].busy, false, "P4: el poll que lanzó igual termina y libera el busy")
	local ts = host.published[keys.state] and host.published[keys.state].ts
	ok(ts ~= nil and ts.ok == false, "P4: el probe publica ts.err en vez de lanzar")
end

os = real_os

print("checks: " .. tostring(checks))
print("fallas: " .. tostring(failures))
