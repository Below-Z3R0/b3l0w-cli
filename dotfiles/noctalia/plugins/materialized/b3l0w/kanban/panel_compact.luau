--!nonstrict
-- Entry compacto de b3l0w/kanban: fija el modo y delega en la pantalla.
local screen = require("./lib/screen.luau")

function onOpen(context: any): () screen.open(context, "compact") end
function onClose(): () screen.close() end
function onConfigChanged(): () screen.configChanged() end
function onFrameTick(delta: number): () screen.frameTick(delta) end
function onKey(chord: string, pressed: boolean): () screen.key(chord, pressed) end
