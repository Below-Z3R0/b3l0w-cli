--!nonstrict
-- Pantalla de b3l0w/kanban: estado, composición del cromo y despacho de vistas.
-- No define callbacks globales: cada entry (`panel_compact`, `float`) los publica.

local anim = require("./anim.luau")
local prefs = require("./prefs.luau")
local schema = require("./settings_schema.luau")
local layout = require("./layout.luau")
local theme = require("./theme.luau")
local keys = require("./keys.luau")
local tokens = require("./tokens.luau")
local format = require("./format.luau")
local size = require("./panel_size.luau")
local selectors = require("./selectors.luau")
local kit = require("./ui.luau")

local T = noctalia.tr
local M = {}

local SNAP = { status = nil, board = nil, meta = nil, feed = nil }

local S = {
	mode = "compact",
	open = false,
	-- Overrides de los ajustes: los publica el service en `keys.prefs`.
	prefs = {},
	tab = "board", screen = "board", search = "", assignee = "all", label = "all",
	staleOnly = false, notifFilter = "", activityTab = "prs", activityState = "all",
	feedFilter = "all", page = 1, hovered = nil, requests = 0, renderStamp = 0,
	repoQuery = "",
	-- El panel de ajustes pide confirmación antes de borrar todos los
	-- overrides: el primer click arma el botón, el segundo manda la acción.
	settingsArmed = false,
	-- Página del panel de ajustes (la del tablero vive en `page`).
	settingsPage = 1,
	form = { title = "", body = "", labels = "" },
	followLimit = 0,
	anim = { t = 1, from = 0, to = 0, ms = 220 },
}

local function snap(field: string, key: string): any
	local cached = SNAP[field]
	if type(cached) == "table" then
		return cached
	end
	local value = noctalia.state.get(key)
	return if type(value) == "table" then value else {}
end

local function status(): any return snap("status", keys.status) end
local function board(): any return snap("board", keys.board) end
local function meta(): any return snap("meta", keys.meta) end
local function feed(): any return snap("feed", keys.feed) end

-- El service manda los overrides en `keys.prefs`: se aplican al `prefs` del
-- front antes de renderizar para que el valor efectivo sea el mismo en los
-- dos lados (el service y el panel son VMs distintas).
local function applyPrefs(value: any): ()
	if type(value) == "table" then
		S.prefs = value
	else
		S.prefs = {}
	end
	prefs.set_overrides(S.prefs)
end

local function send(payload: any): ()
	S.requests += 1
	payload.nonce = tostring(math.floor(os.clock() * 1000)) .. ":" .. tostring(S.requests)
	noctalia.state.set(keys.request, payload)
end

local function ctx(): any
	return {
		search = S.search,
		assignee = S.assignee,
		label = S.label,
		staleOnly = S.staleOnly,
		login = tostring(status().login or ""),
		staleDays = tokens.staleDays(),
		showLabels = tokens.showLabels(),
		showAssignees = tokens.showAssignees(),
		showCounts = tokens.showCounts(),
	}
end

local render

local C = {
	ui = kit,
	theme = theme,
	tokens = tokens,
	layout = layout,
	format = format,
	selectors = selectors,
	panelSize = size,
	prefs = prefs,
	schema = schema,
	anim = anim,
	keys = keys,
	tr = T,
	S = S,
	send = send,
	snap = snap,
	ctx = ctx,
	status = status,
	board = board,
	meta = meta,
	feed = feed,
	render = function() render() end,
}

local chrome = require("./views/chrome.luau").build(C)
local boardView = require("./views/board.luau").build(C)
local overview = require("./views/overview.luau").build(C)
local notifications = require("./views/notifications.luau").build(C)
local activity = require("./views/activity.luau").build(C)
local following = require("./views/following.luau").build(C)
local repositories = require("./views/repositories.luau").build(C)
local repoPicker = require("./views/repo_picker.luau").build(C)
local createView = require("./views/create.luau").build(C)
local stateView = require("./views/state.luau").build(C)
local settingsView = require("./views/settings.luau").build(C)

local DASH = {
	overview = overview.render,
	notifications = notifications.render,
	activity = activity.render,
	following = following.render,
}

-- ── alto del cuerpo ──────────────────────────────────────────────────

local function showToolbar(): boolean
	return S.tab == "board" and S.screen == "board"
end

local function authBanner(): string
	local st = status()
	if st.auth == "auth_error" then
		return tostring(st.error or "")
	end
	return ""
