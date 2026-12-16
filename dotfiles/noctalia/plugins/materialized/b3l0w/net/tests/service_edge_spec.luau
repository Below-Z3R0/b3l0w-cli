--!nocheck
-- Spec de borde del bloque back: el service real con un host falso.
--
-- El runner inlina `lib/**` y el service (como fábrica `net_service`), así que
-- acá el service es el de verdad: cada `net_service()` devuelve una instancia
-- nueva con su propio estado, su cola y su busy.
--
-- El host falso es el de service_spec con dos agregados: los procesos quedan
-- pendientes hasta que el spec los termina, y el decode puede fallar como lo
-- hace el host real.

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

local function has(text, needle, label)
	checks += 1
	if type(text) ~= "string" or string.find(text, needle, 1, true) == nil then
		fail(label, "no encontre " .. tostring(needle) .. " en " .. tostring(text))
	end
end

-- Las claves de una tabla, ordenadas: para comparar shapes exactos.
local function shape(value): string
	local out = {}
	for key in pairs(value) do
		out[#out + 1] = tostring(key)
	end
	table.sort(out)
	return table.concat(out, ",")
end

-- ── fixtures ──────────────────────────────────────────────────────────────

local TS_BODY = '{"BackendState":"Running","Self":{"HostName":"b3low","DNSName":"b3low.tail.ts.net.","TailscaleIPs":["100.64.0.1","fd7a::1"],"Online":true,"CurAddr":"192.168.1.12:41641"},"Peer":{"peer1":{"HostName":"nas","DNSName":"nas.tail.ts.net.","OS":"linux","TailscaleIPs":["100.64.0.2"],"Online":true,"CurAddr":"192.168.1.20:41641","LastSeen":"2026-01-01T00:00:00Z"},"peer2":{"HostName":"phone","DNSName":"phone.tail.ts.net.","OS":"android","TailscaleIPs":["100.64.0.3"],"Online":false,"Relay":"mia","CurAddr":""}}}'

local TS_TABLE = {
	BackendState = "Running",
	Self = {
		HostName = "b3low",
		DNSName = "b3low.tail.ts.net.",
		TailscaleIPs = { "100.64.0.1", "fd7a::1" },
		Online = true,
		CurAddr = "192.168.1.12:41641",
	},
	Peer = {
		peer1 = {
			HostName = "nas",
			DNSName = "nas.tail.ts.net.",
			OS = "linux",
			TailscaleIPs = { "100.64.0.2" },
			Online = true,
			CurAddr = "192.168.1.20:41641",
			LastSeen = "2026-01-01T00:00:00Z",
		},
		peer2 = {
			HostName = "phone",
			DNSName = "phone.tail.ts.net.",
			OS = "android",
			TailscaleIPs = { "100.64.0.3" },
			Online = false,
			Relay = "mia",
			CurAddr = "",
		},
	},
}

local PREFS_BODY = '{"accept-dns":true,"accept-routes":false,"exit-node":"","advertise-routes":"10.0.0.0/24","shields-up":false}'

local PREFS_TABLE = {
	["accept-dns"] = true,
	["accept-routes"] = false,
	["exit-node"] = "",
	["advertise-routes"] = "10.0.0.0/24",
	["shields-up"] = false,
}

-- El bloque `clave=valor` de Sunshine con el log del encoder y de la sesión.
local function sun_output(state: string, prefs: string): string
	return table.concat({
		"active=" .. state,
		"substate=running",
		"nrestarts=1",
		"ports=:47984 :47989 :47990 ",
		"established=1",
		"http=401",
		"capture=wlr",
		"output=DP-1",
		"encoder=vaapi",
		"outputs=DP-1,HDMI-A-1",
		"localip=192.168.1.18/24",
		"prefs=" .. prefs,
		"serve=",
		"@@LOG",
		"[2026-01-01 10:00:00] Found H.264 encoder: h264_vaapi [vaapi]",
		"[2026-01-01 10:00:00] CLIENT CONNECTED",
	}, "\n")
end

-- ── el host falso ─────────────────────────────────────────────────────────

local host = {
	runs = {},
	published = {},
	notices = {},
	errors = {},
	logs = {},
	opens = 0,
	sun = "active",
	prefs = PREFS_BODY,
	prefs_table = PREFS_TABLE,
	decode_throws = false,
	auto = false,
}

-- La respuesta de cada comando del probe: la misma tabla que usa el service.
local function answer(command: string)
	if string.find(command, "tailscale status --json", 1, true) ~= nil then
		return { code = 0, stdout = TS_BODY .. "\n@@IP4\n100.64.0.1\n" }
	end
	if string.find(command, "systemctl --user is-active", 1, true) ~= nil then
		return { code = 0, stdout = sun_output(host.sun, host.prefs) }
	end
	if string.find(command, "tailscale netcheck", 1, true) ~= nil then
		return { code = 0, stdout = "Report:\n\t* UDP: true\n\t* Nearest DERP: mia\n" }
	end
	if string.find(command, "tailscale ping", 1, true) ~= nil then
		return { code = 0, stdout = "pong from 100.64.0.2 (nas) via 192.168.1.20:41641 in 12ms\n" }
	end
	if string.find(command, "tailscale set", 1, true) ~= nil then
		return { code = 0, stdout = "" }
	end
	if string.find(command, "systemctl --user reset-failed", 1, true) ~= nil then
		return { code = 0, stdout = "" }
	end
	if string.find(command, "xdg-open", 1, true) ~= nil then
		return { code = 0, stdout = "" }
	end
	return nil
end

-- Instala el host falso y limpia lo que el service había publicado.
local function install_host(opts)
	opts = opts or {}
	host.runs = {}
	host.published = {}
	host.notices = {}
	host.errors = {}
	host.logs = {}
	host.opens = 0
	host.sun = opts.sun or "active"
	host.prefs = opts.prefs or PREFS_BODY
	host.prefs_table = opts.prefs_table or PREFS_TABLE
	host.decode_throws = opts.decode_throws == true
	host.auto = opts.auto == true
	noctalia.runAsync = function(command: string, cb: any)
		local job = { command = command, cb = cb, done = false }
		table.insert(host.runs, job)
		if host.auto then
			local reply = answer(command)
			if reply ~= nil then
				job.done = true
				cb({
					exitCode = reply.code,
					stdout = reply.stdout,
					stderr = reply.stderr or "",
				})
			end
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
			local clean = fmt.trim(text)
			if clean == fmt.trim(TS_BODY) then
				return TS_TABLE
			end
			if clean == fmt.trim(host.prefs) then
				return host.prefs_table
			end
			return nil
		end,
	}
	noctalia.state.set = function(key: string, value: any)
		host.published[key] = value
	end
	noctalia.log = function(message: string)
		table.insert(host.logs, message)
	end
	noctalia.notify = function(_: string, body: string)
		table.insert(host.notices, body)
	end
	noctalia.notifyError = function(_: string, body: string)
		table.insert(host.errors, body)
	end
	noctalia.openSettings = function()
		host.opens += 1
	end
	noctalia.commandExists = function()
		return opts.cli ~= false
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

