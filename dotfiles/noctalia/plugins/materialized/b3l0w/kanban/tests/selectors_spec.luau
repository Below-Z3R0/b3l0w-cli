-- Selectores puros: filtros de actividad (scope/scopes), filtros de tarjetas,
-- labels, columnas y eventos. Migra los 21 checks del panel monolítico.

local selectors = mod_selectors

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

local function numbers(rows: any): string
	local out = {}
	for _, row in ipairs(rows) do
		out[#out + 1] = tostring(row.number)
	end
	return table.concat(out, ",")
end

local function cctx(extra: any): any
	local ctx = { search = "", assignee = "all", label = "all", staleOnly = false, login = "", staleDays = 7 }
	for key, value in pairs(extra or {}) do
		ctx[key] = value
	end
	return ctx
end

local tr = function(key: string) return key end

local FEED = {
	prs = {
		{ number = 1, scope = "created", state = "open" },
		{ number = 2, scope = "review", state = "open" },
		{ number = 3, scope = "created", state = "closed" },
	},
	issues = {
		{ number = 9, scope = "assigned", state = "open" },
	},
	runs = {
		{ id = "42", name = "CI" },
	},
}

-- ── actividad: scope vs state ────────────────────────────────────────

check("actividad/prs: sin filtro devuelve las 3 filas", numbers(selectors.activity_rows(FEED, "prs", "all", "all")) == "1,2,3", numbers(selectors.activity_rows(FEED, "prs", "all", "all")))
check("actividad/prs: 'creados por mí' filtra por scope, no por state",
	numbers(selectors.activity_rows(FEED, "prs", "created", "all")) == "1,3", numbers(selectors.activity_rows(FEED, "prs", "created", "all")))
check("actividad/prs: 'revisión pedida' devuelve sólo el PR en revisión",
	numbers(selectors.activity_rows(FEED, "prs", "review", "all")) == "2", numbers(selectors.activity_rows(FEED, "prs", "review", "all")))
check("actividad/issues: 'asignados a mí' devuelve el issue asignado",
	numbers(selectors.activity_rows(FEED, "issues", "assigned", "all")) == "9", numbers(selectors.activity_rows(FEED, "issues", "assigned", "all")))
check("actividad/issues: 'creados por mí' no inventa filas asignadas",
	#selectors.activity_rows(FEED, "issues", "created", "all") == 0, numbers(selectors.activity_rows(FEED, "issues", "created", "all")))
check("actividad/issues: el default de Ajustes se aplica con la barra en 'all'",
	numbers(selectors.activity_rows(FEED, "issues", "all", "assigned")) == "9", numbers(selectors.activity_rows(FEED, "issues", "all", "assigned")))
check("actividad/issues: con default 'all' vuelven las filas",
	numbers(selectors.activity_rows(FEED, "issues", "all", "all")) == "9", numbers(selectors.activity_rows(FEED, "issues", "all", "all")))
check("actividad/actions: la pestaña sale de feed.runs",
	#selectors.activity_rows(FEED, "actions", "all", "all") == 1 and tostring(selectors.activity_rows(FEED, "actions", "all", "all")[1].id) == "42")

-- ── tarjetas: filtros contra campos publicados ──────────────────────

check("tablero: 'mis issues' compara login sin distinguir mayúsculas",
	selectors.card_matches({ title = "x", assignees = { "below-z3r0" } }, cctx({ assignee = "mine", login = "Below-Z3R0" })) == true)
check("tablero: 'mis issues' descarta tarjetas de otro",
	selectors.card_matches({ title = "x", assignees = { "otro" } }, cctx({ assignee = "mine", login = "Below-Z3R0" })) == false)
check("tablero: 'sin asignar' sólo pasa tarjetas sin assignees",
	selectors.card_matches({ title = "x", assignees = {} }, cctx({ assignee = "unassigned" })) == true
		and selectors.card_matches({ title = "x", assignees = { "otro" } }, cctx({ assignee = "unassigned" })) == false)
check("tablero: filtro por label usa labels[].name publicado",
	selectors.card_matches({ title = "x", labels = { { name = "bug", color = "ff0000" } } }, cctx({ label = "bug" })) == true
		and selectors.card_matches({ title = "x", labels = { { name = "feat", color = "00ff00" } } }, cctx({ label = "bug" })) == false)
check("tablero: el buscador encuentra por número", selectors.card_matches({ number = 12, title = "otra" }, cctx({ search = "12" })) == true)
check("tablero: tarjeta sin labels ni assignees no rompe los filtros",
	selectors.card_matches({ number = 1, title = "sola" }, cctx()) == true)
check("tablero: staleOnly exige updatedAt viejo",
	selectors.card_matches({ title = "x", updatedAt = os.date("!%Y-%m-%dT%H:%M:%SZ", os.time() - 20 * 86400) }, cctx({ staleOnly = true })) == true
		and selectors.card_matches({ title = "x", updatedAt = os.date("!%Y-%m-%dT%H:%M:%SZ", os.time()) }, cctx({ staleOnly = true })) == false)

-- ── actividad: un PR que entró por dos búsquedas (B4) ───────────────

local DUAL = {
	prs = {
		{ number = 7, scope = "created", scopes = { created = true, review = true }, state = "open" },
	},
	issues = {},
	runs = {},
}
check("actividad/prs: 'revisión pedida' incluye el PR de scopes",
	numbers(selectors.activity_rows(DUAL, "prs", "review", "all")) == "7", numbers(selectors.activity_rows(DUAL, "prs", "review", "all")))
check("actividad/prs: 'creados por mí' incluye el mismo PR",
	numbers(selectors.activity_rows(DUAL, "prs", "created", "all")) == "7", numbers(selectors.activity_rows(DUAL, "prs", "created", "all")))
check("actividad/prs: una fila con scopes no se duplica",
	numbers(selectors.activity_rows(DUAL, "prs", "all", "all")) == "7", numbers(selectors.activity_rows(DUAL, "prs", "all", "all")))
check("scope_matches acepta item.scope y item.scopes", selectors.scope_matches({ scope = "created" }, "created") and selectors.scope_matches({ scopes = { review = true } }, "review"))

-- ── columnas, labels y eventos ──────────────────────────────────────

local BOARD = {
	columns = {
		{ id = "open", state = "open", cards = { { number = 1, labels = { { name = "feat" }, { name = "bug" } } } } },
		{ id = "closed", state = "closed", cards = { { number = 2, labels = { { name = "feat" } } } } },
	},
	total = 2,
}
check("columnas: nombres traducidos", table.concat(selectors.column_names(BOARD, tr), ",") == "board.open,board.closed")
check("columnas: índice de la columna", selectors.column_index(BOARD, BOARD.columns[2], tr) == 1, selectors.column_index(BOARD, BOARD.columns[2], tr))
check("labels: únicas y ordenadas", table.concat(selectors.all_labels(BOARD), ",") == "bug,feat", table.concat(selectors.all_labels(BOARD), ","))
check("labels: opciones con 'all' primero", selectors.label_options(BOARD, tr)[1] == "filter.all" and #selectors.label_options(BOARD, tr) == 3)
check("tarjetas: all_cards recorre las columnas", #selectors.all_cards(BOARD) == 2)
check("ignored no distingue mayúsculas", selectors.ignored({ "Bot" }, "bot") and not selectors.ignored({ "bot" }, "humano"))
check("event_text traduce el tipo", selectors.event_text({ type = "WatchEvent", repo = "a/b" }, tr) == "events.starred · a/b", selectors.event_text({ type = "WatchEvent", repo = "a/b" }, tr))
check("event_text cae al tipo crudo", selectors.event_text({ type = "GollumEvent", repo = "a/b" }, tr) == "GollumEvent · a/b")
check("reason_group agrupa por motivo", selectors.reason_group("review_requested") == "attention" and selectors.reason_group("otro") == "updates")
check("view_stats empieza con notif=", string.sub(selectors.view_stats(FEED, {}), 1, 6) == "notif=")
check("view_stats cuenta prs e issues", string.find(selectors.view_stats(FEED, { repos = {}, viewer = {} }), " prs=3", 1, true) ~= nil and string.find(selectors.view_stats(FEED, {}), " issues=1", 1, true) ~= nil)

print("")
print(tostring(passed) .. " ok, " .. tostring(failed) .. " fallidos")
if failed > 0 then
	error(tostring(failed) .. " checks fallidos")
end
