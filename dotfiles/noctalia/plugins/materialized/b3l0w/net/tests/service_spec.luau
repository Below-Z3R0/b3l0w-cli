--!nocheck
-- Spec del service: probe, actions y dispatch con un `run` falso.
--
-- El runner inlina `lib/fmt`, `lib/tail`, `lib/sun` y las tres piezas de
-- `lib/service` antes de este archivo, así que acá son locales (`fmt`, `tail`,
-- `sun`, `probe`, `actions`, `dispatch`). `service.luau` no se inlina: tiene
-- cuerpo de módulo y ciclo de vida; lo que se prueba son las piezas que lo
-- componen y el contrato que el service cumple.
--
-- `noctalia.json.decode` del stub devuelve {}: acá se pisa con un mapa de
-- fixtures para que el probe parsee de verdad.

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
		fail(label, "no encontré " .. tostring(needle) .. " en " .. tostring(text))
	end
end

-- ── fixtures ─────────────────────────────────────────────────────────────

local TS_JSON = [[{"BackendState":"Running","Self":{"HostName":"b3low","DNSName":"b3low.tail.ts.net.","TailscaleIPs":["100.64.0.1","fd7a::1"],"Online":true,"CurAddr":"192.168.1.12:41641"},"Peer":{"peer1":{"HostName":"nas","DNSName":"nas.tail.ts.net.","OS":"linux","TailscaleIPs":["100.64.0.2"],"Online":true,"CurAddr":"192.168.1.20:41641","LastSeen":"2026-01-01T00:00:00Z"},"peer2":{"HostName":"phone","DNSName":"phone.tail.ts.net.","OS":"android","TailscaleIPs":["100.64.0.3"],"Online":false,"Relay":"mia","CurAddr":"","LastSeen":"2026-01-01T00:00:00Z"}}}]]

local TS_DECODED = {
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
			LastSeen = "2026-01-01T00:00:00Z",
		},
	},
}

local PREFS_JSON = [[{"accept-dns":true,"accept-routes":false,"exit-node":"","advertise-routes":"10.0.0.0/24","shields-up":false}]]

local PREFS_DECODED = {
	["accept-dns"] = true,
	["accept-routes"] = false,
	["exit-node"] = "",
	["advertise-routes"] = "10.0.0.0/24",
	["shields-up"] = false,
}

local SUN_OUT = table.concat({
	"active=active",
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
	"prefs=" .. PREFS_JSON,
	"serve=",
	"@@LOG",
	"[2026-01-01 10:00:00] Found H.264 encoder: h264_vaapi [vaapi]",
	"[2026-01-01 10:00:00] CLIENT CONNECTED",
}, "\n")

noctalia.json = {
	encode = function()
		return "{}"
	end,
	decode = function(text)
		local clean = fmt.trim(text)
		if clean == fmt.trim(TS_JSON) then
			return TS_DECODED
		end
		if clean == fmt.trim(PREFS_JSON) then
			return PREFS_DECODED
		end
		return nil
	end,
}

-- ── probe ────────────────────────────────────────────────────────────────

local calls = {}

local function run_with(reply)
	calls = {}
	return function(cmd, cb)
		calls = {}
		table.insert(calls, cmd)
		reply(cmd, cb)
	end
end

local probe_ok = probe.make({
	fmt = fmt,
	tail = tail,
	sun = sun,
	tr = function(key)
		return key
	end,
	run = run_with(function(cmd, cb)
		if string.find(cmd, "tailscale status --json", 1, true) ~= nil then
			cb(0, TS_JSON .. "\n@@IP4\n100.64.0.5\n", "")
		else
			cb(0, SUN_OUT, "")
		end
	end),
	commandExists = function()
		return true
	end,
})

