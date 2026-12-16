#!/usr/bin/env bash
# Escribe en [appearance] de cachyos-pi el preset y el modo que renderiza Noctalia.
# Guarda lo que había antes para que undo.sh lo devuelva. Corre en cada cambio de
# tema, así que es idempotente y reemplaza el archivo de forma atómica.
set -euo pipefail

conf="${XDG_CONFIG_HOME:-$HOME/.config}/CachyOS/cachyos-pi.conf"
rendered="${XDG_STATE_HOME:-$HOME/.local/state}/noctalia/cachyos-pi/cachyos-pi.conf"
state="${XDG_STATE_HOME:-$HOME/.local/state}/noctalia/cachyos-pi/undo.env"

fail() { printf 'cachyos-pi: %s\n' "$*" >&2; exit 1; }

[ -f "$conf" ] || fail "no existe $conf: abrí CachyOS Package Installer una vez"
[ -f "$rendered" ] || fail "falta el render $rendered"

theme="$(sed -n 's/^theme=//p' "$rendered" | head -n1)"
mode="$(sed -n 's/^mode=//p' "$rendered" | head -n1)"

[ -n "$theme" ] || fail "el render no trae preset"
case "$theme" in *[!a-z]*) fail "preset inesperado: $theme" ;; esac
case "$mode" in dark | light) ;; *) fail "modo inesperado: $mode" ;; esac

# El estado guarda los valores que tenía la app antes de tocarla; no se pisa.
if [ ! -f "$state" ]; then
    printf 'theme=%s\nmode=%s\n' \
        "$(sed -n 's/^theme=//p' "$conf" | head -n1)" \
        "$(sed -n 's/^mode=//p' "$conf" | head -n1)" > "$state"
fi

tmp="$(mktemp "${conf}.XXXXXX")"
awk -v theme="$theme" -v mode="$mode" '
    /^\[/ {
        if (in_section) {
            if (!seen_theme) print "theme=" theme
            if (!seen_mode) print "mode=" mode
        }
        in_section = ($0 == "[appearance]")
        if (in_section) has_section = 1
        print
        next
    }
    in_section && /^theme=/ { print "theme=" theme; seen_theme = 1; next }
    in_section && /^mode=/ { print "mode=" mode; seen_mode = 1; next }
    { print }
    END {
        if (in_section) {
            if (!seen_theme) print "theme=" theme
            if (!seen_mode) print "mode=" mode
        }
        if (!has_section) {
            print ""
            print "[appearance]"
            print "theme=" theme
            print "mode=" mode
        }
    }
' "$conf" > "$tmp"
chmod --reference="$conf" "$tmp"
mv "$tmp" "$conf"
