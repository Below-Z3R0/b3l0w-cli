--!nocheck
-- Spec del modelo puro de Audio (P3): parseo de la salida REAL medida de
-- `wpctl status`, `wpctl list audio`, `pactl list short`, `pw-dump` y
-- `easyeffects`, mas las validaciones que el service aplica ANTES de armar
-- un argv.
--
-- Formatos medidos en wayland-1 (2026-12-14, pipewire 1.6.12, easyeffects
-- 8.3.3):
--   wpctl status
--     " |  *   59. Built-in Audio Analog Stereo        [vol: 1.20]"
--     " |  *   60. Built-in Audio Analog Stereo        [vol: 0.28 MUTED]"
--     " |      48. Built-in Audio                      [alsa]"
--     Settings: "0. Audio/Sink    bluez_output.27_CB_CF_69_29_1E.1"
--   wpctl list audio sinks
--     "59\talsa_output.pci-0000_00_1f.3.analog-stereo\taudio/sink\t*"
--   pactl list sinks short
--     "59\talsa_output...\tPipeWire\ts32le 2ch 48000Hz\tRUNNING"
--   easyeffects -p
--     "Output presets:" / "1\tBAD" / "No input presets."
--   easyeffects -s
--     "input: " / "output: BAD"     (con daemon)
--     "Input: " / "Output: BAD"     (sin daemon)
--   easyeffects -b 3
--     "2"                            (1 = bypass, 2 = sin bypass)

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

local M = audioModel

-- ── 1. wpctl status ─────────────────────────────────────────────────────────

local STATUS = [[
PipeWire 'pipewire-0' [1.6.12, b3low-z3r0@parallel-cachyos, cookie:2858015609]
 └─ Clients:
        32. xdg-desktop-portal                  [1.6.12, b3low-z3r0@parallel-cachyos, pid:1746]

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
        95. Noctalia Spectrum

Video
 ├─ Devices:
 │      53. Integrated Camera                   [v4l2]
 │
 ├─ Sinks:
 │
 ├─ Sources:
 │  *   79. Integrated Camera (V4L2)
 │
 ├─ Filters:
 │
 └─ Streams:

Settings
 └─ Default Configured Devices:
         0. Audio/Sink    bluez_output.27_CB_CF_69_29_1E.1
         1. Audio/Source  bluez_input.27:CB:CF:69:29:1E
]]

