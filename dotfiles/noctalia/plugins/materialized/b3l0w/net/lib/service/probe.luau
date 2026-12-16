--!nonstrict
-- Probe del service: los dos procesos que leen Tailscale y Sunshine.
--
-- Movido de `service.luau` sin cambios de lógica: los comandos son los mismos
-- strings, con los mismos binarios, flags, timeouts y `2>/dev/null`. El service
-- arma una instancia con `M.make(deps)` y sigue siendo el dueño del estado, del
-- snapshot y de la publicación: acá sólo se devuelve el valor por callback.

local M = {}

local MAX_DETAIL = 160
local MARK_IP4 = "@@IP4"
local MARK_LOG = "@@LOG"

-- Un solo proceso para las dos consultas: el JSON y la IPv4 que pide el pedido.
-- El `timeout` es lo que impide que un daemon muerto cuelgue el poll: sin
-- tope el comando no vuelve nunca y el service queda trabado.
local TS_CMD = "timeout 20 tailscale status --json 2>/dev/null\nprintf '" .. MARK_IP4 .. "\\n'\ntailscale ip -4 2>/dev/null | head -n1"

-- Un solo proceso para todo Sunshine. El log se filtra con grep: leer el archivo
-- entero en Luau se come el presupuesto del callback.
local SUN_CMD = [[
U=app-dev.lizardbyte.app.Sunshine.service
D="$HOME/.config/sunshine"
printf 'active=%s\n' "$(systemctl --user is-active "$U" 2>/dev/null || true)"
printf 'substate=%s\n' "$(systemctl --user show -p SubState --value "$U" 2>/dev/null || true)"
printf 'nrestarts=%s\n' "$(systemctl --user show -p NRestarts --value "$U" 2>/dev/null || true)"
printf 'ports=%s\n' "$(ss -tln 2>/dev/null | grep -oE ':(47984|47989|47990|48010)\b' | sort -u | tr '\n' ' ')"
	# Conexiones ESTABLISHED a los puertos de Sunshine: la verdad de campo
	# sobre si hay un cliente conectado. El log no registra el cierre abrupto
	# (si el cliente muere de golpe no hay DISCONNECTED) y el panel mostraba
	# "sesión activa" con cero conexiones.
	printf 'established=%s\n' "$(ss -tn state established 2>/dev/null | grep -cE ':(47984|47989|47990|48010)\b')"
printf 'http=%s\n' "$(curl -sk -o /dev/null -w '%{http_code}' --max-time 3 https://127.0.0.1:47990 2>/dev/null)"
printf 'capture=%s\n' "$(sed -n 's/^capture *= *//p' "$D"/*.conf 2>/dev/null | head -n1)"
printf 'output=%s\n' "$(sed -n 's/^output_name *= *//p' "$D"/*.conf 2>/dev/null | head -n1)"
printf 'encoder=%s\n' "$(sed -n 's/^encoder *= *//p' "$D"/*.conf 2>/dev/null | head -n1)"
	# Los nombres van separados por COMA en una sola línea: `fmt.kv` sólo
	# lee `clave=valor` en una línea, así que una lista multilínea dejaba el
	# valor vacío. Con `paste -sd' '` (un espacio) `parse_outputs` matcheaba
	# `^(%S+)%s` y devolvía sólo el primer monitor.
	printf 'outputs=%s\n' "$(umbriel outputs 2>/dev/null | grep -E '^[^ ]' | awk '{print $1}' | paste -sd, -)"
printf 'localip=%s\n' "$(ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | head -n1)"
	# Preferencias de Tailscale: accept-dns, accept-routes, exit-node,
	# advertise-routes y shields-up. Son las que el usuario cambia desde la
	# interfaz de tailscale y el plugin no las mostraba.
	printf 'prefs=%s\n' "$(tailscale get --json 2>/dev/null | tr -d '\n ')"
	# serve/funnel: si hay algo servido a la tailnet o a internet.
	printf 'serve=%s\n' "$(tailscale serve status 2>/dev/null | tr '\n' '|')"
printf '@@LOG\n'
	# El encoder se busca en TODO el log, no en las últimas 600 líneas:
	# Sunshine sólo lo loguea al arrancar y el poll HTTP del propio plugin
	# ("Web UI: not authorized") genera 3 líneas por minuto, así que la
	# línea del encoder salía de la ventana en ~26 minutos y el panel
	# mostraba el encoder como "—" y la sesión como desaparecida.
	# Para la sesión alcanza con las últimas líneas: es un evento reciente.
	grep -hE 'Found H\.264 encoder:|Found HEVC encoder:' "$D"/*.log 2>/dev/null | tail -n 4
	grep -hE 'CLIENT CONNECTED|CLIENT DISCONNECTED|Undo Cmd' "$D"/*.log 2>/dev/null | tail -n 24
]]

-- Parte el stdout del probe TS en el bloque JSON y la IPv4.
local function split_at(text: string, marker: string): (string, string)
	local position = string.find(text, marker, 1, true)
	if position == nil then
		return text, ""
	end
	return string.sub(text, 1, position - 1), string.sub(text, position + #marker)
end

type Deps = {
	fmt: any,
	tail: any,
	sun: any,
	tr: (string, any?) -> string,
	run: (string, (number, string, string) -> ()) -> (),
	commandExists: (string) -> boolean,
}

type Probe = {
	tailscale: ((any) -> ()) -> (),
	sunshine: ((any) -> ()) -> (),
	empty_ts: (string?) -> table,
}

function M.make(deps: Deps): Probe
	local fmt = deps.fmt
	local tail = deps.tail
	local sun = deps.sun
	local tr = deps.tr
	local run = deps.run

	-- El detalle de error va al panel: se acota para que un volcado de shell no
	-- rompa el layout.
	local function clamp_detail(value: any): string
		local text = fmt.trim(value)
		if #text > MAX_DETAIL then
			text = string.sub(text, 1, MAX_DETAIL - 3) .. "..."
		end
		return text
	end

	-- Tabla de Tailscale vacía con el error visible: la usa el probe cuando
	-- falta el CLI y el service en el arranque.
	local function empty_ts(err: string?): table
		return {
			ok = false,
			backend = "unknown",
			running = false,
			self = { hostname = "", dns = "", ip4 = "", ip6 = "", online = false },
			peers = {},
			counts = { total = 0, online = 0, relayed = 0 },
			err = err,
		}
	end

	local function tailscale(cb)
		if not deps.commandExists("tailscale") then
			cb(empty_ts(tr("service.error.ts_missing")))
			return
		end

		run(TS_CMD, function(code, stdout, stderr)
			local body, ip4 = split_at(stdout, MARK_IP4)
			-- El decoder del host puede lanzar: sin pcall el error sale del
			-- callback y el poll nunca termina (el service queda trabado).
			local ok, decoded = pcall(noctalia.json.decode, body)
			if not ok or type(decoded) ~= "table" then
				local detail = clamp_detail(if fmt.trim(stderr) ~= "" then stderr else stdout)
				if detail == "" then
					detail = if ok then "exit " .. tostring(code) else tostring(decoded)
				end
				cb(empty_ts(tr("service.error.ts_exit", { detail = detail })))
				return
			end
			local parsed = tail.parse(decoded, ip4)
			-- Con el daemon parado Tailscale igual imprime JSON (BackendState
			-- Stopped): eso es "offline", no un error del plugin.
			if not parsed.running then
				parsed.ok = false
			end
			cb(parsed)
		end)
	end

	local function sunshine(cb)
		run(SUN_CMD, function(_code, stdout)
			local map, log_lines = fmt.kv(stdout, MARK_LOG)
			local parsed = sun.parse(map, log_lines)
			-- Las preferencias de Tailscale vienen en el mismo probe (evita un
			-- segundo proceso): `tailscale get --json` minificado en una línea.
			local prefs = tail.parse_prefs(map.prefs)
			-- El probe trae la IPv4 con máscara ("192.168.1.18/24"): el panel la
			-- concatena en una URL.
			local ip = string.match(tostring(parsed.local_ip or ""), "^([%d%.]+)") or ""
			cb({ sun = parsed, prefs = prefs, local_ip = ip })
		end)
	end

	return { tailscale = tailscale, sunshine = sunshine, empty_ts = empty_ts }
end

return M
