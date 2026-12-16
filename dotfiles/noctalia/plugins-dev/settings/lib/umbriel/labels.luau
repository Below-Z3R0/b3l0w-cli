--!strict
-- Nombres descriptivos (es/en) de las claves de Umbriel.
--
-- Modulo PURO: no toca `ui`, `noctalia` ni el host y no conoce el schema. La
-- clave TOML se muestra solo como detalle secundario; lo que se lee es el
-- nombre descriptivo del campo y el subgrupo padre. Los dominios salen de la
-- i18n (`umbriel.domain.<id>`): aca no se duplican.
--
-- Reglas:
--   * `M.label(path, lang)` es el nombre del campo (ultimo segmento).
--   * `M.group(path, lang)` es la ruta legible del subgrupo padre sin el
--     dominio (`animation.border` -> "Borde"); nil si la clave no tiene
--     subgrupo (`colors.accent_primary`).
--   * `M.full(path, lang)` une grupo y campo para tooltips y pruebas.
--   * Fallback: humanizar el segmento (`snake_case` -> palabras con
--     mayuscula inicial). Nunca se devuelve la clave con puntos.

local M = {}

-- Traducciones al espanol. El ingles cae a la humanizacion salvo matices
-- (unidades, siglas) que estan en `EN`.
local ES: { [string]: string } = {
	-- Dominios (solo para labels sueltos; la pagina usa i18n).
	animation = "Animación",
	appearance = "Apariencia",
	colors = "Colores",
	effects = "Efectos",
	events = "Eventos",
	general = "General",
	hot_corners = "Esquinas activas",
	input = "Entrada",
	layout = "Layout",
	overview = "Vista general",
	screencast = "Screencast",
	workspaces = "Espacios de trabajo",
	-- Animacion
	border = "Borde",
	dialogs = "Diálogos",
	dim_unfocused = "Atenuar sin foco",
	layers = "Capas",
	windows_drag = "Arrastre de ventanas",
	windows_in = "Entrada de ventanas",
	windows_minimize = "Minimizar ventanas",
	windows_move = "Mover ventanas",
	windows_opacity = "Opacidad de ventanas",
	windows_out = "Salida de ventanas",
	windows_resize = "Redimensionar ventanas",
	overview_anim = "Vista general",
	curve = "Curva",
	workspace_curve = "Curva de espacios",
	duration_ms = "Duración (ms)",
	delay_ms = "Retardo (ms)",
	hide_timeout_ms = "Ocultar tras (ms)",
	hover_raise_delay_ms = "Retardo al elevar (ms)",
	settle_after_pause_s = "Ajuste tras pausa (s)",
	effect = "Efecto",
	enabled = "Activado",
	dim = "Atenuación",
	style = "Estilo",
	-- Apariencia
	blur = "Desenfoque",
	shadow = "Sombra",
	tab_bar = "Barra de pestañas",
	title_bar = "Barra de título",
	brightness = "Brillo",
	contrast = "Contraste",
	saturation = "Saturación",
	noise = "Ruido",
	passes = "Pasadas",
	radius = "Radio",
	optimized = "Optimizado",
	client_requests = "Pedidos del cliente",
	blur_ignore_alpha = "Ignorar alfa",
	blur_optimized = "Optimizado",
	blur_popups = "Desenfocar menús",
	background_blur = "Desenfoque de fondo",
	background_render = "Render de fondo",
	background_tint = "Tinte de fondo",
	background_unfocused = "Fondo sin foco",
	backdrop = "Fondo",
	backdrop_effect = "Efecto de fondo",
	border_effect = "Efecto de borde",
	border_effect_unfocused = "Efecto de borde sin foco",
	border_color_focused = "Color de borde con foco",
	border_color_outer = "Color de borde exterior",
	border_color_unfocused = "Color de borde sin foco",
	border_width = "Ancho de borde",
	outer_border_width = "Ancho de borde exterior",
	corner_radius = "Radio de esquinas",
	opacity = "Opacidad",
	opaque_fullscreen = "Opaco en pantalla completa",
	drag_opacity = "Opacidad al arrastrar",
	title_align = "Alineación del título",
	title_format = "Formato del título",
	title_bar_background = "Fondo de la barra de título",
	title_bar_background_unfocused = "Fondo sin foco",
	title_bar_text = "Texto de la barra de título",
	title_bar_text_unfocused = "Texto sin foco",
	title_bar_height = "Alto de la barra",
	title_bar_font = "Fuente del título",
	title_bar_title_align = "Alineación del título",
	title_bar_button_background = "Fondo de botones",
	title_bar_button_corner_radius = "Radio de botones",
	title_bar_button_gap = "Separación de botones",
	title_bar_button_glyph = "Icono de botón",
	title_bar_button_glyph_size = "Tamaño de icono",
	title_bar_button_glyph_stroke = "Trazo de icono",
	title_bar_button_padding = "Relleno de botones",
	title_bar_button_position = "Posición de botones",
	title_bar_button_size = "Tamaño de botones",
	title_bar_close = "Color de cerrar",
	title_bar_close_glyph = "Icono de cerrar",
	title_bar_close_glyph_hover = "Icono de cerrar (hover)",
	title_bar_maximize = "Color de maximizar",
	title_bar_maximize_glyph = "Icono de maximizar",
	title_bar_maximize_glyph_hover = "Icono de maximizar (hover)",
	title_bar_minimize = "Color de minimizar",
	title_bar_minimize_glyph = "Icono de minimizar",
	title_bar_minimize_glyph_hover = "Icono de minimizar (hover)",
	button_background = "Fondo de botones",
	button_corner_radius = "Radio de botones",
	button_gap = "Separación de botones",
	button_glyph = "Icono de botón",
	button_glyph_size = "Tamaño de icono",
	button_glyph_stroke = "Trazo de icono",
	button_padding = "Relleno de botones",
	button_position = "Posición de botones",
	button_size = "Tamaño de botones",
	close = "Cerrar",
	close_buttons = "Botones de cierre",
	close_glyph = "Icono de cerrar",
	close_glyph_hover = "Icono de cerrar (hover)",
	maximize = "Maximizar",
	maximize_glyph = "Icono de maximizar",
	maximize_glyph_hover = "Icono de maximizar (hover)",
	minimize = "Minimizar",
	minimize_glyph = "Icono de minimizar",
	minimize_glyph_hover = "Icono de minimizar (hover)",
	buttons = "Botones",
	mode = "Modo",
	position = "Posición",
	overflow = "Desborde",
	active = "Activo",
	active_text = "Texto activo",
	active_unfocused = "Activo sin foco",
	active_unfocused_text = "Texto activo sin foco",
	inactive = "Inactivo",
	focused = "Con foco",
	unfocused = "Sin foco",
	urgent = "Urgente",
	urgent_text = "Texto urgente",
	text = "Texto",
	text_muted = "Texto atenuado",
	text_primary = "Texto principal",
	text_unfocused = "Texto sin foco",
	background = "Fondo",
	foreground = "Primer plano",
	warning = "Advertencia",
	error = "Error",
	insert_hint = "Indicador de inserción",
	backdrop_color = "Fondo",
	shadow_color = "Sombra",
	accent_primary = "Acento primario",
	accent_secondary = "Acento secundario",
	highlight = "Resaltado",
	border_color = "Color de borde",
	-- Entrada
	cursor = "Cursor",
	drag_edge_scroll = "Arrastre en el borde",
	focus = "Foco",
	keyboard = "Teclado",
	mouse = "Ratón",
	tablet = "Tableta",
	touch = "Táctil",
	touchpad = "Touchpad",
	device = "Dispositivo",
	gestures = "Gestos",
	three_finger = "Tres dedos",
	four_finger = "Cuatro dedos",
	left = "Izquierda",
	right = "Derecha",
	up = "Arriba",
	down = "Abajo",
	middle = "Centro",
	swipe = "Deslizar",
	pinch = "Pellizcar",
	hold = "Mantener",
	tap = "Toque",
	tap_and_drag = "Tocar y arrastrar",
	tap_button_map = "Mapa de botones",
	click_method = "Método de clic",
	natural_scroll = "Scroll natural",
	disable_while_typing = "Desactivar al escribir",
	left_handed = "Mano izquierda",
	drag_lock = "Bloqueo de arrastre",
	scroll_factor = "Factor de scroll",
	scroll_factor_horizontal = "Factor de scroll horizontal",
	scroll_factor_vertical = "Factor de scroll vertical",
	touchpad_scroll_factor = "Factor de scroll del touchpad",
	scroll_method = "Método de scroll",
	scroll_button = "Botón de scroll",
	scroll_button_lock = "Bloqueo de botón de scroll",
	scroll_step = "Paso de scroll",
	scroll_switches_tabs = "Scroll cambia pestañas",
	scroll_factor_mouse = "Factor de scroll del ratón",
	accel_profile = "Perfil de aceleración",
	sensitivity = "Sensibilidad",
	repeat_delay = "Retardo de repetición",
	repeat_rate = "Tasa de repetición",
	layout_keyboard = "Distribución",
	options = "Opciones",
	model = "Modelo",
	name = "Nombre",
	map_to_output = "Mapear a salida",
	map_to_focused_output = "Mapear a salida con foco",
	map_to_focused_window = "Mapear a ventana con foco",
	calibration_matrix = "Matriz de calibración",
	disable_dynamic_confirmation = "Desactivar confirmación dinámica",
	disable_on_external_mouse = "Desactivar con ratón externo",
	hide_on_touch = "Ocultar al tocar",
	track_layout = "Seguir layout",
	x11_input_allow = "Permitir entrada X11",
	xwayland = "Xwayland",
	xwayland_native_resolution = "Resolución nativa en Xwayland",
	xwayland_primary_output = "Salida primaria de Xwayland",
	xwayland_xsettings = "Xsettings de Xwayland",
	mod_key = "Tecla modificadora",
	mod_right_double_click = "Doble clic derecho de modificador",
	hdr = "HDR",
	vrr = "VRR",
	tearing = "Tearing",
	windowed_fullscreen = "Pantalla completa en ventana",
	refocus_raises = "Reenfocar eleva",
	follows_focus = "Sigue al foco",
	follows_mouse = "Sigue al ratón",
	follows_mouse_max_scroll = "Scroll máximo siguiendo al ratón",
	focus_on_activate = "Foco al activar",
	wrap_focus = "Foco circular",
	back_and_forth = "Ida y vuelta",
	cross_output_switch = "Cambio entre salidas",
	workspace_background = "Fondo de espacio",
	workspace_wallpaper = "Fondo de pantalla del espacio",
	spawn_when_empty = "Crear al abrir vacío",
	all_outputs = "Todas las salidas",
	all_workspaces = "Todos los espacios",
	persistent = "Persistente",
	sticky = "Fijo",
	-- Layout
	stacking = "Apilado",
	scrolling = "Desplazamiento",
	master = "Maestro",
	dwindle = "Dwindle",
	struts = "Struts",
	tabs = "Pestañas",
	spread = "Distribución",
	stack = "Pila",
	rows = "Filas",
	columns = "Columnas",
	gap = "Separación",
	width = "Ancho",
	height = "Alto",
	size = "Tamaño",
	scale = "Escala",
	order = "Orden",
	index = "Índice",
	x = "Posición X",
	y = "Posición Y",
	offset_x = "Desplazamiento X",
	offset_y = "Desplazamiento Y",
	zoom = "Zoom",
	anchor = "Anclaje",
	padding = "Relleno",
	margin = "Margen",
	align = "Alineación",
	center_focused = "Centrar con foco",
	center_on_overview_select = "Centrar al elegir en vista general",
	center_underfull_strip = "Centrar tira incompleta",
	new_becomes_master = "Nuevo pasa a maestro",
	new_on_top = "Nuevo arriba",
	new_toward_cursor = "Nuevo hacia el cursor",
	new_tab_position = "Posición de pestaña nueva",
	preserve_split = "Conservar división",
	default_display = "Mostrar por defecto",
	default_column_display = "Mostrar columna por defecto",
	default_width_fraction = "Fracción de ancho por defecto",
	default_extent_fraction = "Fracción de alto por defecto",
	default_extent = "Alto por defecto",
	default_extent_px = "Alto por defecto (px)",
	default_column_width = "Ancho de columna por defecto",
	default_column_width_px = "Ancho de columna por defecto (px)",
	default_floating = "Flotante por defecto",
	default_maximize = "Maximizar por defecto",
	default_maximize_to_edges = "Maximizar a bordes por defecto",
	default_fullscreen = "Pantalla completa por defecto",
	default_output = "Salida por defecto",
	default_workspace = "Espacio por defecto",
	default_pinned = "Fijado por defecto",
	default_focused = "Con foco por defecto",
	default_scratchpad = "Scratchpad por defecto",
	default_position = "Posición por defecto",
	default_floating_size = "Tamaño flotante por defecto",
	default_floating_size_px = "Tamaño flotante por defecto (px)",
	default_scrolling_column = "Columna de scroll por defecto",
	default_scrolling_column_order = "Orden de columnas de scroll",
	default_scrolling_extent = "Alto de scroll por defecto",
	default_scrolling_extent_px = "Alto de scroll por defecto (px)",
	max_tabs = "Máximo de pestañas",
	tab_gap = "Separación de pestañas",
	drop_zones = "Zonas de soltar",
	drop_zone_actions = "Acciones de zonas de soltar",
	four_finger_drop_zones = "Zonas con cuatro dedos",
	three_finger_drop_zones = "Zonas con tres dedos",
	lid_close = "Al cerrar la tapa",
	lid_open = "Al abrir la tapa",
	theme = "Tema",
	font = "Fuente",
	match = "Coincidencia",
	action = "Acción",
	-- Reglas y ventanas
	default_floating_size = "Tamaño flotante por defecto",
	default_floating_size_px = "Tamaño flotante por defecto (px)",
	app_id = "ID de aplicación",
	title = "Título",
	class = "Clase",
	namespace = "Namespace",
	layer = "Capa",
	output = "Salida",
	workspace = "Espacio de trabajo",
	content_type = "Tipo de contenido",
	is_cast_target = "Objetivo de transmisión",
	is_dialog = "Es diálogo",
	is_floating = "Es flotante",
	is_focused = "Tiene foco",
	is_fullscreen = "Es pantalla completa",
	is_maximized = "Está maximizado",
	is_maximized_to_edges = "Maximizado a bordes",
	is_only_window = "Es la única ventana",
	is_pinned = "Está fijado",
	is_scratchpad = "Es scratchpad",
	is_alone = "Está solo",
	modal = "Modal",
	visible = "Visible",
	allow_shortcuts_inhibit = "Permitir inhibit de atajos",
	attach_modal_dialogs = "Adjuntar diálogos modales",
	attach_to_parent = "Adjuntar al padre",
	block_capture = "Bloquear captura",
	confine_pointer = "Confinar puntero",
	honor_restored_maximize = "Respetar maximizado restaurado",
	prefer_no_csd = "Preferir sin CSD",
	window = "Ventana",
	screen = "Pantalla",
	cursor_effect = "Efecto de cursor",
	kind = "Tipo",
	animated = "Animado",
	palette = "Paleta",
	shader = "Shader",
	overlay = "Superposición",
	choose = "Elegir",
	selection = "Selección",
	speed = "Velocidad",
	intensity = "Intensidad",
	spread = "Dispersión",
	threshold = "Umbral",
	-- Varios
	home_output = "Salida principal",
	screen_cast = "Transmisión de pantalla",
	in_capture = "En captura",
	max_fps = "FPS máximos",
	border_unfocused = "Borde sin foco",
	trigger_zone = "Zona de disparo",
	hot_corner = "Esquina activa",
	top_left = "Arriba a la izquierda",
	top_right = "Arriba a la derecha",
	bottom_left = "Abajo a la izquierda",
	bottom_right = "Abajo a la derecha",
	top = "Arriba",
	bottom = "Abajo",
	left_top = "Arriba a la izquierda",
	left_bottom = "Abajo a la izquierda",
	right_top = "Arriba a la derecha",
	right_bottom = "Abajo a la derecha",
	width_px = "Ancho (px)",
	height_px = "Alto (px)",
}

