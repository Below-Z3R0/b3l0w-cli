--!nocheck
-- Spec del service de Audio (P3): allowlist, argv separado, timeouts, la
-- lectura del estado y las acciones de volumen, mute, default y EasyEffects.
--
-- El stub de host registra cada `runAsync` en `commands` y devuelve la
-- respuesta sembrada con `reply_run`.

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

local function cmdsWith(...)
	local args = { ... }
	local out = {}
	for _, cmd in ipairs(commands) do
		local hit = #cmd.argv >= #args
		for index = 1, #args do
			if cmd.argv[index] ~= args[index] then hit = false end
		end
		if hit then table.insert(out, cmd) end
	end
	return out
end

local function request(payload)
	fire(keys.request, payload)
end

local function lastAudio()
	local out = nil
	for _, item in ipairs(sent) do
		if item.key == keys.audio then out = item.value end
	end
	return out
end

local function lastArg(cmd, index)
	if cmd == nil then return nil end
	return cmd.argv[index]
end

-- ── 1. el contrato de acciones ──────────────────────────────────────────────

for _, name in ipairs({ "audio", "audio-set", "ee-preset", "ee-bypass", "ee-refresh" }) do
	local found = false
	for _, action in ipairs(keys.actions) do
		if action == name then found = true end
	end
	check("keys.actions declara " .. name, found)
	check("el service implementa " .. name, ACTIONS[name] ~= nil)
end

check("el audio es una pagina local",
	TARGETS.audio ~= nil and TARGETS.audio.kind == "page" and TARGETS.audio.page == "audio")

-- ── 2. la lectura del estado ────────────────────────────────────────────────

local STATUS = [[
Audio
 ├─ Devices:
 │      48. Built-in Audio                      [alsa]
 │
 ├─ Sinks:
 │  *   59. Built-in Audio Analog Stereo        [vol: 1.20]
 │
 ├─ Sources:
 │  *   60. Built-in Audio Analog Stereo        [vol: 0.28 MUTED]
 │
 ├─ Filters:
 │
 └─ Streams:
]]

reset_replies()
reply_run({ exitCode = 0, stdout = STATUS })
reply_run({ exitCode = 0, stdout = "59\talsa_output.pci-0000_00_1f.3.analog-stereo\taudio/sink\t*\n" })
reply_run({ exitCode = 0, stdout = "60\talsa_input.pci-0000_00_1f.3.analog-stereo\taudio/source\t*\n" })
reply_run({ exitCode = 0, stdout = "59\talsa_output.pci-0000_00_1f.3.analog-stereo\tPipeWire\ts32le 2ch 48000Hz\tRUNNING\n" })
reply_run({ exitCode = 0, stdout = "60\talsa_input.pci-0000_00_1f.3.analog-stereo\tPipeWire\ts32le 2ch 48000Hz\tSUSPENDED\n" })

