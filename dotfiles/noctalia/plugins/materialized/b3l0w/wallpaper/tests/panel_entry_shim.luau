--!nocheck
-- Shim de los entries para el runner.
--
-- El host evalúa cada entry como script y resuelve `onOpen`/`onKey` como
-- GLOBALES. Los entries reales son wrappers de 12 líneas sobre
-- `lib/screen.luau`; acá se replican para poder montar compacto o flotante
-- desde el spec y disparar los watchers del service.

local SCREEN_MODE = "compact"
local SCREEN_WIDTH = 1500
local SCREEN_ENTRY = "panel"

function onOpen(context: any): ()
	screen.open(context, SCREEN_MODE, SCREEN_WIDTH, SCREEN_ENTRY)
end

function onClose(): ()
	screen.close()
end

function onKey(chord: any, pressed: any): ()
	screen.key(chord, pressed)
end

function onFrameTick(delta: any): ()
	screen.frameTick(delta)
end

-- Monta con el modo y el ancho que elige el caso (equivale al entry real).
function open_as(mode: any, width: any, entry: any): ()
	SCREEN_MODE = if mode == "float" then "float" else "compact"
	SCREEN_WIDTH = tonumber(width) or 1500
	SCREEN_ENTRY = tostring(entry or "panel")
	onOpen({})
end

-- Abre y luego dispara `wes_screen`, igual que el service con open_screen.
function open_options(id: any): ()
	open_as("compact", 1500, "panel")
	TEST.emit("wes_screen", { screen = "options", id = id })
end

function desired(): (string, number)
	return screen.desired()
end

function geometry(): any
	return screen.geometry()
end
