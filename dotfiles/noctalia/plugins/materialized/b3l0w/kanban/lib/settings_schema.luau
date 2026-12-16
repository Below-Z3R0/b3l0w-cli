--!nonstrict
-- Esquema de los 88 ajustes de b3l0w/kanban: sección, tipo, default,
-- opciones y visibilidad. Es la fuente única para el panel de ajustes
-- (fase 5b): el panel NO vuelve a escribir defaults ni opciones.
--
-- GENERADO por tools/gen_settings_schema.py desde plugin.toml.
-- No editar a mano: `python3 tools/gen_settings_schema.py` lo reescribe y
-- `tests/settings_check.sh` falla si el esquema y el manifiesto se
-- desincronizan.

local M = {}

-- ── secciones ────────────────────────────────────────────────────────

M.sections = {
	{ id = "general", label_key = "settings.section.general", title = "General" },
	{ id = "panels", label_key = "settings.section.panels", title = "Paneles" },
	{ id = "notifications", label_key = "settings.section.notifications", title = "Notificaciones" },
	{ id = "activity", label_key = "settings.section.activity", title = "Actividad" },
	{ id = "feed", label_key = "settings.section.feed", title = "Feed" },
	{ id = "appearance", label_key = "settings.section.appearance", title = "Apariencia" },
	{ id = "heatmap", label_key = "settings.section.heatmap", title = "Mapa de calor" },
	{ id = "repositories", label_key = "settings.section.repositories", title = "Repositorios" },
	{ id = "overview", label_key = "settings.section.overview", title = "Overview" },
	{ id = "board", label_key = "settings.section.board", title = "Tablero" },
	{ id = "advanced", label_key = "settings.section.advanced", title = "Avanzado" },
}

-- ── ajustes ──────────────────────────────────────────────────────────

