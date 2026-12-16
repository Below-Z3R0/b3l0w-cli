--!strict
-- Identidad del plugin y claves de estado: una sola fuente para los ids.
--
-- Las claves las publica el service y las leen el panel, el widget y el
-- service; si cada uno escribe el string a mano, una typo parte el IPC en
-- silencio.

local M = {}

-- Id del plugin: el prefijo de las entradas y del prefijo de las claves.
M.id = "b3l0w/net"
-- Entradas de panel declaradas en plugin.toml.
M.panel = "b3l0w/net:panel"
M.float = "b3l0w/net:float"

-- Claves de estado publicadas por el service.
M.state = "b3l0w_net_state"
M.status = "b3l0w_net_status"
M.request = "b3l0w_net_request"
M.screen = "b3l0w_net_screen"
M.netcheck = "b3l0w_net_netcheck"
M.ping = "b3l0w_net_ping"
M.exit_nodes = "b3l0w_net_exit_nodes"

-- Persistencia: archivo y versión del snapshot.
M.snapshot_file = "snapshot.json"
M.snapshot_version = 1

return M
