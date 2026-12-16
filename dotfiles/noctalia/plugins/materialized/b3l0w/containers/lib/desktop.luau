--!strict
-- Núcleo del panel desktop: la vista grande con barra lateral.
--
-- No define callbacks globales del host: `desktop.luau` es un wrapper fino
-- que delega en D.open / D.close / D.key / D.frameTick / D.update / D.ipc.
-- Cada entry corre en su propia VM y habla con el service por las claves de
-- estado de `lib/state.luau`.
--
-- El host es dueño del tamaño: el manifest declara `width = "fill"` /
-- `height = "fill"`. El ALTO no se reparte con `flexGrow` (probado: la fila
-- quedaba en su contenido y el panel dejaba media pantalla muerta), así que
-- las medidas del desktop son explícitas: `G.CONTENT_H` para las vistas y un
-- viewport numérico por scroll.

local anim = require("./anim.luau")
local kit = require("./ui.luau")
local layout = require("./layout.luau")
local prefs = require("./prefs.luau")
local redact = require("./redact.luau")
local state = require("./state.luau")
local theme = require("./theme.luau")
local rows = require("./desk/rows.luau")

-- Primitivas compartidas con el compacto: una sola definición en lib/ui.
local stateColor = kit.stateColor
local chip = kit.chip
local iconButton = kit.iconButton
local usageBar = kit.usageBar
local metricCard = kit.metricCard
local emptyState = kit.emptyState
local sectionTitle = kit.sectionTitle
local celda = kit.celda

local T = noctalia.tr

-- Claves del service: el estado es global al plugin, así que este panel ve
-- exactamente lo mismo que el compacto.
local SNAP_KEY = "b3l0w_containers_snapshot"
local STATUS_KEY = "b3l0w_containers_status"
local REQUEST_KEY = "b3l0w_containers_request"
local LOGS_KEY = "b3l0w_containers_logs"
local DETAIL_KEY = "b3l0w_containers_detail"
local DISK_KEY = "b3l0w_containers_disk"
local INFO_KEY = "b3l0w_containers_info"
local STATS_KEY = "b3l0w_containers_stats"
local EVENTS_KEY = "b3l0w_containers_events"
local EXEC_KEY = "b3l0w_containers_exec"
local TOP_KEY = "b3l0w_containers_top"
local HISTORY_KEY = "b3l0w_containers_history"
local DIFF_KEY = "b3l0w_containers_diff"
-- Datos de acciones puntuales (no del refresco).
local PORTS_KEY = "b3l0w_containers_ports"
local HUB_KEY = "b3l0w_containers_hub"
local VOLINFO_KEY = "b3l0w_containers_volinfo"
local NETINFO_KEY = "b3l0w_containers_netinfo"
-- Lo publica el service con la acción `view`: permite que el panel compacto
-- (u otro entry) abra el desktop directo en una sección.
local SCREEN_KEY = "b3l0w_containers_screen"
local LOGSTREAM_KEY = "b3l0w_containers_logstream"
local COMPOSEFILE_KEY = "b3l0w_containers_composefile"

-- Geometría compartida: una sola fuente para todas las vistas.
local G = require("./desk/geometry.luau")
local TOPBAR_H, SIDEBAR_W, TOOLBAR_H, FOOTER_H = G.TOPBAR_H, G.SIDEBAR_W, G.TOOLBAR_H, G.FOOTER_H
local ROW_H, CONTENT_PAD, CARD_GAP, CARD_H = G.ROW_H, G.CONTENT_PAD, G.CARD_GAP, G.CARD_H
local BODY_PAD = G.BODY_PAD
local viewport = G.viewport
local medir = G.measure

-- `docker inspect` devuelve ISO con nanosegundos ("2026-11-30T03:37:18.476873906Z"):
-- se muestra hasta el segundo.
local function fechaLegible(iso: string): string
	local anio, mes, dia, hora, minuto, segundo = string.match(iso, "^(%d%d%d%d)%-(%d%d)%-(%d%d)[T ](%d%d):(%d%d):(%d%d)")
	if anio == nil then
		return if iso ~= "" then iso else "-"
	end
	return string.format("%s-%s-%s %s:%s:%s", anio, mes, dia, hora, minuto, segundo)
end

