#!/usr/bin/env bash
# Verificación del front: i18n, compilación y specs (puros, service, shell y
# el chunk adversarial de entradas).
set -euo pipefail

raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
puro="$raiz/.pure-spec.luau"
servicio="$raiz/.service-spec.luau"
shell="$raiz/.shell-spec.luau"
entradas="$raiz/.entries-spec.luau"
trap 'rm -f "$puro" "$servicio" "$shell" "$entradas"' EXIT

python3 "$raiz/tests/check_i18n.py"

for archivo in "$raiz"/*.luau "$raiz"/lib/*.luau "$raiz"/lib/service/*.luau "$raiz"/lib/screen/*.luau "$raiz"/lib/screen/views/*.luau; do
	luau-compile "$archivo" >/dev/null
done
echo "compile OK"

python3 "$raiz/tests/inline.py"

luau-compile "$puro" >/dev/null
luau "$puro"

luau-compile "$servicio" >/dev/null
luau "$servicio"

luau-compile "$shell" >/dev/null
luau "$shell"

luau-compile "$entradas" >/dev/null
luau "$entradas"
