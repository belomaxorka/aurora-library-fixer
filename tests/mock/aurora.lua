-- tests/mock/aurora.lua: emulates the parts of Aurora's Lua API that Library
-- Fixer uses, on top of real SQLite files (via the sqlite3 CLI) and a local
-- folder tree that stands in for the console's drives.
--
--   local A = dofile("tests/mock/aurora.lua")
--   A.setup{ root = "tests/.work", content = "...content.db", settings = "...settings.db" }
--   A.answers = { 1, 2, "typed text", ... }   -- scripted dialog answers
--
-- Drive mapping: "Game:\X" -> <root>/Game/X, "Hdd1:\X" -> <root>/Hdd1/X.

local json = dofile("src/json.lua")

local A = {}
local WIN = package.config:sub(1, 1) == "\\"

A.log = {}          -- every dialog / notable call
A.answers = {}      -- consumed by dialogs, in order
A.http = {}         -- url -> list of responses (last one repeats)
A.httpCalls = {}
A.slept = 0
A.restarted = false
A.refresh = false
A.assets = {}
A.strictDialogs = true

local function q(s) return '"' .. s .. '"' end
local function ospath(p) if WIN then return (string.gsub(p, "/", "\\")) end return p end

function A.map(p)
	local drive, rest = string.match(p, "^([%w]+):\\?(.*)$")
	assert(drive, "bad path " .. tostring(p))
	rest = string.gsub(rest, "\\", "/")
	local out = A.root .. "/" .. drive .. "/" .. rest
	out = string.gsub(out, "/+$", "")
	return out
end

local function sh(cmd)
	local f = io.popen(cmd .. " 2>&1")
	local out = f:read("*a")
	f:close()
	return out
end
A.sh = sh

function A.mkdirp(p)
	if WIN then
		sh('if not exist ' .. q(ospath(p)) .. ' mkdir ' .. q(ospath(p)))
	else
		sh("mkdir -p " .. q(p))
	end
end

function A.isdir(p)
	if WIN then
		return string.find(sh('if exist ' .. q(ospath(p) .. "\\*") .. ' (echo yes) else (echo no)'), "yes") ~= nil
	end
	return string.find(sh("test -d " .. q(p) .. " && echo yes || echo no"), "yes") ~= nil
end

function A.isfile(p)
	local f = io.open(p, "rb")
	if not f then return false end
	local ok = f:read(0) ~= nil or f:seek("end") ~= nil
	f:close()
	return ok and not A.isdir(p)
end

function A.readfile(p)
	local f = io.open(p, "rb")
	if not f then return nil end
	local s = f:read("*a")
	f:close()
	return s
end

