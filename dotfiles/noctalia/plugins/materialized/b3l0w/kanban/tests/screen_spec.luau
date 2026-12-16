-- Pantalla completa contra un host stub: raíz sin medidas, 6 tabs, modo,
-- labels, pantallas repos/create, teclado, wrappers y una sola animación.

local screen = mod_screen

local passed, failed = 0, 0

local function check(label: string, ok: boolean, detail: any)
	if ok then
		passed += 1
		print("ok   " .. label)
	else
		failed += 1
		print("FAIL " .. label .. (detail ~= nil and ("  -> " .. tostring(detail)) or ""))
	end
end

local function zones()
	local out = {}
	walk(captured.tree, function(node)
		if type(node.props.key) == "string" and string.sub(node.props.key, 1, 5) == "zone-" then
			out[#out + 1] = node
		end
	end)
	return out
end

local function clickKey(key: string): boolean
	local node = find_key(captured.tree, key)
	if node == nil or node.props.onClick == nil then
		return false
	end
	node.props.onClick()
	return true
end

local function countKeys(prefix: string): number
	local total = 0
	walk(captured.tree, function(node)
		if type(node.props.key) == "string" and string.sub(node.props.key, 1, #prefix) == prefix then
			total += 1
		end
	end)
	return total
end

values["b3l0w_kanban_status"] = { repo = "Below-Z3R0/b3l0w", login = "Below-Z3R0", source = "issues", unread = 2, cards = 1, auth = "ok" }
values["b3l0w_kanban_board"] = {
	columns = {
		{
			id = "open", name = "Open", state = "open",
			cards = { { id = 1, number = 1, title = "uno", labels = { { name = "feat", color = "00ff00" } } } },
		},
		{ id = "closed", name = "Closed", state = "closed", cards = {} },
	},
	total = 1,
}
values["b3l0w_kanban_meta"] = { viewer = { login = "Below-Z3R0", name = "Below" }, repos = {}, projects = {} }
values["b3l0w_kanban_feed"] = {
	notifications = { { id = "1", title = "hola", unread = true, reason = "mention" } },
	prs = {}, issues = {}, runs = {}, events = {}, releases = {},
}

screen.open(nil, "compact")

check("raíz: es una column", captured.tree.__name == "column", captured.tree.__name)
check("raíz: sin padding y gap 8", captured.tree.props.padding == nil and captured.tree.props.gap == 8, captured.tree.props.gap)
check("raíz: sin width", captured.tree.props.width == nil, captured.tree.props.width)
check("raíz: sin height", captured.tree.props.height == nil, captured.tree.props.height)
check("raíz: sin fill", captured.tree.props.fill == nil, captured.tree.props.fill)

local textos = collect_texts(captured.tree)
check("tablero: cabecera", string.find(textos, "panel.title", 1, true) ~= nil and find_key(captured.tree, "kanban-search") ~= nil)
check("tablero: tarjeta y columna", string.find(textos, "uno", 1, true) ~= nil and string.find(textos, "board.open", 1, true) ~= nil)
check("tablero: 2 columnas", #zones() == 2, #zones())
check("tablero: columnas de compacto", zones()[1].props.width == 426, zones()[1].props.width)
check("tablero: alto fijo del cuerpo", zones()[1].props.height ~= nil and zones()[1].props.height < 640, zones()[1].props.height)
check("tablero: scroll por columna", find_key(captured.tree, "col-open").props.height ~= nil)
check("tablero: dropZone acepta card", zones()[1].props.accepts[1] == "card")
check("tablero: la tarjeta arrastra", find_key(captured.tree, "drag-1").props.dragType == "card" and find_key(captured.tree, "drag-1").props.payload == "1")
check("tablero: select de respaldo", find_key(captured.tree, "move-1") ~= nil)
check("footer: singular con 1 tarjeta", string.find(collect_texts(captured.tree), "footer.cards_one", 1, true) ~= nil
	and string.find(collect_texts(captured.tree), "footer.gh_ok", 1, true) ~= nil)
local boardFixture = values["b3l0w_kanban_board"]
boardFixture.total = 2
fire("b3l0w_kanban_board", boardFixture)
check("footer: plural con 2 tarjetas", string.find(collect_texts(captured.tree), "footer.cards", 1, true) ~= nil)
boardFixture.total = 1
fire("b3l0w_kanban_board", boardFixture)

-- P3: el hover respeta appearance_hover_effect (none/background/border).
CONFIG.appearance_hover_effect = "none"
local noneBorder = mod_tokens.cardBorder(true, false)
check("hover:none no cambia el borde", noneBorder ~= "primary", noneBorder)
check("hover:none no cambia el fill", mod_tokens.hoverFill(true, false) == mod_tokens.cardFill(),
	mod_tokens.hoverFill(true, false))
CONFIG.appearance_hover_effect = "background"
check("hover:background sube el fill",
	mod_tokens.hoverFill(true, false) == "surface_container_high", mod_tokens.hoverFill(true, false))
check("hover:background no cambia el borde",
	mod_tokens.cardBorder(true, false) ~= "primary", mod_tokens.cardBorder(true, false))
CONFIG.appearance_hover_effect = "border"
check("hover:border pinta el borde", mod_tokens.cardBorder(true, false) == "primary",
	mod_tokens.cardBorder(true, false))
check("hover:border no cambia el fill",
	mod_tokens.hoverFill(true, false) == mod_tokens.cardFill(), mod_tokens.hoverFill(true, false))
CONFIG.appearance_hover_effect = nil

screen.open(nil, "float")
check("flotante: columnas de 1300", zones()[1].props.width == 636, zones()[1].props.width)
check("flotante: tabs con texto", find_text(captured.tree, "panel.board") ~= nil)
screen.open(nil, nil)
check("open sin modo conserva el flotante", zones()[1].props.width == 636, zones()[1].props.width)
screen.open(nil, "compact")
check("compacto vuelve a 880", zones()[1].props.width == 426, zones()[1].props.width)
check("compacto: tabs sólo glifo", find_text(captured.tree, "panel.board") == nil)

check("overview: se abre", clickKey("tab-overview") and string.find(collect_texts(captured.tree), "panel.contributions", 1, true) ~= nil)
-- P4: los tres layouts del overview.
CONFIG.overview_stats_layout = "grid"
fire("b3l0w_kanban_meta", values["b3l0w_kanban_meta"])
check("overview:P4 grid", find_key(captured.tree, "overview-stats-grid") ~= nil)
CONFIG.overview_stats_layout = "compact"
fire("b3l0w_kanban_meta", values["b3l0w_kanban_meta"])
check("overview:P4 compact", find_key(captured.tree, "overview-stats-compact") ~= nil)
CONFIG.overview_stats_layout = nil
fire("b3l0w_kanban_meta", values["b3l0w_kanban_meta"])
check("overview:P4 default columns4", find_key(captured.tree, "overview-stats-row") ~= nil)
check("overview: heatmap sin datos avisa", string.find(collect_texts(captured.tree), "status.preparing_calendar", 1, true) ~= nil)
check("notificaciones: se abre", clickKey("tab-notifications") and find_key(captured.tree, "mark-all") ~= nil)
check("notificaciones: fila visible", string.find(collect_texts(captured.tree), "hola", 1, true) ~= nil)
check("notificaciones: segmented ghost, no primary", find_key(captured.tree, "notif-filter-unread").props.variant == "ghost" and find_key(captured.tree, "notif-filter-unread").props.selected == true)
check("actividad: se abre", clickKey("tab-activity") and string.find(collect_texts(captured.tree), "panel.pull_requests", 1, true) ~= nil)
check("feed: se abre", clickKey("tab-following") and find_key(captured.tree, "feed-filter-all") ~= nil)
-- P1/P2: alto máximo de la tarjeta y spacing entre eventos del feed.
local function countEventRows(): number
	local n = 0
	walk(captured.tree, function(node)
		local key = node.props.key
		if type(key) == "string" and string.sub(key, 1, 6) == "event-" then
			n += 1
		end
	end)
	return n
end
local feedEvents = {}
for i = 1, 10 do
	feedEvents[i] = { id = tostring(i), type = "WatchEvent", actor = "ana", repo = "o/r", createdAt = "2026-12-01T00:00:00Z" }
end
values["b3l0w_kanban_feed"].events = feedEvents
CONFIG.following_card_max_height = 140
CONFIG.following_event_spacing = 5
fire("b3l0w_kanban_feed", values["b3l0w_kanban_feed"])
check("feed:P1 maxHeight 140 deja 3 eventos", countEventRows() == 3, countEventRows())
check("feed:P2 spacing 5 en el scroll", find_key(captured.tree, "dash-scroll").props.gap == 5,
	find_key(captured.tree, "dash-scroll").props.gap)
CONFIG.following_card_max_height = 500
CONFIG.following_event_spacing = 12
fire("b3l0w_kanban_feed", values["b3l0w_kanban_feed"])
check("feed:P1 maxHeight 500 sube la página", countEventRows() > 3, countEventRows())
check("feed:P2 spacing 12 en el scroll", find_key(captured.tree, "dash-scroll").props.gap == 12,
	find_key(captured.tree, "dash-scroll").props.gap)
CONFIG.following_card_max_height = nil
CONFIG.following_event_spacing = nil
values["b3l0w_kanban_feed"].events = {}
fire("b3l0w_kanban_feed", values["b3l0w_kanban_feed"])
check("repositorios: se abre", clickKey("tab-repositories") and string.find(collect_texts(captured.tree), "panel.repos_hint", 1, true) ~= nil)
check("tablero: vuelve", clickKey("tab-board") and find_key(captured.tree, "kanban-search") ~= nil)

local labelSelect = find_key(captured.tree, "kanban-label")
check("filtros: select de label presente", labelSelect ~= nil)
labelSelect.props.onChange(1)
check("tablero: un label que sí existe se conserva", find_key(captured.tree, "kanban-label").props.selectedIndex == 1, find_key(captured.tree, "kanban-label").props.selectedIndex)
values["b3l0w_kanban_board"] = {
	columns = {
		{ id = "open", name = "Open", state = "open", cards = { { id = 2, number = 2, title = "dos", labels = { { name = "bug", color = "ff0000" } } } } },
	},
	total = 1,
}
fire("b3l0w_kanban_board", values["b3l0w_kanban_board"])
check("tablero: un label que ya no existe se resetea a 'all'", find_key(captured.tree, "kanban-label").props.selectedIndex == 0, find_key(captured.tree, "kanban-label").props.selectedIndex)

-- ── F1: listas largas paginadas, sin empujar el pie ─────────────────
local many = {}
for index = 1, 30 do
	many[index] = { id = tostring(index), title = "n" .. index, unread = true, reason = "mention" }
end
values["b3l0w_kanban_feed"].notifications = many
fire("b3l0w_kanban_feed", values["b3l0w_kanban_feed"])
clickKey("tab-notifications")
check("F1: 30 notificaciones se paginan", find_key(captured.tree, "list-next") ~= nil and countKeys("notif-") < 30, countKeys("notif-"))
clickKey("tab-board")
local manyCards = {}
for index = 1, 30 do
	manyCards[index] = { id = 100 + index, number = index, title = "card " .. index }
end
values["b3l0w_kanban_board"] = {
	columns = { { id = "open", name = "Open", state = "open", cards = manyCards } },
	total = 30,
}
fire("b3l0w_kanban_board", values["b3l0w_kanban_board"])
check("F1: la columna corta por alto y avisa", string.find(collect_texts(captured.tree), "board.more", 1, true) ~= nil and countKeys("card-") < 30, countKeys("card-"))

-- ── pantallas repos y create (F5) ───────────────────────────────────
check("repos: el botón de repo abre el picker", clickKey("header-repo") and find_key(captured.tree, "repo-scroll") ~= nil)
check("repos: búsqueda y fuentes", find_key(captured.tree, "repo-search") ~= nil and string.find(collect_texts(captured.tree), "panel.source_issues", 1, true) ~= nil)
check("repos: estado vacío visible", string.find(collect_texts(captured.tree), "status.no_repo", 1, true) ~= nil)
check("repos: volver al tablero", clickKey("tab-board") and find_key(captured.tree, "kanban-search") ~= nil)
check("create: el toolbar abre el formulario", clickKey("kanban-create") and find_key(captured.tree, "create-title") ~= nil)
check("create: submit deshabilitado sin título", find_key(captured.tree, "create-submit").props.enabled == false)
find_key(captured.tree, "create-title").props.onChange("nuevo")
check("create: submit habilitado con título", find_key(captured.tree, "create-submit").props.enabled == true)
clickKey("create-submit")
check("create: publica la acción", type(values["b3l0w_kanban_request"]) == "table" and values["b3l0w_kanban_request"].action == "create")
clickKey("tab-board")

-- ── teclado y paginación de columnas ────────────────────────────────
screen.key("Right", true)
check("teclado: Right cambia de tab", string.find(collect_texts(captured.tree), "panel.contributions", 1, true) ~= nil)
screen.key("Left", true)
check("teclado: Left vuelve al tablero", find_key(captured.tree, "kanban-search") ~= nil)

local columns5 = {}
for index = 1, 5 do
	columns5[index] = { id = "c" .. index, name = "Col" .. index, state = "open", cards = {} }
end
values["b3l0w_kanban_board"] = { columns = columns5, total = 0 }
fire("b3l0w_kanban_board", values["b3l0w_kanban_board"])
check("paginación: entran 3 de 5", #zones() == 3, #zones())
check("paginación: pager visible", find_key(captured.tree, "pager-next") ~= nil)
clickKey("pager-next")
check("paginación: página 2 muestra las últimas", zones()[1].props.key == "zone-c4" and #zones() == 2, zones()[1].props.key)
screen.key("Prior", true)
check("paginación: Prior vuelve a la página 1", zones()[1].props.key == "zone-c1", zones()[1].props.key)

-- ── F7: el pitch medido decide cuántas filas entran ─────────────────
-- El host dibuja 66 px por fila (tarjeta 58 + gap 8). Con la estimación
-- anterior (63 px) el flotante metía una fila de más y la última se
-- superponía con el pie.
local function countNotifRows(): number
	local total = 0
	walk(captured.tree, function(node)
		local key = node.props.key
		if type(key) == "string" and string.sub(key, 1, 6) == "notif-" and string.sub(key, 1, 13) ~= "notif-filter-" then
			total += 1
		end
	end)
	return total
end

local diez = {}
for index = 1, 10 do
	diez[index] = { id = tostring(index), title = "n" .. index, unread = true, reason = "mention" }
end
values["b3l0w_kanban_feed"].notifications = diez
fire("b3l0w_kanban_feed", values["b3l0w_kanban_feed"])
screen.open(nil, "float")
clickKey("tab-notifications")
check("F7: el pitch medido de la fila son 66 px", mod_tokens.listPitch() == 66, mod_tokens.listPitch())
check("F7: el flotante renderiza 9 de 10 filas", countNotifRows() == 9, countNotifRows())
check("F7: la fila 10 no está en la página 1", find_key(captured.tree, "notif-10") == nil)
check("F7: el pager ofrece la página 2", find_key(captured.tree, "list-next") ~= nil)
clickKey("list-next")
check("F7: la página 2 trae la fila 10", find_key(captured.tree, "notif-10") ~= nil and countNotifRows() == 1, countNotifRows())
screen.open(nil, "compact")
clickKey("tab-notifications")
check("F7: el compacto sigue con 6 filas", countNotifRows() == 6, countNotifRows())
check("F7: el compacto también pagina", find_key(captured.tree, "notif-10") == nil and find_key(captured.tree, "list-next") ~= nil)

-- ── animaciones: una sola fuente (F2) ──────────────────────────────
-- F4: `animations` es el canónico; `appearance_animations` (borrado del
-- manifiesto) queda como fallback para las configs viejas.
CONFIG.appearance_animations = false
CONFIG.animations = true
check("F4: animations (canónico) manda", mod_prefs.animations() == true)
CONFIG.animations = nil
CONFIG.appearance_animations = false
check("F4: sin el canónico cae al ajuste viejo", mod_prefs.animations() == false)
CONFIG.appearance_animations = true
CONFIG.animations = false
check("F4: animations=false gana sobre el ajuste viejo", mod_prefs.animations() == false)

CONFIG.appearance_animations = false
CONFIG.animations = false
values["b3l0w_kanban_feed"].prs = {
	{ number = 9, title = "pr", state = "open", scope = "created", url = "https://x" },
}
fire("b3l0w_kanban_feed", values["b3l0w_kanban_feed"])
screen.open(nil, "compact")
clickKey("tab-activity")
clickKey("activity-tab-prs")
local activityRow = nil
walk(captured.tree, function(node)
	if type(node.props.key) == "string" and string.sub(node.props.key, 1, 9) == "activity-" and string.sub(node.props.key, 1, 13) ~= "activity-tab-" and string.sub(node.props.key, 1, 16) ~= "activity-filter-" then
		activityRow = node
	end
end)
check("F2: con animations=false la fila no queda translúcida", activityRow ~= nil and activityRow.props.opacity == 1, activityRow ~= nil and activityRow.props.opacity or "sin fila")

-- ── F4: refresh de notificaciones al abrir ──────────────────────────
-- `notification_refresh_on_open` publica la acción nueva al abrir el panel.
screen.open(nil, "compact")
check("F4: al abrir se pide el refresh de notificaciones",
	values["b3l0w_kanban_request"] ~= nil
		and values["b3l0w_kanban_request"].action == "refresh_notifications",
	values["b3l0w_kanban_request"] and values["b3l0w_kanban_request"].action)
CONFIG.notification_refresh_on_open = false
screen.open(nil, "compact")
check("F4: con el setting apagado no se pide el refresh",
	values["b3l0w_kanban_request"] == nil
		or values["b3l0w_kanban_request"].action ~= "refresh_notifications",
	values["b3l0w_kanban_request"] and values["b3l0w_kanban_request"].action)
CONFIG.notification_refresh_on_open = nil

-- ── F4: chips de repos gated por los settings ───────────────────────
-- El JSON de repos ahora trae lenguaje y stats: la vista los dibuja
-- sólo si el setting lo pide.
values["b3l0w_kanban_meta"] = {
	viewer = { login = "Below-Z3R0", name = "Below" },
	repos = {
		{
			nameWithOwner = "Below-Z3R0/kanban",
			primaryLanguage = { name = "Luau" },
			stargazerCount = 12,
			forkCount = 3,
			updatedAt = "2026-01-01T00:00:00Z",
		},
	},
	projects = {},
}
fire("b3l0w_kanban_meta", values["b3l0w_kanban_meta"])
clickKey("tab-repositories")
local textos_repo = collect_texts(captured.tree)
check("F4: el chip de lenguaje se dibuja con el dato",
	string.find(textos_repo, "Luau", 1, true) ~= nil, textos_repo)
check("F4: el chip de stars se dibuja con el dato",
	string.find(textos_repo, "★ 12", 1, true) ~= nil, textos_repo)
check("F4: el chip de forks se dibuja con el dato",
	string.find(textos_repo, "⑂ 3", 1, true) ~= nil, textos_repo)

CONFIG.repositories_show_language = false
fire("b3l0w_kanban_meta", values["b3l0w_kanban_meta"])
clickKey("tab-repositories")
textos_repo = collect_texts(captured.tree)
check("F4: sin language no se dibuja el chip de lenguaje",
	string.find(textos_repo, "Luau", 1, true) == nil, textos_repo)
check("F4: sin language los stats siguen",
	string.find(textos_repo, "★ 12", 1, true) ~= nil, textos_repo)

CONFIG.repositories_show_stats = false
fire("b3l0w_kanban_meta", values["b3l0w_kanban_meta"])
clickKey("tab-repositories")
textos_repo = collect_texts(captured.tree)
check("F4: sin stats no se dibujan los chips de stats",
	string.find(textos_repo, "★ 12", 1, true) == nil
		and string.find(textos_repo, "⑂ 3", 1, true) == nil, textos_repo)
CONFIG.repositories_show_language = nil
CONFIG.repositories_show_stats = nil

-- ── F8: panel de ajustes (fase 5b1) ───────────────────────────────────
-- El gear abre el panel: 11 secciones, los 88 ajustes del esquema (los
-- visibles según `visible_when`), controles por tipo, reset por clave,
-- reset de todo con confirmación y el botón de los ajustes del host.

local function countPrefix(prefix: string): number
	local total = 0
	walk(captured.tree, function(node)
		local key = node.props.key
		if type(key) == "string" and string.sub(key, 1, #prefix) == prefix then
			total += 1
		end
	end)
	return total
end

-- La lista se pagina al viewport (F1: el host no recorta un scroll): el
-- pager recorre las 11 secciones y los 83 ajustes visibles.
-- El panel de ajustes pagina la lista (F1): estos helpers recorren las
-- páginas. `goFirstPage` deja el panel en la primera porque el recorrido
-- anterior pudo dejarlo en la última.
local function goFirstPage(): ()
	local guard = 0
	while true do
		local prev = find_key(captured.tree, "settings-prev")
		if prev == nil or prev.props.enabled ~= true then break end
		clickKey("settings-prev")
		guard += 1
		if guard > 40 then break end
	end
end

local function visitAllPages(fn: any): ()
	goFirstPage()
	local guard = 0
	while true do
		fn()
		guard += 1
		if guard > 40 then break end
		local next = find_key(captured.tree, "settings-next")
		if next == nil or next.props.enabled ~= true then break end
		clickKey("settings-next")
	end
end

-- Busca un nodo por key en la página donde cae y deja el panel ahí.
local function findInPages(key: string): any
	goFirstPage()
	local guard = 0
	while true do
		local node = find_key(captured.tree, key)
		if node ~= nil then
			return node
		end
		guard += 1
		if guard > 40 then
			return nil
		end
		local next = find_key(captured.tree, "settings-next")
		if next == nil or next.props.enabled ~= true then
			return nil
		end
		clickKey("settings-next")
	end
end

check("ajustes: el gear abre el panel", clickKey("header-settings") and find_key(captured.tree, "settings-scroll") ~= nil)
check("ajustes: el título y el botón del host",
	find_text(captured.tree, "settings.title") ~= nil and find_key(captured.tree, "settings-host") ~= nil)
check("ajustes: el esquema tiene 88 ajustes", #mod_schema.items == 88, #mod_schema.items)
check("ajustes: el scroll tiene alto numérico",
	type(find_key(captured.tree, "settings-scroll").props.height) == "number"
		and find_key(captured.tree, "settings-scroll").props.height > 0)
check("ajustes: el cuerpo del panel no tiene alto propio",
	find_key(captured.tree, "settings-scroll") ~= nil and captured.tree.props.height == nil)
check("ajustes: la primera página trae ajustes", countPrefix("pref-row-") > 0, countPrefix("pref-row-"))
check("ajustes: la primera página trae una sección", countPrefix("section-") >= 1, countPrefix("section-"))

-- Recorrido completo: las 11 secciones y los 83 ajustes visibles.
local seenSections = {}
local seenRows = {}
local pages = 0
visitAllPages(function()
	pages += 1
	for index = 1, 11 do
		local id = "section-" .. (mod_schema.sections[index] and mod_schema.sections[index].id or "")
		if find_key(captured.tree, id) ~= nil then
			seenSections[id] = true
		end
	end
	walk(captured.tree, function(node)
		local key = node.props.key
		if type(key) == "string" and string.sub(key, 1, 9) == "pref-row-" then
			seenRows[key] = true
		end
	end)
end)
local sectionTotal = 0
for _ in pairs(seenSections) do sectionTotal += 1 end
local rowTotal = 0
for _ in pairs(seenRows) do rowTotal += 1 end
check("ajustes: el pager recorre las 11 secciones", sectionTotal == 11, sectionTotal)
check("ajustes: el pager recorre los 83 ajustes visibles", rowTotal == 83, rowTotal)
check("ajustes: el pager ofrece más de una página", pages > 1, pages)
check("ajustes: un ajuste gated no aparece", seenRows["pref-row-heatmap_custom_level_0"] == nil)

-- visible_when: apagar el ajuste que gobierna esconde a sus dependientes.
-- `show_overview` gobierna 11 ajustes (el heatmap vive en el Overview) y la
-- sección Overview queda vacía: se esconde entera.
CONFIG.show_overview = false
fire("b3l0w_kanban_status", values["b3l0w_kanban_status"])
local hiddenRows = {}
visitAllPages(function()
	walk(captured.tree, function(node)
		local key = node.props.key
		if type(key) == "string" and string.sub(key, 1, 9) == "pref-row-" then
			hiddenRows[key] = true
		end
	end)
end)
local hiddenTotal = 0
for _ in pairs(hiddenRows) do hiddenTotal += 1 end
check("ajustes: visible_when esconde los dependientes", hiddenTotal == 72, hiddenTotal)
check("ajustes: una sección sin ajustes visibles se esconde",
	find_key(captured.tree, "section-overview") == nil)
CONFIG.show_overview = nil
fire("b3l0w_kanban_status", values["b3l0w_kanban_status"])

-- Controles: cada tipo manda su acción con el valor del esquema.
local function lastRequest(): any
	return values["b3l0w_kanban_request"]
end

values["b3l0w_kanban_request"] = nil
findInPages("setting-show_overview").props.onChange("1", "settings.on")
check("ajustes: un bool manda set_pref con true",
	lastRequest() ~= nil and lastRequest().action == "set_pref"
		and lastRequest().key == "show_overview" and lastRequest().value == true,
	lastRequest() and lastRequest().value)

values["b3l0w_kanban_request"] = nil
local dashboard = mod_schema.get("default_dashboard")
findInPages("setting-default_dashboard").props.onChange("2", dashboard.options[3].label_key)
check("ajustes: un select manda el valor de la opción",
	lastRequest() ~= nil and lastRequest().action == "set_pref"
		and lastRequest().key == "default_dashboard"
		and lastRequest().value == dashboard.options[3].value,
	lastRequest() and lastRequest().value)

values["b3l0w_kanban_request"] = nil
findInPages("setting-board_stale_days").props.onChange("42")
check("ajustes: un int manda un número",
	lastRequest() ~= nil and lastRequest().action == "set_pref"
		and lastRequest().key == "board_stale_days" and lastRequest().value == 42,
	lastRequest() and lastRequest().value)

values["b3l0w_kanban_request"] = nil
findInPages("setting-create_default_labels").props.onChange("bug")
check("ajustes: un string manda texto",
	lastRequest() ~= nil and lastRequest().action == "set_pref"
		and lastRequest().key == "create_default_labels" and lastRequest().value == "bug",
	lastRequest() and lastRequest().value)

values["b3l0w_kanban_request"] = nil
findInPages("setting-following_ignored_users").props.onChange("ana, bo")
check("ajustes: una lista manda una tabla",
	lastRequest() ~= nil and lastRequest().action == "set_pref"
		and lastRequest().key == "following_ignored_users"
		and type(lastRequest().value) == "table"
		and lastRequest().value[1] == "ana" and lastRequest().value[2] == "bo",
	lastRequest() and lastRequest().value)

-- Reset por clave: sólo aparece con override y manda `reset_pref`.
check("ajustes: sin override no hay botón de reset", findInPages("reset-show_overview") == nil)
values["b3l0w_kanban_prefs"] = { show_overview = false }
fire("b3l0w_kanban_prefs", values["b3l0w_kanban_prefs"])
check("ajustes: con override aparece el reset", findInPages("reset-show_overview") ~= nil)
values["b3l0w_kanban_request"] = nil
clickKey("reset-show_overview")
check("ajustes: el reset manda reset_pref",
	lastRequest() ~= nil and lastRequest().action == "reset_pref"
		and lastRequest().key == "show_overview",
	lastRequest() and lastRequest().action)
values["b3l0w_kanban_prefs"] = {}
fire("b3l0w_kanban_prefs", values["b3l0w_kanban_prefs"])

-- Reset de todo: un click arma, el segundo manda.
values["b3l0w_kanban_request"] = nil
clickKey("settings-reset-all")
check("ajustes: reset_all pide confirmación",
	find_text(captured.tree, "settings.reset_all_confirm") ~= nil and lastRequest() == nil)
clickKey("settings-reset-all")
check("ajustes: el segundo click manda reset_all_prefs",
	lastRequest() ~= nil and lastRequest().action == "reset_all_prefs",
	lastRequest() and lastRequest().action)

-- El botón del host abre el diálogo del host (no escribe la config).
local hostCalls = 0
local realOpen = noctalia.openSettings
noctalia.openSettings = function()
	hostCalls += 1
end
clickKey("settings-host")
noctalia.openSettings = realOpen
check("ajustes: el botón del host abre los ajustes del host", hostCalls == 1, hostCalls)

-- Los dos modos: el scroll tiene alto y el compacto no recorta.
local scrollCompact = find_key(captured.tree, "settings-scroll").props.height
screen.open(nil, "float")
clickKey("header-settings")
local scrollFloat = find_key(captured.tree, "settings-scroll").props.height
check("ajustes: el flotante da más alto de scroll",
	type(scrollFloat) == "number" and scrollFloat > scrollCompact,
	scrollFloat)
local floatSections = {}
visitAllPages(function()
	for index = 1, 11 do
		local id = "section-" .. (mod_schema.sections[index] and mod_schema.sections[index].id or "")
		if find_key(captured.tree, id) ~= nil then
			floatSections[id] = true
		end
	end
end)
local floatTotal = 0
for _ in pairs(floatSections) do floatTotal += 1 end
check("ajustes: el flotante muestra las 11 secciones", floatTotal == 11, floatTotal)
screen.open(nil, "compact")
clickKey("header-settings")

-- Atrás: vuelve al tablero.
check("ajustes: el botón de atrás vuelve al tablero",
	clickKey("settings-back") and find_key(captured.tree, "kanban-search") ~= nil)
check("ajustes: el gear también cierra el panel",
	clickKey("header-settings") and find_key(captured.tree, "settings-scroll") ~= nil
		and clickKey("header-settings") and find_key(captured.tree, "kanban-search") ~= nil)

-- ── wrappers (F5) ───────────────────────────────────────────────────
check("wrappers: onOpen", type(onOpen) == "function")
check("wrappers: onClose", type(onClose) == "function")
check("wrappers: onConfigChanged", type(onConfigChanged) == "function")
check("wrappers: onFrameTick", type(onFrameTick) == "function")
check("wrappers: onKey", type(onKey) == "function")
onOpen(nil)
check("wrappers: el flotante monta 4 columnas", #zones() == 4, #zones())
onKey("Right", true)
check("wrappers: onKey llega al núcleo", string.find(collect_texts(captured.tree), "panel.contributions", 1, true) ~= nil)
local antesClose = renders.n
onClose()
fire("b3l0w_kanban_status", { repo = "x" })
check("wrappers: onClose frena los watchers", renders.n == antesClose, renders.n - antesClose)

check("traza: el panel loguea el conteo de datasets", #LOG > 0 and string.find(LOG[#LOG], "| notif=", 1, true) ~= nil, LOG[#LOG])
check("núcleo sin callbacks globales", mod_screen.onOpen == nil and mod_screen.onClose == nil and mod_screen.render == nil)

print("")
print(tostring(passed) .. " ok, " .. tostring(failed) .. " fallidos")
if failed > 0 then
	error(tostring(failed) .. " checks fallidos")
end
