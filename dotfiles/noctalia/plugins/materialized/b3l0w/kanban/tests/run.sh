#!/usr/bin/env bash
# Specs del service modular y del front modular de kanban. El `luau` de esta
# máquina no resuelve `require`, así que cada módulo se inlinea en un temporal.
set -euo pipefail

raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$raiz"

build="$raiz/.build"
rm -rf "$build"
mkdir -p "$build"
trap 'rm -rf "$build"' EXIT

echo "== compilación =="
n=0
while IFS= read -r archivo; do
	luau-compile --binary "$archivo" >/dev/null
	n=$((n + 1))
done < <(find . -name '*.luau' ! -path './tests/*' ! -path './types/*' ! -path './.build/*')
echo "$n archivos compilan"

# github.luau es puro: se inlinea como `gh_mod` y reemplaza el require real.
inline_modulo() {
	local fuente="$1"
	local nombre="$2"
	if grep -qF 'require("../github.luau")' "$fuente"; then
		printf 'local gh_mod = (function()\n'
		cat lib/github.luau
		printf '\nend)()\n'
	fi
	printf 'local %s = (function()\n' "$nombre"
	sed 's|^local gh = require("../github.luau")$|local gh = gh_mod|' "$fuente"
	printf '\nend)()\n'
}

# armar <spec> <módulo> <nombre> [<módulo> <nombre> ...]
armar() {
	local spec="$1"
	shift
	local destino="$build/${spec%.luau}.luau"
	{
		while [ "$#" -gt 0 ]; do
			inline_modulo "$1" "$2"
			shift 2
		done
		cat "tests/$spec"
	} >"$destino"
}

# Front modular: cada módulo entra como `local mod_x = (function() ... end)()`
# y sus require se reescriben al alias ya inlineado.
inline_front() {
	local fuente="$1"
	local nombre="$2"
	printf 'local %s = (function()\n' "$nombre"
	sed -E \
		-e '1{/^--!/d;}' \
		-e 's|require\("\./views/([a-z_]+)\.luau"\)|mod_views_\1|g' \
		-e 's|require\("\./lib/([a-z_]+)\.luau"\)|mod_\1|g' \
		-e 's|require\("\./settings_schema\.luau"\)|mod_schema|g' \
		-e 's|require\("\./([a-z_]+)\.luau"\)|mod_\1|g' \
		"$fuente"
	printf '\nend)()\n'
}

# armar_front <spec> <módulo> <alias> [...]: host stub al principio.
armar_front() {
	local spec="$1"
	shift
	local destino="$build/${spec%.luau}.luau"
	{
		cat tests/host_stub.luau
		while [ "$#" -gt 0 ]; do
			inline_front "$1" "$2"
			shift 2
		done
		cat "tests/$spec"
	} >"$destino"
}

armar service_board_spec.luau lib/service/board.luau board
armar service_meta_spec.luau lib/service/meta.luau meta
armar service_feeds_spec.luau lib/service/feeds.luau feeds
armar service_requests_spec.luau \
	lib/service/state.luau state \
	lib/service/actions.luau actions \
	lib/service/requests.luau requests
# `os` es readonly: el reloj del state se stubea con un `local os` que el módulo
# resuelve léxicamente (NOCT_NOW lo maneja el spec). Nada de os.time real.
{
	printf 'local os = { time = function(): number return NOCT_NOW or 0 end }\n'
	inline_modulo lib/service/state.luau state
	cat tests/service_state_spec.luau
} >"$build/service_state_spec.luau"
armar cli_spec.luau lib/cli.luau cli

# El spec del service entra por `onIpc`: se inlinean todos los módulos, el host
# mínimo va en el preludio y los `require` de service.luau se reemplazan por los
# locales ya inlineados (`service.luau` corre su arranque al cargarse).
armar_service() {
	local destino="$build/service_service_spec.luau"
	{
		cat tests/service_prelude.luau
		inline_modulo lib/keys.luau keys_mod
		inline_modulo lib/cli.luau cli_mod
		inline_modulo lib/store.luau store_mod
		inline_modulo lib/prefs.luau prefs_mod
		inline_modulo lib/settings_schema.luau schema_mod
		inline_modulo lib/service/state.luau state_mod
		inline_modulo lib/service/settings.luau settings_mod
		inline_modulo lib/service/board.luau board_mod
		inline_modulo lib/service/meta.luau meta_mod
		inline_modulo lib/service/feeds.luau feeds_mod
		inline_modulo lib/service/actions.luau actions_mod
		inline_modulo lib/service/requests.luau requests_mod
		printf 'local service_mod = (function()\n'
		sed \
			-e 's|^local keys = require("./lib/keys.luau")$|local keys = keys_mod|' \
			-e 's|^local cli = require("./lib/cli.luau")$|local cli = cli_mod|' \
			-e 's|^local gh = require("./lib/github.luau")$|local gh = gh_mod|' \
			-e 's|^local store = require("./lib/store.luau")$|local store = store_mod|' \
			-e 's|^local prefs = require("./lib/prefs.luau")$|local prefs = prefs_mod|' \
			-e 's|^local schema = require("./lib/settings_schema.luau")$|local schema = schema_mod|' \
			-e 's|^local State = require("./lib/service/state.luau")$|local State = state_mod|' \
			-e 's|^local Settings = require("./lib/service/settings.luau")$|local Settings = settings_mod|' \
			-e 's|^local Board = require("./lib/service/board.luau")$|local Board = board_mod|' \
			-e 's|^local Meta = require("./lib/service/meta.luau")$|local Meta = meta_mod|' \
			-e 's|^local Feeds = require("./lib/service/feeds.luau")$|local Feeds = feeds_mod|' \
			-e 's|^local Actions = require("./lib/service/actions.luau")$|local Actions = actions_mod|' \
			-e 's|^local Requests = require("./lib/service/requests.luau")$|local Requests = requests_mod|' \
			service.luau
		printf '\nend)()\n'
		cat tests/service_service_spec.luau
	} >"$destino"
}
armar_service

