local M = {}

-- Recibe el contexto del núcleo (`C`) y devuelve las vistas ya armadas; el
-- módulo no guarda estado propio ni declara globales.
function M.build(C: any): any
	local T, theme, ui, kit, layout, anim, G = C.T, C.theme, C.ui, C.kit, C.layout, C.anim, C.G
	local S, state, prefs, send, render = C.S, C.state, C.prefs, C.send, C.render
	local list, snap, status = C.list, C.snap, C.status
	local statsRows, statsByName, eventRows, diskRows = C.statsRows, C.statsByName, C.eventRows, C.diskRows
	local findContainer, runningContainers = C.findContainer, C.runningContainers
	local pageSizeFor, pageSize, pageFooter = C.pageSizeFor, C.pageSize, C.pageFooter
	local matches, filtered = C.matches, C.filtered
	local celda, chip, iconButton, emptyState = C.celda, C.chip, C.iconButton, C.emptyState
	local sectionTitle, stateColor, metricCard = C.sectionTitle, C.stateColor, C.metricCard
	local tableHeader, usageBar = C.tableHeader, C.usageBar
	local fechaLegible = C.fechaLegible
	local topContainerRow, daemonInfo, eventRow = C.topContainerRow, C.daemonInfo, C.eventRow
	local CONTENT_PAD, CARD_GAP, TOOLBAR_H, FOOTER_H, ROW_H = G.CONTENT_PAD, G.CARD_GAP, G.TOOLBAR_H, G.FOOTER_H, G.ROW_H
	local CARD_H, BODY_PAD = G.CARD_H, G.BODY_PAD
	local viewport = G.viewport
	local enginesList, enginesDisponibles, engineChips = C.enginesList, C.enginesDisponibles, C.engineChips
	local keys = C.keys
	local SNAP_KEY, STATUS_KEY, LOGS_KEY, DETAIL_KEY = keys.SNAP, keys.STATUS, keys.LOGS, keys.DETAIL
	local DISK_KEY, INFO_KEY, EXEC_KEY, TOP_KEY, DIFF_KEY = keys.DISK, keys.INFO, keys.EXEC, keys.TOP, keys.DIFF
	local PORTS_KEY, HUB_KEY, VOLINFO_KEY, NETINFO_KEY = keys.PORTS, keys.HUB, keys.VOLINFO, keys.NETINFO
	local COMPOSEFILE_KEY, LOGSTREAM_KEY = keys.COMPOSEFILE, keys.LOGSTREAM
	local DETAIL_TABS = C.detailTabs

local function createView(): any
	local clase = tostring(S.form.createKind or "volume")
	local nombre = tostring(S.form.createName or "")
	return ui.column({ gap = 10, padding = 12, align = "stretch" }, {
		ui.row({ gap = 10, align = "center" }, {
			ui.button({
				glyph = "arrow-left",
				controlSize = "sm",
				variant = "ghost",
				onClick = function()
					S.section = if clase == "volume" then "volumes" else "networks"
					render()
				end,
			}),
			ui.label({
				text = T("desktop.create.title") .. " · " .. T("desktop.section." .. clase),
				fontSize = 16,
				fontWeight = "semibold",
			}),
		}),
		ui.row({ gap = 10, align = "stretch" }, {
			celda(T("desktop.create.name"), 170, { fontSize = 12, color = theme.muted() }),
			ui.input({
				key = "form-createName",
				value = nombre,
				placeholder = if clase == "volume" then "datos" else "bridge",
				controlSize = "sm",
				width = 320,
				onChange = function(texto: any)
					S.form.createName = tostring(texto or "")
				end,
			}),
		}),
		ui.row({ gap = 10, align = "stretch" }, {
			ui.button({
				text = T("desktop.form_send"),
				controlSize = "sm",
				variant = "primary",
				onClick = function()
					if nombre == "" then
						return
					end
					send({ action = "create", kind = clase, name = nombre })
					S.section = if clase == "volume" then "volumes" else "networks"
					S.form.createName = ""
					render()
				end,
			}),
		}),
	})
