-- actions.lua: applies fixes produced by checks.lua and rolls them back.
local U = require("util")
local DB = require("db")
local FS = require("fs")
local UNDO = require("undo")

local M = {}

local function setTitle(id, name)
	local ok, r = pcall(Content.SetTitle, id, name)
	if not ok then return false, tostring(r) end
	if r == false then return false, "Content.SetTitle" end
	return true
end

local function setDescription(id, text)
	local ok, r = pcall(Content.SetDescription, id, text)
	if not ok then return false, tostring(r) end
	if r == false then return false, "Content.SetDescription" end
	return true
end

local function keyboard(title, prompt, default)
	local ok, r = pcall(Script.ShowKeyboard, title, prompt, default or "", 0)
	if not ok or type(r) ~= "table" or r.Canceled then return nil end
	local s = U.trim(r.Buffer or r.Text or "")
	if s == "" then return nil end
	return s
end

local handlers = {}

handlers.rename = function(fx)
	local d = fx.data
	local new = d.new
	if not new then
		new = keyboard(fx.title, d.prompt or fx.title, d.old)
		if not new then return false, "canceled" end
	end
	if new == d.old then return true end
	UNDO.record("title", { id = d.id, old = d.old })
	return setTitle(d.id, new)
end

handlers.edit_desc = function(fx)
	local d = fx.data
	local text = d.new or keyboard(fx.title, fx.prompt or fx.name, d.old)
	if not text then return false, "canceled" end
	UNDO.record("desc", { id = d.id, old = d.old })
	return setDescription(d.id, text)
end

handlers.hide = function(fx)
	local d = fx.data
	for _, p in ipairs(d.profiles) do
		UNDO.record("unhide", { id = d.id, profile = p })
		local ok, err = DB.exec("INSERT OR IGNORE INTO UserHidden (ContentId, ProfileId) VALUES ("
			.. U.sqlnum(d.id) .. ", " .. U.sqlstr(p) .. ")")
		if not ok then return false, err or "UserHidden" end
	end
	return true
end

handlers.tu_on = function(fx)
	local tu = fx.data.tu
	UNDO.record("tu_off", { tu = tu.Id })
	local ok, err = DB.exec("INSERT OR IGNORE INTO ActiveTitleUpdates (TitleUpdateId) VALUES (" .. U.sqlnum(tu.Id) .. ")")
	if not ok then return false, err end
	return true, nil, { restart = true }
end

handlers.tu_off = function(fx)
	local tu = fx.data.tu
	UNDO.record("tu_on", { tu = tu.Id })
	local ok, err = DB.exec("DELETE FROM ActiveTitleUpdates WHERE TitleUpdateId = " .. U.sqlnum(tu.Id))
	if not ok then return false, err end
	return true, nil, { restart = true }
end

-- Remove an Aurora title update entry (database rows only; files stay).
handlers.tu_forget = function(fx)
	local tu = fx.data.tu
	UNDO.record("tu_restore", {
		Id = tu.Id, DisplayName = tu.DisplayName, FileName = tu.FileName, LiveDeviceId = tu.LiveDeviceId,
		LivePath = tu.LivePath, TitleId = U.hex8(tu.TitleId), MediaId = U.hex8(tu.MediaId),
		BaseVersion = tu.BaseVersion, Version = tu.Version, Hash = tu.Hash, BackupPath = tu.BackupPath,
		FileSize = tu.FileSize, active = tu.Active and 1 or 0, live = "", copied = 0,
	})
	local ok1, e1 = DB.exec("DELETE FROM ActiveTitleUpdates WHERE TitleUpdateId = " .. U.sqlnum(tu.Id))
	local ok2, e2 = DB.exec("DELETE FROM TitleUpdates WHERE Id = " .. U.sqlnum(tu.Id))
	if not (ok1 and ok2) then return false, e1 or e2 or "sql" end
	return true, nil, { restart = true }
end

