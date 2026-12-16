--!strict
-- Vista de ajustes: los valores que el panel muestra en crudo.
--
-- Es una vista pura: recibe el contexto `C` y devuelve el nodo.

local M: any = {}

function M.build(C: any, props: any): any
	local rows: { any } = {}
	local function setting(label: string, value: string): any
		return ui.row({
			gap = 12,
			align = "center",
			paddingH = 10,
			paddingV = 6,
		}, {
			ui.label({ text = label, fontSize = 13, color = C.theme.text(), flexGrow = 1 }),
			ui.label({ text = value, fontSize = 12, color = C.theme.muted() }),
		})
	end

	local mode = if type(C.prefs) == "table" then C.prefs.panel_mode() else "compact"
	local mode_key = if mode == "full" then "full" elseif mode == "float" then "float" else "compact"
	local on_off = if C.prefs.animations() then C.t("panel.setting.animations.on") else C.t("panel.setting.animations.off")
	local region = if type(C.prefs) == "table" then C.prefs.region() else ""
	local region_text = if region ~= "" then region else C.t("panel.setting.region.auto")

	table.insert(rows, setting(C.t("panel.setting.region.label"), region_text))
	table.insert(rows, setting(C.t("panel.setting.covers.label"), if C.prefs.covers() then C.t("panel.setting.covers.on") else C.t("panel.setting.covers.off")))
	table.insert(rows, setting(C.t("panel.setting.animations.label"), on_off))
	table.insert(rows, setting(C.t("panel.setting.mode"), C.t("settings.panel_mode." .. mode_key)))

	return ui.column({ gap = 2, padding = 8, align = "stretch" }, rows)
end

return M
