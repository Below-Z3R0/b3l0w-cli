--!nonstrict
-- Panel de ajustes: las 11 secciones del esquema con sus controles.
--
-- El host NO deja escribir su config (`getConfig` es de sólo lectura): cada
-- cambio viaja como `set_pref`/`reset_pref` al service, que valida contra el
-- esquema, guarda el override en `settings.json` y lo publica en `keys.prefs`.
-- El panel vuelve a renderizar con el valor nuevo (misma página, mismo modo).
--
-- El esquema (`lib/settings_schema.luau`) es la fuente única: esta vista no
-- vuelve a escribir defaults ni opciones, sólo las dibuja.
--
-- F1: el host NO recorta un `ui.scroll` con más filas que su alto (la lista
-- sigue y se monta sobre el pie). Por eso los ajustes se PAGINAN al
-- viewport: cada página se mide con el alto real de su fila.

local M = {}

-- Geometría de la vista (medida en la captura del compacto).
local BAR_H = 36
local CONTROL_W = 200
local CONTROL_W_FLOAT = 260
local RESET_W = 32
-- Alturas MEDIDAS en la captura del compacto: entre dos etiquetas de
-- ajustes hay 48 px (label + descripción + padding) y entre un encabezado
-- de sección y la primera fila 30 px. El `gap` del scroll va aparte.
local ROW_H = 42
local SECTION_H = 24

