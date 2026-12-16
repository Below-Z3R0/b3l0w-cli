#!/usr/bin/env bash
# Corre los tests del panel de b3l0w/audio sin sesión gráfica.
#
# Por qué este archivo es tan específico: el host de Noctalia carga los
# plugins de una forma que Luau CLI no imita.
#
#   1. El host resuelve `require("./lib/anim.luau")` (con extensión); Luau CLI
#      pide el módulo SIN extensión. Las copias de test la quitan.
#   2. Un módulo `require`d corre en su propio ámbito y NO ve las globales
#      del script que lo llama: dentro de `lib/*.luau`, `noctalia` sería nil.
#      Por eso las copias de `lib/` usan `STUB.` (el módulo `.panel-mod/stub`)
#      en lugar de `noctalia.`.
#   3. El panel es un módulo (`lib/screen.luau`); el runner lo carga con
#      `require` sobre el árbol copiado e inyecta `STUB.ui` y `STUB.panel`.
#
# El fuente del plugin NO se toca: todo esto vive en copias que el runner
# genera y borra al terminar.
#
#   ./tests/run.sh            # el spec del panel (layout)
#   ./tests/run.sh domain     # los specs del dominio (lib/audio.luau)

set -euo pipefail

raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
caso="${1:-spec}"

