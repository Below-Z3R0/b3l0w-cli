--!nocheck
-- Spec del modelo de atajos (B4): normalizacion del mapa, submapas, conflictos,
-- preservacion de campos desconocidos y global shortcuts. Sin host: solo el
-- modulo puro.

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

local K = umbKeybinds

-- ── 1. documento: forma corta, tabla y valores raros ───────────────────────

local raw = {
	["Mod+T"] = "spawn kitty",
	["Mod+E"] = { action = "spawn kitty -e yazi", ["repeat"] = false },
	["Mod+Q"] = { action = "close-window", submap = "resize", cooldown_ms = 250, b3l0w_extra = { nested = true } },
	["Mod+X"] = { action = "noop", release = "spawn notify-send up" },
	["Mod+Z"] = 7,
}

local doc = K.document(raw)
check("la forma corta se normaliza a tabla", doc.entries["Mod+T"].action == "spawn kitty", doc.entries["Mod+T"].action)
check("la tabla se conserva tal cual", doc.entries["Mod+E"]["repeat"] == false)
check("un valor que no es string ni tabla no se lista", doc.entries["Mod+Z"] == nil and doc.opaque["Mod+Z"] == 7)
check("el documento cuenta solo entradas", K.count(doc) == 4, K.count(doc))
check("document(nil) da un documento vacio", K.count(K.document(nil)) == 0)

local map = K.toMap(doc)
check("toMap devuelve el valor desconocido", map["Mod+Z"] == 7)
check("toMap conserva el campo desconocido del item", map["Mod+Q"].b3l0w_extra.nested == true)
check("toMap devuelve el mapa completo", map["Mod+T"].action == "spawn kitty" and map["Mod+E"].action == "spawn kitty -e yazi")

-- el documento original no se muta: toMap devuelve copias
map["Mod+T"].action = "otra"
check("toMap no comparte tablas con el documento", doc.entries["Mod+T"].action == "spawn kitty")

-- ── 2. submapas y agrupacion ───────────────────────────────────────────────

check("un submapa vacio es el default", K.submapKey("") == "default" and K.submapKey(nil) == "default")
check("isDefaultSubmap reconoce el default", K.isDefaultSubmap("  ") and not K.isDefaultSubmap("resize"))