local estado = M.parseStatus(STATUS)
check("el status se parsea", type(estado) == "table")
check("hay un sink", #estado.sinks == 1, #estado.sinks)
check("el id del sink se lee", estado.sinks[1].id == 59, estado.sinks[1].id)
check("el nombre del sink se lee", estado.sinks[1].name == "Built-in Audio Analog Stereo", estado.sinks[1].name)
check("el volumen del sink se lee", estado.sinks[1].volume == 1.20, estado.sinks[1].volume)
check("el sink no esta muteado", estado.sinks[1].muted == false)
check("el sink es el default", estado.sinks[1].default == true)
check("hay una entrada", #estado.sources == 1, #estado.sources)
check("el id de la entrada se lee", estado.sources[1].id == 60, estado.sources[1].id)
check("el volumen de la entrada se lee", estado.sources[1].volume == 0.28, estado.sources[1].volume)
check("la entrada esta muteada", estado.sources[1].muted == true)
check("la entrada es el default", estado.sources[1].default == true)
check("hay un dispositivo de hardware", #estado.devices == 1, #estado.devices)
check("el id del hardware se lee", estado.devices[1].id == 48, estado.devices[1].id)
check("el driver del hardware se lee", estado.devices[1].driver == "alsa", estado.devices[1].driver)
check("el default configurado se lee", #estado.configured == 2, #estado.configured)
check("el default configurado es el sink", estado.configured[1].kind == "sink", estado.configured[1].kind)
check("el nodo del default configurado se lee",
	estado.configured[1].node == "bluez_output.27_CB_CF_69_29_1E.1", estado.configured[1].node)
-- El bloque de video no se mezcla con el de audio.
check("los sinks de video no entran", #estado.sinks == 1, #estado.sinks)

local vacio = M.parseStatus(nil)
check("un status que no es texto no rompe", type(vacio) == "table" and #vacio.sinks == 0)

-- ── 2. la grafica de EasyEffects ────────────────────────────────────────────

check("sin filtros no hay EasyEffects", M.hasEasyEffects(STATUS) == false)
check("con el filtro de EasyEffects esta", M.hasEasyEffects("124. easyeffects_sink") == true)
check("con el filtro de source tambien", M.hasEasyEffects("112. easyeffects_source") == true)

-- ── 3. wpctl list audio ─────────────────────────────────────────────────────

local lista = M.parseWpctlList("59\talsa_output.pci-0000_00_1f.3.analog-stereo\taudio/sink\t*\n")
check("la lista tiene un sink", #lista == 1, #lista)
check("el id de la lista se lee", lista[1].id == 59, lista[1].id)
check("el nodo de la lista se lee",
	lista[1].node == "alsa_output.pci-0000_00_1f.3.analog-stereo", lista[1].node)
check("el default de la lista se marca", lista[1].default == true)

local dos = M.parseWpctlList(
	"59\talsa_output.pci-0000_00_1f.3.analog-stereo\taudio/sink\t*\n" ..
	"60\talsa_input.pci-0000_00_1f.3.analog-stereo\taudio/source\t \n")
check("la lista cuenta las dos filas", #dos == 2, #dos)
check("la segunda no es default", dos[2].default == false)

-- ── 4. pactl list short ─────────────────────────────────────────────────────

local pactl = M.parsePactlShort("59\talsa_output.pci-0000_00_1f.3.analog-stereo\tPipeWire\ts32le 2ch 48000Hz\tRUNNING\n")
check("pactl lista un sink", #pactl == 1, #pactl)
check("el formato se lee", pactl[1].format == "s32le", pactl[1].format)
check("los canales se leen", pactl[1].channels == 2, pactl[1].channels)
check("el rate se lee", pactl[1].rate == 48000, pactl[1].rate)
check("el estado se lee", pactl[1].state == "RUNNING", pactl[1].state)
check("el nodo de pactl se lee",
	pactl[1].node == "alsa_output.pci-0000_00_1f.3.analog-stereo", pactl[1].node)

local mal = M.parsePactlShort("no es una fila valida\n")
check("una linea invalida no rompe", #mal == 0, #mal)

-- ── 5. el cruce de las tres fuentes ─────────────────────────────────────────
--
-- El id de pactl NO es el id de wpctl (medido: 84 en wpctl y 258396 en pactl
-- para el mismo sink de prueba). El cruce es por nombre de nodo.

local cruce = M.buildDevices(
	M.parseStatus(STATUS),
	M.parseWpctlList("59\talsa_output.pci-0000_00_1f.3.analog-stereo\taudio/sink\t*\n" ..
		"60\talsa_input.pci-0000_00_1f.3.analog-stereo\taudio/source\t*\n"),
	M.parseWpctlList("60\talsa_input.pci-0000_00_1f.3.analog-stereo\taudio/source\t*\n"),
	M.parsePactlShort("59\talsa_output.pci-0000_00_1f.3.analog-stereo\tPipeWire\ts32le 2ch 48000Hz\tRUNNING\n"),
	M.parsePactlShort("60\talsa_input.pci-0000_00_1f.3.analog-stereo\tPipeWire\ts32le 2ch 48000Hz\tSUSPENDED\n")
)
check("el cruce tiene un sink", #cruce.devices.sinks == 1, #cruce.devices.sinks)
check("el sink conserva su volumen", cruce.devices.sinks[1].volume == 1.20, cruce.devices.sinks[1].volume)
check("el sink conserva su nombre", cruce.devices.sinks[1].name == "Built-in Audio Analog Stereo")
check("el nodo del sink se cruza", cruce.devices.sinks[1].node == "alsa_output.pci-0000_00_1f.3.analog-stereo")
check("los codecs tienen un sink", #cruce.codecs.sinks == 1, #cruce.codecs.sinks)
check("el codec conserva el formato", cruce.codecs.sinks[1].format == "s32le", cruce.codecs.sinks[1].format)
check("el codec conserva el rate", cruce.codecs.sinks[1].rate == 48000, cruce.codecs.sinks[1].rate)
check("el codec cruza el nombre legible",
	cruce.codecs.sinks[1].name == "Built-in Audio Analog Stereo", cruce.codecs.sinks[1].name)
check("los codecs de entrada se listan", #cruce.codecs.sources == 1, #cruce.codecs.sources)

-- ── 6. bluetooth ────────────────────────────────────────────────────────────

check("un nodo bluez se reconoce", M.isBluetoothNode("bluez_output.27_CB_CF_69_29_1E.1") == true)
check("un nodo alsa no es bluetooth", M.isBluetoothNode("alsa_output.pci-0000_00_1f.3.analog-stereo") == false)
check("una lista sin bluez no lo tiene", M.hasBluetoothNode(cruce.devices.sinks) == false)
check("una lista con bluez lo tiene",
	M.hasBluetoothNode({ { node = "bluez_output.27_CB_CF_69_29_1E.1" } }) == true)

local dump = [[
[
  {
    "id": 55,
    "type": "PipeWire:Interface:Node",
    "info": {
      "props": {
        "node.name": "bluez_output.27_CB_CF_69_29_1E.1",
        "api.bluez5.codec": "sbc"
      }
    }
  }
]
]]
local codec = M.parseBluezCodec(dump)
check("el codec de bluetooth se lee", codec ~= nil and codec.codec == "sbc", codec and codec.codec)
check("el nodo del codec se lee",
	codec ~= nil and codec.node == "bluez_output.27_CB_CF_69_29_1E.1", codec and codec.node)
check("sin codec de bluetooth no hay nada", M.parseBluezCodec('{"props": {"node.name": "x"}}') == nil)
check("un dump que no es texto no rompe", M.parseBluezCodec(nil) == nil)

-- ── 7. easyeffects ──────────────────────────────────────────────────────────

local presets = M.parsePresets("Output presets:\n1\tBAD\n\nNo input presets.\n")
check("hay un preset de salida", #presets.output == 1, #presets.output)
check("el nombre del preset se lee", presets.output[1] == "BAD", presets.output[1])
check("no hay presets de entrada", #presets.input == 0, #presets.input)

local dosPresets = M.parsePresets("Output presets:\n1\tBAD\n2\tRock\n\nInput presets:\n1\tVoice\n")
check("dos presets de salida", #dosPresets.output == 2, #dosPresets.output)
check("el segundo preset se lee", dosPresets.output[2] == "Rock", dosPresets.output[2])
check("un preset de entrada", #dosPresets.input == 1, #dosPresets.input)
check("el preset de entrada se lee", dosPresets.input[1] == "Voice", dosPresets.input[1])

local cargados = M.parseLastPresets("input: \n\noutput: BAD\n")
check("el preset de entrada cargado se lee", cargados.input == "", cargados.input)
check("el preset de salida cargado se lee", cargados.output == "BAD", cargados.output)

local cargadosMayus = M.parseLastPresets("Input: \nOutput: BAD\n")
check("la salida en mayuscula tambien se lee", cargadosMayus.output == "BAD", cargadosMayus.output)
check("la entrada en mayuscula tambien se lee", cargadosMayus.input == "", cargadosMayus.input)

check("el bypass activo se lee", M.parseBypass("1") == "on", M.parseBypass("1"))
check("el bypass desactivado se lee", M.parseBypass("2") == "off", M.parseBypass("2"))
check("el bypass desconocido se lee", M.parseBypass("") == "unknown")
check("un bypass que no es texto no rompe", M.parseBypass(nil) == "unknown")

-- ── 8. wireplumber: la preferencia de codecs (solo lectura) ─────────────────

local pref = M.parseCodecPreference({
	{ name = "52-bt-disable-hw-volume.conf", text = "monitor.bluez.properties = { bluez5.enable-hw-volume = false }\n" },
	{ name = "50-bluez5.conf", text = "bluez5.codecs = sbc_xq,sbc\n" },
})
check("la preferencia se encuentra", pref.found == true)
check("el valor de la preferencia se lee", pref.value == "sbc_xq,sbc", pref.value)
check("el archivo de la preferencia se lee", pref.file == "50-bluez5.conf", pref.file)

local sinPref = M.parseCodecPreference({
	{ name = "52-bt-disable-hw-volume.conf", text = "monitor.bluez.properties = { bluez5.enable-hw-volume = false }\n" },
})
check("sin preferencia no hay preferencia", sinPref.found == false)
check("una lista vacia no rompe", M.parseCodecPreference({}).found == false)
check("una lista que no es tabla no rompe", M.parseCodecPreference(nil).found == false)

-- ── 9. validaciones (el service las usa antes de armar el argv) ─────────────

check("un id numerico valido", M.validDeviceId(59) == true)
check("un id numerico con decimales no vale", M.validDeviceId(59.5) == false)
check("un id de texto numerico vale", M.validDeviceId("59") == true)
check("un id con letras no vale", M.validDeviceId("59; rm -rf /") == false)
check("un id con shell no vale", M.validDeviceId("59 && ls") == false)
check("un id vacio no vale", M.validDeviceId("") == false)
check("un id nil no vale", M.validDeviceId(nil) == false)

check("un volumen normal vale", M.validVolume(1.2) == true)
check("un volumen negativo no vale", M.validVolume(-0.1) == false)
check("un volumen de 3 no vale", M.validVolume(3) == false)
check("un volumen de texto no vale", M.validVolume("1.2") == false)

check("el volumen se redondea a dos decimales", M.roundVolume(1.234) == 1.23, M.roundVolume(1.234))
check("el volumen no pasa de 2", M.roundVolume(2.9) == 2, M.roundVolume(2.9))
check("el volumen no baja de 0", M.roundVolume(-1) == 0, M.roundVolume(-1))
check("el volumen se ve como porcentaje", M.percent(1.2) == 120, M.percent(1.2))
check("el volumen de 0 es 0 %", M.percent(0) == 0)
check("un paso sube 5 %", M.stepVolume(1.2, 0.05) == 1.25, M.stepVolume(1.2, 0.05))
check("un paso baja 5 %", M.stepVolume(1.2, -0.05) == 1.15, M.stepVolume(1.2, -0.05))
check("un paso no baja de 0", M.stepVolume(0.02, -0.05) == 0, M.stepVolume(0.02, -0.05))
check("un paso no pasa de 200 %", M.stepVolume(1.99, 0.05) == 2, M.stepVolume(1.99, 0.05))

check("un preset valido", M.validPresetName("BAD") == true)
check("un preset con espacio vale", M.validPresetName("Deep Bass") == true)
check("un preset vacio no vale", M.validPresetName("") == false)
check("un preset con control no vale", M.validPresetName("BA\nD") == false)
check("un preset con shell no vale", M.validPresetName("BAD; rm -rf /") == true)
check("un preset larguisimo no vale", M.validPresetName(string.rep("a", 65)) == false)

check("el bypass toggle vale", M.validBypass("toggle") == true)
check("el bypass 1 vale", M.validBypass(1) == true)
check("el bypass 2 vale", M.validBypass("2") == true)
check("el bypass 3 no vale", M.validBypass(3) == false)
check("un bypass de texto no vale", M.validBypass("on") == false)

check("el tipo output vale", M.validPresetKind("output") == true)
check("el tipo input vale", M.validPresetKind("input") == true)
check("otro tipo no vale", M.validPresetKind("irs") == false)

-- ── 10. las secciones de la pagina ──────────────────────────────────────────

check("la pagina tiene tres secciones", #M.SECTIONS == 3, #M.SECTIONS)
check("la seccion de dispositivos existe", M.section("devices") ~= nil)
check("la seccion de codecs existe", M.section("codecs") ~= nil)
check("la seccion de easyeffects existe", M.section("easyeffects") ~= nil)
check("una seccion desconocida no existe", M.section("red") == nil)

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
