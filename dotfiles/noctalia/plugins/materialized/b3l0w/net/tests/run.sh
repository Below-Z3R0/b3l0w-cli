#!/usr/bin/env bash
# Runner de los specs del plugin: sin sesión gráfica y sin host real.
#
#   ./tests/run.sh                 # all: design, panel_size, store, service y regresiones
#   ./tests/run.sh pure            # design, panel_size, store + chequeos estáticos
#   ./tests/run.sh service         # probe, actions, dispatch, bordes y regresiones
#   ./tests/run.sh service <spec>  # además corre un spec suelto (reproducción)
#   ./tests/run.sh screen          # render: state + screen + vistas + wrappers
#
# `luau` no resuelve los `require` relativos desde un archivo temporal, así que
# el runner INLINEA los módulos (en orden de dependencia) en un archivo único y
# lo corre con `luau`.
#
# El regex del `require` es global y no está anclado a `^local`: un módulo
# puede pedirlo en cualquier punto de la línea, y el camino puede ser
# "./x.luau" o "./sub/x.luau".
set -uo pipefail

raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
caso="${1:-all}"
suelto="${2:-}"

case "$caso" in
all)
	specs="design_spec panel_size_spec store_spec service_spec service_edge_spec service_regression_spec screen_spec"
	con_ajustes=1
	;;
pure)
	specs="design_spec panel_size_spec store_spec"
	con_ajustes=1
	;;
service)
	specs="service_spec service_edge_spec service_regression_spec"
	con_ajustes=0
	;;
screen)
	specs="screen_spec views_spec"
	con_ajustes=1
	;;
*)
	echo "caso desconocido: $caso (all|pure|service|screen)"
	exit 2
	;;
esac

# Un spec suelto se corre junto al modo pedido: sirve para reproducir un caso
# sin tocar la lista verde de ningún modo.
if [ -n "$suelto" ]; then
	specs="$specs $suelto"
fi

# Los bundles viven fuera del repo: el árbol de trabajo queda limpio aunque
# el runner se corte.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Módulos inlined en orden de dependencia + el spec, todo en un chunk.
bundle() {
	python3 - "$raiz" "$1" <<'PY'
import os
import re
import sys

raiz, spec = sys.argv[1], sys.argv[2]

MODULES = [
    "lib/keys.luau",
    "lib/tokens.luau",
    "lib/theme.luau",
    "lib/prefs.luau",
    "lib/layout.luau",
    "lib/panel_size.luau",
    "lib/store.luau",
    "lib/ui.luau",
    "lib/fmt.luau",
    "lib/tail.luau",
    "lib/sun.luau",
    "lib/service/probe.luau",
    "lib/service/actions.luau",
    "lib/service/handle.luau",
    "service.luau",
]

# El bundle de la pantalla suma lo que el resto de los specs no toca: state,
# screen, las dos vistas y los wrappers de entry.
if spec in ("screen_spec", "views_spec"):
    MODULES = MODULES + [
        "lib/state.luau",
        "lib/screen.luau",
        "lib/views/tailscale.luau",
        "lib/views/sunshine.luau",
        "panel.luau",
        "float.luau",
    ]

# El service es un entry, no un módulo: no devuelve nada y su cuerpo tiene
# ciclo de vida. Se inlinea como fábrica para que cada llamada arme una
# instancia nueva (estado, cola y busy propios).
FACTORY = {
    "service.luau": (
        "net_service",
        ["update", "onEnable", "onConfigChanged", "onIpc", "onSuspend", "onResume"],
    ),
    # Los wrappers de entry publican globales en el host: acá son la fábrica
    # de cada entry para que el spec llame `onOpen` sin pisarse entre sí.
    "panel.luau": (
        "net_panel",
        ["onOpen", "onClose", "onKey", "onFrameTick", "onConfigChanged"],
    ),
    "float.luau": (
        "net_float",
        ["onOpen", "onClose", "onKey", "onFrameTick", "onConfigChanged"],
    ),
}

PUBLIC = {
    "lib/keys.luau": "keys",
    "lib/tokens.luau": "tokens",
    "lib/theme.luau": "theme",
    "lib/prefs.luau": "prefs",
    "lib/layout.luau": "layout",
    "lib/panel_size.luau": "size",
    "lib/store.luau": "store",
    "lib/ui.luau": "kit",
    "lib/fmt.luau": "fmt",
    "lib/tail.luau": "tail",
    "lib/sun.luau": "sun",
    "lib/service/probe.luau": "probe",
    "lib/service/actions.luau": "actions",
    "lib/service/handle.luau": "dispatch",
    "lib/state.luau": "state",
    "lib/screen.luau": "screen",
    "lib/views/tailscale.luau": "tailscale_view",
    "lib/views/sunshine.luau": "sunshine_view",
}

# Global y sin anclar a `^local`: el require puede estar en cualquier punto
# de la línea, y el camino puede ser "./x.luau" o "./sub/x.luau".
REQUIRE = re.compile(r'require\(\s*"([^"]+)"\s*\)')


def read(path):
    with open(os.path.join(raiz, path)) as handle:
        return handle.read()


def internal(path):
    return "__mod_" + path.replace("/", "_").replace(".luau", "")


def dependencies(path):
    found = []
    for match in REQUIRE.finditer(read(path)):
        target = match.group(1)
        if not target.startswith("./"):
            continue
        resolved = os.path.normpath(os.path.join(os.path.dirname(path), target))
        found.append(resolved.replace(os.sep, "/"))
    return found


order = []
seen = set()


def visit(path):
    if path in seen:
        return
    seen.add(path)
    for dependency in dependencies(path):
        visit(dependency)
    order.append(path)


for module in MODULES:
    visit(module)

inlined = set(order)


# Cada `require` se reescribe al alias del módulo ya inlined: el regex corre
# sobre toda la línea, no sólo sobre un `local` al principio.
def rewrite_requires(source, origin):
    def replace(match):
        target = match.group(1)
        resolved = os.path.normpath(os.path.join(os.path.dirname(origin), target))
        resolved = resolved.replace(os.sep, "/")
        if resolved not in inlined:
            sys.exit("el runner no conoce el módulo " + resolved + " (desde " + origin + ")")
        return internal(resolved)

    return REQUIRE.sub(replace, source)


print("-- stub del host")
print(read("tests/host_stub.luau"))

for path in order:
    source = read(path)
    source = rewrite_requires(source, path)
    # El modo de Luau es por archivo: inlined, el `--!strict` de un módulo
    # no puede quedar a mitad del chunk.
    source = re.sub(r"(?m)^--!(strict|nonstrict|nocheck)\s*$", "-- (modo movido al chunk)", source)
    factory = FACTORY.get(path)
    if factory:
        name, exported = factory
        # Las funciones del entry son globales en el host: acá pasan a ser
        # locales de la fábrica para que cada instancia sea independiente.
        for entry in exported:
            source = re.sub(
                r"(?m)^function %s\(" % entry, "local function %s(" % entry, source
            )
        print("local %s = (function()" % name)
        print(source)
        print(
            "return { "
            + ", ".join("%s = %s" % (entry, entry) for entry in exported)
            + " }"
        )
        print("end)")
        continue
    print("local %s = (function()" % internal(path))
    print(source)
    print("end)()")
    public = PUBLIC.get(path)
    if public:
        print("local %s = %s" % (public, internal(path)))

print("-- spec: %s" % spec)
print(rewrite_requires(read("tests/%s.luau" % spec), "tests/%s.luau" % spec))
PY
}

