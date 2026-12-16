--!nonstrict
-- Entry flotante (1500x820, layer="follow"). El modo viaja al montar; nunca
-- se guarda en una variable que `open(context)` pueda pisar con nil.
local screen = require("./lib/screen.luau")

function onOpen(context: any): () screen.open(context, "float", 1500, "float") end
function onClose(): () screen.close() end
function onKey(chord: any, pressed: any): () screen.key(chord, pressed) end
function onFrameTick(delta: any): () screen.frameTick(delta) end
