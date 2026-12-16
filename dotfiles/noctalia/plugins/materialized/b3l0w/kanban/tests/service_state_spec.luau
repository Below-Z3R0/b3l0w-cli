-- Spec de lib/service/state.luau: configuración, publicación, finish y restore.
-- El runner lo inlinea como `state`; no usa os.time real (se stubea donde hace falta).

local passed, failed = 0, 0

local function check(label: string, ok: boolean, detail: any)
	if ok then
		passed += 1
		print("ok   " .. label)
	else
		failed += 1
		print("FAIL " .. label .. (detail ~= nil and (" -> " .. tostring(detail)) or ""))
	end
end

local KEYS = { status = "k.status", board = "k.board", meta = "k.meta", feed = "k.feed" }

local function nuevo(cfg: any, saved_view: any, cached: any)
	local publicado = {}
	local guardado = {}
	local host = {
		getConfig = function(key: string) return cfg ~= nil and cfg[key] or nil end,
		log = function() end,
		publish = function(key: string, value: any) publicado[key] = value end,
	}
	local store = {
		load = function(nombre: string)
			if nombre == "view.json" then return saved_view end
			if nombre == "board.json" then return cached end
			return nil
		end,
		save = function(nombre: string, valor: any) guardado[nombre] = valor end,
	}
	local st = state.make({
		host = host,
		gh = { asList = function(value: any) return type(value) == "table" and value or {} end },
		store = store,
		keys = KEYS,
	})
	return st, publicado, guardado
end

-- ── cfgInt / cfgString / cfgBool ─────────────────────────────────────

local st_cfg = nuevo({}, nil, nil)
check("cfgInt: sin valor usa el fallback", st_cfg.cfgInt("x", 15, 1, 240) == 15, st_cfg.cfgInt("x", 15, 1, 240))
check("cfgInt: negativo se recorta al mínimo", nuevo({ x = -5 }, nil, nil).cfgInt("x", 15, 1, 240) == 1)
check("cfgInt: por encima del máximo se recorta", nuevo({ x = 9999 }, nil, nil).cfgInt("x", 15, 1, 240) == 240)
check("cfgInt: acepta string numérico", nuevo({ x = "60" }, nil, nil).cfgInt("x", 15, 1, 240) == 60)
check("cfgString: vacío usa el fallback",
	nuevo({ x = "" }, nil, nil).cfgString("x", "def") == "def")
check("cfgString: un número no es string",
	nuevo({ x = 5 }, nil, nil).cfgString("x", "def") == "def")
check("cfgBool: sólo acepta boolean",
	nuevo({ x = "true" }, nil, nil).cfgBool("x", false) == false)

-- ── publicación con S.board nil ─────────────────────────────────────

local st_nil, pub_nil = nuevo({}, nil, nil)
st_nil.publishStatus()
check("publishStatus: sin tablero publica 0 columnas y 0 tarjetas",
	pub_nil[KEYS.status] ~= nil and pub_nil[KEYS.status].columns == 0
		and pub_nil[KEYS.status].cards == 0,
	pub_nil[KEYS.status] and pub_nil[KEYS.status].columns)
st_nil.publishBoard()
check("publishBoard: sin tablero publica una tabla vacía coherente",
	type(pub_nil[KEYS.board]) == "table" and pub_nil[KEYS.board].total == 0
		and type(pub_nil[KEYS.board].columns) == "table"
		and pub_nil[KEYS.board].source == "issues")
st_nil.publishFeed()
st_nil.publishMeta()
check("publishFeed/publishMeta: sin datos publican tablas", type(pub_nil[KEYS.feed]) == "table"
	and type(pub_nil[KEYS.meta]) == "table")

-- ── finish idempotente y now negativo ───────────────────────────────

NOCT_NOW = 500
local st_fin, pub_fin = nuevo({}, nil, nil)
st_fin.S.busy = true
st_fin.S.phase = "board"
st_fin.finish("primero")
st_fin.finish("segundo")
check("finish: se puede llamar dos veces sin romper",
	st_fin.S.busy == false and st_fin.S.phase == "idle"
		and st_fin.S.at == 500 and pub_fin[KEYS.status] ~= nil)

