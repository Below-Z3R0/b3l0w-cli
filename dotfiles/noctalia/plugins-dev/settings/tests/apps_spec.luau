--!nocheck
-- Spec del modelo de apps `.desktop` (P8c): parseo de Name/Exec, codigos de
-- campo, exclusiones (Hidden/NoDisplay/Type), dedupe por comando, orden,
-- tope de entradas, busqueda y seleccion.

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

local FIREFOX = [[[Desktop Entry]
Name=Firefox
Name[es]=Navegador Firefox
Comment=Web browser
Exec=firefox %u
Type=Application
Icon=firefox
Categories=Network;WebBrowser;
]]

local FOOT = [[[Desktop Entry]
Name=Foot Terminal
Exec=foot --app-id scratchpad-terminal %F
Type=Application
Terminal=false
]]

local HIDDEN = [[[Desktop Entry]
Name=Hidden App
Exec=hidden-bin
Type=Application
NoDisplay=true
]]

local HIDDEN2 = [[[Desktop Entry]
Name=Hidden Two
Exec=hidden2
Hidden=true
]]

local LINK = [[[Desktop Entry]
Name=Some Link
Exec=xdg-open https://example.com
Type=Link
]]

local NOEXEC = [[[Desktop Entry]
Name=Sin Comando
Type=Application
]]

local NONAME = [[[Desktop Entry]
Exec=/opt/foo/run %U --flag
Type=Application
]]

local MULTI = [[[Desktop Entry]
Name=Multi Field Codes
Exec=app --open %f --x %U --icon %i --name %c --k %k %%
Type=Application
]]

check("parsea Name y quita %u del Exec", (function()
	local e = appsModel.parse(FIREFOX, "firefox.desktop")
	return e ~= nil and e.name == "Firefox" and e.command == "firefox"
end)())
check("parsea el Exec con argumentos y %F", (function()
	local e = appsModel.parse(FOOT, "foot.desktop")
	return e ~= nil and e.name == "Foot Terminal" and e.command == "foot --app-id scratchpad-terminal"
end)())
check("NoDisplay se excluye", appsModel.parse(HIDDEN, "hidden.desktop") == nil)
check("Hidden se excluye", appsModel.parse(HIDDEN2, "hidden2.desktop") == nil)
check("Type distinto de Application se excluye", appsModel.parse(LINK, "link.desktop") == nil)
check("sin Exec se excluye", appsModel.parse(NOEXEC, "noexec.desktop") == nil)
check("sin Name usa el id", (function()
	local e = appsModel.parse(NONAME, "noname.desktop")
	return e ~= nil and e.name == "noname.desktop" and e.command == "/opt/foo/run --flag"
end)())
check("quita todos los codigos de campo", (function()
	local e = appsModel.parse(MULTI, "multi.desktop")
	return e ~= nil and e.command == "app --open --x --icon --name --k %", e and e.command
end)())
check("ignora secciones que no son Desktop Entry", (function()
	local text = "Name=Fantasma\nExec=ghost\n[Desktop Entry]\nName=Real\nExec=real\n"
	local e = appsModel.parse(text, "real.desktop")
	return e ~= nil and e.name == "Real" and e.command == "real"
end)())

-- ── collect: dedupe por comando, orden por nombre, tope ─────────────────────
local list = appsModel.collect({
	{ id = "z.desktop", text = FIREFOX },
	{ id = "b.desktop", text = FOOT },
	{ id = "dup.desktop", text = "Name=Otro Firefox\nExec=firefox\nType=Application\n" },
	{ id = "skip.desktop", text = HIDDEN },
})
check("collect deja dos entradas tras dedupe", #list == 2, #list)
check("collect ordena por nombre", list[1] ~= nil and list[2] ~= nil and list[1].name == "Firefox" and list[2].name == "Foot Terminal", list[1] and list[1].name)
check("collect conserva el primer comando duplicado", list[1] ~= nil and list[1].id == "z.desktop")

local many = {}
for i = 1, 420 do
	table.insert(many, { id = string.format("app%03d.desktop", i), text = string.format("[Desktop Entry]\nName=App %03d\nExec=bin%03d %%u\nType=Application\n", i, i) })
end
local capped = appsModel.collect(many)
check("collect respeta el tope de 400", #capped == appsModel.MAX_ENTRIES and #capped == 400, #capped)
local longText = "[Desktop Entry]\nName=Largo\nExec=largo\nType=Application\n" .. string.rep("# comentario\n", 10000)
check("parse no se rompe con un archivo largo", (function()
	local e = appsModel.parse(longText, "largo.desktop")
	return e ~= nil and e.name == "Largo" and e.command == "largo"
end)())

-- ── filtro, at, step, label ─────────────────────────────────────────────────
local filtered = appsModel.filter(list, "fire")
check("filtra por nombre", #filtered == 1 and filtered[1].name == "Firefox", #filtered)
local byCmd = appsModel.filter(list, "scratchpad terminal")
check("filtra por comando con varios terminos", #byCmd == 1 and byCmd[1].command == "foot --app-id scratchpad-terminal", #byCmd)
check("query vacia devuelve todo", #appsModel.filter(list, "") == 2)
check("at devuelve la entrada", appsModel.at(list, 2) ~= nil and appsModel.at(list, 2).name == "Foot Terminal")
check("step da la vuelta", appsModel.step(1, 2, -1) == 2 and appsModel.step(2, 2, 1) == 1)
check("label devuelve el comando", appsModel.label(list[1]) == "firefox")

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
