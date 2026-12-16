-- Entry del panel compacto de b3l0w/audio (640 px).
--
-- El host es dueño del tamaño: el manifest declara este panel. El código NO
-- puede deducir el ancho del setting `panel_mode` (que elige qué entry abre el
-- widget): si el usuario abre el otro entry desde el launcher, el cálculo de
-- anchos daba en la cara. Por eso el entry pasa su modo explícitamente.
--
-- `require` ejecuta el módulo en su propio ámbito, así que las funciones de
-- ciclo de vida viven en `lib/screen.luau`: este entry las publica como
-- GLOBALS.

local screen = require("./lib/screen.luau")

function onOpen(context: any): ()
	screen.open(context, "compact")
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
