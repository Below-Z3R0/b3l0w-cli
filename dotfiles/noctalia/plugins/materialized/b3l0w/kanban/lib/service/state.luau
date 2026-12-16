--!nonstrict
-- Estado del service: la tabla `S`, la publicación y la persistencia.
--
-- Es el módulo de más abajo de la pila: no sabe de `gh` ni de los
-- normalizadores, sólo publica lo que le piden y guarda lo que hay que
-- persistir. Del host usa únicamente `deps.host`.
--
-- No tiene `require`: todo entra por `deps` para que el runner de tests lo
-- pueda cargar sin resolver rutas.

local M = {}

-- Crea el estado y sus operaciones. `deps` trae host, gh, store y keys.
function M.make(deps)
	local S = {
		busy = false,
		phase = "idle",
		error = nil,
		at = 0,
		auth = "checking",
		authAt = 0,
		authTries = 0,
		seq = 0,
		feedSeq = 0,
		lastNonce = "",
		lastBoardAt = 0,
		lastNotifAt = 0,
		lastFeedAt = 0,
		paused = false,
		view = { source = "issues", repo = "", project = 0, owner = "" },
		board = nil,
		meta = nil,
		feed = nil,
		pending = nil,
		started = false,
		-- Overrides de los ajustes (`settings.json`): sólo las claves que el
		-- usuario cambió. El panel los recibe por `keys.prefs`.
		prefs = {},
	}

	local function now(): number
		return os.time()
	end

	-- Configuración: `deps.prefs` resuelve override > getConfig > default.
	-- Sin `deps.prefs` (specs viejos) cae al `deps.host.getConfig` de antes.
	local function configValue(key: string): any
		if deps.prefs ~= nil then
			return deps.prefs.get(key, nil)
		end
		return deps.host.getConfig(key)
	end

	local function cfgString(key: string, fallback: string): string
		local value = configValue(key)
		if type(value) == "string" and value ~= "" then
			return value
		end
		return fallback
	end

	local function cfgInt(key: string, fallback: number, low: number, high: number): number
		local value = tonumber(configValue(key))
		if value == nil then
			return fallback
		end
		return math.clamp(value, low, high)
	end

	local function cfgBool(key: string, fallback: boolean): boolean
		local value = configValue(key)
		if type(value) == "boolean" then
			return value
		end
		return fallback
	end

	-- El feed y la meta se crean vacíos la primera vez: los publicadores no
	-- pueden publicar `nil` porque el panel los lee como tablas.
	local function feedT(): any
		if type(S.feed) ~= "table" then
			S.feed = {}
		end
		return S.feed
	end

	local function metaT(): any
		if type(S.meta) ~= "table" then
			S.meta = { repos = {}, projects = {}, viewer = {} }
		end
		return S.meta
	end

	-- Traza de estado: sin esto un proceso rechazado por el host (o un chequeo
	-- que nunca responde) no deja ni una línea y el panel se ve "vacío" sin causa.
	local function trace(where: string, extra: string?): ()
		deps.host.log("[b3l0w-kanban] " .. where
			.. " auth=" .. tostring(S.auth)
			.. " busy=" .. tostring(S.busy)
			.. " phase=" .. tostring(S.phase)
			.. " seq=" .. tostring(S.seq)
			.. " boardAt=" .. tostring(S.lastBoardAt)
			.. " cards=" .. tostring(S.board ~= nil and S.board.total or "nil")
			.. " " .. tostring(extra))
	end

	-- ── publicación ───────────────────────────────────────────────────

	local function publishStatus(): ()
		local board = S.board
		local meta = metaT()
		local feed = feedT()
		local viewer = type(meta.viewer) == "table" and meta.viewer or {}
		deps.host.publish(deps.keys.status, {
			busy = S.busy,
			phase = S.phase,
			error = S.error,
			auth = S.auth,
			at = S.at,
			source = S.view.source,
			repo = S.view.repo,
			project = S.view.project,
			owner = S.view.owner,
			columns = board and #deps.gh.asList(board.columns) or 0,
			cards = board and tonumber(board.total) or 0,
			unread = tonumber(feed.unread) or 0,
			login = tostring(viewer.login or ""),
		})
	end

	local function publishBoard(): ()
		deps.host.publish(deps.keys.board, S.board or {
			columns = {},
			total = 0,
			source = S.view.source,
			repo = S.view.repo,
		})
	end

	local function publishMeta(): ()
		deps.host.publish(deps.keys.meta, metaT())
	end

	local function publishFeed(): ()
		deps.host.publish(deps.keys.feed, feedT())
	end

	-- Los overrides de los ajustes: el panel los aplica en su propia copia
	-- de `prefs` para que el valor efectivo sea el mismo en los dos lados.
	local function publishPrefs(): ()
		if deps.keys.prefs == nil then
			return
		end
		deps.host.publish(deps.keys.prefs, S.prefs)
	end

	-- ── persistencia ──────────────────────────────────────────────────

	-- El tablero se persiste para pintar al instante en el próximo arranque:
	-- sin esto, cada reinicio de la shell deja el panel vacío hasta que gh
	-- responde.
	local function saveBoard(): ()
		if type(S.board) == "table" and #deps.gh.asList(S.board.columns) > 0 then
			deps.store.save("board.json", S.board)
		end
	end

	local function saveView(): ()
		deps.store.save("view.json", S.view)
	end

	-- ── fin de una operación ───────────────────────────────────────────

	local function finish(phase: string): ()
		S.busy = false
		S.phase = "idle"
		S.at = now()
		publishStatus()
		if phase ~= "" then
			deps.host.log("[b3l0w-kanban] " .. phase)
		end
	end

	-- ── arranque ───────────────────────────────────────────────────────

	-- Los [[setting]] son el default inicial; view.json (lo guardado) pisa.
	local function restore(): ()
		S.view.source = if cfgString("board_source", "issues") == "project" then "project" else "issues"
		S.view.repo = cfgString("board_repo", "")
		S.view.project = cfgInt("board_project_number", 0, 0, 999999)
		S.view.owner = cfgString("board_project_owner", "")
		local saved = deps.store.load("view.json")
		if type(saved) == "table" then
			if type(saved.repo) == "string" and saved.repo ~= "" then
				S.view.repo = saved.repo
			end
			if saved.source == "project" or saved.source == "issues" then
				S.view.source = saved.source
			end
			-- 0 = "sin definir": no debe pisar el número configurado en Ajustes.
			local savedProject = tonumber(saved.project) or 0
			if savedProject > 0 then
				S.view.project = savedProject
			end
			if type(saved.owner) == "string" and saved.owner ~= "" then
				S.view.owner = saved.owner
			end
		end
		local cached = deps.store.load("board.json")
		if type(cached) == "table" and type(cached.columns) == "table" then
			-- El cache sólo sirve si es del mismo view: si no, pinta otro repo/proyecto.
			local matches = tostring(cached.source or "") == S.view.source
			if matches and S.view.source == "issues" then
				matches = tostring(cached.repo or "") == S.view.repo
			elseif matches then
				matches = tonumber(cached.project) == S.view.project
					and (S.view.owner == "" or tostring(cached.owner or "") == S.view.owner)
			end
			if matches then
				S.board = cached
				publishBoard()
			end
		end
	end

	return {
		S = S,
		now = now,
		trace = trace,
		cfgString = cfgString,
		cfgInt = cfgInt,
		cfgBool = cfgBool,
		feedT = feedT,
		metaT = metaT,
		publishStatus = publishStatus,
		publishBoard = publishBoard,
		publishMeta = publishMeta,
		publishFeed = publishFeed,
		publishPrefs = publishPrefs,
		saveBoard = saveBoard,
		saveView = saveView,
		finish = finish,
		restore = restore,
	}
end

-- El factory histórico del módulo era `new`; `make` es el nombre de la
-- familia. Quedan los dos.
M.new = M.make

return M