end

local function boardBanner(): boolean
	if S.tab ~= "board" or S.screen ~= "board" or status().auth == "auth_error" then
		return false
	end
	return tostring(status().error or "") ~= "" and #selectors.list(board().columns) > 0
end

-- Alto del cuerpo = alto del entry − cromo − inset del host. Un número
-- explícito es lo que hace scrollear a los dashboards (F1).
local function bodyHeight(): number
	local parts = { tokens.panel.HEADER_H, tokens.panel.TABS_H, tokens.panel.FOOTER_H }
	local kids = 4
	if showToolbar() then
		parts[#parts + 1] = tokens.panel.TOOLBAR_H
		kids += 1
		if chrome.pagerVisible() then
			parts[#parts + 1] = tokens.panel.PAGER_H
			kids += 1
		end
	end
	if authBanner() ~= "" or boardBanner() then
		parts[#parts + 1] = tokens.panel.BANNER_H
		kids += 1
	end
	parts[#parts + 1] = tokens.panel.ROOT_GAP * (kids - 1)
	return size.bodyHeight(S.mode, size.chromeH(parts))
end

C.bodyH = bodyHeight

local NOTE = {
	no_repo = "status.no_repo",
	no_project = "status.no_project",
	issues_disabled = "status.issues_disabled",
	invalid_repo = "status.invalid_repo",
	no_issues = "status.no_issues",
	no_project_items = "status.no_project_items",
}

local function body(): any
	if S.screen == "settings" then
		return settingsView.render()
	elseif S.screen == "repos" then
		return repoPicker.render()
	elseif S.screen == "create" then
		return createView.render()
	end
	local data = board()
	local st = status()
	-- Con tarjetas en cache el tablero se muestra: el error de auth va como banner.
	if st.auth == "auth_error" and #selectors.list(data.columns) == 0 then
		return stateView.render()
	end
	if S.tab == "board" then
		local noteKey = NOTE[tostring(data.note or "")]
		if noteKey ~= nil then
			return stateView.render(T(noteKey))
		end
		if tostring(st.error or "") ~= "" and #selectors.list(data.columns) == 0 then
			return stateView.render(tostring(st.error))
		end
		if #selectors.list(data.columns) == 0 and (tonumber(st.cards) or 0) == 0 and st.busy == true then
			return stateView.render()
		end
		if #selectors.list(data.columns) == 0 and (tonumber(st.cards) or 0) == 0 then
			return stateView.render(T("status.empty_board"))
		end
		return boardView.render()
	end
	return (DASH[S.tab] or repositories.render)()
end

local lastTrace = ""

function render(): ()
	S.renderStamp += 1
	local st = status()
	local data = board()
	local trace = tostring(#selectors.list(data.columns)) .. " cols/" .. tostring(data.total or 0) .. " cards/"
		.. S.tab .. "/" .. S.screen .. "/" .. tostring(S.search) .. "/" .. tostring(st.auth)
		.. " repo=" .. tostring(st.repo or "")
		.. " | " .. selectors.view_stats(feed(), meta())
	if trace ~= lastTrace then
		lastTrace = trace
		noctalia.log("[b3l0w-kanban] " .. trace)
	end
	local children = { chrome.header(), chrome.tabBar() }
	if showToolbar() then
		children[#children + 1] = chrome.toolbar()
		if chrome.pagerVisible() then
			children[#children + 1] = chrome.pager()
		end
	end
	local auth = authBanner()
	if auth ~= "" then
		local row = {
			ui.glyph({ name = "alert-triangle", size = tokens.icon.xs, color = theme.warn() }),
			ui.label({ text = T("status.auth_banner", { error = auth }), fontSize = tokens.font.small, color = "on_surface_variant", maxLines = 2 }),
			ui.spacer({ flexGrow = 1 }),
			ui.button({
				text = T("panel.pick_repo"),
				controlSize = tokens.control.sm,
				variant = "outline",
				onClick = function()
					S.screen = "repos"
					render()
				end,
			}),
		}
		children[#children + 1] = ui.row({
			height = tokens.panel.BANNER_H,
			gap = tokens.space.md,
			align = "center",
			paddingH = tokens.space.md,
			radius = tokens.radius.sm,
			fill = "tertiary/0.18",
		}, row)
	end
	children[#children + 1] = body()
	children[#children + 1] = chrome.footer()
	-- D2/D17: la raíz no lleva width/height/fill ni padding; el host ya inseta.
	panel.render(ui.column({ align = "stretch", gap = tokens.panel.ROOT_GAP }, children))
end

-- El modo lo fija el entry; un `mode` nil no lo pisa (D1).
function M.open(_context: any, mode: string?): ()
	if mode == "compact" or mode == "float" then
		S.mode = mode
	end
	S.open = true
	lastTrace = ""
	SNAP.status = noctalia.state.get(keys.status)
	SNAP.board = noctalia.state.get(keys.board)
	SNAP.meta = noctalia.state.get(keys.meta)
	SNAP.feed = noctalia.state.get(keys.feed)
	local orden = noctalia.state.get(keys.screen)
	local ordered = false
	if type(orden) == "table" then
		for _, tab in ipairs(chrome.tabs) do
			if orden.tab == tab.id then
				S.tab = tab.id
				ordered = true
			end
		end
	end
	if not ordered then
		local defaultTab = tostring(tokens.cfg("default_dashboard", "board"))
		for _, tab in ipairs(chrome.enabledTabs()) do
			if tab.id == defaultTab then
				S.tab = defaultTab
			end
		end
	end
	S.screen = "board"
	S.page = 1
	S.repoQuery = ""
	S.settingsArmed = false
	S.settingsPage = 1
	S.renderStamp = 0
	applyPrefs(noctalia.state.get(keys.prefs))
	S.anim.t = if prefs.animations() then 0 else 1
	panel.setNeedsFrameTick(true)
	render()
	-- Un panel recién abierto con el estado viejo pide refresco sólo si el service no está ocupado.
	if status().busy ~= true and (tonumber(board().at) or 0) == 0 then
		send({ action = "refresh" })
	end
	-- `notification_refresh_on_open`: las notificaciones se releen al abrir,
	-- aunque el tab inicial no sea Notificaciones.
	if tokens.bool("notification_refresh_on_open", true) then
		send({ action = "refresh_notifications" })
	end
end

function M.close(): ()
	S.open = false
	S.hovered = nil
	S.screen = "board"
	S.settingsArmed = false
	S.repoQuery = ""
	panel.setNeedsFrameTick(false)
end

function M.key(chord: string, pressed: boolean): ()
	if not pressed then return end
	local tabs = chrome.enabledTabs()
	if #tabs == 0 then return end
	local index = 1
	for position, tab in ipairs(tabs) do
		if tab.id == S.tab then index = position end
	end
	local function jump(id: string, resetPage: boolean): ()
		S.tab = id
		S.screen = "board"
		if resetPage then S.page = 1 end
		S.anim.t = if prefs.animations() then 0 else 1
		render()
	end
	if chord == "Left" or chord == "Right" then
		local delta = if chord == "Right" then 1 else -1
		jump(tabs[((index - 1 + delta) % #tabs) + 1].id, true)
	elseif chord == "g" then
		jump(tabs[(index % #tabs) + 1].id, false)
	elseif chord == "Prior" or chord == "Next" then
		if S.screen == "board" and S.tab == "board" then
			local _, fit, page, pages = chrome.pageInfo()
			if pages > 1 then
				S.page = if chord == "Next" then math.min(pages, page + 1) else math.max(1, page - 1)
			end
		end
		render()
	end
end

function M.frameTick(delta: any): ()
	if S.anim.t >= 1 or not prefs.animations() then
		return
	end
	S.anim.t = math.min(1, S.anim.t + (tonumber(delta) or 16) / (S.anim.ms or 220))
	render()
end

function M.configChanged(): ()
	render()
end

-- ── suscripciones ────────────────────────────────────────────────────

local function watch(field: string, key: string): ()
	noctalia.state.watch(key, function(value: any)
		SNAP[field] = if type(value) == "table" then value else {}
		if S.open then
			render()
		end
	end)
end

watch("status", keys.status)
watch("board", keys.board)
watch("meta", keys.meta)
watch("feed", keys.feed)

noctalia.state.watch(keys.prefs, function(value: any)
	applyPrefs(value)
	if S.open then
		render()
	end
end)

noctalia.state.watch(keys.screen, function(value: any)
	if type(value) ~= "table" then
		return
	end
	if type(value.tab) == "string" and value.tab ~= "" then
		S.tab = value.tab
		S.screen = "board"
	end
	if type(value.url) == "string" and value.url ~= "" then
		noctalia.log("[b3l0w-kanban] issue creada en " .. value.url)
	end
	if S.open then
		render()
	end
end)

return M
