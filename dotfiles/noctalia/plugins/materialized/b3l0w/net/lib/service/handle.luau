--!nonstrict
-- Dispatch del service: dedupe por nonce y las 12 acciones de IPC.
--
-- Movido de `service.luau` sin cambios de lógica: mismas acciones, mismo
-- payload, mismos textos y mismo camino para la acción desconocida. El service
-- arma el handler con `M.make(deps)` y lo engancha a `keys.request`; acá no se
-- corre ningún proceso: todo pasa por `run_busy` y por `actions`.

local M = {}

type Deps = {
	tr: (string, any?) -> string,
	log: (string) -> (),
	notify_error: (string, string) -> (),
	open_settings: () -> (),
	run_busy: (string, (any) -> ()) -> (),
	poll: () -> (),
	actions: any,
	state_set: (string, any) -> (),
	keys: any,
	tail: any,
	get_ts: () -> any,
	get_prefs: () -> any,
	publish: () -> (),
}

function M.make(deps: Deps): (any) -> ()
	local tr = deps.tr
	local log = deps.log
	local notify_error = deps.notify_error
	local open_settings = deps.open_settings
	local run_busy = deps.run_busy
	local poll = deps.poll
	local actions = deps.actions
	local state_set = deps.state_set
	local keys = deps.keys
	local tail = deps.tail
	local get_ts = deps.get_ts
	local get_prefs = deps.get_prefs
	local publish = deps.publish

	-- Contador monotónico por superficie: el mismo request llega dos veces
	-- cuando el panel re-renderiza y cada copia dispararía otro proceso.
	local last_nonce = ""

	return function(req)
		if type(req) ~= "table" then
			return
		end

		local nonce = tostring(req.nonce or "")
		if nonce ~= "" then
			if nonce == last_nonce then
				return
			end
			last_nonce = nonce
		end

		local action = tostring(req.action or "")
		if action == "refresh" then
			poll()
		elseif action == "netcheck" then
			run_busy("netcheck", actions.netcheck)
		elseif action == "ping" then
			run_busy("ping", function(done)
				actions.ping(tostring(req.ip or ""), done)
			end)
		elseif action == "reset_failed" then
			run_busy("reset_failed", actions.reset_failed)
		elseif action == "open_web" then
			run_busy("open_web", actions.open_web)
		elseif action == "open_settings" then
			open_settings()
		elseif action == "set_pref" then
			-- Preferencias de Tailscale: accept-dns, accept-routes, shields-up,
			-- exit-node, advertise-routes.
			run_busy("set_pref", function(done)
				actions.set_pref(tostring(req.key or ""), tostring(req.value or ""), done)
			end)
		elseif action == "toggle_exit_node" then
			-- Poner o quitar el exit node: se consulta el actual y se cambia.
			-- El valor es el ID del nodo (`tailscale status --json` lo usa como
			-- clave del mapa de peers), no el nombre.
			run_busy("toggle_exit_node", function(done)
				local actual = tail.exit_node(get_prefs())
				if actual ~= "" then
					actions.set_pref("exit-node", "", done)
				else
					actions.set_pref("exit-node", tostring(req.node or ""), done)
				end
			end)
		elseif action == "list_exit_nodes" then
			-- Los nodos que pueden ser exit node: los peers online. Se publica
			-- en el estado para que el panel muestre el selector.
			local candidatos = {}
			local ts = get_ts()
			local peers = if type(ts) == "table" then (ts.peers or {}) else {}
			for _, peer in ipairs(peers) do
				if peer.online == true and peer.id ~= nil and peer.id ~= "" then
					table.insert(candidatos, { id = peer.id, name = peer.name })
				end
			end
			state_set(keys.exit_nodes, candidatos)
			publish()
		elseif action == "toggle_dns" then
			run_busy("toggle_dns", function(done)
				local actual = tail.accept_dns(get_prefs())
				actions.set_pref("accept-dns", actual and "false" or "true", done)
			end)
		elseif action == "toggle_routes" then
			run_busy("toggle_routes", function(done)
				local actual = tail.accept_routes(get_prefs())
				actions.set_pref("accept-routes", actual and "false" or "true", done)
			end)
		elseif action == "screen" then
			state_set(keys.screen, {
				tab = tostring(req.tab or "tailscale"),
				nonce = tostring(os.time()) .. ":" .. nonce,
			})
		else
			-- Un typo en el panel o un payload roto no puede quedar invisible.
			log("[b3l0w-net] accion desconocida: " .. action)
			notify_error(tr("plugin.title"), tr("panel.unknown_action", { action = action }))
		end
	end
end

return M
