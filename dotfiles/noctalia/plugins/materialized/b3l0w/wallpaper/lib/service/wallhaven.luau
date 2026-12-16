--!strict
-- Dominio Wallhaven del service: tope de resultados, miniaturas bajadas a
-- disco, paginación y pedido de una página.
--
-- Movido de `service.luau` sin cambios de lógica. El service arma una
-- instancia con `M.make(deps)`; los `act_*` de IPC siguen en el service y
-- llaman a `fetch`/`has_more`/`cap`.
--
-- Las reglas puras (filtros, página de la API, numeración, merge sin
-- duplicados y tamaño del lote) viven en `lib/sources/wallhaven.luau`.

local cache = require("../cache.luau")

local M = {}

-- Tope de resultados de Wallhaven: el ajuste permite llegar a las ~2.400 que
-- devuelve la API para una búsqueda amplia.
local WALLHAVEN_CAP = 1200
-- La poda del caché de miniaturas corre como mucho una vez por minuto.
local PODA_MS = 60000

type Deps = {
	S: any,
	src_wh: any,
	setting: (string, any) -> any,
	source: () -> string,
	now: () -> number,
	quote: (string) -> string,
	dbg: (string, any?) -> (),
	publish_catalog: () -> (),
	publish_status: () -> (),
	publish_store: () -> (),
	wallhaven_dir: () -> string,
}

type Wallhaven = {
	cap: () -> number,
	thumbs: () -> (),
	has_more: (number) -> boolean,
	fetch: (number?, boolean?, number?) -> (),
}

