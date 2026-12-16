--!strict
-- Router de contenido: qué vista se dibuja para la pantalla activa.
--
-- El engine arma el contexto `C` y le pasa acá. Este módulo sólo decide:
-- `S.screen` → vista. Cada vista devuelve su nodo; el engine es el único
-- dentro de la pantalla que llama a `panel.render` (el mini es otra entry).

local feed = require("./views/feed.luau")
local search = require("./views/search.luau")
local queue = require("./views/queue.luau")
local settings = require("./views/settings.luau")
local library = require("./views/library.luau")
local discover = require("./views/discover.luau")

local M: any = {}

-- Los tipos de biblioteca, como en el cliente real.
local LIBRARY_SCREENS: { [string]: boolean } = {
	library = true,
	playlists = true,
	songs = true,
	albums = true,
	artists = true,
	profiles = true,
	podcasts = true,
}

function M.build(C: any): any
	local screen = C.S.screen
	if screen == "queue" then
		return queue.build(C, { emptyState = feed.emptyState })
	elseif screen == "search" then
		return search.build(C, {
			feedView = function()
				return feed.build(C, { kind = "search" })
			end,
		})
	elseif LIBRARY_SCREENS[screen] then
		return library.build(C, {})
	elseif screen == "settings" then
		return settings.build(C, {})
	elseif screen == "discover" or screen == "offline" then
		return discover.build(C, {})
	end
	return feed.build(C, { kind = screen })
end

return M