local S = {
	-- Una sola compuerta para el render: los watchers siguen vivos después
	-- de cerrar el panel y no deben pintar sobre una superficie cerrada.
	open = false,
	section = "dashboard" :: string,
	page = 1,
	filter = "all" :: string,
	-- Motor por el que se filtra cuando hay docker y podman a la vez.
	engineFilter = "all" :: string,
	query = "",
	target = nil :: string?,
	detailTab = "summary" :: string,
	-- Para qué contenedor se pidieron `top`/`diff`: esas claves no
	-- traen el id y el dato viejo se cuela en el detalle de otro.
	topId = "" :: string,
	diffId = "" :: string,
	confirm = nil :: string?,
	-- Qué recurso se está inspeccionando (volumen o red) y cuál.
	inspectKind = "volumes" :: string,
	inspectName = "",
	composeName = "" :: string,
	execId = "",
	execCommand = "ls -la",
	execHistory = {} :: { string },
	requests = 0,
	lastStats = 0,
	lastEvents = 0,
	anim = { t = 1, from = 0, to = 0, ms = 220 },
	form = {
		rename = "",
		commitRepo = "",
		commitTag = "latest",
		commitMessage = "",
		copySource = "",
		copyTarget = "",
		tagRepo = "",
		tagTag = "latest",
		runImage = "",
		runName = "",
		runPorts = "",
		runEnv = "",
		buildTag = "",
		buildContext = ".",
		buildDockerfile = "Dockerfile",
		volBackupName = "",
		volBackupPath = "",
		limitCpus = "",
		limitMemory = "",
		volRestorePath = "",
		hubQuery = "",
		createKind = "volume",
		createName = "",
	} :: { [string]: string },
}

-- Declaración adelantada: las vistas de arriba la capturan como upvalue.
local render: () -> ()
local D: any = {}

local SECTIONS = {
	{ value = "dashboard", key = "desktop.section.dashboard", glyph = "layout-dashboard" },
	{ value = "containers", key = "desktop.section.containers", glyph = "box" },
	{ value = "images", key = "desktop.section.images", glyph = "photo" },
	{ value = "volumes", key = "desktop.section.volumes", glyph = "database" },
	{ value = "networks", key = "desktop.section.networks", glyph = "network" },
	{ value = "compose", key = "desktop.section.compose", glyph = "stack-2" },
	{ value = "terminal", key = "desktop.section.terminal", glyph = "terminal-2" },
	{ value = "build", key = "desktop.section.build", glyph = "hammer" },
	{ value = "disk", key = "desktop.section.disk", glyph = "trash" },
	{ value = "events", key = "desktop.section.events", glyph = "activity" },
}

-- ── acceso a los datos ─────────────────────────────────────────────────

local function send(payload: any): ()
	S.requests += 1
	payload.nonce = tostring(noctalia.nowMs()) .. ":" .. tostring(S.requests)
	noctalia.state.set(REQUEST_KEY, payload)
end

local function snap(): { [string]: any }
	return state.table(SNAP_KEY)
end

local function status(): { [string]: any }
	return state.table(STATUS_KEY)
end

local function list(tab: string): { any }
	local items = snap()[tab]
	return type(items) == "table" and items or {}
end

local function statsRows(): { any }
	-- El estado directo es la fuente de verdad: la caché del módulo puede
	-- seguir con el valor viejo si el service publicó antes de que el panel
	-- abriera (el watch sólo actualiza a partir de ese momento).
	local datos = noctalia.state.get(STATS_KEY)
	if type(datos) ~= "table" or type(datos.rows) ~= "table" or #datos.rows == 0 then
		datos = state.table(STATS_KEY)
	end
	return type(datos.rows) == "table" and datos.rows or {}
end

local function statsByName(): { [string]: any }
	local salida: { [string]: any } = {}
	for _, fila in ipairs(statsRows()) do
		salida[tostring(fila.name or "")] = fila
	end
	return salida
end

local function eventRows(): { any }
	-- El estado directo es la fuente de verdad: la caché del módulo puede
	-- seguir con el valor viejo si el service publicó antes de que el panel
	-- abriera (el watch sólo actualiza a partir de ese momento).
	local datos = noctalia.state.get(EVENTS_KEY)
	if type(datos) ~= "table" or type(datos.rows) ~= "table" or #datos.rows == 0 then
		datos = state.table(EVENTS_KEY)
	end
	return type(datos.rows) == "table" and datos.rows or {}
end

local function diskRows(): { any }
	-- El estado directo es la fuente de verdad: la caché del módulo puede
	-- seguir con el valor viejo si el service publicó antes de que el panel
	-- abriera (el watch sólo actualiza a partir de ese momento).
	local datos = noctalia.state.get(DISK_KEY)
	if type(datos) ~= "table" or type(datos.rows) ~= "table" or #datos.rows == 0 then
		datos = state.table(DISK_KEY)
	end
	return type(datos.rows) == "table" and datos.rows or {}
end

-- Busca por id O por nombre: el panel recibe el id corto por clic, pero el
-- service también puede abrir el detalle por nombre (`{"tab":"detail",
-- "id":"prueba"}`). Buscar sólo por id dejaba el detalle sin puertos ni
-- stats cuando llegaba el nombre.
local function findContainer(id: string): any
	for _, container in ipairs(list("containers")) do
		if tostring(container.id) == id or tostring(container.name) == id then
			return container
		end
	end
	return nil
