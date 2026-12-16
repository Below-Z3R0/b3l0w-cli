-- Spec de lib/service/meta.luau: selección de repo y clasificación de errores.
-- El runner lo inlinea después de meta.luau y github.luau.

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

-- ── pick_default_repo ────────────────────────────────────────────────

-- El de más issues abiertas gana aunque no sea el último de la lista.
local repos = {
	{ nameWithOwner = "o/deshabilitado", hasIssuesEnabled = false, issues = { totalCount = 99 } },
	{ nameWithOwner = "o/dos", hasIssuesEnabled = true, issues = { totalCount = 2 } },
	{ nameWithOwner = "o/siete", hasIssuesEnabled = true, issues = { totalCount = 7 } },
	{ nameWithOwner = "o/una", hasIssuesEnabled = true, issues = { totalCount = 1 } },
}
local elegido, motivo = meta.pick_default_repo(repos)
check("pick_default_repo: elige el repo con más issues abiertas", elegido == "o/siete", elegido)
check("pick_default_repo: el motivo lleva el conteo real", motivo == "issues abiertas: 7", motivo)

local sin_abiertas = {
	{ nameWithOwner = "o/vacio", hasIssuesEnabled = true, issues = { totalCount = 0 } },
	{ nameWithOwner = "o/cerrado", hasIssuesEnabled = false, issues = { totalCount = 4 } },
}
local e2, m2 = meta.pick_default_repo(sin_abiertas)
check("pick_default_repo: sin abiertas cae al primero habilitado", e2 == "o/vacio", e2)
check("pick_default_repo: motivo de respaldo", m2 == "issues habilitadas (sin issues abiertas)", m2)

local sin_issues = { { nameWithOwner = "o/nada", hasIssuesEnabled = false } }
local e3, m3 = meta.pick_default_repo(sin_issues)
check("pick_default_repo: sin issues habilitadas usa el primero", e3 == "o/nada", e3)
check("pick_default_repo: motivo sin issues", m3 == "sin issues habilitadas", m3)

local vacio, m4 = meta.pick_default_repo({})
check("pick_default_repo: lista vacía devuelve nombre vacío", vacio == "" and m4 == "sin issues habilitadas", vacio)
check("pick_default_repo: entradas sin nombre se saltan",
	meta.pick_default_repo({ { hasIssuesEnabled = true }, { nameWithOwner = "o/r", hasIssuesEnabled = true } }) == "o/r")

-- ── classify_issue_error ─────────────────────────────────────────────

local k1 = meta.classify_issue_error("the 'o/r' repository has disabled issues")
check("classify: issues deshabilitadas", k1 == "issues_disabled", k1)

local k2 = meta.classify_issue_error("Could not resolve to a repository with the name 'o/r'")
check("classify: repo inexistente", k2 == "invalid_repo", k2)

local k3 = meta.classify_issue_error("HTTP 404: Not Found")
check("classify: not found es repo inválido", k3 == "invalid_repo", k3)

local k4, detalle = meta.classify_issue_error("boom")
check("classify: cualquier otro error no se clasifica", k4 == "error", k4)
check("classify: devuelve el texto original", detalle == "boom", detalle)

-- ── F4: el JSON de repos trae lenguaje y stats ───────────────────────

local argv_repos = gh_mod.repos(40)
local campos = table.concat(argv_repos, " ")
check("F4: G.repos pide primaryLanguage",
	string.find(campos, "primaryLanguage", 1, true) ~= nil, campos)
check("F4: G.repos pide stargazerCount",
	string.find(campos, "stargazerCount", 1, true) ~= nil, campos)
check("F4: G.repos pide forkCount",
	string.find(campos, "forkCount", 1, true) ~= nil, campos)
check("F4: G.repos sigue pidiendo los campos viejos",
	string.find(campos, "nameWithOwner", 1, true) ~= nil
		and string.find(campos, "hasIssuesEnabled", 1, true) ~= nil, campos)

-- El mapper deja pasar los campos nuevos: la vista los lee tal cual.
local fila = {
	nameWithOwner = "o/r",
	primaryLanguage = { name = "Luau" },
	stargazerCount = 12,
	forkCount = 3,
}
local mapeada = gh_mod.asList({ fila })[1]
check("F4: el mapper conserva primaryLanguage",
	type(mapeada.primaryLanguage) == "table" and mapeada.primaryLanguage.name == "Luau",
	mapeada.primaryLanguage and mapeada.primaryLanguage.name)
check("F4: el mapper conserva stargazerCount", mapeada.stargazerCount == 12, mapeada.stargazerCount)
check("F4: el mapper conserva forkCount", mapeada.forkCount == 3, mapeada.forkCount)

print("")
print(tostring(passed) .. " ok, " .. tostring(failed) .. " fallidos")
if failed > 0 then
	error(tostring(failed) .. " checks fallidos")
end
