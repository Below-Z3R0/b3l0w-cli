--!strict
-- Keybinds y global shortcuts de Umbriel (B4): modelo PURO sobre los dos
-- mapas del TOML. No toca `ui`, `noctalia` ni el host, y no escribe nada:
-- recibe el mapa y devuelve uno nuevo.
--
-- Formas reales del schema:
--   keybinds.<chord>          string_or_table
--   keybinds.<chord>.action   string
--   keybinds.<chord>.submap   string
--   keybinds.<chord>.repeat|release|allow_when_*   bool
--   keybinds.<chord>.cooldown_ms                   int
--   global_shortcuts.<app>.<id>                    string
--
-- Un valor en forma corta (`"Mod+T" = "action"`) se normaliza a tabla al
-- guardar: es la misma semantica y `string_or_table` acepta las dos. Lo que el
-- schema no conoce NO se pierde: viaja en `extra` del borrador y vuelve en
-- `toMap`.

local M = {}

local DEFAULT_SUBMAP = "default"

-- Flags que el editor expone, en orden de presentacion. El label sale de i18n
-- (`umbriel.keybinds.flag.<key>`), no de una lista duplicada en la vista.
-- `default` es el del schema: un flag en su default NO se escribe, asi el TOML
-- queda como lo escribio el usuario. `release` es un string con `format =
-- action`: la accion que corre al soltar la tecla, no un booleano.
local FLAGS: { any } = {
	{ key = "repeat", kind = "bool", default = true },
	{ key = "release", kind = "string" },
	{ key = "cooldown_ms", kind = "int", min = 0, max = 3600000, default = 0 },
	{ key = "allow_when_inhibited", kind = "bool", default = false },
	{ key = "allow_when_locked", kind = "bool", default = false },
}
M.FLAGS = FLAGS

local KNOWN = {
	action = true,
	submap = true,
	["repeat"] = true,
	cooldown_ms = true,
	release = true,
	allow_when_inhibited = true,
	allow_when_locked = true,
}

local function trim(text: string): string
	return (string.match(text, "^%s*(.-)%s*$")) or text
end

function M.trim(text: any): string
	if type(text) ~= "string" then return "" end
	return trim(text)
end

function M.clone(value: any): any
	if type(value) ~= "table" then return value end
	local out: any = {}
	for key, child in pairs(value) do out[key] = M.clone(child) end
	return out
end

-- Submapa canonico: vacio y ausente son el submapa por defecto.
function M.submapKey(value: any): string
	if type(value) ~= "string" then return DEFAULT_SUBMAP end
	local text = trim(value)
	if text == "" then return DEFAULT_SUBMAP end
	return text
end

function M.isDefaultSubmap(value: any): boolean
	return M.submapKey(value) == DEFAULT_SUBMAP
end

-- Comparacion de chords y submaps: Umbriel parsea modificadores sin distinguir
-- mayusculas, asi que `Mod+T` y `mod+t` son el MISMO atajo y el conflicto se
-- detecta igual. El texto original se conserva para escribir.
local function fold(text: string): string
	return string.lower(trim(text))
end

-- ── keybinds ────────────────────────────────────────────────────────────────

-- Documento editable: entradas normalizadas por chord + valores que no son ni
-- string ni tabla (se preservan tal cual y no se listan).
function M.document(raw: any): any
	local doc: any = { entries = {}, opaque = {} }
	if type(raw) ~= "table" then return doc end
	for chord, value in pairs(raw) do
		if type(chord) == "string" then
			local kind = type(value)
			if kind == "string" then
				doc.entries[chord] = { action = value }
			elseif kind == "table" then
				doc.entries[chord] = M.clone(value)
			else
				doc.opaque[chord] = value
			end
		end
	end
	return doc
end

-- Mapa plano para el `set`: entradas + lo que no se listo, sin perder nada.
function M.toMap(doc: any): any
	local out: any = {}
	if type(doc) ~= "table" then return out end
	for chord, value in pairs(doc.opaque or {}) do out[chord] = value end
	for chord, entry in pairs(doc.entries or {}) do
		if type(chord) == "string" and chord ~= "" and type(entry) == "table" then
			out[chord] = M.clone(entry)
		end
	end
	return out