-- Matices del ingles que la humanizacion no resuelve (unidades, siglas).
local EN: { [string]: string } = {
	duration_ms = "Duration (ms)",
	delay_ms = "Delay (ms)",
	hide_timeout_ms = "Hide after (ms)",
	hover_raise_delay_ms = "Hover raise delay (ms)",
	settle_after_pause_s = "Settle after pause (s)",
	max_fps = "Max FPS",
	mod_key = "Modifier key",
	tab_bar = "Tab bar",
	title_bar = "Title bar",
	windows_in = "Windows in",
	windows_out = "Windows out",
	windows_drag = "Windows drag",
	windows_move = "Windows move",
	windows_resize = "Windows resize",
	windows_minimize = "Windows minimize",
	windows_opacity = "Windows opacity",
	dim_unfocused = "Dim unfocused",
	hot_corners = "Hot corners",
	hot_corner = "Hot corner",
	accent_primary = "Primary accent",
	accent_secondary = "Secondary accent",
	text_primary = "Primary text",
	text_muted = "Muted text",
	background = "Background",
	foreground = "Foreground",
	corner_radius = "Corner radius",
	border_width = "Border width",
	outer_border_width = "Outer border width",
	tap_and_drag = "Tap and drag",
	scroll_factor = "Scroll factor",
	touchpad_scroll_factor = "Touchpad scroll factor",
	accel_profile = "Acceleration profile",
	workspace_curve = "Workspace curve",
	app_id = "App ID",
	xwayland = "Xwayland",
	hdr = "HDR",
	vrr = "VRR",
	four_finger = "Four finger",
	three_finger = "Three fingers",
	top_left = "Top left",
	top_right = "Top right",
	bottom_left = "Bottom left",
	bottom_right = "Bottom right",
	left_top = "Top left",
	left_bottom = "Bottom left",
	right_top = "Top right",
	right_bottom = "Bottom right",
}

