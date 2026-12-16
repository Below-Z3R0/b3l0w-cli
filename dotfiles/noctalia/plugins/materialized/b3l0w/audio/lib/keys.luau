--!strict
-- Identidad, claves de estado y acciones del plugin en un solo lugar.
-- Si cambia el slug o una clave de `noctalia.state`, se cambia acá y no en
-- panel, service y widget: el contrato queda en una tabla.

local M = {}

-- El id del plugin: el de `plugin.toml`.
M.id = "b3l0w/audio"

-- Las claves de `noctalia.state`: el service publica el snapshot en `state`
-- y escucha los pedidos en `request`.
M.state = "b3l0w_audio_state"
M.request = "b3l0w_audio_request"

-- Los ids de panel que declara el manifest. El host es dueño del tamaño, así
-- que compacto y flotante son DOS entradas y se elige una al abrir.
M.panels = {
	compact = "b3l0w/audio:panel",
	float = "b3l0w/audio:float",
}

-- Las 24 acciones del contrato panel -> service. La lista es la MISMA que la
-- tabla `ACTIONS` del service: el spec la cuenta y el panel publica el nombre.
M.actions = {
	"refresh",
	"set_default",
	"set_volume",
	"toggle_mute",
	"mute_all",
	"set_codec",
	"set_profile",
	"apply_profile",
	"apply_profile_codec",
	"set_channel_volume",
	"set_balance",
	"set_module",
	"bt_connect",
	"bt_disconnect",
	"set_stream_volume",
	"move_stream",
	"move_streams",
	"pin_default",
	"unpin_default",
	"cycle_output",
	"cycle_input",
	"volume_up",
	"volume_down",
	"open_settings",
}

-- Índice inverso: nombre de acción -> true (para validar de O(1)).
local actionSet: { [string]: boolean } = {}
M.actionSet = actionSet
for _, action in ipairs(M.actions) do
	actionSet[action] = true
end

-- El id del panel según el modo pedido.
function M.panelId(mode: string): string
	if mode == "float" then
		return M.panels.float
	end
	return M.panels.compact
end

-- ¿El nombre es una de las 24 acciones?
function M.isAction(name: string): boolean
	return M.actionSet[name] == true
end

return M
