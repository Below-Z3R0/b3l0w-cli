-- Spec de lib/service/requests.luau con state y actions reales y stubs del host.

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

-- ── stubs ────────────────────────────────────────────────────────────

local CONFIG = { open_links = false }
local PUBLISHED = {}
local LOGS = {}
local ERRORS = {}
local COMMANDS = {}
local SAVES = {}

local host = {
	getConfig = function(key: string) return CONFIG[key] end,
	log = function(line: string) LOGS[#LOGS + 1] = line end,
	publish = function(key: string, value: any) PUBLISHED[key] = value end,
	notify = function() end,
	notifyError = function(_titulo: string, msg: string) ERRORS[#ERRORS + 1] = msg end,
	commandExists = function() return true end,
	pluginDataDir = function() return "/tmp" end,
	runAsync = function(argv: any)
		COMMANDS[#COMMANDS + 1] = argv
		return true
	end,
	tr = function(key: string) return key end,
}

local store = {
	load = function() return nil end,
	save = function(nombre: string, valor: any) SAVES[nombre] = valor end,
}

local keys = {
	status = "k.status", board = "k.board", meta = "k.meta",
	feed = "k.feed", screen = "k.screen", request = "k.request",
}

local gh = { asList = function(value: any) return type(value) == "table" and value or {} end }
local cli = { jsonBin = function() end, textBin = function() end }

local st = state.make({ host = host, gh = gh, store = store, keys = keys })

local calls = { meta = 0, metaReload = nil, board = 0, feeds = 0 }
local deps = {
	host = host, cli = cli, gh = gh, store = store, keys = keys, state = st,
	meta = {
		refresh = function(reload: boolean)
			calls.meta += 1
			calls.metaReload = reload
		end,
	},
	board = { refresh = function() calls.board += 1 end, move = function() end },
	feeds = {
		refreshAll = function() calls.feeds += 1 end,
		refreshNotifications = function() calls.feeds += 1 end,
	},
}
deps.actions = actions.make({
	host = host, cli = cli, gh = gh, keys = keys, state = st,
	board = { refresh = function() end },
	feeds = { refreshNotifications = function() end },
})
deps.requests = requests.make(deps)

-- ── nonce ────────────────────────────────────────────────────────────

deps.requests.handle({ action = "refresh", nonce = "n1" })
deps.requests.handle({ action = "refresh", nonce = "n1" })
check("nonce repetido no re-despacha", calls.meta == 1, calls.meta)
check("refresh recarga meta sin reload", calls.metaReload == false, tostring(calls.metaReload))
check("refresh refresca tablero y feeds", calls.board == 1 and calls.feeds == 1)

-- ── set_repo ─────────────────────────────────────────────────────────

calls.board = 0
calls.feeds = 0
SAVES = {}
PUBLISHED = {}
deps.requests.handle({ action = "set_repo", repo = "o/r", nonce = "n2" })

check("set_repo fija el repo", st.S.view.repo == "o/r", st.S.view.repo)
check("set_repo persiste view.json",
	type(SAVES["view.json"]) == "table" and SAVES["view.json"].repo == "o/r")
check("set_repo publica tablero vacío antes de gh",
	PUBLISHED[keys.board] ~= nil
		and PUBLISHED[keys.board].total == 0
		and #PUBLISHED[keys.board].columns == 0
		and PUBLISHED[keys.board].source == "issues")
check("set_repo publica el repo nuevo en status",
	PUBLISHED[keys.status] ~= nil and PUBLISHED[keys.status].repo == "o/r", PUBLISHED[keys.status] and PUBLISHED[keys.status].repo)
check("set_repo refresca tablero y feeds", calls.board == 1 and calls.feeds == 1)

-- ── view ─────────────────────────────────────────────────────────────

deps.requests.handle({ action = "view", tab = "notifications", nonce = "n3" })
check("view publica screen en el tab pedido",
	PUBLISHED[keys.screen] ~= nil and PUBLISHED[keys.screen].tab == "notifications")
check("view propaga el nonce",
	string.find(tostring(PUBLISHED[keys.screen].nonce), "n3", 1, true) ~= nil, PUBLISHED[keys.screen].nonce)

-- ── acción desconocida ───────────────────────────────────────────────

local ok = pcall(function()
	deps.requests.handle({ action = "nope", nonce = "n4" })
end)
check("acción desconocida no rompe y avisa", ok and #ERRORS > 0, #ERRORS)
check("payload que no es tabla se ignora", pcall(function() deps.requests.handle("basura") end))

-- ── open_url ─────────────────────────────────────────────────────────

local antes = #COMMANDS
CONFIG.open_links = false
deps.actions.openUrl("https://example.com/x")
check("open respeta open_links=false", #COMMANDS == antes, #COMMANDS)

CONFIG.open_links = true
deps.actions.openUrl("file:///etc/passwd")
check("open_url rechaza esquemas que no son http(s)", #COMMANDS == antes, #COMMANDS)

deps.actions.openUrl("https://example.com/x")
check("open_url abre https con xdg-open",
	#COMMANDS == antes + 1 and COMMANDS[#COMMANDS][1] == "xdg-open"
		and COMMANDS[#COMMANDS][2] == "https://example.com/x", #COMMANDS)

-- ── refresh_notifications: la acción nueva ─────────────────────────────

calls.feeds = 0
deps.requests.handle({ action = "refresh_notifications", nonce = "n5b" })
check("refresh_notifications: refresca las notificaciones", calls.feeds == 1, calls.feeds)

-- ── open con mark_read: marcar leída antes de abrir ───────────────────

-- Las acciones del service se observes en el orden: markRead y openUrl.
local orden = {}
local deps_orden = {
	host = host, cli = cli, gh = gh, store = store, keys = keys, state = st,
	meta = { refresh = function() end },
	board = { refresh = function() end, move = function() end },
	feeds = { refreshAll = function() end, refreshNotifications = function() end },
	actions = {
		create = function() end,
		openUrl = function(url: string) orden[#orden + 1] = "open:" .. tostring(url) end,
		markRead = function(id: string, all: boolean) orden[#orden + 1] = "mark:" .. tostring(id) end,
	},
}
deps_orden.requests = requests.make(deps_orden)

orden = {}
deps_orden.requests.handle({ action = "open", url = "https://x/1", id = "abc", mark_read = true, nonce = "m1" })
check("open: con mark_read marca leída la notificación",
	orden[1] == "mark:abc", orden[1])
check("open: con mark_read abre DESPUÉS de marcar",
	orden[2] == "open:https://x/1", orden[2])

orden = {}
deps_orden.requests.handle({ action = "open", url = "https://x/2", id = "def", nonce = "m2" })
check("open: sin mark_read no marca leída", #orden == 1 and orden[1] == "open:https://x/2", orden[1])

orden = {}
deps_orden.requests.handle({ action = "open", url = "https://x/3", mark_read = true, nonce = "m3" })
check("open: mark_read sin id no marca nada", #orden == 1 and orden[1] == "open:https://x/3", orden[1])

-- ── restore: el cache debe corresponder al view (B3) ─────────────────

local function restore_con(saved_view: any, cached: any)
	local publicado = nil
	local host2 = {
		getConfig = function() return nil end,
		log = function() end,
		publish = function(key: string, value: any)
			if key == keys.board then publicado = value end
		end,
	}
	local store2 = {
		load = function(nombre: string)
			if nombre == "view.json" then return saved_view end
			if nombre == "board.json" then return cached end
			return nil
		end,
		save = function() end,
	}
	local st2 = state.make({ host = host2, gh = gh, store = store2, keys = keys })
	st2.restore()
	return st2, publicado
end

local cache_issues = { source = "issues", repo = "o/A", columns = { { id = "open", cards = {} } }, total = 0 }

local st3, pub3 = restore_con({ source = "issues", repo = "o/B" }, cache_issues)
check("restore: descarta el cache de otro repo",
	st3.S.board == nil and pub3 == nil, st3.S.board)

local st4, pub4 = restore_con({ source = "issues", repo = "o/A" }, cache_issues)
check("restore: publica el cache del mismo repo",
	type(pub4) == "table" and pub4.repo == "o/A" and st4.S.board ~= nil)

local cache_proj = { source = "project", project = 7, owner = "o", columns = { {} }, total = 0 }
local st5, pub5 = restore_con({ source = "project", project = 7, owner = "otro" }, cache_proj)
check("restore: descarta el cache de proyecto con otro owner", pub5 == nil, pub5 and pub5.owner)

local st6, pub6 = restore_con({ source = "project", project = 7, owner = "o" }, cache_proj)
check("restore: publica el cache del mismo proyecto", type(pub6) == "table")

local st7, pub7 = restore_con({ source = "issues", repo = "o/A" }, cache_proj)
check("restore: descarta un cache de proyecto en view de issues", pub7 == nil)

print("")
print(tostring(passed) .. " ok, " .. tostring(failed) .. " fallidos")
if failed > 0 then
	error(tostring(failed) .. " checks fallidos")
end