function A.writefile(p, data)
	-- FATX (the console's file system) allows at most 42 characters per name
	local name = string.match(p, "([^/]+)$") or p
	if #name > 42 then return false end
	local dir = string.match(p, "^(.*)/[^/]*$")
	if dir then A.mkdirp(dir) end
	local f = assert(io.open(p, "wb"))
	f:write(data)
	f:close()
	return true
end

local function list(p, wantDirs)
	if not A.isdir(p) then return {} end
	local out
	if WIN then
		out = sh("dir /b " .. (wantDirs and "/ad " or "/a-d ") .. q(ospath(p)))
	else
		out = sh("ls -1p " .. q(p))
	end
	local r = {}
	for line in string.gmatch(out, "[^\r\n]+") do
		if WIN then
			if not string.find(line, "File Not Found") and not string.find(line, "^Файл не найден") then
				table.insert(r, { Name = line })
			end
		else
			local isd = string.sub(line, -1) == "/"
			if isd == wantDirs then table.insert(r, { Name = (string.gsub(line, "/$", "")) }) end
		end
	end
	return r
end

-- SQLite --------------------------------------------------------------------
local qn = 0
function A.sql(query, fetch)
	qn = qn + 1
	local tmp = A.root .. "/q" .. qn .. ".sql"
	A.writefile(tmp, ".bail on\nATTACH " .. "'" .. A.settings .. "'" .. " AS settings;\n" .. query .. ";\n")
	local out = sh("sqlite3 -json " .. q(ospath(A.content)) .. " < " .. q(ospath(tmp)))
	os.remove(tmp)
	if string.find(out, "^Parse error") or string.find(out, "^Runtime error") or string.find(out, "^Error") then
		error("SQL error: " .. out .. "\nQuery: " .. query, 0)
	end
	if not fetch then return true end
	if string.find(out, "^%s*$") then return {} end
	local rows = json.decode(out)
	return rows
end

-- Plain query helper for the tests themselves.
function A.query(sql) return A.sql(sql, true) end

-- Globals -------------------------------------------------------------------
local function next_answer(kind, title, text)
	table.insert(A.log, { kind = kind, title = title, text = text })
	if #A.answers == 0 then
		if A.strictDialogs then
			error("unexpected " .. kind .. ": " .. tostring(title) .. "\n" .. tostring(text), 0)
		end
		return nil
	end
	return table.remove(A.answers, 1)
end

function A.install()
	Sql = {
		Execute = function(query) return A.sql(query, false) end,
		ExecuteFetchRows = function(query) return A.sql(query, true) end,
	}

	Content = {
		SetTitle = function(id, s)
			A.sql("UPDATE ContentItems SET TitleName = '" .. string.gsub(s, "'", "''") .. "' WHERE Id = " .. id, false)
			return true
		end,
		SetDescription = function(id, s)
			A.sql("UPDATE ContentItems SET Description = '" .. string.gsub(s, "'", "''") .. "' WHERE Id = " .. id, false)
			return true
		end,
		SetAsset = function(id, path, kind, index)
			-- Aurora 0.7b: SetAsset(contentId, imagePath, assetType[, index])
			if type(id) ~= "number" then error("bad argument #1 to 'SetAsset' (number expected, got " .. type(id) .. ")", 0) end
			if type(path) ~= "string" then error("bad argument #2 to 'SetAsset' (string expected, got " .. type(path) .. ")", 0) end
			table.insert(A.assets, { id = id, path = path, kind = kind, index = index })
			return true
		end,
		GetInfo = function(id)
			local r = A.sql("SELECT * FROM ContentItems WHERE Id = " .. id, true)
			return r[1]
		end,
	}

	FileSystem = {
		GetFiles = function(p) return list(A.map(string.gsub(p, "\\%*$", "")), false) end,
		GetDirectories = function(p) return list(A.map(string.gsub(p, "\\%*$", "")), true) end,
		FileExists = function(p) local m = A.map(p) return A.isfile(m) or A.isdir(m) end,
		GetFileSize = function(p)
			local f = io.open(A.map(p), "rb")
			if not f then return 0 end
			local n = f:seek("end")
			f:close()
			return n
		end,
		ReadFile = function(p) return A.readfile(A.map(p)) end,
		WriteFile = function(p, data) return A.writefile(A.map(p), data) end,
		CreateDirectory = function(p) A.mkdirp(A.map(p)) return true end,
		CopyFile = function(src, dst, overwrite)
			local s, d = A.map(src), A.map(dst)
			if A.isfile(d) and not overwrite then return false end
			local data = A.readfile(s)
			if not data then return false end
			local dir = string.match(d, "^(.*)/[^/]*$")
			if not A.isdir(dir) then return false end -- like CopyFile on the console
			return A.writefile(d, data)
		end,
		MoveFile = function(src, dst, overwrite)
			-- like Aurora 0.7b: MoveFile does not work across mount points
			local d1, d2 = string.match(src, "^(%w+):"), string.match(dst, "^(%w+):")
			if string.upper(d1 or "") ~= string.upper(d2 or "") then return false end
			if FileSystem.CopyFile(src, dst, overwrite) then return os.remove(A.map(src)) ~= nil end
			return false
		end,
		DeleteFile = function(p) return os.remove(A.map(p)) ~= nil end,
		Rename = function(a, b) return os.rename(A.map(a), A.map(b)) ~= nil end,
		GetDrives = function()
			return { { Serial = A.serial, MountPoint = "Hdd1:", Name = "HDD" } }
		end,
	}

	Aurora = {
		Crc32HashFile = function(p)
			local data = A.readfile(A.map(p))
			if not data then return nil end
			-- not a real CRC32, but stable and content-dependent: enough for tests
			local h1, h2 = 0, #data
			for i = 1, #data, 7 do h1 = (h1 * 31 + string.byte(data, i)) % 4294967291 end
			return string.format("%08X%08X", h1 % 4294967296, h2)
		end,
		HasInternetConnection = function() return A.online ~= false end,
		GetDate = function() local d = os.date("*t") return { Year = d.year, Month = d.month, Day = d.day } end,
		GetTime = function() local d = os.date("*t") return { Hour = d.hour, Minute = d.min, Second = d.sec } end,
		Restart = function() A.restarted = true end,
	}

	Script = {
		GetBasePath = function() return "Game:\\User\\Scripts\\Utility\\LibraryFixer\\" end,
		SetStatus = function(s) A.lastStatus = s end,
		SetProgress = function() end,
		IsCanceled = function() return false end,
		SetRefreshListOnExit = function(v) A.refresh = v end,
		ShowMessageBox = function(title, text, ...)
			local a = next_answer("msg", title, text)
			return { Button = tonumber(a) or 1 }
		end,
		ShowPopupList = function(title, empty, items)
			table.insert(A.log, { kind = "list", title = title, items = items })
			local a = next_answer("popup", title, table.concat(items, " | "))
			if a == nil or a == false or a == 0 then return { Canceled = true } end
			return { Canceled = false, Selected = { Key = a, Value = items[a] } }
		end,
		ShowKeyboard = function(title, prompt, default)
			local a = next_answer("keyboard", title, prompt)
			if a == nil or a == false then return { Canceled = true } end
			return { Canceled = false, Buffer = a }
		end,
	}

	Http = {
		Get = function(url, rel)
			table.insert(A.httpCalls, url)
			local responses = A.http[url]
			local resp
			if type(responses) == "table" and #responses > 0 then
				resp = responses[1]
				if #responses > 1 then table.remove(responses, 1) end
			else
				return { Success = false }
			end
			if resp.fail then return { Success = false } end
			if rel then
				local p = Script.GetBasePath() .. rel
				FileSystem.WriteFile(p, resp.body)
				return { Success = true, OutputPath = p }
			end
			return { Success = true, OutputData = resp.body }
		end,
	}

	Thread = { Sleep = function(ms) A.slept = A.slept + ms end }
	Profile = { GetXUID = function() return "0000000000000000" end }
end

function A.setup(opts)
	A.root = opts.root
	A.content = opts.content
	A.settings = opts.settings
	A.serial = opts.serial or "4D4F434B53455249414C"
	A.log, A.answers, A.http, A.httpCalls, A.assets = {}, {}, {}, {}, {}
	A.slept, A.restarted, A.refresh = 0, false, false
	A.install()
end

return A
