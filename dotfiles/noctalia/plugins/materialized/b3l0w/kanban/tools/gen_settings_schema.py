#!/usr/bin/env python3
"""Genera `lib/settings_schema.luau` desde `plugin.toml`.

El esquema es la única fuente de tipos, defaults y opciones para el panel de
ajustes (fase 5b): si el manifiesto y el esquema se desincronizan, el panel
muestra controles que no existen. Por eso el archivo se GENERA y se commitea,
y `tests/settings_check.sh` compara las 88 claves del esquema contra el
manifiesto en cada corrida.

Uso:
    python3 tools/gen_settings_schema.py            # escribe lib/settings_schema.luau
    python3 tools/gen_settings_schema.py --check    # falla si el archivo está desfasado

Los defaults SIEMPRE salen del manifiesto: este script no inventa valores.
"""

from __future__ import annotations

import argparse
import pathlib
import sys
import tomllib

ROOT = pathlib.Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "plugin.toml"
TARGET = ROOT / "lib" / "settings_schema.luau"

# Sección de cada ajuste. Los nombres de sección son los slugs de i18n
# (`settings.section.<slug>`): cambiar uno obliga a tocar translations/.
SECTIONS: list[tuple[str, str, list[str]]] = [
    (
        "general",
        "General",
        [
            "default_dashboard",
            "refresh_interval_minutes",
            "bar_display_mode",
            "show_label",
            "panel_mode",
        ],
    ),
    (
        "panels",
        "Paneles",
        [
            "show_board",
            "show_overview",
            "show_notifications",
            "show_activity",
            "show_following",
            "show_repositories",
        ],
    ),
    (
        "notifications",
        "Notificaciones",
        [
            "notification_refresh_interval_seconds",
            "notification_refresh_on_open",
            "notification_mark_read_on_open",
            "notification_history_days",
            "notification_default_filter",
            "notification_unread_dot",
            "notification_unread_border",
            "notification_read_opacity",
        ],
    ),
    (
        "activity",
        "Actividad",
        [
            "activity_history_days",
            "pr_default_filter",
            "issue_default_filter",
            "activity_show_status_badges",
            "activity_show_type_icons",
            "activity_repository_emphasis",
        ],
    ),
    (
        "feed",
        "Feed",
        [
            "following_card_max_height",
            "following_events_per_user",
            "following_include_prereleases",
            "following_hide_bots",
            "following_show_stars",
            "following_show_pushes",
            "following_show_issues",
            "following_show_pull_requests",
            "following_show_releases",
            "following_show_forks",
            "following_show_other",
            "following_ignored_users",
            "following_ignored_repositories",
            "following_history_days",
            "following_event_spacing",
            "following_content_lines",
            "starred_repository_limit",
        ],
    ),
    (
        "appearance",
        "Apariencia",
        [
            "appearance_font_scale",
            "appearance_card_radius",
            "appearance_card_spacing",
            "appearance_card_border",
            "appearance_card_background",
            "appearance_hover_effect",
            "appearance_secondary_text",
            "appearance_time_format",
            "appearance_avatar_size",
            "appearance_avatar_shape",
            "appearance_icon_style",
            "appearance_show_empty_illustration",
        ],
    ),
    (
        "heatmap",
        "Mapa de calor",
        [
            "heatmap_cell_size",
            "heatmap_cell_gap",
            "heatmap_cell_radius",
            "heatmap_levels",
            "heatmap_show_months",
            "heatmap_show_weekdays",
            "heatmap_show_total",
            "heatmap_show_legend",
            "heatmap_empty_style",
            "heatmap_color_mode",
            "heatmap_custom_level_0",
            "heatmap_custom_level_1",
            "heatmap_custom_level_2",
            "heatmap_custom_level_3",
            "heatmap_custom_level_4",
        ],
    ),
    (
        "repositories",
        "Repositorios",
        [
            "repositories_layout",
            "repositories_show_language",
            "repositories_show_stats",
        ],
    ),
    (
        "overview",
        "Overview",
        [
            "overview_stats_layout",
        ],
    ),
    (
        "board",
        "Tablero",
        [
            "board_source",
            "board_repo",
            "board_project_owner",
            "board_project_number",
            "board_status_field",
            "board_cards_per_column",
            "board_show_labels",
            "board_show_assignees",
            "board_show_counts",
            "board_stale_days",
        ],
    ),
    (
        "advanced",
        "Avanzado",
        [
            "open_links",
            "create_default_labels",
            "glyph",
            "animations",
            "density",
        ],
    ),
]


