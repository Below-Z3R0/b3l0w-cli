--!nocheck
-- Spec del service para la tienda y las actualizaciones (016): IPC, allowlist
-- de argv separado, timeout de 30 s, rechazo de nombres invalidos y que el
-- upgrade real se abra en terminal (nunca sudo/pacman/docker desde el plugin).

local ok = 0
local fallas = 0

local function check(nombre, cond, detalle)
	if cond then
		ok += 1
		return
	end
	fallas += 1
	print("FALLA: " .. nombre .. (detalle ~= nil and (" — " .. tostring(detalle)) or ""))
end

local function cmdsWith(...)
	local args = { ... }
	local out = {}
	for _, cmd in ipairs(commands) do
		local hit = #cmd.argv >= #args
		for index = 1, #args do
			if cmd.argv[index] ~= args[index] then hit = false end
		end
		if hit then table.insert(out, cmd) end
	end
	return out
end

local function exactCmd(argv)
	local out = nil
	for _, cmd in ipairs(commands) do
		if #cmd.argv == #argv then
			local same = true
			for index = 1, #argv do
				if cmd.argv[index] ~= argv[index] then same = false end
			end
			if same then out = cmd end
		end
	end
	return out
end

local function lastPublished(key)
	local out = nil
	for _, item in ipairs(sent) do
		if item.key == key then out = item.value end
	end
	return out
end

local function request(payload)
	fire(keys.request, payload)
end

local function arm(run, dec)
	reply_run(run)
	reply_decode(dec)
end


local OK = { exitCode = 0, stdout = '{"ok":true}' }
local FAIL = { exitCode = 1, stdout = '{"ok":false,"error":"fallo"}' }

-- La mutacion recarga el catalogo al terminar: consume DOS respuestas (la de
-- la mutacion y la de la recarga). Este helper las siembra juntas.
local function armMutate(dec)
	arm(OK, dec)
	arm(OK, dec)
end

S.trialSupported = false
S.trialProbeDone = true

-- ── 1. contrato espejado y allowlist ───────────────────────────────────────

local ipc = { "store", "store-install", "store-uninstall", "update-check",
	"update-status", "update-doctor", "update-channel" }
for _, name in ipairs(ipc) do
	local found = false
	for _, action in ipairs(keys.actions) do
		if action == name then found = true end
	end
	check("keys.luau declara la accion " .. name, found)
	check("service implementa la accion " .. name, ACTIONS[name] ~= nil)
end
check("allowlist: store es una pagina local", TARGETS.store ~= nil and TARGETS.store.kind == "page" and TARGETS.store.page == "store")
local targetCount = 0
for _ in pairs(TARGETS) do targetCount += 1 end
check("allowlist tiene 13 targets (10 de home + store + network + audio)", targetCount == 13, targetCount)

local function assertNoShellOrForbidden()
	for _, cmd in ipairs(commands) do
		for _, arg in ipairs(cmd.argv) do
			local text = tostring(arg)
			check("argv sin shell: " .. text, text ~= "sh" and text ~= "bash" and text ~= "-c")
			check("argv sin pacman/docker/sudo: " .. text, text ~= "pacman" and text ~= "docker" and text ~= "sudo")
		end
	end
end

-- ── 2. catalogo: lectura por categoria, timeout 30 s ───────────────────────

