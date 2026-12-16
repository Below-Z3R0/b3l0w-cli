--!strict
-- Nucleo del panel: router `home` / `umbriel`. No define callbacks globales del
-- host: `float.luau` es el wrapper fino. El panel NO lanza procesos ni escribe
-- TOML: publica un pedido y el service es el unico que habla con el backend.

local layout = require("./layout.luau")
local theme = require("./theme.luau")
local kit = require("./ui.luau")
local tokens = require("./tokens.luau")
local keys = require("./keys.luau")
local home = require("./home.luau")
local prefs = require("./prefs.luau")
local umbSchema = require("./umbriel/schema.luau")
local umbControls = require("./umbriel/controls.luau")
local umbPage = require("./umbriel/page.luau")
local structures = require("./umbriel/structures.luau")
local structPage = require("./umbriel/structure_page.luau")
local keybinds = require("./umbriel/keybinds.luau")
local chordMod = require("./umbriel/chord.luau")
local keybindsPage = require("./umbriel/keybinds_page.luau")
local actionList = require("./umbriel/actions.luau")
local matches = require("./umbriel/matches.luau")
local appsModel = require("./umbriel/apps.luau")
local presets = require("./umbriel/presets.luau")
local presetsPage = require("./presets_page.luau")
local backups = require("./umbriel/backups.luau")
local backupsPage = require("./backups_page.luau")
local storeMod = require("./store.luau")
local updatesMod = require("./updates.luau")
local storePage = require("./store_page.luau")
local updPage = require("./updates_page.luau")
local noctaliaModel = require("./noctalia/model.luau")
local noctaliaPage = require("./noctalia_page.luau")
local netModel = require("./network_model.luau")
local netPage = require("./network_page.luau")
local audioModel = require("./audio_model.luau")
local audioPage = require("./audio_page.luau")
local tailscaleModel = require("./tailscale_model.luau")
local tailscalePage = require("./tailscale_page.luau")
local sunshineModel = require("./sunshine_model.luau")
local sunshinePage = require("./sunshine_page.luau")
local labels = require("./umbriel/labels.luau")

local T = noctalia.tr
local KEY = keys.snapshot
local REQUEST_KEY = keys.request
local UMB_KEY = keys.umbriel
local STRUCT_KEY = keys.structures
local KBD_KEY = keys.keybinds
local ACT_KEY = keys.actionPicker
local MATCH_KEY = keys.matchPicker
local APP_KEY = keys.appPicker
local PR_KEY = keys.presets
local TRIAL_KEY = keys.trial
local BK_KEY = keys.backups
local STORE_KEY = keys.store
local UPD_KEY = keys.updates
local NOCT_KEY = keys.noctalia
local NET_KEY = keys.network
local AUD_KEY = keys.audio
local TS_KEY = keys.tailscale
local SUN_KEY = keys.sunshine
local NAV_KEY = keys.nav
local L = tokens.layout

-- `umb` es estado de vista (busqueda, filtro, dominio activo): no viaja al
-- service, que solo recibe escrituras. `error` guarda el mensaje local o el
-- que devolvio el backend en el ultimo `set`.
local S = {
	page = "home",
	req = 0,
	open = false,
	data = nil :: any,
	umbData = nil :: any,
	umb = {
		query = "",
		filter = "all",
		domain = nil :: any,
		page = 1,
		error = nil :: any,
		-- Picker de acciones (P8b): campo `format = action` de la pagina de
		-- Umbriel. Mismo patron que B4c: la lista la publica el service.
		picker = {
			open = false,
			key = nil :: any,
			query = "",
			index = 1,
			manual = false,
			requested = false,
		},
	},
	-- editor de estructuras (B3a): raiz activa, item seleccionado, borrador
	-- local y su estado. `dirty` es la unica fuente del aviso sin guardar.
	structData = nil :: any,
	struct = {
		root = "",
		key = nil :: any,
		name = "",
		value = nil :: any,
		draft = nil :: any,
		dirty = false,
		confirm = nil :: any,
		-- Cambio de raiz/item pedido con cambios sin guardar: { kind, id|key }.
		-- Mientras exista, el cuerpo muestra el pedido de descarte.
		pending = nil :: any,
		error = nil :: any,
		fieldPage = 1,
		itemPage = 1,
		-- Picker de `match` (B3d): abierto, campo que se esta eligiendo,
		-- busqueda e indice resaltado sobre la lista FILTRADA (1-based).
		picker = {
			open = false,
			field = nil :: any,
			query = "",
			index = 1,
			requested = false,
		},
		-- Picker de apps (P8c): `spawn_when_empty` elige de las `.desktop`.
		-- Mismo contrato que el picker de `match`: abierto, campo, busqueda e
		-- indice resaltado sobre la lista FILTRADA (1-based).
		apps = {
			open = false,
			path = nil :: any,
			query = "",
			index = 1,
			requested = false,
		},
	},
	-- atajos de Umbriel (B4): pestaña activa, fila seleccionada, borradores y
	-- su estado. `dirty` es la unica fuente del aviso sin guardar.
	kbData = nil :: any,
	-- acciones del picker (B4c): lo que publica el service desde `umbriel msg --help`.
	actData = nil :: any,
	-- coincidencias del picker de `match` (B3d): lo que publica el service.
	mtData = nil :: any,
	-- apps `.desktop` del picker de `spawn_when_empty` (P8c).
	appsData = nil :: any,
	kb = {
		mode = "keybinds",
		-- Pagina visible de la lista paginada (P8c); nil = sigue a la seleccion.
		listPage = nil :: any,
		selected = nil :: any,
		globalKey = nil :: any,
		doc = nil :: any,
		gdoc = nil :: any,
		draft = nil :: any,
		gdraft = nil :: any,
		dirty = false,
		confirm = false,
		-- Captura fisica de teclas (B4b): `capturing` dice que el panel espera
		-- una pulsacion y `captureTarget` que campo la llena ("chord" o
		-- "gchord").
		capturing = false,
		captureTarget = nil :: any,
		-- Picker de acciones (B4c): abierto, busqueda e indice resaltado sobre
		-- la lista FILTRADA (1-based). `manual` es el fallback: el input de
		-- texto otra vez, para acciones con argumentos o que Umbriel no lista.
		picker = {
			open = false,
			query = "",
			index = 1,
			manual = false,
			requested = false,
		},
		error = nil :: any,
		globalApp = nil :: any,
		globalId = nil :: any,
	},
	-- presets de Noctalia (B5): pagina propia. `id` es el preset en detalle,
	-- `confirm` el pedido pendiente ({kind="apply"|"delete", id}) y `busy` el
	-- proceso en vuelo (aplicar, guardar o borrar).
	prData = nil :: any,
	pr = {
		id = nil :: any,
		name = "",
		listPage = 1,
		confirm = nil :: any,
		busy = false,
		error = nil :: any,
		hasList = false,
	},
	-- backups (B6): historial del backend, backup en detalle y resultado del
	-- restore. `confirm` es el pedido pendiente (un click y restaura).
	bkData = nil :: any,
	bk = {
		id = nil :: any,
		listPage = 1,
		confirm = false,
		busy = false,
		error = nil :: any,
		hasList = false,
	},
	-- trial general (B6): el service publica el estado y el shell dibuja el
	-- banner. Es global: se ve en Estructuras, Atajos y Backups.
	trialData = nil :: any,
	-- tienda b3l0w (016): catalogo por pestana, busqueda en memoria, item en
	-- detalle y confirmacion pendiente de instalar/desinstalar.
	stData = nil :: any,
	st = {
		tab = "apps",
		query = "",
		page = 1,
		id = nil :: any,
		confirm = nil :: any,
		busy = false,
		result = nil :: any,
		error = nil :: any,
		hasData = false,
	},
	-- ventana de actualizaciones (016): se dibuja como ventana sobre la pagina
	-- anterior (`back`); `section` es check|status|doctor|channel y `confirm`
	-- el cambio de canal pendiente.
	updData = nil :: any,
	-- huecos de Noctalia (P1): seccion activa, confirmacion pendiente de G4
	-- y error de la ultima lectura o escritura.
	ncData = nil :: any,
	nc = {
		section = "plantillas",
		page = 1,
		confirm = nil :: any,
		error = nil :: any,
		hasData = false,
	},
	-- Red (P2): seccion activa (wifi/bluetooth/firewall), red o dispositivo
	-- elegido y el nonce del input de contrasena (para limpiarlo al enviar).
	netData = nil :: any,
	net = {
		section = "wifi",
		ssid = nil :: any,
		address = nil :: any,
		passNonce = 0,
		passwordDraft = "",
		wifiPage = 1,
		btPage = 1,
		error = nil :: any,
		result = nil :: any,
		hasData = false,
	},
	-- Audio (P3): seccion activa (devices/codecs/easyeffects) y el estado de
	-- la ultima lectura o accion.
	audData = nil :: any,
	aud = {
		section = "devices",
		audioPage = 1,
		error = nil :: any,
		result = nil :: any,
		hasData = false,
	},
	-- Tailscale (P7): estado publicado por el service (backendState, IPs,
	-- nodos) y el error/resultado de la ultima accion.
	tsData = nil :: any,
	ts = {
		error = nil :: any,
		result = nil :: any,
		rootRequired = false,
		hasData = false,
		confirmDown = false,
		nodesPage = 1,
		-- P8d-3/4: borradores y confirmaciones de Serve/Funnel y avanzadas.
		serveKind = "serve",
		servePort = "",
		serveLocal = "",
		serveConfirm = nil :: any,
		serveOff = nil :: any,
		advRoutes = nil :: any,
		advConfirm = nil :: any,
	},
	-- Sunshine (P7): estado del servicio, version, config y apps en solo
	-- lectura (el service nunca publica credenciales).
	sunData = nil :: any,
	sun = {
		error = nil :: any,
		result = nil :: any,
		hasData = false,
		confirmOp = nil :: any,
		appsPage = 1,
		-- CRUD de apps (P8d-2): formulario abierto y borrado pendiente.
		appForm = { open = false, mode = "add", index = nil :: any, draft = nil :: any, errors = {} },
		appDelete = nil :: any,
		logsPage = 1,
	},
	upd = {
		open = false,
		section = "check",
		page = 1,
		confirm = nil :: any,
		busy = false,
		error = nil :: any,
		back = "home",
	},
}
local M = {}

-- `render` se llama desde las vistas (volver de Umbriel) y todavia no existe
-- cuando se declaran: la local va ANTES de la primera vista y se asigna despues.
local render: () -> () = function() end
-- `openKeybinds` lo llama la cabecera de Umbriel (B4), que se declara antes
-- del bloque de atajos: sin la local adelante, la cabecera captura un global
-- nil y el boton no abre nada.
local openKeybinds: () -> () = function() end
-- `openPresets` lo llama la cabecera de la home: misma razon que arriba.
local openPresets: () -> () = function() end
-- `openBackups` lo llama la cabecera de la home: misma razon que arriba.
local openBackups: () -> () = function() end
-- Tienda y actualizaciones (016): la cabecera de la home y la tienda las abren.
local openStore: (string?) -> () = function() end
local openUpdates: (string?) -> () = function() end
-- La cabecera de la home abre la pagina de los huecos de Noctalia (P1).
local openNoctalia: (string?) -> () = function() end

local function data(): { [string]: any }?
	local value = S.data
	return type(value) == "table" and value or nil
end

local function backend(): { [string]: any }
	local d = data()
	if d == nil or type(d.backend) ~= "table" then return {} end
	return d.backend
end

-- Un pedido por click: nonce unico para que el service no lo ejecute dos veces.
local function publish(action: string, extra: any?): ()
	S.req += 1
	local payload: any = {
		action = action,
		nonce = tostring(noctalia.nowMs()) .. ":" .. tostring(S.req),
	}
	if type(extra) == "table" then
		for name, value in pairs(extra) do payload[name] = value end
	end
	noctalia.state.set(REQUEST_KEY, payload)
end

local function statusChip(): any?
	if not prefs.showStatus() then return nil end
	local b = backend()
	if b.available == true then
		local text = T("home.status.ready")
		local version = b.version
		if type(version) == "string" and version ~= "" then
			text = T("home.status.version", { version = version })
		end
		return kit.statusChip(text, "ok")
	end
	if b.available == false then
		local reason = b.reason
		if reason == "checking" then return kit.statusChip(T("home.status.checking"), "muted") end
		return kit.statusChip(T("home.status.missing"), "warn")
	end
	return kit.statusChip(T("home.status.checking"), "muted")
end

-- ── Umbriel ─────────────────────────────────────────────────────────────────

local function umbrielIndex(): any?
	local d = S.umbData
	if type(d) == "table" and type(d.order) == "table" and type(d.domains) == "table" then
		return { order = d.order, domains = d.domains, total = d.total, revision = d.revision }
	end
	return nil
end

local function openUmbriel(): ()
	S.page = "umbriel"
	S.umb.error = nil
	S.umb.picker.open = false
	S.umb.picker.key = nil
	S.umb.picker.query = ""
	S.umb.picker.index = 1
	S.umb.picker.manual = false
	-- El service cachea: si ya tiene el snapshot responde al toque.
	publish("schema")
	render()
end

local function umbrielError(): string?
	if type(S.umb.error) == "string" then return S.umb.error end
	local d = S.umbData
	if type(d) == "table" and type(d.error) == "table" then return tostring(d.error.message or "") end
	return nil
end

-- ── Estructuras (B3a) ───────────────────────────────────────────────────────

local function structRoots(): { any }
	if type(S.structData) == "table" and type(S.structData.roots) == "table" then return S.structData.roots end
	return {}
end

local function structRootInfo(): any?
	return structures.rootById(structRoots(), S.struct.root)
end

local function structFields(): { any }
	if type(S.structData) == "table" and type(S.structData.fields) == "table" then return S.structData.fields end
	return {}
end

-- Trial de outputs publicado por el service: { root, seconds, expiresAt }.
local function structTrial(): any?
	if type(S.structData) == "table" and type(S.structData.trial) == "table" then return S.structData.trial end
	return nil
end

-- Selecciona un item y copia su valor al borrador: editar el borrador nunca
-- toca el ultimo valor publicado (unknown preservation y descarte seguros).
local function selectItem(key: string?): ()
	local info = structRootInfo()
	local value = S.struct.value
	if info == nil or type(value) ~= "table" then
		S.struct.key = nil
		S.struct.name = ""
		S.struct.draft = nil
		return
	end
	local items = structures.items(value, info)
	local entry = nil
	if key ~= nil then
		for _, candidate in ipairs(items) do
			if candidate.key == key then entry = candidate end
		end
	end
	if entry == nil then entry = items[1] end
	if entry == nil then
		S.struct.key = nil
		S.struct.name = ""
		S.struct.draft = nil
		return
	end
	S.struct.key = entry.key
	S.struct.name = entry.key
	S.struct.draft = structures.clone(entry.item)
