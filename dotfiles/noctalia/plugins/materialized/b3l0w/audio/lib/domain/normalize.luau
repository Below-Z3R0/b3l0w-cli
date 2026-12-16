--!strict
-- Normalización de las filas que publica el service: decorar con la tarjeta,
-- resolver el default, el mute global y el códec que corresponde a un perfil.
--
-- Es lógica pura (mueve tablas ya parseadas), separada de `service.luau` para
-- que el orquestador no crezca y para poder probarla sin host. No lanza
-- procesos ni toca `noctalia.*`.

local pactl = require("./pactl.luau")

local M = {}

-- Índice de tarjetas por `id` de pactl: `device.id` de un nodo es el índice de
-- la tarjeta que lo posee, no un nombre.
function M.cardsById(cards: any): { [number]: any }
	local map: { [number]: any } = {}
	for _, card in ipairs(cards or {}) do
		map[card.id] = card
	end
	return map
end

-- Completa cada fila con lo que aporta su tarjeta (nombre, perfiles, códecs) y
-- con la batería del equipo. `env` trae los mapas que la pasada de detalle
-- completa después del commit:
--   env.nodeCodecs[<node.name>] = "sbc_xq"
--   env.battery[<MAC>] = 80
function M.decorate(rows: any, cards: any, kind: string, env: any?): ()
	local shared = env or {}
	local nodeCodecs = shared.nodeCodecs or {}
	local battery = shared.battery or {}
	local byId = M.cardsById(cards)

	for _, row in ipairs(rows or {}) do
		row.kind = kind
		local card = byId[row.cardId]
		row.cardName = card ~= nil and card.name or ""
		row.cardDescription = card ~= nil and card.description or ""
		-- Perfil de la tarjeta (no es lo mismo que códec): todos los perfiles
		-- que `pactl list cards` publica, con el activo marcado.
		row.profiles = card ~= nil and card.profiles or {}
		row.activeProfile = card ~= nil and card.activeProfile or ""
		row.codecs = {}
		-- B11: un nodo bluez no siempre trae `device.api` en su JSON (y las
		-- filas de respaldo, armadas desde `wpctl status`, nunca). Se detecta
		-- por la tarjeta (`driver`/`api`/dirección) o por el prefijo del nodo:
		-- sin esto el estado publicaba `bt=0 codecs=0` con default bluez y el
		-- selector de códec quedaba muerto.
		local name = tostring(row.name or "")
		local bluetooth = row.bluetooth == true
			or (card ~= nil and card.bluetooth == true)
			or (card ~= nil and tostring(card.address or "") ~= "")
			or string.sub(name, 1, 12) == "bluez_output"
			or string.sub(name, 1, 11) == "bluez_input"
			or string.sub(name, 1, 10) == "bluez_card"
		if bluetooth then
			row.bluetooth = true
			if row.address == "" and card ~= nil then
				row.address = card.address
			end
			-- Sólo los códecs que el remoto soporta: `available == false` es
			-- "este auricular no lo tiene" y elegirlo devuelve "No such entity".
			row.codecs = card ~= nil and pactl.codec_profiles(card) or {}
			-- El códec REAL en uso, de más a menos fiable:
			--   1. `api.bluez5.codec` del nodo (lo más real: SBC, SBC-XQ, LDAC…);
			--   2. el mapa leído con `wpctl inspect`;
			--   3. el nombre del perfil activo (agrupa CVSD y mSBC, peor pero
			--      siempre está).
			local real = tostring(row.nodeCodec or "")
			if real == "" then
				real = tostring(nodeCodecs[row.name] or "")
			end
			if real ~= "" then
				row.codec = pactl.codec_label(real) or string.upper(real)
				row.codecRaw = real
			else
				row.codec = pactl.codec_label(card ~= nil and card.activeProfile or "")
				row.codecRaw = card ~= nil and card.activeProfile or ""
			end
		end
		if row.address ~= "" and battery[row.address] ~= nil then
			row.battery = battery[row.address]
		end
	end
end

-- El default: primero por NOMBRE (sobrevive a que el nodo se recree), después
-- por id de PipeWire (lo que marca el `*` de `wpctl status`).
function M.findDefault(rows: any, name: any, id: any): any
	if type(name) == "string" and name ~= "" then
		for _, row in ipairs(rows or {}) do
			if row.name == name then
				return row
			end
		end
	end
	if id ~= nil then
		for _, row in ipairs(rows or {}) do
			if row.id == id then
				return row
			end
		end
	end
	return nil
end

-- ¿Están muteadas TODAS las salidas? Con cero sinks devuelve false (no hay
-- nada muteado que el usuario pueda "desactivar").
function M.allMuted(sinks: any): boolean
	local any = false
	for _, row in ipairs(sinks or {}) do
		if row.muted then
			any = true
		else
			return false
		end
	end
	return any
end

-- El códec que corresponde al perfil, según lo que el dispositivo ofrezca.
-- Se busca el mejor disponible: hi-res → LDAC/aptX HD → música → voz.
function M.codecForProfile(card: any, profileName: string): string?
	local codecs = pactl.codec_profiles(card)
	local function find(patterns: { string }): string?
		for _, entry in ipairs(codecs) do
			local raw = string.lower(tostring(entry.name or ""))
			for _, pattern in ipairs(patterns) do
				if string.find(raw, pattern, 1, true) ~= nil then
					return entry.name
				end
			end
		end
		return nil
	end

	if profileName == "telephony" then
		return find({ "msbc" }) or find({ "headset-head-unit" })
	elseif profileName == "hires" then
		return find({ "ldac" }) or find({ "aptx_hd" }) or find({ "sbc_xq" }) or find({ "aptx" })
	end
	return find({ "sbc_xq" }) or find({ "a2dp-sink" })
end

return M
