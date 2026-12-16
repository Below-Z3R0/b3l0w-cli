--!strict
-- Vista de biblioteca: estado vacío honesto.
--
-- El backend todavía no expone playlists, canciones, álbumes ni artistas.
-- No hay una clave de estado `library`: mostrar una lista vacía con controles
-- inventados sería peor que decir que aún no está disponible.

local M: any = {}

function M.build(C: any, props: any): any
	return ui.column({
		gap = 10,
		align = "center",
		justify = "center",
		padding = 28,
		height = C.listHeight(),
	}, {
		ui.glyph({ name = "library", size = 34, color = C.theme.dim() }),
		ui.label({
			text = C.t("panel.library.title"),
			fontSize = 15,
			fontWeight = "bold",
			color = C.theme.text(),
			maxLines = 2,
			maxWidth = 360,
			textAlign = "center",
		}),
		ui.label({
			text = C.t("panel.library.hint"),
			fontSize = 12,
			color = C.theme.muted(),
			maxLines = 3,
			maxWidth = 360,
			textAlign = "center",
		}),
	})
end

return M
