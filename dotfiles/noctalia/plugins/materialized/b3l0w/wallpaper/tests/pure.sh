#!/usr/bin/env bash
# Specs puros del plugin: store, panel_size, el puente al CLI, el design
# system, las fuentes por CLI, el ciclo, la medición de GPU y el playback, sin
# sesión gráfica ni procesos.
#
# `luau` no resuelve los `require` relativos desde un archivo temporal, así que
# cada módulo puro se INLINA dentro de una función que devuelve su tabla. Las
# dependencias también se inlinan y sus `require` se borran: el preludio las
# declara como locales en el orden en que se necesitan.
#
#   ./tests/pure.sh                 # todos los casos
#   ./tests/pure.sh store playback  # los que se pidan
#
# Los specs acumulan sus fallas y terminan con error: un caso rojo NO corta la
# suite, se lista al final y el runner sale 1.
set -uo pipefail

raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
trap 'rm -f "$raiz"/.pure-*.luau "$raiz"/.pure-*.err' EXIT

# Inlina un módulo: borra los `require` de los módulos que resuelve el preludio
# y degrada los `export type`, que son ilegales dentro de una función. El
# patrón no lleva puntos escapados: los nombres son fijos y así no hay dos
# formas de escribir lo mismo.
modulo() {
	sed -E \
		-e 's#^local (keys|engine|tokens|theme|prefs|size|gpuprobe|cli|compat|colors|color|cache) = require\("[^"]+"\)#-- \1 inline#' \
		-e 's|^export type |type |' \
		"$1"
}

# Igual que `modulo`, pero borra TODOS los `require`: se usa para el preludio
# del service, que declara sus dependencias una por una y por eso las puede
# resolver desde el scope de afuera.
modulo_todo() {
	sed -E \
		-e 's#^local [A-Za-z_][A-Za-z0-9_]* = require\("[^"]+"\)#-- require inline#' \
		-e 's|^export type |type |' \
		"$1"
}

