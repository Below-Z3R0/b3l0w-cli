--!nocheck
-- Spec del modulo puro de acciones (B4c): parseo del help real de Umbriel,
-- busqueda del picker y helpers que usa la pagina (grupos, paso, indice).
--
-- El fixture son lineas COPIADAS del `umbriel msg --help` medido (219 lineas,
-- 194 acciones, 9 grupos): incluye las dos alineaciones que usa Umbriel (la
-- columna corta de `Apps`/`Overview` y la columna ancha de `Move & size`), el
-- encabezado `Usage:`, la prosa y el pie. Si el formato cambia, esto falla.

local ok = 0
local fallas = 0

local function check(nombre, cond, detalle)
	if cond then
		ok += 1
		return
	end
	fallas += 1
	print("FALLA: " .. nombre .. (detalle ~= nil and (" — " .. tostring(detalle)) or ""))
end

local A = actionList

local HELP = [[Usage: umbriel msg <action> [args...]

Send an action to the running compositor.
Arguments follow the action as separate words; `spawn` runs the remaining words as one shell command.
Available actions, grouped as the cheatsheet groups them:

Apps
  spawn <cmd...>           Run a command with a launch activation token
  spawn-floating <cmd...>  Run a command whose first window opens floating

Move & size
  column-center                                                                          Center the focused column in the viewport
  window-move-to <anchor> <x> <y> [--window <window-id>]                                 Move the floating window to an anchored position
  workspace-set-layout <scrolling|dwindle|master|stacking|toggle [mode1 mode2 ...]>       Set the active workspace's layout mode

Overview
  overview-close            Close the workspace overview or window spread
  overview-open [spread]    Open the workspace overview, or the window spread
  overview-toggle [spread]  Open or close the workspace overview, or the window spread

These actions also complete in bash, zsh, and fish: load `umbriel completions <shell>`.
]]

local parsed = A.parse(HELP)
local list = parsed.actions

-- ── 1. parseo: grupos, acciones y orden ────────────────────────────────────

