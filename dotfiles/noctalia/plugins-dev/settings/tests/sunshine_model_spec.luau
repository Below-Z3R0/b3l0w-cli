--!nocheck
-- Spec del modelo puro de Sunshine (P7): parseo de `sunshine.conf`,
-- `apps.json` y `sunshine --version` con las salidas reales medidas, estado
-- del servicio y validacion de ops.

local M = sunshineModel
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

-- ── 1. sunshine.conf real (medido) ─────────────────────────────────────────

local CONF = "capture = wlr\nencoder = vaapi\noutput_name = eDP-1\nsunshine_name = parrallel-cachyos\n"
local conf = M.parseConf(CONF)
check("parsea capture", conf.capture == "wlr", conf.capture)
check("parsea encoder", conf.encoder == "vaapi", conf.encoder)
check("parsea output_name", conf.output_name == "eDP-1", conf.output_name)
check("parsea sunshine_name", conf.sunshine_name == "parrallel-cachyos", conf.sunshine_name)
check("hasConf true", M.hasConf(conf) == true)
check("confValue presente", M.confValue(conf, "encoder") == "vaapi")
check("confValue ausente => vacio", M.confValue(conf, "nope") == "")
check("confValue sin tabla", M.confValue(nil, "capture") == "")
check("hasConf sin tabla", M.hasConf(nil) == false)
check("hasConf vacia", M.hasConf({}) == false)

-- Comentarios, espacios, comillas y valores con '='.
local conf2 = M.parseConf("# comentario\n; otro\n\n  capture =   wlr  \nname = \"mi salon\"\ncmd = a=b\n")
check("ignora comentarios", conf2.captura == nil)
check("trim de clave y valor", conf2.capture == "wlr", conf2.capture)
check("quita comillas envolventes", conf2.name == "mi salon", conf2.name)
check("conserva '=' interno", conf2.cmd == "a=b", conf2.cmd)
check("parseConf sin texto", next(M.parseConf(nil)) == nil)

-- ── 2. apps.json real (medido) ─────────────────────────────────────────────

local APPS = {
	env = { PATH = "$(PATH):$(HOME)/.local/bin" },
	apps = {
		{ name = "Desktop", ["image-path"] = "desktop.png" },
		{
			name = "Steam Big Picture",
			detached = { "setsid steam steam://open/bigpicture" },
			["prep-cmd"] = { { ["do"] = "", undo = "setsid steam steam://close/bigpicture" } },
			["image-path"] = "steam.png",
		},
	},
}
local apps = M.parseApps(APPS)
check("dos apps", apps.appCount == 2, apps.appCount)
check("app Desktop", apps.apps[1].name == "Desktop", apps.apps[1] and apps.apps[1].name)
check("Desktop sin comando", apps.apps[1].command == "", apps.apps[1].command)
check("Steam Big Picture", apps.apps[2].name == "Steam Big Picture", apps.apps[2].name)
check("Steam comando detached", apps.apps[2].command == "setsid steam steam://open/bigpicture", apps.apps[2].command)
check("env count 1", apps.envCount == 1, apps.envCount)
check("env PATH", apps.env[1].name == "PATH" and apps.env[1].value == "$(PATH):$(HOME)/.local/bin")

check("parseApps nil => vacio", M.parseApps(nil).appCount == 0)
check("parseApp cmd string", M.appCommand({ name = "x", cmd = "firefox" }) == "firefox")
check("parseApp prep do", M.appCommand({ ["prep-cmd"] = { { ["do"] = "prep" } } }) == "prep")
check("parseApp sin nada", M.appCommand({ name = "Desktop" }) == "")
check("parseApp detached vacio", M.appCommand({ detached = {} }) == "")
check("parseApp no tabla", M.appCommand(nil) == "")

-- ── 3. sunshine --version real (mezcla logs) ───────────────────────────────

local VERSION_OUT = table.concat({
	"[2026-12-14 14:56:49.607019] [0x00007f403f59a000] [info]    config: 'sunshine_name' = parrallel-cachyos",
	"[2026-12-14 14:56:49.608]: Info: Sunshine version: 2026.1127.15710 commit: 019b1ba661d829e334706557a3e2bdc3d2374591",
	"[2026-12-14 14:56:49.645]: Info: Package Publisher: LizardByte",
}, "\n")
check("parsea Sunshine version", M.parseVersion(VERSION_OUT) == "2026.1127.15710", M.parseVersion(VERSION_OUT))
check("version sin linea => vacio", M.parseVersion("solo ruido\n") == "")
check("version sin texto", M.parseVersion(nil) == "")

