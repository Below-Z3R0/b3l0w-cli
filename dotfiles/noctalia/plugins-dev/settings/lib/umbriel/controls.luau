--!strict
-- Control de un escalar segun su tipo/formato del schema. Sin estado propio ni
-- escrituras: cada evento llama a `C.onSet(row, value)` y el service es el unico
-- que escribe.
--
-- Los eventos del contrato: `onChange` del toggle/select, `onDragEnd` del
-- slider, `onChangeEnd` del colorPicker y `onSubmit` del input/chord. Nunca una
-- escritura por tecla. `C.schemaControls == false` conserva el formulario
-- basico de estructuras (input para enum) hasta su propio bloque de UX.

local chordMod = require("./chord.luau")

local M = {}

-- Paso del slider: entero 1; float 1/100 del rango (minimo 0.001) para que
-- 0..1 tenga 100 posiciones y 0..1000 no tenga miles.
function M.step(row: any): number
	if row.type == "int" then return 1 end
	local min = tonumber(row.min)
	local max = tonumber(row.max)
	if min == nil or max == nil then return 0.01 end
	local span = max - min
	if span <= 0 then return 0.01 end
	local step = span / 100
	if step < 0.001 then step = 0.001 end
	return step
end

function M.hasRange(row: any): boolean
	local min = tonumber(row.min)
	local max = tonumber(row.max)
	return min ~= nil and max ~= nil and max > min
end

local function numeric(row: any, value: any): any
	local text = tostring(value or "")
	local number = tonumber(text)
	if number == nil then return nil end
	if row.type == "int" then return math.floor(number) end
	return number
end

-- Curvas built-in de Umbriel (`src/core/animation.cpp`, 70 nombres). Los
-- nombres custom de beziers/springs no los expone el backend (ver bugs.md).
M.CURVES = {
	"linear", "easeinsine", "easeoutsine", "easeinoutsine",
	"easeinquad", "easeoutquad", "easeinoutquad", "quad",
	"easeincubic", "easeoutcubic", "easeinoutcubic", "cubic",
	"ease", "easein", "easeout", "easeinout",
	"easeinquart", "easeoutquart", "easeinoutquart", "quart",
	"easeinquint", "easeoutquint", "easeinoutquint", "quint",
	"easeinexpo", "easeoutexpo", "easeinoutexpo", "expo",
	"easeincirc", "easeoutcirc", "easeinoutcirc", "circ",
	"easeinback", "easeoutback", "easeinoutback", "back", "overshoot",
	"easeinelastic", "easeoutelastic", "easeinoutelastic", "elastic",
	"easeinbounce", "easeoutbounce", "easeinoutbounce", "bounce",
	"snappy", "default", "defaultspring", "bouncy", "smooth", "stiff",
}

-- Normaliza un color a `#RRGGBB` o `#RRGGBBAA` (Umbriel acepta los dos; el
-- snapshot usa 8 digitos). Acepta `#RGB`/`#RGBA`, con o sin `#`, y devuelve
-- nil si no es un hex valido.
function M.normalizeColor(raw: any): string?
	if type(raw) ~= "string" then return nil end
	local text = string.match(raw, "^%s*(.-)%s*$") or ""
	if string.sub(text, 1, 1) == "#" then text = string.sub(text, 2) end
	if string.find(text, "[^0-9a-fA-F]") ~= nil then return nil end
	local length = #text
	if length == 3 or length == 4 then
		local expanded = ""
		for index = 1, length do
			local ch = string.sub(text, index, index)
			expanded = expanded .. ch .. ch
		end
		text = expanded
		length = #text
	end
	if length ~= 6 and length ~= 8 then return nil end
	return "#" .. string.upper(text)
end

local function contains(list: { string }, value: string): boolean
	for _, entry in ipairs(list) do
		if entry == value then return true end
	end
	return false
end

local function noneLabel(C: any): string
	local none = "(none)"
	if type(C.tr) == "function" then
		local text = C.tr("umbriel.control.none")
		if type(text) == "string" and text ~= "" and text ~= "umbriel.control.none" then none = text end
	end
	return none
