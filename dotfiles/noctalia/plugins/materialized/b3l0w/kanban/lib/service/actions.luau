--!nonstrict
-- Acciones: crear una issue, abrir un enlace y marcar notificaciones.
--
-- Son las tres mutaciones que el panel pide por IPC. Cada una deja el
-- service en un estado coherente para el panel (screen de navegación,
-- notificaciones al día).

local gh = require("../github.luau")

local M = {}

-- ── crear issue ───────────────────────────────────────────────────────

local function create_issue(deps, req: any): ()
	local state = deps.state
	local S = state.S
	local repo = tostring(req.repo or S.view.repo)
	local title = tostring(req.title or "")
	if title == "" or repo == "" then
		S.error = "falta título o repositorio"
		state.publishStatus()
		return
	end
	local argv = gh.issueCreate(repo)
	table.insert(argv, "--title")
	table.insert(argv, title)
	local body = tostring(req.body or "")
	if body ~= "" then
		table.insert(argv, "--body")
		table.insert(argv, body)
	end
	local labels = tostring(req.labels or "")
	for label in string.gmatch(labels .. ",", "([^,]+),") do
		local limpio = string.gsub(label, "^%s*(.-)%s*$", "%1")
		if limpio ~= "" then
			table.insert(argv, "--label")
			table.insert(argv, limpio)
		end
	end
	S.phase = "create"
	S.busy = true
	state.publishStatus()
	deps.cli.textBin("gh", argv, function(out: string?, err: string?)
		if err then
			S.error = err
			deps.host.notifyError("Kanban", err)
			state.finish("create falló")
			return
		end
		local url = string.match(out or "", "(https://github%.com/%S+)") or ""
		deps.host.notify("Kanban", deps.host.tr("status.created"))
		deps.host.publish(deps.keys.screen, {
			tab = "board",
			url = url,
			nonce = tostring(state.now()) .. ":" .. tostring(S.seq),
		})
		state.finish("issue creada")
		deps.board.refresh()
	end)
end

-- ── abrir enlace ──────────────────────────────────────────────────────

-- Sólo `http`/`https`: `xdg-open` abre lo que le pasen, y una URL con
-- `file://` o un esquema raro no es un enlace del panel. El esquema se
-- compara sin mayúsculas; el resto de la URL se abre tal cual.
local function open_url(deps, url: string): ()
	if not deps.state.cfgBool("open_links", true) then
		return
	end
	if not deps.host.commandExists("xdg-open") then
		deps.host.notifyError("Kanban", deps.host.tr("status.missing_xdg_open"))
		return
	end
	if url == "" then
		return
	end
	if string.match(string.lower(url), "^https?://") == nil then
		deps.host.log("[b3l0w-kanban] open_url: esquema no permitido: " .. url)
		return
	end
	deps.host.runAsync({ "xdg-open", url })
end

-- ── marcar leídas ─────────────────────────────────────────────────────

local function mark_read(deps, id: string, all: boolean): ()
	local argv = if all then gh.notificationsReadAll() else gh.notificationRead(id)
	deps.cli.textBin("gh", argv, function(_out: string?, err: string?)
		if err then
			deps.host.notifyError("Kanban", err)
			return
		end
		deps.feeds.refreshNotifications()
	end)
end

function M.make(deps): any
	return {
		create = function(req: any): ()
			create_issue(deps, req)
		end,
		openUrl = function(url: string): ()
			open_url(deps, url)
		end,
		markRead = function(id: string, all: boolean): ()
			mark_read(deps, id, all)
		end,
	}
end

return M