end

local function runningContainers(): { any }
	local salida: { any } = {}
	for _, container in ipairs(list("containers")) do
		if container.state == "running" then
			table.insert(salida, container)
		end
	end
	return salida
end

-- ── piezas ────────────────────────────────────────────────────────────

-- FA-10: la densidad cambia el alto de fila del panel grande. La escala
-- vive en `lib/layout.luau`, la MISMA que usa el compacto: una sola
-- tabla para las dos pantallas.
local function rowHeight(): number
	return layout.ROW_H_BY_DENSITY[prefs.density()] or layout.ROW_H_DEFAULT
end

-- FV-07: cambiar de contenedor limpia el form del detalle: los limites
-- escritos para A no pueden quedar armados para B ("Aplicar" mandaria
-- `update_limits` con el id de B).
local function selectTarget(id: string?): ()
	S.target = id
	S.form.limitCpus = ""
	S.form.limitMemory = ""
end

-- Cuántas filas de `rowH` entran en el panel. Descuenta el topbar, el
-- padding del contenido y el pie de página. Cada vista tiene su alto de
-- fila: una entrada de Events mide ~24 px, la de un contenedor 64.
local function pageSizeFor(rowH: number): number
	-- Se descuenta el topbar, el padding del contenido (12 arriba y abajo),
	-- el gap del column y el pie. El -2 es un margen: el alto real de las
	-- filas varía con el texto y sin él el pie quedaba cortado abajo
	-- (medido: 35 filas de evento dejaban el pie 50 px fuera del panel).
	local disponible = G.CONTENT_H - CONTENT_PAD * 2 - FOOTER_H - 8
	return math.max(3, math.floor(disponible / (rowH + 2)) - 5)
end

local function pageSize(): number
	return pageSizeFor(rowHeight())
end

local function pageFooter(total: number, pages: number): any
	return kit.pageFooter("desktop.page_of", S.page, pages, total, function(pagina: number)
		S.page = pagina
		render()
	end, G.contentWidth())
end

-- El filtro de texto: sólo el panel filtra, el service no sabe de esto.
local function matches(texto: string): boolean
	local q = string.lower(noctalia.string.trim(S.query or ""))
	if q == "" then
		return true
	end
	return string.find(string.lower(texto), q, 1, true) ~= nil
end

local function filtered(tab: string): { any }
	local salida: { any } = {}
	for _, item in ipairs(list(tab)) do
		local texto = tostring(item.name or item.repository or "")
		local estado = item.state
		-- El motor lo etiqueta el backend en cada recurso; los snapshots de
		-- un solo motor no traen `engine` y el filtro no los esconde.
		local motor = tostring(item.engine or "")
		local pasaMotor = S.engineFilter == "all" or motor == "" or motor == S.engineFilter
		-- El backend manda "exited" (no "stopped"): comparar contra la
		-- etiqueta de la UI dejaba el filtro "Parados" siempre vacío.
		local pasaFiltro
		if S.filter == "all" then
			pasaFiltro = true
		elseif S.filter == "stopped" then
			pasaFiltro = estado ~= nil and estado ~= "running"
		else
			pasaFiltro = estado == S.filter
		end
		if not pasaFiltro then
			pasaFiltro = estado == nil
		end
		if pasaFiltro and pasaMotor and matches(texto) then
			table.insert(salida, item)
		end
	end
	return salida
end

-- ── barra lateral ──────────────────────────────────────────────────────

local function sidebar(): any
	local hijos: { any } = {}
	for _, seccion in ipairs(SECTIONS) do
		local activa = S.section == seccion.value
		table.insert(hijos, ui.row({
			key = "nav-" .. seccion.value,
			height = 34,
			gap = 10,
			align = "stretch",
			paddingH = 8,
			radius = 8,
			fill = if activa then theme.alpha("primary_container", 0.35) else nil,
			onClick = function()
				if S.section == seccion.value then
					return
				end
				S.section = seccion.value
				S.page = 1
				S.confirm = nil
				S.anim.t = if prefs.animations() then 0 else 1
				render()
			end,
		}, {
			ui.glyph({ name = seccion.glyph, size = 16, color = if activa then theme.accent() else theme.dim() }),
			ui.label({
				text = T(seccion.key),
				fontSize = 12,
				fontWeight = if activa then "semibold" else "normal",
				color = if activa then theme.text() else theme.muted(),
			}),
		}))
	end
	-- OJO: NO poner `height = "fill"` acá. Igual que `width = "fill"` en la
	-- raíz, toma el alto de la SUPERFICIE (con el bleed de la sombra del
	-- marco) y la sidebar sobresale ~20 px por debajo del panel. Con
	-- `align = "stretch"` el row padre ya la estira al alto correcto.
	return ui.column({
		width = SIDEBAR_W,
		align = "stretch",
		gap = 2,
		padding = 8,
		radius = 10,
		border = theme.border(),
		borderWidth = 1,
	}, hijos)