def lua_string(value: str) -> str:
    escaped = value.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


def lua_value(value: object) -> str:
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, str):
        return lua_string(value)
    if isinstance(value, (int, float)):
        return str(value)
    if isinstance(value, list):
        if not value:
            return "{}"
        return "{ " + ", ".join(lua_value(item) for item in value) + " }"
    raise TypeError(f"default no soportado: {value!r}")


def build() -> str:
    with MANIFEST.open("rb") as handle:
        manifest = tomllib.load(handle)
    settings = manifest["setting"]
    by_key = {item["key"]: item for item in settings}

    section_of: dict[str, str] = {}
    for slug, _label, keys in SECTIONS:
        for key in keys:
            if key not in by_key:
                raise SystemExit(f"sección {slug}: la clave {key} no existe en el manifiesto")
            if key in section_of:
                raise SystemExit(f"la clave {key} está en dos secciones")
            section_of[key] = slug

    missing = [key for key in by_key if key not in section_of]
    if missing:
        raise SystemExit(f"claves del manifiesto sin sección: {', '.join(sorted(missing))}")

    out: list[str] = []
    out.append("--!nonstrict")
    out.append("-- Esquema de los 88 ajustes de b3l0w/kanban: sección, tipo, default,")
    out.append("-- opciones y visibilidad. Es la fuente única para el panel de ajustes")
    out.append("-- (fase 5b): el panel NO vuelve a escribir defaults ni opciones.")
    out.append("--")
    out.append("-- GENERADO por tools/gen_settings_schema.py desde plugin.toml.")
    out.append("-- No editar a mano: `python3 tools/gen_settings_schema.py` lo reescribe y")
    out.append("-- `tests/settings_check.sh` falla si el esquema y el manifiesto se")
    out.append("-- desincronizan.")
    out.append("")
    out.append("local M = {}")
    out.append("")
    out.append("-- ── secciones ────────────────────────────────────────────────────────")
    out.append("")
    out.append("M.sections = {")
    for slug, label, _keys in SECTIONS:
        out.append("\t{ id = " + lua_string(slug) + ", label_key = " + lua_string(f"settings.section.{slug}") + ", title = " + lua_string(label) + " },")
    out.append("}")
    out.append("")
    out.append("-- ── ajustes ──────────────────────────────────────────────────────────")
    out.append("")
    out.append("M.items = {")
    for item in settings:
        key = item["key"]
        out.append("\t{")
        out.append("\t\tkey = " + lua_string(key) + ",")
        out.append("\t\tsection = " + lua_string(section_of[key]) + ",")
        out.append("\t\ttype = " + lua_string(item["type"]) + ",")
        out.append("\t\tdefault = " + lua_value(item.get("default")) + ",")
        out.append("\t\tlabel_key = " + lua_string(item["label_key"]) + ",")
        if item.get("description_key"):
            out.append("\t\tdescription_key = " + lua_string(item["description_key"]) + ",")
        if item.get("options"):
            out.append("\t\toptions = {")
            for option in item["options"]:
                out.append(
                    "\t\t\t{ value = "
                    + lua_value(option["value"])
                    + ", label_key = "
                    + lua_string(option["label_key"])
                    + " },"
                )
            out.append("\t\t},")
        if item.get("min") is not None:
            out.append("\t\tmin = " + lua_value(item["min"]) + ",")
        if item.get("max") is not None:
            out.append("\t\tmax = " + lua_value(item["max"]) + ",")
        if item.get("step") is not None:
            out.append("\t\tstep = " + lua_value(item["step"]) + ",")
        visible = item.get("visible_when")
        if visible:
            values = ", ".join(lua_value(value) for value in visible["values"])
            out.append("\t\tvisible_when = { key = " + lua_string(visible["key"]) + ", values = { " + values + " } },")
        out.append("\t},")
    out.append("}")
    out.append("")
    out.append("-- ── helpers ──────────────────────────────────────────────────────────")
    out.append("")
    out.append("local BY_KEY = {}")
    out.append("for _, item in ipairs(M.items) do")
    out.append("\tBY_KEY[item.key] = item")
    out.append("end")
    out.append("")
    out.append("function M.get(key: string): any")
    out.append("\treturn BY_KEY[key]")
    out.append("end")
    out.append("")
    out.append("function M.bySection(section: string): { any }")
    out.append("\tlocal out = {}")
    out.append("\tfor _, item in ipairs(M.items) do")
    out.append("\t\tif item.section == section then")
    out.append("\t\t\tout[#out + 1] = item")
    out.append("\t\tend")
    out.append("\tend")
    out.append("\treturn out")
    out.append("end")
    out.append("")
    out.append("-- Valida y normaliza un valor contra el esquema del ajuste.")
    out.append("-- Devuelve (ok, valor, error).")
    out.append("function M.validate(key: string, value: any): (boolean, any, string?)")
    out.append("\tlocal item = BY_KEY[key]")
    out.append("\tif item == nil then")
    out.append("\t\treturn false, nil, \"ajuste desconocido: \" .. key")
    out.append("\tend")
    out.append("\tlocal kind = item.type")
    out.append("\tif kind == \"bool\" then")
    out.append("\t\tif type(value) == \"boolean\" then")
    out.append("\t\t\treturn true, value")
    out.append("\t\tend")
    out.append("\t\tif value == \"true\" then")
    out.append("\t\t\treturn true, true")
    out.append("\t\tend")
    out.append("\t\tif value == \"false\" then")
    out.append("\t\t\treturn true, false")
    out.append("\t\tend")
    out.append("\t\treturn false, nil, key .. \": se esperaba un booleano\"")
    out.append("\tend")
    out.append("\tif kind == \"int\" then")
    out.append("\t\tlocal number = tonumber(value)")
    out.append("\t\tif number == nil then")
    out.append("\t\t\treturn false, nil, key .. \": se esperaba un número\"")
    out.append("\t\tend")
    out.append("\t\tif number ~= math.floor(number) then")
    out.append("\t\t\treturn false, nil, key .. \": se esperaba un entero\"")
    out.append("\t\tend")
    out.append("\t\tif item.min ~= nil and number < item.min then")
    out.append("\t\t\treturn false, nil, key .. \": el mínimo es \" .. tostring(item.min)")
    out.append("\t\tend")
    out.append("\t\tif item.max ~= nil and number > item.max then")
    out.append("\t\t\treturn false, nil, key .. \": el máximo es \" .. tostring(item.max)")
    out.append("\t\tend")
    out.append("\t\treturn true, number")
    out.append("\tend")
    out.append("\tif kind == \"select\" then")
    out.append("\t\tlocal text = tostring(value)")
    out.append("\t\tfor _, option in ipairs(item.options or {}) do")
    out.append("\t\t\tif tostring(option.value) == text then")
    out.append("\t\t\t\treturn true, text")
    out.append("\t\t\tend")
    out.append("\t\tend")
    out.append("\t\treturn false, nil, key .. \": valor fuera de las opciones\"")
    out.append("\tend")
    out.append("\tif kind == \"string\" or kind == \"glyph\" then")
    out.append("\t\tif type(value) == \"string\" then")
    out.append("\t\t\treturn true, value")
    out.append("\t\tend")
    out.append("\t\treturn false, nil, key .. \": se esperaba un texto\"")
    out.append("\tend")
    out.append("\tif kind == \"string_list\" then")
    out.append("\t\tif type(value) ~= \"table\" then")
    out.append("\t\t\treturn false, nil, key .. \": se esperaba una lista\"")
    out.append("\t\tend")
    out.append("\t\tlocal list = {}")
    out.append("\t\tfor _, entry in ipairs(value) do")
    out.append("\t\t\tif type(entry) ~= \"string\" then")
    out.append("\t\t\t\treturn false, nil, key .. \": la lista lleva textos\"")
    out.append("\t\t\tend")
    out.append("\t\t\tlist[#list + 1] = entry")
    out.append("\t\tend")
    out.append("\t\treturn true, list")
    out.append("\tend")
    out.append("\treturn false, nil, key .. \": tipo desconocido\"")
    out.append("end")
    out.append("")
    out.append("return M")
    out.append("")
    return "\n".join(out)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="sólo verifica que el archivo esté al día")
    args = parser.parse_args()

    content = build()
    if args.check:
        current = TARGET.read_text() if TARGET.exists() else ""
        if current != content:
            print("settings_schema.luau está desfasado: corré tools/gen_settings_schema.py")
            return 1
        print("settings_schema.luau al día")
        return 0

    TARGET.write_text(content)
    print(f"escrito {TARGET.relative_to(ROOT)} ({content.count(chr(10))} líneas)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
