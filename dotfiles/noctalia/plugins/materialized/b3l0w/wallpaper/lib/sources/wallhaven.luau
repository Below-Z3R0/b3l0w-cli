--!strict
-- Fuente "wallhaven": búsqueda por el CLI (`b3l0w we wallhaven search`).
--
-- Antes el plugin hablaba la API por HTTP; ahora el backend es el único que
-- conoce la red y la key. Acá quedan las dos reglas que no son del backend:
-- la página real de la API cuando se ordena por relevancia sin texto, y la
-- acumulación de páginas sin duplicados.
--
-- RIESGO DOCUMENTADO: la key viaja como `--api-key` en la línea de comandos,
-- así que es visible en `ps` para el mismo usuario. El CLI también acepta
-- `WALLHAVEN_API_KEY`; cuando el host permita pasar entorno, ese es el camino.

local cli = require("../cli.luau")

local M = {}

-- Claves de filtro que viajan al backend. La tabla de flags vive en
-- `lib/cli.luau` (una sola definición, F3a-11).
local FILTER_KEYS: { string } = {
	"query",
	"purity",
	"categories",
	"sorting",
	"order",
	"res",
	"resmode",
	"ratios",
}

-- Whitelists locales. El backend valida igual, pero un filtro basura del
-- store no tiene por qué viajar hasta la API y hacer fallar la búsqueda
-- entera: lo que no matchea vuelve al default o se descarta (F3a-06).
local PURITY = { sfw = true, sketchy = true, nsfw = true, all = true }
local CATEGORIES = { general = true, anime = true, people = true, all = true }
local SORTING = {
	relevance = true,
	random = true,
	date_added = true,
	toplist = true,
	views = true,
	favorites = true,
	hot = true,
}
local RATIOS = {
	landscape = true,
	portrait = true,
	["16x9"] = true,
	["16x10"] = true,
	["21x9"] = true,
	["32x9"] = true,
	["48x9"] = true,
	["9x16"] = true,
	["10x16"] = true,
	["9x18"] = true,
	["1x1"] = true,
	["3x2"] = true,
	["4x3"] = true,
	["5x4"] = true,
}

local function allowed(value: any, table_map: { [string]: boolean }): boolean
	return type(value) == "string" and table_map[value] == true
end

-- Purity/categories aceptan además los códigos de tres bits de la API.
local function bits(value: any): boolean
	return type(value) == "string" and string.match(value, "^[01][01][01]$") ~= nil
end

local DEFAULTS = { purity = "sfw", categories = "all", sorting = "date_added" }

-- Filtros limpios. Decisión documentada: lo inválido se degrada al default
-- (purity/categories/sorting/resmode) o se omite (order/ratios/res), porque
-- perder la búsqueda por un valor viejo del store es peor que buscar con el
-- default.
--
-- `resmode` sólo existe ACOMPAÑADO de `res`: el backend rechaza la búsqueda
-- entera con "--resmode necesita --res" y era el default de toda consulta.
function M.sanitize(filters: any): any
	local f = type(filters) == "table" and filters or {}
	local out: any = {
		query = type(f.query) == "string" and f.query or "",
		purity = (allowed(f.purity, PURITY) or bits(f.purity)) and f.purity or DEFAULTS.purity,
		categories = (allowed(f.categories, CATEGORIES) or bits(f.categories)) and f.categories or DEFAULTS.categories,
		sorting = allowed(f.sorting, SORTING) and f.sorting or DEFAULTS.sorting,
	}
	if f.order == "asc" or f.order == "desc" then
		out.order = f.order
	end
	if allowed(f.ratios, RATIOS) then
		out.ratios = f.ratios
	end
	if type(f.res) == "string" and string.match(f.res, "^%d+x%d+$") ~= nil then
		out.res = f.res
		out.resmode = (f.resmode == "exact") and "exact" or "atleast"
	end
	return out
end

