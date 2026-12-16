--!strict
-- Tienda b3l0w (016): modulo PURO del catalogo. Ordena y normaliza lo que
-- publica el backend (`b3l0w settings catalog <categoria>` -> el JSON del CLI
-- tal cual: `programs`, `plugins`, `services` o `profiles`), valida nombres
-- antes de pasarlos como argv y filtra en memoria por nombre/descripcion/
-- version.
--
-- No conoce el host: ni `ui`, ni `noctalia`, ni procesos. El service lo usa
-- para validar lo que llega del panel y la pagina para dibujar. Cada
-- categoria tiene su clave y su identidad: los plugins y los servicios se
-- mutan por `id` (`autor/nombre`, `argos`), los programas por `name`.

local M = {}

M.CATEGORIES = { "apps", "plugins", "services", "system" }

M.TAB_KEY = {
	apps = "store.tab.apps",
	plugins = "store.tab.plugins",
	services = "store.tab.services",
	system = "store.tab.system",
}

-- La clave con la que cada categoria llega en el JSON del backend. El
-- backend no reescribe la respuesta: sale tal cual la del CLI (`b3l0w list
-- --json` -> `programs`, `b3l0w plugins list --json` -> `plugins`, etc).
M.CATEGORY_KEY = {
	apps = "programs",
	plugins = "plugins",
	services = "services",
	system = "profiles",
}

-- Las categorias que la tienda puede instalar o desinstalar. `system` es un
-- catalogo de lectura: los perfiles se aplican con `b3l0w install system`.
M.INSTALLABLE = { "apps", "plugins", "services" }

local function trim(value: string): string
	local first = string.sub(value, 1, 1)
	local last = string.sub(value, -1)
	if first ~= " " and first ~= "\t" and last ~= " " and last ~= "\t" then return value end
	return (string.gsub(value, "^%s*(.-)%s*$", "%1"))
end

function M.validCategory(category: any): boolean
	if type(category) ~= "string" then return false end
	for _, name in ipairs(M.CATEGORIES) do
		if name == category then return true end
	end
	return false
end

-- Una categoria se puede instalar desde la tienda.
function M.installable(category: any): boolean
	if type(category) ~= "string" then return false end
	for _, name in ipairs(M.INSTALLABLE) do
		if name == category then return true end
	end
	return false
end

-- Un nombre viaja como argv separado (`b3l0w settings catalog install <kind>
-- <name>`): nada de espacios, shell ni separadores de path. Los plugins usan
-- `autor/nombre`. El backend vuelve a validar.
function M.validName(name: any): boolean
	if type(name) ~= "string" then return false end
	if #name == 0 or #name > 80 then return false end
	if string.find(name, "..", 1, true) ~= nil then return false end
	if string.match(name, "^[a-z0-9][a-z0-9._-]*$") ~= nil then return true end
	return string.match(name, "^[a-z0-9][a-z0-9._-]*/[a-z0-9][a-z0-9._-]*$") ~= nil
end

-- El nombre segun el tipo: un plugin SIEMPRE es `autor/nombre`; un programa
-- o un servicio nunca llevan barra. El backend valida lo mismo.
function M.validNameFor(category: any, name: any): boolean
	if not M.validName(name) then return false end
	if category == "plugins" then
		return string.match(tostring(name), "^[a-z0-9][a-z0-9._-]*/[a-z0-9][a-z0-9._-]*$") ~= nil
	end
	if category == "apps" or category == "services" then
		return string.match(tostring(name), "^[a-z0-9][a-z0-9._-]*$") ~= nil
	end
	return M.validName(name)
end

local function textOf(value: any): string
	if type(value) == "string" then return value end
	if type(value) == "number" then return tostring(value) end
	return ""
end

-- El resumen de un perfil de sistema: los conteos que manda `b3l0w system
-- --json` (`packages`, `aur`, `flatpak`, `own`, `services`, `groups`,
-- `files`). Los perfiles no se instalan: son un catalogo de lectura.
local function profileCounts(raw: any): string
	local fields = { "packages", "aur", "flatpak", "own", "services", "groups", "files" }
	local parts: { string } = {}
	for _, field in ipairs(fields) do
		local value = raw[field]
		if type(value) == "number" then
			table.insert(parts, field .. " " .. tostring(value))
		end
	end
	return table.concat(parts, " · ")
end

