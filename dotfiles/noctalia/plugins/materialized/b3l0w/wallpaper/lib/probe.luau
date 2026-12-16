--!strict
-- Medición de GPU por wallpaper: umbral, fases y qué medir.
--
-- `gpuprobe` lee los contadores (sysfs); este módulo decide con ellos. Todo lo
-- que no lee el host es puro y se prueba con fixtures: un perfil inventado
-- tiene que dar el mismo veredicto que uno medido.

local gpuprobe = require("./gpuprobe.luau")

local M = {}

M.DEFAULT_THRESHOLD = 85
M.WARMUP_MS = 3000
M.SAMPLE_MS = 4000

-- Umbral de ocupación: entero 1..100, 85 por defecto. 0 o negativo bloquearía
-- todo y 100 nunca bloquearía nada.
function M.threshold(value: any): number
	local n = tonumber(value)
	if type(n) ~= "number" or n ~= n or n == math.huge or n == -math.huge then
		return M.DEFAULT_THRESHOLD
	end
	n = math.floor(n)
	if n < 1 then
		return 1
	end
	if n > 100 then
		return 100
	end
	return n
end

local function duration(value: any, fallback: number): number
	local n = tonumber(value)
	if type(n) ~= "number" or n ~= n or n == math.huge or n == -math.huge or n < 0 then
		return fallback
	end
	return math.floor(n)
end

function M.warmup(value: any): number
	return duration(value, M.WARMUP_MS)
end

function M.sample(value: any): number
	return duration(value, M.SAMPLE_MS)
end

-- "heavy" cuando el GPU estuvo ocupado por encima del umbral. Sin perfil no se
-- bloquea nada: la falta de datos no es una condena.
function M.verdict(profile: any, threshold: any): string
	if type(profile) ~= "table" or type(profile.busy_pct) ~= "number" then
		return "ok"
	end
	return gpuprobe.classify(profile, M.threshold(threshold))
end

function M.heavy(profile: any, threshold: any): boolean
	return M.verdict(profile, threshold) == "heavy"
end

-- Avance de la máquina de fases: "start" (calentar), "sample" (medir), "finish"
-- (cerrar) o "wait". El service la llama en cada tick con el tiempo transcurrido.
function M.step(phase: any, elapsed: number, warmup: any, sample: any): string
	if phase == "warmup" then
		if elapsed >= M.warmup(warmup) then
			return "sample"
		end
		return "wait"
	end
	if phase == "sample" then
		if elapsed >= M.sample(sample) then
			return "finish"
		end
		return "wait"
	end
	return "wait"
end

-- `probe_all`: qué items faltan medir. Se saltean los ya bloqueados y los que
-- ya tienen resultado, para no repetir la ventana de 7 s por item.
function M.queue(items: any, blocklist: any, results: any): { string }
	local out: { string } = {}
	if type(items) ~= "table" then
		return out
	end
	local blocked = type(blocklist) == "table" and blocklist or {}
	local done = type(results) == "table" and results or {}
	for _, item in ipairs(items) do
		if type(item) == "table" and type(item.id) == "string" and item.id ~= "" then
			if blocked[item.id] == nil and done[item.id] == nil then
				out[#out + 1] = item.id
			end
		end
	end
	return out
end

return M