-- ── 4. systemctl --user is-active sunshine ─────────────────────────────────

check("active => active", M.serviceState("active\n") == "active")
check("inactive => inactive", M.serviceState("inactive\n") == "inactive")
check("failed => inactive", M.serviceState("failed\n") == "inactive")
check("activating => active", M.serviceState("activating\n") == "active")
check("deactivating => inactive", M.serviceState("deactivating\n") == "inactive")
check("vacio => unknown", M.serviceState("") == "unknown")
check("otro => unknown", M.serviceState("maintenance") == "unknown")
check("no string => unknown", M.serviceState(nil) == "unknown")
check("serviceActive active", M.serviceActive("active\n") == true)
check("serviceActive inactive", M.serviceActive("inactive\n") == false)
check("tono active ok", M.serviceTone("active") == "ok")
check("tono inactive warn", M.serviceTone("inactive") == "warn")
check("tono unknown muted", M.serviceTone("unknown") == "muted")

-- ── 5. ops de unidad de usuario ────────────────────────────────────────────

check("validUnitOp start", M.validUnitOp("start") == true)
check("validUnitOp stop", M.validUnitOp("stop") == true)
check("validUnitOp restart", M.validUnitOp("restart") == true)
check("validUnitOp is-active invalido para op", M.validUnitOp("is-active") == false)
check("validUnitOp nil", M.validUnitOp(nil) == false)

-- ── 6. sin credenciales en el modulo ───────────────────────────────────────

-- El modelo no conoce el archivo de credenciales: es solo config + apps.
check("parseApps no inventa campo de credenciales", M.parseApps(APPS).credentials == nil)
check("parseConf no inventa campo de credenciales", M.parseConf(CONF).credentials == nil)

-- ── P8d-1: schema editable, validacion y edicion linea a linea ─────────────

