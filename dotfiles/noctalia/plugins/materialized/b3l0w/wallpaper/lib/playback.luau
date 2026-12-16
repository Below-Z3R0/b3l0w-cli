--!strict
-- Reproducción: aplicar, detener y leer el estado de los procesos.
--
-- El proceso lo lanza y lo mata el CLI (`b3l0w we`); acá queda la traducción
-- del item a la petición, la descarga de las imágenes remotas y el host
-- nativo que sólo el service puede tocar (setWallpaper, paleta, repaint).
-- Un solo camino por tipo: motor y video van al CLI, imagen y wallhaven al
-- host. Nunca los dos.

local cli = require("./cli.luau")
local compat = require("./compat.luau")

local M = {}

-- Cada cuánto se le pregunta al CLI qué hay corriendo. Es el único costo de
-- fondo del service: un `we status --json` liviano cada 2 s.
M.STATUS_MS = 2000

local function starts_with_slash(value: any): boolean
	return type(value) == "string" and string.sub(value, 1, 1) == "/"
end

-- Una entrada de `we status` puede traer el item anidado; se aceptan las dos.
local function fields(entry: any): any
	if type(entry) ~= "table" then
		return {}
	end
	local nested = entry.item
	if type(nested) == "table" then
		local merged: any = {}
		for key, value in pairs(entry) do
			merged[key] = value
		end
		for key, value in pairs(nested) do
			if merged[key] == nil then
				merged[key] = value
			end
		end
		return merged
	end
	return entry
end

local function first_string(source: any, keys: { string }): string?
	for _, key in ipairs(keys) do
		local value = source[key]
		if type(value) == "string" and value ~= "" then
			return value
		end
	end
	return nil
end

local function first_number(source: any, keys: { string }): number?
	for _, key in ipairs(keys) do
		local value = tonumber(source[key])
		if type(value) == "number" and value == value then
			return value
		end
	end
	return nil
end

-- `we status` -> la forma de `wes_status`. Toma el primer proceso vivo; un
-- item cuenta como corriendo si el backend lo dice (`alive`; `running` y
-- `active` son alias de las versiones viejas).
--
-- `paused` sólo se afirma si el backend lo manda: si el campo no viene
-- queda `nil` (desconocido) y el service conserva la pausa que puso el
-- usuario. Con `false` inventado, cada poll apagaba la pausa y no había
-- forma de reanudar.
function M.map_status(decoded: any): any
	local out: { [string]: any } = { running = false, paused = false }
	for _, entry in ipairs(M.processes(decoded)) do
		out.running = true
		out.paused = if entry.paused == nil then nil else entry.paused == true
		out.id = first_string(entry, { "id", "wallpaper", "bg" })
		out.title = first_string(entry, { "title", "name" })
		out.output = first_string(entry, { "output", "screen", "screen_root" })
		out.fps = first_number(entry, { "fps" })
		out.since = first_number(entry, { "started", "since", "started_at", "startedAt" })
		-- Compat de la escena en pantalla (puede venir anidada en `item`): la
		-- card del wallpaper aplicado la usa si el catálogo no la trae.
		if entry.compat ~= nil then
			out.compat = compat.normalize(entry.compat)
		end
		return out
	end
	return out
end

-- La pausa tras un sondeo: `mapped.paused` es `nil` cuando el backend no
-- mandó el campo (no se sabe) y `false`/`true` cuando sí. Con el campo
-- ausente se conserva la pausa vigente: pisarla con `false` en cada poll
-- apagaba la pausa y no había forma de reanudar.
function M.merge_paused(current: any, mapped: any): boolean
	if type(mapped) == "table" and mapped.paused ~= nil then
		return mapped.paused == true
	end
	return current == true
end