end

-- ── cabecera ───────────────────────────────────────────────────────────

-- Motores que reporta el snapshot (el backend los detecta en paralelo).
local function enginesList(): { any }
	local engines = snap().engines
	return type(engines) == "table" and engines or {}
end

local function enginesDisponibles(): number
	local total = 0
	for _, item in ipairs(enginesList()) do
		if item.available ~= false then
			total += 1
		end
	end
	return total
end

-- Un chip por motor con su versión; tenue si el binario no está.
local function engineChips(): any
	local hijos: { any } = {}
	for _, item in ipairs(enginesList()) do
		local nombre = tostring(item.name or item.engine or "?")
		local version = tostring(item.version or "")
		local texto = if version ~= "" then nombre .. " " .. version else nombre
		table.insert(hijos, kit.chip(texto, if item.available ~= false then theme.ok() else theme.dim()))
	end
	if #hijos == 0 then
		return ui.box({ width = 0, height = 0, opacity = 0 })
	end
	return ui.row({ gap = 6, align = "center" }, hijos)
end

-- ¿El motor sigue disponible? El snapshot lo declara por recurso.
local function engineDisponible(nombre: string): boolean
	if nombre == "" then
		return false
	end
	for _, item in ipairs(enginesList()) do
		local n = tostring(item.name or item.engine or "")
		if n == nombre and item.available ~= false then
			return true
		end
	end
	return false
end

-- FV-04: si el motor filtrado deja de estar disponible, el filtro esconde
-- TODAS las filas y los botones para sacarlo desaparecen con él: la vista
-- queda vacía sin forma de recuperar. Se resetea a "all".
local function normalizarEngineFilter(): ()
	if S.engineFilter ~= "all" and not engineDisponible(S.engineFilter) then
		S.engineFilter = "all"
		S.page = 1
	end
end

local function topbar(): any
	local st = status()
	local acciones: { any } = {
		ui.button({
			glyph = "refresh",
			controlSize = "sm",
			variant = "ghost",
			tooltip = T("panel.refresh"),
			onClick = function()
				send({ action = "refresh" })
				send({ action = "stats" })
				send({ action = "disk" })
				send({ action = "events" })
			end,
		}),
		ui.button({
			glyph = "settings",
			controlSize = "sm",
			variant = "ghost",
			tooltip = T("panel.settings"),
			onClick = function()
				noctalia.openSettings()
			end,
		}),
	}
	-- El close lo pone el host y puede devolver nil si el shell lo oculta.
	if ui.closeAction ~= nil then
		local cerrar = ui.closeAction()
		if cerrar ~= nil then
			table.insert(acciones, cerrar)
		end
	end
	return ui.row({
		height = TOPBAR_H,
		gap = 10,
		paddingH = 16,
		align = "stretch",
	}, {
		ui.glyph({ name = "brand-docker", size = 20, color = theme.accent() }),
		ui.label({ text = T("desktop.title"), fontSize = 15, fontWeight = "bold" }),
		engineChips(),
		ui.label({
			text = if st.busy == true then T("panel.refreshing") else "",
			fontSize = 11,
			color = theme.warn(),
		}),
		ui.spacer({ flexGrow = 1 }),
		ui.row({ gap = 2, align = "center" }, acciones),
	})
end

-- Las filas del dashboard viven en `desk/rows.luau`: reciben este contexto y
-- devuelven las funciones armadas (sin estado propio).
local R = rows.build({
	T = T,
	theme = theme,
	ui = ui,
	kit = kit,
	layout = layout,
	state = state,
	SNAP_KEY = SNAP_KEY,
	INFO_KEY = INFO_KEY,
	enginesList = enginesList, enginesDisponibles = enginesDisponibles, engineChips = engineChips,
})
local topContainerRow, daemonInfo, eventRow = R.topContainerRow, R.daemonInfo, R.eventRow


-- Pestañas del detalle: las usan el módulo de la vista y el núcleo.
local DETAIL_TABS = { "summary", "ports", "mounts", "env", "logs", "top", "diff" }

