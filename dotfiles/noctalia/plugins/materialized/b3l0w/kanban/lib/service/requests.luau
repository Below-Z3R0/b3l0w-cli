--!nonstrict
-- Despacho de las peticiones que el panel publica en `noctalia.state`.
--
-- Es el único punto de entrada de las acciones: el panel nunca llama al
-- service por otra vía.

local M = {}

-- ── despacho ──────────────────────────────────────────────────────────

local function handle(deps, req: any): ()
	if type(req) ~= "table" then
		return
	end
	local state = deps.state
	local S = state.S
	local nonce = tostring(req.nonce or "")
	state.trace("handle", "action=" .. tostring(req.action) .. " nonce=" .. nonce)
	-- El nonce deduplica: el panel publica el mismo pedido dos veces cuando
	-- el usuario hace clic antes de que el service responda.
	if nonce ~= "" then
		if nonce == S.lastNonce then
			return
		end
		S.lastNonce = nonce
	end
	local action = tostring(req.action or "")
	if action == "refresh" then
		deps.meta.refresh(false)
		deps.board.refresh()
		deps.feeds.refreshAll()
	elseif action == "discover" then
		deps.meta.refresh(true)
	elseif action == "set_repo" then
		S.view.repo = tostring(req.repo or "")
		state.saveView()
		-- Publicar primero: el switcher se cierra al instante y el tablero
		-- llega cuando gh termina.
		S.board = { source = S.view.source, columns = {}, total = 0, at = state.now() }
		state.publishStatus()
		state.publishBoard()
		deps.board.refresh()
		deps.feeds.refreshAll()
	elseif action == "set_source" then
		S.view.source = if tostring(req.source or "") == "project" then "project" else "issues"
		state.saveView()
		S.board = { source = S.view.source, columns = {}, total = 0, at = state.now() }
		state.publishStatus()
		state.publishBoard()
		deps.board.refresh()
	elseif action == "set_project" then
		S.view.project = tonumber(req.project) or 0
		if req.owner ~= nil and tostring(req.owner) ~= "" then
			S.view.owner = tostring(req.owner)
		end
		S.view.source = "project"
		state.saveView()
		state.publishStatus()
		deps.board.refresh()
	elseif action == "move" then
		deps.board.move(tostring(req.id or ""), tostring(req.target or ""))
	elseif action == "create" then
		deps.actions.create(req)
	elseif action == "open" then
		-- `notification_mark_read_on_open`: la notificación se marca leída
		-- ANTES de abrir el enlace (si el setting lo pide).
		if req.mark_read == true and tostring(req.id or "") ~= "" then
			deps.actions.markRead(tostring(req.id), false)
		end
		deps.actions.openUrl(tostring(req.url or ""))
	elseif action == "refresh_notifications" then
		deps.feeds.refreshNotifications()
	elseif action == "set_pref" then
		-- Un override de ajuste: valida contra el esquema antes de escribir.
		local key = tostring(req.key or "")
		local ok, err = deps.settings.set(key, req.value)
		if not ok then
			deps.host.log("[b3l0w-kanban] set_pref rechazado: " .. tostring(err))
			deps.host.notifyError("Kanban", tostring(err))
		end
	elseif action == "reset_pref" then
		local key = tostring(req.key or "")
		local ok, err = deps.settings.reset(key)
		if not ok then
			deps.host.log("[b3l0w-kanban] reset_pref rechazado: " .. tostring(err))
			deps.host.notifyError("Kanban", tostring(err))
		end
	elseif action == "reset_all_prefs" then
		deps.settings.reset_all()
	elseif action == "mark_read" then
		deps.actions.markRead(tostring(req.id or ""), false)
	elseif action == "mark_all_read" then
		deps.actions.markRead("", true)
	elseif action == "view" then
		deps.host.publish(deps.keys.screen, {
			tab = tostring(req.tab or "board"),
			nonce = tostring(state.now()) .. ":" .. nonce,
		})
	else
		deps.host.log("[b3l0w-kanban] acción desconocida: " .. action)
		deps.host.notifyError("Kanban", "acción desconocida: " .. action)
	end
end

function M.make(deps): any
	return {
		handle = function(req: any): ()
			handle(deps, req)
		end,
	}
end

return M
