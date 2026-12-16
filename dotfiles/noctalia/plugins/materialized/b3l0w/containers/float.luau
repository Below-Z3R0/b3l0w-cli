--!strict
-- Entry del panel flotante: el mismo núcleo que el compacto, con otro modo.
--
-- El host es dueño del tamaño: el manifest declara este panel con 1240×860.
-- El modo se pasa al montar (`open(context, "float")`); una variable de
-- módulo pisada por `open(context)` era la que dibujaba el flotante como
-- compacto.

local screen = require("./lib/screen.luau")

-- Estado de la vista: el entry vive después del onClose, así que el
-- repintado por cambio de settings sólo aplica con el panel abierto.
local abierto = false
local contexto: any = nil

function onOpen(context: any): ()
	contexto = context
	abierto = true
	screen.open(context, "float")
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
	screen.open(contexto, "float")
end

function onKey(chord: string, pressed: boolean): ()
	screen.key(chord, pressed)
end

function onFrameTick(delta: number): ()
	screen.frameTick(delta)
end
