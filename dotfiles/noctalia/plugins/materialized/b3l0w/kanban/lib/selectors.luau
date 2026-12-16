--!nonstrict
-- Selectores puros del tablero y los feeds: deciden QUÉ filas se dibujan.
-- El contexto llega por `ctx`; no leen `S` ni la config global.

local format = require("./format.luau")

local M = {}

local REASON_GROUP = {
	assign = "assigned",
	author = "assigned",
	review_requested = "attention",
	team_mention = "attention",
	mention = "attention",
}

function M.list(value: any): { any }
	return if type(value) == "table" then value else {}
end

function M.card_assignees(card: any): { string }
	return M.list(card.assignees)
end

function M.card_labels(card: any): { any }
	return M.list(card.labels)
end

function M.has_login(logins: { string }, wanted: string): boolean
	if wanted == "" then
		return false
	end
	for _, login in ipairs(logins) do
		if string.lower(tostring(login)) == string.lower(wanted) then
			return true
		end
	end
	return false
end

-- ctx: search, assignee, label, staleOnly, login, staleDays
function M.card_matches(card: any, ctx: any): boolean
	local c = ctx or {}
	local needle = string.lower(tostring(c.search or ""))
	if needle ~= "" then
		local haystack = string.lower(
			tostring(card.title or "") .. " " .. tostring(card.number or "") .. " " .. tostring(card.author or "")
		)
		if not string.find(haystack, needle, 1, true) then
			local hit = false
			for _, label in ipairs(M.card_labels(card)) do
				if string.find(string.lower(tostring(label.name or "")), needle, 1, true) then
					hit = true
				end
			end
			for _, login in ipairs(M.card_assignees(card)) do
				if string.find(string.lower(tostring(login)), needle, 1, true) then
					hit = true
				end
			end
			if not hit then
				return false
			end
		end
	end
	local assignees = M.card_assignees(card)
	if c.assignee == "mine" and not M.has_login(assignees, tostring(c.login or "")) then
		return false
	elseif c.assignee == "unassigned" and #assignees > 0 then
		return false
	end
	if c.label ~= nil and c.label ~= "all" then
		local hit = false
		for _, label in ipairs(M.card_labels(card)) do
			if tostring(label.name or "") == c.label then
				hit = true
			end
		end
		if not hit then
			return false
		end
	end
	if c.staleOnly and format.days_since(tostring(card.updatedAt or "")) < (tonumber(c.staleDays) or 7) then
		return false
	end
	return true
end