local function finite_page(value: any): number
	local n = tonumber(value)
	if type(n) ~= "number" or n ~= n or n == math.huge or n == -math.huge then
		return 1
	end
	return math.max(1, math.floor(n))
end

-- Con orden por relevancia y sin texto la API devuelve vacía la primera página:
-- se pide una más y se descuenta una del total (invariante del plugin oficial).
function M.api_page(page: any, filters: any): number
	local real = finite_page(page)
	local f = M.sanitize(filters)
	local no_query = f.sorting == "relevance" and (type(f.query) ~= "string" or f.query == "")
	return real + (no_query and 1 or 0)
end

-- `relevance` sin texto corre la numeración: el total también baja uno.
function M.last_page(raw: any, page: any, filters: any): number
	local last = tonumber(raw)
	if type(last) ~= "number" or last ~= last or last == math.huge then
		last = 1
	end
	last = math.max(1, math.floor(last))
	local f = M.sanitize(filters)
	if f.sorting == "relevance" and (type(f.query) ~= "string" or f.query == "") then
		return math.max(1, last - 1)
	end
	return last
end

-- Opciones de `we wallhaven search`, con la página ya traducida a la de la
-- API. La key es opcional; sin ella la API sólo devuelve SFW.
function M.opts(filters: any, page: any, api_key: string?): any
	local f = M.sanitize(filters)
	local opts: any = { page = M.api_page(page, f) }
	for _, key in ipairs(FILTER_KEYS) do
		-- `resmode` sin `res` no viaja: sanitize ya lo deja afuera, y acá se
		-- vuelve a descartar por si el filtro crudo lo traía.
		if key ~= "resmode" or f.res ~= nil then
			opts[key] = f[key]
		end
	end
	if type(api_key) == "string" and api_key ~= "" then
		opts.api_key = api_key
	end
	return opts
end

-- Argumentos completos (los arma cli, que es dueño de la tabla de flags).
function M.args(filters: any, page: any, api_key: string?): { string }
	return cli.wallhaven_args(M.opts(filters, page, api_key))
end

-- La respuesta puede venir tal cual la API (`{ data, meta }`) o ya aplanada
-- por el CLI (`{ items, last_page }`). Se aceptan las dos.
function M.entries(decoded: any): { any }
	if type(decoded) ~= "table" then
		return {}
	end
	if type(decoded.items) == "table" then
		return decoded.items
	end
	if type(decoded.data) == "table" then
		return decoded.data
	end
	return decoded
end

function M.total_pages(decoded: any): number
	if type(decoded) ~= "table" then
		return 1
	end
	local direct = tonumber(decoded.last_page) or tonumber(decoded.lastPage)
	if direct then
		return math.max(1, math.floor(direct))
	end
	local meta = decoded.meta
	if type(meta) == "table" then
		local last = tonumber(meta.last_page)
		if last then
			return math.max(1, math.floor(last))
		end
	end
	return 1
end

