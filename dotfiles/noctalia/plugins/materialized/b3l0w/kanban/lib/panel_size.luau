--!nonstrict
-- Geometría pura del panel: anchos, altos estimados y topes de viewport.
-- Recibe números y tablas; no lee `getConfig` ni `state`.

local tokens = require("./tokens.luau")

local M = {}

M.PANEL_W = 880
M.PANEL_H = 640
M.FLOAT_W = 1300
M.FLOAT_H = 860
M.PAD = 20
M.BODY_MIN_H = 220
M.REPO_ROW_H = 48
M.REPO_STACK = 34 + 1 + 34 + 20

function M.width(mode: string?): number
	return if mode == "float" then M.FLOAT_W else M.PANEL_W
end

function M.height(mode: string?): number
	return if mode == "float" then M.FLOAT_H else M.PANEL_H
end

function M.chromeH(parts: { number }?): number
	local total = 0
	for _, alto in ipairs(parts or tokens.panel.CHROME) do
		total = total + alto
	end
	return total
end

-- El host ya inseta la superficie: se descuenta el padding vertical una vez.
function M.bodyHeight(mode: string?, chrome: number?): number
	return math.max(M.BODY_MIN_H, M.height(mode) - M.PAD - (chrome or M.chromeH()))
end

function M.innerWidth(mode: string?): number
	return M.width(mode) - M.PAD
end

function M.columnMin(mode: string?): number
	return if mode == "float" then tokens.board.COL_MIN_FLOAT else tokens.board.COL_MIN
end

function M.columnWidth(inner: number, count: number, gap: number, minW: number?): number
	local min = minW or tokens.board.COL_MIN
	return math.max(min, math.floor((inner - gap * (count - 1)) / count))
end

-- Columnas que entran con un ancho mínimo; el llamador aplica su propio tope.
function M.columnsFit(inner: number, gap: number, minW: number, max: number): number
	local fit = math.floor((inner + gap) / (minW + gap))
	return math.max(1, math.min(max, fit))
end

function M.boardViewport(bodyH: number, headerH: number, gap: number): number
	return math.max(tokens.board.MIN_VIEWPORT_H, bodyH - headerH - gap)
end

-- El texto semibold mide ~0,55 del tamaño de fuente por carácter.
function M.titleLines(title: string, textWidth: number, fontSize: number): number
	local perLine = math.max(8, math.floor(textWidth / (fontSize * 0.55)))
	return math.min(2, math.max(1, math.ceil(#title / perLine)))
end

-- `show` = { labels = bool, assignees = bool }; nil = mostrar ambos.
function M.cardHeight(card: any, textWidth: number, density: string?, show: any): number
	local compact = density == "compact"
	local pad = if compact then 8 else if density == "comfortable" then 12 else 10
	local fontSize = if compact then 11 else 12
	local lines = M.titleLines(tostring(card.title or ""), textWidth, fontSize)
	local alto = pad * 2 + tokens.card.META_H + lines * tokens.card.TITLE_LINE_H + tokens.card.ACTIONS_H
	local gaps = 2 * tokens.card.GAP
	local labels = type(card.labels) == "table" and card.labels or {}
	local assignees = type(card.assignees) == "table" and card.assignees or {}
	if #labels > 0 and (show == nil or show.labels ~= false) then
		alto = alto + tokens.card.LABELS_H
		gaps = gaps + tokens.card.GAP
	end
	if #assignees > 0 and (show == nil or show.assignees ~= false) then
		alto = alto + tokens.card.ASSIGNEE_H
		gaps = gaps + tokens.card.GAP
	end
	return alto + gaps
end

function M.columnContentHeight(cards: { any }, limit: number, textWidth: number, density: string?, show: any): number
	local alto = 0
	local count = 0
	for index, card in ipairs(cards) do
		if index > limit then
			break
		end
		alto = alto + M.cardHeight(card, textWidth, density, show)
		count = count + 1
	end
	if count == 0 then
		return tokens.board.EMPTY_H
	end
	alto = alto + (count - 1) * tokens.board.SCROLL_GAP
	if #cards > limit then
		alto = alto + tokens.board.SCROLL_GAP + tokens.board.MORE_LINE_H
	end
	return alto
end

function M.reposViewportHeight(bodyH: number, repos: { any }, projects: { any }): number
	local content = #repos * M.REPO_ROW_H
	if #repos > 1 then
		content = content + (#repos - 1) * tokens.space.xs
	end
	local arriba = M.REPO_STACK
	if #projects > 0 then
		arriba = arriba + 20 + #projects * M.REPO_ROW_H
	end
	return math.max(60, math.min(content, bodyH - arriba))
end

function M.heatmapFit(inner: number, gutter: number, cell: number, gap: number): number
	return math.max(tokens.heat.MIN_FIT, math.floor((inner - tokens.heat.PAD - gutter) / (cell + gap)))
end

return M
