-- undo.lua: every change is appended to Undo\<stamp>.log in the script
-- folder as one tab-separated line, written *before* the next change, so a
-- session can be rolled back even if the script stops half-way.
local U = require("util")
local FS = require("fs")

local M = {}

M.dir = nil      -- set by main: Script.GetBasePath() .. "Undo\\"
M.path = nil
M.lines = {}

local function stamp()
	local d, t
	if Aurora and Aurora.GetDate then d = Aurora.GetDate() end
	if Aurora and Aurora.GetTime then t = Aurora.GetTime() end
	if type(d) == "table" and type(t) == "table" then
		return string.format("%04d%02d%02d_%02d%02d%02d",
			tonumber(d.Year) or 0, tonumber(d.Month) or 0, tonumber(d.Day) or 0,
			tonumber(t.Hour) or 0, tonumber(t.Minute) or 0, tonumber(t.Second) or 0)
	end
	return "session"
end

function M.begin(dir)
	M.dir = dir
	M.path = nil
	M.lines = {}
end

-- record("title", { id = 1, old = "x" })
function M.record(op, fields)
	if not M.path then
		FS.mkdir(M.dir)
		local base = stamp()
		local name, n = base, 1
		while FS.exists(M.dir .. name .. ".log") do
			n = n + 1
			name = base .. "_" .. n
		end
		M.path = M.dir .. name .. ".log"
	end
	local parts = { op }
	for _, k in ipairs(U.keys(fields)) do
		table.insert(parts, k .. "=" .. U.escape(fields[k]))
	end
	table.insert(M.lines, table.concat(parts, "\t"))
	return FS.write(M.path, table.concat(M.lines, "\n") .. "\n")
end

function M.parse(text)
	local out = {}
	for line in string.gmatch(text or "", "[^\n]+") do
		line = string.gsub(line, "\r$", "")
		local parts = U.split(line, "\t")
		local rec = { op = parts[1], f = {} }
		for i = 2, #parts do
			local k, v = string.match(parts[i], "^([^=]+)=(.*)$")
			if k then rec.f[k] = U.unescape(v) end
		end
		table.insert(out, rec)
	end
	return out
end

-- Logs that have not been undone yet, newest first.
function M.list(dir)
	local out = {}
	for _, f in ipairs(FS.files(dir)) do
		if string.find(f, "%.log$") then table.insert(out, f) end
	end
	table.sort(out, function(a, b) return a > b end)
	return out
end

return M
