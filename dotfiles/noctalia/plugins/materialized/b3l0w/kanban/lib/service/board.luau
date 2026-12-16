--!nonstrict
-- Tablero: normaliza la respuesta de `gh` a columnas y mueve tarjetas.
--
-- `github.luau` es una biblioteca pura (devuelve argv, no ejecuta): se puede
-- requerir sin worry. Todo lo que habla con el host o con procesos entra por
-- `deps`.

local gh = require("../github.luau")

local M = {}

-- ── normalizadores ────────────────────────────────────────────────────
--
-- Son funciones puras: no tocan `S` ni el host. El spec las ejercita
-- directamente, así que reciben lo que necesitan por parámetro.

function M.labelList(raw: any): { any }
	local out = {}
	for _, item in ipairs(gh.asList(raw)) do
		if type(item) == "table" then
			out[#out + 1] = { name = tostring(item.name or ""), color = tostring(item.color or "") }
		end
	end
	return out
end

function M.loginList(raw: any): { string }
	local out = {}
	for _, item in ipairs(gh.asList(raw)) do
		if type(item) == "table" then
			out[#out + 1] = tostring(item.login or "")
		elseif type(item) == "string" then
			out[#out + 1] = item
		end
	end
	return out
end

-- Lo más reciente primero: el panel muestra la última actividad arriba.
function M.sort_cards(cards: { any }): { any }
	table.sort(cards, function(a: any, b: any)
		return tostring(a.updatedAt or "") > tostring(b.updatedAt or "")
	end)
	return cards
end

function M.issues_board(items: any, repo: string, at: number): any
	local open_cards = {}
	local closed_cards = {}
	local total = 0
	for _, item in ipairs(gh.asList(items)) do
		if type(item) == "table" then
			local state = string.lower(tostring(item.state or "open"))
			local card = {
				id = tostring(item.number or ""),
				number = tonumber(item.number) or 0,
				title = tostring(item.title or ""),
				url = tostring(item.url or ""),
				state = state,
				updatedAt = tostring(item.updatedAt or ""),
				author = type(item.author) == "table" and tostring(item.author.login or "") or "",
				comments = 0,
				labels = M.labelList(item.labels),
				assignees = M.loginList(item.assignees),
				itemId = "",
			}
			if state == "closed" then
				closed_cards[#closed_cards + 1] = card
			else
				open_cards[#open_cards + 1] = card
			end
			total += 1
		end
	end
	return {
		source = "issues",
		repo = repo,
		total = total,
		at = at,
		columns = {
			{ id = "open", name = "Open", state = "open", cards = M.sort_cards(open_cards) },
			{ id = "closed", name = "Closed", state = "closed", cards = M.sort_cards(closed_cards) },
		},
	}
end

-- `opts`: repo, project, owner, at y statusField (el nombre del campo Status
-- que se busca). Viene por parámetro para que la función sea pura.
function M.project_board(fields: any, items: any, opts: any): any
	local wanted = tostring(opts.statusField or "Status")
	local status_field = nil
	for _, field in ipairs(gh.list(fields, "fields")) do
		if type(field) == "table" and tostring(field.name or "") == wanted then
			status_field = field
		end
	end
	if status_field == nil then
		for _, field in ipairs(gh.list(fields, "fields")) do
			if type(field) == "table" and type(field.options) == "table" and #field.options > 0 then
				status_field = field
				break
			end
		end
	end
	local columns = {}
	local byName = {}
	local options = {}
	local function column(name: string): any
		local key = tostring(name)
		local existing = byName[key]
		if existing ~= nil then
			return existing
		end
		local created = { id = key, name = key, cards = {} }
		byName[key] = created
		columns[#columns + 1] = created
		return created
	end
	for _, option in ipairs(status_field ~= nil and gh.asList(status_field.options) or {}) do
		if type(option) == "table" then
			local name = tostring(option.name or "")
			options[name] = tostring(option.id or "")
			column(name)
		end
	end
	local total = 0
	for _, item in ipairs(gh.list(items, "items")) do
		if type(item) == "table" then
			local content = type(item.content) == "table" and item.content or {}
			-- gh serializa cada fieldValue con camelCase(nombre del campo): `Estado` → `estado`.
			local name = ""
			if status_field ~= nil then
				local label = tostring(status_field.name or "")
				local clave = if label ~= "" then label:sub(1, 1):lower() .. label:sub(2) else ""
				local value = if clave ~= "" then item[clave] else nil
				if type(value) == "string" and value ~= "" then
					name = value
				end
			end
			if name == "" then
				for _, value in ipairs({ item.status, item.Status, content.status, content.state }) do
					if type(value) == "string" and value ~= "" then
						name = value
						break
					end
				end
			end
			if name == "" then
				name = "No status"
			end
			local target = column(name)
			target.cards[#target.cards + 1] = {
				id = tostring(item.id or tostring(content.number or "")),
				itemId = tostring(item.id or ""),
				number = tonumber(content.number) or 0,
				title = tostring(content.title or item.title or ""),
				url = tostring(content.url or item.url or ""),
				state = string.lower(tostring(content.state or "")),
				updatedAt = tostring(item.updatedAt or content.updatedAt or ""),
				author = type(content.author) == "table" and tostring(content.author.login or "") or "",
				comments = 0,
				labels = M.labelList(content.labels),
				assignees = M.loginList(content.assignees),
				kind = tostring(content.type or ""),
			}
			total += 1
		end
	end
	for _, col in ipairs(columns) do
		M.sort_cards(col.cards)
	end
	return {
		source = "project",
		repo = opts.repo,
		project = opts.project,
		owner = opts.owner,
		projectId = "",
		fieldId = status_field ~= nil and tostring(status_field.id or "") or "",
		options = options,
		total = total,
		at = opts.at,
		columns = columns,
	}
end

-- ── instancia ─────────────────────────────────────────────────────────

-- El proyecto (PVT_...) y su id no vienen en item-list: se resuelven del
-- listado que ya trajo `discover`. Sin eso, mover una tarjeta no tiene
-- project-id.
local function project_meta(deps, number: number): any
	local meta = deps.state.metaT()
	for _, project in ipairs(gh.asList(meta.projects)) do
		if type(project) == "table" and tonumber(project.number) == number then
			return project
		end
	end
	return nil
end

local function refresh_board(deps): ()
	local state = deps.state
	local S = state.S
	S.seq += 1
	local seq = S.seq
	S.busy = true
	S.phase = "board"
	state.publishStatus()

	local source = S.view.source
	if source == "project" then
		if tonumber(S.view.project) == nil or tonumber(S.view.project) <= 0 then
			S.board = { source = "project", columns = {}, total = 0, note = "no_project", at = state.now() }
			S.lastBoardAt = state.now()
			state.publishBoard()
			state.finish("sin proyecto seleccionado")
			return
		end
		local owner = S.view.owner ~= "" and S.view.owner or tostring((state.metaT().viewer or {}).login or "")
		if owner == "" then
			S.board = { source = "project", columns = {}, total = 0, note = "no_project", at = state.now() }
			S.lastBoardAt = state.now()
			state.publishBoard()
			state.finish("sin owner para el proyecto")
			return
		end
		local limit = state.cfgInt("board_cards_per_column", 25, 5, 100)
		deps.cli.jsonBin("gh", gh.projectFields(S.view.project, owner), function(fields: any, err: string?)
			if seq ~= S.seq then
				return
			end
			if err then
				S.error = err
				state.finish("field-list falló: " .. err)
				return
			end
			deps.cli.jsonBin("gh", gh.projectItems(S.view.project, owner, limit), function(items: any, err2: string?)
				if seq ~= S.seq then
					return
				end
				if err2 then
					S.error = err2
					state.finish("item-list falló: " .. err2)
					return
				end
				local board = M.project_board(fields, items, {
					repo = S.view.repo,
					project = S.view.project,
					owner = S.view.owner,
					at = state.now(),
					statusField = state.cfgString("board_status_field", "Status"),
				})
				local project = project_meta(deps, tonumber(S.view.project) or 0)
				if project ~= nil then
					board.projectId = tostring(project.id or "")
				end
				-- Un proyecto sin items tampoco es un tablero mudo: el panel
				-- tiene que decirlo (las columnas del Status field existen
				-- siempre, así que sin esto se veían 3 columnas vacías).
				if board.total == 0 then
					board.note = "no_project_items"
				end
				S.board = board
				S.error = nil
				S.lastBoardAt = state.now()
				state.publishBoard()
				state.saveBoard()
				state.finish("tablero de proyecto: " .. tostring(board.total) .. " tarjetas")
			end)
		end)
		return
	end

	if S.view.repo == "" then
		S.board = { source = "issues", columns = {}, total = 0, note = "no_repo", at = state.now() }
		-- Sin esto, update() vuelve a pedir el tablero en cada tick (lastBoardAt
		-- en 0) y el log se llena del mismo mensaje.
		S.lastBoardAt = state.now()
		state.publishBoard()
		state.finish("sin repositorio seleccionado")
		return
	end
	local issueLimit = state.cfgInt("board_cards_per_column", 25, 5, 100) * 2
	deps.cli.jsonBin("gh", gh.issueList(S.view.repo, issueLimit, "all"), function(items: any, err: string?)
		if seq ~= S.seq then
			return
		end
		if err then
			-- Un fallo de permisos, un repo sin issues o un repo que no
			-- existe NO es un tablero vacío: se guarda el motivo para que el
			-- panel lo muestre en vez de quedarse girando.
			--
			-- El motivo se CLASSIFICA: "issues deshabilitados" y "repo
			-- inválido" son cosas distintas y cada una necesita su texto.
			-- Con el texto crudo de gh el panel decía "the 'X' repository
			-- has disabled issues" (en inglés y sin contexto).
			--
			-- `S.error` queda en nil para los casos clasificados: el panel
			-- muestra su mensaje y el motivo crudo queda en `board.error`
			-- (y en el log). Con `S.error` puesto, el panel pintaba el
			-- texto de gh en vez del mensaje que explica qué hacer.
			local kind, detail = deps.meta.classifyIssueError(err)
			S.error = if kind == "error" then detail else nil
			S.board = {
				source = "issues",
				columns = {},
				total = 0,
				note = kind,
				error = detail,
				at = state.now(),
			}
			S.lastBoardAt = state.now()
			state.publishBoard()
			state.publishStatus()
			state.finish("issue list falló (" .. kind .. "): " .. err)
			return
		end
		S.board = M.issues_board(items, S.view.repo, state.now())
		S.error = nil
		-- Repo con los issues habilitados pero sin ninguno: el tablero está
		-- vacío de verdad. Antes se publicaban las columnas igual y el panel
		-- pintaba 2-3 columnas vacías sin explicar nada.
		if S.board.total == 0 then
			S.board.note = "no_issues"
			S.board.empty = true
		end
		S.lastBoardAt = state.now()
		state.publishBoard()
		state.saveBoard()
		state.finish("tablero de issues: " .. tostring(S.board.total) .. " tarjetas")
	end)
end

local function find_card(deps, id: string): any
	local board = deps.state.S.board
	if type(board) ~= "table" then
		return nil
	end
	for _, col in ipairs(gh.asList(board.columns)) do
		for _, card in ipairs(gh.asList(col.cards)) do
			if tostring(card.id) == id then
				return card, tostring(col.name or "")
			end
		end
	end
	return nil
end

local function move_card(deps, id: string, target: string): ()
	local state = deps.state
	local S = state.S
	local board = S.board
	if type(board) ~= "table" then
		return
	end
	local card = find_card(deps, id)
	if card == nil then
		S.error = "tarjeta inexistente: " .. id
		deps.host.log("[b3l0w-kanban] move: tarjeta inexistente " .. id)
		state.publishStatus()
		return
	end
	S.phase = "move"
	S.busy = true
	state.publishStatus()
	if board.source == "project" then
		local optionId = type(board.options) == "table" and tostring(board.options[target] or "") or ""
		if board.projectId == "" or board.fieldId == "" or optionId == "" then
			S.error = "proyecto sin campo/opción para mover"
			state.finish("mover sin metadatos")
			return
		end
		deps.cli.textBin("gh", gh.projectItemMove(board.projectId, tostring(card.itemId or ""), board.fieldId, optionId), function(_out: string?, err: string?)
			if err then
				S.error = err
				deps.host.notifyError("Kanban", err)
			else
				deps.host.notify("Kanban", deps.host.tr("status.moved"))
				deps.host.log("[b3l0w-kanban] move " .. id .. " -> " .. target)
			end
			state.finish("move proyecto")
			refresh_board(deps)
		end)
		return
	end
	local argv = if target == "closed"
		then gh.issueClose(S.view.repo, tonumber(card.number) or 0)
		else gh.issueReopen(S.view.repo, tonumber(card.number) or 0)
	deps.cli.textBin("gh", argv, function(_out: string?, err: string?)
		if err then
			S.error = err
			deps.host.notifyError("Kanban", err)
		else
			deps.host.notify("Kanban", deps.host.tr("status.moved"))
			deps.host.log("[b3l0w-kanban] move " .. id .. " -> " .. target)
		end
		state.finish("move issue")
		refresh_board(deps)
	end)
end

function M.make(deps): any
	return {
		refresh = function(): ()
			refresh_board(deps)
		end,
		move = function(id: string, target: string): ()
			move_card(deps, id, target)
		end,
		find = function(id: string): any
			return find_card(deps, id)
		end,
	}
end

return M
