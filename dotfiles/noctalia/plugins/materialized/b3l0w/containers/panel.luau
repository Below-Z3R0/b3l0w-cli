--!strict
-- Entry del panel compacto: wrapper fino sobre el núcleo compartido.
-- El modo se pasa al montar; el tamaño lo declara el manifest
-- (`width = 760`, `height = "content"`, `max_height = 720`).

local screen = require("./lib/screen.luau")

-- Estado de la vista: el entry vive después del onClose, así que el
-- repintado por cambio de settings sólo aplica con el panel abierto.
local abierto = false
local contexto: any = nil

function onOpen(context: any): ()
	contexto = context
	abierto = true
	screen.open(context, "compact")
end

function onClose(): ()
	abierto = false
	screen.close()
end

-- `density`, `glyph` y `open_url_on_click` se leen en el render: sin este
-- handler el cambio se aplica recién en el próximo status del service.
-- El núcleo compartido (lib/screen.luau) no exporta un render() propio:
-- se repinta reabriendo el panel con el contexto guardado.
function onConfigChanged(): ()
	if not abierto then
		return
	end
	screen.open(contexto, "compact")
end

function onKey(chord: string, pressed: boolean): ()
	screen.key(chord, pressed)
end

function onFrameTick(delta: number): ()
	screen.frameTick(delta)
end