end

local function openStructure(rootId: string?): ()
	S.page = "structure"
	S.struct.root = rootId or ""
	S.struct.key = nil
	S.struct.name = ""
	S.struct.value = nil
	S.struct.draft = nil
	S.struct.dirty = false
	S.struct.confirm = nil
	S.struct.pending = nil
	S.struct.error = nil
	S.struct.fieldPage = 1
	S.struct.picker.open = false
	S.struct.picker.field = nil
	S.struct.picker.query = ""
	S.struct.picker.index = 1
	S.struct.apps.open = false
	S.struct.apps.path = nil
	S.struct.apps.query = ""
	S.struct.apps.index = 1
	local roots = structRoots()
	if S.struct.root == "" and roots[1] ~= nil then S.struct.root = roots[1].id end
	-- Sin el estado anterior la pagina dibuja "cargando" hasta que el service
	-- responda: nunca se muestra el valor de otra raiz.
	S.structData = nil
	-- El service cachea el schema; la raiz viaja en el pedido y el valor se
	-- publica por estado. El panel nunca pide nada por su cuenta al backend.
	publish("structure", { root = S.struct.root })
	render()
end

local function addItem(): ()
	local info = structRootInfo()
	if info == nil or type(S.struct.value) ~= "table" then return end
	local value, item, key = structures.add(S.struct.value, info, structFields())
	S.struct.value = value
	S.struct.key = key
	S.struct.name = key
	S.struct.draft = structures.clone(item)
	S.struct.dirty = true
	S.struct.confirm = nil
	S.struct.pending = nil
	S.struct.error = nil
	render()
end

local function saveDraft(): ()
	local info = structRootInfo()
	local root = S.struct.root
	local value = S.struct.value
	if info == nil or type(value) ~= "table" or S.struct.draft == nil then
		S.struct.error = T("umbriel.structure.error.empty")
		render()
		return
	end
	local key = S.struct.key
	if info.kind == "map" then
		local wanted = S.struct.name
		if type(wanted) ~= "string" or wanted == "" then
			S.struct.error = T("umbriel.structure.error.name")
			render()
			return
		end
		local renamed, ok = structures.rename(value, info, key, wanted)
		if not ok then
			S.struct.error = T("umbriel.structure.error.duplicate", { key = wanted })
			render()
			return
		end
		value = renamed
		key = wanted
	end
	value = structures.put(value, info, key, S.struct.draft)
	S.struct.value = value
	S.struct.key = key
	S.struct.dirty = false
	S.struct.pending = nil
	S.struct.error = nil
	publish("save-structure", { root = root, value = value })
	render()
end

local function deleteItem(): ()
	local info = structRootInfo()
	if info == nil or S.struct.key == nil then return end
	local value = structures.remove(S.struct.value, info, S.struct.key)
	S.struct.value = value
	S.struct.confirm = nil
	S.struct.dirty = false
	S.struct.pending = nil
	S.struct.error = nil
	selectItem(nil)
	publish("delete-item", { root = S.struct.root, value = value })
	render()
end

-- Volver a Umbriel desde el editor: una sola salida, con o sin cambios.
local function goUmbriel(): ()
	S.page = "umbriel"
	S.struct.pending = nil
	S.struct.error = nil
	-- El indice de B2 ya esta cacheado en el service: esto es barato.
	publish("schema")
	render()
end

-- Salir del editor (`back` a Umbriel, `close` del panel, `home`) descarta el
-- borrador: con cambios sin guardar se pide confirmacion y no se navega hasta
-- que el usuario decida. El destino viaja en `pending.kind`.
local function leaveStructure(kind: string): ()
	if S.struct.dirty then
		S.struct.pending = { kind = kind }
		render()
		return
	end
	S.struct.pending = nil
	if kind == "close" then
		panel.close()
		return
	end
	if kind == "home" then
		S.page = "home"
		S.struct.error = nil
		render()
		return
	end
	goUmbriel()
end

-- ── picker de `match` (B3d) ──────────────────────────────────────────────
-- La lista la publica el service (coincidencias de la config + ventanas y
-- capas vivas del compositor) y el panel solo filtra, agrupa y elige. El
-- valor del borrador se suma a la lista para que el picker no le esconda al
-- usuario el valor que ya tiene escrito.

local function matchSource(): { any }
	local data = S.mtData
	if type(data) ~= "table" or type(data.entries) ~= "table" then return {} end
	return data.entries
end

local function matchFiltered(): { any }
	local list = matches.withDraft(matchSource(), S.struct.draft, S.struct.picker.field)
	return matches.filter(list, S.struct.picker.query)
end

local function matchStatus(): string
	local data = S.mtData
	if type(data) ~= "table" then return "loading" end
	return tostring(data.status or "loading")
end

-- El indice resaltado vive sobre la lista FILTRADA: si el filtro la acorta se
-- vuelve al primero en vez de apuntar a una fila que ya no esta.
local function matchClamp(): ()
	local total = #matchFiltered()
	if total == 0 then
		S.struct.picker.index = 0
		return
	end
	local index = S.struct.picker.index
	if type(index) ~= "number" or index < 1 or index > total then S.struct.picker.index = 1 end
end

local function openMatchPicker(path: string): ()
	local field = matches.fieldOf(path)
	if field == nil then return end
	local picker = S.struct.picker
	picker.open = true
	picker.field = field
	picker.query = ""
	picker.index = 1
	S.struct.error = nil
	-- La lista se pide una vez por sesion del panel: `requested` evita un
	-- proceso por click y el service ademas cachea.
	if not picker.requested then
		picker.requested = true
		if type(S.mtData) ~= "table" or S.mtData.status ~= "ready" then publish("matches") end
	end
	render()
end

local function closeMatchPicker(): ()
	local picker = S.struct.picker
	picker.open = false
	picker.query = ""
	picker.index = 1
	render()
end

-- Elegir escribe el campo del borrador (sin guardar) y cierra el picker: el
-- guardado sigue siendo explícito, como todo el editor.
local function chooseMatch(entry: any): boolean
	local field = S.struct.picker.field
	local value = matches.label(entry)
	if field == nil or value == "" or type(S.struct.draft) ~= "table" then return false end
	-- Una regla nueva puede venir sin `match`: la tabla se crea en el borrador.
	local match = S.struct.draft.match
	if type(match) ~= "table" then
		match = {}
		S.struct.draft.match = match
	end
	match[field] = value
	S.struct.dirty = true
	S.struct.error = nil
	local picker = S.struct.picker
	picker.open = false
	picker.query = ""
	picker.index = 1
	render()
	return true
end

-- ── picker de apps (P8c) ──────────────────────────────────────────────────
local function appSource(): { any }
	local data = S.appsData
	if type(data) ~= "table" or type(data.entries) ~= "table" then return {} end
	return data.entries
end

local function appFiltered(): { any }
	return appsModel.filter(appSource(), S.struct.apps.query)
end

local function appStatus(): string
	local data = S.appsData
	if type(data) ~= "table" then return "loading" end
	return tostring(data.status or "loading")
end

local function appClamp(): ()
	local total = #appFiltered()
	if total == 0 then
		S.struct.apps.index = 0
		return
	end
	local index = S.struct.apps.index
	if type(index) ~= "number" or index < 1 or index > total then S.struct.apps.index = 1 end
end

local function openAppsPicker(path: string): ()
	local picker = S.struct.apps
	picker.open = true
	picker.path = path
	picker.query = ""
	picker.index = 1
	S.struct.error = nil
	if not picker.requested then
		picker.requested = true
		if type(S.appsData) ~= "table" or S.appsData.status ~= "ready" then publish("apps") end
	end
	render()
end

local function closeAppsPicker(): ()
	local picker = S.struct.apps
	picker.open = false
	picker.query = ""
	picker.index = 1
	render()
end

-- Elegir escribe el comando en el campo del borrador (sin guardar) y cierra
-- el picker: el guardado sigue siendo explicito.
local function chooseApp(entry: any): boolean
	local path = S.struct.apps.path
	local value = appsModel.label(entry)
	if type(path) ~= "string" or path == "" or value == "" or type(S.struct.draft) ~= "table" then return false end
	structures.setPath(S.struct.draft, path, value)
	S.struct.dirty = true
	S.struct.error = nil
	local picker = S.struct.apps
	picker.open = false
	picker.query = ""
	picker.index = 1
	render()
	return true
end

