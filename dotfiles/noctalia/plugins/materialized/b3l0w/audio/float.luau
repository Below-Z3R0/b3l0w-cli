-- Entry del panel flotante de b3l0w/audio (1120 px).
--
-- El modo se lo pasa el entry: el host no lo dice por el contexto de
-- `onOpen`, y deducirlo del setting `panel_mode` daba anchos incorrectos
-- cuando se abría este entry desde el launcher.

local screen = require("./lib/screen.luau")

function onOpen(context: any): ()
	screen.open(context, "float")
end

function onClose(): ()
	screen.close()
end

function onConfigChanged(): ()
	screen.configChanged()
end

function onFrameTick(delta: number): ()
	screen.frameTick(delta)
end
