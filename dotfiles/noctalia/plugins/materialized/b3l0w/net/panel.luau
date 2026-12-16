--!nonstrict
-- Entry compacto: el host declara 560×720; la pantalla recibe el modo al montar.
local screen = require("./lib/screen.luau")

function onOpen(context: any): () screen.open(context, "compact") end
function onClose(): () screen.close() end
function onKey(chord: string, pressed: boolean): () screen.key(chord, pressed) end
function onFrameTick(delta: number): () screen.frameTick(delta) end
function onConfigChanged(): () screen.configChanged() end