check("schema tiene capture", M.confSchema("capture") ~= nil)
check("schema tiene 15 claves", #M.CONF_SCHEMA >= 15, #M.CONF_SCHEMA)
check("schema captura select", M.confSchema("capture").kind == "select")
check("schema encoder choices", #M.confSchema("encoder").choices == 6)
check("schema port int", M.confSchema("port").kind == "int")
check("schema stream_audio toggle", M.confSchema("stream_audio").kind == "toggle")
check("schema locale opcional", M.confSchema("locale").optional == true)
check("schema no expone credentials_file", M.confSchema("credentials_file") == nil)
check("schema no expone pkey", M.confSchema("pkey") == nil)
check("schema no expone cert", M.confSchema("cert") == nil)
check("schema no expone file_state", M.confSchema("file_state") == nil)
check("schema no expone log_path", M.confSchema("log_path") == nil)
check("schema tiene audio_sink", M.confSchema("audio_sink") ~= nil)
check("schema audio_sink texto opcional", M.confSchema("audio_sink").kind == "text" and M.confSchema("audio_sink").optional == true)
check("validate audio_sink vacio opcional", M.validateConf("audio_sink", "") == true)
check("validate audio_sink pipewire ok", M.validateConf("audio_sink", "alsa_output.pci-0000_00_1f.3.analog-stereo") == true)
check("validate audio_sink dos puntos", M.validateConf("audio_sink", "bluez_output.AA_BB:1") == true)
check("validate audio_sink espacio falso", M.validateConf("audio_sink", "alsa output") == false)
check("validate audio_sink punto y coma falso", M.validateConf("audio_sink", "sink;rm") == false)
check("isProhibited credentials_file", M.isProhibited("credentials_file") == true)
check("isProhibited capture falso", M.isProhibited("capture") == false)

check("validate capture wlr", M.validateConf("capture", "wlr") == true)
check("validate capture invalido", M.validateConf("capture", "magic") == false)
check("validate encoder software", M.validateConf("encoder", "software") == true)
check("validate encoder invalido", M.validateConf("encoder", "cpu") == false)
check("validate sunshine_name ok", M.validateConf("sunshine_name", "Mi PC") == true)
check("validate sunshine_name vacio falso", M.validateConf("sunshine_name", "") == false)
check("validate sunshine_name 64 falso", M.validateConf("sunshine_name", string.rep("a", 64)) == false)
check("validate output_name ok", M.validateConf("output_name", "eDP-1") == true)
check("validate output_name espacio falso", M.validateConf("output_name", "eDP 1") == false)
check("validate port ok", M.validateConf("port", "47989") == true)
check("validate port minimo", M.validateConf("port", "1029") == true)
check("validate port bajo falso", M.validateConf("port", "1028") == false)
check("validate port alto falso", M.validateConf("port", "65515") == false)
check("validate port texto falso", M.validateConf("port", "abc") == false)
check("validate port decimal falso", M.validateConf("port", "47989.5") == false)
check("validate origin lan", M.validateConf("origin_web_ui_allowed", "lan") == true)
check("validate origin wan", M.validateConf("origin_web_ui_allowed", "wan") == true)
check("validate origin otra falso", M.validateConf("origin_web_ui_allowed", "all") == false)
check("validate address_family both", M.validateConf("address_family", "both") == true)
check("validate min_log_level warning", M.validateConf("min_log_level", "warning") == true)
check("validate min_log_level otra falso", M.validateConf("min_log_level", "trace") == false)
check("validate upnp enabled", M.validateConf("upnp", "enabled") == true)
check("validate upnp on falso", M.validateConf("upnp", "on") == false)
check("validate locale vacio opcional", M.validateConf("locale", "") == true)
check("validate locale es-AR", M.validateConf("locale", "es-AR") == true)
check("validate locale basura falso", M.validateConf("locale", "es AR") == false)
check("validate prohibida falso", M.validateConf("credentials_file", "x") == false)
check("validate desconocida falso", M.validateConf("inventada", "x") == false)
check("validate numero se normaliza", select(3, M.validateConf("port", 47990)) == "47990")

-- editConf: reemplazo preservando comentarios/orden/claves desconocidas.
local CONF_EDIT = "# comentario arriba\ncapture = wlr\n\n; otro comentario\nencoder = vaapi\noutput_name = eDP-1\ncustom_key = keep-me\nsunshine_name = parrallel-cachyos\n"
local edited = M.editConf(CONF_EDIT, "capture", "kwin")
check("editConf reemplaza capture", M.parseConf(edited).capture == "kwin", M.parseConf(edited).capture)
check("editConf conserva comentario arriba", string.find(edited, "# comentario arriba", 1, true) ~= nil)
check("editConf conserva comentario ;", string.find(edited, "; otro comentario", 1, true) ~= nil)
check("editConf conserva clave desconocida", string.find(edited, "custom_key = keep-me", 1, true) ~= nil)
check("editConf conserva orden", string.find(edited, "capture = kwin") < string.find(edited, "encoder = vaapi"))
check("editConf no duplica capture", select(2, string.gsub(edited, "capture =", "")) == 1)
check("editConf conserva encoder", M.parseConf(edited).encoder == "vaapi")

-- Agregar clave ausente al final.
local added = M.editConf(CONF, "port", "47990")
check("editConf agrega port", M.parseConf(added).port == "47990", M.parseConf(added).port)
check("editConf agrega al final con newline", string.sub(added, -1) == "\n")
check("editConf agrega conserva capture", M.parseConf(added).capture == "wlr")
check("editConf agrega a texto vacio", M.editConf("", "port", "47989") == "port = 47989\n", M.editConf("", "port", "47989"))

-- Comillas: valor con espacios se escribe entre comillas y se re-parsea.
local quoted = M.editConf(CONF, "sunshine_name", "Mi PC")
check("editConf comillas para espacios", string.find(quoted, 'sunshine_name = "Mi PC"', 1, true) ~= nil, quoted)
check("editConf reparsea comillas", M.parseConf(quoted).sunshine_name == "Mi PC", M.parseConf(quoted).sunshine_name)
local unquoted = M.editConf('sunshine_name = "Mi PC"\n', "sunshine_name", "cachyos")
check("editConf quita comillas al reemplazar", string.find(unquoted, "sunshine_name = cachyos", 1, true) ~= nil, unquoted)

-- Linea existente con comentario final: se conserva el comentario.
local commented = M.editConf("capture = wlr # el modo actual\n", "capture", "x11")
check("editConf conserva comentario final", string.find(commented, "capture = x11 # el modo actual", 1, true) ~= nil, commented)

-- Prohibidas / desconocidas / invalidas: no toca nada.
local untouched = M.editConf(CONF_EDIT, "credentials_file", "otra")
check("editConf no toca credentials_file", untouched == CONF_EDIT)
local untouched2 = M.editConf(CONF_EDIT, "pkey", "x")
check("editConf no toca pkey", untouched2 == CONF_EDIT)
local untouched3 = M.editConf(CONF_EDIT, "capture", "invalido")
check("editConf no escribe valor invalido", untouched3 == CONF_EDIT)
local untouched4 = M.editConf(CONF_EDIT, "inventada", "x")
check("editConf no agrega clave desconocida", untouched4 == CONF_EDIT)

-- ── P8d-2: apps CRUD, validacion, serializacion y logs ─────────────────────

local P8D_APPS = {
	env = { PATH = "$(PATH):$(HOME)/.local/bin", LANG = "es_AR.UTF-8" },
	apps = {
		{ name = "Desktop", ["image-path"] = "desktop.png" },
		{
			name = "Steam Big Picture",
			detached = { "setsid steam steam://open/bigpicture" },
			["prep-cmd"] = { { ["do"] = "", undo = "setsid steam steam://close/bigpicture" } },
			["image-path"] = "steam.png",
			["custom-key"] = "keep-me",
		},
	},
}
local p8doc = M.parseApps(P8D_APPS)
check("P8d2 parseApps ok", p8doc.ok == true)
check("P8d2 envRaw preserva LANG", p8doc.envRaw.LANG == "es_AR.UTF-8")
check("P8d2 appsRaw preserva clave desconocida", p8doc.appsRaw[2]["custom-key"] == "keep-me")
check("P8d2 app normalizada trae imagePath", p8doc.apps[2].imagePath == "steam.png")
check("P8d2 app normalizada trae prep", #p8doc.apps[2].prep == 1 and p8doc.apps[2].prep[1].undo == "setsid steam steam://close/bigpicture")
check("P8d2 schema tiene 10 campos", #M.APPS_SCHEMA == 10, #M.APPS_SCHEMA)
check("P8d2 schema prep-cmd es prep_list", M.appsSchema("prep-cmd").kind == "prep_list")
check("P8d2 schema exit-timeout int", M.appsSchema("exit-timeout").kind == "int")
check("P8d2 parseApps nil => ok false", M.parseApps(nil).ok == false)
check("P8d2 parseApps sin apps => shape", M.parseApps({}).ok == false)

local vok, verr = M.validateApp({ name = "Nueva", cmd = "firefox" }, p8doc)
check("P8d2 validate app valida", vok == true, verr and verr.name)
local vokEmpty, verrEmpty = M.validateApp({ name = "" }, p8doc)
check("P8d2 validate name vacio", vokEmpty == false and verrEmpty.name == "required")
local vokLong, verrLong = M.validateApp({ name = string.rep("a", 65) }, p8doc)
check("P8d2 validate name largo", vokLong == false and verrLong.name == "length")
local vokNl, verrNl = M.validateApp({ name = "dos\nlineas" }, p8doc)
check("P8d2 validate name newline", vokNl == false and verrNl.name == "newline")
local vokDup, verrDup = M.validateApp({ name = "Desktop" }, p8doc)
check("P8d2 validate name duplicado", vokDup == false and verrDup.name == "duplicate")
local vokSame, _errSame = M.validateApp({ name = "Desktop" }, p8doc, 1)
check("P8d2 validate permite el propio name al editar", vokSame == true)
local vokInt, verrInt = M.validateApp({ name = "X", ["exit-timeout"] = "abc" }, p8doc)
check("P8d2 validate exit-timeout entero", vokInt == false and verrInt["exit-timeout"] == "int")
local vokRange, verrRange = M.validateApp({ name = "X", ["exit-timeout"] = 99999 }, p8doc)
check("P8d2 validate exit-timeout rango", vokRange == false and verrRange["exit-timeout"] == "range")
local vokBool, verrBool = M.validateApp({ name = "X", ["wait-all"] = "maybe" }, p8doc)
check("P8d2 validate bool invalido", vokBool == false and verrBool["wait-all"] == "bool")
local vokPrep, verrPrep = M.validateApp({ name = "X", ["prep-cmd"] = "nope" }, p8doc)
check("P8d2 validate prep invalido", vokPrep == false and verrPrep["prep-cmd"] == "prep")

local draft = M.newAppDraft()
draft.name = "Nueva"
draft.cmd = "firefox"
draft.detachedText = "uno\ndos\n"
draft.prep = { { ["do"] = "pre", undo = "un" } }
draft["wait-all"] = true
draft["exit-timeout"] = "12"
local built = M.draftToApp(draft)
check("P8d2 draftToApp detached lineas", #built.detached == 2 and built.detached[2] == "dos")
check("P8d2 draftToApp prep", #built["prep-cmd"] == 1 and built["prep-cmd"][1]["do"] == "pre")
check("P8d2 draftToApp wait-all", built["wait-all"] == true)
check("P8d2 draftToApp exit-timeout numero", built["exit-timeout"] == 12)
local roundtrip = M.draftFromApp(built)
check("P8d2 draftFromApp detachedText", roundtrip.detachedText == "uno\ndos", roundtrip.detachedText)

local addedDoc, addedOk = M.upsertApp(p8doc, nil, built)
check("P8d2 upsertApp agrega", addedOk == true and addedDoc.appCount == 3, addedDoc.appCount)
check("P8d2 upsertApp preserva envRaw", addedDoc.envRaw.PATH == p8doc.envRaw.PATH and addedDoc.envRaw.LANG == "es_AR.UTF-8")
check("P8d2 upsertApp preserva apps previas", addedDoc.appsRaw[1].name == "Desktop" and addedDoc.appsRaw[2]["custom-key"] == "keep-me")
local badUpsert, badOk = M.upsertApp(p8doc, 2, { name = "Desktop" })
check("P8d2 upsertApp duplicado falla", badOk == false and badUpsert.appCount == 2)
local editedDoc, editedOk = M.upsertApp(p8doc, 2, { name = "Steam Big Picture", cmd = "steam", ["image-path"] = "steam.png" })
check("P8d2 upsertApp edita", editedOk == true and editedDoc.appsRaw[2].cmd == "steam")
check("P8d2 upsertApp edita preserva desconocida", editedDoc.appsRaw[2]["custom-key"] == "keep-me")
check("P8d2 upsertApp edita preserva detached", editedDoc.appsRaw[2].detached ~= nil)
local serialized = M.serializeApps(editedDoc)
check("P8d2 serialize indent 2", string.find(serialized, '\n  "env": {', 1, true) ~= nil)
check("P8d2 serialize preserva env", string.find(serialized, '"PATH": "$(PATH):$(HOME)/.local/bin"', 1, true) ~= nil)
check("P8d2 serialize preserva desconocida", string.find(serialized, '"custom-key": "keep-me"', 1, true) ~= nil)
check("P8d2 serialize cmd editado", string.find(serialized, '"cmd": "steam"', 1, true) ~= nil)
check("P8d2 serialize termina en newline", string.sub(serialized, -1) == "\n")
local deletedDoc, deletedOk = M.deleteApp(editedDoc, 1)
check("P8d2 deleteApp borra indice 1", deletedOk == true and deletedDoc.appCount == 1 and deletedDoc.appsRaw[1].name == "Steam Big Picture")
check("P8d2 deleteApp preserva env", deletedDoc.envRaw.LANG == "es_AR.UTF-8")
local badDel, badDelOk = M.deleteApp(editedDoc, 99)
check("P8d2 deleteApp indice invalido", badDelOk == false)

local logLines = {}
for index = 1, 120 do table.insert(logLines, "linea " .. tostring(index)) end
local logText = table.concat(logLines, "\n") .. "\n"
local tailDefault = M.parseLogs(logText)
check("P8d2 parseLogs default 50", tailDefault.shown == 50 and tailDefault.total == 120, tailDefault.shown)
check("P8d2 parseLogs ultima linea", tailDefault.lines[50] == "linea 120", tailDefault.lines[50])
check("P8d2 parseLogs primeras descartadas", tailDefault.lines[1] == "linea 71", tailDefault.lines[1])
local tailTen = M.parseLogs(logText, 10)
check("P8d2 parseLogs pide 10", tailTen.shown == 10 and tailTen.lines[1] == "linea 111")
local tailCap = M.parseLogs(logText, 999)
check("P8d2 parseLogs tope 300", tailCap.requested == 300 and tailCap.shown == 120)
check("P8d2 parseLogs nil", M.parseLogs(nil).total == 0)
check("P8d2 parseLogs vacio", M.parseLogs("").shown == 0)

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end
