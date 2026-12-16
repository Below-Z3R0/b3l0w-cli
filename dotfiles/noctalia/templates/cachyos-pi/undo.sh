#!/usr/bin/env bash
# Devuelve [appearance] de cachyos-pi a los valores que guardó apply.sh.
# Si no hay nada guardado, o la app ya no tiene config, sale sin tocar nada.
set -euo pipefail

conf="${XDG_CONFIG_HOME:-$HOME/.config}/CachyOS/cachyos-pi.conf"
state="${XDG_STATE_HOME:-$HOME/.local/state}/noctalia/cachyos-pi/undo.env"

[ -f "$state" ] || exit 0
if [ ! -f "$conf" ]; then
    rm -f "$state"
    exit 0
fi

theme="$(sed -n 's/^theme=//p' "$state" | head -n1)"
mode="$(sed -n 's/^mode=//p' "$state" | head -n1)"
[ -n "$theme" ] || theme=classic
[ -n "$mode" ] || mode=system

tmp="$(mktemp "${conf}.XXXXXX")"
awk -v theme="$theme" -v mode="$mode" '
    /^\[/ { in_section = ($0 == "[appearance]"); print; next }
    in_section && /^theme=/ { print "theme=" theme; next }
    in_section && /^mode=/ { print "mode=" mode; next }
    { print }
' "$conf" > "$tmp"
chmod --reference="$conf" "$tmp"
mv "$tmp" "$conf"
rm -f "$state"
