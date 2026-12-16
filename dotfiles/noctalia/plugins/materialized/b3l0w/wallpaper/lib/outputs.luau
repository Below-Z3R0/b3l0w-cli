--!strict
-- Salidas de video sobre las que actúa el service.
--
-- `"*"` es una acción del panel ("todas"), no un nombre de salida: mandarlo al
-- CLI arma `--output '*'` y el motor no arranca en ningún monitor. Este módulo
-- resuelve la lista real una sola vez, sin tocar el host, para que el service
-- nunca lo propague (F3a-02).

local M = {}

function M.is_real(name: any): boolean
	return type(name) == "string" and name ~= "" and name ~= "*"
end

-- Nombres reales de una lista del host (`{ { name = "eDP-1" }, ... }` o
-- `{ "eDP-1", ... }`), sin vacíos, sin `"*"` y sin repetir.
function M.real(list: any): { string }
	local out: { string } = {}
	if type(list) ~= "table" then
		return out
	end
	local seen: { [string]: boolean } = {}
	for _, entry in ipairs(list) do
		local name = type(entry) == "table" and entry.name or entry
		if M.is_real(name) and not seen[name] then
			seen[name] = true
			out[#out + 1] = name
		end
	end
	return out
end

-- Salidas donde relanzar: la actual si es real; si no (`nil` o `"*"`), todas
-- las que reporta el host.
function M.targets(list: any, current: any): { string }
	if M.is_real(current) then
		return { current :: string }
	end
	return M.real(list)
end

-- Trabajos de relanzamiento: cada salida con su propio id, tomados de los
-- procesos vivos (`{ [output] = { id = ... } }`). Sin procesos se cae a un
-- trabajo por salida real con el id del status. Ordenado por salida para que
-- dos corridas iguales hagan lo mismo (F3a-07).
function M.jobs(procs: any, status: any, list: any): { { id: string, output: string } }
	local out: { { id: string, output: string } } = {}
	if type(procs) == "table" then
		for output, proc in pairs(procs) do
			local id = type(proc) == "table" and proc.id or nil
			if M.is_real(output) and type(id) == "string" and id ~= "" then
				out[#out + 1] = { id = id, output = output }
			end
		end
	end
	if #out == 0 and type(status) == "table" and type(status.id) == "string" and status.id ~= "" then
		for _, name in ipairs(M.targets(list, status.output)) do
			out[#out + 1] = { id = status.id, output = name }
		end
	end
	table.sort(out, function(a, b)
		return a.output < b.output
	end)
	return out
end

-- El `last` guardado puede ser el comodín "*" (se aplicó a todas las
-- salidas): al arrancar hay que relanzar en cada salida real, no sólo en la
-- última que respondió.
function M.last_jobs(last: any, list: any): { { id: string, output: string } }
	local out: { { id: string, output: string } } = {}
	if type(last) ~= "table" then
		return out
	end
	local id = last.id
	if type(id) ~= "string" or id == "" then
		return out
	end
	local output = last.output
	if type(output) ~= "string" or output == "" then
		return out
	end
	if output == "*" then
		for _, name in ipairs(M.real(list)) do
			out[#out + 1] = { id = id, output = name }
		end
		return out
	end
	out[#out + 1] = { id = id, output = output }
	return out
end

-- Poda de procesos: deja sólo las salidas que siguen vivas según `we status`.
-- Dentro de la ventana de gracia NO se poda: un apply recién lanzado puede
-- todavía no figurar en `we status` y, si se podara, las opciones no lo
-- relanzarían (F3a-08).
function M.prune(procs: any, alive: any, grace: boolean?): { [string]: any }
	local out: { [string]: any } = {}
	if type(procs) ~= "table" or type(alive) ~= "table" then
		return out
	end
	if grace == true then
		for output, proc in pairs(procs) do
			out[output] = proc
		end
		return out
	end
	for output, proc in pairs(procs) do
		if alive[output] == true then
			out[output] = proc
		end
	end
	return out
end

return M
