--!nonstrict
-- Escalón de 1900 px de la escalera. El ancho lo fija el manifiesto; este
-- entry sólo se lo pasa a la pantalla (el host no redimensiona un panel abierto).
local screen = require("./lib/screen.luau")

function onOpen(context: any): () screen.open(context, "compact", 1900, "panel_w1900") end
function onClose(): () screen.close() end
function onKey(chord: any, pressed: any): () screen.key(chord, pressed) end
function onFrameTick(delta: any): () screen.frameTick(delta) end
