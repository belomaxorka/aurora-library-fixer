-- origin.lua: where a title update came from, and whether it may be enabled.
--
--   release    its hash is listed in releases.txt: it shipped with the game
--              release (written by tools/make_manifest.py from the sources)
--   community  XboxUnity does not know its hash, so Aurora cannot have
--              downloaded it: a translator's/repacker's own TU from the release
--   aurora     Aurora's log shows it was downloaded through Aurora
--   unknown    none of the above (e.g. an official TU on a game installed
--              before Library Fixer, without a manifest)
--
-- Only "release" and "community" TUs may be enabled, plus any TitleID listed
-- in tu_allow.txt. Facts that are not in the manifest are remembered in
-- tu_origin.txt (Aurora's logs only cover the last two sessions).
local U = require("util")
local FS = require("fs")

local M = {}
M.base = ""
M.logDir = "Game:\\Data\\Logs\\"

local function readLines(path)
	local text = FS.read(path)
	if not text then return {} end
	text = string.gsub(text, "^\239\187\191", "")
	local out = {}
	for line in string.gmatch(text, "[^\n]+") do
		line = string.gsub(line, "\r$", "")
		if not string.find(line, "^%s*#") and not string.find(line, "^%s*$") then table.insert(out, line) end
	end
	return out
end

-- releases.txt ---------------------------------------------------------------
function M.manifest()
	local man = { tus = {}, games = {}, gameTus = {} }
	for _, line in ipairs(readLines(M.base .. "releases.txt")) do
		local p = U.split(line, "\t")
		local key = string.upper(p[2] or "")
		if p[1] == "G" and key ~= "" then
			man.games[key] = p[3] or "?"
			man.gameTus[key] = man.gameTus[key] or {}
		elseif p[1] == "T" and p[3] then
			local h = string.upper(p[3])
			man.tus[h] = p[5] or "?"
			man.gameTus[key] = man.gameTus[key] or {}
			man.gameTus[key][h] = true
		end
	end
	return man
end

-- tu_allow.txt: one TitleID per line --------------------------------------------
function M.allowlist()
	local set = {}
	for _, line in ipairs(readLines(M.base .. "tu_allow.txt")) do
		local tid = string.match(line, "^%s*(%x%x%x%x%x%x%x%x)")
		if tid then set[string.upper(tid)] = true end
	end
	return set
end

-- tu_origin.txt ------------------------------------------------------------------
-- Format v2. "disk" entries written by older builds (which counted any file at
-- the live path, Hdd1:\Cache included) are not trusted and are dropped.
local HEADER = "# Library Fixer tu_origin v2: aurora = downloaded through Aurora, community = unknown to XboxUnity, disk = found disabled in the game's own 000B0000 folder"

function M.load()
	local map = {}
	local text = FS.read(M.base .. "tu_origin.txt") or ""
	local v2 = string.find(text, "tu_origin v2", 1, true) ~= nil
	for _, line in ipairs(readLines(M.base .. "tu_origin.txt")) do
		local hash, origin = string.match(line, "^(%x+)\t(%a+)")
		if hash and (origin == "aurora" or origin == "community" or (origin == "disk" and v2)) then
			map[string.upper(hash)] = origin
		end
	end
	return map
end

function M.save(map)
	local lines = { HEADER }
	for _, h in ipairs(U.keys(map)) do table.insert(lines, h .. "\t" .. map[h]) end
	return FS.write(M.base .. "tu_origin.txt", table.concat(lines, "\r\n") .. "\r\n")
end

-- Hashes of TUs that Aurora downloaded, from its debug logs (the file paths
-- look like Game:\\Data\\TitleUpdates\\<serial>\\<TitleID>\\<hash>\\<file>).
function M.downloadsFromLog()
	local found = {}
	for _, name in ipairs({ "debug.log", "debug.log.last" }) do
		local text = FS.read(M.logDir .. name)
		for line in string.gmatch(text or "", "[^\n]+") do
			if string.find(line, "HTTPEndpoint", 1, true) and string.find(line, "TitleUpdates", 1, true) then
				local h = string.match(line, "TitleUpdates\\+%x+\\+%x%x%x%x%x%x%x%x\\+(%x+)")
				if h and #h == 40 then found[string.upper(h)] = true end
			end
		end
	end
	return found
end

-- Is this TU's file sitting in the game's own Content\...\<TitleID>\000B0000
-- folder (where releases put their updates)? Hdd1:\Cache does not count: it is
-- where Xbox Live / dashboards / Aurora put downloaded updates.
local function inGameFolder(tu, drives)
	local mp = drives[string.upper(tu.LiveDeviceId or "")]
	if not mp then return false end
	local lp = string.upper(tu.LivePath or "")
	if not string.find(lp, "^\\CONTENT\\0000000000000000\\" .. U.hex8(tu.TitleId) .. "\\000B0000\\$") then return false end
	return FS.exists(mp .. tu.LivePath .. tu.FileName)
end

-- Fill tu.Origin and tu.Allowed for every TU; remember new facts.
--
-- "disk": a *disabled* TU whose file is in the game's 000B0000 folder and
-- that Aurora's log does not show as downloaded. An update downloaded through
-- Aurora reaches that folder only after it was enabled and the game started,
-- so a disabled one found there came with the release. (Aurora deletes it at
-- the next launch, which is why the fact is remembered.)
function M.annotate(tus, drives)
	drives = drives or {}
	local map = M.load()
	local man = M.manifest()
	local allow = M.allowlist()
	local changed = false
	for h in pairs(M.downloadsFromLog()) do
		if map[h] ~= "aurora" and not man.tus[h] then map[h] = "aurora"; changed = true end
	end
	for _, tu in ipairs(tus) do
		local h = string.upper(tu.Hash or "")
		if h ~= "" and not man.tus[h] and map[h] == nil and not tu.Active and inGameFolder(tu, drives) then
			map[h] = "disk"
			changed = true
		end
		if man.tus[h] then
			tu.Origin = "release"
		else
			tu.Origin = map[h] or "unknown"
		end
		tu.Allowlisted = allow[U.hex8(tu.TitleId)] == true
		tu.Allowed = tu.Origin == "release" or tu.Origin == "community" or tu.Origin == "disk" or tu.Allowlisted
	end
	if changed then M.save(map) end
	return man
end

-- Record the result of an XboxUnity lookup: hashes that XboxUnity does not
-- know are "community" TUs. `known` is the set of hashes XboxUnity returned
-- for that TitleID.
function M.recordUnity(tus, known)
	local map = M.load()
	local changed = false
	for _, tu in ipairs(tus) do
		local h = string.upper(tu.Hash or "")
		if h ~= "" and not known[h] and map[h] ~= "aurora" and map[h] ~= "community" then
			map[h] = "community"
			changed = true
		end
	end
	if changed then M.save(map) end
	return changed
end

return M
