--!strict
-- Compatibilidad de una escena convertida a MP4 por el backend.
--
-- `b3l0w we list --json` / `status --json` agregan a cada item
-- `compat = { state, video, duration, updated }` cuando la escena necesitó
-- conversión. Los items viejos no lo traen: eso es `unknown`, nunca `full`.
--
-- `partial` y `unsupported` se reproducen pero perdieron interactividad, así
-- que el panel les pinta el borde de aviso. La conversión la hace el backend;
-- acá sólo se lee el estado.

local M = {}

local STATES: { [string]: boolean } = { full = true, partial = true, unsupported = true }

-- `duration` son segundos: número (o texto numérico). Un catálogo viejo no
-- lo manda: entonces no hay duración, nunca cero inventado.
local function normalize_duration(value: any): number?
	local n = tonumber(value)
	if type(n) ~= "number" or n ~= n then
		return nil
	end
	return n
end

-- `updated` llega como ISO UTC (texto) o como época en segundos (número):
-- se normaliza a ISO. Si el host no expone `os.date`, el número se
-- conserva tal cual (es mejor un número que perder la fecha).
local function normalize_updated(value: any): any
	if type(value) == "string" then
		return value ~= "" and value or nil
	end
	if type(value) == "number" and value == value then
		local ok, iso = pcall(function()
			return os.date("!%Y-%m-%dT%H:%M:%SZ", math.floor(value))
		end)
		if ok and type(iso) == "string" then
			return iso
		end
		return value
	end
	return nil
end

-- El compat que se publica para el item en pantalla. Si el backend no pudo
-- resolver el índice (no vino `compat`), el anterior era de otro item y no
-- puede quedar pegado: se reinicia a `unknown`.
-- `previousId` es el id del item que estaba en pantalla antes del sondeo.
function M.for_status(mapped: any, previous: any, previousId: string?): any
	if type(mapped) ~= "table" then
		return M.normalize(previous)
	end
	if mapped.compat ~= nil then
		return M.normalize(mapped.compat)
	end
	local prev_id = previousId
	local new_id = type(mapped.id) == "string" and mapped.id or nil
	if type(prev_id) == "string" and type(new_id) == "string" and prev_id ~= new_id then
		return { state = "unknown" }
	end
	return M.normalize(previous)
end

-- Forma estable para el panel: siempre una tabla con `state` válido.
function M.normalize(raw: any): any
	if type(raw) ~= "table" then
		return { state = "unknown" }
	end
	local state = raw.state
	if type(state) ~= "string" or not STATES[state] then
		state = "unknown"
	end
	local video = raw.video
	return {
		state = state,
		video = (type(video) == "string" and video ~= "") and video or nil,
		duration = normalize_duration(raw.duration),
		updated = normalize_updated(raw.updated),
	}
end

-- Compat vigente de un item: manda la del catálogo (`list`); si el item no la
-- trae y es el que está en pantalla, vale la de `status`.
function M.effective(item: any, status: any): any
	local own = M.normalize(if type(item) == "table" then item.compat else nil)
	if own.state ~= "unknown" then
		return own
	end
	if type(item) == "table" and type(status) == "table" and status.id ~= nil and status.id == item.id then
		return M.normalize(status.compat)
	end
	return own
end

-- ¿Perdió interactividad? `full` y `unknown` no avisan.
function M.warns(compat: any): boolean
	if type(compat) ~= "table" then
		return false
	end
	return compat.state == "partial" or compat.state == "unsupported"
end

-- Decisión de la card: el toggle del store manda (`false` apaga el aviso).
function M.warns_item(item: any, status: any, enabled: any): boolean
	if enabled == false then
		return false
	end
	return M.warns(M.effective(item, status))
end

return M
