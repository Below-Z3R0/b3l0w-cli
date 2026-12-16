#!/usr/bin/env bash
# Corre el spec de la pantalla (y sus wrappers/widget) sin sesión gráfica.
#
# `luau` no resuelve `require` relativos desde un archivo temporal, así que cada
# módulo se INLINA dentro de una función que devuelve su tabla (el mismo truco
# que tests/pure.sh). Los entries reales también se cargan: el runner convierte
# `function onOpen` en `M.onOpen` para poder invocarlos y comparar el
# (modo, ancho, id) con `plugin.toml`.
#
#   ./tests/run.sh          # spec
#   ./tests/run.sh edge     # bordes: manifest, i18n, acciones, vistas degeneradas
#   ./tests/run.sh bench    # benchmark del render con 2400 items
set -euo pipefail

raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
caso="${1:-spec}"
temporal="$raiz/.panel-spec.luau"
trap 'rm -f "$temporal" "$temporal.err"' EXIT

# Quita los `require` (los resuelve el preludio) y degrada los `export type`,
# que son ilegales dentro de una función.
modulo() {
	sed -E -e 's|^local [A-Za-z_][A-Za-z0-9_]* = require\("[^"]*"\)$|-- require inline|' \
		-e 's|^export type |type |' \
		"$1"
}

# Igual que `modulo` pero publica los hooks como `M.*` para invocar un entry.
wrapper() {
	sed -E -e 's|^local [A-Za-z_][A-Za-z0-9_]* = require\("[^"]*"\)$|-- require inline|' \
		-e 's|^function onOpen|function M.onOpen|' \
		-e 's|^function onClose|function M.onClose|' \
		-e 's|^function onKey|function M.onKey|' \
		-e 's|^function onFrameTick|function M.onFrameTick|' \
		"$1"
}

inlina() {
	local nombre="$1" archivo="$2"
	printf 'local %s = (function()\n' "$nombre"
	modulo "$archivo"
	printf '\nend)()\n'
}

# Los 13 entries reales: M.onOpen pide el modo y el ancho de su manifest.
entries() {
	local archivo nombre
	for archivo in "$raiz"/panel.luau "$raiz"/float.luau "$raiz"/panel_e*.luau; do
		nombre="$(basename "$archivo" .luau)"
		printf 'local w_%s = (function()\nlocal M = {}\n' "$nombre"
		wrapper "$archivo"
		printf '\nreturn M\nend)()\n'
	done
}

