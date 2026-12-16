-- Spec de playback: camino de imagen/Wallhaven (orden stop → setWallpaper) y
-- traducción de `we status`. Sin procesos ni sesión gráfica: stubs de cli/host.
local total = 0
local fallos = 0

local function ok(cond, nombre, detalle)
	total = total + 1
	if cond then
		return
	end
	fallos = fallos + 1
	print(string.format("  FALLO %s %s", nombre, detalle or ""))
end

local function eq(a, b, nombre)
	ok(a == b, nombre, "esperado=" .. tostring(b) .. " obtenido=" .. tostring(a))
end

-- ── stubs del host y del CLI ─────────────────────────────────────────────
local orden = {}
local archivos = {}
local comandos = {}
local ultimo_cmd = nil

noctalia = {
	setWallpaper = function(out, path)
		orden[#orden + 1] = "set " .. tostring(out) .. " " .. tostring(path)
	end,
	setWallpaperEnabled = function() end,
	runAsync = function(cmd, cb)
		ultimo_cmd = cmd
		comandos[#comandos + 1] = cmd
		orden[#orden + 1] = "async"
		if cb then
			cb({ exitCode = 0, stdout = "", stderr = "" })
		end
	end,
	fileExists = function(path)
		return archivos[path] == true
	end,
	download = function(url, dest, cb)
		orden[#orden + 1] = "download"
		archivos[dest] = true
		cb(true)
	end,
}

cli.stop = function(outputs, cb)
	orden[#orden + 1] = "stop " .. tostring(outputs)
	if cb then
		cb({ ok = true }, nil)
	end
end

cli.apply = function(req, cb)
	orden[#orden + 1] = "apply " .. tostring(req.kind) .. " " .. tostring(req.output)
	cb({ ok = true }, nil)
end

-- ── F3a-01: imagen detiene el motor antes de pintar ──────────────────────
orden = {}
local ok_img, err_img = nil, nil
playback.apply({
	item = { id = "/pics/a.png", file = "/pics/a.png", type = "image" },
	output = "eDP-1",
}, function(ok, err)
	ok_img = ok
	err_img = err
end)
eq(ok_img, true, "imagen aplica")
eq(err_img, nil, "imagen sin error")
eq(orden[1], "stop eDP-1", "imagen detiene la salida antes de pintar")
eq(orden[2], "set eDP-1 /pics/a.png", "imagen pinta después del stop")

-- Wallhaven: la descarga va primero y el stop justo antes del set.
orden = {}
archivos = {}
playback.apply({
	item = { id = "w1", type = "wallhaven", full = "https://w/1.jpg" },
	output = "HDMI-A-1",
	images_dir = "/dl",
}, function(ok)
	ok_img = ok
end)
eq(ok_img, true, "wallhaven aplica")
local i_stop, i_set = nil, nil
for i, paso in ipairs(orden) do
	if paso == "stop HDMI-A-1" and i_stop == nil then
		i_stop = i
	end
	if paso == "set HDMI-A-1 /dl/w1.jpg" and i_set == nil then
		i_set = i
	end
end
ok(i_stop ~= nil and i_set ~= nil, "wallhaven detiene y pinta la salida")
ok(i_stop < i_set, "wallhaven detiene antes de pintar")

-- Wallhaven cacheado: ya está en disco, igual detiene antes de pintar.
orden = {}
archivos = { ["/dl/w2.png"] = true }
playback.apply({
	item = { id = "w2", type = "wallhaven", full = "https://w/2.png" },
	output = "eDP-1",
	images_dir = "/dl",
}, function() end)
eq(orden[1], "stop eDP-1", "wallhaven cacheado detiene primero")
eq(orden[2], "set eDP-1 /dl/w2.png", "wallhaven cacheado usa el archivo local")

-- El motor sigue su camino: sin stop (el CLI reemplaza el proceso).
orden = {}
playback.apply({
	item = { id = "123", type = "scene" },
	output = "eDP-1",
	opts = { fps = 30 },
}, function(ok)
	ok_img = ok
end)
eq(orden[1], "apply engine eDP-1", "engine va al CLI sin stop previo")
eq(ok_img, true, "engine aplica")

-- Video local: también al CLI, con kind video.
orden = {}
playback.apply({
	item = { id = "/vids/b.mp4", file = "/vids/b.mp4", type = "video" },
	output = "eDP-1",
}, function() end)
eq(orden[1], "apply video eDP-1", "video local usa kind video")

-- Errores de entrada: no tocan el host.
orden = {}
playback.apply({ item = { type = "wallhaven", id = "x" }, output = "eDP-1" }, function(ok, err)
	eq(ok, false, "wallhaven sin url falla")
	eq(err, "sin url de imagen", "wallhaven sin url reporta el motivo")
end)
playback.apply({ item = { type = "wallhaven", id = "x", full = "https://w/x.jpg" }, output = "eDP-1" }, function(ok, err)
	eq(ok, false, "wallhaven sin carpeta falla")
	eq(err, "sin carpeta de descargas", "wallhaven sin carpeta reporta el motivo")
end)
eq(#orden, 0, "los errores no tocan el host")

-- ── F3a-03: pausa por PID, también para mpvpaper ────────────────────────
local status_dos = {
	ok = true,
	items = {
		{ alive = true, pid = 111, output = "eDP-1", id = "1" },
		{ alive = true, pid = "222", output = "HDMI-A-1", id = "/v/a.mp4" },
		{ alive = false, pid = 333 },
	},
}
local pids = playback.pids(status_dos)
eq(#pids, 2, "pids cuenta los procesos vivos")
eq(pids[1], 111, "pids lee el número")
eq(pids[2], 222, "pids acepta el pid como texto")
eq(#playback.pids({ ok = false }), 0, "pids sin procesos")
eq(#playback.pids(nil), 0, "pids sin respuesta")

-- Un solo comando con todos los pids: SIGSTOP para pausar, SIGCONT para seguir.
ultimo_cmd = nil
playback.signal_pids(pids, true)
ok(type(ultimo_cmd) == "string" and ultimo_cmd:find("kill %-STOP 111 222") ~= nil, "signal_pids manda STOP a todos", tostring(ultimo_cmd))
ultimo_cmd = nil
playback.signal_pids({ 222 }, false)
ok(type(ultimo_cmd) == "string" and ultimo_cmd:find("kill %-CONT 222") ~= nil, "signal_pids manda CONT", tostring(ultimo_cmd))
ultimo_cmd = nil
playback.signal_pids({}, true)
eq(ultimo_cmd, nil, "signal_pids sin pids no lanza nada")

-- Sin pids se cae al patrón por salida: motor por --screen-root y mpvpaper por
-- la salida suelta.
ultimo_cmd = nil
playback.signal("eDP-1", true)
ok(type(ultimo_cmd) == "string" and ultimo_cmd:find("pvpaper") ~= nil, "signal cubre mpvpaper", tostring(ultimo_cmd))
ok(type(ultimo_cmd) == "string" and ultimo_cmd:find("screen%-root eDP%-1") ~= nil, "signal cubre el motor", tostring(ultimo_cmd))
ok(type(ultimo_cmd) == "string" and ultimo_cmd:find("kill %-STOP") ~= nil, "signal pausa", tostring(ultimo_cmd))
ultimo_cmd = nil
playback.signal("*", true)
eq(ultimo_cmd, nil, "signal ignora el comodín")

-- ── F-review-8: la salida y el dataDir van citados ──────────────────────
-- Un nombre de salida con apóstrofo rompía la comilla y el comando entero
-- (el pgrep se comía el resto de la línea).
comandos = {}
playback.signal("DP-1's", true)
local senal = comandos[#comandos]
ok(type(senal) == "string" and string.find(senal, "DP%-1'\\''s'") ~= nil, "signal cita la salida con apóstrofo", tostring(senal))
ok(type(senal) == "string" and string.find(senal, "pgrep %-f '") ~= nil, "signal cita el patrón del pgrep", tostring(senal))
comandos = {}
playback.color("aabbcc", "/data dir", function() end)
local mkdir = comandos[1]
ok(type(mkdir) == "string" and string.find(mkdir, "'/data dir/wallpapers'") ~= nil, "color cita el dataDir", tostring(mkdir))

-- ── F3a-13: map_status (we status -> wes_status) ────────────────────────
-- F-review-4: el shape REAL de `we status --json` es
-- `{ output, pid, id, kind, alive, started, paused, log, compat }`: `alive` es
-- lo que dice si corre y `started` es la época de arranque. El spec fijaba
-- `running/title/fps/since`, que el backend nunca emite: un contrato ficticio
-- esconde los bugs de contrato.
local vacio = playback.map_status(nil)
eq(vacio.running, false, "map_status sin respuesta no corre")
eq(vacio.paused, false, "map_status sin respuesta no pausa")
eq(playback.map_status({ ok = false }).running, false, "map_status ok=false")

local uno = playback.map_status({ ok = true, items = {
	{ output = "eDP-1", pid = 42, id = "123", kind = "engine", alive = true, started = 1000, paused = true, log = "/tmp/we.log" },
} })
eq(uno.running, true, "map_status: alive significa corriendo")
eq(uno.id, "123", "map_status toma el id")
eq(uno.output, "eDP-1", "map_status toma la salida")
eq(uno.since, 1000, "map_status: started se mapea a since")
eq(uno.paused, true, "map_status toma paused")
eq(uno.fps, nil, "map_status no inventa fps (el backend no lo emite)")
eq(uno.title, nil, "map_status no inventa title (el backend no lo emite)")

-- Sin el campo `paused` (el backend no lo emite) el estado de la pausa es
-- "desconocido": nil, nunca false inventado.
local sin_paused = playback.map_status({ ok = true, items = {
	{ output = "eDP-1", pid = 42, id = "123", alive = true, started = 1000 },
} })
eq(sin_paused.paused, nil, "map_status sin paused no lo inventa")
eq(sin_paused.running, true, "map_status sin paused sigue corriendo")

local anidado = playback.map_status({ items = {
	{ alive = true, output = "HDMI-A-1", item = { id = "/v/a.mp4", title = "video" } },
} })
eq(anidado.id, "/v/a.mp4", "map_status desenvuelve el item anidado")
eq(anidado.title, "video", "map_status usa el título anidado")

-- Contrato nuevo: `status --json` trae `compat` (plano o anidado en el item).
local con_compat = playback.map_status({ ok = true, items = {
	{ alive = true, id = "123", output = "eDP-1", compat = { state = "partial", video = "/tmp/123.mp4", duration = 10 } },
} })
eq(con_compat.compat.state, "partial", "map_status parsea compat parcial")
eq(con_compat.compat.video, "/tmp/123.mp4", "map_status parsea el MP4 del compat")
local compat_anidado = playback.map_status({ items = {
	{ alive = true, id = "7", output = "eDP-1", item = { id = "7", compat = { state = "unsupported" } } },
} })
eq(compat_anidado.compat.state, "unsupported", "map_status parsea compat del item anidado")
local sin_compat = playback.map_status({ items = { { alive = true, id = "1", output = "eDP-1" } } })
eq(sin_compat.compat, nil, "map_status sin compat no inventa el campo")

-- Dos procesos: manda el primero vivo; el pidfile viejo (alive=false) se
-- ignora y una respuesta plana (sin items) también se acepta.
local dos = playback.map_status({ ok = true, items = {
	{ alive = false, pid = 999, id = "fantasma" },
	{ alive = true, output = "eDP-1", id = "vivo" },
	{ alive = true, output = "HDMI-A-1", id = "segundo" },
} })
eq(dos.id, "vivo", "map_status saltea el proceso muerto")
eq(dos.output, "eDP-1", "map_status usa la salida del primero vivo")
eq(playback.map_status({ { alive = true, id = "plano" } }).id, "plano", "map_status acepta array plano")

-- Los alias viejos (`running`/`active`) se siguen aceptando, pero el contrato
-- es `alive`: si el spec se apoyara en ellos, volvería a fingir el contrato.
local alias = playback.map_status({ items = { { running = true, id = "viejo" } } })
eq(alias.running, true, "map_status acepta el alias running")

-- ── F-review-3: la pausa sobrevive a un sondeo sin el campo ─────────────
-- El backend no emite `paused`: si el service lo pisa con false en cada poll,
-- la pausa no se puede reanudar (se apagaba sola a los 2 s).
eq(playback.merge_paused(true, sin_paused), true, "merge_paused conserva la pausa si el backend no manda el campo")
eq(playback.merge_paused(false, sin_paused), false, "merge_paused conserva la pausa apagada")
eq(playback.merge_paused(true, { paused = true }), true, "merge_paused respeta paused=true")
eq(playback.merge_paused(false, { paused = true }), true, "merge_paused respeta el paused=true del backend")
eq(playback.merge_paused(true, { paused = false }), false, "merge_paused respeta el paused=false del backend")
eq(playback.merge_paused(true, nil), true, "merge_paused sin sondeo conserva la pausa")
eq(playback.merge_paused(false, nil), false, "merge_paused sin sondeo no inventa pausa")

print(string.format("  %d/%d checks OK", total - fallos, total))
if fallos > 0 then
	error(string.format("%d fallos", fallos))
end