local ts_result = nil
probe_ok.tailscale(function(value)
	ts_result = value
end)
ok(ts_result ~= nil, "probe: tailscale llama al callback")
eq(ts_result.backend, "Running", "probe: backend del JSON")
eq(ts_result.ok, true, "probe: ok con backend Running")
eq(ts_result.running, true, "probe: running")
eq(ts_result.self.ip4, "100.64.0.5", "probe: la IPv4 sale de `tailscale ip -4`")
eq(ts_result.self.hostname, "b3low", "probe: hostname")
eq(ts_result.self.dns, "b3low.tail.ts.net", "probe: MagicDNS sin punto final")
eq(ts_result.counts.total, 2, "probe: total de peers")
eq(ts_result.counts.online, 1, "probe: peers online")
eq(ts_result.counts.relayed, 0, "probe: un peer offline por relay no cuenta")
eq(ts_result.peers[1].id, "peer1", "probe: online primero y con id")
eq(#calls, 1, "probe: TS en un solo proceso")
has(calls[1], "tailscale status --json", "probe: comando TS")
has(calls[1], "tailscale ip -4", "probe: IPv4 en el mismo proceso")

local sun_result = nil
probe_ok.sunshine(function(value)
	sun_result = value
end)
eq(sun_result.sun.state, "active", "probe: estado del unit")
eq(sun_result.sun.ports.count, 3, "probe: cuenta los puertos")
eq(sun_result.sun.http, "401", "probe: http del panel web")
eq(sun_result.sun.http_ok, true, "probe: 401 es sano")
eq(sun_result.sun.encoder.h264, "h264_vaapi", "probe: encoder del log")
eq(sun_result.sun.encoder.kind, "vaapi", "probe: kind del encoder")
eq(sun_result.sun.conf.capture, "wlr", "probe: capture de la config")
eq(#sun_result.sun.outputs, 2, "probe: outputs separados por coma")
eq(sun_result.sun.outputs[2], "HDMI-A-1", "probe: segunda salida")
eq(sun_result.sun.local_ip, "192.168.1.18/24", "probe: IPv4 cruda del probe")
eq(sun_result.local_ip, "192.168.1.18", "probe: IPv4 sin máscara para la URL")
eq(sun_result.prefs["accept-dns"], true, "probe: prefs de Tailscale")
eq(sun_result.prefs["advertise-routes"], "10.0.0.0/24", "probe: rutas anunciadas")
eq(#calls, 1, "probe: SUN en un solo proceso")
has(calls[1], "systemctl --user is-active", "probe: comando SUN")
has(calls[1], "@@LOG", "probe: marcador del log")

local missing = probe.make({
	fmt = fmt,
	tail = tail,
	sun = sun,
	tr = function(key)
		return key
	end,
	run = run_with(function(_, cb)
		cb(0, "", "")
	end),
	commandExists = function()
		return false
	end,
})
local missing_ts = nil
missing.tailscale(function(value)
	missing_ts = value
end)
eq(missing_ts.ok, false, "probe: sin CLI no hay ok")
eq(missing_ts.err, "service.error.ts_missing", "probe: error visible sin CLI")
eq(#calls, 0, "probe: sin CLI no corre ningún proceso")

local broken = probe.make({
	fmt = fmt,
	tail = tail,
	sun = sun,
	tr = function(key, subst)
		return key .. "/" .. tostring(subst and subst.detail or "")
	end,
	run = run_with(function(_, cb)
		cb(1, "boom", "")
	end),
	commandExists = function()
		return true
	end,
})
local broken_ts = nil
broken.tailscale(function(value)
	broken_ts = value
end)
eq(broken_ts.ok, false, "probe: JSON roto no es ok")
has(broken_ts.err, "ts_exit", "probe: JSON roto reporta ts_exit")
has(broken_ts.err, "boom", "probe: el detalle viene del stdout")

-- ── actions ──────────────────────────────────────────────────────────────

local function actions_env()
	local env = { calls = {}, notices = {}, errors = {}, states = {}, history = {} }
	env.deps = {
		tr = function(key)
			return key
		end,
		fmt = fmt,
		tail = tail,
		sun = sun,
		run = function(cmd, cb)
			table.insert(env.calls, cmd)
			if env.reply ~= nil then
				env.reply(cmd, cb)
			end
		end,
		notify = function(_, body)
			table.insert(env.notices, body)
		end,
		notify_error = function(_, body)
			table.insert(env.errors, body)
		end,
		state_set = function(key, value)
			env.states[key] = value
			table.insert(env.history, { key = key, value = value })
		end,
		keys = keys,
		get_sun = function()
			return env.sun
		end,
		get_local_ip = function()
			return env.ip or ""
		end,
		probe_ts = function(cb)
			env.probed = (env.probed or 0) + 1
			if cb then
				cb()
			end
		end,
		probe_sun = function(cb)
			env.probed_sun = (env.probed_sun or 0) + 1
			if cb then
				cb()
			end
		end,
		publish = function()
			env.published = (env.published or 0) + 1
		end,
		schedule_followup = function(seconds)
			env.followup = seconds
		end,
		set_feedback = function(text)
			env.feedback = text
		end,
	}
	env.a = actions.make(env.deps)
	return env
end

local pref = actions_env()
pref.reply = function(_, cb)
	cb(0, "ok\n", "")
end
local pref_done = 0
pref.a.set_pref("accept-dns", "true", function()
	pref_done += 1
end)
eq(pref.calls[1], "timeout 30 sudo -n tailscale set --'accept-dns=true' 2>&1", "actions: comando de set_pref")
eq(pref.feedback, "ok", "actions: feedback con el stdout")
eq(pref.probed, 1, "actions: set_pref re-probea TS")
eq(pref.published, 1, "actions: set_pref publica")
eq(pref_done, 1, "actions: set_pref llama al cb")

local pref_fail = actions_env()
pref_fail.reply = function(_, cb)
	cb(1, "", "permiso denegado\n")
end
pref_fail.a.set_pref("exit-node", "100.64.0.9")
eq(pref_fail.feedback, "permiso denegado", "actions: el error de set_pref es el stderr")

local net = actions_env()
net.reply = function(_, cb)
	cb(0, "Report:\n\t* UDP: true\n\t* IPv4: yes\n\t* Nearest DERP: mia\n", "")
end
net.a.netcheck(function() end)
eq(net.history[1].key, keys.netcheck, "actions: netcheck marca running primero")
eq(net.history[1].value.running, true, "actions: netcheck running=true")
has(net.calls[1], "timeout 25 tailscale netcheck", "actions: timeout del netcheck")
eq(net.states[keys.netcheck].ok, true, "actions: netcheck parseado")
eq(net.states[keys.netcheck].udp, "true", "actions: netcheck udp")
eq(net.states[keys.netcheck].nearest, "mia", "actions: netcheck DERP")
eq(net.states[keys.netcheck].running, false, "actions: netcheck termina")

local bad_ping = actions_env()
bad_ping.a.ping("", function() end)
eq(#bad_ping.errors, 1, "actions: ping vacío avisa")
eq(bad_ping.errors[1], "service.error.ping_target", "actions: texto de ping inválido")
eq(#bad_ping.calls, 0, "actions: ping inválido no corre nada")

local flag_ping = actions_env()
flag_ping.a.ping("--help", function() end)
eq(#flag_ping.errors, 1, "actions: ping con flag se rechaza")

local ping = actions_env()
ping.reply = function(_, cb)
	cb(0, "pong from 100.64.0.2 (nas) via 192.168.1.20:41641 in 12ms\n", "")
end
ping.a.ping(" 100.64.0.2 ", function() end)
eq(ping.calls[1], "timeout 10 tailscale ping -c 3 '100.64.0.2' 2>&1", "actions: comando de ping")
eq(ping.states[keys.ping].state, "ok", "actions: ping ok")
eq(ping.states[keys.ping].direct, true, "actions: ping directo")
eq(ping.states[keys.ping].latency, 12, "actions: latencia del ping")
eq(ping.states[keys.ping].ip, "100.64.0.2", "actions: el ping recorta el target")

local no_reset = actions_env()
no_reset.sun = { state = "active" }
no_reset.a.reset_failed(function() end)
eq(no_reset.notices[1], "service.reset_needs_failed", "actions: reset exige failed")
eq(#no_reset.calls, 0, "actions: reset no corre si no está failed")

local reset = actions_env()
reset.sun = { state = "failed" }
reset.reply = function(_, cb)
	cb(0, "", "")
end
reset.a.reset_failed(function() end)
eq(reset.calls[1], "systemctl --user reset-failed app-dev.lizardbyte.app.Sunshine.service && systemctl --user start app-dev.lizardbyte.app.Sunshine.service", "actions: reset-failed + start")
eq(reset.notices[1], "service.reset_done", "actions: reset avisa")
eq(reset.followup, 6, "actions: follow-up a 6 s")
eq(reset.probed_sun, 1, "actions: reset re-probea Sunshine")

local reset_fail = actions_env()
reset_fail.sun = { state = "failed" }
reset_fail.reply = function(_, cb)
	cb(1, "", "unit roto")
end
reset_fail.a.reset_failed(function() end)
eq(reset_fail.errors[1], "service.reset_fail", "actions: reset fallido avisa")
eq(reset_fail.followup, nil, "actions: sin follow-up si falla")
eq(reset_fail.probed_sun, 1, "actions: igual re-probea tras el fallo")

local web = actions_env()
web.ip = "192.168.1.18"
web.reply = function(_, cb)
	cb(0, "", "")
end
web.a.open_web(function() end)
eq(web.calls[1], "xdg-open 'https://192.168.1.18:47990' >/dev/null 2>&1", "actions: URL del panel web")

local web_default = actions_env()
web_default.a.open_web(function() end)
has(web_default.calls[1], "https://127.0.0.1:47990", "actions: sin IP usa loopback")

-- ── dispatch ─────────────────────────────────────────────────────────────

local function handle_env()
	local env = { busy = {}, states = {}, errors = {}, logs = {}, polls = 0, opened = 0 }
	local a = {
		set_pref = function(key, value, cb)
			env.pref = { key = key, value = value }
			if cb then
				cb()
			end
		end,
		netcheck = function(cb)
			env.netcheck = true
			cb()
		end,
		ping = function(ip, cb)
			env.ping = ip
			cb()
		end,
		reset_failed = function(cb)
			env.reset = true
			cb()
		end,
		open_web = function(cb)
			env.web = true
			cb()
		end,
	}
	env.deps = {
		tr = function(key)
			return key
		end,
		log = function(message)
			table.insert(env.logs, message)
		end,
		notify_error = function(_, body)
			table.insert(env.errors, body)
		end,
		open_settings = function()
			env.opened += 1
		end,
		run_busy = function(what, work)
			table.insert(env.busy, what)
			work(function() end)
		end,
		poll = function()
			env.polls += 1
		end,
		actions = a,
		state_set = function(key, value)
			env.states[key] = value
		end,
		keys = keys,
		tail = tail,
		get_ts = function()
			return env.ts
		end,
		get_prefs = function()
			return env.prefs or {}
		end,
		publish = function()
			env.published = (env.published or 0) + 1
		end,
	}
	env.h = dispatch.make(env.deps)
	return env
end

local plain = handle_env()
plain.h("no es una tabla")
eq(plain.polls, 0, "dispatch: un payload que no es tabla se ignora")

local refresh = handle_env()
refresh.h({ action = "refresh", nonce = "n1" })
eq(refresh.polls, 1, "dispatch: refresh pollea")
refresh.h({ action = "refresh", nonce = "n1" })
eq(refresh.polls, 1, "dispatch: nonce repetido se descarta")
refresh.h({ action = "refresh", nonce = "n2" })
eq(refresh.polls, 2, "dispatch: nonce nuevo pasa")

local net = handle_env()
net.h({ action = "netcheck", nonce = "a" })
eq(net.busy[1], "netcheck", "dispatch: netcheck va por run_busy")
eq(net.netcheck, true, "dispatch: netcheck llama a la acción")

local ping = handle_env()
ping.h({ action = "ping", ip = "100.64.0.2", nonce = "b" })
eq(ping.busy[1], "ping", "dispatch: ping va por run_busy")
eq(ping.ping, "100.64.0.2", "dispatch: ping pasa el target")

local specials = handle_env()
specials.h({ action = "reset_failed", nonce = "c" })
specials.h({ action = "open_web", nonce = "d" })
eq(specials.reset, true, "dispatch: reset_failed")
eq(specials.web, true, "dispatch: open_web")
eq(#specials.busy, 2, "dispatch: reset y web van por run_busy")

local settings = handle_env()
settings.h({ action = "open_settings", nonce = "e" })
eq(settings.opened, 1, "dispatch: open_settings")

local pref = handle_env()
pref.h({ action = "set_pref", key = "accept-routes", value = "true", nonce = "f" })
eq(pref.pref.key, "accept-routes", "dispatch: set_pref key")
eq(pref.pref.value, "true", "dispatch: set_pref value")

local exit_on = handle_env()
exit_on.prefs = { ["exit-node"] = "100.64.0.9" }
exit_on.h({ action = "toggle_exit_node", nonce = "g" })
eq(exit_on.pref.key, "exit-node", "dispatch: toggle_exit_node con nodo activo")
eq(exit_on.pref.value, "", "dispatch: toggle_exit_node lo apaga")

local exit_off = handle_env()
exit_off.h({ action = "toggle_exit_node", node = "peer1", nonce = "h" })
eq(exit_off.pref.value, "peer1", "dispatch: toggle_exit_node usa el id del peer")

local dns = handle_env()
dns.prefs = { ["accept-dns"] = true }
dns.h({ action = "toggle_dns", nonce = "i" })
eq(dns.pref.value, "false", "dispatch: toggle_dns invierte")

local routes = handle_env()
routes.prefs = { ["accept-routes"] = false }
routes.h({ action = "toggle_routes", nonce = "j" })
eq(routes.pref.value, "true", "dispatch: toggle_routes invierte")

local nodes = handle_env()
nodes.ts = {
	peers = {
		{ id = "peer1", name = "nas", online = true },
		{ id = "peer2", name = "phone", online = false },
		{ id = "", name = "sin-id", online = true },
	},
}
nodes.h({ action = "list_exit_nodes", nonce = "k" })
eq(#nodes.states[keys.exit_nodes], 1, "dispatch: exit nodes sólo online con id")
eq(nodes.states[keys.exit_nodes][1].id, "peer1", "dispatch: exit node con id")
eq(nodes.states[keys.exit_nodes][1].name, "nas", "dispatch: exit node con nombre")
ok(nodes.published > 0, "dispatch: list_exit_nodes publica")

local screen = handle_env()
screen.h({ action = "screen", tab = "sunshine", nonce = "l" })
eq(screen.states[keys.screen].tab, "sunshine", "dispatch: screen guarda la pestaña")
has(screen.states[keys.screen].nonce, ":", "dispatch: screen genera nonce compuesto")

local unknown = handle_env()
unknown.h({ action = "nope", nonce = "m" })
eq(#unknown.errors, 1, "dispatch: acción desconocida avisa")
eq(unknown.errors[1], "panel.unknown_action", "dispatch: texto de acción desconocida")
has(unknown.logs[1], "accion desconocida", "dispatch: acción desconocida queda en el log")

print("checks: " .. tostring(checks))
print("fallas: " .. tostring(failures))