# (id, entry, archivo, ancho, modo) leídos del manifest, no de una lista a mano.
# Además genera las tablas que usa el caso `edge`: existencia y `require` de cada
# entry, `capture_keys`, las claves de `noctalia.tr` que el código pide contra
# `translations/{en,es}.json`, y los `action` publicados contra la tabla ACTIONS
# del service. Todo sale de los archivos reales: si el manifest, las
# traducciones o el service se desincronizan, el spec lo ve.
manifest() {
	python3 - "$raiz/plugin.toml" <<'PY'
import sys, tomllib, json, os, re, glob

root = os.path.dirname(os.path.abspath(sys.argv[1]))
m = tomllib.loads(open(sys.argv[1]).read())

def q(text):
    return '"' + str(text).replace("\\", "\\\\").replace('"', '\\"') + '"'

print("local MANIFEST = {")
for p in m["panel"]:
    entry = p["entry"]
    print('	{ id = "%s", entry = "%s", file = "%s", width = %d, mode = "%s" },'
          % (p["id"], entry, entry[:-5], int(p["width"]),
             "float" if p.get("placement") == "floating" else "compact"))
print("}")
print("local WRAPPERS = {")
for p in m["panel"]:
    print('	%s = w_%s,' % (p["entry"][:-5], p["entry"][:-5]))
print("}")

entries = [p["entry"] for p in m["panel"]]
print("local ENTRY_FILES = {")
for name in entries:
    print("	[%s] = %s," % (q(name), "true" if os.path.isfile(os.path.join(root, name)) else "false"))
print("}")
print("local ENTRY_REQUIRES = {")
for name in entries:
    path = os.path.join(root, name)
    reqs = re.findall(r'require\("([^"]+)"\)', open(path).read()) if os.path.isfile(path) else []
    print("	[%s] = { %s }," % (q(name), ", ".join(q(r) for r in reqs)))
print("}")
print("local CAPTURE_SETS = {")
for p in m["panel"]:
    print("	[%s] = { %s }," % (q(p["id"]), ", ".join(q(k) for k in p.get("capture_keys", []))))
print("}")

for lang in ("en", "es"):
    data = json.load(open(os.path.join(root, "translations", lang + ".json")))
    print("local TR_%s = {" % lang.upper())
    for key in sorted(data):
        print("	[%s] = true," % q(key))
    print("}")

code = glob.glob(os.path.join(root, "lib", "**", "*.luau"), recursive=True)
code += [os.path.join(root, f) for f in ("widget.luau", "panel.luau", "float.luau")]
code += glob.glob(os.path.join(root, "panel_e*.luau"))

keys = set()
for path in code:
    for hit in re.finditer(r'tr\("([a-z0-9_.]+)"', open(path).read()):
        key = hit.group(1)
        if not key.endswith(".") and not key.endswith("_"):
            keys.add(key)
engine = open(os.path.join(root, "lib", "engine.luau")).read()
for key, kind, values in re.findall(r'\{ key = "(\w+)", kind = "(\w+)"(?:, values = \{ ([^}]+) \})?', engine):
    keys.add("engine." + key)
    for value in re.findall(r'"(\w+)"', values or ""):
        keys.add("engine.%s_%s" % (key, value))
for group in ("playback", "image", "performance", "advanced", "input"):
    keys.add("engine.section_" + group)
keys.update(["settings.layout.carousel", "settings.layout.grid"])
for mode in ("carousel", "grid"):
    for field in ("w", "h", "panel_w"):
        keys.add("settings.layout.%s_%s" % (mode, field))
print("local TR_KEYS = {")
for key in sorted(keys):
    print("	[%s] = true," % q(key))
print("}")

service = open(os.path.join(root, "service.luau")).read()
block = service.split("local ACTIONS: { [string]: (any) -> () } = {", 1)[1].split("\n}\n", 1)[0]
print("local ACTIONS_SET = {")
for action in sorted(set(re.findall(r'^	([a-z_]+) =', block, re.M))):
    print("	[%s] = true," % q(action))
print("}")
sends = set()
for path in code:
    for hit in re.finditer(r'action = "([a-z_]+)"', open(path).read()):
        sends.add(hit.group(1))
print("local SEND_ACTIONS = {")
for action in sorted(sends):
    print("	[%s] = true," % q(action))
print("}")
PY
}

{
	cat "$raiz/tests/host_stub.luau"
	# Identidad y claves de estado: el service las publica con estos nombres.
	printf 'local keys = { id = "b3l0w/wallpaper", base_panel = "b3l0w/wallpaper:panel", status = "wes_status", catalog = "wes_catalog", store = "wes_store", nav = "wes_nav", screen = "wes_screen", request = "wes_request", panel_entry = "panel_entry" }\n'
	inlina tokens "$raiz/lib/tokens.luau"
	inlina theme "$raiz/lib/theme.luau"
	inlina prefs "$raiz/lib/prefs.luau"
	inlina kit "$raiz/lib/ui.luau"
	inlina size "$raiz/lib/panel_size.luau"
	inlina engine "$raiz/lib/engine.luau"
	inlina properties "$raiz/lib/views/properties.luau"
	# Compatibilidad (partial/unsupported): carrusel y grilla la consultan.
	inlina compat "$raiz/lib/compat.luau"
	inlina color "$raiz/lib/color.luau"
	inlina colors "$raiz/lib/colors.luau"
	inlina carousel "$raiz/lib/views/carousel.luau"
	inlina grid "$raiz/lib/views/grid.luau"
	inlina wallhaven "$raiz/lib/views/wallhaven.luau"
	inlina options "$raiz/lib/views/options.luau"
	inlina chrome "$raiz/lib/screen/chrome.luau"
	inlina page "$raiz/lib/layout.luau"
	inlina screen "$raiz/lib/screen.luau"
	# El widget real: define onClick/onRightClick/onMiddleClick/onScroll como
	# globales y se registra en los watchers al cargar.
	printf 'local widget = (function()\n'
	modulo "$raiz/widget.luau"
	printf '\nend)()\n'
	entries
	manifest
	cat "$raiz/tests/panel_entry_shim.luau"
	if [ "$caso" = "bench" ]; then
		cat "$raiz/tests/panel_bench.luau"
	elif [ "$caso" = "edge" ]; then
		cat "$raiz/tests/panel_edge_spec.luau"
	else
		cat "$raiz/tests/panel_spec.luau"
	fi
} >"$temporal"

if ! luau-compile --binary "$temporal" >/dev/null 2>"$temporal.err"; then
	echo "no compila:"
	cat "$temporal.err"
	exit 1
fi

echo "── panel ($caso) ──"
luau "$temporal"