-- Contexto que reciben los módulos de `desk/views/`: helpers del núcleo, estado
-- compartido y las claves de `noctalia.state`.
local C = {
	T = T, theme = theme, ui = ui, kit = kit, layout = layout, anim = anim, G = G,
	S = S, state = state, prefs = prefs, send = send, render = function(...) render(...) end,
	list = list, snap = snap, status = status, statsRows = statsRows, statsByName = statsByName,
	eventRows = eventRows, diskRows = diskRows, findContainer = findContainer,
	runningContainers = runningContainers, pageSizeFor = pageSizeFor, pageSize = pageSize,
	pageFooter = pageFooter, matches = matches, filtered = filtered,
	selectTarget = selectTarget, rowHeight = rowHeight, redact = redact,
	celda = celda, chip = chip, iconButton = iconButton, emptyState = emptyState,
	sectionTitle = sectionTitle, stateColor = stateColor, metricCard = metricCard,
	tableHeader = tableHeader, usageBar = usageBar, fechaLegible = fechaLegible,
	enginesList = enginesList, enginesDisponibles = enginesDisponibles, engineChips = engineChips,
	topContainerRow = topContainerRow, daemonInfo = daemonInfo, eventRow = eventRow,
	detailTabs = DETAIL_TABS,
	keys = {
		SNAP = SNAP_KEY, STATUS = STATUS_KEY, REQUEST = REQUEST_KEY, LOGS = LOGS_KEY,
		DETAIL = DETAIL_KEY, DISK = DISK_KEY, INFO = INFO_KEY, STATS = STATS_KEY,
		EVENTS = EVENTS_KEY, EXEC = EXEC_KEY, TOP = TOP_KEY, HISTORY = HISTORY_KEY,
		DIFF = DIFF_KEY, PORTS = PORTS_KEY, HUB = HUB_KEY, VOLINFO = VOLINFO_KEY,
		NETINFO = NETINFO_KEY, SCREEN = SCREEN_KEY, LOGSTREAM = LOGSTREAM_KEY,
		COMPOSEFILE = COMPOSEFILE_KEY,
	},
}

-- Dashboard: métricas, consumo y eventos, en `desk/views/dashboard.luau`.
local VDash = require("./desk/views/dashboard.luau").build(C)
local dashboardView = VDash.dashboardView

-- ── contenedores ───────────────────────────────────────────────────────

-- Contenedores: fila, barra de filtros y tabla, en `desk/views/containers.luau`.
local VCont = require("./desk/views/containers.luau").build(C)
local containerRow = VCont.containerRow
local containersToolbar = VCont.containersToolbar
local containersView = VCont.containersView

-- ── imágenes ───────────────────────────────────────────────────────────

-- Imágenes: fila y tabla, en `desk/views/images.luau`.
local VImg = require("./desk/views/images.luau").build(C)
local imageRow = VImg.imageRow
local imagesView = VImg.imagesView

-- ── volúmenes y redes ──────────────────────────────────────────────────

-- Movido a `desk/views/resources.luau`.
local VRes = require("./desk/views/resources.luau").build(C)
local resourceRow = VRes.resourceRow
local resourcesView = VRes.resourcesView


-- ── compose ────────────────────────────────────────────────────────────

-- Movido a `desk/views/compose.luau`.
local VComp = require("./desk/views/compose.luau").build(C)
local projectRow = VComp.projectRow
local composeView = VComp.composeView

-- Crear un volumen o una red nueva. El formulario va inline (y no con
-- `formView`) porque `formView` se declara más abajo en el archivo y Luau
-- no resuelve la referencia adelantada.
-- Movido a `desk/views/forms.luau`.
local VForms = require("./desk/views/forms.luau").build(C)
local createView = VForms.createView
local formView = VForms.formView
local renameView = VForms.renameView
local commitView = VForms.commitView
local copyView = VForms.copyView
local tagView = VForms.tagView
local runView = VForms.runView
local volBackupView = VForms.volBackupView


-- ── el YAML del stack ──────────────────────────────────────────────────

-- `docker compose` no tiene un verbo que imprima el archivo, así que el CLI
-- (`b3l0w-docker compose-file`) resuelve la ruta con `compose ls` y lo lee.

-- ── terminal ───────────────────────────────────────────────────────────

-- La terminal ejecuta el comando del campo: la declara antes de la vista
-- (un `local function` usado antes de declararse es un global nil).
-- Movido a `desk/views/terminal.luau`.
local VTerm = require("./desk/views/terminal.luau").build(C)
local ejecutarExec = VTerm.ejecutarExec
local terminalView = VTerm.terminalView


-- ── build ──────────────────────────────────────────────────────────────

-- Movido a `desk/views/build.luau`.
local VBuild = require("./desk/views/build.luau").build(C)
local buildView = VBuild.buildView

-- ── disco ──────────────────────────────────────────────────────────────

-- Movido a `desk/views/tables.luau`.
local VTabl = require("./desk/views/tables.luau").build(C)
local diskView = VTabl.diskView
local eventsView = VTabl.eventsView

-- ── eventos ────────────────────────────────────────────────────────────

-- Los paneles de Noctalia NO scrollean con la rueda de forma confiable
-- (el árbol crece y el host recorta, ignorando el `height` del scroll), así
-- que las listas largas se paginan: es la única forma de llegar al final.

-- ── detalle (inspect) ──────────────────────────────────────────────────