function M.make(deps: Deps): Wallhaven
	local S = deps.S

	local function cap(): number
		local value = tonumber(S.state.wallhaven_max) or tonumber(deps.setting("wallhaven_max", WALLHAVEN_CAP)) or WALLHAVEN_CAP
		return math.max(24, math.min(2400, math.floor(value)))
	end

	-- Poda de la caché: si `thumb-*.jpg` supera el tope, se borran los más
	-- viejos (huérfanos primero) sin tocar la miniatura del wallpaper aplicado.
	local function podar()
		if S.wallhaven.loading then
			return
		end
		if deps.now() - (S.whPodaAt or 0) < PODA_MS then
			return
		end
		S.whPodaAt = deps.now()
		local dir = deps.wallhaven_dir()
		noctalia.runAsync(cache.command(dir), function(result: any)
			if type(result) ~= "table" or type(result.stdout) ~= "string" then
				return
			end
			local files = cache.thumbs(cache.parse_ls(result.stdout))
			local keep = cache.keep_names(S.wallhaven.items)
			local protect = cache.protect_names(S.state.last, files)
			local out = cache.evictions(files, cache.limit_mb, keep, protect)
			if #out == 0 then
				return
			end
			noctalia.runAsync(cache.rm_command(dir, out))
			noctalia.log(string.format("[wallhaven] poda: %d thumbs", #out))
		end, 10000)
	end

	-- Miniaturas de Wallhaven: la API no deja pedir varias y `ui.image` no carga
	-- URLs, así que se bajan a disco. Se republica cada 4 para no re-renderizar
	-- el panel por imagen.
	local function thumbs()
		noctalia.runAsync("mkdir -p " .. deps.quote(deps.wallhaven_dir()), nil, 3000)
		local pending = 0
		for _, item in ipairs(S.wallhaven.items) do
			if item.thumb == nil and type(item.thumb_url) == "string" then
				local dest = deps.wallhaven_dir() .. "/thumb-" .. item.id .. ".jpg"
				if noctalia.fileExists(dest) then
					item.thumb = dest
				else
					noctalia.download(item.thumb_url, dest, function(ok: boolean)
						if ok then
							item.thumb = dest
							pending = pending + 1
							if pending % 4 == 0 and deps.source() == "wallhaven" then
								deps.publish_catalog()
							end
						end
					end)
				end
			end
		end
		deps.publish_catalog()
		podar()
	end

	local function has_more(page: number): boolean
		return deps.src_wh.has_more(page, S.wallhaven.lastPage, #S.wallhaven.items, cap())
	end

	-- Pide UNA página. `batch_left` es lo que resta del lote de `wallhaven_more`:
	-- con más de una página por delante se agenda la siguiente; sin lote no se
	-- encadena nada (buscar cuesta una sola request).
	local function fetch(page_override: number?, append: boolean?, batch_left: number?)
		deps.dbg("wallhaven-fetch", { page = tostring(page_override), append = tostring(append), batch = tostring(batch_left) })
		noctalia.runAsync("mkdir -p " .. deps.quote(deps.wallhaven_dir()), nil, 3000)

		-- Secuencia: un pedido viejo que vuelve tarde se descarta en vez de pisar
		-- la búsqueda nueva (y sin bloquear el cambio de filtro).
		S.wallhaven.seq = S.wallhaven.seq + 1
		local seq = S.wallhaven.seq
		local page = page_override or S.wallhaven.page
		local filters = S.wallhaven.filters
		local api_key = deps.setting("wallhaven_api_key", "")
		if type(api_key) ~= "string" then
			api_key = ""
		end

		S.wallhaven.loading = true
		deps.src_wh.fetch(filters, page, api_key, function(items: { any }?, total: number, err: string?)
			if seq ~= S.wallhaven.seq then
				return
			end
			S.wallhaven.loading = false

			if err or items == nil then
				S.wallhaven.error = err or "búsqueda fallida"
				S.wallhaven.batch = 0
				deps.publish_status()
				-- Reintentar la misma página: la API corta por ritmo.
				local tries = S.wallhaven.retries + 1
				S.wallhaven.retries = tries
				if tries <= 3 and deps.source() == "wallhaven" then
					S.wallhaven.pending = page
					S.wallhaven.nextAt = deps.now() + 4000 * tries
				end
				noctalia.log("[wallhaven] " .. tostring(err))
				if deps.source() == "wallhaven" then
					S.items = S.wallhaven.items
					deps.publish_catalog()
				end
				return
			end

			S.wallhaven.error = nil
			S.wallhaven.retries = 0
			S.wallhaven.page = page
			S.wallhaven.lastPage = deps.src_wh.last_page(total, page, filters)

			-- El total de páginas recién se conoce con la respuesta: se refleja en
			-- el store sin publicarlo en cada página.
			local published = S.state.wallhaven_filters
			if published then
				published.page = page
				published.last_page = S.wallhaven.lastPage
				if page % 5 == 0 or page >= S.wallhaven.lastPage then
					deps.publish_store()
				end
			end

			if append and #S.wallhaven.items > 0 then
				S.wallhaven.items = (deps.src_wh.merge(S.wallhaven.items, items)) :: { any }
			else
				S.wallhaven.items = items
			end

			-- La rotación del seed trae ids nuevos en cada request: el dedupe por
			-- id compensa los repetidos y el cupo cierra la lista.
			S.wallhaven.hasMore = has_more(page)
			if published then
				published.has_more = S.wallhaven.hasMore
			end
			deps.publish_status()

			noctalia.log(string.format(
				"[wallhaven] %d items, página %d/%d (%s/%s ord=%s q=%s)",
				#S.wallhaven.items,
				page,
				S.wallhaven.lastPage,
				tostring(filters.purity),
				tostring(filters.categories),
				tostring(filters.order or "desc"),
				tostring(filters.query or "")
			))

			if deps.source() == "wallhaven" then
				S.items = S.wallhaven.items
				deps.publish_catalog()
			end
			thumbs()

			-- Sin encadenado automático: buscar carga una página. El lote lo pide
			-- el usuario desde el final de la grilla (`wallhaven_more`).
			if deps.source() == "wallhaven" and (batch_left or 0) > 1 and S.wallhaven.hasMore then
				S.wallhaven.batch = (batch_left or 0) - 1
				S.wallhaven.pending = page + 1
			else
				S.wallhaven.batch = 0
				S.wallhaven.pending = nil
			end
		end)
	end

	return {
		cap = cap,
		thumbs = thumbs,
		has_more = has_more,
		fetch = fetch,
	}
end

return M