local groups = K.groups(doc)
check("el default va primero", groups[1] ~= nil and groups[1].name == "default", groups[1] and groups[1].name)
check("hay un grupo por submapa", #groups == 2, #groups)
check("el submapa alternativo agrupa su entrada", groups[2].name == "resize" and #groups[2].entries == 1)
check("los chords del default salen ordenados", groups[1].entries[1].chord == "Mod+E", groups[1].entries[1].chord)
check("submaps lista default y el alternativo", (function()
	local list = K.submaps(doc)
	return list[1] == "default" and list[2] == "resize" and #list == 2
end)())

-- ── 3. conflictos ──────────────────────────────────────────────────────────

check("el mismo chord en el mismo submapa es conflicto", K.conflict(doc, "Mod+T", "", nil) == "Mod+T")
check("el conflicto no distingue mayusculas", K.conflict(doc, "mod+t", "", nil) == "Mod+T")
check("el mismo chord en otro submapa NO es conflicto", K.conflict(doc, "Mod+T", "resize", nil) == nil)
check("el propio chord editado no es conflicto", K.conflict(doc, "Mod+T", "", "Mod+T") == nil)
check("un chord libre no es conflicto", K.conflict(doc, "Mod+N", "", nil) == nil)
check("un chord vacio no es conflicto", K.conflict(doc, "   ", "", nil) == nil)

-- ── 4. validacion del borrador ─────────────────────────────────────────────

local draft = K.newDraft("")
check("el borrador nuevo arranca vacio", draft.chord == "" and draft.action == "" and draft.submap == "")
check("el borrador nuevo repite por defecto", draft.flags["repeat"] == true)
check("el submapa del borrador nuevo se puede fijar", K.newDraft("resize").submap == "resize")

local emptyOk, emptyKey = K.validate(doc, draft, nil)
check("un chord vacio no valida", emptyOk == false and emptyKey == "umbriel.keybinds.error.chord", emptyKey)

local noAction = K.draftOf("Mod+N", nil)
noAction.chord = "Mod+N"
local actionOk, actionKey = K.validate(doc, noAction, nil)
check("una accion vacia no valida", actionOk == false and actionKey == "umbriel.keybinds.error.action", actionKey)

local clash = K.draftOf("Mod+T", nil)
clash.chord = "Mod+T"
clash.action = "spawn x"
clash.submap = ""
local clashOk, clashKey, clashArg = K.validate(doc, clash, nil)
check("un chord duplicado no valida", clashOk == false and clashKey == "umbriel.keybinds.error.conflict", clashKey)
check("el conflicto lleva el chord ocupado", clashArg == "Mod+T", clashArg)

local okMove = K.draftOf("Mod+T", nil)
okMove.chord = "Mod+T"
okMove.action = "spawn x"
okMove.submap = "resize"
check("mover el chord a otro submapa valida", (K.validate(doc, okMove, "Mod+T")) == true)

-- ── 5. alta, edicion, renombre y borrado ───────────────────────────────────

local addDraft = K.draftOf("Mod+N", nil)
addDraft.chord = " Mod+N "
addDraft.action = " spawn kitty "
local added, addOk = K.put(doc, addDraft, nil)
check("agregar devuelve ok", addOk == true)
check("agregar recorta el chord y la accion", added.entries["Mod+N"].action == "spawn kitty", added.entries["Mod+N"].action)
check("agregar no toca las otras entradas", K.count(added) == 5, K.count(added))
check("el documento original sigue igual", K.count(doc) == 4)

local editDraft = K.draftOf("Mod+T", doc.entries["Mod+T"])
editDraft.action = "spawn alacritty"
local edited = K.put(doc, editDraft, "Mod+T")
check("editar cambia la accion", edited.entries["Mod+T"].action == "spawn alacritty")
check("editar conserva la cantidad", K.count(edited) == 4)

local renameDraft = K.draftOf("Mod+Y", doc.entries["Mod+T"])
renameDraft.action = "spawn kitty"
local renamed = K.put(doc, renameDraft, "Mod+T")
check("renombrar crea la clave nueva", renamed.entries["Mod+Y"] ~= nil)
check("renombrar borra la vieja", renamed.entries["Mod+T"] == nil)
check("renombrar conserva la cantidad", K.count(renamed) == 4)

local blocked, blockedOk = K.put(doc, clash, nil)
check("put rechaza un conflicto", blockedOk == false and K.count(blocked) == 4)

local removed = K.remove(doc, "Mod+E")
check("borrar quita la entrada", removed.entries["Mod+E"] == nil and K.count(removed) == 3)
check("borrar conserva los valores opacos", K.toMap(removed)["Mod+Z"] == 7)
check("borrar el ultimo deja un mapa valido", next(K.toMap(K.remove(K.document({ ["Mod+A"] = "x" }), "Mod+A"))) == nil)

-- ── 6. flags: se escriben solo los que no estan en su default ──────────────

local plain = K.draftOf("Mod+P", { action = "spawn kitty" })
local plainEntry = K.entryOf(plain)
check("repeat true no se escribe", plainEntry["repeat"] == nil)
check("cooldown 0 no se escribe", plainEntry.cooldown_ms == nil)
check("los allow_when en false no se escriben", plainEntry.allow_when_inhibited == nil and plainEntry.allow_when_locked == nil)
check("un release vacio no se escribe", plainEntry.release == nil)

plain.flags["repeat"] = false
plain.flags.cooldown_ms = 250
plain.flags.allow_when_locked = true
plain.flags.release = "spawn notify-send up"
local written = K.entryOf(plain)
check("repeat false si se escribe", written["repeat"] == false)
check("el cooldown si se escribe", written.cooldown_ms == 250)
check("allow_when_locked si se escribe", written.allow_when_locked == true)
check("el release se escribe como accion", written.release == "spawn notify-send up")

-- round trip: guardar y volver a leer el mismo item no cambia nada visible
local trip = K.draftOf("Mod+P", written)
check("el round trip conserva repeat false", trip.flags["repeat"] == false)
check("el round trip conserva el release", trip.flags.release == "spawn notify-send up")
check("el round trip conserva el cooldown", trip.flags.cooldown_ms == 250)

-- una entrada sin `repeat` hereda el default true del schema
local inherited = K.draftOf("Mod+R", { action = "zoom-in" })
check("sin repeat el borrador repite (default del schema)", inherited.flags["repeat"] == true)

-- el submapa default no se escribe
local defaultEntry = K.entryOf(plain)
check("el submapa default no se escribe", defaultEntry.submap == nil)
plain.submap = "resize"
check("un submapa propio si se escribe", K.entryOf(plain).submap == "resize")

-- ── 7. global shortcuts ────────────────────────────────────────────────────

local graw = {
	kitty = { terminal = "Mod+Shift+Return", web = "Mod+Shift+W" },
	firefox = { private = "Mod+Shift+P" },
	legacy = "Mod+Shift+L",
}
local gdoc = K.globalDocument(graw)
check("global cuenta las entradas", K.globalCount(gdoc) == 3, K.globalCount(gdoc))
check("una app con valor string queda opaca", gdoc.opaque["legacy"] == "Mod+Shift+L")
local gg = K.globalGroups(gdoc)
check("global agrupa por app", #gg == 2 and gg[1].app == "firefox", #gg)
check("global ordena por app y despues id", gg[2].app == "kitty" and gg[2].entries[1].id == "terminal")

local gmap = K.globalToMap(gdoc)
check("global toMap es anidado", gmap.kitty.terminal == "Mod+Shift+Return")
check("global toMap conserva la app opaca", gmap.legacy == "Mod+Shift+L")

local gdraft = K.globalNewDraft()
gdraft.app = "kitty"
gdraft.id = "terminal"
gdraft.chord = "Mod+Shift+T"
local conflictOk, conflictKey = K.globalValidate(gdoc, gdraft)
check("un app.id repetido no valida", conflictOk == false and conflictKey == "umbriel.keybinds.error.globalConflict", conflictKey)

gdraft.id = "notes"
local okGlobal, okKey = K.globalValidate(gdoc, gdraft)
check("un app.id nuevo si valida", okGlobal == true, okKey)

local gput, gputOk = K.globalPut(gdoc, gdraft)
check("globalPut agrega sin perder apps", gputOk == true and gput.entries[#gput.entries] ~= nil)
local gputMap = K.globalToMap(gput)
check("globalPut escribe bajo la app", gputMap.kitty.notes == "Mod+Shift+T")
check("globalPut conserva las otras entradas", gputMap.kitty.terminal == "Mod+Shift+Return" and gputMap.firefox.private == "Mod+Shift+P")

-- editar: cambia id y chord del mismo par original
local ged = K.globalDraftOf({ app = "kitty", id = "terminal", chord = "Mod+Shift+Return" })
ged.id = "shell"
ged.chord = "Mod+Shift+S"
local gedDoc = K.globalPut(gdoc, ged)
local gedMap = K.globalToMap(gedDoc)
check("globalPut renombra el id", gedMap.kitty.shell == "Mod+Shift+S")
check("globalPut borra el id viejo", gedMap.kitty.terminal == nil)

local emptyOk, emptyKey2 = K.validate(gdoc, { chord = "", action = "", submap = "" }, nil)
check("el borrador vacio no valida", emptyOk == false and emptyKey2 ~= nil)

local gremoved = K.globalRemove(gdoc, "kitty", "web")
check("globalRemove borra una entrada", K.globalCount(gremoved) == 2, K.globalCount(gremoved))
check("globalRemove deja la app con sus otras entradas", K.globalToMap(gremoved).kitty.terminal == "Mod+Shift+Return")

local lastOne = K.globalRemove(K.globalDocument({ kitty = { only = "Mod+1" } }), "kitty", "only")
check("borrar la ultima entrada deja un mapa vacio", next(K.globalToMap(lastOne)) == nil)
check("un global vacio se puede escribir", next(K.globalToMap(K.globalDocument({}))) == nil)

-- apps e ids desconocidos se preservan al escribir
check("globalPut preserva la app opaca", K.globalToMap(gput)["legacy"] == "Mod+Shift+L")

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