-- Remove a TU that no installed game can use: its live file and Aurora's
-- cache copy are moved to <script>\Removed\<hash>\ (not deleted), then the
-- database rows go. Undo moves the files back and restores the rows.
M.removedDir = "Removed\\"
handlers.tu_remove = function(fx, ctx)
	local tu = fx.data.tu
	local base = (ctx and ctx.base) or FS.withslash(Script.GetBasePath())
	local qdir = base .. M.removedDir .. (tu.Hash ~= "" and tu.Hash or ("TU" .. tu.Id)) .. "\\"
	FS.mkdirs(qdir)
	local drives = FS.drives()
	local mp = drives[string.upper(tu.LiveDeviceId)]
	local live = mp and (mp .. tu.LivePath .. tu.FileName) or ""
	local movedLive, movedCache = "", ""
	-- short names: FATX allows at most 42 characters per file name
	if live ~= "" and FS.exists(live) then
		if not FS.move(live, qdir .. "live") then return false, "move failed: " .. live end
		movedLive = qdir .. "live"
	end
	if tu.BackupPath ~= "" and FS.exists(tu.BackupPath) then
		if not FS.move(tu.BackupPath, qdir .. "cache") then return false, "move failed: " .. tu.BackupPath end
		movedCache = qdir .. "cache"
	end
	UNDO.record("tu_unremove", {
		Id = tu.Id, DisplayName = tu.DisplayName, FileName = tu.FileName, LiveDeviceId = tu.LiveDeviceId,
		LivePath = tu.LivePath, TitleId = U.hex8(tu.TitleId), MediaId = U.hex8(tu.MediaId),
		BaseVersion = tu.BaseVersion, Version = tu.Version, Hash = tu.Hash, BackupPath = tu.BackupPath,
		FileSize = tu.FileSize, active = tu.Active and 1 or 0,
		live = live, movedLive = movedLive, movedCache = movedCache,
	})
	local ok1, e1 = DB.exec("DELETE FROM ActiveTitleUpdates WHERE TitleUpdateId = " .. U.sqlnum(tu.Id))
	local ok2, e2 = DB.exec("DELETE FROM TitleUpdates WHERE Id = " .. U.sqlnum(tu.Id))
	if not (ok1 and ok2) then return false, e1 or e2 or "sql" end
	return true, nil, { restart = true }
end

-- Copy one TU from Aurora's cache into its live folder, verify it, then stop
-- Aurora from managing it (so Aurora no longer removes it on game launch).
function M.massApplyOne(tu, drives)
	local mp = drives[string.upper(tu.LiveDeviceId)]
	if not mp then return false, "device " .. tu.LiveDeviceId .. " not mounted" end
	local src = tu.BackupPath
	local dstDir = mp .. tu.LivePath
	if string.sub(dstDir, -1) ~= "\\" then dstDir = dstDir .. "\\" end
	local dst = dstDir .. tu.FileName
	local haveSrc = src ~= "" and FS.exists(src)
	local copied = false
	if FS.exists(dst) then
		-- Already in place (e.g. Aurora re-registered a permanently installed
		-- file during a title update scan; such rows have no cache copy).
		if haveSrc and (FS.size(dst) ~= FS.size(src) or FS.crc(dst) ~= FS.crc(src)) then
			return false, "a different file already exists: " .. dst
		end
	else
		if not haveSrc then return false, "missing " .. (src ~= "" and src or tu.FileName) end
		local size, crc = FS.size(src), FS.crc(src)
		FS.mkdirs(dstDir)
		if not FS.copy(src, dst, false) then return false, "copy failed: " .. dst end
		copied = true
		if FS.size(dst) ~= size or FS.crc(dst) ~= crc then
			FS.delete(dst)
			return false, "verification failed: " .. dst
		end
	end
	UNDO.record("tu_restore", {
		Id = tu.Id, DisplayName = tu.DisplayName, FileName = tu.FileName, LiveDeviceId = tu.LiveDeviceId,
		LivePath = tu.LivePath, TitleId = U.hex8(tu.TitleId), MediaId = U.hex8(tu.MediaId),
		BaseVersion = tu.BaseVersion, Version = tu.Version, Hash = tu.Hash, BackupPath = tu.BackupPath,
		FileSize = tu.FileSize, active = tu.Active and 1 or 0, live = dst, copied = copied and 1 or 0,
	})
	local ok1, e1 = DB.exec("DELETE FROM ActiveTitleUpdates WHERE TitleUpdateId = " .. U.sqlnum(tu.Id))
	local ok2, e2 = DB.exec("DELETE FROM TitleUpdates WHERE Id = " .. U.sqlnum(tu.Id))
	if not (ok1 and ok2) then return false, e1 or e2 or "sql" end
	return true
end

