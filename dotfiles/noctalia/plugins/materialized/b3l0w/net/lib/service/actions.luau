--!nonstrict
-- Acciones del service: las cinco que hablan con un proceso y publican su
-- resultado (preferencia, netcheck, ping, reset-failed y abrir el panel web).
--
-- Movido de `service.luau` sin cambios de lógica: mismas validaciones, mismos
-- timeouts, mismos textos de notificación y mismas claves de estado. El service
-- arma una instancia con `M.make(deps)` y le pasa `run`, `publish` y los
-- lectores del estado; acá no se guarda nada propio.

local M = {}

local MAX_DETAIL = 160
local FOLLOWUP_SECONDS = 6

-- Un octeto de IPv4: un número de 0 a 255 y de a lo sumo tres dígitos.
local function octeto_valido(texto: string): boolean
	if #texto > 3 then
		return false
	end
	local valor = tonumber(texto)
	return valor ~= nil and valor >= 0 and valor <= 255
end

-- IPv4: exactamente cuatro octetos válidos.
local function es_ipv4(ip: string): boolean
	local a, b, c, d = string.match(ip, "^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
	if a == nil then
		return false
	end
	return octeto_valido(a) and octeto_valido(b) and octeto_valido(c) and octeto_valido(d)
end

-- IPv6: al menos un ':' y sólo hexadecimal y ':'.
local function es_ipv6(ip: string): boolean
	if string.find(ip, ":", 1, true) == nil then
		return false
	end
	return string.match(ip, "^[%x:]+$") ~= nil
end

-- Hostname: empieza alfanumérico y tiene al menos una letra.
local function es_hostname(ip: string): boolean
	if string.match(ip, "^[%w][%w%-%.]*$") == nil then
		return false
	end
	return string.match(ip, "%a") ~= nil
end

type Deps = {
	tr: (string, any?) -> string,
	fmt: any,
	tail: any,
	sun: any,
	run: (string, (number, string, string) -> ()) -> (),
	notify: (string, string) -> (),
	notify_error: (string, string) -> (),
	state_set: (string, any) -> (),
	keys: any,
	get_sun: () -> any,
	get_local_ip: () -> string,
	probe_ts: ((() -> ())?) -> (),
	probe_sun: ((() -> ())?) -> (),
	publish: () -> (),
	schedule_followup: (number?) -> (),
	set_feedback: (string) -> (),
}

function M.make(deps: Deps)
	local tr = deps.tr
	local fmt = deps.fmt
	local tail = deps.tail
	local sun = deps.sun
	local run = deps.run
	local notify = deps.notify
	local notify_error = deps.notify_error
	local state_set = deps.state_set
	local keys = deps.keys
	local probe_ts = deps.probe_ts
	local probe_sun = deps.probe_sun
	local publish = deps.publish

	local function now(): number
		return os.time()
	end

	local function clamp_detail(value: any): string
		local text = fmt.trim(value)
		if #text > MAX_DETAIL then
			text = string.sub(text, 1, MAX_DETAIL - 3) .. "..."
		end
		return text
	end

	-- Cambiar una preferencia: `tailscale set <clave>=<valor>`.
	--
	-- `tailscale set` puede tardar (reconfigura el daemon), así que el comando
	-- lleva timeout y el resultado se publica como feedback.
	local function set_pref(clave: string, valor: string, cb)
		-- `tailscale set` escribe en /var/lib/tailscale: hace falta root. Se usa
		-- `sudo -n` (NOPASSWD) y el prefijo `--`: sin él tailscale responde
		-- "too many non-flag arguments".
		local comando = "sudo -n tailscale set --" .. fmt.quote(clave .. "=" .. valor)
		run("timeout 30 " .. comando .. " 2>&1", function(code, stdout, stderr)
			local detalle = fmt.trim(stdout)
			if code ~= 0 then
				detalle = fmt.trim(stderr)
			end
			if detalle == "" then
				detalle = tr("service.prefs.ok")
			end
			deps.set_feedback(detalle)
			-- Se relee el estado para que el panel muestre el valor nuevo.
			probe_ts(function()
				publish()
				if cb then
					cb()
				end
			end)
		end)
	end

	local function netcheck(cb)
		state_set(keys.netcheck, { running = true, at = now() })
		run("timeout 25 tailscale netcheck 2>&1", function(_code, stdout, stderr)
			local parsed = tail.parse_netcheck(stdout)
			parsed.running = false
			parsed.at = now()
			if not parsed.ok then
				local detail = clamp_detail(if fmt.trim(stderr) ~= "" then stderr else stdout)
				parsed.err = tr("service.error.netcheck", { detail = detail })
			end
			state_set(keys.netcheck, parsed)
			noctalia.log("[b3l0w-net] netcheck udp=" .. tostring(parsed.udp) .. " derp=" .. tostring(parsed.nearest))
			cb()
		end)
	end

	local function ping(target: string, cb)
		local ip = fmt.trim(target)
		-- Validación estricta: `^[%w%.:%-]+$` aceptaba "-x", "--help" y "--json".
		-- Con `fmt.quote` no hay inyección de shell, pero sí de FLAGS:
		-- `tailscale ping -c 3 '--help'` imprime el usage en vez de hacer ping.
		-- Se acepta sólo IPv4 (4 octetos de 0 a 255), IPv6 (hex y ':') o un
		-- hostname con al menos una letra.
		local esIPv4 = es_ipv4(ip)
		local esIPv6 = es_ipv6(ip)
		local esHostname = es_hostname(ip)
		if ip == "" or not (esIPv4 or esIPv6 or esHostname) then
			notify_error(tr("plugin.title"), tr("service.error.ping_target"))
			cb()
			return
		end
		-- Un hostname no puede empezar con '-': sería un flag.
		if string.sub(ip, 1, 1) == "-" then
			notify_error(tr("plugin.title"), tr("service.error.ping_target"))
			cb()
			return
		end

		state_set(keys.ping, { ip = ip, state = "running", at = now() })
		-- timeout 10: `tailscale ping` a un peer por relay puede quedarse colgado
		-- varios segundos por intento y sin tope el botón nunca vuelve.
		run("timeout 10 tailscale ping -c 3 " .. fmt.quote(ip) .. " 2>&1", function(code, stdout)
			local result = tail.parse_ping(stdout)
			local out = {
				ip = ip,
				at = now(),
				ok = result.ok,
				direct = result.direct,
				relay = result.relay,
				via = result.via,
				latency = result.latency,
				state = if result.ok then "ok" else "fail",
				detail = clamp_detail(result.detail),
			}
			if not result.ok and out.detail == "" then
				out.detail = "exit " .. tostring(code)
			end
			state_set(keys.ping, out)
			noctalia.log(
				"[b3l0w-net] ping " .. ip .. " ok=" .. tostring(result.ok)
					.. " via=" .. tostring(result.via) .. " ms=" .. tostring(result.latency)
			)
			cb()
		end)
	end

	-- Único camino que escribe sobre el unit: reset-failed + start, y sólo si
	-- está en failed. Nunca stop, disable ni restart. Con el unit en failed no
	-- hay sesión activa, así que este botón no puede cortar un stream.
	local function reset_failed(cb)
		local state = (deps.get_sun() and deps.get_sun().state) or ""
		if state ~= "failed" then
			notify(tr("plugin.title"), tr("service.reset_needs_failed"))
			cb()
			return
		end

		local command = "systemctl --user reset-failed " .. sun.UNIT
			.. " && systemctl --user start " .. sun.UNIT

		run(command, function(code, _stdout, stderr)
			if code == 0 then
				notify(tr("plugin.title"), tr("service.reset_done"))
				noctalia.log("[b3l0w-net] reset-failed + start ok")
				-- El unit tiene ExecStartPre=/bin/sleep 5: un probe inmediato lo ve
				-- en activating. Se vuelve a mirar a los 6 s.
				deps.schedule_followup(FOLLOWUP_SECONDS)
			else
				local detail = clamp_detail(stderr)
				if detail == "" then
					detail = "exit " .. tostring(code)
				end
				notify_error(tr("plugin.title"), tr("service.reset_fail", { detail = detail }))
				noctalia.log("[b3l0w-net] reset-failed fallo: " .. detail)
			end
			probe_sun(function()
				cb()
			end)
		end)
	end

	local function open_web(cb)
		local ip = deps.get_local_ip()
		if ip == "" then
			ip = "127.0.0.1"
		end
		local url = "https://" .. ip .. ":" .. tostring(sun.WEB_PORT)
		run("xdg-open " .. fmt.quote(url) .. " >/dev/null 2>&1", function()
			noctalia.log("[b3l0w-net] panel web: " .. url)
			cb()
		end)
	end

	return {
		set_pref = set_pref,
		netcheck = netcheck,
		ping = ping,
		reset_failed = reset_failed,
		open_web = open_web,
	}
end

return M