end

-- Modelo de un select: etiquetas visibles, valores reales e indice actual. El
-- valor actual se suma si no esta en la lista para no perderlo. nil si la fila
-- no corresponde a un select (sin `values` y sin formato curve/effect).
local function selectModel(C: any, row: any): any
	local labels: { string } = {}
	local values: { string } = {}
	local function add(label: string, value: string)
		if contains(values, value) then return end
		table.insert(labels, label)
		table.insert(values, value)
	end
	local current = row.value
	if type(current) == "string" or type(current) == "number" then
		current = tostring(current)
	else
		current = nil
	end
	if row.format == "curve" then
		for _, name in ipairs(M.CURVES) do add(name, name) end
		if current ~= nil and current ~= "" then add(current, current) end
	elseif row.format == "effect" then
		add(noneLabel(C), "")
		if current ~= nil and current ~= "" then add(current, current) end
		if type(C.effectPresets) == "table" then
			for _, name in ipairs(C.effectPresets) do
				local text = tostring(name)
				if text ~= "" then add(text, text) end
			end
		end
	elseif type(row.values) == "table" and #row.values > 0 then
		for _, entry in ipairs(row.values) do
			local text = tostring(entry)
			add(text, text)
		end
		if current ~= nil and current ~= "" then add(current, current) end
	else
		return nil
	end
	if #labels == 0 then return nil end
	local wanted = current
	if row.format == "effect" and wanted == nil then wanted = "" end
	local selectedIndex = 1
	for index, value in ipairs(values) do
		if value == wanted then selectedIndex = index break end
	end
	return { labels = labels, values = values, selectedIndex = selectedIndex }
end

-- Opciones visibles de un select segun formato/tipo.
function M.options(C: any, row: any): { string }?
	local model = selectModel(C, row)
	if model == nil then return nil end
	return model.labels
end

local function selectControl(C: any, row: any, model: any): any
	local tokens = C.tokens
	local width = tokens.umbriel.controlW
	return ui.select({
		key = "umb:select:" .. row.key,
		width = width,
		controlSize = "sm",
		options = model.labels,
		selectedIndex = model.selectedIndex,
		onChange = function(index: any, text: any)
			local position = tonumber(index)
			local value: any = nil
			if position ~= nil then value = model.values[position] end
			if value == nil then
				value = tostring(text or "")
				if row.format == "effect" and value == noneLabel(C) then value = "" end
			end
			C.onSet(row, value)
		end,
	})
end

local function actionControl(C: any, row: any): any
	local tokens = C.tokens
	local width = tokens.umbriel.controlW
	local current = ""
	if type(row.value) == "string" then current = row.value end
	local text = current
	if text == "" then
		text = "Elegir…"
		if type(C.tr) == "function" then
			local translated = C.tr("umbriel.control.choose")
			if type(translated) == "string" and translated ~= "" and translated ~= "umbriel.control.choose" then text = translated end
		end
	end
	return ui.button({
		key = "umb:action:" .. row.key,
		text = text,
		width = width,
		controlSize = "sm",
		variant = "secondary",
		tooltip = if current ~= "" then current else row.key,
		onClick = function() C.onPickOpen(row) end,
	})
end

