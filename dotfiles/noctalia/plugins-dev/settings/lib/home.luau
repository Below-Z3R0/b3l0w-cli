--!strict
-- Catalogo de la home: 13 tarjetas que abren las apps del sistema, la tienda
-- b3l0w (016) y las paginas de Red (P2), Audio (P3), Sunshine y Tailscale
-- (P7). Shelly es una app externa; la tienda, Red, Audio, Sunshine y
-- Tailscale son paginas propias.
-- Modulo puro: `build(C)` recibe el traductor y devuelve las tarjetas ya
-- resueltas. Los targets son los ids; el service los valida contra su allowlist.

local M = {}

-- Una sola lista: el orden de la grilla (13 tarjetas, 2 columnas x 7 filas) es este.
M.CARDS = {
	{ id = "kitty", icon = "terminal-2", title = "home.card.kitty.title", subtitle = "home.card.kitty.desc" },
	{ id = "yazi", icon = "folder", title = "home.card.yazi.title", subtitle = "home.card.yazi.desc" },
	{ id = "nvim", icon = "code", title = "home.card.nvim.title", subtitle = "home.card.nvim.desc" },
	{ id = "easyeffects", icon = "volume-2", title = "home.card.easyeffects.title", subtitle = "home.card.easyeffects.desc" },
	{ id = "shelly", icon = "shopping-bag", title = "home.card.shelly.title", subtitle = "home.card.shelly.desc" },
	{ id = "sunshine", icon = "cast", title = "home.card.sunshine.title", subtitle = "home.card.sunshine.desc" },
	{ id = "tailscale", icon = "network", title = "home.card.tailscale.title", subtitle = "home.card.tailscale.desc" },
	{ id = "btop", icon = "activity", title = "home.card.btop.title", subtitle = "home.card.btop.desc" },
	{ id = "noctalia", icon = "adjustments", title = "home.card.noctalia.title", subtitle = "home.card.noctalia.desc" },
	{ id = "umbriel", icon = "layout-dashboard", title = "home.card.umbriel.title", subtitle = "home.card.umbriel.desc" },
	-- 11.ª tarjeta (016): pagina propia de la tienda b3l0w (no abre Shelly).
	{ id = "store", icon = "apps", title = "home.card.store.title", subtitle = "home.card.store.desc" },
	-- 12.ª tarjeta (P2): la pagina de Red (wifi, bluetooth y firewall).
	{ id = "network", icon = "wifi", title = "home.card.network.title", subtitle = "home.card.network.desc" },
	-- 13.ª tarjeta (P3): la pagina de Audio (dispositivos, codecs y
	-- EasyEffects). El icono `volume-2` ya lo usa EasyEffects: aca va
	-- `headset`, que es el otro icono de audio de la fuente.
	{ id = "audio", icon = "headset", title = "home.card.audio.title", subtitle = "home.card.audio.desc" },
}

-- C = { tr = function(key) -> string }
function M.build(C: any): { any }
	local tr = C.tr
	local out: { any } = {}
	for index, card in ipairs(M.CARDS) do
		out[index] = {
			id = card.id,
			icon = card.icon,
			title = tr(card.title),
			subtitle = tr(card.subtitle),
			target = card.id,
		}
	end
	return out
end

return M
