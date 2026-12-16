--!nocheck
-- Spec de los modelos puros de tienda y actualizaciones (016).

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

local S = storeModel
local U = updatesModel

-- ── tienda: categorias y nombres ───────────────────────────────────────────

check("cuatro categorias", #S.CATEGORIES == 4, #S.CATEGORIES)
for _, cat in ipairs({ "apps", "plugins", "services", "system" }) do
	check("categoria valida: " .. cat, S.validCategory(cat))
	check("clave i18n de pestana: " .. cat, S.tabKey(cat) == "store.tab." .. cat, S.tabKey(cat))
end
check("categoria desconocida rechazada", not S.validCategory("juegos"))
check("tabKey cae en apps", S.tabKey("juegos") == "store.tab.apps")

check("nombre simple valido", S.validName("btop"))
check("id de plugin valido", S.validName("b3l0w/anilist"))
check("un nombre simple tambien es valido", S.validName("anilist"))
check("un plugin sin autor no es valido", not S.validNameFor("plugins", "anilist"))
check("un plugin con autor es valido", S.validNameFor("plugins", "b3l0w/anilist"))
check("una app no lleva barra", not S.validNameFor("apps", "b3l0w/anilist"))
check("un servicio no lleva barra", not S.validNameFor("services", "b3l0w/anilist"))
check("id de plugin con doble barra rechazado", not S.validName("b3l0w/anilist/x"))
check("id de plugin con barra inicial rechazado", not S.validName("/anilist"))
check("id de plugin con barra final rechazado", not S.validName("b3l0w/"))
check("puntos dobles rechazados", not S.validName("a..b"))
check("nombre con guion y punto valido", S.validName("b3l0w-cli.extra"))
check("nombre con espacio rechazado", not S.validName("bt op"))
check("nombre con barra rechazado", not S.validName("../etc"))
check("nombre vacio rechazado", not S.validName(""))
check("nombre con shell rechazado", not S.validName("x;rm"))
check("nombre largo rechazado", not S.validName(string.rep("a", 90)))

-- ── tienda: normalizacion ──────────────────────────────────────────────────

local payload = {
	ok = true,
	items = {
		{ name = "kitty", version = "0.40", installed = true, description = "Terminal" },
		{ name = "btop", description = "Monitor" },
		{ id = "waybar", version = "1.12", source = "pacman" },
		{ name = "kitty", version = "0.41" }, -- duplicado: se conserva el primero
		{ name = "" },
		"basura",
	},
}
local list = S.items(payload)
check("items descarta invalidos y duplicados", #list == 3, #list)
check("orden alfabetico por nombre", list[1].name == "btop" and list[2].name == "kitty" and list[3].name == "waybar")
check("kitty instalado", list[2].installed == true and list[2].state == "installed")
check("btop disponible", list[1].installed == false and list[1].state == "available")
check("source pacman pide sudo", list[3].needsSudo == true)
check("canInstall/canUninstall", S.canInstall(list[1]) and not S.canUninstall(list[1]) and S.canUninstall(list[2]))
check("stateKey instalado", S.stateKey(list[2]) == "store.state.installed")
check("stateKey disponible", S.stateKey(list[1]) == "store.state.available")
check("items con ok:false da vacio", #S.items({ ok = false, items = { { name = "x" } } }) == 0)
check("items sin payload da vacio", #S.items(nil) == 0)

-- ── tienda: el catalogo real por categoria ──────────────────────────────────
--
-- El backend devuelve el JSON del CLI tal cual: `programs` para los
-- programas, `plugins`, `services` y `profiles` (NO `items`).

local appsPayload = { ok = true, programs = {
	{ name = "boot-preview", version = "v0.2.3", path = "/usr/bin/boot-preview", installed = true },
	{ name = "kitty", version = "0.40", description = "Terminal", installed = false },
} }
local pluginsPayload = { ok = true, plugins = {
	{ id = "b3l0w/anilist", name = "b3l0w AniList", version = "1.0.0", plugin_api = 43,
		repo = "x/anilist", installed = true, installed_version = "1.0.0", origin = "source",
		enabled = true, update_available = false },
	{ id = "b3l0w/audio", name = "b3l0w Audio", version = "2.0.0", installed = false },
} }
local servicesPayload = { ok = true, services = {
	{ id = "argos", name = "Argos", repo = "x/argos", image = "x/argos:latest", state = "ready",
		status = "disponible", installed = false, variants = { "cpu" }, available = { "cpu" },
		gpu = true, ports = { 6333 } },
} }
local systemPayload = { ok = true, profiles = {
	{ name = "desktop", packages = 282, aur = 10, flatpak = 3, own = 3, services = 15, groups = 10, files = 4 },
} }

local appsList = S.items(appsPayload, "apps")
check("apps lee la clave programs", #appsList == 2, #appsList)
check("apps ordena por nombre", appsList[1].name == "boot-preview" and appsList[2].name == "kitty")
check("apps toma el id del nombre", appsList[1].id == "boot-preview", appsList[1].id)
check("apps marca instalado", appsList[1].installed == true and appsList[1].state == "installed")

local pluginsList = S.items(pluginsPayload, "plugins")
check("plugins lee la clave plugins", #pluginsList == 2, #pluginsList)
check("plugins usa el id con barra", pluginsList[1].id == "b3l0w/anilist", pluginsList[1].id)
check("plugins conserva el nombre visible", pluginsList[1].name == "b3l0w AniList", pluginsList[1].name)
check("plugins muestra la version instalada", pluginsList[1].version == "1.0.0", pluginsList[1].version)
check("plugins habilitado queda enabled", pluginsList[1].state == "enabled", pluginsList[1].state)
check("plugins sin instalar queda available", pluginsList[2].state == "available", pluginsList[2].state)
check("plugins guarda el repo en el detalle", pluginsList[1].detail ~= nil and string.find(pluginsList[1].detail, "x/anilist", 1, true) ~= nil,
	pluginsList[1].detail)
check("plugins no pide sudo", pluginsList[1].needsSudo == false)

local servicesList = S.items(servicesPayload, "services")
check("services lee la clave services", #servicesList == 1, #servicesList)
check("services usa el id", servicesList[1].id == "argos", servicesList[1].id)
check("services guarda el estado como detalle", servicesList[1].detail == "ready", servicesList[1].detail)
check("services no tiene enabled", servicesList[1].state == "available", servicesList[1].state)

local systemList = S.items(systemPayload, "system")
check("system lee la clave profiles", #systemList == 1, #systemList)
check("system usa el nombre como id", systemList[1].id == "desktop", systemList[1].id)
check("system no se puede instalar", not S.canInstall(systemList[1]) and not S.canUninstall(systemList[1]))
check("system tiene su propio estado", S.stateKey(systemList[1]) == "store.state.profile", S.stateKey(systemList[1]))
check("system muestra los conteos", string.find(systemList[1].detail, "packages 282", 1, true) ~= nil, systemList[1].detail)

check("una categoria desconocida da vacio", #S.items(appsPayload, "inventado") == 0)
check("el payload sin la clave da vacio", #S.items({ ok = true }, "plugins") == 0)
check("stateKey enabled", S.stateKey(pluginsList[1]) == "store.state.enabled", S.stateKey(pluginsList[1]))
check("stateKey disabled", S.stateKey(S.normalize({ id = "x/y", name = "X", installed = true }, "plugins")) == "store.state.disabled",
	S.stateKey(S.normalize({ id = "x/y", name = "X", installed = true }, "plugins")))

-- ── tienda: busqueda en memoria ────────────────────────────────────────────

check("filter vacio devuelve todo", #S.filter(list, "") == 3)
check("filter por nombre", #S.filter(list, "KIT") == 1 and S.filter(list, "KIT")[1].name == "kitty")
check("filter por descripcion", #S.filter(list, "monitor") == 1 and S.filter(list, "monitor")[1].name == "btop")
check("filter por version", #S.filter(list, "1.12") == 1 and S.filter(list, "1.12")[1].name == "waybar")
check("filter sin coincidencias da vacio", #S.filter(list, "zzz") == 0)
check("find por id", S.find(list, "waybar") ~= nil and S.find(list, "nope") == nil)
check("find por nombre visible", S.find(pluginsList, "b3l0w AniList") ~= nil)
check("count", S.count(list) == 3)
check("canal valido", S.validChannel("stable") and S.validChannel("edge") and not S.validChannel("beta"))

-- ── actualizaciones: check ─────────────────────────────────────────────────

local checkPayload = {
	ok = true,
	available = {
		{ name = "kitty", current = "0.40", version = "0.41" },
		"btop 1.4",
		{ name = "nope", version = "2" },
	},
}
local parsed = U.check(checkPayload)
check("check ordena y normaliza", parsed.count == 3, parsed.count)
check("check primer item btop", parsed.items[1].name == "btop" and parsed.items[1].current == "" and parsed.items[1].target == "1.4")
check("check kitty current/target", parsed.items[2].name == "kitty" and parsed.items[2].current == "0.40" and parsed.items[2].target == "0.41")
check("availableCount sobre payload", U.availableCount({ check = checkPayload }) == 3)
check("availableCount vacio", U.availableCount(nil) == 0)
check("check con ok:false da vacio", U.check({ ok = false, available = { "x" } }).count == 0)
check("seccion valida", U.validSection("check") and U.validSection("channel") and not U.validSection("upgrade"))

-- ── actualizaciones: doctor y canal ────────────────────────────────────────

local doc = U.doctor({ ok = true, checks = {
	{ name = "backend", ok = true, detail = "listo" },
	{ name = "sudo", ok = false, detail = "sin tty" },
	{ name = "red", pass = true },
	{ check = "sin ok" },
} })
check("doctor cuenta ok y fallas", doc.okCount == 2 and doc.failCount == 2, tostring(doc.okCount) .. "/" .. tostring(doc.failCount))
check("doctor allOk falso si hay fallas", doc.allOk == false)
check("doctor detalle", doc.checks[1].detail == "listo" and doc.checks[2].ok == false)
check("doctor sin checks no es allOk", U.doctor({ ok = true }).allOk == false)
check("doctor todo ok", U.doctor({ ok = true, checks = { { name = "a", ok = true } } }).allOk == true)

check("channel de payload", U.channelOf({ ok = true, channel = "edge" }) == "edge")
check("channel con tabla", U.channelOf({ channel = { name = "stable" } }) == "stable")
check("channel desconocido da vacio", U.channelOf({ channel = "nightly" }) == "")

local rows = U.statusRows({ ok = true, channel = "stable", version = 2, nested = { a = 1 }, flag = true })
local labels = {}
for _, entry in ipairs(rows) do
	labels[#labels + 1] = entry.label .. "=" .. entry.value
end
check("statusRows ordena escalares sin ok ni anidados", table.concat(labels, ",") == "channel=stable,flag=true,version=2", table.concat(labels, ","))

-- ── P8f: actualizaciones con JSON real y tienda M ─────────────────────────

local realCheck = U.check({ available = {
	{ kind = "system", name = "repo", count = 7 },
	{ kind = "desktop", name = "umbriel-git", latest = "1:0.1.0.r1225.2339fc3-3" },
} })
check("check real lee count y kind", realCheck.count == 2
	and realCheck.items[1].name == "repo" and realCheck.items[1].count == 7 and realCheck.items[1].kind == "system"
	and realCheck.items[2].kind == "desktop" and realCheck.items[2].target == "1:0.1.0.r1225.2339fc3-3",
	tostring(realCheck.items[1].count) .. "/" .. tostring(realCheck.items[1].kind))
check("check real no inventa current", realCheck.items[2].current == "")

local realStatus = U.statusRows({
	base = { updater = "/usr/sbin/cachy-update", available = true, repo = 7, aur = 0 },
	ok = true,
	plugins = { { id = "b3l0w/audio", update_available = true }, { id = "b3l0w/anilist", update_available = false } },
})
local statusByKey = {}
for _, row in ipairs(realStatus) do statusByKey[tostring(row.key)] = row end
check("status real aplana base", statusByKey["base.repo"] ~= nil and statusByKey["base.repo"].value == "7"
	and statusByKey["base.aur"] ~= nil and statusByKey["base.aur"].value == "0"
	and statusByKey["base.updater"] ~= nil and statusByKey["base.updater"].value == "/usr/sbin/cachy-update"
	and statusByKey["base.available"] ~= nil and statusByKey["base.available"].valueKey == "updates.common.yes")
check("status real resume plugins", statusByKey["plugins"] ~= nil and statusByKey["plugins"].value == "1/2"
	and statusByKey["plugins"].valueKey == "updates.status.pluginsValue"
	and statusByKey["plugins"].args.updates == "1" and statusByKey["plugins"].args.total == "2")
check("status real usa claves i18n", statusByKey["base.repo"].label == "updates.status.repo")

local warnDoctor = U.doctor({ ok = true, checks = {
	{ name = "terminal", ok = true, level = "warn", detail = "sin terminal: b3l0w update solo podra actualizar programas" },
	{ name = "programas", ok = true, detail = "a" },
	{ name = "programas", ok = true, detail = "b" },
} })
check("doctor real conserva level warn", warnDoctor.warnCount == 1 and warnDoctor.checks[1].warn == true
	and warnDoctor.checks[1].level == "warn" and warnDoctor.allOk == false)
check("doctor conserva checks repetidos", #warnDoctor.checks == 3
	and warnDoctor.checks[2].name == "programas" and warnDoctor.checks[3].name == "programas")

local audioPlugin = S.normalize({
	id = "b3l0w/audio", name = "b3l0w Audio", version = "1.0.0", installed = true,
	installed_version = "2.0.0", enabled = true, catalog_behind = true, update_available = false,
}, "plugins")
check("store normaliza version de catalogo vs instalada", audioPlugin.catalogVersion == "1.0.0"
	and audioPlugin.installedVersion == "2.0.0" and audioPlugin.version == "2.0.0")
check("store conserva catalog_behind", audioPlugin.catalogBehind == true and audioPlugin.updateAvailable == false)
local updPlugin = S.normalize({
	id = "b3l0w/foo", name = "Foo", version = "2.0.0", installed = true,
	installed_version = "1.0.0", update_available = true,
}, "plugins")
check("store conserva update_available", updPlugin.updateAvailable == true and updPlugin.catalogBehind == false
	and updPlugin.catalogVersion == "2.0.0" and updPlugin.installedVersion == "1.0.0")

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
