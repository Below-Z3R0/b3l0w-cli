--!strict
-- Normalizacion de chords (B4b): la captura fisica entrega el texto que el
-- host entrego y el usuario lo escribe a mano. Este modulo es PURO: la misma
-- entrada da siempre la misma salida y no depende del host ni de la vista.
--
-- Reglas (el "por que" de cada una esta en settings/README.md):
--   - Orden de modificadores estable: Ctrl, Alt, Shift.
--   - Los modificadores se escriben con mayuscula inicial, como los usa el
--     host en sus propios atajos ("Ctrl+c", "Shift+ISO_Left_Tab").
--   - Sin espacios alrededor del "+".
--   - Teclas con nombre canonico: Return, Escape, Left, F5, space...
--   - Una letra o un digito van en minuscula: el host entrega el keysym
--     latino en minuscula y Umbriel no distingue mayusculas.
--   - Se rechazan los chords vacios, los que son solo modificadores y los
--     que traen Super (Mod): el host nunca entrega Super a un panel.
--
-- El modulo NO valida contra el schema de Umbriel: normaliza lo que se
-- capturo; la validacion de conflictos y de escritura sigue en `keybinds`.

local M = {}

-- Modificadores que el host puede entregar. Super es del compositor: nunca
-- llega a un panel, asi que un chord con Super se rechaza en vez de guardar
-- algo que el usuario no va a poder repetir.
local MODIFIER_ORDER: { string } = { "Ctrl", "Alt", "Shift" }
local MODIFIER_ALIASES: { [string]: string } = {
	ctrl = "Ctrl",
	control = "Ctrl",
	ctl = "Ctrl",
	alt = "Alt",
	option = "Alt",
	shift = "Shift",
}

-- Alias de nombres de tecla: el mismo caracter con otro nombre es el mismo
-- chord. La lista es corta a proposito: son los nombres que el host y
-- Umbriel usan.
local KEY_ALIASES: { [string]: string } = {
	esc = "Escape",
	escape = "Escape",
	del = "Delete",
	delete = "Delete",
	enter = "Return",
	["return"] = "Return",
	kp_enter = "KP_Enter",
	space = "space",
	spacebar = "space",
	left = "Left",
	right = "Right",
	up = "Up",
	down = "Down",
	tab = "Tab",
	iso_left_tab = "ISO_Left_Tab",
	shift_tab = "ISO_Left_Tab",
	backspace = "BackSpace",
	pgup = "Page_Up",
	page_up = "Page_Up",
	pgdown = "Page_Down",
	page_down = "Page_Down",
	home = "Home",
	["end"] = "End",
	insert = "Insert",
}

-- Teclas con nombre que NO son una letra suelta. Fuera de esta lista (y de
-- las letras y los digitos) el nombre no se reconoce: un chord con un nombre
-- raro viene de una pulsacion mal capturada, no de una tecla real.
local NAMED_KEYS: { [string]: boolean } = {
	Return = true,
	Escape = true,
	Tab = true,
	space = true,
	BackSpace = true,
	Delete = true,
	Insert = true,
	Home = true,
	End = true,
	Page_Up = true,
	Page_Down = true,
	Up = true,
	Down = true,
	Left = true,
	Right = true,
	ISO_Left_Tab = true,
	KP_Enter = true,
	Menu = true,
	Pause = true,
	Print = true,
	Scroll_Lock = true,
	Caps_Lock = true,
	Num_Lock = true,
}

local function isLetter(text: string): boolean
	if #text ~= 1 then return false end
	local byte = string.byte(text)
	return (byte >= 65 and byte <= 90) or (byte >= 97 and byte <= 122)
end

local function isDigit(text: string): boolean
	if #text ~= 1 then return false end
	local byte = string.byte(text)
	return byte >= 48 and byte <= 57
end

local function isFunctionKey(text: string): boolean
	if string.sub(text, 1, 1) ~= "F" then return false end
	local value = tonumber(string.sub(text, 2))
	if value == nil then return false end
	return value >= 1 and value <= 24 and value == math.floor(value)
end

-- Nombre canonico de la tecla final del chord.
local function canonicalKey(raw: string): string?
	local alias = KEY_ALIASES[string.lower(raw)]
	if alias ~= nil then return alias end
	if #raw == 1 then
		if isLetter(raw) or isDigit(raw) then return string.lower(raw) end
		-- Simbolos sueltos (punto, coma, guion) se conservan tal cual.
		return raw
	end
	if NAMED_KEYS[raw] then return raw end
	if isFunctionKey(raw) then return raw end
	return nil
end

-- Los tokens de un chord: modificadores y, al final, la tecla.
local function split(spec: string): { string }?
	local tokens: { string } = {}
	local start = 1
	while true do
		local plus = string.find(spec, "+", start, true)
		if plus == nil then
			local token = string.match(string.sub(spec, start), "^%s*(.-)%s*$") or ""
			if token == "" then return nil end
			table.insert(tokens, token)
			break
		end
		local token = string.match(string.sub(spec, start, plus - 1), "^%s*(.-)%s*$") or ""
		if token == "" then return nil end
		table.insert(tokens, token)
		start = plus + 1
	end
	return tokens
end

-- Chord normalizado, o nil si el texto no describe una tecla real.
-- `raw` es el texto que el host entrego o que el usuario escribio.
function M.normalize(raw: any): string?
	if type(raw) ~= "string" then return nil end
	local spec = string.match(raw, "^%s*(.-)%s*$") or ""
	if spec == "" then return nil end

	local tokens = split(spec)
	if tokens == nil then return nil end

	local seen: { [string]: boolean } = {}
	for index = 1, #tokens - 1 do
		local name = MODIFIER_ALIASES[string.lower(tokens[index])]
		if name == nil then return nil end
		seen[name] = true
	end

	local key = canonicalKey(tokens[#tokens])
	if key == nil then return nil end

	local out = ""
	for _, name in ipairs(MODIFIER_ORDER) do
		if seen[name] then out = out .. name .. "+" end
	end
	return out .. key
end

-- Un chord que es solo modificadores no se puede guardar: el usuario todavia
-- no aprieto ninguna tecla.
function M.isModifierOnly(raw: any): boolean
	if type(raw) ~= "string" then return false end
	local tokens = split(string.match(raw, "^%s*(.-)%s*$") or "")
	if tokens == nil then return false end
	if #tokens < 2 then return false end
	-- TODOS los tokens tienen que ser modificadores; si el ultimo es una tecla
	-- (Ctrl+t) el chord es valido, no "solo modificadores".
	for index = 1, #tokens do
		if MODIFIER_ALIASES[string.lower(tokens[index])] == nil then return false end
	end
	return true
end

-- Texto listo para mostrar en el formulario: el chord normalizado o el
-- texto crudo si no se pudo normalizar (para no perder lo que escribio el
-- usuario).
function M.display(raw: any): string
	if type(raw) ~= "string" then return "" end
	local normalized = M.normalize(raw)
	if normalized ~= nil then return normalized end
	return string.match(raw, "^%s*(.-)%s*$") or ""
end

return M