total=0
fallas=0

# El awk consume TODA la entrada (no `exit`): con `exit` el pipe cerraría
# antes y `pipefail` devolvería 141 sobre un resultado correcto.
contar() {
	printf '%s\n' "$1" | awk -F': ' -v clave="$2" '$0 ~ "^" clave ": " && !visto {print $2; visto=1}'
}

for spec in $specs; do
	archivo="$tmp/$spec.luau"
	bundle "$spec" >"$archivo"

	if ! luau-compile --binary "$archivo" >/dev/null 2>"$tmp/$spec.err"; then
		echo "── $spec ──"
		echo "no compila:"
		cat "$tmp/$spec.err"
		fallas=$((fallas + 1))
		continue
	fi

	salida="$(luau "$archivo" 2>&1)"
	codigo=$?
	echo "── $spec ──"
	printf '%s\n' "$salida"

	checks="$(contar "$salida" checks)"
	fallos_spec="$(contar "$salida" fallas)"
	total=$((total + ${checks:-0}))
	fallas=$((fallas + ${fallos_spec:-0}))

	if [ "$codigo" -ne 0 ]; then
		echo "el spec terminó con código $codigo"
		fallas=$((fallas + 1))
	fi
done

if [ "$con_ajustes" -eq 1 ]; then
	# ── el chequeo de settings ───────────────────────────────────────────
	#
	# Toda clave leída con `noctalia.getConfig("x")` en lib/prefs.luau tiene que
	# existir como `key = "x"` en plugin.toml.
	ajustes="$(python3 - "$raiz" <<'PY'
import os
import re
import sys
import tomllib

raiz = sys.argv[1]

with open(os.path.join(raiz, "plugin.toml"), "rb") as handle:
    manifest = tomllib.load(handle)

declaradas = {setting["key"] for setting in manifest.get("setting", [])}
with open(os.path.join(raiz, "lib", "prefs.luau")) as handle:
    prefs = handle.read()

usadas = sorted(set(re.findall(r'getConfig\(\s*"([^"]+)"\s*\)', prefs)))
faltan = [key for key in usadas if key not in declaradas]

print("checks: " + str(len(usadas)))
print("fallas: " + str(len(faltan)))
for key in faltan:
    print("FALLA: la clave " + key + " no esta declarada en plugin.toml")
PY
)"
echo "── settings ──"
printf '%s
' "$ajustes"
checks="$(contar "$ajustes" checks)"
fallos_spec="$(contar "$ajustes" fallas)"
total=$((total + ${checks:-0}))
fallas=$((fallas + ${fallos_spec:-0}))

