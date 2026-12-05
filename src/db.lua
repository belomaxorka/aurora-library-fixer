-- db.lua: read access to Aurora's databases through Sql.*.
-- content.db is the main database; settings.db is attached by Aurora, so its
-- tables (ActiveTitleUpdates, UserHidden, ...) are visible without a prefix.
local U = require("util")

local DB = {}

function DB.rows(q)
	local ok, r = pcall(Sql.ExecuteFetchRows, q)
	if not ok or type(r) ~= "table" then return {}, (not ok) and tostring(r) or nil end
	return r
end

function DB.exec(q)
	local ok, r = pcall(Sql.Execute, q)
	if not ok then return false, tostring(r) end
	return r ~= false
end

function DB.scalar(q, field)
	local r = DB.rows(q)
	if r[1] == nil then return nil end
	return r[1][field or "v"]
end

function DB.tableExists(name)
	local ok, r = pcall(Sql.ExecuteFetchRows, "SELECT 1 AS v FROM " .. name .. " LIMIT 1")
	return ok and type(r) == "table"
end

function DB.systemSetting(name)
	return DB.scalar("SELECT Value AS v FROM SystemSettings WHERE Name = " .. U.sqlstr(name))
end

local function num(v) return tonumber(v) or 0 end
local function str(v) if v == nil then return "" end return tostring(v) end

-- All content items, with DWORDs normalised to unsigned numbers.
function DB.content()
	local out = {}
	local rows = DB.rows([[SELECT Id, Directory, Executable, TitleId, MediaId, BaseVersion, DiscNum, DiscsInSet,
		TitleName, Description, Publisher, Developer, ContentGroup, ContentType FROM ContentItems ORDER BY TitleName]])
	for _, r in ipairs(rows) do
		table.insert(out, {
			Id = num(r.Id),
			Directory = str(r.Directory),
			Executable = str(r.Executable),
			TitleId = U.u32(r.TitleId),
			MediaId = U.u32(r.MediaId),
			BaseVersion = num(r.BaseVersion),
			DiscNum = num(r.DiscNum),
			DiscsInSet = num(r.DiscsInSet),
			Name = str(r.TitleName),
			Description = str(r.Description),
			Publisher = str(r.Publisher),
			Developer = str(r.Developer),
			ContentGroup = num(r.ContentGroup),
			ContentType = num(r.ContentType),
		})
	end
	return out
end

local TU_COLS = "Id, DisplayName, FileName, LiveDeviceId, LivePath, TitleId, MediaId, BaseVersion, Version, Hash, BackupPath, FileSize"
DB.TU_COLS = TU_COLS

function DB.titleUpdates()
	local active = {}
	for _, r in ipairs(DB.rows("SELECT TitleUpdateId FROM ActiveTitleUpdates")) do
		active[num(r.TitleUpdateId)] = true
	end
	local out = {}
	for _, r in ipairs(DB.rows("SELECT " .. TU_COLS .. " FROM TitleUpdates ORDER BY TitleId, Version")) do
		table.insert(out, {
			Id = num(r.Id),
			DisplayName = str(r.DisplayName),
			FileName = str(r.FileName),
			LiveDeviceId = str(r.LiveDeviceId),
			LivePath = str(r.LivePath),
			TitleId = U.u32(r.TitleId),
			MediaId = U.u32(r.MediaId),
			BaseVersion = num(r.BaseVersion),
			Version = num(r.Version),
			Hash = str(r.Hash),
			BackupPath = str(r.BackupPath),
			-- Aurora stores a formatted size here ("3.5 MB"), keep it verbatim
			FileSize = str(r.FileSize),
			Active = active[num(r.Id)] == true,
			raw = r,
		})
	end
	return out
end

-- Set of "ContentId|ProfileId" for hidden items.
function DB.hidden()
	local set = {}
	for _, r in ipairs(DB.rows("SELECT ContentId, ProfileId FROM UserHidden")) do
		set[num(r.ContentId) .. "|" .. U.xuid(r.ProfileId)] = true
	end
	return set
end

-- Every profile id Aurora knows about, always including '' (no profile).
function DB.profiles()
	local seen, out = { [""] = true }, { "" }
	local function add(x)
		x = U.xuid(x)
		if x ~= "" and not seen[x] then
			seen[x] = true
			table.insert(out, x)
		end
	end
	for _, r in ipairs(DB.rows("SELECT Xuid AS p FROM Profiles")) do add(r.p) end
	for _, t in ipairs({ "UserHidden", "UserFavorites", "UserRecentGames", "UserSettings" }) do
		for _, r in ipairs(DB.rows("SELECT DISTINCT ProfileId AS p FROM " .. t)) do add(r.p) end
	end
	if Profile and Profile.GetXUID then
		for i = 1, 4 do
			local ok, x = pcall(Profile.GetXUID, i)
			if ok and type(x) == "string" and not string.find(x, "^0*$") and not string.find(x, "^0[xX]0*$") then add(x) end
		end
	end
	return out
end

return DB