local antes = #commands
request({ action = "audio", nonce = "a1" })
check("la lectura lanza los cinco comandos", #commands == antes + 5, #commands - antes)
check("lee el estado de wpctl", #cmdsWith("wpctl", "status") == 1)
check("lee la lista de sinks de wpctl", #cmdsWith("wpctl", "list", "audio", "sinks") == 1)
check("lee la lista de sources de wpctl", #cmdsWith("wpctl", "list", "audio", "sources") == 1)
check("lee los sinks de pactl", #cmdsWith("pactl", "list", "sinks", "short") == 1)
check("lee los sources de pactl", #cmdsWith("pactl", "list", "sources", "short") == 1)

local audio = lastAudio()
check("el estado queda listo", audio ~= nil and audio.status == "ready", audio and audio.status)
check("publica los sinks", audio ~= nil and audio.devices ~= nil and #audio.devices.sinks == 1,
	audio and audio.devices and audio.devices.sinks and #audio.devices.sinks)
check("publica el volumen del sink",
	audio ~= nil and audio.devices.sinks[1].volume == 1.20,
	audio and audio.devices.sinks[1].volume)
check("publica el mute de la entrada",
	audio ~= nil and audio.devices.sources[1].muted == true,
	audio and audio.devices.sources[1].muted)
check("publica el default del sink",
	audio ~= nil and audio.devices.sinks[1].default == true,
	audio and audio.devices.sinks[1].default)
check("publica el hardware", audio ~= nil and #audio.devices.cards == 1,
	audio and audio.devices.cards and #audio.devices.cards)
check("publica el codec", audio ~= nil and #audio.codecs.sinks == 1,
	audio and audio.codecs and audio.codecs.sinks and #audio.codecs.sinks)
check("publica el formato", audio ~= nil and audio.codecs.sinks[1].format == "s32le",
	audio and audio.codecs.sinks[1].format)
check("publica el rate", audio ~= nil and audio.codecs.sinks[1].rate == 48000,
	audio and audio.codecs.sinks[1].rate)
check("EasyEffects no se detecto como activo", audio ~= nil and audio.ee.active == false,
	audio and audio.ee and audio.ee.active)
check("el estado no publica ningun preset", audio ~= nil and #audio.ee.presets.output == 0)
check("sin bluetooth no hay codec de bluetooth", audio ~= nil and audio.codecs.bluetooth == nil)

-- El timeout de lectura es corto (5 s).
local statusCmds = cmdsWith("wpctl", "status")
check("la lectura usa un timeout de 5 s", statusCmds[1] ~= nil and statusCmds[1].timeout == 5000,
	statusCmds[1] and statusCmds[1].timeout)

-- ── 3. la allowlist de binarios ────────────────────────────────────────────

for _, cmd in ipairs(commands) do
	local bin = tostring(cmd.argv[1])
	-- `b3l0w` es el probe del doctor (no un comando de audio).
	check("el binario esta en la allowlist: " .. bin,
		bin == "wpctl" or bin == "pactl" or bin == "pw-dump" or bin == "easyeffects"
			or bin == "b3l0w")
	check("ningun comando de audio pasa por un shell", bin ~= "sh" and bin ~= "bash")
	for _, arg in ipairs(cmd.argv) do
		local text = tostring(arg)
		check("ningun argumento trae sudo", text ~= "sudo")
		check("ningun argumento trae pacman", text ~= "pacman")
		check("ningun argumento trae docker", text ~= "docker")
	end
end

-- ── 4. el volumen ───────────────────────────────────────────────────────────

reset_replies()
reply_run({ exitCode = 0 })
request({ action = "audio-set", nonce = "a2", id = 59, op = "volume", value = 1.25 })
local setVol = cmdsWith("wpctl", "set-volume", "59", "1.25")
check("el volumen se aplica con wpctl", #setVol == 1, #setVol)
check("el valor del volumen va con dos decimales", #setVol == 1 and setVol[1].argv[4] == "1.25",
	setVol[1] and setVol[1].argv[4])
check("el cambio de audio usa un timeout de 15 s", #setVol == 1 and setVol[1].timeout == 15000,
	setVol[1] and setVol[1].timeout)

-- Un id invalido NO llega a armar un argv.
reset_replies()
local antesBad = #commands
request({ action = "audio-set", nonce = "a3", id = "59; rm -rf /", op = "volume", value = 1.0 })
check("un id con shell no lanza nada", #commands == antesBad, #commands - antesBad)
check("el id invalido se avisa", lastAudio() ~= nil and lastAudio().error ~= nil)

-- Un volumen fuera de rango tampoco.
reset_replies()
antesBad = #commands
request({ action = "audio-set", nonce = "a4", id = 59, op = "volume", value = 9 })
check("un volumen fuera de rango no lanza nada", #commands == antesBad, #commands - antesBad)
check("el volumen invalido se avisa", lastAudio() ~= nil and lastAudio().error ~= nil)

-- ── 5. el mute y el default ────────────────────────────────────────────────

reset_replies()
reply_run({ exitCode = 0 })
request({ action = "audio-set", nonce = "a5", id = 60, op = "mute", value = true })
local setMute = cmdsWith("wpctl", "set-mute", "60", "1")
check("el mute se aplica con wpctl", #setMute == 1, #setMute)
check("el mute usa 1 para silenciar", #setMute == 1 and setMute[1].argv[4] == "1",
	setMute[1] and setMute[1].argv[4])

reset_replies()
reply_run({ exitCode = 0 })
request({ action = "audio-set", nonce = "a6", id = 60, op = "mute", value = false })
local unMute = cmdsWith("wpctl", "set-mute", "60", "0")
check("quitar el mute usa 0", #unMute == 1 and unMute[1].argv[4] == "0",
	unMute[1] and unMute[1].argv[4])

reset_replies()
reply_run({ exitCode = 0 })
request({ action = "audio-set", nonce = "a7", id = 60, op = "default" })
check("el default se aplica con wpctl", #cmdsWith("wpctl", "set-default", "60") == 1)

-- Una operacion desconocida no llega a wpctl.
reset_replies()
antesBad = #commands
request({ action = "audio-set", nonce = "a8", id = 59, op = "reboot" })
check("una operacion desconocida no lanza nada", #commands == antesBad, #commands - antesBad)

-- ── 6. easyeffects ──────────────────────────────────────────────────────────

-- Con EasyEffects apagado las acciones se rechazan ANTES de llamar al CLI
-- (el CLI cuelga si el daemon no esta vivo).
reset_replies()
antesBad = #commands
request({ action = "ee-preset", nonce = "e1", kind = "output", name = "BAD" })
check("cargar un preset sin EasyEffects no lanza nada", #commands == antesBad, #commands - antesBad)
check("preset sin EasyEffects se avisa", lastAudio() ~= nil and lastAudio().error ~= nil)

reset_replies()
antesBad = #commands
request({ action = "ee-bypass", nonce = "e2", state = "toggle" })
check("el bypass sin EasyEffects no lanza nada", #commands == antesBad, #commands - antesBad)

reset_replies()
antesBad = #commands
request({ action = "ee-refresh", nonce = "e3" })
check("refrescar sin EasyEffects no lanza nada", #commands == antesBad, #commands - antesBad)

-- Con EasyEffects vivo: el daemon aparece en la grafica y el CLI responde.
reset_replies()
reply_run({ exitCode = 0, stdout = "Audio\n \u{251c}\u{2500} Filters:\n \u{2502}     124. easyeffects_sink\n" })
reply_run({ exitCode = 0, stdout = "59\talsa_output.pci-0000_00_1f.3.analog-stereo\taudio/sink\t*\n" })
reply_run({ exitCode = 0, stdout = "60\talsa_input.pci-0000_00_1f.3.analog-stereo\taudio/source\t*\n" })
reply_run({ exitCode = 0, stdout = "59\talsa_output.pci-0000_00_1f.3.analog-stereo\tPipeWire\ts32le 2ch 48000Hz\tRUNNING\n" })
reply_run({ exitCode = 0, stdout = "60\talsa_input.pci-0000_00_1f.3.analog-stereo\tPipeWire\ts32le 2ch 48000Hz\tSUSPENDED\n" })
reply_run({ exitCode = 0, stdout = "Output presets:\n1\tBAD\n\nNo input presets.\n" })
reply_run({ exitCode = 0, stdout = "input: \n\noutput: BAD\n" })
reply_run({ exitCode = 0, stdout = "2" })

antes = #commands
request({ action = "audio", nonce = "a9" })
check("con EasyEffects vivo lee sus tres datos", #commands == antes + 8, #commands - antes)
check("lee los presets de EasyEffects", #cmdsWith("easyeffects", "-p") == 1)
check("lee el preset cargado", #cmdsWith("easyeffects", "-s") == 1)
check("lee el bypass", #cmdsWith("easyeffects", "-b", "3") == 1)
local vivo = lastAudio()
check("EasyEffects se detecta como activo", vivo ~= nil and vivo.ee.active == true, vivo and vivo.ee and vivo.ee.active)
check("el preset de salida se publica", vivo ~= nil and #vivo.ee.presets.output == 1,
	vivo and vivo.ee.presets.output and #vivo.ee.presets.output)
check("el preset cargado se publica", vivo ~= nil and vivo.ee.loaded.output == "BAD",
	vivo and vivo.ee.loaded and vivo.ee.loaded.output)
check("el bypass se publica", vivo ~= nil and vivo.ee.bypass == "off", vivo and vivo.ee.bypass)

-- Ahora las acciones de EasyEffects si llegan al CLI.
reset_replies()
reply_run({ exitCode = 0 })
request({ action = "ee-preset", nonce = "e4", kind = "output", name = "BAD" })
check("cargar un preset llama a easyeffects -l", #cmdsWith("easyeffects", "-l", "BAD") == 1)

reset_replies()
reply_run({ exitCode = 0 })
request({ action = "ee-bypass", nonce = "e5", state = "toggle" })
check("el bypass llama a --bypass-toggle", #cmdsWith("easyeffects", "--bypass-toggle") == 1)

-- Un nombre de preset con control no llega al argv.
reset_replies()
antesBad = #commands
request({ action = "ee-preset", nonce = "e6", kind = "output", name = "BA\nD" })
check("un preset con control no lanza nada", #commands == antesBad, #commands - antesBad)

-- ── 7. el estado publicado ──────────────────────────────────────────────────

local publicado = lastAudio()
check("el estado lleva la hora", publicado ~= nil and type(publicado.updatedAt) == "number")
check("el estado no lleva secretos", publicado ~= nil and publicado.password == nil)

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