M.items = {
	{
		key = "refresh_interval_minutes",
		section = "general",
		type = "select",
		default = "15",
		label_key = "settings.refresh_interval_minutes.label",
		description_key = "settings.refresh_interval_minutes.desc",
		options = {
			{ value = "5", label_key = "settings.refresh_interval_minutes.5" },
			{ value = "15", label_key = "settings.refresh_interval_minutes.15" },
			{ value = "30", label_key = "settings.refresh_interval_minutes.30" },
		},
	},
	{
		key = "default_dashboard",
		section = "general",
		type = "select",
		default = "board",
		label_key = "settings.default_dashboard.label",
		description_key = "settings.default_dashboard.desc",
		options = {
			{ value = "board", label_key = "settings.default_dashboard.board" },
			{ value = "overview", label_key = "settings.default_dashboard.overview" },
			{ value = "notifications", label_key = "settings.default_dashboard.notifications" },
			{ value = "activity", label_key = "settings.default_dashboard.activity" },
			{ value = "following", label_key = "settings.default_dashboard.following" },
			{ value = "repositories", label_key = "settings.default_dashboard.repositories" },
		},
	},
	{
		key = "bar_display_mode",
		section = "general",
		type = "select",
		default = "both",
		label_key = "settings.bar_display_mode.label",
		description_key = "settings.bar_display_mode.desc",
		options = {
			{ value = "icon", label_key = "settings.bar_display_mode.icon" },
			{ value = "count", label_key = "settings.bar_display_mode.count" },
			{ value = "both", label_key = "settings.bar_display_mode.both" },
		},
	},
	{
		key = "show_overview",
		section = "panels",
		type = "bool",
		default = true,
		label_key = "settings.show_overview.label",
		description_key = "settings.show_overview.desc",
	},
	{
		key = "show_notifications",
		section = "panels",
		type = "bool",
		default = true,
		label_key = "settings.show_notifications.label",
		description_key = "settings.show_notifications.desc",
	},
	{
		key = "notification_refresh_interval_seconds",
		section = "notifications",
		type = "select",
		default = "120",
		label_key = "settings.notification_refresh_interval_seconds.label",
		description_key = "settings.notification_refresh_interval_seconds.desc",
		options = {
			{ value = "60", label_key = "settings.notification_refresh_interval_seconds.60" },
			{ value = "120", label_key = "settings.notification_refresh_interval_seconds.120" },
			{ value = "300", label_key = "settings.notification_refresh_interval_seconds.300" },
		},
		visible_when = { key = "show_notifications", values = { "true" } },
	},
	{
		key = "notification_refresh_on_open",
		section = "notifications",
		type = "bool",
		default = true,
		label_key = "settings.notification_refresh_on_open.label",
		description_key = "settings.notification_refresh_on_open.desc",
		visible_when = { key = "show_notifications", values = { "true" } },
	},
	{
		key = "notification_mark_read_on_open",
		section = "notifications",
		type = "bool",
		default = false,
		label_key = "settings.notification_mark_read_on_open.label",
		description_key = "settings.notification_mark_read_on_open.desc",
		visible_when = { key = "show_notifications", values = { "true" } },
	},
	{
		key = "notification_history_days",
		section = "notifications",
		type = "int",
		default = 30,
		label_key = "settings.notification_history_days.label",
		description_key = "settings.notification_history_days.desc",
		min = 1,
		max = 365,
		step = 1,
		visible_when = { key = "show_notifications", values = { "true" } },
	},
	{
		key = "notification_default_filter",
		section = "notifications",
		type = "select",
		default = "unread",
		label_key = "settings.notification_default_filter.label",
		description_key = "settings.notification_default_filter.desc",
		options = {
			{ value = "all", label_key = "settings.notification_default_filter.all" },
			{ value = "unread", label_key = "settings.notification_default_filter.unread" },
			{ value = "read", label_key = "settings.notification_default_filter.read" },
		},
		visible_when = { key = "show_notifications", values = { "true" } },
	},
	{
		key = "show_activity",
		section = "panels",
		type = "bool",
		default = true,
		label_key = "settings.show_activity.label",
		description_key = "settings.show_activity.desc",
	},
	{
		key = "activity_history_days",
		section = "activity",
		type = "int",
		default = 30,
		label_key = "settings.activity_history_days.label",
		description_key = "settings.activity_history_days.desc",
		min = 1,
		max = 365,
		step = 1,
		visible_when = { key = "show_activity", values = { "true" } },
	},
	{
		key = "pr_default_filter",
		section = "activity",
		type = "select",
		default = "all",
		label_key = "settings.pr_default_filter.label",
		description_key = "settings.pr_default_filter.desc",
		options = {
			{ value = "all", label_key = "settings.pr_default_filter.all" },
			{ value = "created", label_key = "settings.pr_default_filter.created" },
			{ value = "review", label_key = "settings.pr_default_filter.review" },
		},
		visible_when = { key = "show_activity", values = { "true" } },
	},
	{
		key = "issue_default_filter",
		section = "activity",
		type = "select",
		default = "all",
		label_key = "settings.issue_default_filter.label",
		description_key = "settings.issue_default_filter.desc",
		options = {
			{ value = "all", label_key = "settings.issue_default_filter.all" },
			{ value = "created", label_key = "settings.issue_default_filter.created" },
			{ value = "assigned", label_key = "settings.issue_default_filter.assigned" },
		},
		visible_when = { key = "show_activity", values = { "true" } },
	},
	{
		key = "show_following",
		section = "panels",
		type = "bool",
		default = true,
		label_key = "settings.show_following.label",
		description_key = "settings.show_following.desc",
	},
	{
		key = "following_card_max_height",
		section = "feed",
		type = "int",
		default = 260,
		label_key = "settings.following_card_max_height.label",
		description_key = "settings.following_card_max_height.desc",
		min = 140,
		max = 500,
		step = 20,
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "following_events_per_user",
		section = "feed",
		type = "int",
		default = 30,
		label_key = "settings.following_events_per_user.label",
		description_key = "settings.following_events_per_user.desc",
		min = 1,
		max = 30,
		step = 1,
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "starred_repository_limit",
		section = "feed",
		type = "int",
		default = 100,
		label_key = "settings.starred_repository_limit.label",
		description_key = "settings.starred_repository_limit.desc",
		min = 10,
		max = 100,
		step = 10,
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "following_include_prereleases",
		section = "feed",
		type = "bool",
		default = true,
		label_key = "settings.following_include_prereleases.label",
		description_key = "settings.following_include_prereleases.desc",
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "following_hide_bots",
		section = "feed",
		type = "bool",
		default = false,
		label_key = "settings.following_hide_bots.label",
		description_key = "settings.following_hide_bots.desc",
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "following_show_stars",
		section = "feed",
		type = "bool",
		default = true,
		label_key = "settings.following_show_stars.label",
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "following_show_pushes",
		section = "feed",
		type = "bool",
		default = true,
		label_key = "settings.following_show_pushes.label",
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "following_show_issues",
		section = "feed",
		type = "bool",
		default = true,
		label_key = "settings.following_show_issues.label",
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "following_show_pull_requests",
		section = "feed",
		type = "bool",
		default = true,
		label_key = "settings.following_show_pull_requests.label",
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "following_show_releases",
		section = "feed",
		type = "bool",
		default = true,
		label_key = "settings.following_show_releases.label",
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "following_show_forks",
		section = "feed",
		type = "bool",
		default = true,
		label_key = "settings.following_show_forks.label",
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "following_show_other",
		section = "feed",
		type = "bool",
		default = true,
		label_key = "settings.following_show_other.label",
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "following_ignored_users",
		section = "feed",
		type = "string_list",
		default = {},
		label_key = "settings.following_ignored_users.label",
		description_key = "settings.following_ignored_users.desc",
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "following_ignored_repositories",
		section = "feed",
		type = "string_list",
		default = {},
		label_key = "settings.following_ignored_repositories.label",
		description_key = "settings.following_ignored_repositories.desc",
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "following_history_days",
		section = "feed",
		type = "int",
		default = 30,
		label_key = "settings.following_history_days.label",
		description_key = "settings.following_history_days.desc",
		min = 1,
		max = 365,
		step = 1,
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "show_repositories",
		section = "panels",
		type = "bool",
		default = true,
		label_key = "settings.show_repositories.label",
		description_key = "settings.show_repositories.desc",
	},
	{
		key = "appearance_font_scale",
		section = "appearance",
		type = "int",
		default = 100,
		label_key = "settings.appearance_font_scale.label",
		description_key = "settings.appearance_font_scale.desc",
		min = 80,
		max = 130,
		step = 5,
	},
	{
		key = "appearance_card_radius",
		section = "appearance",
		type = "int",
		default = 9,
		label_key = "settings.appearance_card_radius.label",
		description_key = "settings.appearance_card_radius.desc",
		min = 0,
		max = 24,
		step = 1,
	},
	{
		key = "appearance_card_spacing",
		section = "appearance",
		type = "int",
		default = 8,
		label_key = "settings.appearance_card_spacing.label",
		description_key = "settings.appearance_card_spacing.desc",
		min = 4,
		max = 20,
		step = 1,
	},
	{
		key = "appearance_card_border",
		section = "appearance",
		type = "select",
		default = "subtle",
		label_key = "settings.appearance_card_border.label",
		description_key = "settings.appearance_card_border.desc",
		options = {
			{ value = "none", label_key = "settings.appearance_card_border.none" },
			{ value = "subtle", label_key = "settings.appearance_card_border.subtle" },
			{ value = "accent", label_key = "settings.appearance_card_border.accent" },
		},
	},
	{
		key = "appearance_card_background",
		section = "appearance",
		type = "select",
		default = "tinted",
		label_key = "settings.appearance_card_background.label",
		description_key = "settings.appearance_card_background.desc",
		options = {
			{ value = "transparent", label_key = "settings.appearance_card_background.transparent" },
			{ value = "tinted", label_key = "settings.appearance_card_background.tinted" },
			{ value = "solid", label_key = "settings.appearance_card_background.solid" },
		},
	},
	{
		key = "appearance_hover_effect",
		section = "appearance",
		type = "select",
		default = "background",
		label_key = "settings.appearance_hover_effect.label",
		description_key = "settings.appearance_hover_effect.desc",
		options = {
			{ value = "none", label_key = "settings.appearance_hover_effect.none" },
			{ value = "background", label_key = "settings.appearance_hover_effect.background" },
			{ value = "border", label_key = "settings.appearance_hover_effect.border" },
		},
	},
	{
		key = "appearance_secondary_text",
		section = "appearance",
		type = "select",
		default = "truncate",
		label_key = "settings.appearance_secondary_text.label",
		description_key = "settings.appearance_secondary_text.desc",
		options = {
			{ value = "full", label_key = "settings.appearance_secondary_text.full" },
			{ value = "truncate", label_key = "settings.appearance_secondary_text.truncate" },
			{ value = "hidden", label_key = "settings.appearance_secondary_text.hidden" },
		},
	},
	{
		key = "appearance_time_format",
		section = "appearance",
		type = "select",
		default = "relative",
		label_key = "settings.appearance_time_format.label",
		description_key = "settings.appearance_time_format.desc",
		options = {
			{ value = "relative", label_key = "settings.appearance_time_format.relative" },
			{ value = "local", label_key = "settings.appearance_time_format.local" },
			{ value = "iso", label_key = "settings.appearance_time_format.iso" },
		},
	},
	{
		key = "appearance_avatar_size",
		section = "appearance",
		type = "select",
		default = "medium",
		label_key = "settings.appearance_avatar_size.label",
		description_key = "settings.appearance_avatar_size.desc",
		options = {
			{ value = "small", label_key = "settings.appearance_avatar_size.small" },
			{ value = "medium", label_key = "settings.appearance_avatar_size.medium" },
			{ value = "large", label_key = "settings.appearance_avatar_size.large" },
		},
	},
	{
		key = "appearance_avatar_shape",
		section = "appearance",
		type = "select",
		default = "circle",
		label_key = "settings.appearance_avatar_shape.label",
		description_key = "settings.appearance_avatar_shape.desc",
		options = {
			{ value = "circle", label_key = "settings.appearance_avatar_shape.circle" },
			{ value = "rounded", label_key = "settings.appearance_avatar_shape.rounded" },
		},
	},
	{
		key = "appearance_icon_style",
		section = "appearance",
		type = "select",
		default = "theme",
		label_key = "settings.appearance_icon_style.label",
		description_key = "settings.appearance_icon_style.desc",
		options = {
			{ value = "color", label_key = "settings.appearance_icon_style.color" },
			{ value = "theme", label_key = "settings.appearance_icon_style.theme" },
			{ value = "muted", label_key = "settings.appearance_icon_style.muted" },
		},
	},
	{
		key = "appearance_show_empty_illustration",
		section = "appearance",
		type = "bool",
		default = true,
		label_key = "settings.appearance_show_empty_illustration.label",
		description_key = "settings.appearance_show_empty_illustration.desc",
	},
	{
		key = "heatmap_cell_size",
		section = "heatmap",
		type = "int",
		default = 13,
		label_key = "settings.heatmap_cell_size.label",
		description_key = "settings.heatmap_cell_size.desc",
		min = 8,
		max = 16,
		step = 1,
		visible_when = { key = "show_overview", values = { "true" } },
	},
	{
		key = "heatmap_cell_gap",
		section = "heatmap",
		type = "int",
		default = 1,
		label_key = "settings.heatmap_cell_gap.label",
		description_key = "settings.heatmap_cell_gap.desc",
		min = 1,
		max = 4,
		step = 1,
		visible_when = { key = "show_overview", values = { "true" } },
	},
	{
		key = "heatmap_cell_radius",
		section = "heatmap",
		type = "int",
		default = 2,
		label_key = "settings.heatmap_cell_radius.label",
		description_key = "settings.heatmap_cell_radius.desc",
		min = 0,
		max = 4,
		step = 1,
		visible_when = { key = "show_overview", values = { "true" } },
	},
	{
		key = "heatmap_levels",
		section = "heatmap",
		type = "select",
		default = "5",
		label_key = "settings.heatmap_levels.label",
		description_key = "settings.heatmap_levels.desc",
		options = {
			{ value = "4", label_key = "settings.heatmap_levels.4" },
			{ value = "5", label_key = "settings.heatmap_levels.5" },
		},
		visible_when = { key = "show_overview", values = { "true" } },
	},
	{
		key = "heatmap_show_months",
		section = "heatmap",
		type = "bool",
		default = true,
		label_key = "settings.heatmap_show_months.label",
		visible_when = { key = "show_overview", values = { "true" } },
	},
	{
		key = "heatmap_show_weekdays",
		section = "heatmap",
		type = "bool",
		default = true,
		label_key = "settings.heatmap_show_weekdays.label",
		visible_when = { key = "show_overview", values = { "true" } },
	},
	{
		key = "heatmap_show_total",
		section = "heatmap",
		type = "bool",
		default = true,
		label_key = "settings.heatmap_show_total.label",
		visible_when = { key = "show_overview", values = { "true" } },
	},
	{
		key = "heatmap_show_legend",
		section = "heatmap",
		type = "bool",
		default = true,
		label_key = "settings.heatmap_show_legend.label",
		visible_when = { key = "show_overview", values = { "true" } },
	},
	{
		key = "heatmap_empty_style",
		section = "heatmap",
		type = "select",
		default = "background",
		label_key = "settings.heatmap_empty_style.label",
		description_key = "settings.heatmap_empty_style.desc",
		options = {
			{ value = "background", label_key = "settings.heatmap_empty_style.background" },
			{ value = "outline", label_key = "settings.heatmap_empty_style.outline" },
		},
		visible_when = { key = "show_overview", values = { "true" } },
	},
	{
		key = "heatmap_color_mode",
		section = "heatmap",
		type = "select",
		default = "noctalia",
		label_key = "settings.heatmap_color_mode.label",
		description_key = "settings.heatmap_color_mode.desc",
		options = {
			{ value = "noctalia", label_key = "settings.heatmap_color_mode.noctalia" },
			{ value = "github", label_key = "settings.heatmap_color_mode.github" },
			{ value = "custom", label_key = "settings.heatmap_color_mode.custom" },
		},
		visible_when = { key = "show_overview", values = { "true" } },
	},
	{
		key = "heatmap_custom_level_0",
		section = "heatmap",
		type = "string",
		default = "",
		label_key = "settings.heatmap_custom_level_0.label",
		description_key = "settings.heatmap_custom_level_0.desc",
		visible_when = { key = "heatmap_color_mode", values = { "custom" } },
	},
	{
		key = "heatmap_custom_level_1",
		section = "heatmap",
		type = "string",
		default = "",
		label_key = "settings.heatmap_custom_level_1.label",
		description_key = "settings.heatmap_custom_level_1.desc",
		visible_when = { key = "heatmap_color_mode", values = { "custom" } },
	},
	{
		key = "heatmap_custom_level_2",
		section = "heatmap",
		type = "string",
		default = "",
		label_key = "settings.heatmap_custom_level_2.label",
		description_key = "settings.heatmap_custom_level_2.desc",
		visible_when = { key = "heatmap_color_mode", values = { "custom" } },
	},
	{
		key = "heatmap_custom_level_3",
		section = "heatmap",
		type = "string",
		default = "",
		label_key = "settings.heatmap_custom_level_3.label",
		description_key = "settings.heatmap_custom_level_3.desc",
		visible_when = { key = "heatmap_color_mode", values = { "custom" } },
	},
	{
		key = "heatmap_custom_level_4",
		section = "heatmap",
		type = "string",
		default = "",
		label_key = "settings.heatmap_custom_level_4.label",
		description_key = "settings.heatmap_custom_level_4.desc",
		visible_when = { key = "heatmap_color_mode", values = { "custom" } },
	},
	{
		key = "notification_unread_dot",
		section = "notifications",
		type = "bool",
		default = true,
		label_key = "settings.notification_unread_dot.label",
		visible_when = { key = "show_notifications", values = { "true" } },
	},
	{
		key = "notification_unread_border",
		section = "notifications",
		type = "bool",
		default = true,
		label_key = "settings.notification_unread_border.label",
		visible_when = { key = "show_notifications", values = { "true" } },
	},
	{
		key = "notification_read_opacity",
		section = "notifications",
		type = "int",
		default = 100,
		label_key = "settings.notification_read_opacity.label",
		description_key = "settings.notification_read_opacity.desc",
		min = 40,
		max = 100,
		step = 5,
		visible_when = { key = "show_notifications", values = { "true" } },
	},
	{
		key = "activity_show_status_badges",
		section = "activity",
		type = "bool",
		default = true,
		label_key = "settings.activity_show_status_badges.label",
		visible_when = { key = "show_activity", values = { "true" } },
	},
	{
		key = "activity_show_type_icons",
		section = "activity",
		type = "bool",
		default = true,
		label_key = "settings.activity_show_type_icons.label",
		visible_when = { key = "show_activity", values = { "true" } },
	},
	{
		key = "activity_repository_emphasis",
		section = "activity",
		type = "bool",
		default = true,
		label_key = "settings.activity_repository_emphasis.label",
		visible_when = { key = "show_activity", values = { "true" } },
	},
	{
		key = "following_event_spacing",
		section = "feed",
		type = "int",
		default = 5,
		label_key = "settings.following_event_spacing.label",
		min = 2,
		max = 12,
		step = 1,
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "following_content_lines",
		section = "feed",
		type = "int",
		default = 2,
		label_key = "settings.following_content_lines.label",
		min = 1,
		max = 5,
		step = 1,
		visible_when = { key = "show_following", values = { "true" } },
	},
	{
		key = "repositories_layout",
		section = "repositories",
		type = "select",
		default = "list",
		label_key = "settings.repositories_layout.label",
		description_key = "settings.repositories_layout.desc",
		options = {
			{ value = "list", label_key = "settings.repositories_layout.list" },
			{ value = "grid", label_key = "settings.repositories_layout.grid" },
		},
		visible_when = { key = "show_repositories", values = { "true" } },
	},
	{
		key = "repositories_show_language",
		section = "repositories",
		type = "bool",
		default = true,
		label_key = "settings.repositories_show_language.label",
		visible_when = { key = "show_repositories", values = { "true" } },
	},
	{
		key = "repositories_show_stats",
		section = "repositories",
		type = "bool",
		default = true,
		label_key = "settings.repositories_show_stats.label",
		visible_when = { key = "show_repositories", values = { "true" } },
	},
	{
		key = "overview_stats_layout",
		section = "overview",
		type = "select",
		default = "columns4",
		label_key = "settings.overview_stats_layout.label",
		options = {
			{ value = "columns4", label_key = "settings.overview_stats_layout.columns4" },
			{ value = "grid", label_key = "settings.overview_stats_layout.grid" },
			{ value = "compact", label_key = "settings.overview_stats_layout.compact" },
		},
		visible_when = { key = "show_overview", values = { "true" } },
	},
	{
		key = "show_board",
		section = "panels",
		type = "bool",
		default = true,
		label_key = "settings.show_board.label",
		description_key = "settings.show_board.desc",
	},
	{
		key = "board_source",
		section = "board",
		type = "select",
		default = "issues",
		label_key = "settings.board_source.label",
		description_key = "settings.board_source.desc",
		options = {
			{ value = "project", label_key = "settings.board_source.project" },
			{ value = "issues", label_key = "settings.board_source.issues" },
		},
	},
	{
		key = "board_repo",
		section = "board",
		type = "string",
		default = "",
		label_key = "settings.board_repo.label",
		description_key = "settings.board_repo.desc",
	},
	{
		key = "board_project_owner",
		section = "board",
		type = "string",
		default = "",
		label_key = "settings.board_project_owner.label",
		description_key = "settings.board_project_owner.desc",
	},
	{
		key = "board_project_number",
		section = "board",
		type = "int",
		default = 0,
		label_key = "settings.board_project_number.label",
		description_key = "settings.board_project_number.desc",
		min = 0,
		max = 999,
		step = 1,
	},
	{
		key = "board_status_field",
		section = "board",
		type = "string",
		default = "Status",
		label_key = "settings.board_status_field.label",
		description_key = "settings.board_status_field.desc",
	},
	{
		key = "board_cards_per_column",
		section = "board",
		type = "int",
		default = 25,
		label_key = "settings.board_cards_per_column.label",
		description_key = "settings.board_cards_per_column.desc",
		min = 5,
		max = 100,
		step = 5,
	},
	{
		key = "board_show_labels",
		section = "board",
		type = "bool",
		default = true,
		label_key = "settings.board_show_labels.label",
		description_key = "settings.board_show_labels.desc",
	},
	{
		key = "board_show_assignees",
		section = "board",
		type = "bool",
		default = true,
		label_key = "settings.board_show_assignees.label",
		description_key = "settings.board_show_assignees.desc",
	},
	{
		key = "board_show_counts",
		section = "board",
		type = "bool",
		default = true,
		label_key = "settings.board_show_counts.label",
		description_key = "settings.board_show_counts.desc",
	},
	{
		key = "board_stale_days",
		section = "board",
		type = "int",
		default = 7,
		label_key = "settings.board_stale_days.label",
		description_key = "settings.board_stale_days.desc",
		min = 1,
		max = 90,
		step = 1,
	},
	{
		key = "create_default_labels",
		section = "advanced",
		type = "string",
		default = "",
		label_key = "settings.create_default_labels.label",
		description_key = "settings.create_default_labels.desc",
	},
	{
		key = "open_links",
		section = "advanced",
		type = "bool",
		default = true,
		label_key = "settings.open_links.label",
		description_key = "settings.open_links.desc",
	},
	{
		key = "show_label",
		section = "general",
		type = "bool",
		default = false,
		label_key = "settings.show_label.label",
		description_key = "settings.show_label.desc",
	},
	{
		key = "panel_mode",
		section = "general",
		type = "select",
		default = "compact",
		label_key = "settings.panel_mode.label",
		description_key = "settings.panel_mode.desc",
		options = {
			{ value = "compact", label_key = "settings.panel_mode.compact" },
			{ value = "float", label_key = "settings.panel_mode.float" },
		},
	},
	{
		key = "glyph",
		section = "advanced",
		type = "glyph",
		default = "brand-github",
		label_key = "settings.glyph.label",
		description_key = "settings.glyph.desc",
	},
	{
		key = "animations",
		section = "advanced",
		type = "bool",
		default = true,
		label_key = "settings.animations.label",
		description_key = "settings.animations.desc",
	},
	{
		key = "density",
		section = "advanced",
		type = "select",
		default = "cozy",
		label_key = "settings.density.label",
		description_key = "settings.density.desc",
		options = {
			{ value = "compact", label_key = "settings.density.compact" },
			{ value = "cozy", label_key = "settings.density.cozy" },
			{ value = "comfortable", label_key = "settings.density.comfortable" },
		},
	},
}

