--!strict
-- Dominio de audio: parseo puro de lo que devuelven `wpctl` y `pactl`.
--
-- Nada acá lanza procesos ni toca `noctalia.*`: son funciones sobre texto/JSON,
-- así que el service las corre dentro del presupuesto de 25 ms y los tests las
-- ejercitan con la salida real del sistema.
--
-- Backend: `wpctl` (WirePlumber) para ids y `set-default`; `pactl` para el
-- detalle (volumen por canal, mute, perfiles de tarjeta, streams). El id que
-- publica `pactl` en `properties["object.id"]` es el mismo id global de
-- PipeWire que acepta `wpctl`, y `properties["device.id"]` es el índice de la
-- tarjeta dueña del nodo.
--
-- Fachada de compatibilidad: la lógica vive en `lib/domain/*` y acá sólo se
-- re-exporta, así `service.luau` y los specs siguen hablando con `audio.*`.

local textlib = require("./domain/text.luau")
local wpctl = require("./domain/wpctl.luau")
local pactl = require("./domain/pactl.luau")
local bluetooth = require("./domain/bluetooth.luau")
local metadata = require("./domain/metadata.luau")

local M = {}

-- texto
M.trim = textlib.trim
M.split_sections = textlib.split_sections

-- wpctl status, settings y filtros
M.parse_wpctl = wpctl.parse_wpctl
M.parse_wp_settings = wpctl.parse_wp_settings
M.parse_wp_filters = wpctl.parse_wp_filters
M.parse_inspect = wpctl.parse_inspect

-- pactl: volumen, filas, streams, tarjetas y códecs
M.volume_percent = pactl.volume_percent
M.parse_pactl = pactl.parse_pactl
M.parse_sink_inputs = pactl.parse_sink_inputs
M.codec_label = pactl.codec_label
M.is_hires = pactl.is_hires
M.is_telephony = pactl.is_telephony
M.parse_cards = pactl.parse_cards
M.codec_profiles = pactl.codec_profiles
M.parse_event = pactl.parse_event
M.parse_channels = pactl.parse_channels
M.parse_balance = pactl.parse_balance
M.parse_latency = pactl.parse_latency
M.parse_stream_latency = pactl.parse_stream_latency
M.parse_rate = pactl.parse_rate
M.parse_encoding = pactl.parse_encoding

-- bluetoothctl y busctl
M.parse_bt_connected = bluetooth.parse_bt_connected
M.parse_busctl_battery = bluetooth.parse_busctl_battery
M.parse_bt_devices = bluetooth.parse_bt_devices
M.parse_bt_info = bluetooth.parse_bt_info

-- pw-metadata y pw-dump
M.parse_pw_dump_codecs = metadata.parse_pw_dump_codecs
M.parse_pinned = metadata.parse_pinned

return M