-- Los 5 colores dominantes de la API; el filtro por color los usa tal cual.
local function hex_colors(raw: any): { string }?
	if type(raw) ~= "table" then
		return nil
	end
	local out: { string } = {}
	for _, value in ipairs(raw) do
		if type(value) == "string" and string.match(value, "^#%x%x%x%x%x%x$") ~= nil then
			out[#out + 1] = string.lower(value)
		end
	end
	return if #out > 0 then out else nil
end

local function thumb_of(raw: any): string?
	local thumbs = raw.thumbs
	if type(thumbs) == "table" then
		if type(thumbs.large) == "string" then
			return thumbs.large
		end
		if type(thumbs.original) == "string" then
			return thumbs.original
		end
	end
	if type(raw.thumb_url) == "string" then
		return raw.thumb_url
	end
	return nil
end

-- Un resultado a la forma del panel: `full` es la imagen original (la que se
-- descarga), `thumb_url` la miniatura remota (el service la baja por partes).
function M.normalize(raw: any): any?
	if type(raw) ~= "table" then
		return nil
	end
	local id = raw.id
	if type(id) ~= "string" or id == "" then
		return nil
	end
	local full = raw.path
	if type(full) ~= "string" or full == "" then
		full = raw.full
	end
	local title = raw.resolution
	if type(title) ~= "string" or title == "" then
		title = raw.title
	end
	return {
		id = id,
		title = (type(title) == "string" and title ~= "") and title or id,
		type = "wallhaven",
		full = (type(full) == "string" and full ~= "") and full or nil,
		thumb_url = thumb_of(raw),
		page_url = type(raw.url) == "string" and raw.url or raw.page_url,
		bytes = tonumber(raw.file_size) or tonumber(raw.bytes) or 0,
		purity = type(raw.purity) == "string" and raw.purity or nil,
		colors = hex_colors(raw.colors),
	}
end

function M.normalize_all(raw: any): { any }
	local items: { any } = {}
	for _, entry in ipairs(M.entries(raw)) do
		local item = M.normalize(entry)
		if item then
			items[#items + 1] = item
		end
	end
	return items
end

-- Suma páginas sin duplicados: la lista acumulada es la que navega el panel.
function M.merge(existing: { any }?, fresh: { any }?): ({ any }, number)
	local out: { any } = {}
	local known: { [string]: boolean } = {}
	for _, list in ipairs({ existing or {}, fresh or {} }) do
		for _, item in ipairs(list) do
			if type(item) == "table" and type(item.id) == "string" and not known[item.id] then
				known[item.id] = true
				out[#out + 1] = item
			end
		end
	end
	return out, #out - #(existing or {})
end

-- La API rota el seed por request: `seed` no es estable y pedir "la misma
-- página" devuelve otro set. Por eso el lote se pagina de verdad y el dedupe
-- por id compensa los repetidos; si una página no trae nada nuevo, el lote
-- sigue con la siguiente.
M.BATCH_PAGES = 3
M.PER_PAGE = 24

-- ¿Queda algo por pedir? El cupo manda sobre la última página.
function M.has_more(page: any, last_page: any, count: any, cap: any): boolean
	local p = finite_page(page)
	local last = tonumber(last_page)
	if type(last) ~= "number" or last ~= last then
		last = 1
	end
	local n = tonumber(count) or 0
	local limit = tonumber(cap) or 0
	if limit > 0 and n >= limit then
		return false
	end
	return p < math.max(1, math.floor(last))
end

-- Páginas de un lote: nunca más de `max` (tope de ritmo de la API), más allá
-- de la última, ni más de lo que falta para el cupo.
function M.batch_size(page: any, last_page: any, count: any, cap: any, max: any): number
	if not M.has_more(page, last_page, count, cap) then
		return 0
	end
	local p = finite_page(page)
	local last = math.max(1, math.floor(tonumber(last_page) or 1))
	local n = tonumber(count) or 0
	local limit = tonumber(cap) or 0
	local pages = math.min(math.floor(tonumber(max) or M.BATCH_PAGES), last - p)
	if limit > 0 then
		local missing = math.max(0, limit - n)
		pages = math.min(pages, math.max(1, math.ceil(missing / M.PER_PAGE)))
	end
	return math.max(0, pages)
end

-- Extensión del archivo remoto, para no guardar un PNG como .jpg.
function M.extension(item: any): string
	if type(item) == "table" and type(item.full) == "string" then
		local ext = string.match(item.full, "%.(%w+)$")
		if ext then
			return string.lower(ext)
		end
	end
	return "jpg"
end

-- `we wallhaven search`. Devuelve (items, last_page, nil) o (nil, nil, error).
function M.fetch(filters: any, page: any, api_key: string?, cb: (items: { any }?, last_page: number, err: string?) -> ()): ()
	cli.wallhaven(M.opts(filters, page, api_key), function(decoded: any, err: string?)
		if err then
			cb(nil, 0, err)
			return
		end
		cb(M.normalize_all(decoded), M.total_pages(decoded), nil)
	end)
end

return M