local function clean(segment: any): string
	if type(segment) ~= "string" then return "" end
	local out = string.gsub(segment, "%[%]$", "")
	out = string.gsub(out, "^<([^>]+)>$", "%1")
	return out
end

-- `snake_case` -> palabras con mayuscula inicial (fallback).
local function humanize(segment: string): string
	local words = string.gsub(segment, "_", " ")
	words = string.gsub(words, "%s+", " ")
	words = string.match(words, "^%s*(.-)%s*$") or ""
	if words == "" then return "" end
	return string.upper(string.sub(words, 1, 1)) .. string.sub(words, 2)
end

local function split(path: any): { string }
	local out: { string } = {}
	if type(path) ~= "string" or path == "" then return out end
	for part in string.gmatch(path, "[^%.]+") do
		if part ~= "" then table.insert(out, part) end
	end
	return out
end

-- Nombre descriptivo de un segmento suelto.
function M.segment(segment: any, lang: string?): string
	local key = clean(segment)
	if key == "" then return "" end
	local dict = if lang == "es" then ES else EN
	local translated = dict[key]
	if translated ~= nil then return translated end
	if lang == "es" and ES[key] ~= nil then return ES[key] end
	return humanize(key)
end

-- Nombre del subgrupo padre (sin dominio) o nil si la clave no tiene.
function M.group(path: any, lang: string?): string?
	local parts = split(path)
	if #parts < 3 then return nil end
	local names: { string } = {}
	for index = 2, #parts - 1 do
		table.insert(names, M.segment(parts[index], lang))
	end
	if #names == 0 then return nil end
	return table.concat(names, " · ")