# Todo lo puro que los specs comparten, en un solo scope de archivo.
preludio() {
	printf 'local keys = { id = "b3l0w/wallpaper", base_panel = "b3l0w/wallpaper:panel" }\n'
	printf 'local engine = (function()\n'
	modulo "$raiz/lib/engine.luau"
	printf '\nend)()\n'
	printf 'local tokens = (function()\n'
	modulo "$raiz/lib/tokens.luau"
	printf '\nend)()\n'
	printf 'local theme = (function()\n'
	modulo "$raiz/lib/theme.luau"
	printf '\nend)()\n'
	printf 'local prefs = (function()\n'
	modulo "$raiz/lib/prefs.luau"
	printf '\nend)()\n'
	printf 'local layout = (function()\n'
	modulo "$raiz/lib/layout.luau"
	printf '\nend)()\n'
	# Ojo: `ui` es un GLOBAL del host; el módulo se inlina como `ui_lib` para no
	# taparlo con un local (un local `ui` dejaría al host sin UI dentro del spec).
	printf 'local ui_lib = (function()\n'
	modulo "$raiz/lib/ui.luau"
	printf '\nend)()\n'
	printf 'local store = (function()\n'
	modulo "$raiz/lib/store.luau"
	printf '\nend)()\n'
	printf 'local size = (function()\n'
	modulo "$raiz/lib/panel_size.luau"
	printf '\nend)()\n'
	# Poda de la caché de Wallhaven: puro (listado, víctimas y comandos).
	printf 'local cache = (function()\n'
	modulo "$raiz/lib/cache.luau"
	printf '\nend)()\n'
	# Búsqueda por color: puro (hue, wrap circular y filtro por segmento).
	printf 'local color = (function()\n'
	modulo "$raiz/lib/color.luau"
	printf '\nend)()\n'
	# Paleta por item: puro (parseo de matugen, ruta de cache y comando).
	printf 'local colors = (function()\n'
	modulo "$raiz/lib/colors.luau"
	printf '\nend)()\n'
	# Geometría de la grilla: pura (no toca ui ni el store).
	printf 'local grid = (function()\n'
	modulo "$raiz/lib/views/grid.luau"
	printf '\nend)()\n'
	# Miniaturas de video: puro (hash de ruta, comando y enganche).
	printf 'local thumbs = (function()\n'
	modulo "$raiz/lib/thumbs.luau"
	printf '\nend)()\n'
	# Salidas: puro, sin host; el service lo usa para no mandar "*".
	printf 'local outputs = (function()\n'
	modulo "$raiz/lib/outputs.luau"
	printf '\nend)()\n'
	printf 'local cli = (function()\n'
	modulo "$raiz/lib/cli.luau"
	printf '\nend)()\n'
	# Compatibilidad de escenas convertidas: puro, sin host.
	printf 'local compat = (function()\n'
	modulo "$raiz/lib/compat.luau"
	printf '\nend)()\n'
	# playback va después de cli: sus llamadas al host se stubbean en el spec.
	printf 'local playback = (function()\n'
	modulo "$raiz/lib/playback.luau"
	printf '\nend)()\n'
	# `probe` requiere gpuprobe, así que gpuprobe va antes.
	printf 'local gpuprobe = (function()\n'
	modulo "$raiz/lib/gpuprobe.luau"
	printf '\nend)()\n'
	printf 'local cycle = (function()\n'
	modulo "$raiz/lib/cycle.luau"
	printf '\nend)()\n'
	printf 'local probe = (function()\n'
	modulo "$raiz/lib/probe.luau"
	printf '\nend)()\n'
	# Las fuentes se apoyan en `cli`, que ya está arriba; los specs reemplazan
	# `cli.we`/`cli.wallhaven` por stubs síncronos.
	printf 'local sources_engine = (function()\n'
	modulo "$raiz/lib/sources/engine.luau"
	printf '\nend)()\n'
	printf 'local sources_local = (function()\n'
	modulo "$raiz/lib/sources/local.luau"
	printf '\nend)()\n'
	printf 'local sources_wh = (function()\n'
	modulo "$raiz/lib/sources/wallhaven.luau"
	printf '\nend)()\n'
}

# Compila y corre un spec contra el preludio. Devuelve el código de `luau`.
correr() {
	local nombre="$1" spec="$2"
	local temporal="$raiz/.pure-$nombre.luau"
	{
		preludio
		cat "$raiz/tests/$spec"
	} >"$temporal"

	if ! luau-compile --binary "$temporal" >/dev/null 2>"$temporal.err"; then
		echo "no compila: $spec"
		cat "$temporal.err"
		return 1
	fi
	echo "── $nombre ──"
	luau "$temporal"
}

# El service no es un módulo puro (habla con el host), pero su lógica se puede
# ejercitar con un stub: se lo INLINA como a los módulos, con sus dependencias
# en el preludio. El stub del host (tests/service_stub.luau) responde como lo
# haría `b3l0w we` y el spec maneja el service por el canal del panel.
preludio_service() {
	local modulo_nombre
	for modulo_nombre in \
		util:lib/util.luau \
		engine:lib/engine.luau \
		keys:lib/keys.luau \
		store:lib/store.luau \
		gpuprobe:lib/gpuprobe.luau \
		panel_size:lib/panel_size.luau \
		cycle_lib:lib/cycle.luau \
		outputs_lib:lib/outputs.luau \
		probe:lib/probe.luau \
		cli:lib/cli.luau \
		compat:lib/compat.luau \
		playback:lib/playback.luau \
		src_engine:lib/sources/engine.luau \
		src_local:lib/sources/local.luau \
		src_wh:lib/sources/wallhaven.luau \
		colors_util:lib/colors.luau \
		colors_service:lib/service/colors.luau \
		thumb_util:lib/thumbs.luau \
		thumbs_service:lib/service/thumbs.luau \
		cache:lib/cache.luau \
		wallhaven_service:lib/service/wallhaven.luau
	do
		printf 'local %s = (function()\n' "${modulo_nombre%%:*}"
		modulo_todo "$raiz/${modulo_nombre#*:}"
		printf '\nend)()\n'
	done
}