-- El backend devuelve el JSON del CLI tal cual: `programs` para los
-- programas, `plugins`, `services` y `profiles` (NO `items`).
local catPayload = { ok = true, programs = {
	{ name = "kitty", version = "0.40", installed = true },
	{ name = "btop", description = "Monitor" },
} }
arm(OK, catPayload)
request({ action = "store", category = "apps", nonce = "st-1" })
local cmds = cmdsWith("b3l0w", "settings", "catalog", "apps")
check("store llama a b3l0w settings catalog apps", #cmds == 1, #cmds)
check("store usa argv separado", cmds[1] ~= nil and #cmds[1].argv == 4, cmds[1] and #cmds[1].argv)
check("store usa timeout de 30 s", cmds[1] ~= nil and cmds[1].timeout == 30000, cmds[1] and cmds[1].timeout)
local stored = lastPublished(keys.store)
check("store publica status ready", stored ~= nil and stored.status == "ready", stored and stored.status)
check("store normaliza y ordena items", stored ~= nil and type(stored.items.apps) == "table" and #stored.items.apps == 2 and stored.items.apps[1].name == "btop")
check("store marca instalado", stored ~= nil and stored.items.apps[2].installed == true)

-- La categoria plugins lee la clave `plugins` y el id lleva barra.
arm(OK, { ok = true, plugins = {
	{ id = "b3l0w/anilist", name = "b3l0w AniList", version = "1.0.0", installed = true, enabled = true },
} })
request({ action = "store", category = "plugins", nonce = "st-2" })
local pluginsStored = lastPublished(keys.store)
check("plugins lee la clave plugins", pluginsStored ~= nil and #pluginsStored.items.plugins == 1,
	pluginsStored and pluginsStored.items.plugins and #pluginsStored.items.plugins)
check("plugins conserva el id con barra", pluginsStored ~= nil and pluginsStored.items.plugins[1].id == "b3l0w/anilist",
	pluginsStored and pluginsStored.items.plugins[1] and pluginsStored.items.plugins[1].id)

-- Categoria desconocida cae en apps (no arma argv raro).
arm(OK, { ok = true, programs = {} })
request({ action = "store", category = "../etc", nonce = "st-3" })
check("categoria invalida cae en apps", #cmdsWith("b3l0w", "settings", "catalog", "apps") == 2)

-- Error del backend: publica error sin romper.
arm(FAIL, { ok = false, error = "boom" })
request({ action = "store", category = "plugins", nonce = "st-4" })
local failed = lastPublished(keys.store)
check("error de catalogo queda visible", failed ~= nil and type(failed.error) == "string" and failed.error ~= "")
check("error de catalogo publica status error (H-03)", failed ~= nil and failed.status == "error", failed and failed.status)

-- ── 3. instalar / desinstalar ──────────────────────────────────────────────

-- La mutacion lleva el TIPO y el id, y confirma con `--yes`: sin eso el
-- backend la rechaza (exit 2).
armMutate({ ok = true })
request({ action = "store-install", id = "btop", name = "btop", kind = "apps", category = "apps", nonce = "st-5" })
local installCmd = exactCmd({ "b3l0w", "settings", "catalog", "install", "apps", "btop", "--yes" })
check("instalar usa b3l0w settings catalog install <kind> <id> --yes", installCmd ~= nil)
check("instalar usa timeout 30 s", installCmd ~= nil and installCmd.timeout == 30000)
local afterInstall = lastPublished(keys.store)
check("instalar publica resultado", afterInstall ~= nil and type(afterInstall.result) == "string" and afterInstall.result ~= "")
check("instalar limpia busy", afterInstall ~= nil and afterInstall.busy == nil)

-- Un plugin se muta por su id (`b3l0w/anilist`), no por su nombre.
armMutate({ ok = true })
request({ action = "store-install", id = "b3l0w/anilist", name = "b3l0w AniList", kind = "plugins", category = "plugins", nonce = "st-6" })
check("instalar un plugin usa su id con barra", exactCmd({ "b3l0w", "settings", "catalog", "install", "plugins", "b3l0w/anilist", "--yes" }) ~= nil)

-- Un plugin NO se puede instalar con el nombre corto (el backend lo rechaza).
local beforeBadPlugin = #commands
request({ action = "store-install", id = "anilist", name = "anilist", kind = "plugins", category = "plugins", nonce = "st-7" })
check("un plugin sin autor no lanza procesos", #commands == beforeBadPlugin)

-- Desinstalar.
armMutate({ ok = true })
request({ action = "store-uninstall", id = "kitty", name = "kitty", kind = "apps", category = "apps", nonce = "st-8" })
check("desinstalar usa b3l0w settings catalog uninstall <kind> <id> --yes", exactCmd({ "b3l0w", "settings", "catalog", "uninstall", "apps", "kitty", "--yes" }) ~= nil)
local afterUninstall = lastPublished(keys.store)
check("desinstalar publica resultado", afterUninstall ~= nil and type(afterUninstall.result) == "string")

-- Error de mutacion.
arm(FAIL, { ok = false, error = "no se pudo" })
request({ action = "store-install", id = "btop", name = "btop", kind = "apps", category = "apps", nonce = "st-9" })
local failedInstall = lastPublished(keys.store)
check("error de instalacion queda visible", failedInstall ~= nil and type(failedInstall.error) == "string" and failedInstall.error ~= "")
check("error de instalacion limpia busy", failedInstall ~= nil and failedInstall.busy == nil)

-- Nombre invalido: se corta antes de lanzar un proceso.
local beforeInvalid = #commands
request({ action = "store-install", id = "../evil", name = "../evil", kind = "apps", category = "apps", nonce = "st-10" })
check("nombre invalido no lanza procesos", #commands == beforeInvalid)
local invalid = lastPublished(keys.store)
check("nombre invalido reporta error", invalid ~= nil and type(invalid.error) == "string" and invalid.error ~= "")

-- La categoria system no se instala desde la tienda.
local beforeSystem = #commands
request({ action = "store-install", id = "desktop", name = "desktop", kind = "system", category = "system", nonce = "st-11" })
check("system no se instala desde la tienda", #commands == beforeSystem)

-- terminal = true: abre kitty con argv separado, nunca sudo/pacman.
request({ action = "store-install", id = "btop", name = "btop", kind = "apps", category = "apps", terminal = true, nonce = "st-12" })
check("terminal abre kitty --hold con b3l0w settings catalog install",
	exactCmd({ "kitty", "--hold", "-e", "b3l0w", "settings", "catalog", "install", "apps", "btop", "--yes" }) ~= nil)
request({ action = "store-uninstall", id = "btop", name = "btop", kind = "apps", category = "apps", terminal = true, nonce = "st-13" })
check("terminal de desinstalar usa el verbo correcto",
	exactCmd({ "kitty", "--hold", "-e", "b3l0w", "settings", "catalog", "uninstall", "apps", "btop", "--yes" }) ~= nil)

-- Al cerrar la terminal el catalogo puede haber cambiado: se relee. Las
-- respuestas van sembradas en orden: la de kitty y la del catalogo.
local antesRefresh = #cmdsWith("b3l0w", "settings", "catalog", "apps")
reply_run({ exitCode = 0 })
reply_run({ exitCode = 0, stdout = '{"ok":true,"programs":[]}' })
reply_decode({ ok = true, programs = {} })
request({ action = "store-install", id = "btop", name = "btop", kind = "apps", category = "apps", terminal = true, nonce = "st-14" })
check("cerrar la terminal relee el catalogo", #cmdsWith("b3l0w", "settings", "catalog", "apps") == antesRefresh + 1,
	#cmdsWith("b3l0w", "settings", "catalog", "apps"))

-- ── 4. actualizaciones: check/status/doctor/channel ────────────────────────

arm(OK, { ok = true, available = { { name = "kitty", current = "0.40", version = "0.41" } } })
request({ action = "update-check", nonce = "up-1" })
local checkCmd = exactCmd({ "b3l0w", "settings", "update", "check" })
check("update-check llama a b3l0w settings update check", checkCmd ~= nil)
check("update-check usa timeout 30 s", checkCmd ~= nil and checkCmd.timeout == 30000)
local upd = lastPublished(keys.updates)
check("update-check publica la seccion y el resultado", upd ~= nil and upd.section == "check" and type(upd.check) == "table" and upd.status == "ready")
check("update-check guarda las novedades", updates.availableCount(upd) == 1, updates.availableCount(upd))

arm(OK, { ok = true, channel = "stable", version = "0.2.0" })
request({ action = "update-status", nonce = "up-2" })
check("update-status llama a b3l0w settings update status", exactCmd({ "b3l0w", "settings", "update", "status" }) ~= nil)
local updStatus = lastPublished(keys.updates)
check("update-status publica statusInfo y canal", updStatus ~= nil and updStatus.section == "status" and updStatus.statusInfo ~= nil and updStatus.channel == "stable")

arm(OK, { ok = true, checks = { { name = "backend", ok = true } } })
request({ action = "update-doctor", nonce = "up-3" })
check("update-doctor llama a b3l0w settings update doctor", exactCmd({ "b3l0w", "settings", "update", "doctor" }) ~= nil)
local updDoctor = lastPublished(keys.updates)
check("update-doctor publica doctor", updDoctor ~= nil and updDoctor.section == "doctor" and updDoctor.doctor ~= nil)

arm(OK, { ok = true, channel = "stable" })
request({ action = "update-channel", nonce = "up-4" })
check("update-channel lee el canal actual", exactCmd({ "b3l0w", "settings", "update", "channel" }) ~= nil)
local updChannel = lastPublished(keys.updates)
check("update-channel publica el canal", updChannel ~= nil and updChannel.channel == "stable")
check("update-channel sin cambio no escribe canalResult", updChannel ~= nil and updChannel.channelResult == nil)

arm(OK, { ok = true, channel = "edge" })
request({ action = "update-channel", channel = "edge", nonce = "up-5" })
check("update-channel con canal llama a b3l0w settings update channel edge", exactCmd({ "b3l0w", "settings", "update", "channel", "edge" }) ~= nil)
local changed = lastPublished(keys.updates)
check("cambio de canal guarda channelResult y canal", changed ~= nil and changed.channel == "edge" and changed.channelResult ~= nil)

local beforeBadChannel = #commands
request({ action = "update-channel", channel = "nightly", nonce = "up-6" })
check("canal invalido no lanza procesos", #commands == beforeBadChannel)
local badChannel = lastPublished(keys.updates)
check("canal invalido reporta error", badChannel ~= nil and type(badChannel.error) == "string" and badChannel.error ~= "")

-- Upgrade: NO se ejecuta con sudo; se abre en terminal.
request({ action = "update-check", upgrade = true, nonce = "up-7" })
check("Actualizar abre kitty --hold -e b3l0w update", exactCmd({ "kitty", "--hold", "-e", "b3l0w", "update" }) ~= nil)
assertNoShellOrForbidden()

-- Error de update: publica status error.
arm(FAIL, { ok = false, error = "roto" })
request({ action = "update-check", nonce = "up-8" })
local updFail = lastPublished(keys.updates)
check("error de update queda visible", updFail ~= nil and updFail.status == "error" and type(updFail.error) == "string")

-- ── 5. nav por IPC: store y updates ────────────────────────────────────────

request({ action = "nav", page = "store", tab = "plugins", query = "kit", nonce = "nav-1" })
local navStore = lastPublished(keys.nav)
check("nav acepta store con pestana", navStore ~= nil and navStore.page == "store" and navStore.tab == "plugins" and navStore.query == "kit")
request({ action = "nav", page = "updates", section = "channel", nonce = "nav-2" })
local navUpd = lastPublished(keys.nav)
check("nav acepta updates con seccion", navUpd ~= nil and navUpd.page == "updates" and navUpd.section == "channel")
local beforeBadNav = #sent
request({ action = "nav", page = "tienda-falsa", nonce = "nav-3" })
check("nav rechaza paginas desconocidas", #sent == beforeBadNav)

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