# ── front modular ────────────────────────────────────────────────────

armar_front panel_size_spec.luau \
	lib/prefs.luau mod_prefs \
	lib/tokens.luau mod_tokens \
	lib/panel_size.luau mod_panel_size

armar_front format_spec.luau \
	lib/format.luau mod_format

armar_front prefs_spec.luau \
	lib/prefs.luau mod_prefs

armar_front service_settings_spec.luau \
	lib/settings_schema.luau mod_schema \
	lib/prefs.luau mod_prefs \
	lib/service/settings.luau mod_settings

armar_front selectors_spec.luau \
	lib/format.luau mod_format \
	lib/selectors.luau mod_selectors

armar_front screen_spec.luau \
	lib/prefs.luau mod_prefs \
	lib/settings_schema.luau mod_schema \
	lib/tokens.luau mod_tokens \
	lib/theme.luau mod_theme \
	lib/layout.luau mod_layout \
	lib/anim.luau mod_anim \
	lib/keys.luau mod_keys \
	lib/format.luau mod_format \
	lib/panel_size.luau mod_panel_size \
	lib/selectors.luau mod_selectors \
	lib/ui.luau mod_ui \
	lib/views/chrome.luau mod_views_chrome \
	lib/views/board.luau mod_views_board \
	lib/views/overview.luau mod_views_overview \
	lib/views/notifications.luau mod_views_notifications \
	lib/views/activity.luau mod_views_activity \
	lib/views/following.luau mod_views_following \
	lib/views/repositories.luau mod_views_repositories \
	lib/views/repo_picker.luau mod_views_repo_picker \
	lib/views/create.luau mod_views_create \
	lib/views/state.luau mod_views_state \
	lib/views/settings.luau mod_views_settings \
	lib/screen.luau mod_screen \
	panel_compact.luau mod_entry_compact \
	float.luau mod_entry_float

echo "== specs =="
total_ok=0
total_fail=0

correr() {
	local etiqueta="$1"
	shift
	local salida resumen
	if ! salida="$("$@")"; then
		printf '%s\n' "$salida"
		echo "FALLÓ: $etiqueta"
		exit 1
	fi
	printf '%s\n' "$salida"
	resumen="${salida##*$'\n'}"
	if [[ "$resumen" =~ ^([0-9]+)\ ok,\ ([0-9]+)\ fallidos$ ]]; then
		total_ok=$((total_ok + BASH_REMATCH[1]))
		total_fail=$((total_fail + BASH_REMATCH[2]))
	else
		echo "sin resumen legible en $etiqueta: $resumen"
		exit 1
	fi
}

correr board luau "$build/service_board_spec.luau"
correr meta luau "$build/service_meta_spec.luau"
correr feeds luau "$build/service_feeds_spec.luau"
correr requests luau "$build/service_requests_spec.luau"
correr estado luau "$build/service_state_spec.luau"
correr service luau "$build/service_service_spec.luau"
correr cli luau "$build/cli_spec.luau"
correr geometria luau "$build/panel_size_spec.luau"
correr formato luau "$build/format_spec.luau"
correr prefs luau "$build/prefs_spec.luau"
correr ajustes luau "$build/service_settings_spec.luau"
correr selectores luau "$build/selectors_spec.luau"
correr pantalla luau "$build/screen_spec.luau"

# Check de settings muertos: cada [[setting]] del manifiesto tiene un lector.
# Es shell y no Luau porque el CLI de Luau de esta máquina no tiene `io`:
# no puede leer plugin.toml (el grep sí).
correr settings bash tests/settings_check.sh

echo ""
echo "TOTAL: $total_ok ok, $total_fail fallidos"
[ "$total_fail" -eq 0 ]