handlers.mass_apply = function(fx)
	local drives = FS.drives()
	local errs = {}
	for _, tu in ipairs(fx.data.tus) do
		local ok, err = M.massApplyOne(tu, drives)
		if not ok then table.insert(errs, tu.FileName .. ": " .. tostring(err)) end
	end
	if #errs > 0 then return false, table.concat(errs, "\n"), { restart = true } end
	return true, nil, { restart = true }
end

-- Apply one fix. Returns ok, err, flags.
function M.apply(fx, ctx)
	local h = handlers[fx.kind]
	if fx.kind == "cover" then
		return false, "use the cover downloader"
	end
	if not h then return false, "unknown fix " .. tostring(fx.kind) end
	local ok, a, b, c = pcall(h, fx, ctx)
	if not ok then return false, tostring(a) end
	return a, b, c
end

-- Undo ----------------------------------------------------------------------
local undoers = {}

undoers.title = function(f) return setTitle(tonumber(f.id), f.old) end
undoers.desc = function(f) return setDescription(tonumber(f.id), f.old) end
undoers.unhide = function(f)
	return DB.exec("DELETE FROM UserHidden WHERE ContentId = " .. U.sqlnum(f.id) .. " AND ProfileId = " .. U.sqlstr(f.profile))
end
undoers.tu_off = function(f)
	return DB.exec("DELETE FROM ActiveTitleUpdates WHERE TitleUpdateId = " .. U.sqlnum(f.tu))
end
undoers.tu_on = function(f)
	return DB.exec("INSERT OR IGNORE INTO ActiveTitleUpdates (TitleUpdateId) VALUES (" .. U.sqlnum(f.tu) .. ")")
end
undoers.tu_restore = function(f)
	local ok, err = DB.exec("INSERT OR IGNORE INTO TitleUpdates (" .. DB.TU_COLS .. ") VALUES ("
		.. U.sqlnum(f.Id) .. ", " .. U.sqlstr(f.DisplayName) .. ", " .. U.sqlstr(f.FileName) .. ", "
		.. U.sqlstr(f.LiveDeviceId) .. ", " .. U.sqlstr(f.LivePath) .. ", "
		.. U.sqlint(U.parsehex(f.TitleId)) .. ", " .. U.sqlint(U.parsehex(f.MediaId)) .. ", "
		.. U.sqlnum(f.BaseVersion) .. ", " .. U.sqlnum(f.Version) .. ", " .. U.sqlstr(f.Hash) .. ", "
		.. U.sqlstr(f.BackupPath) .. ", " .. (tonumber(f.FileSize) and U.sqlnum(f.FileSize) or U.sqlstr(f.FileSize)) .. ")")
	if not ok then return false, err end
	-- Aurora may have re-registered the same file under a new Id meanwhile.
	local id = DB.scalar("SELECT Id AS v FROM TitleUpdates WHERE Hash = " .. U.sqlstr(f.Hash)
		.. " AND LiveDeviceId = " .. U.sqlstr(f.LiveDeviceId) .. " AND LivePath = " .. U.sqlstr(f.LivePath))
	if f.active == "1" and id then
		DB.exec("INSERT OR IGNORE INTO ActiveTitleUpdates (TitleUpdateId) VALUES (" .. U.sqlnum(id) .. ")")
	end
	if f.copied == "1" and f.live and f.live ~= "" then
		FS.delete(f.live) -- Aurora puts the active TU back on the next game launch
	end
	return true
end

undoers.tu_unremove = function(f)
	if f.movedLive and f.movedLive ~= "" then FS.move(f.movedLive, f.live) end
	if f.movedCache and f.movedCache ~= "" then
		FS.mkdirs(string.match(f.BackupPath, "^(.*\\)") or f.BackupPath)
		FS.move(f.movedCache, f.BackupPath)
	end
	return undoers.tu_restore(f)
end

-- Roll back the records of one log in reverse order.
function M.undo(records)
	local done, failed, restart = 0, 0, false
	for i = #records, 1, -1 do
		local r = records[i]
		local h = undoers[r.op]
		local ok = false
		if h then
			local pok, res = pcall(h, r.f)
			ok = pok and res ~= false
		end
		if ok then done = done + 1 else failed = failed + 1 end
		if string.find(r.op, "^tu_") then restart = true end
	end
	return done, failed, restart
end

return M
