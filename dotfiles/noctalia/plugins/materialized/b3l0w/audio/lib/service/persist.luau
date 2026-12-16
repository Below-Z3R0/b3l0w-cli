--!nonstrict
-- Snapshot del service en el directorio de datos del plugin: el panel abre con
-- la última foto conocida en vez de un vacío mientras llega el primer refresco.
--
-- Versión propia (`SNAPSHOT_VERSION`): un archivo de otra versión se ignora en
-- vez de mezclarse con el shape nuevo.

local M = {}

M.FILE = "snapshot.json"
M.VERSION = 1

function M.save(ctx: any): ()
	local S = ctx.S
	ctx.store.save(M.FILE, {
		version = M.VERSION,
		sinks = S.sinks,
		sources = S.sources,
		defaultSinkName = S.defaultSinkName,
		defaultSourceName = S.defaultSourceName,
		at = S.at,
	})
end

function M.load(ctx: any): boolean
	local data = ctx.store.load(M.FILE)
	if type(data) ~= "table" or data.version ~= M.VERSION then
		return false
	end
	local S = ctx.S
	if type(data.sinks) == "table" then
		S.sinks = data.sinks
	end
	if type(data.sources) == "table" then
		S.sources = data.sources
	end
	S.defaultSinkName = data.defaultSinkName
	S.defaultSourceName = data.defaultSourceName
	S.at = tonumber(data.at) or 0
	return true
end

return M