-- Crea un service nuevo con el host falso ya instalado.
local function new_service(opts)
	install_host(opts)
	return net_service()
end

-- Un request del panel: el panel escribe en la clave y el service lo mira.
local function request(payload: any)
	fire(keys.request, payload)
end

-- Termina el proceso pendiente `index` con una respuesta.
local function finish(index: number, code: number, stdout: string, stderr: string?)
	local job = host.runs[index]
	if job == nil or job.done then
		return
	end
	job.done = true
	job.cb({
		exitCode = code,
		stdout = stdout,
		stderr = stderr or "",
	})
end

-- Los comandos que matchean un texto: para afirmar sobre un camino y no sobre
-- el total de procesos (un set_pref además dispara un probe de Tailscale).
local function runs_with(needle: string): { string }
	local out = {}
	for _, job in ipairs(host.runs) do
		if string.find(job.command, needle, 1, true) ~= nil then
			table.insert(out, job.command)
		end
	end
	return out
end

-- ── S1: onIpc con el payload roto ─────────────────────────────────────────

do
	local service = new_service({})
	local alive = pcall(service.onIpc, "evento-desconocido", "{esto no es json")
	eq(alive, true, "S1: onIpc con JSON roto no lanza")
	eq(#host.errors, 1, "S1: el JSON roto deja un error visible")
	eq(host.errors[1], "panel.unknown_action", "S1: el texto del error visible")
	ok(#host.logs > 0, "S1: el JSON roto queda en el log")
	eq(#host.runs, 0, "S1: el JSON roto no corre ningun proceso")
end

do
	local service = new_service({})
	local alive = pcall(service.onIpc, "refresh", "{esto no es json")
	eq(alive, true, "S1: onIpc con JSON roto no lanza ni con evento conocido")
	eq(#host.runs, 1, "S1: sin action el evento hace de action (paridad)")
	has(host.runs[1].command, "tailscale status --json", "S1: el evento dispara el poll")
end

do
	local service = new_service({})
	local alive = pcall(service.onIpc, "evento-desconocido", "")
	eq(alive, true, "S1: onIpc con payload vacio no lanza")
	eq(#host.errors, 1, "S1: el payload vacio deja un error visible")
end

do
	local service = new_service({})
	local alive = pcall(service.onIpc, "evento-desconocido", { valor = 1 })
	eq(alive, true, "S1: onIpc con tabla no lanza")
	eq(#host.errors, 1, "S1: una tabla sin action cae en la accion desconocida")
end

-- ── S2: el dedupe por nonce ──────────────────────────────────────────────

do
	local service = new_service({})
	request({ action = "open_settings", nonce = "n1" })
	request({ action = "open_settings", nonce = "n1" })
	eq(host.opens, 1, "S2: el mismo nonce hace un solo dispatch")
	request({ action = "open_settings", nonce = "n2" })
	eq(host.opens, 2, "S2: un nonce distinto hace otro dispatch")
end

do
	local service = new_service({})
	request({ action = "open_settings", nonce = "" })
	request({ action = "open_settings", nonce = "" })
	eq(host.opens, 2, "S2: sin nonce no hay dedupe")
end

-- ── S3: la cola nunca descarta ───────────────────────────────────────────

do
	local service = new_service({})
	request({ action = "netcheck", nonce = "q1" })
	eq(#host.runs, 1, "S3: la primera accion abre un proceso")
	request({ action = "ping", ip = "100.64.0.2", nonce = "q2" })
	eq(#host.runs, 1, "S3: la segunda accion espera con el service ocupado")
	eq(host.published[keys.status].busy, true, "S3: el service queda busy")
	finish(1, 0, "Report:\n\t* UDP: true\n")
	eq(#host.runs, 2, "S3: la segunda accion corre al terminar la primera")
	has(host.runs[2].command, "tailscale ping", "S3: la accion encolada es la que se pidio")
	eq(host.published[keys.status].busy, true, "S3: la segunda accion toma el busy")
	finish(2, 0, "pong from 100.64.0.2 (nas) via 192.168.1.20:41641 in 12ms\n")
	eq(host.published[keys.status].busy, false, "S3: terminada la segunda, el service queda libre")
end

do
	local service = new_service({})
	request({ action = "netcheck", nonce = "q1" })
	request({ action = "ping", ip = "100.64.0.2", nonce = "q2" })
	request({ action = "open_web", nonce = "q3" })
	eq(#host.runs, 1, "S3: solo corre el primero")
	finish(1, 0, "Report:\n\t* UDP: true\n")
	eq(#host.runs, 2, "S3: la cola corre el segundo")
	has(host.runs[2].command, "tailscale ping", "S3: la cola respeta el orden")
	finish(2, 0, "pong from 100.64.0.2 (nas) via 192.168.1.20:41641 in 12ms\n")
	eq(#host.runs, 3, "S3: la cola corre el tercero al final")
	has(host.runs[3].command, "xdg-open", "S3: el tercero de la cola tambien corrio")
end

-- ── S5: paridad de las 12 acciones ───────────────────────────────────────

do
	local service = new_service({ auto = true })
	request({ action = "refresh", nonce = "a1" })
	eq(#runs_with("tailscale status --json"), 1, "S5: refresh sondea Tailscale")
	eq(#runs_with("systemctl --user is-active"), 1, "S5: refresh sondea Sunshine")
	eq(host.published[keys.status].busy, false, "S5: refresh termina y libera el busy")
end

do
	local service = new_service({ auto = true })
	request({ action = "netcheck", nonce = "a2" })
	eq(#runs_with("tailscale netcheck"), 1, "S5: netcheck corre el netcheck")
	has(runs_with("tailscale netcheck")[1], "timeout 25", "S5: netcheck con timeout 25")
	eq(host.published[keys.netcheck].running, false, "S5: netcheck publica el resultado")
end

do
	local service = new_service({ auto = true })
	request({ action = "ping", ip = "100.64.0.2", nonce = "a3" })
	has(runs_with("tailscale ping")[1], "timeout 10 tailscale ping -c 3", "S5: ping con timeout 10 y -c 3")
	eq(host.published[keys.ping].ok, true, "S5: ping publica el resultado")
end

do
	local service = new_service({ auto = true })
	request({ action = "open_web", nonce = "a4" })
	has(runs_with("xdg-open")[1], "https://127.0.0.1:47990", "S5: open_web abre el panel web")
end

do
	local service = new_service({ auto = true })
	request({ action = "open_settings", nonce = "a5" })
	eq(host.opens, 1, "S5: open_settings abre los ajustes")
	eq(#host.runs, 0, "S5: open_settings no corre procesos")
end

do
	local service = new_service({ auto = true })
	request({ action = "set_pref", key = "accept-dns", value = "false", nonce = "a6" })
	has(runs_with("tailscale set")[1], "tailscale set --'accept-dns=false'", "S5: set_pref arma clave=valor")
end

do
	local service = new_service({ auto = true })
	request({ action = "refresh", nonce = "a7" })
	request({ action = "toggle_exit_node", node = "peer1", nonce = "a7b" })
	has(runs_with("tailscale set")[1], "exit-node=peer1", "S5: toggle_exit_node manda el id del peer")
end

do
	local service = new_service({ auto = true })
	request({ action = "refresh", nonce = "a8" })
	request({ action = "toggle_dns", nonce = "a8b" })
	has(runs_with("tailscale set")[1], "accept-dns=false", "S5: toggle_dns invierte accept-dns")
end

do
	local service = new_service({ auto = true })
	request({ action = "refresh", nonce = "a9" })
	request({ action = "toggle_routes", nonce = "a9b" })
	has(runs_with("tailscale set")[1], "accept-routes=true", "S5: toggle_routes invierte accept-routes")
end

do
	local service = new_service({ auto = true })
	request({ action = "list_exit_nodes", nonce = "a10" })
	eq(#host.runs, 0, "S5: list_exit_nodes no corre procesos")
	eq(type(host.published[keys.exit_nodes]), "table", "S5: list_exit_nodes publica la lista")
end

do
	local service = new_service({ auto = true })
	request({ action = "screen", tab = "sunshine", nonce = "a11" })
	eq(host.published[keys.screen].tab, "sunshine", "S5: screen guarda la pestana")
end

do
	local service = new_service({ auto = true })
	request({ action = "reset_failed", nonce = "a12" })
	eq(#runs_with("reset-failed"), 0, "S5: reset_failed sin unit failed no corre procesos")
	eq(host.notices[1], "service.reset_needs_failed", "S5: reset_failed avisa que hace falta failed")
end

do
	local service = new_service({ auto = true })
	request({ action = "accion-inventada", nonce = "a13" })
	eq(#host.errors, 1, "S5: la accion desconocida avisa")
	eq(host.errors[1], "panel.unknown_action", "S5: texto de la accion desconocida")
	eq(#host.runs, 0, "S5: la accion desconocida no corre procesos")
end

-- ── S6: destinos de ping invalidos ───────────────────────────────────────

for _, target in ipairs({ "", "-x", "--help", "mi-nodo con espacios", "nas; rm -rf /" }) do
	local service = new_service({ auto = true })
	request({ action = "ping", ip = target, nonce = "p" .. target })
	eq(#runs_with("tailscale ping"), 0, "S6: el destino invalido no corre proceso: " .. target)
	eq(#host.errors, 1, "S6: el destino invalido avisa: " .. target)
	eq(host.errors[1], "service.error.ping_target", "S6: texto del error de destino: " .. target)
end

do
	local service = new_service({ auto = true })
	request({ action = "ping", nonce = "p-sin-ip" })
	eq(#runs_with("tailscale ping"), 0, "S6: ping sin ip no corre proceso")
	eq(#host.errors, 1, "S6: ping sin ip avisa")
end

-- ── S7: los valores van quotados ─────────────────────────────────────────

do
	eq(fmt.quote("a'b"), "'a'\\''b'", "S7: fmt.quote escapa la comilla simple")
	eq(fmt.quote("con espacios"), "'con espacios'", "S7: fmt.quote entrecomilla los espacios")
end

do
	local service = new_service({ auto = true })
	request({ action = "set_pref", key = "exit-node", value = "nodo 'raro' con espacios", nonce = "s1" })
	has(
		runs_with("tailscale set")[1],
		"tailscale set --'exit-node=nodo '\\''raro'\\'' con espacios'",
		"S7: set_pref quota el valor con comillas y espacios"
	)
end

do
	local service = new_service({ auto = true })
	request({ action = "ping", ip = "mi-nodo", nonce = "s2" })
	has(runs_with("tailscale ping")[1], "tailscale ping -c 3 'mi-nodo'", "S7: ping quota el destino")
end

-- ── S8: reset_failed solo con el unit en failed ──────────────────────────

do
	local service = new_service({ auto = true })
	request({ action = "refresh", nonce = "r1" })
	eq(host.published[keys.state].sun.state, "active", "S8: el probe deja el unit activo")
	request({ action = "reset_failed", nonce = "r2" })
	eq(#runs_with("reset-failed"), 0, "S8: con el unit activo no corre ningun proceso")
	eq(host.notices[1], "service.reset_needs_failed", "S8: avisa que hace falta failed")
end

do
	local service = new_service({ auto = true, sun = "failed" })
	request({ action = "refresh", nonce = "r3" })
	eq(host.published[keys.state].sun.state, "failed", "S8: el probe deja el unit en failed")
	request({ action = "reset_failed", nonce = "r4" })
	eq(#runs_with("reset-failed"), 1, "S8: con el unit failed corre el comando")
	has(runs_with("reset-failed")[1], "systemctl --user reset-failed", "S8: el comando hace reset-failed")
	has(runs_with("reset-failed")[1], "systemctl --user start", "S8: el comando hace start")
end

-- ── S9: toggle_exit_node con y sin exit node activo ──────────────────────

do
	local service = new_service({ auto = true })
	request({ action = "refresh", nonce = "e1" })
	eq(host.published[keys.state].prefs["exit-node"], "", "S9: sin exit node activo la preferencia esta vacia")
	request({ action = "toggle_exit_node", node = "peer1", nonce = "e2" })
	has(runs_with("tailscale set")[1], "exit-node=peer1", "S9: sin exit node activo manda el id")
end

do
	local active = '{"accept-dns":true,"accept-routes":false,"exit-node":"peer9","advertise-routes":"10.0.0.0/24","shields-up":false}'
	local active_table = {
		["accept-dns"] = true,
		["accept-routes"] = false,
		["exit-node"] = "peer9",
		["advertise-routes"] = "10.0.0.0/24",
		["shields-up"] = false,
	}
	local service = new_service({ auto = true, prefs = active, prefs_table = active_table })
	request({ action = "refresh", nonce = "e3" })
	eq(host.published[keys.state].prefs["exit-node"], "peer9", "S9: el probe ve el exit node activo")
	request({ action = "toggle_exit_node", node = "peer1", nonce = "e4" })
	has(runs_with("tailscale set")[1], "exit-node='", "S9: con exit node activo manda exit-node vacio")
end

-- ── S10: la lista de exit nodes ───────────────────────────────────────────

do
	local service = new_service({ auto = true })
	request({ action = "refresh", nonce = "x1" })
	local peers = host.published[keys.state].ts.peers
	request({ action = "list_exit_nodes", nonce = "x2" })
	local lista = host.published[keys.exit_nodes]
	eq(#lista, 1, "S10: solo los peers online con id")
	eq(lista[1].id, "peer1", "S10: el id del peer online")
	eq(lista[1].name, "nas", "S10: el nombre del peer online")
	eq(host.published[keys.state].ts.peers, peers, "S10: la lista no cambia los peers del estado")
	eq(host.published[keys.state].prefs["accept-dns"], true, "S10: la lista no cambia las preferencias")
end

-- ── S11: el probe de Tailscale con salidas hostiles ──────────────────────

do
	local service = new_service({})
	request({ action = "refresh", nonce = "t1" })
	finish(1, 1, "", "boom: tailscale no arranca")
	finish(2, 0, sun_output("active", PREFS_BODY))
	local ts = host.published[keys.state].ts
	eq(ts.ok, false, "S11: la salida rota no es ok")
	ok(ts.err ~= nil, "S11: la salida rota deja error visible")
	eq(host.published[keys.status].busy, false, "S11: el poll roto igual termina")
end

do
	local service = new_service({})
	request({ action = "refresh", nonce = "t2" })
	finish(1, 0, "", "")
	finish(2, 0, sun_output("active", PREFS_BODY))
	local ts = host.published[keys.state].ts
	eq(ts.ok, false, "S11: la salida vacia no es ok")
	ok(ts.err ~= nil, "S11: la salida vacia deja error visible")
end

do
	local service = new_service({ cli = false })
	local alive = pcall(function()
		request({ action = "refresh", nonce = "t3" })
	end)
	eq(alive, true, "S11: sin CLI el probe no lanza")
	eq(#runs_with("tailscale status --json"), 0, "S11: sin CLI no corre el proceso de Tailscale")
	eq(host.published[keys.state].ts.ok, false, "S11: sin CLI no es ok")
	eq(host.published[keys.state].ts.err, "service.error.ts_missing", "S11: sin CLI el error es visible")
end

-- ── S12: el probe de Sunshine ─────────────────────────────────────────────

do
	local service = new_service({ auto = true })
	request({ action = "refresh", nonce = "u1" })
	local state = host.published[keys.state]
	eq(state.sun.ports.count, 3, "S12: cuenta los puertos")
	eq(#state.sun.outputs, 2, "S12: los outputs vienen separados por coma")
	eq(state.sun.outputs[2], "HDMI-A-1", "S12: el segundo output")
	eq(state.sun.encoder.h264, "h264_vaapi", "S12: el encoder del log")
	eq(state.sun.conf.capture, "wlr", "S12: la captura de la config")
	eq(state.local_ip, "192.168.1.18", "S12: la IPv4 local va sin mascara")
	eq(state.prefs["accept-dns"], true, "S12: las preferencias de Tailscale")
	eq(state.prefs["advertise-routes"], "10.0.0.0/24", "S12: las rutas anunciadas")
end

do
	local service = new_service({})
	request({ action = "refresh", nonce = "u2" })
	finish(1, 0, TS_BODY .. "\n@@IP4\n100.64.0.1\n")
	finish(2, 0, "")
	local state = host.published[keys.state]
	eq(state.sun.state, "unknown", "S12: la salida vacia deja el estado desconocido")
	eq(state.sun.ports.count, 0, "S12: la salida vacia no cuenta puertos")
	eq(#state.sun.outputs, 0, "S12: la salida vacia no lista outputs")
	eq(state.local_ip, "", "S12: la salida vacia no inventa una IP")
end

-- ── S13: el store con el host roto ───────────────────────────────────────

do
	local saved = nil
	noctalia.pluginDataDir = function()
		return "/data"
	end
	noctalia.writeFile = function(_: string, text: string)
		saved = text
		return false
	end
	eq(store.save("roto.json", { version = 1 }), false, "S13: save con writeFile=false falla")
	noctalia.writeFile = function(_: string, text: string)
		saved = text
		return true
	end
	eq(store.save("ok.json", { version = 1 }), true, "S13: save con writeFile=true escribe")
	noctalia.pluginDataDir = function()
		return ""
	end
	eq(store.save("ok.json", { version = 1 }), false, "S13: save sin directorio no escribe")
	eq(store.load("ok.json"), nil, "S13: load sin directorio no lee")
	noctalia.pluginDataDir = function()
		return "/tmp/b3l0w-net-stub"
	end
	ok(saved ~= nil, "S13: el contenido guardado llega al host")
end

-- ── S14: los shapes publicados y las fases ────────────────────────────────

do
	local service = new_service({ auto = true })
	local state = host.published[keys.state]
	local status = host.published[keys.status]
	ok(state ~= nil, "S14: el service publica el estado")
	ok(status ~= nil, "S14: el service publica el status")
	eq(shape(state), "at,local_ip,phase,prefs", "S14: el estado sin probes tiene las claves exactas")
	eq(shape(status), "at,backend,busy,peersOnline,peersTotal,phase,relayed,sunOk,sunState,tsOk", "S14: el status tiene las claves exactas")
	eq(status.busy, false, "S14: el status arranca sin busy")
	eq(status.backend, "unknown", "S14: sin datos el backend es unknown")
	eq(status.peersOnline, 0, "S14: sin datos no hay peers online")
	eq(status.sunState, "unknown", "S14: sin datos Sunshine es unknown")
end

do
	local service = new_service({ auto = true })
	request({ action = "refresh", nonce = "ph1" })
	local state = host.published[keys.state]
	eq(shape(state), "at,local_ip,phase,prefs,sun,ts", "S14: con los dos probes el estado tiene las claves exactas")
	eq(state.phase, "ready", "S14: con los dos probes la fase es ready")
	local status = host.published[keys.status]
	eq(status.tsOk, true, "S14: el status dice que Tailscale esta bien")
	eq(status.peersOnline, 1, "S14: el status cuenta los peers online")
	eq(status.peersTotal, 2, "S14: el status cuenta los peers totales")
end

do
	local service = new_service({})
	eq(host.published[keys.state].phase, "idle", "S14: la fase inicial es idle")
	request({ action = "refresh", nonce = "ph2" })
	eq(host.published[keys.state].phase, "loading", "S14: con el poll en vuelo la fase es loading")
	finish(1, 1, "", "boom")
	eq(host.published[keys.state].phase, "error", "S14: con Tailscale roto la fase es error")
	finish(2, 0, sun_output("active", PREFS_BODY))
	eq(host.published[keys.state].phase, "ready", "S14: con los dos probes la fase es ready")
end

do
	local service = new_service({ auto = true })
	request({ action = "set_pref", key = "accept-dns", value = "false", nonce = "fb1" })
	eq(host.published[keys.status].feedback, "service.prefs.ok", "S14: el feedback de la preferencia llega al status")
	ok(host.published[keys.status].feedback ~= nil, "S14: el feedback es aditivo")
end

print("checks: " .. tostring(checks))
print("fallas: " .. tostring(failures))