-- Control de la fila. `C` trae tokens/theme/traductor/format y los callbacks
-- (`onSet`, `onInvalid`, `onPickOpen`). El ancho lo fija la columna del control.
function M.build(C: any, row: any): any
	local tokens = C.tokens
	local theme = C.theme
	local width = tokens.umbriel.controlW
	if row.template then
		-- Plantilla de array: se muestra el valor efectivo, no se escribe.
		return ui.row({ width = width, height = tokens.umbriel.rowH - tokens.space.md, align = "center", justify = "end" }, {
			ui.label({
				text = C.format(row.value),
				fontSize = tokens.font.small,
				color = theme.muted(),
				maxWidth = width,
				maxLines = 1,
				textAlign = "end",
			}),
		})
	end
	if row.type == "bool" then
		return ui.toggle({
			key = "umb:toggle:" .. row.key,
			checked = row.value == true,
			onChange = function(value: any)
				local wanted = value
				if type(value) == "string" then wanted = value == "true" end
				C.onSet(row, wanted == true)
			end,
		})
	end
	if (row.type == "int" or row.type == "float") and M.hasRange(row) then
		-- `onDragEnd` no lleva argumentos: el valor se captura en `onChange`
		-- durante el arrastre y se escribe al soltar.
		local draft: number? = nil
		local value = tonumber(row.value)
		if value == nil then value = tonumber(row.min) end
		return ui.row({ width = width, gap = tokens.space.sm, align = "center" }, {
			ui.slider({
				key = "umb:slider:" .. row.key,
				width = width - tokens.umbriel.valueW,
				min = tonumber(row.min),
				max = tonumber(row.max),
				step = M.step(row),
				value = value,
				onChange = function(raw: any)
					draft = tonumber(raw)
				end,
				onDragEnd = function()
					if draft ~= nil then C.onSet(row, draft) end
				end,
			}),
			ui.label({
				text = C.format(row.value),
				fontSize = tokens.font.small,
				color = theme.muted(),
				width = tokens.umbriel.valueW,
				maxLines = 1,
				textAlign = "end",
			}),
		})
	end
	-- Un campo `enum` con `values` siempre es select (tambien en estructuras):
	-- el schema ya dice las opciones y un input libre permite valores invalidos.
	-- Las curvas/presets de efecto siguen gateados por `schemaControls`.
	local model = selectModel(C, row)
	if model ~= nil and (C.schemaControls ~= false or (row.format ~= "curve" and row.format ~= "effect")) then
		return selectControl(C, row, model)
	end
	-- Controles nuevos del schema (P8b): solo en la pagina de Umbriel; el
	-- formulario de estructuras sigue con sus inputs hasta su bloque propio.
	if C.schemaControls ~= false then
		if row.type == "color" or row.format == "color" then
			local seed = M.normalizeColor(row.value)
			local draft: string? = nil
			local props: any = {
				key = "umb:color:" .. row.key,
				width = width,
				alpha = true,
				inputs = "full",
				onChange = function(value: any)
					draft = tostring(value or "")
				end,
				onChangeEnd = function(value: any)
					local normalized = M.normalizeColor(value or draft or row.value)
					if normalized == nil then
						C.onInvalid(row)
						return
					end
					C.onSet(row, normalized)
				end,
			}
			if seed ~= nil then props.value = seed end
			return ui.colorPicker(props)
		end
		if row.format == "action" and type(C.onPickOpen) == "function" then
			return actionControl(C, row)
		end
		if row.format == "chord" then
			local seed = chordMod.display(row.value)
			return ui.input({
				key = "umb:chord:" .. row.key .. ":" .. seed,
				width = width,
				controlSize = "sm",
				fontSize = tokens.font.small,
				value = seed,
				placeholder = "Ctrl+Shift+t",
				submitOnEnter = true,
				onSubmit = function(text: any)
					local raw = tostring(text or "")
					local normalized = chordMod.normalize(raw)
					if normalized == nil or chordMod.isModifierOnly(raw) then
						C.onInvalid(row)
						return
					end
					C.onSet(row, normalized)
				end,
			})
		end
	end
	-- string / int sin rango / float sin rango / regex / path / pci_address /
	-- output_mode / int_or_string: input de texto. La clave incluye el valor
	-- para que el host vuelva a sembrar el buffer despues de un set o un reset.
	local seed = C.format(row.value)
	return ui.input({
		key = "umb:input:" .. row.key .. ":" .. seed,
		width = width,
		controlSize = "sm",
		fontSize = tokens.font.small,
		value = seed,
		submitOnEnter = true,
		onSubmit = function(text: any)
			local raw = tostring(text or "")
			if row.type == "int" or row.type == "float" then
				local number = numeric(row, raw)
				if number == nil then
					C.onInvalid(row)
					return
				end
				C.onSet(row, number)
				return
			end
			C.onSet(row, raw)
		end,
	})
end

return M
