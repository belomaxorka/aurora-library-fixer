-- unity.lua: cover downloader for XboxUnity with automatic retries.
-- Uses the plain-HTTP API (the console's TLS stack can't talk to modern
-- HTTPS endpoints): http://xboxunity.net/api/covers/<TitleID> returns a JSON
-- list whose "url" points to http://assets.xboxunity.net/api/boxart/<id>.
local U = require("util")
local FS = require("fs")
local C = require("config")
local I = require("i18n")
local json = require("json")
local L = I.L

local M = {}

M.base = ""             -- script folder, set by main
M.status = function() end

local function canceled()
	return Script and Script.IsCanceled and Script.IsCanceled() == true
end

local function sleep(seconds)
	for _ = 1, seconds do
		if canceled() then return end
		if Thread and Thread.Sleep then Thread.Sleep(1000) end
	end
end
M.sleep = sleep

-- Aurora's Http.Get may append leftover buffer bytes after the body, so cut
-- the text after the last closing bracket if the first parse fails.
function M.decode(text)
	if type(text) ~= "string" then return nil end
	local ok, v = pcall(json.decode, text)
	if ok then return v end
	local last = 0
	for i = #text, 1, -1 do
		local c = string.sub(text, i, i)
		if c == "]" or c == "}" then last = i break end
	end
	if last == 0 then return nil end
	ok, v = pcall(json.decode, string.sub(text, 1, last))
	if ok then return v end
	return nil
end

