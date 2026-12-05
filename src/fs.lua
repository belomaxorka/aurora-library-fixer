-- fs.lua: thin, defensive wrappers around Aurora's FileSystem library.
local M = {}

local function call(fn, ...)
	if not fn then return nil end
	local ok, r = pcall(fn, ...)
	if ok then return r end
	return nil
end

local function names(list)
	local out = {}
	if type(list) ~= "table" then return out end
	for _, e in pairs(list) do
		if type(e) == "table" then
			local n = e.Name or e.FileName or e.name
			if n then table.insert(out, n) end
		elseif type(e) == "string" then
			table.insert(out, e)
		end
	end
	table.sort(out)
	return out
end

local function withslash(dir)
	if string.sub(dir, -1) ~= "\\" then dir = dir .. "\\" end
	return dir
end

M.withslash = withslash

-- File names (not paths) in a directory.
function M.files(dir)
	return names(call(FileSystem.GetFiles, withslash(dir) .. "*"))
end

function M.dirs(dir)
	return names(call(FileSystem.GetDirectories, withslash(dir) .. "*"))
end

function M.exists(path)
	return call(FileSystem.FileExists, path) == true
end

function M.size(path)
	return tonumber(call(FileSystem.GetFileSize, path)) or -1
end

function M.read(path)
	local r = call(FileSystem.ReadFile, path)
	if type(r) == "string" then return r end
	return nil
end

function M.write(path, data)
	return call(FileSystem.WriteFile, path, data) == true
end

function M.mkdir(path)
	return call(FileSystem.CreateDirectory, path) == true
end

function M.copy(src, dst, overwrite)
	return call(FileSystem.CopyFile, src, dst, overwrite == true) == true
end

function M.delete(path)
	return call(FileSystem.DeleteFile, path) == true
end

-- Move a file. FileSystem.MoveFile fails across mount points (Hdd1: ->
-- Game:, even on the same partition), so fall back to copy + verify + delete.
function M.move(src, dst)
	if call(FileSystem.MoveFile, src, dst, false) == true and M.exists(dst) and not M.exists(src) then
		return true
	end
	if M.exists(dst) or not M.exists(src) then return false end
	local size = M.size(src)
	if not M.copy(src, dst, false) then return false end
	if M.size(dst) ~= size then
		M.delete(dst)
		return false
	end
	return M.delete(src)
end

function M.rename(a, b)
	return call(FileSystem.Rename, a, b) == true
end

function M.crc(path)
	local r = call(Aurora.Crc32HashFile, path)
	if type(r) == "string" then return string.upper(r) end
	return nil
end

-- Serial -> mount point ("Hdd1:"), as used by TitleUpdates.LiveDeviceId.
function M.drives()
	local map = {}
	local list = call(FileSystem.GetDrives, false)
	if type(list) == "table" then
		for _, d in pairs(list) do
			if type(d) == "table" and d.Serial and d.MountPoint then
				local mp = tostring(d.MountPoint)
				mp = string.gsub(mp, "\\$", "")
				map[string.upper(tostring(d.Serial))] = mp
			end
		end
	end
	return map
end

-- Create every directory of a path like "Hdd1:\a\b\c\".
function M.mkdirs(path)
	local drive, rest = string.match(path, "^([^\\]+:)\\(.*)$")
	if not drive then return M.mkdir(path) end
	local cur = drive
	for part in string.gmatch(rest, "[^\\]+") do
		cur = cur .. "\\" .. part
		if not M.exists(cur) then M.mkdir(cur) end
	end
	return true
end

return M