-- ── helpers ──────────────────────────────────────────────────────────

local BY_KEY = {}
for _, item in ipairs(M.items) do
	BY_KEY[item.key] = item
end

function M.get(key: string): any
	return BY_KEY[key]
end

function M.bySection(section: string): { any }
	local out = {}
	for _, item in ipairs(M.items) do
		if item.section == section then
			out[#out + 1] = item
		end
	end
	return out
end

-- Valida y normaliza un valor contra el esquema del ajuste.
-- Devuelve (ok, valor, error).
function M.validate(key: string, value: any): (boolean, any, string?)
	local item = BY_KEY[key]
	if item == nil then
		return false, nil, "ajuste desconocido: " .. key
	end
	local kind = item.type
	if kind == "bool" then
		if type(value) == "boolean" then
			return true, value
		end
		if value == "true" then
			return true, true
		end
		if value == "false" then
			return true, false
		end
		return false, nil, key .. ": se esperaba un booleano"
	end
	if kind == "int" then
		local number = tonumber(value)
		if number == nil then
			return false, nil, key .. ": se esperaba un número"
		end
		if number ~= math.floor(number) then
			return false, nil, key .. ": se esperaba un entero"
		end
		if item.min ~= nil and number < item.min then
			return false, nil, key .. ": el mínimo es " .. tostring(item.min)
		end
		if item.max ~= nil and number > item.max then
			return false, nil, key .. ": el máximo es " .. tostring(item.max)
		end
		return true, number
	end
	if kind == "select" then
		local text = tostring(value)
		for _, option in ipairs(item.options or {}) do
			if tostring(option.value) == text then
				return true, text
			end
		end
		return false, nil, key .. ": valor fuera de las opciones"
	end
	if kind == "string" or kind == "glyph" then
		if type(value) == "string" then
			return true, value
		end
		return false, nil, key .. ": se esperaba un texto"
	end
	if kind == "string_list" then
		if type(value) ~= "table" then
			return false, nil, key .. ": se esperaba una lista"
		end
		local list = {}
		for _, entry in ipairs(value) do
			if type(entry) ~= "string" then
				return false, nil, key .. ": la lista lleva textos"
			end
			list[#list + 1] = entry
		end
		return true, list
	end
	return false, nil, key .. ": tipo desconocido"
end

return M