end

local function formView(titulo: string, campos: { any }, alEnviar: () -> ()): any
	local hijos: { any } = {
		ui.row({ gap = 10, align = "stretch" }, {
			ui.button({
				glyph = "arrow-left",
				controlSize = "sm",
				variant = "ghost",
				onClick = function()
					S.section = "containers"
					S.target = nil
					render()
				end,
			}),
			ui.label({ text = titulo, fontSize = 16, fontWeight = "semibold" }),
		}),
	}
	for _, campo in ipairs(campos) do
		local clave = tostring(campo.clave)
		table.insert(hijos, ui.row({ gap = 10, align = "stretch" }, {
			celda(campo.etiqueta, 170, { fontSize = 12, color = theme.muted() }),
			ui.input({
				key = "form-" .. clave,
				value = S.form[clave] or "",
				placeholder = campo.placeholder or "",
				controlSize = "sm",
				width = 320,
				onChange = function(texto: any)
					S.form[clave] = tostring(texto or "")
				end,
			}),
		}))
	end
	table.insert(hijos, ui.row({ gap = 10, align = "stretch" }, {
		ui.button({
			text = T("desktop.form_send"),
			controlSize = "sm",
			variant = "primary",
			onClick = function()
				alEnviar()
				render()
			end,
		}),
	}))
	return ui.column({ gap = 10, padding = 12, align = "stretch" }, hijos)
end

local function renameView(): any
	local id = S.target or ""
	return formView(T("desktop.rename_title"), {
		{ etiqueta = T("desktop.rename_name"), clave = "rename", placeholder = "mi-contenedor" },
	}, function()
		send({ action = "rename", id = id, name = S.form.rename })
		S.section = "containers"
		S.target = nil
	end)
end

local function commitView(): any
	local id = S.target or ""
	return formView(T("desktop.commit_title"), {
		{ etiqueta = T("desktop.commit_repo"), clave = "commitRepo", placeholder = "mi-imagen" },
		{ etiqueta = T("desktop.commit_tag"), clave = "commitTag", placeholder = "latest" },
		{ etiqueta = T("desktop.commit_message"), clave = "commitMessage", placeholder = "..." },
	}, function()
		send({
			action = "commit",
			id = id,
			repo = S.form.commitRepo,
			tag = S.form.commitTag,
			message = S.form.commitMessage,
		})
		S.section = "containers"
		S.target = nil
	end)
end

local function copyView(): any
	local id = S.target or ""
	return formView(T("desktop.copy_title"), {
		{ etiqueta = T("desktop.copy_source"), clave = "copySource", placeholder = "/app/log.txt" },
		{ etiqueta = T("desktop.copy_target"), clave = "copyTarget", placeholder = "~/log.txt" },
	}, function()
		send({ action = "cp", id = id, source = S.form.copySource, target = S.form.copyTarget })
		S.section = "containers"
		S.target = nil
	end)
end

local function tagView(): any
	local id = S.target or ""
	return formView(T("desktop.tag_title"), {
		{ etiqueta = T("desktop.tag_repo"), clave = "tagRepo", placeholder = "mi-imagen" },
		{ etiqueta = T("desktop.tag_tag"), clave = "tagTag", placeholder = "latest" },
	}, function()
		send({ action = "tag", id = id, repo = S.form.tagRepo, tag = S.form.tagTag })
		S.section = "images"
		S.target = nil
	end)
end

