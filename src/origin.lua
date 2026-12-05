-- origin.lua: where a title update came from.
-- Aurora's database does not record it, but there is a reliable hint: a TU
-- that came with the game (a repacker's release or copied by the user) has its
-- file at the live path (Content\...\000B0000 or Cache), while a TU downloaded
-- through Aurora exists only in Aurora's own cache until it is enabled.
-- Aurora removes inactive TU files from the live path when the game starts,
-- so every observation is remembered in tu_origin.txt.
local U = require("util")
local FS = require("fs")

local M = {}
M.base = ""
M.name = "tu_origin.txt"

function M.path() return M.base .. M.name end

function M.load()
	local map = {}
	local text = FS.read(M.path())
	for line in string.gmatch(text or "", "[^\n]+") do
		local hash, origin = string.match(line, "^(%x+)\t(%a+)")
		if hash then map[string.upper(hash)] = origin end
	end
	return map
end

function M.save(map)
	local lines = { "# Library Fixer: where each title update came from (disk = came with the game)" }
	for _, h in ipairs(U.keys(map)) do table.insert(lines, h .. "\t" .. map[h]) end
	return FS.write(M.path(), table.concat(lines, "\r\n") .. "\r\n")
end

-- Fill tu.Origin ("disk" or "aurora") for every TU and remember new facts.
function M.annotate(tus, drives)
	local map = M.load()
	local changed = false
	for _, tu in ipairs(tus) do
		local key = string.upper(tu.Hash ~= "" and tu.Hash or tu.FileName)
		local mp = drives[string.upper(tu.LiveDeviceId)]
		local onDisk = mp and FS.exists(mp .. tu.LivePath .. tu.FileName)
		if onDisk and map[key] ~= "disk" then
			map[key] = "disk"
			changed = true
		end
		tu.Origin = map[key] or "aurora"
	end
	if changed then M.save(map) end
end

return M