-- GET with retries. validate(resp) -> true | false, reason | false, "notfound"
function M.fetch(url, relPath, validate, label)
	local cfg = C.unity
	local lastErr = "?"
	for attempt = 1, cfg.attempts do
		if canceled() then return nil, "canceled" end
		local ok, r
		if relPath then ok, r = pcall(Http.Get, url, relPath) else ok, r = pcall(Http.Get, url) end
		local good, err = false
		if not ok then
			err = tostring(r)
		elseif type(r) ~= "table" then
			err = "no response"
		elseif not r.Success then
			err = "connection failed"
		else
			good, err = validate(r)
		end
		if good then return r, nil, attempt end
		lastErr = err or "invalid response"
		if lastErr == "notfound" then return nil, "notfound", attempt end
		if attempt < cfg.attempts then
			local delay = cfg.delays[attempt] or cfg.delays[#cfg.delays]
			M.status(L("unity_retry", label or url, attempt, cfg.attempts, lastErr, delay))
			sleep(delay)
		end
	end
	return nil, lastErr, cfg.attempts
end

function M.listCovers(titleId)
	local tid = U.hex8(titleId)
	local list
	local r, err = M.fetch(string.format(C.unity.coversUrl, tid), nil, function(resp)
		local v = M.decode(resp.OutputData)
		if type(v) ~= "table" then return false, "bad JSON" end
		if v.Error then return false, "API: " .. tostring(v.Error) end
		list = v
		return true
	end, tid)
	if not r then return nil, err end
	return list
end

-- Official covers first, then by rating.
function M.pick(list)
	local best, bestScore
	for i, c in ipairs(list) do
		if type(c) == "table" and type(c.url) == "string" then
			local score = (c.official == true or c.official == "1" or c.official == 1) and 1000 or 0
			score = score + (tonumber(c.rating) or 0) * 10 - i * 0.001
			if not best or score > bestScore then best, bestScore = c, score end
		end
	end
	return best
end

local function isImage(data)
	if type(data) ~= "string" or #data < 4 then return false end
	return string.sub(data, 1, 3) == "\255\216\255" or string.sub(data, 1, 4) == "\137PNG"
end

function M.downloadCover(item, cover)
	local rel = C.unity.downloadDir .. U.hex8(item.TitleId) .. "_" .. U.hex8(item.Id) .. ".jpg"
	local abs = M.base .. rel
	FS.mkdir(M.base .. C.unity.downloadDir)
	local expected = tonumber(cover.filesize) or 0
	local r, err = M.fetch(cover.url, rel, function(resp)
		local path = resp.OutputPath or abs
		local size = FS.size(path)
		if size <= 0 then return false, "empty file" end
		if expected > 0 and size ~= expected then
			FS.delete(path)
			return false, "size " .. size .. " ~= " .. expected
		end
		if not isImage(FS.read(path)) then
			FS.delete(path)
			return false, "not an image"
		end
		abs = path
		return true
	end, item.Name)
	if not r then return nil, err end
	return abs
end

-- Retry queue ---------------------------------------------------------------
function M.queuePath() return M.base .. C.unity.queueFile end

function M.loadQueue()
	local q = {}
	local text = FS.read(M.queuePath())
	for line in string.gmatch(text or "", "[^\n]+") do
		local p = U.split(string.gsub(line, "\r$", ""), "\t")
		local id = tonumber(p[1])
		if id then q[id] = { id = id, tries = tonumber(p[2]) or 0, err = U.unescape(p[3] or "") } end
	end
	return q
end

function M.saveQueue(q)
	local lines = {}
	for _, id in ipairs(U.keys(q)) do
		local e = q[id]
		table.insert(lines, e.id .. "\t" .. e.tries .. "\t" .. U.escape(e.err))
	end
	if #lines == 0 then
		if FS.exists(M.queuePath()) then FS.delete(M.queuePath()) end
		return true
	end
	return FS.write(M.queuePath(), table.concat(lines, "\n") .. "\n")
end

function M.queueCount()
	local n = 0
	for _ in pairs(M.loadQueue()) do n = n + 1 end
	return n
end

-- Download covers for a list of content items.
-- Returns { ok = {{item, path}}, notfound = {item}, failed = {item} }.
function M.run(items, progress)
	local res = { ok = {}, notfound = {}, failed = {} }
	local q = M.loadQueue()
	for i, it in ipairs(items) do
		if canceled() then break end
		if progress then progress(i, #items, it) end
		M.status(L("unity_listing", it.Name))
		local list, err = M.listCovers(it.TitleId)
		local path
		if list then
			local c = M.pick(list)
			if not c then
				err = "notfound"
			else
				M.status(L("unity_downloading", it.Name))
				path, err = M.downloadCover(it, c)
			end
		end
		if path then
			table.insert(res.ok, { item = it, path = path })
			q[it.Id] = nil
		elseif err == "notfound" then
			table.insert(res.notfound, it)
			q[it.Id] = nil
		elseif err ~= "canceled" then
			table.insert(res.failed, it)
			local e = q[it.Id] or { id = it.Id, tries = 0 }
			e.tries = e.tries + 1
			e.err = tostring(err)
			q[it.Id] = e
		end
	end
	M.saveQueue(q)
	return res
end

-- Set of TU hashes XboxUnity knows for a TitleID (all MediaIDs), or nil if
-- XboxUnity could not be reached. Aurora's TitleUpdates.Hash uses the same
-- value ("tuhash"), so a TU missing here cannot have come from Aurora's
-- downloader.
function M.knownTuHashes(titleId)
	local tid = U.hex8(titleId)
	local set
	local r = M.fetch(string.format(C.unity.tuInfoUrl, tid), nil, function(resp)
		local v = M.decode(resp.OutputData)
		if type(v) ~= "table" then return false, "bad JSON" end
		set = {}
		for _, m in ipairs(v.MediaIDS or {}) do
			for _, u in ipairs(m.Updates or {}) do
				if type(u.hash) == "string" then set[string.upper(u.hash)] = true end
			end
		end
		return true
	end, tid)
	if not r then return nil end
	return set
end

-- Apply a downloaded cover to a content item. On Aurora 0.7b the signature is
-- Content.SetAsset(contentId, ...) with 3 or 4 arguments; the order of path
-- and asset type is tried both ways (a wrong order fails the type check
-- before anything is changed).
function M.apply(item, path)
	local BOXART = 4 -- AssetFlag.Boxart
	local lastErr = "?"
	for _, args in ipairs({ { item.Id, path, BOXART }, { item.Id, BOXART, path } }) do
		local ok, r = pcall(Content.SetAsset, args[1], args[2], args[3])
		if ok then
			if r == false then return false, "SetAsset returned false" end
			return true
		end
		lastErr = tostring(r)
		if not string.find(lastErr, "bad argument") then break end
	end
	return false, lastErr
end

return M
