#!/usr/bin/env bash
# Check de settings muertos: cada [[setting]] del manifiesto tiene que tener
# un LECTOR LITERAL en el código del plugin (o quedar en la allowlist, con su
# motivo escrito abajo).
#
# Es un check de shell y no de Luau a propósito: el runner no resuelve
# `require`, y el CLI de Luau de esta máquina no tiene `io` (no puede leer
# plugin.toml). El grep sí ve el manifiesto y los fuentes.
#
# Salida: una línea por setting y un resumen "N ok, M fallidos" (lo mismo que
# los specs, para que `tests/run.sh` lo sume al total).
set -uo pipefail

raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$raiz"

# Settings leídos por CONCATENACIÓN: el código arma la clave, así que no
# aparece como literal. El prefijo sí es literal y se comprueba aparte.
dinamicos=(
	"following_show_"
	"heatmap_custom_level_"
)

# Los 4 knobs de diseño P1-P4 se conectaron en la Fase 5b2: no queda ninguno
# sin lector. Si aparece uno nuevo, va acá con su motivo.
pendientes=()

fuentes=()
while IFS= read -r archivo; do
	fuentes+=("$archivo")
done < <(find . -name '*.luau' ! -path './tests/*' ! -path './.build/*')

ok=0
fallidos=0
fallas=()

es_pendiente() {
	local clave="$1"
	for p in "${pendientes[@]}"; do
		[[ "$p" == "$clave" ]] && return 0
	done
	return 1
}

es_dinamico() {
	local clave="$1"
	for d in "${dinamicos[@]}"; do
		[[ "$clave" == "$d"* ]] && return 0
	done
	return 1
}

while IFS= read -r clave; do
	[[ -z "$clave" ]] && continue
	if es_pendiente "$clave"; then
		printf 'PENDIENTE %s (sin lector; knob de diseño, fuera de la Fase 4)\n' "$clave"
		continue
	fi
	if es_dinamico "$clave"; then
		# El lector de una clave dinámica es el prefijo literal del código.
		prefijo=""
		for d in "${dinamicos[@]}"; do
			if [[ "$clave" == "$d"* ]]; then
				prefijo="$d"
				break
			fi
		done
		if grep -qF "\"$prefijo\"" "${fuentes[@]}"; then
			printf 'ok   %s (lectura por concatenación)\n' "$clave"
			ok=$((ok + 1))
		else
			printf 'FAIL %s (no hay lector por concatenación)\n' "$clave"
			fallidos=$((fallidos + 1))
			fallas+=("$clave")
		fi
		continue
	fi
	if grep -qF "\"$clave\"" "${fuentes[@]}"; then
		printf 'ok   %s tiene lector literal\n' "$clave"
		ok=$((ok + 1))
	else
		printf 'FAIL %s no tiene lector\n' "$clave"
		fallidos=$((fallidos + 1))
		fallas+=("$clave")
	fi
done < <(sed -n 's/^key = "\(.*\)"$/\1/p' plugin.toml)

# El esquema del panel (lib/settings_schema.luau) se genera desde el manifiesto:
# si se desincroniza, el panel de 5b mostraría claves o defaults que ya no existen.
if python3 tools/gen_settings_schema.py --check >/dev/null 2>&1; then
	printf 'ok   esquema vs manifiesto (88 ajustes)\n'
	ok=$((ok + 1))
else
	printf 'FAIL esquema vs manifiesto: corré tools/gen_settings_schema.py\n'
	fallidos=$((fallidos + 1))
	fallas+=("esquema")
fi

if [[ ${#fallas[@]} -gt 0 ]]; then
	printf 'settings muertos: %s\n' "${fallas[*]}"
fi

printf '\n%s ok, %s fallidos\n' "$ok" "$fallidos"
[[ "$fallidos" -eq 0 ]]
