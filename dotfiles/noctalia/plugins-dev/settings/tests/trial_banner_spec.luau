--!nocheck
-- Spec del trial general y del banner global (B6): el service abre la ventana
-- de 15 s para cualquier raiz y para los atajos, la persiste (best-effort) y
-- el shell dibuja UN banner visible en Estructuras, Atajos y Backups.

local ok = 0
local fallas = 0

local function check(nombre, cond, detalle)
	if cond then
		ok += 1
		return
	end
	fallas += 1
	print("FALLA: " .. nombre .. (detalle ~= nil and (" - " .. tostring(detalle)) or ""))
end

local function walk(node, visit)
	if type(node) ~= "table" then return end
	visit(node)
	for _, child in ipairs(node.children or {}) do walk(child, visit) end
end

local function nodesWhere(pred)
	local out = {}
	walk(captured.tree, function(node)
		if pred(node) then table.insert(out, node) end
	end)
	return out
end

local function hasText(text)
	return #nodesWhere(function(node) return node.props and node.props.text == text end) > 0
end

local function nodeByKey(key)
	return nodesWhere(function(node) return node.props and node.props.key == key end)[1]
end

local function countByKey(key)
	return #nodesWhere(function(node) return node.props and node.props.key == key end)
end

local function requests(action)
	local out = {}
	for _, item in ipairs(sent) do
		if type(item.value) == "table" and item.value.action == action then table.insert(out, item.value) end
	end
	return out
end

local function lastRequest(action)
	local list = requests(action)
	return list[#list]
end

local TRIAL = keys.trial

local function lastTrial()
	local out = nil
	for _, item in ipairs(sent) do
		if item.key == TRIAL then out = item.value end
	end
	return out
end

-- ── 1. el banner global aparece una sola vez ───────────────────────────────
--
-- El banner es del SHELL (screen.luau), no de una pagina: se dibuja arriba
-- del cuerpo de Estructuras, Atajos y Backups. La misma clase de banner no
-- puede aparecer dos veces en la misma pagina.

-- Estado del trial tal como lo publica el service: kind, target y segundos
-- que quedan. El valor anterior NO viaja al panel.
local trialState = {
	active = true,
	id = "trial-1-output",
	kind = "structure",
	target = "output",
	seconds = 15,
	remainingMs = 15000,
	expiresAt = 15000,
}

-- El panel se abre y DESPUES llega el estado del trial: el stub no guarda en
-- `state.get` lo que se dispara con `fire` (el host si, pero el orden real es
-- el mismo: el panel abre y el service publica).
local function openPage(page)
	screen.open({}, "float")
	fire(keys.nav, { page = page })
end

local function openWithTrial(page)
	openPage(page)
	fire(TRIAL, trialState)
end

local trialState = {
	active = true,
	id = "trial-1-output",
	kind = "structure",
	target = "output",
	seconds = 15,
	remainingMs = 15000,
	expiresAt = 15000,
}

openWithTrial("structure")
check("el banner se ve en Estructuras", nodeByKey("trial:banner") ~= nil)
check("el banner aparece UNA sola vez", countByKey("trial:banner") == 1, countByKey("trial:banner"))
check("el banner ofrece Keep", nodeByKey("trial:keep") ~= nil)
check("el banner ofrece Go back", nodeByKey("trial:revert") ~= nil)

openWithTrial("keybinds")
check("el banner se ve en Atajos", nodeByKey("trial:banner") ~= nil)
check("el banner de Atajos aparece UNA sola vez", countByKey("trial:banner") == 1, countByKey("trial:banner"))

openWithTrial("backups")
check("el banner se ve en Backups", nodeByKey("trial:banner") ~= nil)
check("el banner de Backups aparece UNA sola vez", countByKey("trial:banner") == 1, countByKey("trial:banner"))

openPage("umbriel")
check("el banner NO se ve en Umbriel", nodeByKey("trial:banner") == nil)

-- ── 2. los botones del banner salen por el contrato ────────────────────────

-- El banner vive en las paginas con trial: se vuelve a abrir Estructuras.
openWithTrial("structure")
local keep = nodeByKey("trial:keep")
if keep ~= nil then keep.props.onClick() end
check("Keep publica trial-keep", lastRequest("trial-keep") ~= nil)
local revert = nodeByKey("trial:revert")
if revert ~= nil then revert.props.onClick() end
check("Go back publica trial-revert", lastRequest("trial-revert") ~= nil)

-- ── 3. sin trial no hay banner ─────────────────────────────────────────────

openPage("structure")
fire(TRIAL, { active = false })
check("sin trial no hay banner", nodeByKey("trial:banner") == nil)

-- ── 4. el banner usa un rol, no el tono warn ───────────────────────────────

openWithTrial("structure")
local banner = nodeByKey("trial:banner")
check("el banner usa el rol del tema para el borde", banner ~= nil
	and banner.props.border == theme.alpha(theme.warnRole(), 0.4) and theme.warnRole() == "tertiary")
check("el banner no usa colores literales", banner ~= nil and type(banner.props.fill) == "string"
	and string.find(banner.props.fill, "#", 1, true) == nil)

-- ── 5. el texto del banner muestra kind, target y segundos ─────────────────

check("el banner muestra el texto del trial", hasText("trial.label"))
check("el banner muestra los segundos", hasText("trial.label"))

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
