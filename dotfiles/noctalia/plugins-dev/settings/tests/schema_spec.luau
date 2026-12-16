--!nocheck
-- Spec del indice del schema (P8b) con el fixture REAL de `umbriel 1.0.0`:
-- campos nuevos (format/values/default/type/group), agrupacion estable por
-- subgrupo y busqueda por etiqueta descriptiva es/en ademas del path.

local ok = 0
local fallas = 0

local function check(nombre, cond, detalle)
	if cond then
		ok += 1
		return
	end
	fallas += 1
	print("FALLA: " .. nombre .. (detalle ~= nil and (" — " .. tostring(detalle)) or ""))
end

local index = umbSchema.build(umbFixture.snapshot, umbFixture.schema)
local animation = index.domains["animation"]
local rowsByKey = {}
for _, domain in ipairs(index.order) do
	for _, row in ipairs(index.domains[domain].rows) do rowsByKey[row.key] = row end
end

check("el fixture real cuenta 17 escalares", index.total == 17, index.total)
check("los dominios salen ordenados", table.concat(index.order, ",") == "animation,appearance,colors,effects,hot_corners,input,scratchpad[],window_rule[]", table.concat(index.order, ","))
check("animation tiene 7 filas", animation.count == 7, animation.count)

-- Campos copiados del schema a la fila.
local curve = rowsByKey["animation.border.curve"]
check("format curve viaja a la fila", curve.format == "curve", curve.format)
check("group se calcula para la fila", curve.group == "animation.border", curve.group)
check("type sale del schema/snapshot", curve.type == "string", curve.type)
check("fila sin default del schema queda nil", curve.default == nil)
local style = rowsByKey["animation.windows_in.style"]
check("enum copia values del schema", type(style.values) == "table" and #style.values == 5, style.values and #style.values)
check("values en el orden del schema", style.values[1] == "popin" and style.values[5] == "none", table.concat(style.values or {}, ","))
check("default del schema/ snapshot viaja", style.default == "popin", style.default)
check("enum conserva type enum", style.type == "enum", style.type)
local effect = rowsByKey["animation.border.effect"]
check("effect copia format y default", effect.format == "effect" and effect.default == "", tostring(effect.format))
local radius = rowsByKey["animation.border.duration_ms"]
check("min/max siguen del schema", radius.min == 1 and radius.max == 10000, tostring(radius.min) .. ".." .. tostring(radius.max))
local color = rowsByKey["colors.accent_primary"]
check("color conserva default y source", color.type == "color" and color.default == "#7aa3ffff" and color.source == "noctalia.toml", tostring(color.default))
check("plantilla marcada", rowsByKey["window_rule[].blur"].template == true)
local accel = rowsByKey["input.device[].accel_profile"]
check("accel_profile copia values", type(accel.values) == "table" and #accel.values == 2 and accel.values[2] == "adaptive")
check("format accel_profile viaja", accel.format == "accel_profile", accel.format)
check("action copia format", rowsByKey["hot_corners.bottom_left.action"].format == "action")
check("groupOf de clave con subgrupo", umbSchema.groupOf("animation.border.curve") == "animation.border")
check("groupOf de clave sin subgrupo", umbSchema.groupOf("colors.accent_primary") == "")
check("groupOf profundo", umbSchema.groupOf("scratchpad[].layout.dwindle.preserve_split") == "scratchpad[].layout.dwindle")

-- Agrupacion por subgrupo sin romper el orden estable.
check("animation.groups en orden estable", table.concat(animation.groups, ",") == "animation.border,animation.dialogs,animation.windows_in", table.concat(animation.groups or {}, ","))
local sorted = true
local prev = ""
for _, row in ipairs(animation.rows) do
	if row.key < prev then sorted = false end
	prev = row.key
end
check("las filas siguen ordenadas por clave", sorted)
check("las filas de un grupo son contiguas", animation.rows[1].group == "animation.border" and animation.rows[4].group == "animation.border" and animation.rows[5].group == "animation.dialogs")
check("view conserva group y order", umbSchema.view(index, nil, "all").domains["animation"].rows[1].group == "animation.border")

-- Busqueda por etiqueta descriptiva (es/en), grupo y clave; varios terminos.
local byEs = umbSchema.view(index, "acento primario", "all")
check("busqueda por etiqueta es encuentra el color", byEs.total == 1 and byEs.domains["colors"].rows[1].key == "colors.accent_primary", byEs.total)
local byEn = umbSchema.view(index, "primary accent", "all")
check("busqueda por etiqueta en encuentra el color", byEn.total == 1 and byEn.domains["colors"].rows[1].key == "colors.accent_primary", byEn.total)
local byGroup = umbSchema.view(index, "ventanas de entrada", "all")
check("busqueda por grupo es", byGroup.total == 1 and byGroup.domains["animation"].rows[1].key == "animation.windows_in.style", byGroup.total)
local byTerms = umbSchema.view(index, "curva borde", "all")
check("busqueda multi-termino", byTerms.total == 1 and byTerms.domains["animation"].rows[1].key == "animation.border.curve", byTerms.total)
local byKey = umbSchema.view(index, "accel_profile", "all")
check("la clave cruda sigue buscando", byKey.total == 2, byKey.total)
local byDesc = umbSchema.view(index, "preset de efecto", "all")
check("la descripcion tambien busca", byDesc.total >= 1 and byDesc.domains["animation"] ~= nil, byDesc.total)
local noHit = umbSchema.view(index, "zzzz", "all")
check("sin coincidencias queda vacio", noHit.total == 0)
check("filtro modified sigue andando", umbSchema.view(index, nil, "modified").total == 3, umbSchema.view(index, nil, "modified").total)
check("filtro orphan sigue andando", umbSchema.view(index, nil, "orphan").total == 0)

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