end

-- Nombre principal de la fila: el campo (ultimo segmento).
function M.label(path: any, lang: string?): string
	local parts = split(path)
	if #parts == 0 then return "" end
	return M.segment(parts[#parts], lang)
end

-- Grupo + campo, para tooltip y busqueda amplia.
function M.full(path: any, lang: string?): string
	local group = M.group(path, lang)
	local label = M.label(path, lang)
	if group ~= nil and group ~= "" then return group .. " · " .. label end
	return label
end

-- Clave de i18n del dominio (se reusa la que ya existe en las traducciones).
function M.domainKey(domain: any): string
	if type(domain) ~= "string" then return "umbriel.domain." end
	return "umbriel.domain." .. (string.gsub(domain, "%[%]$", ""))
end

-- Pista corta por tipo de campo; nil si no hay nada que aclarar.
function M.description(path: any, lang: string?): string?
	local parts = split(path)
	if #parts == 0 then return nil end
	local last = clean(parts[#parts])
	local domain = clean(parts[1])
	local function pick(es: string, en: string): string
		if lang == "es" then return es end
		return en
	end
	if last == "curve" or last == "workspace_curve" then
		return pick("Curva de animación de Umbriel.", "Umbriel animation curve.")
	end
	if last == "effect" or last == "backdrop_effect" or last == "border_effect" then
		return pick("Preset de efecto (vacío = ninguno).", "Effect preset (empty = none).")
	end
	if last == "duration_ms" then
		return pick("Duración en milisegundos.", "Duration in milliseconds.")
	end
	if last == "dim" then
		return pick("Opacidad de la atenuación (0 a 1).", "Dim opacity (0 to 1).")
	end
	if domain == "colors" then
		return pick("Color en formato #RRGGBBAA.", "Color as #RRGGBBAA.")
	end
	return nil
end

return M