NOCT_NOW = -42
local st_neg, pub_neg = nuevo({}, nil, nil)
st_neg.S.busy = true
st_neg.finish("negativo")
NOCT_NOW = 500
check("finish: con now negativo no rompe y publica el at",
	st_neg.S.at == -42 and pub_neg[KEYS.status] ~= nil
		and pub_neg[KEYS.status].at == -42,
	st_neg.S.at)

-- ── restore: precedencia setting vs view.json ───────────────────────

local cfg = {
	board_source = "issues", board_repo = "cfg/r",
	board_project_number = 3, board_project_owner = "cfg-owner",
}
local st_prio = nuevo(cfg, { source = "project", repo = "saved/r", project = 9, owner = "saved-owner" }, nil)
st_prio.restore()
check("restore: el view guardado pisa al setting",
	st_prio.S.view.source == "project" and st_prio.S.view.repo == "saved/r"
		and st_prio.S.view.project == 9 and st_prio.S.view.owner == "saved-owner",
	tostring(st_prio.S.view.source) .. "/" .. tostring(st_prio.S.view.project))

local st_cero = nuevo(cfg, { source = "project", project = 0 }, nil)
st_cero.restore()
check("restore: project=0 no pisa el número de Ajustes",
	st_cero.S.view.project == 3, st_cero.S.view.project)

local st_basura = nuevo(cfg, { source = "basura" }, nil)
st_basura.restore()
check("restore: source guardado inválido no cambia el setting",
	st_basura.S.view.source == "issues", st_basura.S.view.source)

local st_repo = nuevo(cfg, { repo = "" }, nil)
st_repo.restore()
check("restore: repo guardado vacío no pisa el de Ajustes",
	st_repo.S.view.repo == "cfg/r", st_repo.S.view.repo)

-- ── restore: cache que no corresponde al view ───────────────────────

local cache_issues = { source = "issues", repo = "o/A", columns = { { id = "open", cards = {} } }, total = 0 }

local st_src, pub_src = nuevo({ board_repo = "o/A" }, { source = "issues", repo = "o/A" },
	{ source = "project", project = 7, owner = "o", columns = { {} }, total = 0 })
st_src.restore()
check("restore: descarta el cache de otro source", st_src.S.board == nil and pub_src[KEYS.board] == nil)

local st_proj, pub_proj = nuevo({}, { source = "project", project = 7, owner = "o" },
	{ source = "project", project = 8, owner = "o", columns = { {} }, total = 0 })
st_proj.restore()
check("restore: descarta el cache de otro número de proyecto",
	st_proj.S.board == nil and pub_proj[KEYS.board] == nil)

local st_col, pub_col = nuevo({ board_repo = "o/A" }, { source = "issues", repo = "o/A" },
	{ source = "issues", repo = "o/A", columns = "no-tabla", total = 0 })
st_col.restore()
check("restore: descarta un cache con columns que no es tabla",
	st_col.S.board == nil and pub_col[KEYS.board] == nil)

local st_ok, pub_ok = nuevo({ board_repo = "o/A" }, { source = "issues", repo = "o/A" }, cache_issues)
st_ok.restore()
check("restore: publica el cache que coincide con el view",
	st_ok.S.board ~= nil and pub_ok[KEYS.board] ~= nil and pub_ok[KEYS.board].repo == "o/A")

local st_vacio, pub_vacio = nuevo({}, nil, nil)
st_vacio.restore()
check("restore: sin view ni cache usa los defaults", st_vacio.S.view.source == "issues"
	and st_vacio.S.view.repo == "" and st_vacio.S.view.project == 0
	and pub_vacio[KEYS.board] == nil)

-- ── feedT / metaT crean tablas ──────────────────────────────────────

local st_t = nuevo({}, nil, nil)
check("feedT: crea la tabla del feed", type(st_t.feedT()) == "table" and st_t.S.feed ~= nil)
local meta_t = st_t.metaT()
check("metaT: crea repos, projects y viewer",
	type(meta_t) == "table" and type(meta_t.repos) == "table"
		and type(meta_t.projects) == "table" and type(meta_t.viewer) == "table")

print("")
print(tostring(passed) .. " ok, " .. tostring(failed) .. " fallidos")
if failed > 0 then
	error(tostring(failed) .. " checks fallidos")
end
