--!nonstrict
-- Entry compacto base (1500 px). Toda la UI vive en lib/screen.luau: este
-- archivo sólo cablea los callbacks globales que resuelve el host.
local screen = require("./lib/screen.luau")

function onOpen(context: any): () screen.open(context, "compact", 1500, "panel") end
function onClose(): () screen.close() end
function onKey(chord: any, pressed: any): () screen.key(chord, pressed) end
function onFrameTick(delta: any): () screen.frameTick(delta) end