-- Entradas vivas de `we status`, normalizadas (item anidado incluido). Un
-- entry cuenta como vivo si el backend lo dice (`running`, `active`, `alive`).
function M.processes(decoded: any): { any }
	local out: { any } = {}
	if type(decoded) ~= "table" then
		return out
	end
	local list = decoded.items
	if type(list) ~= "table" then
		list = decoded
	end
	for _, raw in ipairs(list) do
		local entry = fields(raw)
		local alive = (entry.running == true) or (entry.active == true) or (entry.alive == true)
		if alive then
			out[#out + 1] = entry
		end
	end
	return out
end

-- PIDs de los procesos vivos: `kill -STOP`/`-CONT` es el único camino para
-- pausar mpvpaper sin `we pause` en el backend (F3a-03).
function M.pids(decoded: any): { number }
	local out: { number } = {}
	for _, entry in ipairs(M.processes(decoded)) do
		local pid = tonumber(entry.pid)
		if type(pid) == "number" and pid == pid and pid > 0 then
			out[#out + 1] = math.floor(pid)
		end
	end
	return out
end

-- Una señal por PID, en un solo comando. Sin PIDs no se lanza nada.
function M.signal_pids(pids: any, paused: boolean): ()
	local list: { string } = {}
	if type(pids) == "table" then
		for _, raw in ipairs(pids) do
			local pid = tonumber(raw)
			if type(pid) == "number" and pid == pid and pid > 0 then
				list[#list + 1] = tostring(math.floor(pid))
			end
		end
	end
	if #list == 0 then
		return
	end
	local sig = paused and "STOP" or "CONT"
	noctalia.runAsync("kill -" .. sig .. " " .. table.concat(list, " ") .. " 2>/dev/null; true", nil, 3000)
end

-- `we status` crudo: lo usa la pausa, que necesita todos los PIDs y no sólo el
-- primero (F3a-03).
function M.status_raw(cb: (decoded: any?, err: string?) -> ()): ()
	cli.status(function(decoded: any, err: string?)
		cb(decoded, err)
	end)
end

-- `we status`: (status, nil) o (nil, error).
function M.status(cb: (status: any?, err: string?) -> ()): ()
	cli.status(function(decoded: any, err: string?)
		if err then
			cb(nil, err)
			return
		end
		cb(M.map_status(decoded), nil)
	end)
end

-- Reengancha la superficie de fondo: Umbriel no repinta una superficie que ya
-- existe, así que se apaga y se vuelve a encender. Es el único camino que
-- fuerza el repintado desde el plugin.
function M.repaint(output: string, path: string?): ()
	if type(output) ~= "string" or output == "" then
		return
	end
	if path then
		noctalia.setWallpaper(output, path)
	end
	noctalia.setWallpaperEnabled(output, false)
	noctalia.runAsync("sleep 0.12", function()
		noctalia.setWallpaperEnabled(output, true)
	end)
end

-- La paleta se genera desde una imagen: se le pasa el still del wallpaper y se
-- apaga la superficie para que no tape la animación.
function M.palette(output: string, item: any, enabled: boolean): ()
	if not enabled or type(item) ~= "table" then
		return
	end
	local still = item.thumb or item.preview
	if type(still) ~= "string" or still == "" then
		return
	end
	noctalia.setWallpaper(output, still)
	noctalia.setWallpaperEnabled(output, false)
end

-- Un solo wallpaper por salida: antes de pintar una imagen se bajan los
-- procesos de esa salida (motor o mpvpaper). Sin esto quedan dos fondos
-- compitiendo por la GPU y la imagen queda tapada por el motor.
local function stop_streams(output: string, cb: () -> ()): ()
	if type(output) ~= "string" or output == "" then
		cb()
		return
	end
	cli.stop(output, function(_decoded: any, _err: string?)
		cb()
	end)
end

-- Una imagen local no corre ningún motor: se detiene lo que hubiera y el host
-- la pinta directo.
local function set_image(output: string, path: string, cb: ((ok: boolean, err: string?) -> ())): ()
	stop_streams(output, function()
		M.repaint(output, path)
		cb(true, nil)
	end)
end

-- Wallhaven: el host necesita una ruta local, así que se baja una vez y se
-- cachea por id en la carpeta de descargas elegida.
local function apply_remote(req: any, cb: ((ok: boolean, err: string?) -> ())): ()
	local item = req.item
	if type(item.full) ~= "string" or item.full == "" then
		cb(false, "sin url de imagen")
		return
	end
	local dir = type(req.images_dir) == "string" and req.images_dir or ""
	if dir == "" then
		cb(false, "sin carpeta de descargas")
		return
	end
	local ext = string.match(item.full, "%.(%w+)$")
	ext = type(ext) == "string" and string.lower(ext) or "jpg"
	local dest = dir .. "/" .. item.id .. "." .. ext
	if noctalia.fileExists(dest) then
		set_image(req.output, dest, cb)
		return
	end
	noctalia.download(item.full, dest, function(ok: boolean)
		if not ok or not noctalia.fileExists(dest) then
			cb(false, "no se pudo descargar")
			return
		end
		set_image(req.output, dest, cb)
	end)
end

-- apply(req, cb): req = { item, output, opts, props, video, images_dir }.
-- cb(ok, err). El item manda: `engine` para el workshop, `video` para un
-- archivo local, imagen/wallhaven para el host.
function M.apply(req: any, cb: ((ok: boolean, err: string?) -> ())): ()
	if type(req) ~= "table" or type(req.item) ~= "table" then
		cb(false, "item inválido")
		return
	end
	local item = req.item
	local output = req.output

	if item.type == "wallhaven" then
		apply_remote(req, cb)
		return
	end

	if item.type == "image" then
		local path = item.file or item.id
		if type(path) ~= "string" or path == "" then
			cb(false, "sin ruta de imagen")
			return
		end
		set_image(output, path, cb)
		return
	end

	if item.type == "video" and starts_with_slash(item.file or item.id) then
		cli.apply({
			kind = "video",
			file = item.file or item.id,
			output = output,
			video = req.video,
		}, function(decoded: any, err: string?)
			cb(err == nil, err)
		end)
		return
	end

	-- Workshop (scene/web/video de Steam): el motor.
	cli.apply({
		kind = "engine",
		id = item.id,
		output = output,
		opts = req.opts,
		props = req.props,
	}, function(decoded: any, err: string?)
		cb(err == nil, err)
	end)
end

-- stop: sin salida, el CLI barre todas. El service limpia `last` después.
function M.stop(outputs: (string | { string })?, cb: ((ok: boolean, err: string?) -> ())?): ()
	cli.stop(outputs, function(decoded: any, err: string?)
		if cb then
			cb(err == nil, err)
		end
	end)
end

-- Pausa por patrón de línea de comandos, para cuando `we status` no da PIDs:
-- el motor lleva `--screen-root <out>` y mpvpaper lleva la salida como
-- argumento suelto, así que se buscan los dos (F3a-03).
function M.signal(output: string, paused: boolean): ()
	if type(output) ~= "string" or output == "" or output == "*" then
		return
	end
	local sig = paused and "STOP" or "CONT"
	local patterns = {
		"[l]inux-wallpaperengine.*--screen-root " .. output,
		"[m]pvpaper.*" .. output,
	}
	local partes: { string } = {}
	for _, pattern in ipairs(patterns) do
		-- El patrón va citado: un nombre de salida con apóstrofo rompía la
		-- comilla y el comando entero.
		partes[#partes + 1] = "for p in $(pgrep -f " .. cli.quote(pattern) .. " 2>/dev/null); do kill -" .. sig .. " \"$p\" 2>/dev/null; done"
	end
	noctalia.runAsync(table.concat(partes, "; ") .. "; true", nil, 3000)
end

-- Color sólido: el CLI escribe el PNG y el host lo pinta.
function M.color(hex: string, dir: string, cb: ((path: string?, err: string?) -> ())): ()
	local out = dir .. "/wallpapers/color-" .. hex .. ".png"
	noctalia.runAsync("mkdir -p " .. cli.quote(dir .. "/wallpapers"), nil, 3000)
	cli.text("we", { "solid", "--color", "#" .. hex, "--out", out }, function(_stdout: string?, err: string?)
		if err then
			cb(nil, err)
			return
		end
		if not noctalia.fileExists(out) then
			cb(nil, "el CLI no escribió la imagen")
			return
		end
		cb(out, nil)
	end)
end

return M