end

function M.count(doc: any): number
	local count = 0
	if type(doc) ~= "table" then return 0 end
	for _ in pairs(doc.entries or {}) do count += 1 end
	return count
end

-- Lista ordenada: submapa (default primero) y despues chord alfabetico.
function M.list(doc: any): { any }
	local out: { any } = {}
	if type(doc) ~= "table" then return out end
	for chord, entry in pairs(doc.entries or {}) do
		local submap = M.submapKey((type(entry) == "table") and entry.submap or nil)
		local action = (type(entry) == "table" and type(entry.action) == "string") and entry.action or ""
		table.insert(out, { chord = chord, action = action, submap = submap, entry = entry })
	end
	table.sort(out, function(a: any, b: any): boolean
		if a.submap ~= b.submap then
			if a.submap == DEFAULT_SUBMAP then return true end
			if b.submap == DEFAULT_SUBMAP then return false end
			return a.submap < b.submap
		end
		return a.chord < b.chord
	end)
	return out
end

-- Lista agrupada por submapa: el default primero, despues alfabetico.
function M.groups(doc: any): { any }
	local order: { string } = {}
	local buckets: { [string]: { any } } = {}
	for _, row in ipairs(M.list(doc)) do
		local name = row.submap
		if buckets[name] == nil then
			buckets[name] = {}
			table.insert(order, name)
		end
		table.insert(buckets[name], row)
	end
	local out: { any } = {}
	for _, name in ipairs(order) do
		table.insert(out, { name = name, entries = buckets[name] })
	end
	return out
end

function M.submaps(doc: any): { string }
	local out: { string } = { DEFAULT_SUBMAP }
	local seen: { [string]: boolean } = { [DEFAULT_SUBMAP] = true }
	for _, group in ipairs(M.groups(doc)) do
		if not seen[group.name] then
			seen[group.name] = true
			table.insert(out, group.name)
		end
	end
	return out
end

function M.entry(doc: any, chord: any): any?
	if type(doc) ~= "table" or type(chord) ~= "string" then return nil end
	return (doc.entries or {})[chord]
end

-- Chord que ya ocupa ese submapa, sin contar el que se esta editando
-- (`skipChord`). Devuelve el chord original, no la version en minusculas.
function M.conflict(doc: any, chord: any, submap: any, skipChord: any): string?
	if type(chord) ~= "string" then return nil end
	local wanted = fold(chord)
	if wanted == "" then return nil end
	local wantedSubmap = fold(M.submapKey(submap))
	local skip = type(skipChord) == "string" and skipChord or nil
	for _, row in ipairs(M.list(doc)) do
		if row.chord ~= skip and fold(row.chord) == wanted and fold(row.submap) == wantedSubmap then
			return row.chord
		end
	end
	return nil
end

-- Borrador del formulario: campos conocidos + `extra` (lo que no es de B4).
function M.draftOf(chord: string, entry: any): any
	local draft: any = {
		chord = chord,
		action = "",
		submap = "",
		flags = { ["repeat"] = true, release = "", cooldown_ms = 0, allow_when_inhibited = false, allow_when_locked = false },
		extra = {},
	}
	if type(entry) ~= "table" then return draft end
	if type(entry.action) == "string" then draft.action = entry.action end
	if type(entry.submap) == "string" and trim(entry.submap) ~= "" then draft.submap = trim(entry.submap) end
	for _, flag in ipairs(M.FLAGS) do
		local value = entry[flag.key]
		if flag.kind == "bool" then
			-- Ausente = default del schema (`repeat` default es true): un
			-- `value == true` a secas dejaria todos los repetibles en false.
			if type(value) == "boolean" then
				draft.flags[flag.key] = value
			else
				draft.flags[flag.key] = flag.default == true
			end
		elseif flag.kind == "int" then
			if type(value) == "number" then draft.flags[flag.key] = math.floor(value) end
		elseif type(value) == "string" then
			draft.flags[flag.key] = value
		end
	end
	for key, value in pairs(entry) do
		if type(key) == "string" and not KNOWN[key] then draft.extra[key] = M.clone(value) end
	end
	return draft
