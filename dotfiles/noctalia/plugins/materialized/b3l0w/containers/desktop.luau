--!strict
-- Entry del panel desktop: wrapper fino sobre el núcleo de lib/desktop.luau.
-- El host es dueño del tamaño (`width/height = "fill"` en el manifest); el
-- estado y la navegación viven en el módulo, no en globales del entry.

local desktop = require("./lib/desktop.luau")

function onOpen(context: any): ()
	desktop.open(context)
end

function onClose(): ()
	desktop.close()
end

function onKey(chord: string, pressed: boolean): ()
	desktop.key(chord, pressed)
end

function onFrameTick(delta: number): ()
	desktop.frameTick(delta)
end

function update(): ()
	desktop.update()
end

function onIpc(event: string, payload: any): ()
	desktop.ipc(event, payload)
end

-- FA-16: el host llama a este global cuando cambia un ajuste del plugin.
-- Sin handler, la vista sigue con los valores viejos hasta el próximo
-- refresco del service.
function onConfigChanged(): ()
	desktop.configChanged()
end