# ── el chequeo de tema ─────────────────────────────────────────────────────
#
# theme.luau no puede traer colores propios: los únicos hex que puede tener
# son los fallbacks del módulo (los del host llegan por rol). Un hex nuevo
# ahí es una paleta inventada que se ve en cualquier tema.
tema="$(python3 - "$raiz" <<'PY'
import os
import re
import sys

raiz = sys.argv[1]
PERMITIDOS = {"#F2E9E1", "#575279", "#D7827E", "#286983", "#B4637A", "#56949F"}

with open(os.path.join(raiz, "lib", "theme.luau"), encoding="utf-8") as handle:
    lineas = handle.read().splitlines()

codigo = [linea for linea in lineas if not linea.strip().startswith("--")]
hexes = set()
for linea in codigo:
    for hexa in re.findall(r"#[0-9A-Fa-f]{6}", linea):
        hexes.add(hexa.upper())

nuevos = sorted(hexes - PERMITIDOS)
print("checks: " + str(len(PERMITIDOS)))
print("fallas: " + str(len(nuevos)))
for hexa in nuevos:
    print("FALLA: theme.luau usa el hex " + hexa + ", que no es un fallback del modulo")
PY
)"
echo "── tema ──"
printf '%s\n|' "$tema"
checks="$(contar "$tema" checks)"
fallos_spec="$(contar "$tema" fallas)"
total=$((total + ${checks:-0}))
fallas=$((fallas + ${fallos_spec:-0}))

# ── el chequeo de i18n ──────────────────────────────────────────────────────
#
# Toda clave de traducción que el código pide tiene que existir en en y en
# es, y los dos idiomas tienen que tener las mismas rutas. Las
# traducciones están anidadas: se aplanan a dotted keys para comparar.
# Las claves compuestas (TABS, WARN_KEY) no aparecen en una llamada
# literal: su clave se arma en runtime, así que se buscan los literales
# con forma de clave en todo el código.
i18n="$(python3 - "$raiz" <<'PY'
import json
import os
import re
import sys
import tomllib

raiz = sys.argv[1]
PREFIJOS = ("plugin.", "settings.", "panel.", "count.", "time.", "service.", "widget.")


def aplanar(datos, prefijo=""):
    plano = {}
    for clave, valor in datos.items():
        ruta = prefijo + clave
        if isinstance(valor, dict):
            if valor and set(valor.keys()) <= {"one", "other"}:
                plano[ruta] = "plural"
            else:
                plano.update(aplanar(valor, ruta + "."))
        else:
            plano[ruta] = type(valor).__name__
    return plano


def claves_pedidas(raiz):
    pedidas = set()
    for carpeta, _, archivos in os.walk(raiz):
        if os.path.basename(carpeta) == "tests":
            continue
        for archivo in archivos:
            if not archivo.endswith(".luau"):
                continue
            with open(os.path.join(carpeta, archivo)) as handle:
                texto = handle.read()
            pedidas.update(re.findall(r"(?:noctalia\.)?(?:tr|trp|T)\(\s*\"([^\"]+)\"", texto))
            pedidas.update(re.findall(r"\"([a-z_]+(?:\.[a-z_0-9]+)+)\"", texto))
    return {clave for clave in pedidas if clave.startswith(PREFIJOS)}


with open(os.path.join(raiz, "translations", "en.json")) as handle:
    en = json.load(handle)
with open(os.path.join(raiz, "translations", "es.json")) as handle:
    es = json.load(handle)

plano_en = aplanar(en)
plano_es = aplanar(es)

with open(os.path.join(raiz, "plugin.toml"), "rb") as handle:
    manifest = tomllib.load(handle)

del_manifest = set()
for setting in manifest.get("setting", []):
    del_manifest.add(setting["label_key"])
    if "description_key" in setting:
        del_manifest.add(setting["description_key"])
    for opcion in setting.get("options", []):
        del_manifest.add(opcion["label_key"])
if "description_key" in manifest:
    del_manifest.add(manifest["description_key"])

del_codigo = claves_pedidas(raiz)

faltan = []
for clave in sorted(del_codigo | del_manifest):
    if clave not in plano_en:
        faltan.append("falta en en.json: " + clave)
    if clave not in plano_es:
        faltan.append("falta en es.json: " + clave)

for ruta in sorted(set(plano_en) ^ set(plano_es)):
    faltan.append("en y es no tienen la misma clave: " + ruta)

print("checks: " + str(len(del_codigo | del_manifest) + len(plano_en)))
print("fallas: " + str(len(faltan)))
for falta in faltan:
    print("FALLA: " + falta)
PY
)"
echo "── i18n ──"
printf '%s\n' "$i18n"
checks="$(contar "$i18n" checks)"
fallos_spec="$(contar "$i18n" fallas)"
total=$((total + ${checks:-0}))
fallas=$((fallas + ${fallos_spec:-0}))
fi

echo
echo "checks: $total, $fallas fallas"

if [ "$fallas" -ne 0 ]; then
	exit 1
fi
exit 0