-- Movido a `desk/views/detail.luau`.
-- Paneles auxiliares (compose file, inspect y hub) en `desk/views/panes.luau`.
local VPanes = require("./desk/views/panes.luau").build(C)
local composefileView = VPanes.composefileView
local hubRows = VPanes.hubRows
local hubView = VPanes.hubView
local inspectView = VPanes.inspectView

local VDetail = require("./desk/views/detail.luau").build(C)
local detailView = VDetail.detailView

-- ── formularios ────────────────────────────────────────────────────────

-- Los campos escriben en `S.form[clave]`: el valor vive en el estado del
-- panel, no en la tabla de campos (que se reconstruye en cada render).






-- ── render ─────────────────────────────────────────────────────────────

-- ── respaldo de volumen y detalle de recurso ───────────────────────────

-- Respaldo de un volumen: el nombre viene de la fila y la ruta la elige el
-- usuario (por defecto ~/Documents/backups/<volumen>.tar.gz).

-- ── búsqueda en Docker Hub ──────────────────────────────────────────────

-- Los resultados de `docker search` vienen como tabla de texto alineada
-- (NAME / DESCRIPTION / STARS / OFFICIAL). Se parte por columnas fijas:
-- parsear por espacios rompe con las descripciones.


-- Detalle de un volumen o una red: las líneas que devuelve docker. El JSON
-- crudo es ilegible en un panel, así que el service publica líneas.

local function contentView(): any
	if S.section == "containers" then
		return containersView()
	elseif S.section == "images" then
		return imagesView()
	elseif S.section == "volumes" then
		return resourcesView("volumes")
	elseif S.section == "networks" then
		return resourcesView("networks")
	elseif S.section == "compose" then
		return composeView()
	elseif S.section == "terminal" then
		return terminalView()
	elseif S.section == "build" then
		return buildView()
	elseif S.section == "composefile" then
		return composefileView()
	elseif S.section == "disk" then
		return diskView()
	elseif S.section == "events" then
		return eventsView()
	elseif S.section == "rename" then
		return renameView()
	elseif S.section == "commit" then
		return commitView()
	elseif S.section == "copy" then
		return copyView()
	elseif S.section == "tag" then
		return tagView()
	elseif S.section == "run" then
		return runView()
	elseif S.section == "create" then
		return createView()
	elseif S.section == "volbackup" then
		return volBackupView()
	elseif S.section == "inspect" then
		return inspectView()
	elseif S.section == "hub" then
		return hubView()
	elseif S.section == "detail" then
		-- `detailView` existía pero NADIE la llamaba: los botones del
		-- contenedor seteaban S.target y S.detailTab, pero no cambiaban de
		-- sección, así que el detalle no se abría nunca.
		return detailView()
	end
	return dashboardView()
end

render = function(): ()
	if S.open ~= true then
		return
	end
	-- FV-04: el filtro por motor se normaliza antes de filtrar.
	normalizarEngineFilter()
	-- El monitor real manda: alto/ancho salen de `noctalia.outputs()` en
	-- cada render (puede cambiar de pantalla o de resolución en runtime).
	medir()
	local st = status()
	local cuerpo: any
	if st.error ~= nil and st.error ~= "" then
		cuerpo = ui.column({ height = G.CONTENT_H, gap = 10, padding = CONTENT_PAD, align = "stretch" }, {
			kit.errorState(tostring(st.error), function()
				send({ action = "refresh" })
			end),
			contentView(),
		})
	elseif type(snap().containers) ~= "table" then
		-- El service todavía no publicó el snapshot: sin esto el panel
		-- mostraba ceros como si no hubiera contenedores.
		cuerpo = ui.column({ height = G.CONTENT_H, padding = CONTENT_PAD, align = "stretch" }, {
			kit.loadingState(T("panel.loading")),
		})
	else
		cuerpo = contentView()
	end
	-- El alto lo pone el host (`height = "fill"` en el manifest) y los scrolls
	-- de adentro crecen con `flexGrow`. El ANCHO no se declara: `width = "fill"`
	-- toma el ancho de la SUPERFICIE (que incluye el bleed de la sombra del
	-- panel flotante, ~27 px), así que el topbar y las cards se salían del
	-- fondo. Heredando el ancho del panel quedan adentro.
	-- El fondo lo pone la config del usuario: acá NO se pinta uno propio.
	panel.render(ui.column({
		height = G.PANEL_H,
		gap = 0,
		align = "stretch",
	}, {
		topbar(),
		-- El alto va explícito: con `flexGrow` la fila se quedaba en su
		-- contenido y el panel dejaba media pantalla muerta abajo.
		ui.row({ height = G.CONTENT_H + BODY_PAD * 2, align = "stretch", gap = 8, padding = BODY_PAD }, {
			sidebar(),
			-- La columna de contenido también lleva alto: el root de cada
			-- vista lo declara y el scroll recibe su viewport numérico.
			ui.column({ height = G.CONTENT_H, flexGrow = 1, align = "stretch" }, { cuerpo }),
		}),
	}))
