--!nonstrict
-- Entry flotante: el host declara 1180×880; la pantalla recibe el modo al montar.
local screen = require("./lib/screen.luau")

function onOpen(context: any): () screen.open(context, "float") end
function onClose(): () screen.close() end
function onKey(chord: string, pressed: boolean): () screen.key(chord, pressed) end
function onFrameTick(delta: number): () screen.frameTick(delta) end
function onConfigChanged(): () screen.configChanged() end