end

function M.newDraft(submap: any): any
	local draft = M.draftOf("", nil)
	draft.submap = M.isDefaultSubmap(submap) and "" or tostring(submap or "")
	return draft
end

-- Entrada TOML del borrador: los flags en false y el cooldown vacio se omiten
-- (asi el TOML no se llena de `repeat = false`), y `extra` vuelve intacto.
function M.entryOf(draft: any): any
	local out: any = {}
	if type(draft) ~= "table" then return out end
	for key, value in pairs(draft.extra or {}) do
		if not KNOWN[key] then out[key] = M.clone(value) end
	end
	out.action = M.trim(draft.action)
	if not M.isDefaultSubmap(draft.submap) then out.submap = M.trim(tostring(draft.submap or "")) end
	local flags = draft.flags or {}
	for _, flag in ipairs(M.FLAGS) do
		local value = flags[flag.key]
		if flag.kind == "bool" then
			if type(value) == "boolean" and value ~= (flag.default == true) then
				out[flag.key] = value
			end
		elseif flag.kind == "int" then
			if type(value) == "number" and value > (flag.default or 0) then
				out[flag.key] = math.floor(value)
			end
		else
			local text = M.trim(value)
			if text ~= "" then out[flag.key] = text end
		end
	end
	return out
end

-- (ok, clave i18n del error, argumento). No llama a nadie: la vista decide.
function M.validate(doc: any, draft: any, skipChord: any): (boolean, string?, string?)
	if type(draft) ~= "table" then return false, "umbriel.keybinds.error.chord", nil end
	local chord = M.trim(draft.chord)
	if chord == "" then return false, "umbriel.keybinds.error.chord", nil end
	if M.trim(draft.action) == "" then return false, "umbriel.keybinds.error.action", nil end
	local clash = M.conflict(doc, chord, draft.submap, skipChord)
	if clash ~= nil then return false, "umbriel.keybinds.error.conflict", clash end
	return true, nil, nil
end

-- Guarda el borrador (alta o edicion). `skipChord` es el chord original: si
-- cambio, la clave vieja desaparece. Devuelve (documento nuevo, ok, error).
function M.put(doc: any, draft: any, skipChord: any): (any, boolean, string?, string?)
	local ok, errKey, arg = M.validate(doc, draft, skipChord)
	if not ok then return doc, false, errKey, arg end
	local chord = M.trim(draft.chord)
	local out = M.document(M.toMap(doc))
	local skip = type(skipChord) == "string" and skipChord or nil
	if skip ~= nil and skip ~= chord then out.entries[skip] = nil end
	out.entries[chord] = M.entryOf(draft)
	return out, true, nil, nil
end

function M.remove(doc: any, chord: any): any
	if type(doc) ~= "table" or type(chord) ~= "string" then return doc end
	local out = M.document(M.toMap(doc))
	out.entries[chord] = nil
	return out
end

-- ── global shortcuts ───────────────────────────────────────────────────────

-- Documento: `entries` es una lista plana {app, id, chord} y `opaque` conserva
-- una app cuyo valor no es tabla (no se lista ni se toca).
function M.globalDocument(raw: any): any
	local doc: any = { entries = {}, opaque = {} }
	if type(raw) ~= "table" then return doc end
	for app, value in pairs(raw) do
		if type(app) == "string" then
			if type(value) == "table" then
				for id, chord in pairs(value) do
					if type(id) == "string" and type(chord) == "string" then
						table.insert(doc.entries, { app = app, id = id, chord = chord })
					end
				end
			else
				doc.opaque[app] = value
			end
		end
	end
	table.sort(doc.entries, function(a: any, b: any): boolean
		if a.app ~= b.app then return a.app < b.app end
		return a.id < b.id
	end)
	return doc
end