# El service tal cual, con los `require` resueltos por el preludio y los
# hooks del host expuestos en `M` para que el spec los pueda invocar.
servicio() {
	sed -E \
		-e 's#^local [A-Za-z_][A-Za-z0-9_]* = require\("[^"]+"\)#-- require inline#' \
		-e 's|^export type |type |' \
		-e 's|^function update\(\)|function M.update()|' \
		-e 's|^function onConfigChanged\(\)|function M.onConfigChanged()|' \
		-e 's|^function onIpc\(|function M.onIpc(|' \
		"$raiz/service.luau"
}

correr_service() {
	local temporal="$raiz/.pure-service.luau"
	{
		cat "$raiz/tests/service_stub.luau"
		preludio_service
		printf 'local SERVICE = (function()\nlocal M = {}\n'
		servicio
		printf '\nreturn M\nend)()\n'
		cat "$raiz/tests/service_spec.luau"
	} >"$temporal"

	if ! luau-compile --binary "$temporal" >/dev/null 2>"$temporal.err"; then
		echo "no compila: service_spec.luau"
		cat "$temporal.err"
		return 1
	fi
	echo "── service ──"
	luau "$temporal"
}

casos=("$@")
if [ ${#casos[@]} -eq 0 ]; then
	casos=(store panel_size engine grid color colors cache cli ui tema prefs sources thumbs cycle probe playback outputs compat edge_store edge_panel_size edge_grid edge_cli edge_ui edge_theme edge_prefs service)
fi

fallos=()
for caso in "${casos[@]}"; do
	estado=0
	case "$caso" in
		store) correr store store_spec.luau || estado=$? ;;
		panel_size) correr panel_size panel_size_spec.luau || estado=$? ;;
		engine) correr engine engine_spec.luau || estado=$? ;;
		grid) correr grid grid_spec.luau || estado=$? ;;
		color) correr color color_spec.luau || estado=$? ;;
		cache) correr cache cache_spec.luau || estado=$? ;;
		colors) correr colors colors_spec.luau || estado=$? ;;
		edge_grid) correr edge_grid edge_grid.luau || estado=$? ;;
		cli) correr cli cli_spec.luau || estado=$? ;;
		ui) correr ui ui_spec.luau || estado=$? ;;
		tema) correr tema theme_spec.luau || estado=$? ;;
		prefs) correr prefs prefs_spec.luau || estado=$? ;;
		sources) correr sources sources_spec.luau || estado=$? ;;
		thumbs) correr thumbs thumbs_spec.luau || estado=$? ;;
		cycle) correr cycle cycle_spec.luau || estado=$? ;;
		probe) correr probe probe_spec.luau || estado=$? ;;
		playback) correr playback playback_spec.luau || estado=$? ;;
		outputs) correr outputs outputs_spec.luau || estado=$? ;;
		compat) correr compat compat_spec.luau || estado=$? ;;
		edge_store) correr edge_store edge_store.luau || estado=$? ;;
		edge_panel_size) correr edge_panel_size edge_panel_size.luau || estado=$? ;;
		edge_cli) correr edge_cli edge_cli.luau || estado=$? ;;
		edge_ui) correr edge_ui edge_ui.luau || estado=$? ;;
		edge_theme) correr edge_theme edge_theme.luau || estado=$? ;;
		edge_prefs) correr edge_prefs edge_prefs.luau || estado=$? ;;
		service) correr_service || estado=$? ;;
		*)
			echo "caso desconocido: $caso (store|panel_size|engine|grid|cli|ui|tema|prefs|sources|thumbs|cycle|probe|playback|outputs|compat|service|edge_*)"
			exit 2
			;;
	esac
	if [ "$estado" -ne 0 ]; then
		fallos+=("$caso")
	fi
done

echo
if [ ${#fallos[@]} -gt 0 ]; then
	echo "en rojo: ${fallos[*]}"
	exit 1
fi
echo "todo verde"
