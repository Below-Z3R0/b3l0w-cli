-- Spec adversarial del service completo: entra por onIpc (el punto real de IPC)
-- y recorre las 11 acciones sobre los módulos de producción cableados.
-- El runner inlinea todos los módulos y service.luau después del preludio.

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

local function log_contiene(fragmento: string): boolean
	for i = #NOCT_LOGS, 1, -1 do
		if string.find(NOCT_LOGS[i], fragmento, 1, true) ~= nil then
			return true
		end
	end
	return false
end

local function status(): any
	return NOCT_PUB[keys_mod.status]
end

local function screen(): any
	return NOCT_PUB[keys_mod.screen]
end

-- ── registro del watcher ─────────────────────────────────────────────

check("arranque: el service se suscribe a la clave de request",
	NOCT_WATCH_KEY == keys_mod.request and type(NOCT_WATCH_CB) == "function",
	tostring(NOCT_WATCH_KEY))

-- ── onIpc: view, payloads y nonce ────────────────────────────────────

onIpc("view", { tab = "feeds", nonce = "v1" })
check("view: publica screen con el tab pedido", screen() ~= nil and screen().tab == "feeds",
	screen() and screen().tab)
check("view: el nonce de screen lleva marca y nonce",
	screen() ~= nil and string.find(tostring(screen().nonce), ":v1", 1, true) ~= nil,
	screen() and screen().nonce)

onIpc("view", 42)
check("onIpc: un payload no-tabla cae al tab por defecto",
	screen() ~= nil and screen().tab == "board", screen() and screen().tab)

onIpc("view", "{roto")
check("onIpc: un JSON roto no rompe y usa el event como acción",
	screen() ~= nil and screen().tab == "board", screen() and screen().tab)

