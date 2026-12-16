--!strict
-- Identidad y claves de estado del plugin en un solo lugar.
-- Si cambia el slug, se cambia aca y no en cuatro entries.

local M = {
	id = "b3l0w/settings",
	-- Snapshot que publica el service (doctor + estado del backend).
	snapshot = "b3l0w_settings_state",
	-- Pedidos del panel hacia el service: { action, target?, nonce }.
	request = "b3l0w_settings_request",
	-- Pagina de Umbriel: indice agrupado por dominio + estado de la carga.
	umbriel = "b3l0w_settings_umbriel",
	-- Editor de estructuras (B3a): raiz, campos, valor completo y estado.
	structures = "b3l0w_settings_structures",
	-- Atajos de Umbriel (B4): mapa de keybinds + global shortcuts releidos.
	keybinds = "b3l0w_settings_keybinds",
	-- Picker de acciones (B4c): acciones de `umbriel msg --help` ya parseadas,
	-- agrupadas como las agrupa el help. `actions` (abajo) sigue siendo el
	-- contrato de acciones del SERVICE: no se mezclan.
	actionPicker = "b3l0w_settings_actions",
	-- Picker de `match` (B3d): coincidencias existentes de la config, ventanas y
	-- capas vivas del compositor. Lista plana + grupos por fuente.
	matchPicker = "b3l0w_settings_matches",
	-- Picker de apps (P8c): entradas `.desktop` de sistema y usuario parseadas
	-- por el service para `scratchpad[].spawn_when_empty`.
	appPicker = "b3l0w_settings_apps",
	-- Presets de Noctalia (B5): lista shipped/user, detalle, diff y resultado
	-- de la ultima aplicacion.
	presets = "b3l0w_settings_presets",
	-- Trial general (B6): estado del trial para el banner global (raiz o mapa
	-- de atajos, segundos restantes). El valor anterior NO viaja al panel.
	trial = "b3l0w_settings_trial",
	-- Backups (B6): historial del backend y resultado del restore.
	backups = "b3l0w_settings_backups",
	-- Tienda b3l0w (016): catalogo por categoria, resultado de la ultima
	-- instalacion/desinstalacion y estado de la carga.
	store = "b3l0w_settings_store",
	-- Ventana de actualizaciones (016): check, status, doctor y channel.
	updates = "b3l0w_settings_updates",
	-- Huecos de Noctalia (P1): valores efectivos de las claves que el
	-- Settings nativo no expone (G1-G4), las plantillas de usuario parseadas
	-- y el valor anterior de cada clave (deshacer).
	noctalia = "b3l0w_settings_noctalia",
	-- Red (P2): wifi, bluetooth y firewall. El service publica el estado
	-- leido (nmcli / bluetoothctl / rfkill / systemctl) y NUNCA la contrasena.
	network = "b3l0w_settings_network",
	-- Audio (P3): dispositivos (volumen, mute, default), codecs activos y
	-- EasyEffects (estado, presets, preset cargado, bypass). El service
	-- publica lo leido (wpctl / pactl / pw-dump / easyeffects).
	audio = "b3l0w_settings_audio",
	-- Tailscale (P7): estado del backend, IPs propias y nodos (status --json).
	tailscale = "b3l0w_settings_tailscale",
	-- Sunshine (P7): estado del servicio, version, config y apps en solo
	-- lectura (NUNCA credenciales).
	sunshine = "b3l0w_settings_sunshine",
	-- Navegacion por IPC: { page = "home"|"umbriel"|"structure"|"keybinds"|
	-- "presets"|"backups"|"store"|"updates"|"noctalia"|"network"|"audio"|
	-- "tailscale"|"sunshine", query?, filter?, domain?, root?, tab?, section? }.
	nav = "b3l0w_settings_nav",
	-- Los muestra el footer del panel; la version viaja en el manifest y se
	-- repite aca porque el panel no lee el manifest en runtime.
	version = "0.1.0",
	backend = "b3l0w settings",
	-- Contrato de acciones espejado en la tabla ACTIONS del service. La suite
	-- compara las dos listas: una accion nueva toca este archivo y el service.
	actions = {
		"open", "refresh", "schema", "set", "reset", "nav", "structure",
		"save-structure", "delete-item", "trial-keep", "trial-revert",
		"keybinds", "save-keybinds", "save-global-shortcuts", "actions",
		"matches", "apps",
		"presets", "preset-show", "preset-apply", "preset-save", "preset-delete",
		"backups", "backup-refresh", "backup-restore",
		"store", "store-install", "store-uninstall",
		"update-check", "update-status", "update-doctor", "update-channel",
		"noctalia", "noctalia-set", "noctalia-native",
		-- Red (P2): lecturas y acciones de wifi, bluetooth y firewall.
		"network", "wifi-scan", "wifi-connect", "wifi-disconnect",
		"bt-scan", "bt-connect", "bt-disconnect", "bt-pair", "bt-forget",
		"firewall-status", "firewall-terminal",
		-- Audio (P3): lectura del estado, cambios de volumen/mute/default y
		-- las acciones de EasyEffects (preset, bypass, refresco).
		"audio", "audio-set", "ee-preset", "ee-bypass", "ee-refresh",
		-- Tailscale y Sunshine (P7): lectura de estado/config y acciones de
		-- usuario; lo que pide root se abre en terminal.
		"tailscale", "tailscale-up", "tailscale-down",
		"tailscale-prefs", "tailscale-set", "tailscale-netcheck", "tailscale-ping",
		"tailscale-operator-terminal", "tailscale-serve-status",
		"tailscale-serve-set", "tailscale-serve-off", "tailscale-set-adv",
		"sunshine", "sunshine-conf-set", "sunshine-open",
		"sunshine-app-add", "sunshine-app-save", "sunshine-app-delete", "sunshine-logs",
	},
}

return M