function M.globalToMap(doc: any): any
	local out: any = {}
	if type(doc) ~= "table" then return out end
	for app, value in pairs(doc.opaque or {}) do out[app] = value end
	for _, row in ipairs(doc.entries or {}) do
		local app = row.app
		local bucket = out[app]
		if type(bucket) ~= "table" then
			bucket = {}
			out[app] = bucket
		end
		bucket[row.id] = row.chord
	end
	return out
end

function M.globalCount(doc: any): number
	if type(doc) ~= "table" then return 0 end
	return #(doc.entries or {})
end

function M.globalGroups(doc: any): { any }
	local out: { any } = {}
	if type(doc) ~= "table" then return out end
	local current: any = nil
	for _, row in ipairs(doc.entries or {}) do
		if current == nil or current.app ~= row.app then
			current = { app = row.app, entries = {} }
			table.insert(out, current)
		end
		table.insert(current.entries, row)
	end
	return out
end

function M.globalNewDraft(): any
	return { app = "", id = "", chord = "", originalApp = nil, originalId = nil }
end

function M.globalDraftOf(row: any): any
	if type(row) ~= "table" then return M.globalNewDraft() end
	return {
		app = tostring(row.app or ""),
		id = tostring(row.id or ""),
		chord = tostring(row.chord or ""),
		originalApp = row.app,
		originalId = row.id,
	}
end

-- Un app+id repetido pisaria la entrada existente: se rechaza antes de escribir.
function M.globalConflict(doc: any, draft: any): boolean
	if type(doc) ~= "table" or type(draft) ~= "table" then return false end
	local app = M.trim(draft.app)
	local id = M.trim(draft.id)
	if app == "" or id == "" then return false end
	for _, row in ipairs(doc.entries or {}) do
		local same = row.app == app and row.id == id
		local isOriginal = row.app == draft.originalApp and row.id == draft.originalId
		if same and not isOriginal then return true end
	end
	return false
end

function M.globalValidate(doc: any, draft: any): (boolean, string?, string?)
	if type(draft) ~= "table" then return false, "umbriel.keybinds.error.app", nil end
	if M.trim(draft.app) == "" then return false, "umbriel.keybinds.error.app", nil end
	if M.trim(draft.id) == "" then return false, "umbriel.keybinds.error.id", nil end
	if M.trim(draft.chord) == "" then return false, "umbriel.keybinds.error.chord", nil end
	if M.globalConflict(doc, draft) then
		return false, "umbriel.keybinds.error.globalConflict", M.trim(draft.app) .. "." .. M.trim(draft.id)
	end
	return true, nil, nil
end

function M.globalPut(doc: any, draft: any): (any, boolean, string?, string?)
	local ok, errKey, arg = M.globalValidate(doc, draft)
	if not ok then return doc, false, errKey, arg end
	local app = M.trim(draft.app)
	local id = M.trim(draft.id)
	local chord = M.trim(draft.chord)
	local out = M.globalDocument(M.globalToMap(doc))
	local kept: { any } = {}
	for _, row in ipairs(out.entries) do
		local isOld = type(draft.originalApp) == "string" and row.app == draft.originalApp
			and row.id == draft.originalId
		if not isOld then table.insert(kept, row) end
	end
	table.insert(kept, { app = app, id = id, chord = chord })
	out.entries = kept
	table.sort(out.entries, function(a: any, b: any): boolean
		if a.app ~= b.app then return a.app < b.app end
		return a.id < b.id
	end)
	-- Un hueco vacio (ultima entrada de la app) no se deja como tabla vacia:
	-- `global_shortcuts.<app> = {}` no aporta nada y confunde la relectura.
	local hasApp = false
	for _, row in ipairs(out.entries) do
		if row.app == app then hasApp = true end
	end
	if not hasApp then out.opaque[app] = nil end
	return out, true, nil, nil
end

function M.globalRemove(doc: any, app: any, id: any): any
	if type(doc) ~= "table" or type(app) ~= "string" or type(id) ~= "string" then return doc end
	local out = M.globalDocument(M.globalToMap(doc))
	local kept: { any } = {}
	for _, row in ipairs(out.entries) do
		if not (row.app == app and row.id == id) then table.insert(kept, row) end
	end
	out.entries = kept
	return out
end

return M