local function runView(): any
	return formView(T("panel.run_title"), {
		{ etiqueta = T("panel.form.image"), clave = "runImage", placeholder = "nginx:latest" },
		{ etiqueta = T("panel.form.name"), clave = "runName", placeholder = "mi-nginx" },
		{ etiqueta = T("panel.form.ports"), clave = "runPorts", placeholder = "8080:80" },
		{ etiqueta = T("panel.form.env"), clave = "runEnv", placeholder = "KEY=valor" },
	}, function()
		local puertos: { string } = {}
		for puerto in string.gmatch(S.form.runPorts or "", "[^,\n]+") do
			local limpio = string.gsub(puerto, "%s", "")
			if limpio ~= "" then
				table.insert(puertos, limpio)
			end
		end
		local env: { string } = {}
		if S.form.runEnv ~= nil and S.form.runEnv ~= "" then
			table.insert(env, S.form.runEnv)
		end
		send({
			action = "run",
			image = S.form.runImage,
			name = S.form.runName,
			ports = puertos,
			env = env,
		})
		S.section = "containers"
	end)
end

local function volBackupView(): any
	local nombre = tostring(S.form.volBackupName or "")
	local ruta = tostring(S.form.volBackupPath or "")
	local puede = nombre ~= "" and ruta ~= ""
	return ui.column({ gap = 10, padding = 12, align = "stretch" }, {
		ui.row({ gap = 10, align = "stretch" }, {
			ui.button({
				glyph = "arrow-left",
				controlSize = "sm",
				variant = "ghost",
				onClick = function()
					S.section = "volumes"
					render()
				end,
			}),
			ui.label({ text = T("desktop.backup_title"), fontSize = 16, fontWeight = "semibold" }),
		}),
		ui.row({ gap = 10, align = "stretch" }, {
			celda(T("desktop.backup_volume"), 170, { fontSize = 12, color = theme.muted() }),
			ui.label({ text = nombre, fontSize = 13 }),
		}),
		ui.row({ gap = 10, align = "stretch" }, {
			celda(T("desktop.backup_path"), 170, { fontSize = 12, color = theme.muted() }),
			ui.input({
				key = "form-volBackupPath",
				value = ruta,
				placeholder = "~/Documents/backups/volumen.tar.gz",
				controlSize = "sm",
				width = 480,
				onChange = function(texto: any)
					S.form.volBackupPath = tostring(texto or "")
				end,
			}),
		}),
		ui.row({ gap = 8, align = "stretch" }, {
			ui.button({
				text = T("desktop.backup_run"),
				controlSize = "sm",
				variant = "primary",
				enabled = puede,
				onClick = function()
					if not puede then
						return
					end
					send({ action = "volume_export", name = nombre, out = S.form.volBackupPath })
					S.section = "volumes"
					render()
				end,
			}),
			ui.label({ text = T("desktop.backup_hint"), fontSize = 11, color = theme.dim() }),
		}),
		-- Restaurar: el camino inverso. Crea el volumen si no existe y
		-- descomprime el tar.gz adentro.
		ui.row({ gap = 10, align = "stretch" }, {
			celda(T("desktop.restore_title"), 170, { fontSize = 12, color = theme.warn() }),
			ui.input({
				key = "form-volRestorePath",
				value = tostring(S.form.volRestorePath or ""),
				placeholder = "~/Documents/backups/volumen.tar.gz",
				controlSize = "sm",
				width = 480,
				onChange = function(texto: any)
					S.form.volRestorePath = tostring(texto or "")
				end,
			}),
		}),
		ui.row({ gap = 8, align = "stretch" }, {
			ui.button({
				text = T("desktop.restore_run"),
				controlSize = "sm",
				variant = "outline",
				enabled = nombre ~= "" and tostring(S.form.volRestorePath or "") ~= "",
				onClick = function()
					if nombre == "" or tostring(S.form.volRestorePath or "") == "" then
						return
					end
					send({ action = "volume_import", name = nombre, inPath = S.form.volRestorePath })
					S.section = "volumes"
					render()
				end,
			}),
			ui.label({ text = T("desktop.restore_hint"), fontSize = 11, color = theme.dim() }),
		}),
	})
end

	return {
		createView = createView,
		formView = formView,
		renameView = renameView,
		commitView = commitView,
		copyView = copyView,
		tagView = tagView,
		runView = runView,
		volBackupView = volBackupView,
	}
end

return M