-- Normaliza un item del catalogo. Cada categoria trae su propia forma: los
-- plugins tienen `id` y `installed_version`, los servicios `state`/`status`,
-- los perfiles son conteos. Se aceptan las variantes razonables del contrato
-- 015 (`name`/`id`, `installed`/`enabled`/`state`) para que un cambio menor de
-- shape no deje la tienda vacia; el resto se descarta.
function M.normalize(raw: any, category: any): any?
	if type(raw) ~= "table" then return nil end
	local cat = "apps"
	if type(category) == "string" and M.CATEGORY_KEY[category] ~= nil then cat = category end
	local id = textOf(raw.id)
	local name = textOf(raw.name)
	if cat == "plugins" or cat == "services" then
		-- La identidad para mutar es el id (`b3l0w/anilist`, `argos`).
		if id == "" then id = name end
	else
		-- Un programa (o un perfil) se muta por su nombre.
		if name ~= "" then id = name end
		if id == "" then id = name end
	end
	if id == "" then return nil end
	if name == "" then name = id end
	local catalogVersion = textOf(raw.version)
	local installedVersion = textOf(raw.installed_version)
	local version = catalogVersion
	local updateAvailable = raw.update_available == true
	local catalogBehind = raw.catalog_behind == true
	local installed = raw.installed == true
	local needsSudo = false
	local source = textOf(raw.source)
	local state = "available"
	local detail = ""
	if cat == "plugins" then
		if installedVersion ~= "" then version = installedVersion end
		if installed then
			if raw.enabled == true then state = "enabled" else state = "disabled" end
		end
		detail = textOf(raw.repo)
		if textOf(raw.plugin_api) ~= "" then
			detail = detail .. " · plugin_api " .. textOf(raw.plugin_api)
		end
	elseif cat == "services" then
		if installed then state = "installed" end
		detail = textOf(raw.state)
		if detail == "" then detail = textOf(raw.status) end
	elseif cat == "system" then
		-- Un perfil no se instala ni se desinstala desde la tienda.
		installed = false
		state = "profile"
		detail = profileCounts(raw)
	else
		if installed then state = "installed" end
		needsSudo = raw.needs_sudo == true or raw.needsSudo == true or raw.requires_root == true or raw.sudo == true
		if source == "pacman" or source == "system" then needsSudo = true end
	end
	local description = textOf(raw.description)
	if description == "" then description = textOf(raw.summary) end
	if description == "" and cat == "system" then description = detail end
	return {
		id = id,
		name = name,
		version = version,
		catalogVersion = catalogVersion,
		installedVersion = installedVersion,
		updateAvailable = updateAvailable,
		catalogBehind = catalogBehind,
		description = description,
		installed = installed,
		needsSudo = needsSudo,
		source = source,
		state = state,
		kind = cat,
		detail = detail,
	}
end

-- Lista ordenada por nombre y sin duplicados. Un payload sin la clave de la
-- categoria (o con `ok:false`) da lista vacia, nunca error: la pagina muestra
-- el estado vacio. `payload.items` queda como fallback para los falsos
-- viejos del arnes.
function M.items(payload: any, category: any): { any }
	local out: { any } = {}
	if type(payload) ~= "table" or payload.ok == false then return out end
	local cat = "apps"
	if type(category) == "string" then
		-- Una categoria desconocida no inventa items: la lista queda vacia.
		if M.CATEGORY_KEY[category] == nil then return out end
		cat = category
	end
	local raw = payload[M.CATEGORY_KEY[cat]]
	if type(raw) ~= "table" then raw = payload.items end
	if type(raw) ~= "table" then return out end
	local seen: { [string]: boolean } = {}
	for _, entry in ipairs(raw) do
		local item = M.normalize(entry, cat)
		if item ~= nil and seen[item.id] ~= true then
			seen[item.id] = true
			table.insert(out, item)
		end
	end
	table.sort(out, function(a: any, b: any): boolean
		return string.lower(a.name) < string.lower(b.name)
	end)
	return out
end

-- Busqueda en memoria: subcadena sin distinguir mayusculas sobre nombre,
-- descripcion y version. Query vacia devuelve la lista tal cual.
function M.filter(list: { any }, query: any): { any }
	if type(query) ~= "string" or trim(query) == "" then return list end
	local needle = string.lower(trim(query))
	local out: { any } = {}
	for _, item in ipairs(list) do
		local haystack = string.lower(item.name .. " " .. item.description .. " " .. item.version
			.. " " .. tostring(item.catalogVersion or "") .. " " .. tostring(item.installedVersion or ""))
		if string.find(haystack, needle, 1, true) ~= nil then
			table.insert(out, item)
		end
	end
	return out
end

-- Busca por identidad: el `id` del item (el nombre en los programas). Tambien
-- acepta el nombre visible, asi que un item sin `id` (un payload viejo) se
-- encuentra igual.
function M.find(list: { any }, id: any): any?
	if type(id) ~= "string" or id == "" then return nil end
	for _, item in ipairs(list) do
		if item.id == id then return item end
		if item.name == id then return item end
	end
	return nil
end

function M.count(list: { any }): number
	return #list
end

-- Los perfiles del sistema no se instalan desde la tienda.
function M.canInstall(item: any): boolean
	if type(item) ~= "table" then return false end
	if item.kind == "system" then return false end
	return item.installed ~= true
end

function M.canUninstall(item: any): boolean
	if type(item) ~= "table" then return false end
	if item.kind == "system" then return false end
	return item.installed == true
end

-- La clave i18n del estado del item. Los estados nuevos (enabled, disabled,
-- profile) tienen su propia clave. Si el item no trae `state` (un payload
-- viejo), se deriva de `enabled` e `installed`.
function M.stateKey(item: any): string
	local state = "available"
	if type(item) == "table" then
		if type(item.state) == "string" and item.state ~= "" then
			state = item.state
		elseif item.enabled == true then
			state = "enabled"
		elseif item.installed == true then
			state = "installed"
		end
	end
	local keys = {
		installed = "store.state.installed",
		available = "store.state.available",
		enabled = "store.state.enabled",
		disabled = "store.state.disabled",
		profile = "store.state.profile",
	}
	return keys[state] or "store.state.available"
end

-- Clave i18n de la pestana; una categoria desconocida cae en apps.
function M.tabKey(category: any): string
	if type(category) == "string" and M.TAB_KEY[category] ~= nil then return M.TAB_KEY[category] end
	return M.TAB_KEY.apps
end

-- Scopes de la ventana de actualizaciones. `channel` cambia el canal solo
-- despues de la confirmacion del usuario.
function M.validChannel(channel: any): boolean
	return channel == "stable" or channel == "edge"
end

return M
