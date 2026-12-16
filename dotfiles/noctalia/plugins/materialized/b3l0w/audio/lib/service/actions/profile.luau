--!nonstrict
-- Perfiles de audio y cambios de perfil/códec de una tarjeta.
--
-- Un códec A2DP ES un perfil de tarjeta (`a2dp-sink-<codec>`), así que elegir
-- códec y cambiar perfil son el MISMO comando: `pactl set-card-profile`. En
-- esta build `wpctl set-route` no existe de hecho ("Property
-- 'card.profile.device' not found", rc=3).
--
-- REINICIO SEGURO: cambiar el perfil de la tarjeta RECREA el nodo y en el
-- camino se queda un momento sin audio. Si la tarjeta que se toca es la del
-- default actual, el default se mueve antes a otro sink disponible y se vuelve
-- a poner al final; si no hay fallback, se avisa antes de tocar nada.

local MAX_ERROR_CHARS = 180

-- Los perfiles son el par (rol de stream, sample rate):
--
--   music    → role "Music",  rate 48000, códec de música (SBC/LDAC/aptX)
--   telephony→ role "Phone",  rate 16000, códec de voz (mSBC/CVSD)
--   hires    → role "Music",  rate 96000, códec hi-res (LDAC/aptX HD)
local PROFILES = {
	music = { role = "Music", rate = 48000, label = "service.profile_music" },
	telephony = { role = "Phone", rate = 16000, label = "service.profile_telephony" },
	hires = { role = "Music", rate = 96000, label = "service.profile_hires" },
}

local M = {}

-- El perfil configurado por el usuario (`default_profile`). Es el que se aplica
-- al cambiar de salida: fija el rol del stream y el sample rate.
function M.configured(ctx: any): string
	local value = tostring(ctx.cfg("default_profile") or "music")
	if value == "telephony" or value == "hires" or value == "music" then
		return value
	end
	return "music"
end

function M.build(ctx: any): any
	local S = ctx.S
	local proc = ctx.proc
	local tr = ctx.tr
	local report = ctx.report
	local refresh = ctx.refresh
	local write = ctx.write
	local notifySwitch = ctx.notifySwitch
	local normalize = ctx.normalize
	local dom = ctx.dom

	local function findCard(name: string): any
		for _, entry in ipairs(S.cards) do
			if entry.name == name then
				return entry
			end
		end
		return nil
	end

	local function setDefaultSink(name: string, cb: () -> ()): ()
		write("pactl set-default-sink " .. proc.quote(name), function()
			cb()
		end)
	end

	-- El perfil cambia el rol de stream y el sample rate del sink activo. El
	-- rol se escribe con `wpctl settings node.stream.default-media-role`, el
	-- verbo de WirePlumber para el rol por defecto de los streams nuevos.
	local function applyProfile(profileName: string, cb: () -> ()): ()
		local profile = PROFILES[profileName]
		if profile == nil then
			report(tr("service.error.unknown_profile"), true)
			cb()
			return
		end

		S.audioProfile = profileName
		S.rateRequested = profile.rate

		write("wpctl settings node.stream.default-media-role " .. profile.role, function(ok: boolean, detail: string)
			if not ok then
				ctx.log("rol: " .. tostring(detail):sub(1, MAX_ERROR_CHARS))
			end

			local sink = nil
			for _, row in ipairs(S.sinks) do
				if row.active then
					sink = row
				end
			end

			if sink == nil then
				report(tr("service.profile_applied", {
					profile = tr(profile.label),
					rate = tostring(profile.rate),
				}), false)
				refresh(cb)
				return
			end

			-- `set-sink-formats` espera un ENCODING (pcm, ac3-iec61937…), no un
			-- sample format: `sink.encoding` es "s32le" y PipeWire lo rechaza.
			-- `format.rate` acepta una lista: se pide sólo el del perfil.
			local formats = 'pcm, format.rate = "[' .. tostring(profile.rate) .. ']"'
			write("pactl set-sink-formats " .. tostring(sink.index) .. " '" .. formats .. "'", function(rateOk: boolean, rateDetail: string)
				if not rateOk then
					-- Un sink ALSA no cambia de rate en caliente: se informa con
					-- el rate REAL que quedó, no con el pedido.
					ctx.log("rate: " .. tostring(rateDetail):sub(1, MAX_ERROR_CHARS))
				end
				refresh(function()
					local actual = S.rateActual
					report(tr("service.profile_applied", {
						profile = tr(profile.label),
						rate = tostring(actual > 0 and actual or profile.rate),
					}), false)
					refresh(cb)
				end)
			end)
		end)
	end

	-- Aplica el perfil de la tarjeta y verifica que el backend lo haya tomado:
	-- si el remoto no lo soporta, pactl devuelve "No such entity" y se muestra
	-- "no soportado" en vez de asumir éxito.
	local function applyCard(card: any, profile: string, label: string, cb: (boolean?) -> ()): ()
		if not ctx.has("pactl") then
			report(tr("service.error.needs_pactl"), true)
			cb(false)
			return
		end

		local previousDefault = S.defaultSinkName
		local defaultIsThisCard = false
		for _, row in ipairs(S.sinks) do
			if row.name == previousDefault and row.cardId == card.id then
				defaultIsThisCard = true
			end
		end

		local fallback = nil
		if defaultIsThisCard then
			for _, row in ipairs(S.sinks) do
				if row.name ~= previousDefault then
					fallback = row
				end
			end
			if fallback == nil then
				report(tr("service.error.no_fallback"), true)
				cb(false)
				return
			end
		end

		local function applyNow(): ()
			write("pactl set-card-profile " .. proc.quote(card.name) .. " " .. proc.quote(profile), function(ok: boolean, detail: string)
				if not ok then
					if string.find(string.lower(detail), "no such entity", 1, true) ~= nil then
						report(tr("service.error.unsupported", { codec = label }), true)
					else
						report(tr("service.error.command", { detail = detail:sub(1, MAX_ERROR_CHARS) }), true)
					end
					cb(false)
					return
				end

				refresh(function()
					local active = nil
					for _, entry in ipairs(S.cards) do
						if entry.name == card.name then
							active = entry.activeProfile
						end
					end
					if active ~= profile then
						report(tr("service.error.unsupported", { codec = label }), true)
						cb(false)
						return
					end

					-- Re-afirmar el default si el nodo renació con otra
					-- identidad.
					if previousDefault ~= nil and S.defaultSinkName ~= previousDefault then
						setDefaultSink(previousDefault, function()
							notifySwitch(tr("service.profile"), label)
							refresh(cb)
						end)
						return
					end
					notifySwitch(tr("service.profile"), label)
					cb(true)
				end)
			end)
		end

		if fallback ~= nil then
			-- Primero el fallback: el audio sigue saliendo mientras el nodo del
			-- dispositivo viejo se va.
			setDefaultSink(fallback.name, function()
				applyNow()
			end)
			return
		end

		applyNow()
	end

	-- El perfil PLUS el códec que le corresponde en el dispositivo.
	local function applyProfileCodec(profileName: string, cardName: string, cb: () -> ()): ()
		local card = findCard(cardName)
		if card == nil then
			report(tr("service.error.unknown_device"), true)
			cb()
			return
		end

		local profile = PROFILES[profileName]
		if profile == nil then
			report(tr("service.error.unknown_profile"), true)
			cb()
			return
		end

		local wanted = normalize.codecForProfile(card, profileName)
		if wanted == nil then
			report(tr("service.error.unsupported", { codec = tr(profile.label) }), true)
			cb()
			return
		end

		applyProfile(profileName, function()
			local target = findCard(cardName)
			if target == nil then
				cb()
				return
			end
			applyCard(target, wanted, dom.codec_label(wanted) or wanted, cb)
		end)
	end

	-- ── entradas de la tabla ACTIONS ────────────────────────────────

	return {
		apply = applyProfile,

		applyProfileCodec = function(req: any, done: () -> ()): ()
			applyProfileCodec(tostring(req.profile or ""), tostring(req.card or ""), done)
		end,

		setCodec = function(req: any, done: () -> ()): ()
			local profile = tostring(req.profile or "")
			local card = findCard(tostring(req.card or ""))
			if card == nil or profile == "" then
				report(tr("service.error.unknown_codec"), true)
				done()
				return
			end
			applyCard(card, profile, dom.codec_label(profile) or profile, done)
		end,

		setProfile = function(req: any, done: () -> ()): ()
			local profile = tostring(req.profile or "")
			local card = findCard(tostring(req.card or ""))
			if card == nil or profile == "" then
				report(tr("service.error.unknown_profile"), true)
				done()
				return
			end
			local label = profile
			for _, entry in ipairs(card.profiles) do
				if entry.name == profile then
					label = entry.description
				end
			end
			applyCard(card, profile, label, done)
		end,
	}
end

return M
