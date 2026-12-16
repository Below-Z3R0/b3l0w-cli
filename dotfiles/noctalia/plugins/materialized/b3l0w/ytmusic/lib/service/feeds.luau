--!strict
-- Dominio feeds del service: pide home/charts/search al CLI, fusiona páginas
-- y publica el resultado.
--
-- Movido de `service.luau` sin cambios de lógica: el cuerpo de cada función
-- es el mismo; sólo cambia el prefijo (`state.`).

local cli = require("../cli.luau")
local state = require("./state.luau")

local M = {}

local S = state.S

-- ── feeds ────────────────────────────────────────────────────────────

local function mergeItems(base: any, extra: any): { any }
	local seen: { [string]: boolean } = {}
	local out: { any } = {}
	for _, list in ipairs({ base or {}, extra or {} }) do
		if type(list) == "table" then
			for _, item in ipairs(list) do
				local id = tostring(item.videoId or "")
				if id ~= "" and not seen[id] then
					seen[id] = true
					table.insert(out, item)
				end
			end
		end
	end
	return out
end

local function feedArgs(kind: string, query: string, continuation: string): { string }
	local args: { string } = { kind }
	if kind == "search" then
		table.insert(args, query)
	end
	table.insert(args, "--json")
	if kind == "charts" then
		local country = state.region()
		if country ~= "" then
			table.insert(args, "--country")
			table.insert(args, country)
		end
	end
	state.append(args, state.dataArgs(true))
	if continuation ~= "" then
		table.insert(args, "--continuation")
		table.insert(args, continuation)
	end
	return args
end

local fetch: (string, string?, string?) -> ()

-- Pide una página. `continuation` no vacío = "cargar más": se appendea a lo que
-- ya está en pantalla, no se reemplaza (infinite pagination real).
function fetch(kind: string, query: string?, continuation: string?): ()
	local searchText = query or ""
	local token = continuation or ""
	if S.busy then
		state.enqueue(function()
			fetch(kind, searchText, token)
		end)
		return
	end
	state.ensureDataDir()
	state.beginWork(kind)

	local previous = S.feeds[kind] or {}
	local current = {
		kind = kind,
		title = tostring(previous.title or ""),
		query = if kind == "search" then searchText else tostring(previous.query or ""),
		items = if token == "" then {} else (previous.items or {}),
		continuation = tostring(previous.continuation or ""),
		loading = true,
		at = tonumber(previous.at) or 0,
	}
	state.publishFeed(kind, current)

	cli.json("ytmusic", feedArgs(kind, searchText, token), function(payload: any, err: string?)
		if err then
			S.error = kind .. ": " .. err
			current.loading = false
			current.error = S.error
			state.publishFeed(kind, current)
			state.finishWork()
			return
		end
		if type(payload) ~= "table" or type(payload.items) ~= "table" then
			S.error = kind .. ": respuesta inesperada del CLI"
			current.loading = false
			state.publishFeed(kind, current)
			state.finishWork()
			return
		end
		state.rememberThumbs(payload.items)
		current.items = mergeItems(if token == "" then {} else previous.items, payload.items)
		current.title = tostring(payload.title or "")
		current.continuation = tostring(payload.continuation or "")
		current.loading = false
		current.error = nil
		current.at = state.now()
		state.publishFeed(kind, current)
		-- Traza de una línea por fetch: es la prueba de que la pantalla tiene
		-- datos reales sin necesidad de ver el panel.
		noctalia.log(string.format(
			"[b3l0w-ytmusic] feed=%s items=%d cont=%s primera=%s",
			kind,
			#current.items,
			if current.continuation ~= "" then "si" else "no",
			string.sub(tostring((current.items[1] or {}).title or ""), 1, 32)
		))
		state.finishWork()
	end)
end

M.fetch = fetch

return M