check("el parseo devuelve ocho acciones", #list == 8, #list)
check("el parseo devuelve tres grupos", #parsed.groups == 3, #parsed.groups)
check("el primer grupo es Apps", parsed.groups[1].name == "Apps", parsed.groups[1].name)
check("el segundo grupo conserva el &", parsed.groups[2].name == "Move & size", parsed.groups[2].name)
check("el tercer grupo es Overview", parsed.groups[3].name == "Overview", parsed.groups[3].name)
check("Apps tiene dos acciones", #parsed.groups[1].entries == 2, #parsed.groups[1].entries)
check("Move & size tiene tres", #parsed.groups[2].entries == 3, #parsed.groups[2].entries)
check("el orden del help se conserva", list[1].name == "spawn" and list[3].name == "column-center", list[3].name)
check("el pie del help no es un grupo", (function()
	for _, group in ipairs(parsed.groups) do
		if string.find(group.name, "complete", 1, true) ~= nil then return false end
		if string.find(group.name, "Usage", 1, true) ~= nil then return false end
	end
	return true
end)())
check("la prosa no es un grupo", #parsed.groups == 3)
check("cada accion lleva su grupo", list[4].group == "Move & size", list[4].group)

-- ── 2. argumentos: `<...>`, `[...]`, varios y ninguno ──────────────────────

check("los argumentos de spawn se separan de la descripcion", list[1].args == "<cmd...>", list[1].args)
check("la descripcion de spawn queda entera", list[1].desc == "Run a command with a launch activation token", list[1].desc)
check("sin argumentos la descripcion es toda la cola", list[3].args == "" and list[3].desc == "Center the focused column in the viewport", list[3].args .. "|" .. list[3].desc)
check("dos argumentos con flag", list[4].args == "<anchor> <x> <y> [--window <window-id>]", list[4].args)
check("un argumento con espacios internos y pipes", list[5].args == "<scrolling|dwindle|master|stacking|toggle [mode1 mode2 ...]>", list[5].args)
check("el argumento opcional entre corchetes", list[7].args == "[spread]", list[7].args)
check("una accion de una palabra no arrastra descripcion", list[6].args == "" and list[6].desc == "Close the workspace overview or window spread", list[6].desc)

-- ── 3. entradas raras: no inventar ─────────────────────────────────────────

check("texto vacio no es error", #A.parse("").actions == 0)
check("nil no es error", #A.parse(nil).actions == 0)
check("un numero no es error", #A.parse(42).actions == 0)
check("sin grupos no hay acciones", #A.parse("Apps\n\nNada aca.\n").actions == 0)
check("un grupo sin acciones no se publica", #A.parse("Apps\n  spawn <cmd...>  Run\nVacio\n").groups == 1)
check("count tolera nil", A.count(nil) == 0)
check("count cuenta la lista", A.count(list) == 8, A.count(list))
check("at devuelve la accion pedida", A.at(list, 2).name == "spawn-floating", A.at(list, 2) and A.at(list, 2).name)
check("at fuera de rango es nil", A.at(list, 99) == nil and A.at(list, nil) == nil)

-- ── 4. busqueda: nombre, grupo, argumentos y descripcion ───────────────────

local function names(actions)
	local out = {}
	for _, action in ipairs(actions) do table.insert(out, action.name) end
	return table.concat(out, ",")
end

check("sin consulta devuelve todo", #A.filter(list, "") == 8, #A.filter(list, ""))
check("consulta nil devuelve todo", #A.filter(list, nil) == 8)
check("consulta de solo espacios devuelve todo", #A.filter(list, "   ") == 8)
check("busca por nombre", names(A.filter(list, "overview")) == "overview-close,overview-open,overview-toggle", names(A.filter(list, "overview")))
check("la busqueda ignora mayusculas", names(A.filter(list, "OVERVIEW")) == names(A.filter(list, "overview")))
check("busca por descripcion", names(A.filter(list, "spread")) == "overview-close,overview-open,overview-toggle", names(A.filter(list, "spread")))
check("busca por grupo", names(A.filter(list, "apps")) == "spawn,spawn-floating", names(A.filter(list, "apps")))
check("busca por argumento", names(A.filter(list, "[spread]")) == "overview-open,overview-toggle", names(A.filter(list, "[spread]")))
check("dos terminos se piden todos", names(A.filter(list, "window anchor")) == "window-move-to", names(A.filter(list, "window anchor")))
check("un termino que no esta vacia el resultado", #A.filter(list, "overview zzz") == 0)
check("sin coincidencias devuelve lista vacia", #A.filter(list, "kitty") == 0)
check("el filtro no muta la lista original", #list == 8 and #A.filter(list, "overview") == 3, #list)
check("el filtro tolera una lista nil", #A.filter(nil, "x") == 0)

-- ── 5. grupos filtrados y paso del resaltado ──────────────────────────────

local filtered = A.filter(list, "overview")
local groups = A.groups(filtered)
check("un solo grupo con coincidencias", #groups == 1, #groups)
check("el grupo conserva su nombre", groups[1].name == "Overview", groups[1].name)
check("el grupo trae sus tres entradas", #groups[1].entries == 3, #groups[1].entries)

local mixed = A.groups(A.filter(list, "o"))
local mixedNames = {}
for _, group in ipairs(mixed) do table.insert(mixedNames, group.name) end
check("los grupos van en el orden del help", table.concat(mixedNames, "|") == "Apps|Move & size|Overview", table.concat(mixedNames, "|"))
check("groups tolera nil", #A.groups(nil) == 0)
check("groups tolera lista vacia", #A.groups({}) == 0)

check("step baja uno", A.step(1, 8, 1) == 2, A.step(1, 8, 1))
check("step sube uno", A.step(2, 8, -1) == 1, A.step(2, 8, -1))
check("step da la vuelta al final", A.step(8, 8, 1) == 1, A.step(8, 8, 1))
check("step da la vuelta al principio", A.step(1, 8, -1) == 8, A.step(1, 8, -1))
check("step con lista vacia es cero", A.step(1, 0, 1) == 0, A.step(1, 0, 1))
check("step con indice invalido arranca en uno", A.step(nil, 8, 1) == 2, A.step(nil, 8, 1))
check("step con indice fuera de rango no rompe", A.step(99, 8, 1) == 2, A.step(99, 8, 1))

check("label es el nombre de la accion", A.label(list[1]) == "spawn", A.label(list[1]))
check("label tolera nil", A.label(nil) == "")

-- ── 6. parseo por tramos (lo que hace el service en update) ───────────────
-- El callback de `runAsync` tiene ~1 ms de CPU y el help real tarda 2,1 ms:
-- el service reparte el texto en tramos y los junta. El resultado tiene que
-- ser IDENTICO al parseo de una sola pasada.

local lines = A.lines(HELP)
check("lines separa el help en lineas", #lines == 21, #lines)
check("lines tolera nil", #A.lines(nil) == 0)
check("lines no deja una linea vacia al final", lines[#lines] ~= "", lines[#lines])

local function byParts(size)
	local acc = { groups = {}, actions = {} }
	local current = nil
	local index = 1
	while index <= #lines do
		local last = index + size - 1
		if last > #lines then last = #lines end
		local part = A.chunk(lines, index, last, current)
		current = part.current
		A.merge(acc, part)
		index = last + 1
	end
	return acc
end

for _, size in ipairs({ 1, 2, 3, 7, 40 }) do
	local acc = byParts(size)
	check("el parseo por tramos de " .. size .. " da las mismas acciones", #acc.actions == #parsed.actions, #acc.actions)
	check("el parseo por tramos de " .. size .. " respeta el orden", acc.actions[1].name == "spawn" and acc.actions[8].name == "overview-toggle", acc.actions[8] and acc.actions[8].name)
	check("el parseo por tramos de " .. size .. " conserva los grupos", #acc.groups == 3, #acc.groups)
	check("el parseo por tramos de " .. size .. " no pierde argumentos", acc.actions[5].args == list[5].args, acc.actions[5].args)
end

-- Un tramo que arranca dentro de un grupo hereda el grupo abierto.
local appLines = A.chunk(lines, 8, 9, "Apps")
check("un tramo hereda el grupo abierto", appLines.actions[1].group == "Apps", appLines.actions[1].group)
local orphan = A.chunk(lines, 8, 9, nil)
check("sin grupo abierto el tramo no inventa acciones", #orphan.actions == 0, #orphan.actions)
check("chunk tolera lineas nil", (function()
	local part = A.chunk({}, 1, 5, nil)
	return #part.actions == 0 and #part.groups == 0
end)())
check("merge tolera un tramo nil", (function()
	local acc = { groups = {}, actions = {} }
	A.merge(acc, nil)
	return #acc.actions == 0
end)())

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
