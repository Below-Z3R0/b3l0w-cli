--!strict
-- Dominio colors del service: qué item tiene paleta, dónde se cachea y cuándo
-- se pide a matugen. La parte pura vive en `lib/colors.luau`; acá se usa el
-- host (`noctalia.*`) y se muta el item para que el catálogo lo publique.

local colors_util = require("../colors.luau")

local M = {}

-- Tope de conversiones por tick: matugen tarda ~1 s por imagen y no puede
-- encadenar decenas de procesos en un solo update.
local MAX_JOBS = 3

type Deps = {
	S: any,
	quote: (string) -> string,
	publish_catalog: () -> (),
	now: () -> number,
}

type Colors = {
	dir: () -> string,
	source_path: (any) -> string?,
	apply_cached_colors: ({ any }?) -> (),
	generate_colors: () -> (),
}

function M.make(deps: Deps): Colors
	local S = deps.S

	local function dir(): string
		return (S.dataDir or "/tmp") .. "/colors"
	end

	-- La imagen que analiza matugen: el thumb (video o imagen escaneada), el
	-- preview del workshop o una imagen local. Un video sin thumb no sirve.
	local function source_path(item: any): string?
		if type(item) ~= "table" then
			return nil
		end
		if type(item.thumb) == "string" and item.thumb ~= "" then
			return item.thumb
		end
		if type(item.preview) == "string" and item.preview ~= "" then
			return item.preview
		end
		if type(item.file) == "string" and string.match(string.lower(item.file), "%.(png|jpg|jpeg|webp|bmp)$") then
			return item.file
		end
		return nil
	end

	local function leer(dest: string): { dark: string?, light: string? }?
		local raw = noctalia.readFile(dest)
		if type(raw) ~= "string" or raw == "" then
			return nil
		end
		return colors_util.parse(raw)
	end

	local function aplicar(lista: { any }?): boolean
		local cambio = false
		for _, item in ipairs(lista or S.items or {}) do
			if type(item) == "table" and item.colors == nil then
				local source = source_path(item)
				if source then
					local parsed = leer(colors_util.cache_path(dir(), source))
					if parsed then
						item.colors = parsed
						cambio = true
					end
				end
			end
		end
		return cambio
	end

	-- Engancha las paletas ya cacheadas (el catálogo se recrea en cada
	-- escaneo y los items nuevos vienen sin `colors`).
	local function apply_cached_colors(lista: { any }?)
		aplicar(lista)
	end

	local function disponibles(): boolean
		if S.matugenAvailable == nil then
			local hay = type(noctalia.commandExists) == "function" and noctalia.commandExists("matugen") == true
			S.matugenAvailable = hay
		end
		return S.matugenAvailable == true
	end

	local function generate_colors()
		if not disponibles() then
			return
		end
		local d = dir()
		noctalia.runAsync("mkdir -p " .. deps.quote(d), nil, 3000)
		S.colorsTried = S.colorsTried or {}
		local started = 0
		for _, item in ipairs(S.items or {}) do
			if started >= MAX_JOBS then
				break
			end
			if type(item) == "table" and item.colors == nil then
				local source = source_path(item)
				if source then
					local dest = colors_util.cache_path(d, source)
					if noctalia.fileExists(dest) then
						local parsed = leer(dest)
						if parsed then
							item.colors = parsed
							deps.publish_catalog()
						end
					elseif not S.colorsTried[dest] then
						started = started + 1
						S.colorsTried[dest] = deps.now()
						noctalia.runAsync(colors_util.command(source, dest), function(result: any)
							local parsed = leer(dest)
							if parsed then
								item.colors = parsed
								deps.publish_catalog()
							else
								local code = type(result) == "table" and result.exitCode or -1
								noctalia.log("[colors] fallo code=" .. tostring(code))
							end
						end, 15000)
					end
				end
			end
		end
	end

	return {
		dir = dir,
		source_path = source_path,
		apply_cached_colors = apply_cached_colors,
		generate_colors = generate_colors,
	}
end

return M