end

-- TF-04: los watchers se suscriben al ABRIR, no al cargar el módulo.
-- No hay `unwatch` en el host: el objetivo es que una segunda instancia
-- del entry no duplique renders ni pinte sobre una superficie cerrada.
local SUSCRITO = false
-- Al suscribir, el host entrega el valor actual de cada clave: sin esta
-- compuerta, abrir el panel pintaba 13 veces seguidas (una por clave).
local ABIERTO = false

local function refrescar(): ()
	if ABIERTO then
		render()
	end
end

local function suscribir(): ()
	if SUSCRITO then
		return
	end
	SUSCRITO = true
	state.watch(SNAP_KEY, function(_value: any)
		refrescar()
	end)

	state.watch(STATUS_KEY, function(_value: any)
		refrescar()
	end)

	state.watch(DETAIL_KEY, function(_value: any)
		refrescar()
	end)

	state.watch(LOGS_KEY, function(_value: any)
		refrescar()
	end)

	state.watch(DISK_KEY, function(_value: any)
		refrescar()
	end)

	state.watch(INFO_KEY, function(_value: any)
		refrescar()
	end)

	state.watch(STATS_KEY, function(_value: any)
		refrescar()
	end)

	state.watch(EVENTS_KEY, function(_value: any)
		refrescar()
	end)

	state.watch(EXEC_KEY, function(_value: any)
		refrescar()
	end)

	state.watch(PORTS_KEY, function(_value: any)
		refrescar()
	end)

	state.watch(HUB_KEY, function(_value: any)
		refrescar()
	end)

	state.watch(VOLINFO_KEY, function(_value: any)
		refrescar()
	end)

	state.watch(NETINFO_KEY, function(_value: any)
		refrescar()
	end)

	-- FA-12: el reveal de los secretos es compartido con el panel compacto.
	state.watch(redact.REVEAL_KEY, function(value: any)
		redact.sync(value)
		refrescar()
	end)

	-- Navegación desde el service: `{"action":"view","tab":"volumes"}`
	-- abre el desktop en esa sección. Sin esto el panel sólo se movía con
	-- clics.
	state.watch(SCREEN_KEY, function(value: any)
		if type(value) ~= "table" or value.tab == nil then
			return
		end
		local tab = tostring(value.tab)
		S.section = tab
		if value.id ~= nil then
			selectTarget(tostring(value.id))
		end
		if value.detTab ~= nil then
			S.detailTab = tostring(value.detTab)
		end
		-- Vistas que necesitan contexto: el detalle de un volumen/red y el
		-- formulario de respaldo. Así el service (o el panel compacto) puede
		-- abrirlas ya cargadas en vez de obligar a un clic.
		if tab == "inspect" and value.name ~= nil then
			S.inspectKind = if value.kind ~= nil then tostring(value.kind) else "volumes"
			S.inspectName = tostring(value.name)
		end
		if tab == "volbackup" and value.name ~= nil then
			S.form.volBackupName = tostring(value.name)
			S.form.volBackupPath = "~/Documents/backups/" .. tostring(value.name) .. ".tar.gz"
		end
		refrescar()
	end)
end

-- ── hooks ──────────────────────────────────────────────────────────────

function D.open(_context: any): ()
	S.open = true
	state.store(SNAP_KEY, noctalia.state.get(SNAP_KEY))
	state.store(STATUS_KEY, noctalia.state.get(STATUS_KEY))
	state.store(LOGS_KEY, noctalia.state.get(LOGS_KEY))
	state.store(DETAIL_KEY, noctalia.state.get(DETAIL_KEY))
	state.store(DISK_KEY, noctalia.state.get(DISK_KEY))
	state.store(INFO_KEY, noctalia.state.get(INFO_KEY))
	state.store(STATS_KEY, noctalia.state.get(STATS_KEY))
	state.store(EVENTS_KEY, noctalia.state.get(EVENTS_KEY))
	state.store(EXEC_KEY, noctalia.state.get(EXEC_KEY))
	S.anim.t = if prefs.animations() then 0 else 1
	panel.setNeedsFrameTick(true)
	panel.setWantsSecondTicks(true)
	-- FV-06: el reloj arranca en "ahora": `D.open` ya pide stats y
	-- events, y sin esto el primer tick los vuelve a pedir.
	local ahora = noctalia.nowMs()
	S.lastStats = ahora
	S.lastEvents = ahora
	send({ action = "stats" })
	send({ action = "events" })
	send({ action = "disk" })
	-- La info del daemon (bloque Engine): se pide al abrir porque la caché
	-- de state puede arrancar vacía y el service no la carga solo.
	send({ action = "info" })
	-- TF-04: los watchers se suscriben acá y no al cargar el módulo. Van
	-- ANTES del primer render: al suscribir, el host entrega el valor
	-- actual de cada clave y eso pintaba 13 veces seguidas.
	suscribir()
	render()
	ABIERTO = true