if [ "$caso" = "domain" ]; then
	cd "$raiz"

	# El host de Noctalia exige `require("./x.luau")` (con extensión) y el CLI
	# de Luau NO la resuelve: pide `require("./x")`. El fuente del plugin se
	# conserva con la forma del host; el spec corre contra una copia sin
	# extensión, igual que el caso `pure`.
	modulos="$raiz/.domain-mod"
	temporal="$raiz/.domain-spec.luau"
	trap 'rm -rf "$modulos" "$temporal"' EXIT

	mkdir -p "$modulos/domain"
	cp "$raiz/lib/audio.luau" "$modulos/audio.luau"
	for f in "$raiz"/lib/domain/*.luau; do
		cp "$f" "$modulos/domain/$(basename "$f")"
	done
	for f in "$modulos/audio.luau" "$modulos"/domain/*.luau; do
		sed -i -e 's|require("\./\([a-z_]*\)\.luau")|require("./\1")|g' \
			-e 's|require("\./domain/\([a-z_]*\)\.luau")|require("./domain/\1")|g' "$f"
	done

	# El spec vive en `tests/`: desde la raíz sus requires cambian de base.
	sed -e 's|require("../lib/audio")|require("./.domain-mod/audio")|' \
		-e 's|require("./fixtures/data")|require("./tests/fixtures/data")|' \
		"$raiz/tests/audio_spec.luau" >"$temporal"

	luau "$temporal"
	exit 0
fi

# ── caso `pure`: el design system, sin host y sin pantalla ────────────
#
# Las libs puras (keys, tokens, panel_size, state, store, prefs, theme,
# layout, ui) hablan con el host a través de `noctalia`: acá se sustituye
# por un stub mínimo. Los defaults del manifest y la tabla de acciones del
# service se generan del repo, así el spec contrasta el código con la
# realidad y no con números escritos a mano.
if [ "$caso" = "pure" ]; then
	cd "$raiz"
	temporal="$raiz/.pure-spec.luau"
	modulos="$raiz/.pure-mod"
	trap 'rm -rf "$raiz/.pure-mod" "$raiz/.pure-preamble.luau" "$raiz"/.pure-*.luau' EXIT
	mkdir -p "$modulos"

	# Las copias de `lib/` con STUB en lugar de noctalia y con los requires
	# sin extensión (Luau CLI no resuelve "./x.luau").
	for f in "$raiz"/lib/*.luau; do
		base="$(basename "$f" .luau)"
		sed -e 's|noctalia\.|STUB.|g' \
			-e 's|require("\./\([a-z_]*\)\.luau")|require("./\1")|g' \
			"$f" > "$modulos/$base.luau"
		# `lib/ui.luau` dibuja con la global `ui` del host. En Luau CLI un
		# módulo requireado no ve las globales del script, así que el shim
		# del árbol entra como local, desde el MISMO stub que el módulo ya
		# importa: no se inventa un segundo host.
		if [ "$base" = "ui" ]; then
			sed -i '1i local ui = STUB.ui' "$modulos/$base.luau"
		fi
	done

	# El host mínimo: sólo lo que tocan las libs puras.
	cat >"$modulos/stub.luau" <<'STUB'
--!nocheck
-- El host de Noctalia reducido a lo que usan las libs puras.
local M = {}

-- El reloj: el spec lo fija para probar dos nonces en el mismo ms.
M.nowMsValue = 1700000000000

-- Lo que se publica y lo que se mira.
M.sent = {}
M.watchers = {}

-- Los ajustes que el spec quiere cambiar en caliente.
M.config = {}

-- El spec lo prende para probar el FALLBACK de los getters: `getConfig`
-- devuelve nil, como cuando el usuario nunca tocó el ajuste (el default del
-- stub devolvería el valor del manifest y el nil nunca se ejercitaría).
M.missing = false

-- Lo que devuelve `getSetting`: los ajustes de la SHELL, no del plugin.
M.settings = {}

function M.nowMs()
	return M.nowMsValue
end

function M.getConfig(key)
	if M.missing then
		return nil
	end
	if M.config[key] ~= nil then
		return M.config[key]
	end
	local defaults = {
		show_label = false,
		show_percentage = true,
		panel_mode = "compact",
		animations = true,
		density = "cozy",
		refresh_seconds = 5,
		volume_step = 5,
		notify_on_switch = true,
		show_battery = true,
		default_profile = "music",
		show_advanced = false,
		layout_mode = "auto",
	}
	return defaults[key]
end

function M.getColor(role)
	-- Sólo existe el rol vivo: `outline` se retiró en la API 43.
	if role == "outline_variant" then
		return "#123456"
	end
	return nil
end

function M.isDarkMode()
	return false
end

function M.getSetting(key)
	return M.settings[key]
end

-- ── el árbol `ui` ────────────────────────────────────────────────────
--
-- Los primitives de `lib/ui.luau` dibujan con la global `ui` del host. Acá
-- cada constructor devuelve un nodo `{ name, props, children }` y lo anota en
-- `M.uiNodes`, así el spec recorre lo que el primitive DIBUJÓ y no sólo
-- comprueba que la función exista.
M.uiNodes = {}

local function node(name, props, children)
	local n = { name = name, props = type(props) == "table" and props or {}, children = {} }
	if type(children) == "table" then
		for _, child in ipairs(children) do
			table.insert(n.children, child)
		end
	end
	table.insert(M.uiNodes, n)
	return n
end

M.ui = {
	label = function(props) return node("label", props) end,
	row = function(props, children) return node("row", props, children) end,
	column = function(props, children) return node("column", props, children) end,
	scroll = function(props, children) return node("scroll", props, children) end,
	button = function(props) return node("button", props) end,
	glyph = function(props) return node("glyph", props) end,
	icon = function(props) return node("icon", props) end,
	slider = function(props) return node("slider", props) end,
	select = function(props) return node("select", props) end,
	toggle = function(props) return node("toggle", props) end,
	textInput = function(props) return node("textInput", props) end,
	separator = function(props) return node("separator", props) end,
	spacer = function(props) return node("spacer", props) end,
	ring = function(props) return node("ring", props) end,
}

M.state = {
	set = function(key, value)
		table.insert(M.sent, { key = key, value = value })
	end,
	get = function(key)
		return nil
	end,
	watch = function(key, handler)
		table.insert(M.watchers, { key = key, handler = handler })
	end,
}

return M
STUB

	# Cada módulo de la copia requiere el stub.
	for f in "$modulos"/*.luau; do
		case "$(basename "$f")" in
			stub.luau) ;;
			*) sed -i '1i local STUB = require("./stub")' "$f" ;;
		esac
	done

	# Los defaults del manifest y las acciones del service.
	python3 - "$raiz" "$modulos" <<'PYGEN'
import re, sys

raiz, modulos = sys.argv[1], sys.argv[2]

toml = open(f"{raiz}/plugin.toml", encoding="utf-8").read()
settings = {}
for bloque in re.findall(r"\[\[setting\]\](.*?)(?=\n\[\[|\Z)", toml, re.S):
    m = re.search(r'^\s*key\s*=\s*"([^"]+)"', bloque, re.M)
    if not m:
        continue
    d = re.search(r"^\s*default\s*=\s*(.+?)\s*$", bloque, re.M)
    raw = d.group(1).strip() if d else "nil"
    if raw in ("true", "false"):
        value = raw
    elif re.fullmatch(r"-?\d+", raw):
        value = raw
    elif raw.startswith('"') and raw.endswith('"'):
        value = raw
    else:
        value = "nil"
    settings[m.group(1)] = value

# El nombre del getter de cada ajuste.
getters = {
    "show_label": "showLabel",
    "show_percentage": "showPercentage",
    "panel_mode": "panelMode",
    "animations": "animations",
    "density": "density",
    "refresh_seconds": "refreshSeconds",
    "volume_step": "volumeStep",
    "notify_on_switch": "notifyOnSwitch",
    "show_battery": "showBattery",
    "default_profile": "defaultProfile",
    "show_advanced": "showAdvanced",
}

with open(f"{modulos}/manifest.luau", "w", encoding="utf-8") as fh:
    fh.write("--!nocheck\n-- GENERADO por tests/run.sh: defaults de plugin.toml.\n")
    fh.write("return {\n")
    for key in sorted(settings):
        fh.write("	[\"%s\"] = %s,\n" % (key, settings[key]))
    for key, getter in getters.items():
        if key in settings and getter != key:
            fh.write("	[\"%s\"] = %s,\n" % (getter, settings[key]))
    fh.write("}\n")

# La tabla ACTIONS del service: la lista real de acciones.
service = open(f"{raiz}/service.luau", encoding="utf-8").read()
block = re.search(r"local ACTIONS = \{(.*?)\n\}\n", service, re.S)
actions = re.findall(r'\["([a-z_]+)"\]\s*=', block.group(1)) if block else []
with open(f"{modulos}/actions.luau", "w", encoding="utf-8") as fh:
    fh.write("--!nocheck\n-- GENERADO por tests/run.sh: la tabla ACTIONS del service.\n")
    fh.write("return {\n")
    for action in actions:
        fh.write("	\"%s\",\n" % action)
    fh.write("}\n")
PYGEN

	# Los specs puros: las librerías entran por globals (como PANEL_APP y TEST
	# en el caso del panel). Cada spec es un dominio: la geometría y el estado
	# en uno, la superficie (theme, layout, ui, prefs) en otro.
	cat >"$raiz/.pure-preamble.luau" <<'PREAMBLE'
KEYS = require("./.pure-mod/keys")
TOKENS = require("./.pure-mod/tokens")
PANEL_SIZE = require("./.pure-mod/panel_size")
STATE = require("./.pure-mod/state")
STORE = require("./.pure-mod/store")
PREFS = require("./.pure-mod/prefs")
THEME = require("./.pure-mod/theme")
LAYOUT = require("./.pure-mod/layout")
UI = require("./.pure-mod/ui")
STUB = require("./.pure-mod/stub")
MANIFEST = require("./.pure-mod/manifest")
SERVICE_ACTIONS = require("./.pure-mod/actions")
PREAMBLE

	for spec in pure_spec design_spec; do
		temporal="$raiz/.pure-$spec.luau"
		cat "$raiz/.pure-preamble.luau" "$raiz/tests/$spec.luau" >"$temporal"

		if ! luau-compile --binary "$temporal" >/dev/null 2>"$temporal.err"; then
			echo "$spec no compila:"
			cat "$temporal.err"
			rm -f "$temporal.err"
			exit 1
		fi
		rm -f "$temporal.err"

		luau "$temporal"
		rm -f "$temporal"
	done
	exit 0
fi

# ── panel ────────────────────────────────────────────────────────────────────
# El panel es un MÓDULO (`lib/screen.luau`). El CLI de Luau no resuelve
# `require("./x.luau")` ni deja que un módulo vea las globales del host: el
# runner copia el árbol `lib/`, quita la extensión de los require y reemplaza
# `noctalia`/`ui`/`panel` por un stub del host.

raiz="$(cd "$(dirname "$0")/.." && pwd)"
modulos="$raiz/.panel-mod"
trap 'rm -rf "$modulos"' EXIT
rm -rf "$modulos"
mkdir -p "$modulos/lib/views"
cp "$raiz"/lib/*.luau "$modulos/lib/"
cp "$raiz"/lib/views/*.luau "$modulos/lib/views/"

cat > "$modulos/fixture.luau" <<'FIXTURE'
--!nocheck
-- Fixture del panel: dos salidas cableadas, una bluetooth con códecs, una
-- entrada, un stream, módulos de filtro y una lista bluetooth.
return {
	state = {
		phase = "ready",
		allMuted = false,
		defaultSinkName = "alsa_output.pci-0000_00_1f.3.analog-stereo",
		defaultSourceName = nil,
		streamCount = 1,
		pinned = nil,
		err = nil,
		feedback = nil,
		feedbackError = false,
		at = 0,
		sinks = {
			{
				id = 55, index = 55,
				name = "alsa_output.pci-0000_00_1f.3.analog-stereo",
				description = "Built-in Audio Analog Stereo",
				kind = "sink", active = true, muted = false, volume = 90,
				bluetooth = false,
				cardName = "alsa_card.pci-0000_00_1f.3",
				cardDescription = "Built-in Audio",
				formFactor = "speaker",
				activePort = "analog-output-speaker",
				rate = 48000,
				latency = { actual = 120, requested = 120 },
				balance = 0,
				channels = {
					{ name = "front-left", percent = 90 },
					{ name = "front-right", percent = 90 },
				},
				profiles = {
					{ name = "Analog Stereo Output", description = "Analog Stereo Output", active = true, available = true },
					{ name = "pro-output-2", description = "Pro Output 2", active = false, available = true },
				},
				codecs = {},
			},
			{
				id = 57, index = 57,
				name = "alsa_output.pci-0000_00_1f.3.hdmi-stereo",
				description = "HDMI Audio",
				kind = "sink", active = false, muted = false, volume = 50,
				bluetooth = false,
				cardName = "alsa_card.pci-0000_00_1f.3",
				cardDescription = "Built-in Audio",
				rate = 48000,
				latency = { actual = 120, requested = 120 },
				balance = 0,
				channels = {},
				profiles = {
					{ name = "HDMI", description = "HDMI", active = true, available = true },
				},
				codecs = {},
			},
			{
				id = 60, index = 60,
				name = "bluez_output.27_CB_CF_69_29_1E.1",
				description = "HP H23C Earbuds",
				kind = "sink", active = false, muted = false, volume = 70,
				bluetooth = true,
				address = "27:CB:CF:69:29:1E",
				cardName = "bluez_card.27_CB_CF_69_29_1E",
				cardDescription = "HP H23C Earbuds",
				rate = 48000,
				latency = { actual = 100, requested = 100 },
				codec = "sbc",
				battery = 80,
				balance = 0,
				channels = {},
				profiles = {
					{ name = "a2dp-sink-sbc", description = "SBC", active = true, available = true },
					{ name = "a2dp-sink-aac", description = "AAC", active = false, available = true },
				},
				codecs = {
					{ name = "a2dp-sink-sbc", codec = "sbc", active = true, available = true },
					{ name = "a2dp-sink-aac", codec = "aac", active = false, available = true },
				},
			},
		},
		sources = {
			{
				id = 56, index = 56,
				name = "alsa_input.pci-0000_00_1f.3.analog-stereo",
				description = "Built-in Audio Analog Stereo",
				kind = "source", active = true, muted = false, volume = 100,
				bluetooth = false,
				cardName = "",
				profiles = {},
				codecs = {},
			},
		},
		streams = {
			{ id = 10592, sink = 55, app = "Firefox", media = "", volume = 80, muted = false },
		},
		btConnected = true,
		btList = {
			{ mac = "31:92:D9:51:AF:84", name = "Cubitt Headphones", connected = true, paired = true, trusted = true, icon = "audio-headset", battery = 80 },
			{ mac = "27:CB:CF:69:29:1E", name = "HP H23C Earbuds", connected = false, paired = true, trusted = true, icon = "audio-headset" },
		},
		modules = {
			{ id = "node.features.audio.no-dsp", name = "No DSP", desc = "Disable all DSP", type = "Boolean", value = "false", default = "false" },
			{ id = "node.features.audio.mono", name = "Mono", desc = "Force mono", type = "Boolean", value = "true", default = "false" },
			{ id = "linking.role-based.duck-level", name = "Ducking level", desc = "", type = "Float", value = "0.3", default = "0.3" },
		},
		filters = {
			{ id = 62, name = "filter-chain" },
		},
		audioProfile = "music",
		rateActual = 48000,
		rateRequested = 48000,
	},
	requests = {},
	config = {
		density = "cozy",
		show_advanced = false,
		show_battery = true,
		animations = false,
		panel_mode = "compact",
		show_label = false,
		show_percentage = true,
		refresh_seconds = 5,
		volume_step = 5,
		notify_on_switch = true,
		default_profile = "music",
	},
	settings = { ["shell.show_close_buttons"] = true },
	tree = nil,
	handler = nil,
	closed = false,
	now = 0,
	frameTicks = nil,
}
FIXTURE

python3 - "$raiz/translations/en.json" "$modulos/tr.luau" <<'TRGEN'
import json, sys

data = json.load(open(sys.argv[1], encoding="utf-8"))

def leaves(node, prefix=""):
    out = {}
    for key, value in node.items():
        if isinstance(value, dict):
            out.update(leaves(value, f"{prefix}{key}."))
        else:
            out[f"{prefix}{key}"] = value
    return out

with open(sys.argv[2], "w", encoding="utf-8") as fh:
    fh.write("--!nocheck\n-- GENERADO por tests/run.sh: translations/en.json como tabla.\n")
    fh.write("return {\n")
    for key, value in sorted(leaves(data).items()):
        fh.write(f"\t[{json.dumps(key)}] = {json.dumps(value, ensure_ascii=False)},\n")
    fh.write("}\n")
TRGEN

cat > "$modulos/lib/stub.luau" <<'STUB'
--!nocheck
-- El host de Noctalia como módulo. Los módulos no ven las globales del
-- script en el sandbox de Luau, así que el runner reemplaza `ui`/`panel`/
-- `noctalia` por este stub.
local FIXTURE = require("../fixture")
local TR = require("../tr")

local function node(name, props, children)
	local out = { __name = name, props = type(props) == "table" and props or {}, children = {} }
	if type(children) == "table" then
		for _, child in ipairs(children) do
			table.insert(out.children, child)
		end
	end
	return out
end

local function mk(name)
	return function(props, children)
		if props ~= nil and type(props) ~= "table" then
			error("ui." .. name .. ": props no-table")
		end
		return node(name, props, children)
	end
end

local ui = setmetatable({}, { __index = function(_, name) return mk(name) end })

local panel = {
	render = function(tree)
		FIXTURE.tree = tree
	end,
	close = function()
		FIXTURE.closed = true
	end,
	setNeedsFrameTick = function(value)
		FIXTURE.frameTicks = value
	end,
}

local M = {}
M.ui = ui
M.panel = panel

M.state = {
	get = function(key)
		if key == "b3l0w_audio_state" then
			return FIXTURE.state
		end
		return nil
	end,
	watch = function(key, handler)
		FIXTURE.watchKey = key
		FIXTURE.handler = handler
	end,
	set = function(key, value)
		if key == "b3l0w_audio_request" then
			table.insert(FIXTURE.requests, value)
		end
	end,
}

M.getConfig = function(key)
	return FIXTURE.config[key]
end

M.getSetting = function(key)
	return FIXTURE.settings[key]
end

M.getColor = function(_role)
	return nil
end

M.isDarkMode = function()
	return false
end

M.nowMs = function()
	FIXTURE.now = (FIXTURE.now or 0) + 1
	return FIXTURE.now
end

M.tr = function(key, subst)
	local text = TR[tostring(key)]
	if text == nil then
		text = tostring(key)
	end
	if type(subst) == "table" then
		for name, value in pairs(subst) do
			text = string.gsub(text, "%{" .. tostring(name) .. "}", function()
				return tostring(value)
			end)
		end
	end
	return text
end

M.log = function() end
M.notifyError = function() end
M.openSettings = function() end
M.setUpdateInterval = function() end
M.runAsync = function() end
M.runStream = function() end
M.outputs = function()
	return { { name = "eDP-1" } }
end
M.focusedOutputName = function()
	return "eDP-1"
end

return M
STUB

python3 - "$modulos" <<'PY'
import pathlib, re, sys

root = pathlib.Path(sys.argv[1])
for path in sorted((root / "lib").rglob("*.luau")):
    if path.name == "stub.luau":
        continue
    src = path.read_text(encoding="utf-8")
    src = re.sub(r'\.luau"\)', '")', src)
    src = src.replace("noctalia.", "STUB.")
    src = re.sub(r'(?<![\w.])ui\.', 'STUB.ui.', src)
    src = src.replace("panel.render(", "STUB.panel.render(")
    src = src.replace("panel.close()", "STUB.panel.close()")
    src = src.replace("panel.setNeedsFrameTick(", "STUB.panel.setNeedsFrameTick(")
    rel = "../stub" if path.parent.name == "views" else "./stub"
    path.write_text(f'local STUB = require("{rel}")\n' + src, encoding="utf-8")
PY

cp "$raiz/tests/panel_spec.luau" "$modulos/panel_spec.luau"

if ! luau-compile --binary "$modulos/panel_spec.luau" >/dev/null 2>"$modulos/spec.err"; then
	echo "panel_spec no compila:"
	cat "$modulos/spec.err"
	exit 1
fi
rm -f "$modulos/spec.err"

luau "$modulos/panel_spec.luau"