local errores_antes = #NOCT_ERRORS
onIpc("", "")
check("onIpc: payload vacío no ensucia el log de errores",
	#NOCT_ERRORS == errores_antes,
	#NOCT_ERRORS - errores_antes)

local json_valido = '{"action":"view","tab":"calendar","nonce":"j1"}'
NOCT_DECODES[json_valido] = { action = "view", tab = "calendar", nonce = "j1" }
onIpc("ignorado", json_valido)
check("onIpc: un payload JSON string se decodifica y despacha",
	screen() ~= nil and screen().tab == "calendar"
		and string.find(tostring(screen().nonce), ":j1", 1, true) ~= nil,
	screen() and screen().tab)

NOCT_WATCH_CB({ action = "view", tab = "meta", nonce = "w1" })
check("watcher: el pedido publicado en state también se despacha",
	screen() ~= nil and screen().tab == "meta", screen() and screen().tab)

errores_antes = #NOCT_ERRORS
onIpc("nope", { action = "nope" })
check("onIpc: una acción desconocida avisa y no rompe",
	#NOCT_ERRORS > errores_antes
		and string.find(NOCT_ERRORS[#NOCT_ERRORS], "acción desconocida", 1, true) ~= nil,
	NOCT_ERRORS[#NOCT_ERRORS])

local corte_nonce = #NOCT_CMDS
onIpc("refresh", { action = "refresh", nonce = "n2" })
local tras_uno = #NOCT_CMDS
onIpc("refresh", { action = "refresh", nonce = "n2" })
check("nonce: el pedido repetido no se vuelve a despachar",
	tras_uno > corte_nonce and #NOCT_CMDS == tras_uno,
	tostring(corte_nonce) .. "/" .. tostring(tras_uno) .. "/" .. tostring(#NOCT_CMDS))
check("nonce: el pedido original sí despachó refresh",
	log_contiene("action=refresh"))

-- ── discover ─────────────────────────────────────────────────────────

local corte_discover = #NOCT_CMDS
onIpc("discover", {})
check("discover: refresca meta sin action explícita", #NOCT_CMDS > corte_discover,
	tostring(corte_discover) .. "/" .. tostring(#NOCT_CMDS))

-- ── set_repo ─────────────────────────────────────────────────────────

onIpc("set_repo", { repo = "o/adv", nonce = "n3" })
check("set_repo: fija el repo en status",
	status() ~= nil and status().repo == "o/adv", status() and status().repo)
check("set_repo: publica un tablero vacío antes de gh",
	NOCT_PUB[keys_mod.board] ~= nil and NOCT_PUB[keys_mod.board].total == 0
		and NOCT_PUB[keys_mod.board].source == "issues",
	NOCT_PUB[keys_mod.board] and NOCT_PUB[keys_mod.board].total)

-- ── set_source ───────────────────────────────────────────────────────

onIpc("set_source", { source = "basura", nonce = "n4" })
check("set_source: un source inválido cae a issues",
	status() ~= nil and status().source == "issues", status() and status().source)

onIpc("set_source", { source = "project", nonce = "n5" })
check("set_source: project se acepta", status() ~= nil and status().source == "project",
	status() and status().source)

-- ── set_project ──────────────────────────────────────────────────────

onIpc("set_project", { project = 7, owner = "acme", nonce = "n6" })
check("set_project: fija project, owner y source=project",
	status() ~= nil and status().project == 7 and status().owner == "acme"
		and status().source == "project",
	status() and (tostring(status().project) .. "/" .. tostring(status().owner)))

-- ── move ─────────────────────────────────────────────────────────────

onIpc("move", { id = "NO_EXISTE", target = "Done", nonce = "n7" })
check("move: una tarjeta inexistente deja error visible",
	status() ~= nil and type(status().error) == "string"
		and string.find(status().error, "tarjeta inexistente", 1, true) ~= nil,
	status() and status().error)

-- ── create ───────────────────────────────────────────────────────────

onIpc("create", { nonce = "n8" })
check("create: sin título deja error visible",
	status() ~= nil and status().error == "falta título o repositorio",
	status() and status().error)

local corte_create = #NOCT_CMDS
onIpc("create", { title = "nueva issue", nonce = "n9" })
local cmd_create = NOCT_CMDS[#NOCT_CMDS]
check("create: con título encola gh issue create con --title",
	#NOCT_CMDS == corte_create + 1 and type(cmd_create) == "string"
		and string.find(cmd_create, "gh 'issue' 'create'", 1, true) ~= nil
		and string.find(cmd_create, "--title", 1, true) ~= nil
		and string.find(cmd_create, "nueva issue", 1, true) ~= nil,
	cmd_create)
check("create: deja el service en fase create y busy",
	status() ~= nil and status().busy == true and status().phase == "create",
	status() and status().phase)

-- ── open: allowlist de esquemas ──────────────────────────────────────

local corte_open = #NOCT_CMDS
onIpc("open", { url = "file:///etc/passwd", nonce = "n10" })
check("open: file:// no se abre", #NOCT_CMDS == corte_open and log_contiene("esquema no permitido"))

onIpc("open", { url = "javascript:alert(1)", nonce = "n11" })
check("open: javascript: no se abre", #NOCT_CMDS == corte_open and log_contiene("javascript:alert(1)"))

onIpc("open", { url = "HTTP://Example.com/x", nonce = "n12" })
check("open: HTTP:// en mayúsculas se abre (esquema válido)",
	#NOCT_CMDS == corte_open + 1
		and type(NOCT_CMDS[#NOCT_CMDS]) == "table"
		and NOCT_CMDS[#NOCT_CMDS][1] == "xdg-open"
		and NOCT_CMDS[#NOCT_CMDS][2] == "HTTP://Example.com/x",
	#NOCT_CMDS)

onIpc("open", { url = "https://example.com/x", nonce = "n13" })
local cmd_open = NOCT_CMDS[#NOCT_CMDS]
check("open: https se abre con xdg-open",
	#NOCT_CMDS == corte_open + 2 and type(cmd_open) == "table"
		and cmd_open[1] == "xdg-open" and cmd_open[2] == "https://example.com/x",
	#NOCT_CMDS)

-- ── mark_read / mark_all_read ────────────────────────────────────────

local corte_read = #NOCT_CMDS
onIpc("mark_read", { id = "abc", nonce = "n14" })
local cmd_read = NOCT_CMDS[#NOCT_CMDS]
check("mark_read: encola el PATCH del hilo",
	#NOCT_CMDS == corte_read + 1 and type(cmd_read) == "string"
		and string.find(cmd_read, "notifications/threads/abc", 1, true) ~= nil,
	cmd_read)

local corte_all = #NOCT_CMDS
onIpc("mark_all_read", { nonce = "n15" })
local cmd_all = NOCT_CMDS[#NOCT_CMDS]
check("mark_all_read: encola el PUT de notifications",
	#NOCT_CMDS == corte_all + 1 and type(cmd_all) == "string"
		and string.find(cmd_all, "PUT", 1, true) ~= nil
		and string.find(cmd_all, "notifications", 1, true) ~= nil,
	cmd_all)

-- ── refresh_notifications: la acción nueva ─────────────────────────────

local corte_refresco = #NOCT_CMDS
onIpc("refresh_notifications", { nonce = "n16" })
check("refresh_notifications: encola la lectura de notificaciones",
	#NOCT_CMDS == corte_refresco + 1, tostring(#NOCT_CMDS) .. "/" .. tostring(corte_refresco))
check("refresh_notifications: el comando pide las notificaciones",
	string.find(tostring(NOCT_CMDS[#NOCT_CMDS]), "notifications", 1, true) ~= nil,
	NOCT_CMDS[#NOCT_CMDS])

-- ── open con mark_read: el PATCH sale antes del xdg-open ──────────────

local corte_mark = #NOCT_CMDS
onIpc("open", { url = "https://example.com/m", id = "hilo1", mark_read = true, nonce = "n17" })
check("open con mark_read: marca leída y abre",
	#NOCT_CMDS == corte_mark + 2, #NOCT_CMDS)
check("open con mark_read: el PATCH del hilo va primero",
	string.find(tostring(NOCT_CMDS[corte_mark + 1]), "notifications/threads/hilo1", 1, true) ~= nil,
	NOCT_CMDS[corte_mark + 1])
check("open con mark_read: el xdg-open va después",
	type(NOCT_CMDS[corte_mark + 2]) == "table" and NOCT_CMDS[corte_mark + 2][1] == "xdg-open",
	NOCT_CMDS[corte_mark + 2])

-- ── set_pref/reset_pref: overrides desde IPC ─────────────────────────

onIpc("set_pref", { key = "density", value = "compact", nonce = "n18" })
local prefs_pub = NOCT_PUB[keys_mod.prefs]
check("set_pref: publica el override en keys.prefs",
	type(prefs_pub) == "table" and prefs_pub.density == "compact",
	prefs_pub and prefs_pub.density)

onIpc("reset_pref", { key = "density", nonce = "n19" })
prefs_pub = NOCT_PUB[keys_mod.prefs]
check("reset_pref: quita el override",
	type(prefs_pub) == "table" and prefs_pub.density == nil,
	prefs_pub and prefs_pub.density)

print("")
print(tostring(passed) .. " ok, " .. tostring(failed) .. " fallidos")
if failed > 0 then
	error(tostring(failed) .. " checks fallidos")
end