function M.filtered_cards(cards: any, ctx: any): { any }
	local out = {}
	for _, card in ipairs(M.list(cards)) do
		if type(card) == "table" and M.card_matches(card, ctx) then
			out[#out + 1] = card
		end
	end
	return out
end

function M.all_cards(board: any): { any }
	local out = {}
	for _, column in ipairs(M.list(M.list(board).columns)) do
		for _, card in ipairs(M.list(column.cards)) do
			out[#out + 1] = card
		end
	end
	return out
end

function M.all_labels(board: any): { string }
	local seen = {}
	local out = {}
	for _, column in ipairs(M.list(M.list(board).columns)) do
		for _, card in ipairs(M.list(column.cards)) do
			for _, label in ipairs(M.card_labels(card)) do
				local name = tostring(label.name or "")
				if name ~= "" and not seen[name] then
					seen[name] = true
					out[#out + 1] = name
				end
			end
		end
	end
	table.sort(out)
	return out
end

function M.column_name(column: any, tr: any): string
	if column.state == "open" then
		return tr("board.open")
	elseif column.state == "closed" then
		return tr("board.closed")
	end
	return tostring(column.name or "")
end

function M.column_names(board: any, tr: any): { string }
	local out = {}
	for _, column in ipairs(M.list(M.list(board).columns)) do
		out[#out + 1] = M.column_name(column, tr)
	end
	return out
end

function M.column_index(board: any, column: any, tr: any): number
	local wanted = M.column_name(column, tr)
	for index, name in ipairs(M.column_names(board, tr)) do
		if name == wanted then
			return index - 1
		end
	end
	return 0
end

function M.reason_group(reason: string): string
	return REASON_GROUP[reason] or "updates"
end

-- B4: el service publica `scope` y, si un PR entró por dos búsquedas, `scopes`.
function M.scope_matches(item: any, wanted: string): boolean
	if wanted == "all" or wanted == "" then
		return true
	end
	return tostring(item.scope or "") == wanted or (type(item.scopes) == "table" and item.scopes[wanted] == true)
end

function M.activity_rows(feed: any, tab: string, state: string, defaultScope: string?): { any }
	local data = M.list(feed)
	if tab == "actions" then
		return M.list(data.runs)
	end
	local source = if tab == "issues" then M.list(data.issues) else M.list(data.prs)
	local wanted = if state ~= "all" then state elseif tostring(defaultScope or "") ~= "" then defaultScope else "all"
	local rows = {}
	for _, item in ipairs(source) do
		if M.scope_matches(item, wanted) then
			rows[#rows + 1] = item
		end
	end
	return rows
end

local EVENT_TEXT = {
	WatchEvent = function(tr: any, item: any, repo: string) return tr("events.starred") .. " · " .. repo end,
	PushEvent = function(tr: any, item: any, repo: string) return tr("events.pushed") .. " · " .. repo .. " (" .. tostring(item.ref or "") .. ")" end,
	ForkEvent = function(tr: any, item: any, repo: string) return tr("events.forked") .. " · " .. tostring(item.forkee or repo) end,
	ReleaseEvent = function(tr: any, item: any, repo: string) return tr("events.release_published") .. " · " .. tostring(item.releaseName or "") .. " · " .. repo end,
	PullRequestEvent = function(tr: any, item: any, repo: string) return tr("events.pull_request_updated") .. " · " .. tostring(item.prTitle or "") .. " · " .. repo end,
	IssuesEvent = function(tr: any, item: any, repo: string) return tr("events.issue_updated") .. " · " .. tostring(item.issueTitle or "") .. " · " .. repo end,
}

function M.event_text(item: any, tr: any): string
	local eventType = tostring(item.type or "")
	local repo = tostring(item.repo or "")
	local build = EVENT_TEXT[eventType]
	if build ~= nil then
		return build(tr, item, repo)
	end
	return eventType .. " · " .. repo
end

function M.ignored(list: any, value: string): boolean
	for _, item in ipairs(M.list(list)) do
		if string.lower(tostring(item)) == string.lower(value) then
			return true
		end
	end
	return false
end

function M.label_options(board: any, tr: any): { string }
	local options = { tr("filter.all") }
	for _, name in ipairs(M.all_labels(board)) do
		options[#options + 1] = name
	end
	return options
end

-- Una línea con el conteo de cada dataset: prueba qué recibe cada vista.
function M.view_stats(feedData: any, metaData: any): string
	local f = M.list(feedData)
	local m = M.list(metaData)
	local calendar = f.calendar
	local weeks = type(calendar) == "table" and #M.list(calendar.weeks) or 0
	local viewer = type(m.viewer) == "table" and m.viewer or {}
	return "notif=" .. tostring(#M.list(f.notifications))
		.. " unread=" .. tostring(tonumber(f.unread) or 0)
		.. " prs=" .. tostring(#M.list(f.prs))
		.. " issues=" .. tostring(#M.list(f.issues))
		.. " runs=" .. tostring(#M.list(f.runs))
		.. " events=" .. tostring(#M.list(f.events))
		.. " releases=" .. tostring(#M.list(f.releases))
		.. " weeks=" .. tostring(weeks)
		.. " contrib=" .. tostring(type(calendar) == "table" and tonumber(calendar.total) or 0)
		.. " repos=" .. tostring(#M.list(m.repos))
		.. " projects=" .. tostring(#M.list(m.projects))
		.. " viewer=" .. tostring(viewer.login or "")
end

return M