local function structureContext(): any
	local info = structRootInfo()
	local fields = structFields()
	local fieldMap = structures.fieldMap(fields)
	-- Picker de `match` (B3d): se filtra una vez por render (la pagina dibuja
	-- grupos y resaltado de la misma lista).
	local filtered = matchFiltered()
	matchClamp()
	local filteredApps = appFiltered()
	appClamp()
	local trailing: { any } = {}
	local close = kit.closeAction(T("panel.close"), function() leaveStructure("close") end, "st:close")
	if close ~= nil then table.insert(trailing, close) end
	local ctx: any = {
		tr = T,
		theme = theme,
		tokens = tokens,
		layout = layout,
		kit = kit,
		structures = structures,
		matches = matches,
		labels = labels,
		lang = if T("umbriel.lang") == "es" then "es" else "en",
		-- El editor de estructuras conserva sus inputs hasta su bloque de UX;
		-- los selects/colorPicker de P8b son de la pagina de Umbriel (los
		-- enums y el select de scratchpad de P8c se resuelven en la pagina).
		schemaControls = false,
		scratchpadNames = if type(S.structData) == "table" and type(S.structData.scratchpadNames) == "table" then S.structData.scratchpadNames else {},
		format = structures.format,
		data = S.structData,
		value = S.struct.value,
		roots = structRoots(),
		rootInfo = info,
		fields = fields,
		draft = S.struct.draft,
		state = S.struct,
		trial = structTrial(),
		errorText = S.struct.error,
		trailing = trailing,
		-- Picker de `match` (B3d): estado, lista filtrada y grupos. La pagina
		-- dibuja; el panel no conoce las fuentes.
		picker = {
			open = S.struct.picker.open,
			field = S.struct.picker.field,
			query = S.struct.picker.query,
			index = S.struct.picker.index,
			status = matchStatus(),
			message = if type(S.mtData) == "table" then tostring(S.mtData.error or "") else "",
			entries = filtered,
			groups = matches.groups(filtered),
			total = #filtered,
		},
		-- Picker de apps (P8c): lista plana filtrada de `.desktop`.
		appsPicker = {
			open = S.struct.apps.open,
			path = S.struct.apps.path,
			query = S.struct.apps.query,
			index = S.struct.apps.index,
			status = appStatus(),
			message = if type(S.appsData) == "table" then tostring(S.appsData.error or "") else "",
			entries = filteredApps,
			total = #filteredApps,
		},
		onPickOpen = function(path: string) openMatchPicker(path) end,
		onPickClose = function() closeMatchPicker() end,
		onPickManual = function()
			-- Fallback: el input del campo, para valores que ninguna fuente
			-- trae (una clase X11, un titulo que todavia no existe).
			S.struct.picker.open = false
			S.struct.picker.query = ""
			S.struct.picker.index = 1
			render()
		end,
		onPickQuery = function(text: string)
			S.struct.picker.query = text
			S.struct.picker.index = 1
			render()
		end,
		onPickStep = function(delta: number)
			S.struct.picker.index = matches.step(S.struct.picker.index, #matchFiltered(), delta)
			render()
		end,
		onPickConfirm = function()
			chooseMatch(matches.at(matchFiltered(), S.struct.picker.index))
		end,
		onPickChoose = function(entry: any) chooseMatch(entry) end,
		onPickRetry = function()
			S.mtData = nil
			S.struct.picker.requested = true
			publish("matches")
			render()
		end,
		-- Picker de apps (P8c): mismo contrato que el de match.
		onAppsOpen = function(path: string) openAppsPicker(path) end,
		onAppsClose = function() closeAppsPicker() end,
		onAppsQuery = function(text: string)
			S.struct.apps.query = text
			S.struct.apps.index = 1
			render()
		end,
		onAppsStep = function(delta: number)
			S.struct.apps.index = appsModel.step(S.struct.apps.index, #appFiltered(), delta)
			render()
		end,
		onAppsConfirm = function()
			chooseApp(appsModel.at(appFiltered(), S.struct.apps.index))
		end,
		onAppsChoose = function(entry: any) chooseApp(entry) end,
		onAppsRetry = function()
			S.appsData = nil
			S.struct.apps.requested = true
			publish("apps")
			render()
		end,
		onBack = function()
			S.struct.confirm = nil
			leaveStructure("back")
		end,
		onRoot = function(id: string)
			-- Cambiar de raiz descarta el borrador: con cambios sin guardar se
			-- pide confirmacion y no se navega hasta que el usuario decida.
			if id == S.struct.root then return end
			if not S.struct.dirty then
				openStructure(id)
				return
			end
			S.struct.pending = { kind = "root", id = id }
			render()
		end,
		onSelect = function(key: string)
			if key == S.struct.key then return end
			S.struct.confirm = nil
			if not S.struct.dirty then
				S.struct.fieldPage = 1
				selectItem(key)
				render()
				return
			end
			S.struct.confirm = nil
			S.struct.pending = { kind = "item", key = key }
			render()
		end,
		onDiscard = function()
			local pending = S.struct.pending
			S.struct.pending = nil
			S.struct.dirty = false
			S.struct.confirm = nil
			S.struct.error = nil
			if type(pending) ~= "table" then
				render()
				return
			end
			if pending.kind == "close" then
				panel.close()
				return
			end
			if pending.kind == "back" then
				goUmbriel()
				return
			end
			if pending.kind == "home" then
				S.page = "home"
				S.struct.error = nil
				render()
				return
			end
			if pending.kind == "root" then
				openStructure(tostring(pending.id or ""))
				return
			end
			S.struct.fieldPage = 1
			selectItem(pending.key)
			render()
		end,
		onCancelDiscard = function()
			S.struct.pending = nil
			render()
		end,
		onTrialKeep = function() publish("trial-keep") end,
		onTrialRevert = function() publish("trial-revert") end,
		onFieldPage = function(delta: number)
			S.struct.fieldPage = math.max(1, (tonumber(S.struct.fieldPage) or 1) + delta)
			render()
		end,
		onAdd = function() addItem() end,
		onItemPage = function(pageNumber: number)
			S.struct.itemPage = pageNumber
			render()
		end,
		onDeleteOnce = function()
			S.struct.confirm = S.struct.key
			render()
		end,
		onDelete = function() deleteItem() end,
		onSave = function() saveDraft() end,
		onName = function(text: string)
			S.struct.name = text
			S.struct.dirty = true
			render()
		end,
		onRetry = function()
			S.struct.error = nil
			publish("structure", { root = S.struct.root })
			render()
		end,
		onInvalid = function(row: any)
			S.struct.error = T("umbriel.structure.error.invalid", { field = tostring(row.path or row.key or "") })
			render()
		end,
		-- El control de B2 entrega bool/number ya tipados y texto para el
		-- input; aca se coercionan los textos y se edita SOLO el borrador.
		onSet = function(row: any, value: any)
			local field = fieldMap[row.key]
			if field == nil or S.struct.draft == nil then return end
			local coerced, ok = structures.coerce(field, value)
			if not ok then
				S.struct.error = T("umbriel.structure.error.invalid", { field = field.path })
				render()
				return
			end
			if coerced == nil then
				structures.clearPath(S.struct.draft, field.path)
			else
				structures.setPath(S.struct.draft, field.path, coerced)
			end
			S.struct.dirty = true
			S.struct.error = nil
			render()
		end,
	}
	ctx.control = function(row: any) return umbControls.build(ctx, row) end
	return ctx
end

-- Idioma de los labels descriptivos (P8b): la traduccion de `umbriel.lang`
-- vale "es" o "en" en cada archivo de i18n.
local function currentLang(): string
	local code = T("umbriel.lang")
	if code == "es" then return "es" end
	return "en"
end

-- Lista filtrada del picker de acciones de la pagina de Umbriel. Lee S.actData
-- directo: `pickerSource`/`pickerStatus` se declaran mas abajo (B4c).
local function umbPickerSource(): { any }
	local data = S.actData
	if type(data) ~= "table" or type(data.actions) ~= "table" then return {} end
	return data.actions
end

local function umbActionFiltered(): { any }
	return actionList.filter(umbPickerSource(), S.umb.picker.query)
end

local function umbPickerStatus(): string
	local data = S.actData
	if type(data) ~= "table" then return "loading" end
	return tostring(data.status or "loading")
end

local function closeUmbPicker(): ()
	local picker = S.umb.picker
	picker.open = false
	picker.key = nil
	picker.query = ""
	picker.index = 1
	picker.manual = false
end

local function chooseUmbAction(action: any): ()
	local key = S.umb.picker.key
	if type(key) ~= "string" then return end
	local name = actionList.label(action)
	if name == "" then return end
	closeUmbPicker()
	S.umb.error = nil
	publish("set", { key = key, value = name })
	render()
end

-- Contexto de la pagina: modulos, estado de vista y callbacks. `page.luau` y
-- `controls.luau` no requieren nada, asi que el arnes los inlina tal cual.
local function umbrielContext(): any
	local index = umbrielIndex()
	local view = nil
	if index ~= nil then view = umbSchema.view(index, S.umb.query, S.umb.filter) end
	local trailing: { any } = {
		ui.button({
			key = "umb:keybinds",
			text = T("umbriel.keybinds.open"),
			controlSize = "sm",
			variant = "ghost",
			tooltip = T("umbriel.keybinds.openHint"),
			onClick = function() openKeybinds() end,
		}),
		ui.button({
			key = "umb:structures",
			text = T("umbriel.structure.title"),
			controlSize = "sm",
			variant = "ghost",
			tooltip = T("umbriel.structure.openHint"),
			onClick = function() openStructure(nil) end,
		}),
		ui.button({
			key = "umb:refresh",
			glyph = "refresh",
			controlSize = "sm",
			variant = "ghost",
			tooltip = T("panel.refresh"),
			onClick = function()
				S.umb.error = nil
				publish("schema")
			end,
		}),
	}
	local close = kit.closeAction(T("panel.close"))
	if close ~= nil then table.insert(trailing, close) end
	local ctx: any = {
		tr = T,
		theme = theme,
		tokens = tokens,
		layout = layout,
		kit = kit,
		format = umbSchema.format,
		modes = umbSchema.modes(),
		labelKey = umbSchema.domainLabelKey,
		groupKey = umbSchema.groupOf,
		lang = currentLang(),
		schemaControls = true,
		picker = {
			open = S.umb.picker.open,
			key = S.umb.picker.key,
			query = S.umb.picker.query,
			index = S.umb.picker.index,
			manual = S.umb.picker.manual,
			status = umbPickerStatus(),
			message = if type(S.actData) == "table" then tostring(S.actData.error or "") else "",
			actions = umbActionFiltered(),
			total = #umbActionFiltered(),
		},
		data = S.umbData,
		index = index,
		view = view,
		state = S.umb,
		errorText = umbrielError(),
		trailing = trailing,
		onBack = function()
			S.page = "home"
			S.umb.error = nil
			S.umb.picker.open = false
			S.umb.picker.key = nil
			S.umb.picker.query = ""
			S.umb.picker.index = 1
			S.umb.picker.manual = false
			render()
		end,
		onSearch = function(query: string, submit: boolean?)
			S.umb.query = query
			if submit then S.umb.domain = nil end
			S.umb.page = 1
			render()
		end,
		onFilter = function(mode: string)
			S.umb.filter = umbSchema.clampMode(mode)
			S.umb.domain = nil
			S.umb.page = 1
			render()
		end,
		onDomain = function(id: string)
			S.umb.domain = id
			S.umb.page = 1
			render()
		end,
		onPage = function(delta: number)
			S.umb.page = math.max(1, (tonumber(S.umb.page) or 1) + delta)
			render()
		end,
		onSet = function(row: any, value: any)
			if row.template then return end
			S.umb.error = nil
			publish("set", { key = row.key, value = value })
		end,
		onReset = function(row: any)
			S.umb.error = nil
			publish("reset", { key = row.key })
		end,
		onRetry = function()
			S.umb.error = nil
			S.umbData = nil
			publish("schema")
			render()
		end,
		onInvalid = function(row: any)
			S.umb.error = T("umbriel.error.invalid", { key = row.key })
			render()
		end,
		-- Una plantilla de B2 (`window_rule[]`, `output.<name>.scale`) abre el
		-- editor de su raiz. El panel traduce la clave a raiz y nada mas.
		onStructure = function(key: string)
			openStructure(structures.rootOfKey(key))
		end,
		-- Picker de acciones (P8b): abre sobre la lista, filtra y elige el nombre
		-- de la accion; "Escribir a mano" deja el input para acciones con args.
		onPickOpen = function(row: any)
			local picker = S.umb.picker
			picker.open = true
			picker.key = row.key
			picker.query = ""
			picker.index = 1
			picker.manual = false
			S.umb.error = nil
			if not picker.requested then
				picker.requested = true
				if type(S.actData) ~= "table" or S.actData.status ~= "ready" then publish("actions") end
			end
			render()
		end,
		onPickClose = function()
			closeUmbPicker()
			render()
		end,
		onPickQuery = function(text: string)
			S.umb.picker.query = text
			S.umb.picker.index = 1
			render()
		end,
		onPickStep = function(delta: number)
			S.umb.picker.index = actionList.step(S.umb.picker.index, #umbActionFiltered(), delta)
			render()
		end,
		onPickChoose = function(action: any) chooseUmbAction(action) end,
		onPickConfirm = function()
			chooseUmbAction(actionList.at(umbActionFiltered(), S.umb.picker.index))
		end,
		onPickManual = function()
			S.umb.picker.manual = not S.umb.picker.manual
			S.umb.picker.query = ""
			S.umb.picker.index = 1
			render()
		end,
		onPickManualSet = function(text: string)
			local key = S.umb.picker.key
			if type(key) ~= "string" then return end
			local value = string.match(text, "^%s*(.-)%s*$") or ""
			if value == "" then
				S.umb.error = T("umbriel.error.invalid", { key = key })
				render()
				return
			end
			closeUmbPicker()
			S.umb.error = nil
			publish("set", { key = key, value = value })
			render()
		end,
		onPickRetry = function()
			S.actData = nil
			S.umb.picker.requested = true
			publish("actions")
			render()
		end,
	}
	-- El control se arma con el mismo contexto: recibe tokens/theme y los
	-- callbacks por `C`, sin requires propios.
	ctx.control = function(row: any) return umbControls.build(ctx, row) end
	return ctx
end

-- ── Atajos de Umbriel (B4) ──────────────────────────────────────────────────
--
-- El editor trabaja sobre DOS documentos puros (`keybinds.document` y
-- `keybinds.globalDocument`) copiados del ultimo mapa publicado. Nada se
-- escribe hasta Guardar: el panel publica el mapa completo y el service es el
-- unico que llama al backend.

local function kbDoc(): any
	if type(S.kb.doc) ~= "table" then S.kb.doc = keybinds.document(nil) end
	return S.kb.doc
end

local function kbGlobalDoc(): any
	if type(S.kb.gdoc) ~= "table" then S.kb.gdoc = keybinds.globalDocument(nil) end
	return S.kb.gdoc
end

-- El ultimo estado publicado es la unica fuente de los dos documentos. Se
-- adopta al abrir la pagina y en cada relectura del service; con cambios sin
-- guardar no se pisa lo que el usuario esta editando.
local function adoptKeybinds(payload: any): ()
	if type(payload) ~= "table" then return end
	S.kb.doc = keybinds.document(payload.keybinds)
	S.kb.gdoc = keybinds.globalDocument(payload.global)
end

-- Selecciona la primera fila cuando no hay seleccion o la elegida desaparecio
-- (borrado, cambio de mapa). Devuelve la fila elegida o nil si la lista vacia.
local function selectKeybind(chord: any): ()
	S.kb.listPage = nil
	local rows = keybinds.list(kbDoc())
	local row = nil
	for _, candidate in ipairs(rows) do
		if chord ~= nil and candidate.chord == chord then row = candidate end
	end
	if row == nil then row = rows[1] end
	if row == nil then
		S.kb.selected = nil
		S.kb.draft = keybinds.newDraft("")
		return
	end
	S.kb.selected = row.chord
	S.kb.draft = keybinds.draftOf(row.chord, row.entry)
end

local function selectGlobal(app: any, id: any): ()
	S.kb.listPage = nil
	local entries = kbGlobalDoc().entries or {}
	local row = nil
	for _, candidate in ipairs(entries) do
		if app ~= nil and candidate.app == app and candidate.id == id then row = candidate end
	end
	if row == nil then row = entries[1] end
	if row == nil then
		S.kb.globalKey = nil
		S.kb.globalApp = nil
		S.kb.globalId = nil
		S.kb.gdraft = keybinds.globalNewDraft()
		return
	end
	S.kb.globalKey = row.app .. "." .. row.id
	S.kb.globalApp = row.app
	S.kb.globalId = row.id
	S.kb.gdraft = keybinds.globalDraftOf(row)
end

local function openKeybindsImpl(): ()
	S.page = "keybinds"
	S.kb.error = nil
	S.kb.confirm = false
	S.kb.mode = "keybinds"
	S.kb.listPage = nil
	local data = S.kbData
	if type(data) == "table" and data.status == "ready" then
		-- Estado cacheado de la VM: abrir la pagina no gasta procesos.
		if not S.kb.dirty then adoptKeybinds(data) end
	else
		-- Sin datos se muestra "cargando": nunca el mapa de otra lectura.
		S.kbData = nil
		publish("keybinds")
	end
	selectKeybind(nil)
	render()
end
openKeybinds = openKeybindsImpl

-- Conflictos visibles sin guardar: el chord del borrador ya esta tomado en el
-- mismo submapa (otro submapa distinto SI se permite).
local function kbConflict(): string?
	if S.kb.mode ~= "keybinds" or type(S.kb.draft) ~= "table" then return nil end
	local clash = keybinds.conflict(kbDoc(), S.kb.draft.chord, S.kb.draft.submap, S.kb.selected)
	if clash == nil then return nil end
	return T("umbriel.keybinds.error.conflict", { chord = clash })
end

local function saveKeybindings(): ()
	if S.kb.mode == "global" then
		local draft = S.kb.gdraft
		local doc, ok, errKey, arg = keybinds.globalPut(kbGlobalDoc(), draft)
		if not ok then
			S.kb.error = T(tostring(errKey or "umbriel.keybinds.error.chord"), { chord = tostring(arg or "") })
			render()
			return
		end
		S.kb.gdoc = doc
		S.kb.confirm = false
		S.kb.error = nil
		S.kb.dirty = false
		selectGlobal(keybinds.trim(draft.app), keybinds.trim(draft.id))
		publish("save-global-shortcuts", { value = keybinds.globalToMap(doc) })
		render()
		return
	end
	local draft = S.kb.draft
	local doc, ok, errKey, arg = keybinds.put(kbDoc(), draft, S.kb.selected)
	if not ok then
		S.kb.error = T(tostring(errKey or "umbriel.keybinds.error.chord"), { chord = tostring(arg or "") })
		render()
		return
	end
	S.kb.doc = doc
	S.kb.selected = keybinds.trim(draft.chord)
	S.kb.confirm = false
	S.kb.error = nil
	S.kb.dirty = false
	selectKeybind(S.kb.selected)
	publish("save-keybinds", { value = keybinds.toMap(doc) })
	render()
end

local function deleteKeybinding(): ()
	if S.kb.mode == "global" then
		if S.kb.globalApp == nil or S.kb.globalId == nil then return end
		local doc = keybinds.globalRemove(kbGlobalDoc(), S.kb.globalApp, S.kb.globalId)
		S.kb.gdoc = doc
		S.kb.confirm = false
		S.kb.dirty = false
		S.kb.error = nil
		selectGlobal(nil, nil)
		publish("save-global-shortcuts", { value = keybinds.globalToMap(doc) })
		render()
		return
	end
	if S.kb.selected == nil then return end
	local doc = keybinds.remove(kbDoc(), S.kb.selected)
	S.kb.doc = doc
	S.kb.confirm = false
	S.kb.dirty = false
	S.kb.error = nil
	selectKeybind(nil)
	publish("save-keybinds", { value = keybinds.toMap(doc) })
	render()
end

-- Volver a Umbriel desde los atajos: una sola salida, con o sin cambios.
local function leaveKeybinds(kind: string): ()
	S.kb.dirty = false
	S.kb.confirm = false
	S.kb.capturing = false
	S.kb.captureTarget = nil
	S.kb.error = nil
	if kind == "close" then
		panel.close()
		return
	end
	if kind == "home" then
		S.page = "home"
		render()
		return
	end
	goUmbriel()
end

-- ── Picker de acciones (B4c) ────────────────────────────────────────────────
-- La lista la publica el service (`umbriel msg --help` ya parseado): el panel
-- solo filtra y elige. Aca no se ejecuta nada ni se conoce el formato del help.

local function pickerSource(): { any }
	local data = S.actData
	if type(data) ~= "table" or type(data.actions) ~= "table" then return {} end
	return data.actions
end

local function pickerFiltered(): { any }
	return actionList.filter(pickerSource(), S.kb.picker.query)
end

local function pickerStatus(): string
	local data = S.actData
	if type(data) ~= "table" then return "loading" end
	return tostring(data.status or "loading")
end

-- El indice resaltado vive sobre la lista FILTRADA: si el filtro la acorta, se
-- vuelve al primero en vez de apuntar a una fila que ya no esta.
local function pickerClamp(): ()
	local total = #pickerFiltered()
	if total == 0 then
		S.kb.picker.index = 0
		return
	end
	local index = S.kb.picker.index
	if type(index) ~= "number" or index < 1 or index > total then S.kb.picker.index = 1 end
end

local function openPicker(): ()
	local picker = S.kb.picker
	picker.open = true
	picker.query = ""
	picker.index = 1
	picker.manual = false
	-- Abrir el picker cancela una captura armada: el chord capturado va al
	-- campo que esperaba, no a una lista que acaba de aparecer.
	S.kb.capturing = false
	S.kb.captureTarget = nil
	S.kb.error = nil
	-- La lista se pide UNA vez por sesion del panel: `requested` evita un
	-- proceso por cada click y el service ademas cachea.
	if not picker.requested then
		picker.requested = true
		if type(S.actData) ~= "table" or S.actData.status ~= "ready" then publish("actions") end
	end
	render()
end

local function closePicker(): ()
	S.kb.picker.open = false
	S.kb.picker.query = ""
	S.kb.picker.index = 1
	S.kb.picker.manual = false
	render()
end

-- Elegir fija el NOMBRE de la accion en el borrador (lo que escribe Umbriel en
-- el TOML). Si la accion lleva argumentos el picker deja el input abierto con
-- el nombre puesto y un espacio: los argumentos no se inventan.
local function pickAction(action: any): boolean
	if type(action) ~= "table" or type(S.kb.draft) ~= "table" then return false end
	local name = actionList.label(action)
	if name == "" then return false end
	if tostring(action.args or "") ~= "" then
		S.kb.draft.action = name .. " "
		S.kb.picker.manual = true
	else
		S.kb.draft.action = name
		S.kb.picker.manual = false
	end
	S.kb.dirty = true
	S.kb.error = nil
	S.kb.picker.open = false
	S.kb.picker.query = ""
	S.kb.picker.index = 1
	render()
	return true
end

local function keybindsContext(): any
	local draft = S.kb.draft
	if type(draft) ~= "table" then
		draft = keybinds.newDraft("")
		S.kb.draft = draft
	end
	local gdraft = S.kb.gdraft
	if type(gdraft) ~= "table" then
		gdraft = keybinds.globalNewDraft()
		S.kb.gdraft = gdraft
	end
	-- Picker de acciones (B4c): se filtra UNA vez por render (la pagina dibuja
	-- grupos y el indice resaltado de la misma lista).
	local filtered = pickerFiltered()
	pickerClamp()
	local trailing: { any } = {}
	local close = kit.closeAction(T("panel.close"), function() leaveKeybinds("close") end, "kb:close")
	if close ~= nil then table.insert(trailing, close) end
	local ctx: any = {
		tr = T,
		theme = theme,
		tokens = tokens,
		layout = layout,
		kit = kit,
		keybinds = keybinds,
		data = S.kbData,
		doc = kbDoc(),
		gdoc = kbGlobalDoc(),
		groups = keybinds.groups(kbDoc()),
		globalGroups = keybinds.globalGroups(kbGlobalDoc()),
		submaps = keybinds.submaps(kbDoc()),
		mode = S.kb.mode,
		draft = if S.kb.mode == "global" then gdraft else draft,
		state = S.kb,
		capturing = S.kb.capturing,
		captureTarget = S.kb.captureTarget,
		conflict = kbConflict(),
		-- Picker de acciones (B4c): estado, lista filtrada y grupos.
		picker = {
			open = S.kb.picker.open,
			manual = S.kb.picker.manual,
			query = S.kb.picker.query,
			index = S.kb.picker.index,
			status = pickerStatus(),
			message = if type(S.actData) == "table" then tostring(S.actData.error or "") else "",
			actions = filtered,
			groups = actionList.groups(filtered),
			total = #filtered,
		},
		errorText = S.kb.error,
		trailing = trailing,
		onBack = function() leaveKeybinds("back") end,
		-- Paginador de la lista (P8c): la pagina pedida se fija hasta que
		-- cambiar la seleccion la vuelva a seguir.
		onListPage = function(pageNumber: number)
			local wanted = math.floor(tonumber(pageNumber) or 1)
			if wanted < 1 then wanted = 1 end
			S.kb.listPage = wanted
			render()
		end,
		onRetry = function()
			S.kbData = nil
			S.kb.error = nil
			publish("keybinds")
			render()
		end,
		onTab = function(mode: string)
			if mode == S.kb.mode then return end
			S.kb.mode = if mode == "global" then "global" else "keybinds"
			S.kb.confirm = false
			S.kb.error = nil
			S.kb.dirty = false
			S.kb.listPage = nil
			-- Cambiar de pestana cancela la captura: el chord capturado va al
			-- campo de la pestana donde se aprieto la tecla.
			S.kb.capturing = false
			S.kb.captureTarget = nil
			render()
		end,
		onAdd = function()
			S.kb.confirm = false
			S.kb.error = nil
			S.kb.dirty = true
			S.kb.listPage = nil
			-- Un borrador nuevo no hereda la captura armada: el chord capturado
			-- se escribe siempre en el campo que estaba esperando.
			S.kb.capturing = false
			S.kb.captureTarget = nil
			if S.kb.mode == "global" then
				S.kb.globalKey = nil
				S.kb.globalApp = nil
				S.kb.globalId = nil
				S.kb.gdraft = keybinds.globalNewDraft()
			else
				local submap = ""
				if type(S.kb.draft) == "table" then submap = tostring(S.kb.draft.submap or "") end
				S.kb.selected = nil
				S.kb.draft = keybinds.newDraft(submap)
			end
			render()
		end,
		onSelect = function(rowKey: string)
			local prefix = if S.kb.mode == "global" then "kb:grow:" else "kb:row:"
			if string.sub(rowKey, 1, #prefix) ~= prefix then return end
			local id = string.sub(rowKey, #prefix + 1)
			S.kb.confirm = false
			S.kb.dirty = false
			S.kb.error = nil
			S.kb.capturing = false
			S.kb.captureTarget = nil
			if S.kb.mode == "global" then
				-- La fila es `app.id`: el app no lleva puntos por convencion de
				-- Umbriel (ids de aplicacion), y el ultimo punto separa el id.
				local app, name = string.match(id, "^(.*)%.([^%.]+)$")
				if app == nil then app, name = id, "" end
				selectGlobal(app, name)
			else
				selectKeybind(id)
			end
			render()
		end,
		onChord = function(text: string)
			if type(S.kb.draft) ~= "table" then return end
			S.kb.draft.chord = text
			S.kb.dirty = true
			S.kb.error = nil
			render()
		end,
		-- El boton Capturar alterna: armar la captura o cancelarla. El target
		-- dice que campo se llena cuando llegue la pulsacion.
		onCapture = function(target: string)
			if S.kb.capturing and S.kb.captureTarget == target then
				S.kb.capturing = false
				S.kb.captureTarget = nil
			else
				S.kb.capturing = true
				S.kb.captureTarget = target
			end
			S.kb.error = nil
			render()
		end,
		onAction = function(text: string)
			if type(S.kb.draft) ~= "table" then return end
			S.kb.draft.action = text
			S.kb.dirty = true
			S.kb.error = nil
			render()
		end,
		-- Picker de acciones (B4c). El campo Accion abre la lista; elegir fija
		-- el nombre y Escape cierra solo el picker, no el panel.
		onPickOpen = function() openPicker() end,
		onPickClose = function() closePicker() end,
		onPickManual = function()
			-- Fallback explicito: el input de texto, para acciones con argumentos
			-- o acciones que el help de Umbriel todavia no lista.
			S.kb.picker.open = false
			S.kb.picker.manual = true
			S.kb.picker.query = ""
			S.kb.picker.index = 1
			render()
		end,
		onPickQuery = function(text: string)
			S.kb.picker.query = text
			S.kb.picker.index = 1
			render()
		end,
		onPickIndex = function(index: number)
			if type(index) ~= "number" then return end
			S.kb.picker.index = index
			render()
		end,
		onPickAction = function(action: any) pickAction(action) end,
		onPickStep = function(delta: number)
			S.kb.picker.index = actionList.step(S.kb.picker.index, #pickerFiltered(), delta)
			render()
		end,
		onPickConfirm = function()
			pickAction(actionList.at(pickerFiltered(), S.kb.picker.index))
		end,
		onActionsRetry = function()
			S.actData = nil
			S.kb.picker.requested = true
			publish("actions")
			render()
		end,
		onSubmap = function(text: string)
			if type(S.kb.draft) ~= "table" then return end
			local name = keybinds.trim(text)
			S.kb.draft.submap = if keybinds.isDefaultSubmap(name) then "" else name
			S.kb.dirty = true
			S.kb.error = nil
			render()
		end,
		onFlag = function(key: string, value: any)
			if type(S.kb.draft) ~= "table" then return end
			S.kb.draft.flags = S.kb.draft.flags or {}
			S.kb.draft.flags[key] = value
			S.kb.dirty = true
			S.kb.error = nil
			render()
		end,
		onGlobalField = function(name: string, text: string)
			if type(S.kb.gdraft) ~= "table" then return end
			if name == "app" then S.kb.gdraft.app = text
			elseif name == "id" then S.kb.gdraft.id = text
			elseif name == "chord" then S.kb.gdraft.chord = text end
			S.kb.dirty = true
			S.kb.error = nil
			render()
		end,
		onSave = function() saveKeybindings() end,
		onDeleteOnce = function()
			S.kb.confirm = true
			render()
		end,
		onDelete = function() deleteKeybinding() end,
	}
	return ctx
end

-- ── Banner global del trial (B6) ────────────────────────────────────────────
--
-- El banner es del SHELL, no de una pagina: se ve en Estructuras, Atajos y
-- Backups mientras haya un trial vivo. Muestra el kind/target, los segundos
-- que quedan y los dos botones (Keep / Go back). El alto sale de
-- `tokens.layout.bannerH` y el cuerpo de la pagina lo descuenta via
-- `layout.setBanner`, asi que no tapa nada.

local function trialData(): any?
	local value = S.trialData
	if type(value) ~= "table" or value.active ~= true then return nil end
	return value
end

local function trialBanner(): any
	local trial = trialData()
	if trial == nil then return nil end
	local tokens2 = tokens
	local theme2 = theme
	local width = layout.innerW()
	local kind = tostring(trial.kind or "")
	local target = tostring(trial.target or "")
	local seconds = tonumber(trial.seconds) or 0
	local label = T("trial.label", {
		kind = T("trial.kind." .. kind),
		target = target,
		seconds = tostring(seconds),
	})
	local labelW = width - tokens2.space.xxl - tokens2.font.label - tokens2.space.sm * 3
	if labelW < 0 then labelW = 0 end
	return ui.row({
		key = "trial:banner",
		width = width,
		height = tokens2.layout.bannerH,
		paddingH = tokens2.space.md,
		gap = tokens2.space.sm,
		align = "center",
		fill = theme2.alpha("surface_container_high", 0.7),
		radius = tokens2.radius.sm,
		border = theme2.alpha(theme2.warnRole(), 0.4),
		borderWidth = 1,
	}, {
		ui.glyph({ name = "alert-triangle", size = tokens2.font.label, color = theme2.warn() }),
		ui.label({
			text = label,
			fontSize = tokens2.font.small,
			color = theme2.text(),
			maxWidth = labelW,
			maxLines = 1,
		}),
		ui.spacer({ flexGrow = 1 }),
		ui.button({
			key = "trial:keep",
			text = T("trial.keep"),
			controlSize = "sm",
			variant = "secondary",
			onClick = function() publish("trial-keep") end,
		}),
		ui.button({
			key = "trial:revert",
			text = T("trial.revert"),
			controlSize = "sm",
			variant = "ghost",
			onClick = function() publish("trial-revert") end,
		}),
	})
end

-- ── Backups (B6) ───────────────────────────────────────────────────────────

local function backupList(): { any }
	local value = S.bkData
	if type(value) ~= "table" or type(value.list) ~= "table" then return {} end
	return value.list
end

openBackups = function(): ()
	S.page = "backups"
	S.bk.error = nil
	S.bk.confirm = false
	S.bk.listPage = 1
	S.bk.busy = false
	publish("backups")
	render()
end

local function backupsContext(): any
	local value = S.bkData
	local list = backupList()
	S.bk.hasList = #list > 0
	if S.bk.id == nil and #list > 0 then S.bk.id = list[1].id end
	local trailing: { any } = {}
	local close = kit.closeAction(T("panel.close"))
	if close ~= nil then table.insert(trailing, close) end
	local restored = nil
	if type(value) == "table" and type(value.restored) == "table" then restored = value.restored end
	return {
		tr = T,
		theme = theme,
		tokens = tokens,
		layout = layout,
		kit = kit,
		backups = backups,
		data = value,
		list = list,
		entry = backups.find(list, S.bk.id),
		result = restored,
		state = S.bk,
		trailing = trailing,
		onBack = function()
			S.page = "home"
			S.bk.confirm = false
			render()
		end,
		onSelect = function(id: string)
			S.bk.id = id
			S.bk.confirm = false
			S.bk.error = nil
			render()
		end,
		onListPage = function(pageNumber: number)
			S.bk.listPage = pageNumber
			render()
		end,
		onRefresh = function()
			S.bk.error = nil
			publish("backup-refresh")
			render()
		end,
		onRetry = function()
			S.bk.error = nil
			S.bkData = nil
			publish("backups")
			render()
		end,
		onConfirm = function()
			S.bk.confirm = true
			render()
		end,
		onCancel = function()
			S.bk.confirm = false
			render()
		end,
		onRestore = function()
			S.bk.confirm = false
			S.bk.busy = true
			S.bk.error = nil
			publish("backup-restore", { id = S.bk.id })
			render()
		end,
	}
end

-- ── Huecos de Noctalia (P1) ─────────────────────────────────────────────────
--
-- La pagina no calcula nada del backend: los valores y las plantillas llegan
-- publicados por el service. Aca vive solo el estado de vista (seccion,
-- confirmacion pendiente) y los pedidos.

openNoctalia = function(section: string?): ()
	S.page = "noctalia"
	S.nc.error = nil
	S.nc.confirm = nil
	S.nc.page = 1
	if type(section) == "string" and noctaliaModel.section(section) ~= nil then
		S.nc.section = section
	end
	publish("noctalia")
	render()
end

local function noctaliaContext(): any
	local value = S.ncData
	local values: any = {}
	local templates: { any } = {}
	local previous: any = {}
	if type(value) == "table" then
		if type(value.values) == "table" then values = value.values end
		if type(value.templates) == "table" then templates = value.templates end
		if type(value.previous) == "table" then previous = value.previous end
	end
	S.nc.hasData = type(value) == "table" and value.status == "ready"
	local trailing: { any } = {}
	local close = kit.closeAction(T("panel.close"))
	if close ~= nil then table.insert(trailing, close) end
	return {
		tr = T,
		theme = theme,
		tokens = tokens,
		layout = layout,
		kit = kit,
		model = noctaliaModel,
		data = value,
		values = values,
		templates = templates,
		previous = previous,
		section = S.nc.section,
		state = S.nc,
		trailing = trailing,
		onBack = function()
			S.page = "home"
			S.nc.confirm = nil
			render()
		end,
		onSection = function(section: string)
			S.nc.section = section
			S.nc.page = 1
			S.nc.confirm = nil
			render()
		end,
		onPage = function(pageNumber: number)
			S.nc.page = pageNumber
			render()
		end,
		-- `bar.order` se valida contra el inventario de barras antes de pedir
		-- confirmacion: un nombre desconocido muestra error y no publica.
		onBarOrder = function(list: any)
			local items = if type(list) == "table" then list else {}
			local ok, bad = noctaliaModel.validateBarOrder(items)
			if not ok then
				S.nc.error = T("noctalia.error.barOrder", { name = tostring(bad or "") })
				render()
				return
			end
			S.nc.error = nil
			S.nc.confirm = { key = "bar.order", value = items }
			render()
		end,
		onRefresh = function()
			S.nc.error = nil
			publish("noctalia")
			render()
		end,
		onRetry = function()
			S.nc.error = nil
			S.ncData = nil
			publish("noctalia")
			render()
		end,
		-- G4 pide confirmacion; el resto de las claves se escriben de una.
		onAsk = function(key: string, value: any)
			if noctaliaModel.requiresConfirm(key) then
				S.nc.confirm = { key = key, value = value }
				render()
				return
			end
			publish("noctalia-set", { key = key, value = value })
			render()
		end,
		onSet = function(key: string, value: any)
			if noctaliaModel.requiresConfirm(key) then
				S.nc.confirm = { key = key, value = value }
				render()
				return
			end
			publish("noctalia-set", { key = key, value = value })
			render()
		end,
		onConfirm = function()
			local confirm = S.nc.confirm
			if type(confirm) ~= "table" then return end
			S.nc.confirm = nil
			publish("noctalia-set", { key = confirm.key, value = confirm.value, confirm = true })
			render()
		end,
		onCancel = function()
			S.nc.confirm = nil
			render()
		end,
		onRevert = function(key: string)
			local old = previous[key]
			if old == nil then return end
			publish("noctalia-set", { key = key, value = old, confirm = true })
			render()
		end,
		onNative = function(section: string)
			publish("noctalia-native", { section = section })
			render()
		end,
	}
end

-- ── Red (P2) ────────────────────────────────────────────────────────────────
--
-- La pagina es LOCAL: el panel no lanza procesos, publica el pedido y lee el
-- estado que el service publica en `keys.network`.
--
-- La CONTRASENA no se guarda en el estado del panel: viaja en el pedido (una
-- sola vez) y el input se limpia al enviar (el host siembra el buffer solo al
-- crear el control: para vaciarlo cambia la `key`, de ahi el nonce).

local function openNetwork(section: string?): ()
	S.page = "network"
	S.net.error = nil
	S.net.result = nil
	S.net.ssid = nil
	S.net.address = nil
	S.net.passNonce += 1
	S.net.passwordDraft = ""
	S.net.wifiPage = 1
	S.net.btPage = 1
	if type(section) == "string" and netModel.section(section) ~= nil then
		S.net.section = section
	end
	publish("network")
	render()
end

local function networkContext(): any
	local value = S.netData
	local wifi: any = { list = {}, device = "", connected = "" }
	local bt: any = { devices = {}, info = {} }
	local rfkill: any = { list = {}, blocked = nil }
	local firewall: any = { state = "unknown" }
	if type(value) == "table" then
		if type(value.wifi) == "table" then wifi = value.wifi end
		if type(value.bluetooth) == "table" then bt = value.bluetooth end
		if type(value.rfkill) == "table" then rfkill = value.rfkill end
		if type(value.firewall) == "table" then firewall = value.firewall end
	end
	S.net.hasData = type(value) == "table" and value.status == "ready"
	local trailing: { any } = {}
	local close = kit.closeAction(T("panel.close"))
	if close ~= nil then table.insert(trailing, close) end
	return {
		tr = T,
		theme = theme,
		tokens = tokens,
		layout = layout,
		kit = kit,
		model = netModel,
		data = value,
		wifi = wifi,
		bt = bt,
		rfkill = rfkill,
		firewall = firewall,
		section = S.net.section,
		state = S.net,
		trailing = trailing,
		onBack = function()
			S.page = "home"
			S.net.error = nil
			render()
		end,
		onSection = function(section: string)
			S.net.section = section
			S.net.error = nil
			render()
		end,
		onRefresh = function()
			S.net.error = nil
			publish("network")
			render()
		end,
		onRetry = function()
			S.net.error = nil
			S.netData = nil
			publish("network")
			render()
		end,
		onScan = function()
			S.net.error = nil
			publish("wifi-scan")
			render()
		end,
		onSelect = function(ssid: string)
			local ok = false
			if type(S.netData) == "table" and type(S.netData.wifi) == "table" then
				for _, net in ipairs(S.netData.wifi.list or {}) do
					if net.ssid == ssid then
						ok = net.active ~= true
						break
					end
				end
			else
				ok = true
			end
			if not ok then return end
			S.net.ssid = ssid
			S.net.passwordDraft = ""
			S.net.error = nil
			render()
		end,
		onPasswordDraft = function(text: string)
			S.net.passwordDraft = text
		end,
		onWifiPage = function(pageNumber: number)
			S.net.wifiPage = pageNumber
			render()
		end,
		onConnect = function(ssid: string)
			S.net.error = nil
			publish("wifi-connect", { ssid = ssid })
			render()
		end,
		onDisconnect = function(ssid: string)
			S.net.error = nil
			publish("wifi-disconnect", { ssid = ssid })
			render()
		end,
		-- La contrasena viaja UNA vez en el pedido y no queda en el estado:
		-- el nonce cambia para que el host cree un input nuevo (vacio).
		onPassword = function(text: string)
			local ssid = S.net.ssid
			S.net.passNonce += 1
			S.net.passwordDraft = ""
			S.net.error = nil
			if ssid == nil then
				S.net.error = T("network.error.password")
				render()
				return
			end
			if text == "" then
				S.net.error = T("network.error.passwordEmpty")
				render()
				return
			end
			publish("wifi-connect", { ssid = ssid, password = text })
			render()
		end,
		onCancel = function()
			S.net.ssid = nil
			S.net.passNonce += 1
			S.net.passwordDraft = ""
			S.net.error = nil
			render()
		end,
		onBtScan = function()
			S.net.error = nil
			publish("bt-scan")
			render()
		end,
		onBtSelect = function(address: string)
			S.net.address = address
			S.net.error = nil
			render()
		end,
		onBtPage = function(pageNumber: number)
			S.net.btPage = pageNumber
			render()
		end,
		onBtConnect = function(address: string)
			S.net.error = nil
			publish("bt-connect", { address = address })
			render()
		end,
		onBtDisconnect = function(address: string)
			S.net.error = nil
			publish("bt-disconnect", { address = address })
			render()
		end,
		onBtPair = function(address: string)
			S.net.error = nil
			publish("bt-pair", { address = address })
			render()
		end,
		onBtForget = function(address: string)
			S.net.error = nil
			publish("bt-forget", { address = address })
			render()
		end,
		-- El firewall NUNCA se ejecuta desde el panel: el service abre la
		-- terminal con el comando de ufw.
		onFirewallTerminal = function(verb: string)
			S.net.error = nil
			publish("firewall-terminal", { verb = verb })
			render()
		end,
	}
end

-- ── Audio (P3) ──────────────────────────────────────────────────────────────
--
-- La pagina es LOCAL: el panel no lanza procesos, publica el pedido y lee el
-- estado que el service publica en `keys.audio`.
--
-- El panel NO calcula el volumen nuevo: el service valida el valor y aplica
-- `wpctl set-volume`. El panel solo pide pasos fijos de 5 %.

local function openAudio(section: string?): ()
	S.page = "audio"
	S.aud.error = nil
	S.aud.result = nil
	S.aud.audioPage = 1
	if type(section) == "string" and audioModel.section(section) ~= nil then
		S.aud.section = section
	end
	publish("audio")
	render()
end

local function audioContext(): any
	local value = S.audData
	local devices: any = { sinks = {}, sources = {}, cards = {} }
	local codecs: any = {
		sinks = {},
		sources = {},
		bluetooth = nil,
		wireplumber = { found = false, value = "", file = "", path = "" },
	}
	local ee: any = {
		active = false,
		presets = { output = {}, input = {} },
		loaded = { input = "", output = "" },
		bypass = "unknown",
	}
	if type(value) == "table" then
		if type(value.devices) == "table" then devices = value.devices end
		if type(value.codecs) == "table" then codecs = value.codecs end
		if type(value.ee) == "table" then ee = value.ee end
	end
	S.aud.hasData = type(value) == "table" and value.status == "ready"
	local trailing: { any } = {}
	local close = kit.closeAction(T("panel.close"))
	if close ~= nil then table.insert(trailing, close) end
	return {
		tr = T,
		theme = theme,
		tokens = tokens,
		layout = layout,
		kit = kit,
		model = audioModel,
		data = value,
		devices = devices,
		codecs = codecs,
		ee = ee,
		section = S.aud.section,
		state = S.aud,
		trailing = trailing,
		onBack = function()
			S.page = "home"
			S.aud.error = nil
			render()
		end,
		onSection = function(section: string)
			S.aud.section = section
			S.aud.audioPage = 1
			S.aud.error = nil
			render()
		end,
		onAudioPage = function(pageNumber: number)
			S.aud.audioPage = pageNumber
			render()
		end,
		onRefresh = function()
			S.aud.error = nil
			publish("audio")
			render()
		end,
		onRetry = function()
			S.aud.error = nil
			S.audData = nil
			publish("audio")
			render()
		end,
		-- El volumen llega como valor ABSOLUTO: el service lo valida y arma
		-- el argv. El panel nunca manda una expresion.
		onVolume = function(row: any, value: number)
			S.aud.error = nil
			publish("audio-set", { id = row.id, op = "volume", value = value })
			render()
		end,
		onMute = function(row: any, muted: boolean)
			S.aud.error = nil
			publish("audio-set", { id = row.id, op = "mute", value = muted })
			render()
		end,
		onDefault = function(row: any)
			S.aud.error = nil
			publish("audio-set", { id = row.id, op = "default" })
			render()
		end,
		onEePreset = function(kind: string, name: string)
			local ee = if type(S.audData) == "table" then S.audData.ee else nil
			if type(ee) == "table" and ee.active ~= true then return end
			S.aud.error = nil
			publish("ee-preset", { kind = kind, name = name })
			render()
		end,
		onEeBypass = function(state: string)
			local ee = if type(S.audData) == "table" then S.audData.ee else nil
			if type(ee) == "table" and ee.active ~= true then return end
			S.aud.error = nil
			publish("ee-bypass", { state = state })
			render()
		end,
	}
end

-- ── Tailscale y Sunshine (P7) ───────────────────────────────────────────────
--
-- Las dos paginas son LOCALES: el panel no lanza procesos, publica el pedido
-- y lee el estado que el service publica en `keys.tailscale` /
-- `keys.sunshine`. Lo que pide root (Tailscale up/down o login) se abre en
-- terminal: el panel publica `terminal = true` y el service abre kitty.

local function openTailscale(): ()
	S.page = "tailscale"
	S.ts.error = nil
	S.ts.result = nil
	S.ts.confirmDown = false
	S.ts.nodesPage = 1
	S.ts.serveKind = "serve"
	S.ts.servePort = ""
	S.ts.serveLocal = ""
	S.ts.serveConfirm = nil
	S.ts.serveOff = nil
	S.ts.advRoutes = nil
	S.ts.advConfirm = nil
	publish("tailscale")
	publish("tailscale-prefs")
	publish("tailscale-serve-status")
	render()
end

local function openSunshine(): ()
	S.page = "sunshine"
	S.sun.error = nil
	S.sun.result = nil
	S.sun.appsPage = 1
	S.sun.logsPage = 1
	S.sun.appDelete = nil
	S.sun.appForm = { open = false, mode = "add", index = nil, draft = nil, errors = {} }
	publish("sunshine")
	render()
end

local function sunshineData(): any
	local value = S.sunData
	if type(value) == "table" and type(value.data) == "table" then return value.data end
	if type(value) == "table" then return value end
	return {}
end

local function sunshineApps(): { any }
	local data = sunshineData()
	if type(data.apps) == "table" and type(data.apps.apps) == "table" then return data.apps.apps end
	return {}
end

local function tailscaleContext(): any
	local value = S.tsData
	if type(value) == "table" then
		if type(value.error) == "string" and value.error ~= "" then S.ts.error = value.error end
		if type(value.result) == "string" and value.result ~= "" then S.ts.result = value.result end
		S.ts.rootRequired = value.rootRequired == true
	end
	S.ts.hasData = type(value) == "table" and value.status == "ready"
	local trailing: { any } = {}
	local close = kit.closeAction(T("panel.close"))
	if close ~= nil then table.insert(trailing, close) end
	local function refreshAll()
		S.ts.error = nil
		S.ts.result = nil
		publish("tailscale")
		publish("tailscale-prefs")
		publish("tailscale-serve-status")
		render()
	end
	return {
		tr = T,
		theme = theme,
		tokens = tokens,
		layout = layout,
		kit = kit,
		model = tailscaleModel,
		data = value,
		state = S.ts,
		user = noctalia.getenv("USER") or "",
		nowMs = noctalia.nowMs(),
		trailing = trailing,
		onBack = function()
			S.page = "home"
			S.ts.error = nil
			S.ts.result = nil
			render()
		end,
		onRefresh = refreshAll,
		onRetry = function()
			S.ts.error = nil
			S.tsData = nil
			refreshAll()
		end,
		onUp = function()
			S.ts.error = nil
			S.ts.result = nil
			publish("tailscale-up")
			render()
		end,
		onDown = function()
			S.ts.confirmDown = false
			S.ts.error = nil
			S.ts.result = nil
			publish("tailscale-down")
			render()
		end,
		onAskDown = function()
			S.ts.confirmDown = true
			S.ts.error = nil
			S.ts.result = nil
			render()
		end,
		onCancelDown = function()
			S.ts.confirmDown = false
			render()
		end,
		onNodesPage = function(pageNumber: number)
			S.ts.nodesPage = pageNumber
			render()
		end,
		onPrefSet = function(key: string, wanted: any)
			S.ts.error = nil
			S.ts.result = nil
			publish("tailscale-set", { key = key, value = wanted })
			render()
		end,
		onNetcheck = function()
			S.ts.error = nil
			S.ts.result = nil
			publish("tailscale-netcheck")
			render()
		end,
		onServeRefresh = function()
			S.ts.error = nil
			S.ts.result = nil
			publish("tailscale-serve-status")
			render()
		end,
		onServeKind = function(kind: string)
			S.ts.serveKind = if kind == "funnel" then "funnel" else "serve"
			render()
		end,
		onServeDraft = function(field: string, text: string)
			if field == "port" then S.ts.servePort = text elseif field == "local" then S.ts.serveLocal = text end
			render()
		end,
		onAskServeAdd = function(kind: string, port: string, target: string)
			S.ts.error = nil
			S.ts.result = nil
			S.ts.serveConfirm = { kind = kind, port = port, target = target }
			render()
		end,
		onCancelServe = function()
			S.ts.serveConfirm = nil
			render()
		end,
		onServeAdd = function(kind: string, port: string, target: string)
			S.ts.error = nil
			S.ts.result = nil
			S.ts.serveConfirm = nil
			local payload: any = { kind = kind, port = port, target = target }
			-- Funnel expone a Internet: el service exige confirm=true.
			if kind == "funnel" then payload.confirm = true end
			publish("tailscale-serve-set", payload)
			render()
		end,
		onAskServeOff = function(kind: string, port: string)
			S.ts.error = nil
			S.ts.result = nil
			S.ts.serveOff = { kind = kind, port = port }
			render()
		end,
		onCancelServeOff = function()
			S.ts.serveOff = nil
			render()
		end,
		onServeOff = function(kind: string, port: string)
			S.ts.error = nil
			S.ts.result = nil
			S.ts.serveOff = nil
			publish("tailscale-serve-off", { kind = kind, port = port })
			render()
		end,
		onAdvDraft = function(text: string)
			S.ts.advRoutes = text
			render()
		end,
		onAskAdv = function(key: string, value: any)
			S.ts.error = nil
			S.ts.result = nil
			S.ts.advConfirm = { key = key, value = value }
			render()
		end,
		onCancelAdv = function()
			S.ts.advConfirm = nil
			render()
		end,
		onAdvSet = function(key: string, value: any)
			S.ts.error = nil
			S.ts.result = nil
			S.ts.advConfirm = nil
			if key == "advertise-routes" then S.ts.advRoutes = nil end
			publish("tailscale-set-adv", { key = key, value = value })
			render()
		end,
		onPing = function(target: string)
			S.ts.error = nil
			S.ts.result = nil
			publish("tailscale-ping", { target = target })
			render()
		end,
		onOperatorTerminal = function()
			S.ts.error = nil
			S.ts.result = nil
			publish("tailscale-operator-terminal")
			render()
		end,
		onCopy = function(text: string)
			if type(text) ~= "string" or text == "" then return end
			pcall(noctalia.copyToClipboard, text, "text/plain")
			S.ts.result = T("tailscale.copied")
			render()
		end,
		-- Lo que pide root o login se abre en terminal: el service arma
		-- `kitty -e tailscale <verbo>` con argv separado, sin sudo.
		onTerminal = function(verb: string)
			S.ts.error = nil
			S.ts.result = nil
			S.ts.confirmDown = false
			local action = if verb == "down" then "tailscale-down" else "tailscale-up"
			publish(action, { terminal = true })
			render()
		end,
	}
end

local function sunshineContext(): any
	local value = S.sunData
	if type(value) == "table" then
		if type(value.error) == "string" and value.error ~= "" then S.sun.error = value.error end
		if type(value.result) == "string" and value.result ~= "" then S.sun.result = value.result end
	end
	S.sun.hasData = type(value) == "table" and value.status == "ready"
	local trailing: { any } = {}
	local close = kit.closeAction(T("panel.close"))
	if close ~= nil then table.insert(trailing, close) end
	return {
		tr = T,
		theme = theme,
		tokens = tokens,
		layout = layout,
		kit = kit,
		model = sunshineModel,
		data = value,
		state = S.sun,
		trailing = trailing,
		onBack = function()
			S.page = "home"
			S.sun.error = nil
			S.sun.result = nil
			render()
		end,
		onRefresh = function()
			S.sun.error = nil
			S.sun.result = nil
			publish("sunshine")
			render()
		end,
		onRetry = function()
			S.sun.error = nil
			S.sunData = nil
			publish("sunshine")
			render()
		end,
		onOpen = function()
			S.sun.error = nil
			S.sun.result = nil
			publish("sunshine-open")
			render()
		end,
		onStart = function()
			S.sun.error = nil
			S.sun.result = nil
			publish("sunshine", { op = "start" })
			render()
		end,
		onStop = function()
			S.sun.confirmOp = nil
			S.sun.error = nil
			S.sun.result = nil
			publish("sunshine", { op = "stop" })
			render()
		end,
		onRestart = function()
			S.sun.confirmOp = nil
			S.sun.error = nil
			S.sun.result = nil
			publish("sunshine", { op = "restart" })
			render()
		end,
		onAskStop = function()
			S.sun.confirmOp = "stop"
			S.sun.error = nil
			S.sun.result = nil
			render()
		end,
		onAskRestart = function()
			S.sun.confirmOp = "restart"
			S.sun.error = nil
			S.sun.result = nil
			render()
		end,
		onCancelConfirm = function()
			S.sun.confirmOp = nil
			render()
		end,
		onAppsPage = function(pageNumber: number)
			S.sun.appsPage = pageNumber
			render()
		end,
		onConfSet = function(key: string, wanted: any)
			S.sun.error = nil
			S.sun.result = nil
			publish("sunshine-conf-set", { key = key, value = wanted })
			render()
		end,
		onTerminal = function()
			S.sun.error = nil
			S.sun.result = nil
			publish("sunshine", { terminal = true, op = "start" })
			render()
		end,
		-- Apps (P8d-2): formulario local, validado con el modelo puro antes de
		-- publicar; el service valida y escribe con backup/restart/rollback.
		onAppAdd = function()
			S.sun.appDelete = nil
			S.sun.appForm = {
				open = true,
				mode = "add",
				index = nil,
				draft = sunshineModel.newAppDraft(),
				errors = {},
			}
			render()
		end,
		onAppEdit = function(index: number)
			local list = sunshineApps()
			local app = list[tonumber(index) or 0]
			if app == nil then return end
			S.sun.appDelete = nil
			S.sun.appForm = {
				open = true,
				mode = "edit",
				index = index,
				draft = sunshineModel.draftFromApp(app),
				errors = {},
			}
			render()
		end,
		onAppField = function(field: string, value: any)
			local draft = S.sun.appForm.draft
			if type(draft) ~= "table" then return end
			draft[field] = value
			if type(S.sun.appForm.errors) == "table" then S.sun.appForm.errors[field] = nil end
			render()
		end,
		onAppSave = function()
			local form = S.sun.appForm
			if type(form.draft) ~= "table" then return end
			local app = sunshineModel.draftToApp(form.draft)
			local ok, errors = sunshineModel.validateApp(app, sunshineApps(), form.index)
			if not ok then
				S.sun.appForm.errors = errors
				render()
				return
			end
			S.sun.error = nil
			S.sun.result = nil
			if form.mode == "edit" and form.index ~= nil then
				publish("sunshine-app-save", { index = form.index, app = app })
			else
				publish("sunshine-app-add", { app = app })
			end
			S.sun.appForm = { open = false, mode = "add", index = nil, draft = nil, errors = {} }
			render()
		end,
		onAppCancel = function()
			S.sun.appForm = { open = false, mode = "add", index = nil, draft = nil, errors = {} }
			render()
		end,
		onAppDeleteAsk = function(index: number)
			S.sun.appDelete = index
			render()
		end,
		onAppDeleteCancel = function()
			S.sun.appDelete = nil
			render()
		end,
		onAppDeleteConfirm = function(index: number)
			local wanted = S.sun.appDelete or index
			if wanted == nil then return end
			S.sun.appDelete = nil
			S.sun.error = nil
			S.sun.result = nil
			publish("sunshine-app-delete", { index = wanted })
			render()
		end,
		onLogsRefresh = function()
			S.sun.error = nil
			S.sun.result = nil
			publish("sunshine-logs", { lines = 50 })
			render()
		end,
		onLogsPage = function(pageNumber: number)
			S.sun.logsPage = pageNumber
			render()
		end,
	}
end

-- ── Home ────────────────────────────────────────────────────────────────────

-- ── Presets de Noctalia (B5) ───────────────────────────────────────────────
--
-- La pagina no calcula nada del backend: `list`, `show` y `diff` llegan
-- publicados por el service. Aca vive solo el estado de vista (seleccion,
-- confirmacion pendiente, nombre a guardar) y los pedidos.

local function presetList(): { any }
	local value = S.prData
	if type(value) ~= "table" then return {} end
	return presets.list({ presets = value.list })
end

openPresets = function(): ()
	S.page = "presets"
	S.pr.error = nil
	S.pr.confirm = nil
	S.pr.busy = false
	S.pr.listPage = 1
	publish("presets")
	render()
end

local function presetsContext(): any
	local value = S.prData
	local list = presetList()
	S.pr.hasList = #list > 0
	if S.pr.id == nil and #list > 0 then S.pr.id = list[1].id end
	local trailing: { any } = {}
	local close = kit.closeAction(T("panel.close"))
	if close ~= nil then table.insert(trailing, close) end
	return {
		tr = T,
		theme = theme,
		tokens = tokens,
		layout = layout,
		kit = kit,
		presets = presets,
		data = value,
		list = list,
		entry = presets.find(list, S.pr.id),
		show = if type(value) == "table" then value.show else nil,
		diff = if type(value) == "table" then value.diff else nil,
		diffError = if type(value) == "table" then value.diffError else nil,
		state = S.pr,
		trailing = trailing,
		onBack = function()
			S.page = "home"
			S.pr.confirm = nil
			render()
		end,
		onSelect = function(id: string)
			S.pr.id = id
			S.pr.confirm = nil
			S.pr.error = nil
			publish("preset-show", { id = id })
			render()
		end,
		onListPage = function(pageNumber: number)
			S.pr.listPage = pageNumber
			render()
		end,
		onRefresh = function()
			S.pr.error = nil
			publish("presets")
			render()
		end,
		onRetry = function()
			S.pr.error = nil
			S.prData = nil
			publish("presets")
			render()
		end,
		-- Aplicar pregunta reemplazar o mantener overrides; borrar pide un
		-- segundo click. Las dos cosas son un estado de vista: no se manda
		-- nada hasta que el usuario elige.
		onConfirm = function(kind: string, id: string)
			S.pr.confirm = { kind = kind, id = id }
			render()
		end,
		onCancel = function()
			S.pr.confirm = nil
			render()
		end,
		onApply = function(id: string, keep: boolean)
			S.pr.confirm = nil
			S.pr.busy = true
			S.pr.error = nil
			publish("preset-apply", { id = id, keep = keep })
			render()
		end,
		onSave = function(name: string)
			local slug, errKey = presets.validName(name)
			if slug == nil then
				S.pr.error = T(errKey or "presets.error.nameInvalid")
				render()
				return
			end
			S.pr.busy = true
			S.pr.error = nil
			publish("preset-save", { name = name })
			render()
		end,
		onDelete = function(id: string)
			S.pr.confirm = nil
			S.pr.busy = true
			S.pr.error = nil
			publish("preset-delete", { id = id })
			render()
		end,
		onName = function(text: string)
			S.pr.name = text
			render()
		end,
	}
end

-- ── Tienda b3l0w y actualizaciones (016) ──────────────────────────────────
--
-- La tienda y la ventana de actualizaciones son paginas locales: el panel no
-- lanza procesos, publica `store`, `store-install`, `store-uninstall` y
-- `update-*`. La busqueda de la tienda es en memoria (modelo puro `store`).

openStore = function(tab: string?): ()
	S.page = "store"
	S.st.page = 1
	S.st.error = nil
	S.st.confirm = nil
	S.st.result = nil
	if type(tab) == "string" and storeMod.validCategory(tab) then S.st.tab = tab end
	publish("store", { category = S.st.tab })
	render()
end

local function closeUpdates(): ()
	S.upd.open = false
	S.upd.confirm = nil
	local back = S.upd.back
	if back ~= "store" and back ~= "home" then back = "home" end
	S.page = back
	if S.open then render() end
end

openUpdates = function(section: string?): ()
	if S.page ~= "updates" then S.upd.back = S.page end
	S.upd.open = true
	S.page = "updates"
	S.upd.confirm = nil
	S.upd.error = nil
	S.upd.page = 1
	if type(section) == "string" and updatesMod.validSection(section) then S.upd.section = section end
	publish("update-" .. S.upd.section)
	render()
end

-- La etiqueta visible de un item de la tienda (el id puede diferir del
-- nombre: `b3l0w/anilist` vs `b3l0w AniList`).
local function storeLabel(list: { any }, id: string): string
	local item = storeMod.find(list, id)
	if item ~= nil and type(item.name) == "string" and item.name ~= "" then return item.name end
	return id
end

-- La lista que publica el service ya viene normalizada (con `id`), pero un
-- payload viejo puede no traerlo: el id de un programa es su nombre.
local function storeList(items: any): { any }
	local out: { any } = {}
	if type(items) ~= "table" then return out end
	for _, item in ipairs(items) do
		if type(item) == "table" then
			if type(item.id) ~= "string" or item.id == "" then
				local copy: any = {}
				for key, value in pairs(item) do copy[key] = value end
				copy.id = tostring(item.name or "")
				item = copy
			end
			table.insert(out, item)
		end
	end
	return out
end

local function storeContext(): any
	local value = S.stData
	local rawItems = {}
	if type(value) == "table" and type(value.items) == "table" then rawItems = value.items end
	local rawList = storeList(rawItems[S.st.tab])
	S.st.hasData = type(value) == "table" and value.status == "ready"
	if type(value) == "table" then
		if type(value.error) == "string" and value.error ~= "" then S.st.error = value.error end
		if type(value.result) == "string" and value.result ~= "" then S.st.result = value.result end
		S.st.busy = type(value.busy) == "string" and value.busy ~= ""
	end
	local list = storeMod.filter(rawList, S.st.query)
	if S.st.id == nil and #list > 0 then S.st.id = list[1].id end
	local trailing: { any } = {}
	local updatesBtn = ui.button({
		key = "st:updates",
		text = T("updates.open"),
		controlSize = "sm",
		variant = "ghost",
		tooltip = T("updates.openHint"),
		onClick = function() openUpdates() end,
	})
	table.insert(trailing, updatesBtn)
	local close = kit.closeAction(T("panel.close"))
	if close ~= nil then table.insert(trailing, close) end
	return {
		tr = T,
		theme = theme,
		tokens = tokens,
		layout = layout,
		kit = kit,
		store = storeMod,
		data = value,
		category = S.st.tab,
		list = list,
		item = storeMod.find(rawList, S.st.id),
		state = S.st,
		trailing = trailing,
		onBack = function()
			if S.st.confirm ~= nil then
				S.st.confirm = nil
				render()
				return
			end
			S.page = "home"
			render()
		end,
		onTab = function(category: string)
			if not storeMod.validCategory(category) then return end
			S.st.tab = category
			S.st.query = ""
			S.st.page = 1
			S.st.id = nil
			S.st.confirm = nil
			S.st.error = nil
			S.st.result = nil
			publish("store", { category = category })
			render()
		end,
		onSearch = function(query: string)
			S.st.query = query
			S.st.page = 1
			render()
		end,
		onListPage = function(pageNumber: number)
			S.st.page = pageNumber
			render()
		end,
		onSelect = function(id: string)
			S.st.id = id
			S.st.confirm = nil
			render()
		end,
		onRefresh = function()
			S.st.error = nil
			publish("store", { category = S.st.tab })
			render()
		end,
		onRetry = function()
			S.st.error = nil
			S.stData = nil
			publish("store", { category = S.st.tab })
			render()
		end,
		onConfirm = function(kind: string, id: string)
			S.st.confirm = { kind = kind, id = id }
			render()
		end,
		onCancel = function()
			S.st.confirm = nil
			render()
		end,
		onConfirmAction = function(id: string, kind: string)
			S.st.confirm = nil
			S.st.busy = true
			S.st.result = nil
			S.st.error = nil
			local action = if kind == "uninstall" then "store-uninstall" else "store-install"
			publish(action, { id = id, name = storeLabel(rawList, id), kind = S.st.tab, category = S.st.tab })
			render()
		end,
		onTerminal = function(id: string, kind: string)
			S.st.result = nil
			local action = if kind == "uninstall" then "store-uninstall" else "store-install"
			publish(action, { id = id, name = storeLabel(rawList, id), kind = S.st.tab, category = S.st.tab, terminal = true })
			render()
		end,
	}
end

local function updatesContext(): any
	local value = S.updData
	if type(value) == "table" then
		if type(value.section) == "string" and updatesMod.validSection(value.section) then S.upd.section = value.section end
		if type(value.error) == "string" and value.error ~= "" then S.upd.error = value.error end
		S.upd.busy = value.status == "loading"
	end
	local trailing: { any } = {}
	local close = kit.closeAction(T("panel.close"))
	if close ~= nil then table.insert(trailing, close) end
	return {
		tr = T,
		theme = theme,
		tokens = tokens,
		layout = layout,
		kit = kit,
		updates = updatesMod,
		data = value,
		state = S.upd,
		trailing = trailing,
		onBack = function() closeUpdates() end,
		onSection = function(section: string)
			if not updatesMod.validSection(section) then return end
			S.upd.section = section
			S.upd.page = 1
			S.upd.confirm = nil
			S.upd.error = nil
			publish("update-" .. section)
			render()
		end,
		onPage = function(pageNumber: number)
			S.upd.page = pageNumber
			render()
		end,
		onRefresh = function()
			S.upd.error = nil
			publish("update-" .. S.upd.section)
			render()
		end,
		onRetry = function()
			S.updData = nil
			S.upd.error = nil
			publish("update-" .. S.upd.section)
			render()
		end,
		onChannelAsk = function(channel: string)
			if not updatesMod.validChannel(channel) then return end
			S.upd.confirm = { kind = "channel", channel = channel }
			render()
		end,
		onChannelCancel = function()
			S.upd.confirm = nil
			render()
		end,
		onChannelConfirm = function(channel: string)
			if not updatesMod.validChannel(channel) then return end
			S.upd.confirm = nil
			S.upd.busy = true
			S.upd.error = nil
			S.upd.section = "channel"
			publish("update-channel", { channel = channel })
			render()
		end,
		onUpgrade = function()
			-- El upgrade real necesita sudo/TTY: se abre en terminal, el panel
			-- no lo ejecuta.
			publish("update-check", { upgrade = true })
			render()
		end,
	}
end

local function activate(card: any): ()
	-- La pagina de Umbriel y la tienda son locales: no hay proceso que lanzar.
	if card.target == "umbriel" then
		openUmbriel()
		return
	end
	if card.target == "store" then
		openStore()
		return
	end
	if card.target == "network" then
		openNetwork()
		return
	end
	if card.target == "audio" then
		openAudio()
		return
	end
	if card.target == "tailscale" then
		openTailscale()
		return
	end
	if card.target == "sunshine" then
		openSunshine()
		return
	end
	publish("open", { target = card.target })
end

-- 13 tarjetas, 2 columnas x 7 filas. Los anchos salen de `layout`, no de la vista.
local function cardsView(): any
	local cards = home.build({ tr = T })
	local cardW = layout.cardW()
	local cardH = layout.cardH()
	local rows: { any } = {}
	local index = 1
	while index <= #cards do
		local cells: { any } = {}
		for offset = 0, L.columns - 1 do
			local card = cards[index + offset]
			if card ~= nil then
				table.insert(cells, kit.homeCard(card, cardW, cardH, function() activate(card) end))
			end
		end
		table.insert(rows, ui.row({ gap = L.gap, align = "start" }, cells))
		index += L.columns
	end
	return ui.column({ height = layout.bodyH(), gap = L.gap, align = "stretch" }, rows)
end

local function footerText(): string
	return T("panel.footer", { version = keys.version, backend = keys.backend })
end

render = function(): ()
	-- La VM del entry sigue viva tras onClose: sin esta compuerta, el watcher
	-- seguiria pintando sobre una superficie cerrada.
	if not S.open then return end
	-- El banner del trial (B6) es del shell: va arriba del cuerpo de las
	-- paginas donde puede haber un trial vivo (Estructuras, Atajos, Backups)
	-- y el cuerpo descuenta su alto para no tapar nada.
	local banner = nil
	if S.page == "structure" or S.page == "keybinds" or S.page == "backups" then
		banner = trialBanner()
	end
	layout.setBanner(banner ~= nil)
	-- El cuerpo se arma con una lista SIN nils: un nil en el medio del array
	-- de hijos hace que `ipairs` se corte y la pagina se dibuje a medias.
	local function page(header: any, body: any, top: any?): any
		local children: { any } = { header }
		if top ~= nil then table.insert(children, top) end
		table.insert(children, body)
		table.insert(children, kit.footer(footerText()))
		return layout.page({}, children)
	end
	if S.page == "store" then
		local ctx = storeContext()
		panel.render(page(storePage.header(ctx), storePage.body(ctx)))
		return
	end
	if S.page == "updates" then
		local ctx = updatesContext()
		panel.render(page(updPage.header(ctx), updPage.body(ctx)))
		return
	end
	if S.page == "noctalia" then
		local ctx = noctaliaContext()
		panel.render(page(noctaliaPage.header(ctx), noctaliaPage.body(ctx)))
		return
	end
	if S.page == "network" then
		local ctx = networkContext()
		panel.render(page(netPage.header(ctx), netPage.body(ctx)))
		return
	end
	if S.page == "audio" then
		local ctx = audioContext()
		panel.render(page(audioPage.header(ctx), audioPage.body(ctx)))
		return
	end
	if S.page == "tailscale" then
		local ctx = tailscaleContext()
		panel.render(page(tailscalePage.header(ctx), tailscalePage.body(ctx)))
		return
	end
	if S.page == "sunshine" then
		local ctx = sunshineContext()
		panel.render(page(sunshinePage.header(ctx), sunshinePage.body(ctx)))
		return
	end
	if S.page == "structure" then
		local ctx = structureContext()
		panel.render(page(structPage.header(ctx), structPage.body(ctx), banner))
		return
	end
	if S.page == "umbriel" then
		local ctx = umbrielContext()
		panel.render(page(umbPage.header(ctx), umbPage.body(ctx)))
		return
	end
	if S.page == "keybinds" then
		local ctx = keybindsContext()
		panel.render(page(keybindsPage.header(ctx), keybindsPage.body(ctx), banner))
		return
	end
	if S.page == "presets" then
		local ctx = presetsContext()
		panel.render(page(presetsPage.header(ctx), presetsPage.body(ctx)))
		return
	end
	if S.page == "backups" then
		local ctx = backupsContext()
		panel.render(page(backupsPage.header(ctx), backupsPage.body(ctx), banner))
		return
	end
	local actions: { any } = {
		ui.button({ glyph = "refresh", controlSize = "sm", variant = "ghost", tooltip = T("panel.refresh"), onClick = function() publish("refresh", nil) end }),
		ui.button({ glyph = "settings", controlSize = "sm", variant = "ghost", tooltip = T("panel.settings"), onClick = function() noctalia.openSettings() end }),
	}
	-- Los presets de Noctalia tienen pagina propia: la entrada esta en la
	-- cabecera de la home (la grilla son apps, no navegacion del panel).
	local close = kit.closeAction(T("panel.close"))
	if close ~= nil then table.insert(actions, close) end
	local chip = statusChip()
	if chip ~= nil then table.insert(actions, 1, chip) end
	-- Estado de actualizaciones en la home: si el ultimo `check` trajo
	-- novedades, un chip lo avisa y el boton abre la ventana.
	local disponibles = updatesMod.availableCount(S.updData)
	if disponibles > 0 then
		table.insert(actions, 1, kit.statusChip(T("updates.availableCount", { count = tostring(disponibles) }), "warn"))
	end
	table.insert(actions, 1, ui.button({
		key = "home:updates",
		text = T("updates.open"),
		controlSize = "sm",
		variant = "ghost",
		tooltip = T("updates.openHint"),
		onClick = function() openUpdates() end,
	}))
	table.insert(actions, 1, ui.button({
		key = "home:backups",
		text = T("backups.open"),
		controlSize = "sm",
		variant = "ghost",
		tooltip = T("backups.openHint"),
		onClick = function() openBackups() end,
	}))
	table.insert(actions, 1, ui.button({
		key = "home:noctalia",
		text = T("noctalia.open"),
		controlSize = "sm",
		variant = "ghost",
		tooltip = T("noctalia.openHint"),
		onClick = function() openNoctalia() end,
	}))
	table.insert(actions, 1, ui.button({
		key = "home:presets",
		text = T("presets.open"),
		controlSize = "sm",
		variant = "ghost",
		tooltip = T("presets.openHint"),
		onClick = function() openPresets() end,
	}))
	panel.render(layout.page({}, {
		kit.header(T("panel.title"), T("panel.subtitle"), actions),
		cardsView(),
		kit.footer(footerText()),
	}))
end

-- ── Captura fisica de teclas (B4b) ────────────────────────────────────────────
--
-- El host entrega por `onKey` el LITERAL del manifest: medido en wayland-1,
-- `capture_keys = ["Ctrl+Shift+t"]` llega como "Ctrl+Shift+t" y declarar el
-- chord es la decision de consumirlo (el panel se queda con esa tecla y no
-- llega al control que tenga el foco). Por eso la lista del manifest es
-- estatica: una pulsacion que no este ahi nunca llega al panel.
--
-- `Escape` NO llega: el host lo reserva para la accion Cancel y cierra el
-- panel antes de consultar al plugin (medido: el panel se cerro y `onKey` no
-- lo recibio). Por eso el panel ofrece su propio boton "Cancelar" y el
-- Escape que cierra el panel sigue siendo del host.
function M.onKey(chord: string, pressed: boolean): ()
	if not S.open then return end
	if S.kb.capturing then
		if chord == "Escape" then
			S.kb.capturing = false
			S.kb.captureTarget = nil
			render()
			return
		end
		local normalized = chordMod.normalize(chord)
		if normalized == nil then return end
		local target = S.kb.captureTarget
		S.kb.capturing = false
		S.kb.captureTarget = nil
		if target == "gchord" then
			if type(S.kb.gdraft) == "table" then S.kb.gdraft.chord = normalized end
		else
			if type(S.kb.draft) == "table" then S.kb.draft.chord = normalized end
		end
		S.kb.dirty = true
		S.kb.error = nil
		render()
		return
	end
	-- Picker de apps (P8c): con la lista abierta, el teclado es del picker.
	if S.page == "structure" and S.struct.apps.open then
		if chord == "Escape" then
			closeAppsPicker()
			return
		end
		if chord == "Enter" then
			chooseApp(appsModel.at(appFiltered(), S.struct.apps.index))
			return
		end
		if chord == "ArrowDown" or chord == "ArrowUp" then
			local delta = 1
			if chord == "ArrowUp" then delta = -1 end
			S.struct.apps.index = appsModel.step(S.struct.apps.index, #appFiltered(), delta)
			render()
			return
		end
	end
	-- Picker de `match` (B3d): con la lista abierta, el teclado es del picker.
	-- Escape cierra el picker y NO el panel; Enter elige y las flechas mueven
	-- el resaltado sobre la lista filtrada.
	if S.page == "structure" and S.struct.picker.open then
		if chord == "Escape" then
			closeMatchPicker()
			return
		end
		if chord == "Enter" then
			chooseMatch(matches.at(matchFiltered(), S.struct.picker.index))
			return
		end
		if chord == "ArrowDown" or chord == "ArrowUp" then
			local delta = 1
			if chord == "ArrowUp" then delta = -1 end
			S.struct.picker.index = matches.step(S.struct.picker.index, #matchFiltered(), delta)
			render()
			return
		end
	end
	-- Picker de acciones (B4c): con la lista abierta, el teclado es del picker.
	-- Escape cierra el picker y NO el panel (el Escape del panel sigue igual
	-- cuando no hay picker, B7); Enter elige y las flechas mueven el resaltado.
	if S.page == "keybinds" and S.kb.picker.open then
		if chord == "Escape" then
			closePicker()
			return
		end
		if chord == "Enter" then
			pickAction(actionList.at(pickerFiltered(), S.kb.picker.index))
			return
		end
		if chord == "ArrowDown" or chord == "ArrowUp" then
			local delta = 1
			if chord == "ArrowUp" then delta = -1 end
			S.kb.picker.index = actionList.step(S.kb.picker.index, #pickerFiltered(), delta)
			render()
			return
		end
	end
	if chord == "Escape" then
		-- Orden de Escape: picker (arriba) -> ventana (updates) -> pagina
		-- (store) -> panel. La ventana y la confirmacion se cierran antes.
		if S.page == "updates" then
			if S.upd.confirm ~= nil then
				S.upd.confirm = nil
				render()
				return
			end
			closeUpdates()
			return
		end
		if S.page == "store" then
			if S.st.confirm ~= nil then
				S.st.confirm = nil
				render()
				return
			end
			S.page = "home"
			render()
			return
		end
		if S.page == "network" then
			S.page = "home"
			S.net.error = nil
			render()
			return
		end
		if S.page == "audio" then
			S.page = "home"
			S.aud.error = nil
			render()
			return
		end
		if S.page == "tailscale" then
			S.page = "home"
			S.ts.error = nil
			S.ts.result = nil
			render()
			return
		end
		if S.page == "sunshine" then
			S.page = "home"
			S.sun.error = nil
			S.sun.result = nil
			render()
			return
		end
		panel.close()
	end
end

function M.open(_context: any, _mode: string?): ()
	S.open = true
	S.page = "home"
	S.data = noctalia.state.get(KEY)
	S.umbData = noctalia.state.get(UMB_KEY)
	-- Audio (P3): el estado ya publicado se lee al abrir (el service puede
	-- haber publicado antes de que el panel existiera).
	S.audData = noctalia.state.get(AUD_KEY)
	S.aud.error = nil
	S.aud.result = nil
	S.structData = noctalia.state.get(STRUCT_KEY)
	S.umb.query = ""
	S.umb.filter = "all"
	S.umb.domain = nil
	S.umb.page = 1
	S.umb.error = nil
	S.struct.root = ""
	S.struct.key = nil
	S.struct.value = nil
	S.struct.draft = nil
	S.struct.dirty = false
	S.struct.confirm = nil
	S.struct.pending = nil
	S.struct.error = nil
	S.struct.fieldPage = 1
	S.kbData = noctalia.state.get(KBD_KEY)
	S.actData = noctalia.state.get(ACT_KEY)
	S.mtData = noctalia.state.get(MATCH_KEY)
	S.appsData = noctalia.state.get(APP_KEY)
	S.kb.mode = "keybinds"
	S.kb.listPage = nil
	S.kb.selected = nil
	S.kb.globalKey = nil
	S.kb.globalApp = nil
	S.kb.globalId = nil
	S.kb.doc = nil
	S.kb.gdoc = nil
	S.kb.draft = nil
	S.kb.gdraft = nil
	S.kb.dirty = false
	S.kb.confirm = false
	S.kb.error = nil
	S.kb.picker.open = false
	S.kb.picker.query = ""
	S.kb.picker.index = 1
	S.kb.picker.manual = false
	S.kb.picker.requested = false
	S.prData = noctalia.state.get(PR_KEY)
	S.pr.id = nil
	S.pr.name = ""
	S.pr.confirm = nil
	S.pr.busy = false
	S.pr.error = nil
	S.pr.hasList = false
	S.bkData = noctalia.state.get(BK_KEY)
	S.bk.id = nil
	S.bk.confirm = false
	S.bk.busy = false
	S.bk.error = nil
	S.bk.hasList = false
	S.trialData = noctalia.state.get(TRIAL_KEY)
	S.stData = noctalia.state.get(STORE_KEY)
	S.st.tab = "apps"
	S.st.query = ""
	S.st.page = 1
	S.st.id = nil
	S.st.confirm = nil
	S.st.busy = false
	S.st.result = nil
	S.st.error = nil
	S.st.hasData = false
	S.updData = noctalia.state.get(UPD_KEY)
	S.netData = noctalia.state.get(NET_KEY)
	S.tsData = noctalia.state.get(TS_KEY)
	S.ts.error = nil
	S.ts.result = nil
	S.ts.rootRequired = false
	S.ts.hasData = false
	S.sunData = noctalia.state.get(SUN_KEY)
	S.sun.error = nil
	S.sun.result = nil
	S.sun.hasData = false
	S.net.section = "wifi"
	S.net.ssid = nil
	S.net.address = nil
	S.net.passNonce += 1
	S.net.error = nil
	S.net.result = nil
	S.net.hasData = false
	S.upd.open = false
	S.upd.section = "check"
	S.upd.page = 1
	S.upd.confirm = nil
	S.upd.busy = false
	S.upd.error = nil
	S.upd.back = "home"
	render()
end

function M.close(): ()
	S.open = false
	S.data = nil
	S.page = "home"
	S.upd.open = false
end

-- `show_status` cambio: repintar sin esperar el proximo publish.
function M.configChanged(): ()
	if S.open then render() end
end

-- El service publica aunque el panel este cerrado; renderizar solo si abierto.
noctalia.state.watch(KEY, function(value: any)
	if type(value) ~= "table" then return end
	S.data = value
	if S.open then render() end
end)

noctalia.state.watch(UMB_KEY, function(value: any)
	if type(value) ~= "table" then return end
	S.umbData = value
	if S.open and S.page == "umbriel" then render() end
end)

-- Estructuras: la carga, el valor guardado y los errores del backend llegan
-- por aca. El borrador solo se reemplaza si no hay cambios sin guardar.
noctalia.state.watch(STRUCT_KEY, function(value: any)
	if type(value) ~= "table" then return end
	S.structData = value
	if type(value.root) == "string" and value.root ~= "" then S.struct.root = value.root end
	if value.status == "ready" then
		S.struct.value = value.value
		S.struct.error = value.error
		if not S.struct.dirty then selectItem(S.struct.key) end
	elseif value.status == "loading" then
		S.struct.value = nil
		S.struct.draft = nil
		S.struct.key = nil
	elseif value.status == "error" then
		S.struct.value = nil
		S.struct.draft = nil
		S.struct.key = nil
		S.struct.error = tostring(value.error or value.message or "")
	end
	if S.open and S.page == "structure" then render() end
end)

-- Atajos: el mapa releido llega por aca. Con cambios sin guardar NO se pisa el
-- documento local (el usuario perderia lo que tipeo); el proximo guardado o
-- reintento lo reemplaza.
noctalia.state.watch(KBD_KEY, function(value: any)
	if type(value) ~= "table" then return end
	S.kbData = value
	if value.status == "ready" then
		if not S.kb.dirty then
			adoptKeybinds(value)
			if S.kb.mode == "global" then
				selectGlobal(S.kb.globalApp, S.kb.globalId)
			else
				selectKeybind(S.kb.selected)
			end
		end
		if type(value.error) == "string" and value.error ~= "" then S.kb.error = value.error end
	end
	if S.open and S.page == "keybinds" then render() end
end)

-- Presets: la lista, el detalle y el diff llegan juntos. La seleccion del
-- panel se sincroniza con la que publica el service (el backend es el que
-- decide si el preset sigue existiendo) y `busy` se apaga en cuanto el
-- proceso termina, salga bien o mal.
noctalia.state.watch(PR_KEY, function(value: any)
	if type(value) ~= "table" then return end
	S.prData = value
	if type(value.id) == "string" then S.pr.id = value.id end
	local status = tostring(value.status or "")
	if status ~= "loading" and status ~= "applying" and status ~= "saving" and status ~= "deleting" then S.pr.busy = false end
	if value.applied ~= nil then S.pr.confirm = nil end
	if status == "ready" or status == "error" then
		if type(value.error) == "string" and value.error ~= "" then S.pr.error = value.error end
		if type(value.shippedError) == "string" and value.shippedError ~= "" and S.pr.error == nil then S.pr.error = value.shippedError end
	end
	if S.open and S.page == "presets" then render() end
end)

-- Trial general (B6): el service publica el estado (kind, target, segundos)
-- y el shell dibuja el banner. Solo repinta si el panel esta abierto.
noctalia.state.watch(TRIAL_KEY, function(value: any)
	if type(value) ~= "table" then return end
	S.trialData = value
	if S.open then render() end
end)

-- Backups (B6): la lista y el resultado del restore llegan juntos. La
-- seleccion del panel se sincroniza con la que publica el service (el backend
-- es el que decide si el backup sigue existiendo) y `busy` se apaga en
-- cuanto el proceso termina, salga bien o mal.
noctalia.state.watch(BK_KEY, function(value: any)
	if type(value) ~= "table" then return end
	S.bkData = value
	if type(value.id) == "string" then S.bk.id = value.id end
	local status = tostring(value.status or "")
	if status ~= "loading" and status ~= "restoring" then S.bk.busy = false end
	if value.restored ~= nil then S.bk.confirm = false end
	if status == "ready" or status == "error" then
		if type(value.error) == "string" and value.error ~= "" then S.bk.error = value.error end
	end
	if S.open and S.page == "backups" then render() end
end)

-- Tienda (016): el catalogo por categoria, el proceso en vuelo y el
-- resultado se publican juntos. `busy` se apaga cuando el service termina.
noctalia.state.watch(STORE_KEY, function(value: any)
	if type(value) ~= "table" then return end
	S.stData = value
	local status = tostring(value.status or "")
	if status ~= "loading" then S.st.busy = false end
	if type(value.result) == "string" and value.result ~= "" then S.st.result = value.result end
	if status == "ready" or status == "error" then
		if type(value.error) == "string" and value.error ~= "" then S.st.error = value.error end
	end
	if S.open and S.page == "store" then render() end
end)

-- Actualizaciones (016): check/status/doctor/channel. La seccion activa se
-- sincroniza con la que publica el service y la confirmacion de canal se
-- limpia cuando llega la respuesta.
noctalia.state.watch(UPD_KEY, function(value: any)
	if type(value) ~= "table" then return end
	S.updData = value
	if type(value.section) == "string" and updatesMod.validSection(value.section) then S.upd.section = value.section end
	S.upd.busy = value.status == "loading"
	if value.channelResult ~= nil then S.upd.confirm = nil end
	if type(value.error) == "string" and value.error ~= "" then S.upd.error = value.error end
	if S.open then render() end
end)

-- Huecos de Noctalia (P1): los valores y las plantillas llegan por aca. La
-- seccion activa se conserva; un error queda visible en la cabecera.
noctalia.state.watch(NOCT_KEY, function(value: any)
	if type(value) ~= "table" then return end
	S.ncData = value
	if type(value.error) == "string" and value.error ~= "" then S.nc.error = value.error end
	if S.open and S.page == "noctalia" then render() end
end)

-- Red (P2): el estado publicado por el service (wifi, bluetooth, rfkill y
-- firewall). El panel solo lo dibuja: no calcula ni lanza nada.
noctalia.state.watch(NET_KEY, function(value: any)
	if type(value) ~= "table" then return end
	S.netData = value
	if type(value.error) == "string" and value.error ~= "" then S.net.error = value.error end
	if type(value.result) == "string" and value.result ~= "" then S.net.result = value.result end
	if S.open and S.page == "network" then render() end
end)

-- Audio (P3): el estado publicado por el service (dispositivos, codecs y
-- EasyEffects). El panel solo lo dibuja: no calcula ni lanza nada.
noctalia.state.watch(AUD_KEY, function(value: any)
	if type(value) ~= "table" then return end
	S.audData = value
	if type(value.error) == "string" and value.error ~= "" then S.aud.error = value.error end
	if type(value.result) == "string" and value.result ~= "" then S.aud.result = value.result end
	if S.open and S.page == "audio" then render() end
end)

-- Tailscale (P7): el estado publicado por el service (backendState, IPs y
-- nodos ya normalizados). El panel solo lo dibuja.
noctalia.state.watch(TS_KEY, function(value: any)
	if type(value) ~= "table" then return end
	S.tsData = value
	if type(value.error) == "string" and value.error ~= "" then S.ts.error = value.error end
	if type(value.result) == "string" and value.result ~= "" then S.ts.result = value.result end
	if S.open and S.page == "tailscale" then render() end
end)

-- Sunshine (P7): estado del servicio, version, config y apps en solo lectura.
noctalia.state.watch(SUN_KEY, function(value: any)
	if type(value) ~= "table" then return end
	S.sunData = value
	if type(value.error) == "string" and value.error ~= "" then S.sun.error = value.error end
	if type(value.result) == "string" and value.result ~= "" then S.sun.result = value.result end
	if S.open and S.page == "sunshine" then render() end
end)

-- Navegacion pedida por IPC: `open {"target":"umbriel"}` o `nav {...}`. Abre la
-- pagina y aplica búsqueda/filtro/dominio si vinieron en el pedido.
noctalia.state.watch(NAV_KEY, function(value: any)
	if type(value) ~= "table" then return end
	local page = tostring(value.page or "")
	if page ~= "umbriel" and page ~= "home" and page ~= "structure" and page ~= "keybinds" and page ~= "presets" and page ~= "backups" and page ~= "store" and page ~= "updates" and page ~= "noctalia" and page ~= "network" and page ~= "audio" and page ~= "tailscale" and page ~= "sunshine" then return end
	if page == "tailscale" then
		openTailscale()
		return
	end
	if page == "sunshine" then
		openSunshine()
		return
	end
	if page == "store" then
		S.st.id = nil
		if type(value.query) == "string" then S.st.query = value.query end
		openStore(if type(value.tab) == "string" then value.tab else nil)
		return
	end
	if page == "updates" then
		openUpdates(if type(value.section) == "string" then value.section else nil)
		return
	end
	if page == "keybinds" then
		openKeybinds()
		-- Deep link al picker (B4c): `nav { page = "keybinds", query = "..." }`
		-- abre la lista de acciones ya filtrada. Lo usa la captura por IPC y
		-- sirve para "mandame al atajo de <accion>" desde otro modulo.
		if type(value.query) == "string" and value.query ~= "" then
			S.kb.picker.query = value.query
			openPicker()
			S.kb.picker.query = value.query
			render()
		end
		return
	end
	if page == "noctalia" then
		openNoctalia(if type(value.section) == "string" then value.section else nil)
		return
	end
	if page == "network" then
		openNetwork(if type(value.section) == "string" then value.section else nil)
		return
	end
	if page == "audio" then
		openAudio(if type(value.section) == "string" then value.section else nil)
		return
	end
	if page == "presets" then
		openPresets()
		return
	end
	if page == "backups" then
		openBackups()
		return
	end
	if page == "home" then
		-- Salir del editor con cambios sin guardar pregunta igual que el boton.
		if S.page == "structure" and S.struct.dirty then
			S.struct.pending = { kind = "home" }
			if S.open then render() end
			return
		end
		S.page = "home"
		S.umb.error = nil
		if S.open then render() end
		return
	end
	if page == "structure" then
		local root = nil
		if type(value.root) == "string" then root = value.root elseif type(value.domain) == "string" then root = value.domain end
		openStructure(root)
		return
	end
	S.page = "umbriel"
	S.umb.error = nil
	if type(value.query) == "string" then S.umb.query = value.query end
	if type(value.filter) == "string" then S.umb.filter = umbSchema.clampMode(value.filter) end
	if type(value.domain) == "string" then S.umb.domain = value.domain end
	S.umb.page = 1
	-- El service cachea: el pedido no cuesta un proceso por apertura.
	publish("schema")
	render()
end)

-- Acciones del picker (B4c): el service publica la lista parseada del help de
-- Umbriel; se repinta solo si el panel esta abierto.
noctalia.state.watch(ACT_KEY, function(value: any)
	S.actData = value
	if S.open then render() end
end)

-- Coincidencias del picker de `match` (B3d): el service publica la lista ya
-- deduplicada; se repinta solo si el panel esta abierto.
noctalia.state.watch(MATCH_KEY, function(value: any)
	S.mtData = value
	if S.open then render() end
end)

-- Apps `.desktop` para el picker de `spawn_when_empty` (P8c).
noctalia.state.watch(APP_KEY, function(value: any)
	S.appsData = value
	if S.open and S.page == "structure" then render() end
end)

return M