function M.build(C: any): any
	local schema = C.schema
	local tokens = C.tokens
	local size = C.panelSize
	local T, S, render, send = C.tr, C.S, C.render, C.send

	-- ── valores efectivos ─────────────────────────────────────────────
	-- El valor que se ve es el que resuelve `prefs`: override > host >
	-- default del esquema. Los bool del host llegan como "true"/"false".

	-- Una lista de textos separada por comas.
	local function splitList(text: string): { string }
		local out = {}
		for entry in string.gmatch(text, "[^,]+") do
			local clean = string.gsub(entry, "^%s*(.-)%s*$", "%1")
			if clean ~= "" then
				out[#out + 1] = clean
			end
		end
		return out
	end

	local function boolValue(item: any): boolean
		local raw = C.prefs.get(item.key, item.default)
		if type(raw) == "boolean" then
			return raw
		end
		if raw == "true" then
			return true
		end
		if raw == "false" then
			return false
		end
		return item.default == true
	end

	local function intValue(item: any): number
		local raw = tonumber(C.prefs.get(item.key, item.default))
		if raw == nil then
			raw = tonumber(item.default)
		end
		return raw or 0
	end

	local function textValue(item: any): string
		local raw = C.prefs.get(item.key, item.default)
		if type(raw) == "string" then
			return raw
		end
		return tostring(item.default or "")
	end

	-- Una lista de textos: el host la puede dar como tabla o como texto con
	-- comas; el panel siempre la dibuja y la manda como tabla.
	local function listValue(item: any): { string }
		local raw = C.prefs.get(item.key, item.default)
		local out = {}
		if type(raw) == "table" then
			for _, entry in ipairs(raw) do
				out[#out + 1] = tostring(entry)
			end
		elseif type(raw) == "string" and raw ~= "" then
			out = splitList(raw)
		end
		return out
	end

	-- ── visibilidad ───────────────────────────────────────────────────
	-- Un ajuste con `visible_when` se muestra cuando el valor del ajuste que
	-- lo gobierna está entre los valores permitidos.
	local function visibleItem(item: any): boolean
		local gate = item.visible_when
		if type(gate) ~= "table" then
			return true
		end
		local target = schema.get(tostring(gate.key or ""))
		if target == nil then
			return true
		end
		local raw = C.prefs.get(target.key, target.default)
		local text = tostring(raw)
		for _, value in ipairs(gate.values or {}) do
			if tostring(value) == text then
				return true
			end
		end
		return false
	end

	-- ── controles ─────────────────────────────────────────────────────
	-- No hay `toggle` en las vistas del plugin: los bool se hacen con un
	-- `select` de dos opciones.

	local function controlFor(item: any, controlW: number): any
		local kind = item.type
		if kind == "bool" then
			local value = boolValue(item)
			return ui.select({
				key = "setting-" .. item.key,
				options = { T("settings.off"), T("settings.on") },
				selectedIndex = if value then 1 else 0,
				controlSize = tokens.control.sm,
				width = controlW,
				onChange = function(index: any)
					local position = tonumber(index) or 0
					send({ action = "set_pref", key = item.key, value = position == 1 })
				end,
			})
		end
		if kind == "select" then
			local options = item.options or {}
			local labels = {}
			local selected = 0
			local current = tostring(C.prefs.get(item.key, item.default))
			for position, option in ipairs(options) do
				labels[position] = T(option.label_key)
				if tostring(option.value) == current then
					selected = position - 1
				end
			end
			return ui.select({
				key = "setting-" .. item.key,
				options = labels,
				selectedIndex = selected,
				controlSize = tokens.control.sm,
				width = controlW,
				onChange = function(index: any)
					local option = options[(tonumber(index) or 0) + 1]
					if option == nil then
						return
					end
					send({ action = "set_pref", key = item.key, value = tostring(option.value) })
				end,
			})
		end
		if kind == "int" then
			return ui.input({
				key = "setting-" .. item.key,
				value = tostring(intValue(item)),
				placeholder = T("settings.none"),
				controlSize = tokens.control.sm,
				width = controlW,
				onChange = function(text: any)
					local number = tonumber(tostring(text or ""))
					if number == nil then
						return
					end
					number = math.floor(number)
					-- El esquema define el rango: se acota acá para no
					-- mandar un valor que el service va a rechazar.
					if item.min ~= nil then
						number = math.max(number, item.min)
					end
					if item.max ~= nil then
						number = math.min(number, item.max)
					end
					send({ action = "set_pref", key = item.key, value = number })
				end,
			})
		end
		if kind == "string_list" then
			return ui.input({
				key = "setting-" .. item.key,
				value = table.concat(listValue(item), ", "),
				placeholder = T("settings.none"),
				controlSize = tokens.control.sm,
				width = controlW,
				onChange = function(text: any)
					local list = splitList(tostring(text or ""))
					if #list == 0 then
						send({ action = "set_pref", key = item.key, value = {} })
						return
					end
					send({ action = "set_pref", key = item.key, value = list })
				end,
			})
		end
		-- string y glyph: texto libre.
		return ui.input({
			key = "setting-" .. item.key,
			value = textValue(item),
			placeholder = T("settings.none"),
			controlSize = tokens.control.sm,
			width = controlW,
			onChange = function(text: any)
				send({ action = "set_pref", key = item.key, value = tostring(text or "") })
			end,
		})
	end

	-- ── filas ─────────────────────────────────────────────────────────
	-- Label + descripción a la izquierda, control a la derecha y el botón de
	-- reset sólo cuando el ajuste tiene override.

	local function settingRow(item: any, inner: number, controlW: number): any
		local overridden = C.prefs.is_overridden(item.key)
		local description = ""
		if item.description_key ~= nil then
			description = T(item.description_key)
		end
		-- El texto se lleva lo que sobra: el control y el reset son fijos.
		local textW = inner - controlW - RESET_W - tokens.space.md * 3
		local children = {
			ui.column({ align = "stretch", width = textW, gap = 1 }, {
				ui.row({ gap = tokens.space.sm, align = "center" }, {
					ui.label({ text = T(item.label_key), fontSize = tokens.font.label, fontWeight = "semibold", maxLines = 1 }),
					ui.label({
						text = T("settings.overridden"),
						fontSize = tokens.font.micro,
						color = "primary",
						maxLines = 1,
						visible = overridden,
					}),
				}),
				ui.label({
					text = description,
					fontSize = tokens.font.small,
					color = "on_surface_variant",
					maxLines = 1,
					visible = tokens.showSecondary(),
				}),
			}),
			controlFor(item, controlW),
		}
		if overridden then
			children[#children + 1] = ui.button({
				key = "reset-" .. item.key,
				glyph = "restore",
				controlSize = tokens.control.sm,
				variant = "ghost",
				tooltip = T("settings.reset"),
				onClick = function()
					send({ action = "reset_pref", key = item.key })
				end,
			})
		else
			children[#children + 1] = ui.box({ width = RESET_W, height = 1 })
		end
		return ui.row({
			key = "pref-row-" .. item.key,
			width = inner,
			gap = tokens.space.md,
			align = "center",
			paddingV = tokens.space.xs,
		}, children)
	end

	local function sectionHeader(section: any, inner: number): any
		return ui.column({ key = "section-" .. tostring(section.id), align = "stretch", width = inner }, {
			ui.label({
				text = T(section.label_key),
				fontSize = tokens.font.label,
				fontWeight = "bold",
				maxLines = 1,
			}),
		})
	end

	-- ── la lista completa, en orden ───────────────────────────────────
	-- Cada entrada es una fila de la lista: un encabezado de sección o un
	-- ajuste. Las secciones sin ajustes visibles no entran.

	local function buildEntries(inner: number, controlW: number): { any }
		local entries = {}
		for _, section in ipairs(schema.sections or {}) do
			local visible = {}
			for _, item in ipairs(schema.bySection(section.id)) do
				if visibleItem(item) then
					visible[#visible + 1] = item
				end
			end
			if #visible > 0 then
				entries[#entries + 1] = {
					kind = "section",
					id = tostring(section.id),
					height = SECTION_H,
					node = sectionHeader(section, inner),
				}
				for _, item in ipairs(visible) do
					entries[#entries + 1] = {
						kind = "row",
						id = tostring(item.key),
						height = ROW_H,
						node = settingRow(item, inner, controlW),
					}
				end
			end
		end
		return entries
	end

	-- F1: la lista se pagina al viewport (alto medido), no al número de
	-- filas. El `gap` del scroll se descuenta por fila y el encabezado de
	-- sección nunca queda solo al pie de una página (pasa a la siguiente).
	local function paginate(entries: { any }, viewport: number): { any }
		local pages = {}
		local current = {}
		local used = 0
		local function close(): ()
			-- Un encabezado al final de la página pasa a la siguiente, no se
			-- pierde: la sección tiene que verse una vez en el recorrido.
			local carry: any = nil
			if #current > 0 and current[#current].kind == "section" then
				carry = table.remove(current)
			end
			if #current > 0 then
				pages[#pages + 1] = current
			end
			current = {}
			used = 0
			if carry ~= nil then
				current[1] = carry
				used = carry.height + tokens.space.sm
			end
		end
		for _, entry in ipairs(entries) do
			local cost = entry.height + tokens.space.sm
			if #current > 0 and used + cost > viewport then
				close()
			end
			current[#current + 1] = entry
			used += cost
		end
		if #current > 0 then
			close()
		end
		if #pages == 0 then
			pages[1] = {}
		end
		return pages
	end

	-- ── barra del panel ───────────────────────────────────────────────
	-- Atrás, título, ajustes del host y "restablecer todo" con confirmación
	-- de un click extra.

	local function bar(): any
		return ui.row({ height = BAR_H, gap = tokens.space.md, align = "center" }, {
			ui.button({
				key = "settings-back",
				glyph = "arrow-left",
				controlSize = tokens.control.sm,
				variant = "ghost",
				tooltip = T("settings.back"),
				onClick = function()
					S.screen = "board"
					render()
				end,
			}),
			ui.label({ text = T("settings.title"), fontSize = tokens.font.title, fontWeight = "semibold", maxLines = 1 }),
			ui.label({
				text = tostring(C.status().repo or ""),
				fontSize = tokens.font.small,
				color = "on_surface_variant",
				maxLines = 1,
			}),
			ui.spacer({ flexGrow = 1 }),
			ui.button({
				key = "settings-host",
				text = T("settings.host"),
				controlSize = tokens.control.sm,
				variant = "ghost",
				tooltip = T("settings.host"),
				onClick = function()
					noctalia.openSettings()
				end,
			}),
			ui.button({
				key = "settings-reset-all",
				text = if S.settingsArmed then T("settings.reset_all_confirm") else T("settings.reset_all"),
				controlSize = tokens.control.sm,
				variant = if S.settingsArmed then "outline" else "ghost",
				onClick = function()
					if S.settingsArmed then
						S.settingsArmed = false
						send({ action = "reset_all_prefs" })
					else
						S.settingsArmed = true
					end
					render()
				end,
			}),
		})
	end

	-- ── pager ─────────────────────────────────────────────────────────
	-- Reusa el look del pager de las listas: anterior, "de X a Y de Z" y
	-- siguiente. La página vive en `S.settingsPage` (no en `S.page`, que es
	-- del tablero).
	local function pager(from: number, to: number, total: number, pages: number, page: number): any
		if pages <= 1 then
			return nil
		end
		return ui.row({ height = 26, gap = tokens.space.sm, align = "center" }, {
			ui.button({
				key = "settings-prev",
				glyph = "chevron-left",
				controlSize = tokens.control.sm,
				variant = "ghost",
				enabled = page > 1,
				tooltip = T("board.pager_prev"),
				onClick = function()
					S.settingsPage = math.max(1, page - 1)
					render()
				end,
			}),
			ui.label({
				text = T("board.pager", { from = tostring(from), to = tostring(to), total = tostring(total) }),
				fontSize = tokens.font.small,
				color = "on_surface_variant",
				maxLines = 1,
			}),
			ui.button({
				key = "settings-next",
				glyph = "chevron-right",
				controlSize = tokens.control.sm,
				variant = "ghost",
				enabled = page < pages,
				tooltip = T("board.pager_next"),
				onClick = function()
					S.settingsPage = math.min(pages, page + 1)
					render()
				end,
			}),
		})
	end

	local function renderSettings(): any
		local inner = size.innerWidth(S.mode)
		local controlW = if S.mode == "float" then CONTROL_W_FLOAT else CONTROL_W
		local entries = buildEntries(inner, controlW)
		-- El pager vive fuera del scroll: el alto del scroll es el viewport
		-- de la lista menos la fila del pager.
		local pagerH = 26 + tokens.space.md
		local viewport = math.max(tokens.board.MIN_VIEWPORT_H, C.bodyH() - BAR_H - tokens.space.md - pagerH)
		local pages = paginate(entries, viewport)
		local page = math.clamp(tonumber(S.settingsPage) or 1, 1, #pages)
		S.settingsPage = page
		local rows = {}
		local inPage = 0
		for _, entry in ipairs(pages[page]) do
			rows[#rows + 1] = entry.node
			if entry.kind == "row" then
				inPage += 1
			end
		end
		-- El rango cuenta sólo ajustes: los encabezados de sección no son
		-- ajustes que el usuario pueda cambiar.
		local totalRows = 0
		for _, entry in ipairs(entries) do
			if entry.kind == "row" then
				totalRows += 1
			end
		end
		local first = 0
		for pageIndex = 1, page - 1 do
			for _, entry in ipairs(pages[pageIndex]) do
				if entry.kind == "row" then
					first += 1
				end
			end
		end
		local from = first + 1
		local to = first + inPage
		local children = { bar() }
		local pagerNode = pager(from, to, totalRows, #pages, page)
		if pagerNode ~= nil then
			children[#children + 1] = pagerNode
		end
		children[#children + 1] = ui.scroll({
			width = inner,
			key = "settings-scroll",
			height = viewport,
			gap = tokens.space.sm,
			align = "stretch",
		}, rows)
		return ui.column({ height = C.bodyH(), gap = tokens.space.md, align = "stretch" }, children)
	end

	return { render = renderSettings }
end

return M
