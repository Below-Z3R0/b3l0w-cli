--!nonstrict
-- Overrides de los ajustes del plugin: `settings.json` en `pluginDataDir`.
--
-- El config del host es de sólo lectura (`getConfig`), así que lo que el
-- usuario cambia en el panel de ajustes (fase 5b) vive acá: una tabla con
-- SOLO las claves que difieren del default. El valor efectivo lo resuelve
-- `lib/prefs.luau` con la precedencia override > getConfig > default.
--
-- No guarda defaults: un override igual al valor que ya daría el host no es
-- un override (es ruido en el archivo).

local M = {}

local FILE = "settings.json"

-- Copia de la tabla de overrides: el store y el panel no deben compartir la
-- tabla viva del service.
local function copy(source: any): any
	if type(source) ~= "table" then
		return {}
	end
	local out = {}
	for key, value in pairs(source) do
		out[key] = value
	end
	return out
end

-- Igualdad por tipo: 15 y "15" son el mismo número pero no el mismo valor.
local function sameValue(a: any, b: any): boolean
	if type(a) == "number" and type(b) == "number" then
		return a == b
	end
	if type(a) == "string" and type(b) == "string" then
		return a == b
	end
	if type(a) == "table" and type(b) == "table" then
		if #a ~= #b then
			return false
		end
		for index, value in ipairs(a) do
			if not sameValue(value, b[index]) then
				return false
			end
		end
		return true
	end
	return a == b
end

function M.make(deps): any
	local host, store, keys = deps.host, deps.store, deps.keys
	local prefs, schema, state = deps.prefs, deps.schema, deps.state

	-- Los overrides vivos: sólo las claves que el usuario cambió.
	local overrides = {}

	-- El valor que daría el host sin override (o el default del manifiesto
	-- si el host todavía no tiene nada guardado). Se normaliza con el mismo
	-- validador del esquema para comparar peras con peras.
	local function effectiveValue(key: string, item: any): any
		local value = host.getConfig(key)
		if value == nil then
			return item.default
		end
		local valid, normalized = schema.validate(key, value)
		if valid then
			return normalized
		end
		return value
	end

	-- Publica los overrides: el panel los recibe por `noctalia.state` y los
	-- aplica en su propia copia de `prefs`.
	local function publish(): ()
		prefs.set_overrides(overrides)
		if state ~= nil then
			state.S.prefs = copy(overrides)
			state.publishPrefs()
		end
	end

	local function save(): boolean
		return store.save(FILE, overrides) == true
	end

	-- Cargar: un JSON roto, una clave desconocida o un valor inválido no
	-- rompen el service: se ignoran y se sigue con lo válido.
	function load(): any
		local ok, raw = pcall(function()
			return store.load(FILE)
		end)
		local clean = {}
		if ok and type(raw) == "table" then
			for key, value in pairs(raw) do
				local valid, normalized = schema.validate(key, value)
				if valid then
					clean[key] = normalized
				end
			end
		end
		overrides = clean
		publish()
		return copy(overrides)
	end

	-- Poner un override: valida contra el esquema (clave, tipo, rango y
	-- opciones) y sólo después escribe.
	function set(key: string, value: any): (boolean, string?)
		local item = schema.get(key)
		if item == nil then
			return false, "ajuste desconocido: " .. tostring(key)
		end
		local valid, normalized, err = schema.validate(key, value)
		if not valid then
			return false, err or ("valor inválido para " .. tostring(key))
		end
		-- Un valor igual al que ya daría el host no es un override: se quita
		-- la clave en vez de guardarla.
		if sameValue(normalized, effectiveValue(key, item)) then
			overrides[key] = nil
		else
			overrides[key] = normalized
		end
		save()
		publish()
		return true
	end

	-- Quitar el override de una clave: vuelve al valor del host.
	function reset(key: string): (boolean, string?)
		if schema.get(key) == nil then
			return false, "ajuste desconocido: " .. tostring(key)
		end
		overrides[key] = nil
		save()
		publish()
		return true
	end

	-- Quitar todos los overrides.
	function reset_all(): ()
		overrides = {}
		save()
		publish()
	end

	function current(): any
		return copy(overrides)
	end

	function is_overridden(key: string): boolean
		return overrides[key] ~= nil
	end

	return {
		load = load,
		set = set,
		reset = reset,
		reset_all = reset_all,
		current = current,
		is_overridden = is_overridden,
		FILE = FILE,
	}
end

return M
