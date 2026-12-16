--!nonstrict
-- Metadatos: repos, proyectos y sesión de `gh`.
--
-- `github.luau` es una biblioteca pura (devuelve argv, no ejecuta): se puede
-- requerir sin worry. Todo lo que habla con el host o con procesos entra por
-- `deps`.

local gh = require("../github.luau")

local M = {}

-- ── selección de repositorio ───────────────────────────────────────────

-- `gh issue list` responde con `[]` (sin error) cuando el repo TIENE los
-- issues habilitados pero no tiene ninguno: es un tablero vacío de verdad,
-- no un fallo. Y responde con error ("the repository has disabled issues")
-- cuando el repo los tiene deshabilitados: ese tablero NO se puede
-- mostrar nunca y hay que decirlo.
--
-- Sin esto los dos casos se veían igual: columnas vacías y ninguna
-- explicación, y el usuario leía "el kanban tiene contenido que no se
-- llega a ver" cuando en realidad no había nada que mostrar.
function M.classify_issue_error(err: string): (string, string?)
	local lower = string.lower(err)
	if string.find(lower, "disabled issues", 1, true) then
		return "issues_disabled", err
	end
	if string.find(lower, "could not resolve to a repository", 1, true)
		or string.find(lower, "not found", 1, true)
		or string.find(lower, "no such repository", 1, true) then
		return "invalid_repo", err
	end
	return "error", err
end

-- El repo por defecto: el primero con issues HABILITADAS y con issues
-- ABIERTAS. `gh repo list` no ordena por nada útil y el primero era
-- `community-templates-1` (issues deshabilitados): el tablero salía mudo
-- siempre. Sin issues abiertas en ningún repo se cae al primero con los
-- issues habilitados (mejor un repo vacío que uno que no puede mostrar
-- issues) y, si tampoco hay, al primero de la lista.
function M.pick_default_repo(repos: { any }): (string, string)
	local withIssues = ""
	local withOpen = ""
	local openCount = 0
	for _, repo in ipairs(repos) do
		if type(repo) == "table" then
			local name = tostring(repo.nameWithOwner or "")
			if name == "" then
				continue
			end
			if repo.hasIssuesEnabled == true then
				if withIssues == "" then
					withIssues = name
				end
				local count = tonumber((type(repo.issues) == "table" and repo.issues.totalCount) or 0) or 0
				if count > openCount then
					withOpen = name
					openCount = count
				end
			end
		end
	end
	if withOpen ~= "" then
		return withOpen, "issues abiertas: " .. tostring(openCount)
	end
	if withIssues ~= "" then
		return withIssues, "issues habilitadas (sin issues abiertas)"
	end
	local first = ""
	for _, repo in ipairs(repos) do
		if type(repo) == "table" and tostring(repo.nameWithOwner or "") ~= "" then
			first = tostring(repo.nameWithOwner)
			break
		end
	end
	return first, "sin issues habilitadas"
end

-- ── instancia ─────────────────────────────────────────────────────────

-- Sin el scope read:project esto devuelve error; se guarda y el panel lo
-- muestra en el selector en vez de dejar la lista vacía sin explicación.
local function load_projects(deps, owner: string): ()
	if owner == "" then
		return
	end
	local state = deps.state
	local meta = state.metaT()
	deps.cli.jsonBin("gh", gh.projects(owner), function(rows: any, err: string?)
		if err then
			meta.projectsError = err
			meta.projects = {}
			state.publishMeta()
			return
		end
		meta.projects = gh.list(rows, "projects")
		meta.projectsError = ""
		state.publishMeta()
	end)
end

-- El chequeo de auth va aparte de load_meta porque el host puede rechazar el
-- proceso (runAsync devuelve false y el callback no llega): update() lo
-- reintenta mientras S.auth siga en "checking".
local function check_auth(deps): ()
	local state = deps.state
	local S = state.S
	S.authAt = state.now()
	S.authTries += 1
	deps.cli.jsonBin("gh", gh.user(), function(user: any, err: string?)
		if err then
			S.auth = "auth_error"
			S.error = err
			deps.host.log("[b3l0w-kanban] auth_error: " .. err)
			state.publishStatus()
			return
		end
		local meta = state.metaT()
		if type(user) == "table" then
			-- `ui.image` sólo lee rutas locales: la URL del avatar se descarga
			-- una vez al data dir y se publica la ruta. Sin esto el panel sólo
			-- podía mostrar un glifo de reemplazo.
			local url = tostring(user.avatar_url or "")
			if url ~= "" then
				local ok, dir = pcall(function()
					return deps.host.pluginDataDir()
				end)
				if ok and type(dir) == "string" and dir ~= "" then
					local destino = dir .. "/avatar.png"
					user.avatarPath = destino
					deps.cli.textBin("curl", { "-sL", "--max-time", "10", url, "-o", destino }, function(_cuerpo: string?, error: string?)
						if error then
							user.avatarPath = nil
							deps.host.log("[b3l0w-kanban] avatar falló: " .. error)
						else
							deps.host.log("[b3l0w-kanban] avatar ok: " .. destino)
						end
						-- El panel abrió antes de que terminara la descarga: sin este
						-- publish se queda con el glifo hasta el próximo refresco.
						state.publishMeta()
					end)
				end
			end
			meta.viewer = user
			S.auth = "ok"
			deps.host.log("[b3l0w-kanban] auth=ok login=" .. tostring(user.login or ""))
			state.publishMeta()
			state.publishStatus()
			if state.cfgString("board_project_owner", "") == "" and tostring(user.login or "") ~= "" then
				S.view.owner = tostring(user.login)
				load_projects(deps, S.view.owner)
			end
			-- Sin repo guardado, el listado siguiente lo elige.
			if S.view.repo == "" then
				deps.board.refresh()
			end
		end
	end)
end

local function load_meta(deps, reload: boolean): ()
	local state = deps.state
	local S = state.S
	local meta = state.metaT()
	if reload then
		meta.repos = {}
		meta.projects = {}
	end
	state.publishMeta()
	check_auth(deps)
	deps.cli.jsonBin("gh", gh.repos(40), function(rows: any, err: string?)
		if err then
			meta.reposError = err
			state.publishMeta()
			return
		end
		meta.repos = gh.asList(rows)
		meta.reposError = ""
		state.publishMeta()
		if S.view.repo == "" and #meta.repos > 0 then
			-- El repo por defecto NO es el primero de la lista: es el
			-- primero con issues habilitadas (y con issues abiertas si
			-- hay). Antes era `meta.repos[1]`, que fue
			-- `community-templates-1` (issues deshabilitados) y dejaba el
			-- tablero mudo para siempre.
			local elegido, motivo = M.pick_default_repo(meta.repos)
			if elegido ~= "" then
				S.view.repo = elegido
				state.saveView()
				state.publishStatus()
				deps.board.refresh()
				deps.host.log("[b3l0w-kanban] repo por defecto: " .. elegido .. " (" .. motivo .. ")")
			end
		end
	end)
	local owner = state.cfgString("board_project_owner", "")
	load_projects(deps, owner)
end

function M.make(deps): any
	return {
		refresh = function(reload: boolean): ()
			load_meta(deps, reload)
		end,
		checkAuth = function(): ()
			check_auth(deps)
		end,
		loadProjects = function(owner: string): ()
			load_projects(deps, owner)
		end,
		-- El board clasifica los errores de `gh issue list`: vive acá porque
		-- es el texto del panel, no una regla del tablero.
		classifyIssueError = M.classify_issue_error,
	}
end

return M