end

function D.close(): ()
	S.open = false
	S.target = nil
	S.confirm = nil
	-- FV-04: el filtro por motor sobrevive al cierre y deja la vista
	-- vacia si ese motor ya no esta.
	S.engineFilter = "all"
	-- FV-06: los ticks siguen vivos con el panel cerrado y el plugin
	-- sigue pidiendo stats cada 8 s.
	panel.setWantsSecondTicks(false)
	panel.setNeedsFrameTick(false)
end

function D.frameTick(delta: any): ()
	if S.anim.t >= 1 or not prefs.animations() then
		return
	end
	S.anim.t = math.min(1, S.anim.t + (tonumber(delta) or 16) / 220)
	render()
end

-- El service refresca el snapshot solo; las métricas y los eventos los pide
-- este panel (tardan: stats ~1 s, events ~2 s).
function D.update(): ()
	-- FV-06: con el panel cerrado no se pide nada al service.
	if not S.open then
		return
	end
	local ahora = noctalia.nowMs()
	if ahora - S.lastStats > 8000 then
		S.lastStats = ahora
		send({ action = "stats" })
	end
	if ahora - S.lastEvents > 60000 then
		S.lastEvents = ahora
		send({ action = "events" })
	end
end

-- El panel se puede abrir en una sección concreta: el IPC permite mandar
-- `{"section":"containers","id":"<id>"}` (lo usa el panel compacto).
function D.ipc(event: string, payload: any): ()
	if event ~= "section" then
		return
	end
	-- El payload llega como texto (así lo manda el host): se decodifica.
	local data: any = payload
	if type(payload) == "string" and payload ~= "" then
		-- TF-03: un parser real tira error ante JSON roto: el error
		-- no puede escapar del handler de IPC.
		local ok, decodificado = pcall(noctalia.json.decode, payload)
		data = if ok then decodificado else nil
	end
	if type(data) ~= "table" then
		return
	end
	-- TF-05: el payload puede abrir una pestana puntual del detalle.
	local pestana = tostring(data.detTab or data.tab or "")
	for _, tab in ipairs(DETAIL_TABS) do
		if tab == pestana then
			S.detailTab = tab
		end
	end
	local seccion = tostring(data.section or "")
	for _, item in ipairs(SECTIONS) do
		if item.value == seccion then
			S.section = seccion
		end
	end
	-- "detail" no está en la barra lateral, pero el compacto lo abre por IPC.
	if seccion == "detail" then
		S.section = seccion
	end
	if type(data.id) == "string" and data.id ~= "" then
		selectTarget(data.id)
		send({ action = "detail", id = data.id })
	end
	S.page = 1
	render()
end

-- FA-16: el host llama a `onConfigChanged` cuando cambia un ajuste. Sin
-- esto el panel sigue mostrando la densidad (o el alto de fila) anterior
-- hasta el próximo refresco del service.
function D.configChanged(): ()
	if not S.open then
		return
	end
	render()
end

function D.key(chord: string, pressed: boolean): ()
	if not pressed then
		return
	end
	local indice = 1
	for i, seccion in ipairs(SECTIONS) do
		if seccion.value == S.section then
			indice = i
		end
	end
	if chord == "Right" then
		S.section = SECTIONS[(indice % #SECTIONS) + 1].value
		S.page = 1
		S.anim.t = if prefs.animations() then 0 else 1
		render()
	elseif chord == "Left" then
		S.section = SECTIONS[((indice - 2) % #SECTIONS) + 1].value
		S.page = 1
		S.anim.t = if prefs.animations() then 0 else 1
		render()
	elseif chord == "Prior" or chord == "Next" then
		-- FV-05: el total sale de la fuente real de cada seccion: los
		-- eventos viven en EVENTS_KEY y los proyectos en el snapshot
		-- (`filtered("compose")` leia una lista que no existe).
		local total: number
		if S.section == "events" then
			total = #eventRows()
		elseif S.section == "compose" then
			total = #list("projects")
		else
			total = #filtered(S.section)
		end
		-- Cada vista tiene su alto de fila: Events mide 24 px y Build 50.
		-- Paginar con el alto de contenedor salteaba páginas enteras.
		local altoFila = if S.section == "events" then 24 elseif S.section == "build" then 50 else rowHeight()
		local pages = math.max(1, math.ceil(total / pageSizeFor(altoFila)))
		if chord == "Next" then
			S.page = math.min(pages, S.page + 1)
		else
			S.page = math.max(1, S.page - 1)
		end
		render()
	end
end


return D