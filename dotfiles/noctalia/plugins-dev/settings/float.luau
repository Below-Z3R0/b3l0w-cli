--!strict
-- Entry del panel flotante (1100x700). El shell vive en lib/screen.luau; aca
-- solo se cablean los callbacks del host.

local screen = require("./lib/screen.luau")

function onOpen(context: any): ()
	screen.open(context, "float")
end

function onClose(): ()
	screen.close()
end

function onKey(chord: string, pressed: boolean): ()
	-- El ruteo vive en el shell (lib/screen.luau): el panel decide si la
	-- pulsacion arma el chord o si Escape cierra el panel.
	screen.onKey(chord, pressed)
end

function onConfigChanged(): ()
	screen.configChanged()
end
