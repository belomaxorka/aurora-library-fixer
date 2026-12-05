-- ApiProbe: checks the Aurora Lua API details Library Fixer depends on and
-- writes the answers to probe_result.txt next to this script. Read-only,
-- except the optional cover test at the end (asks first).
scriptTitle = "Library Fixer API Probe"
scriptAuthor = "belomaxorka"
scriptVersion = "1"
scriptDescription = "Diagnostics for Library Fixer. Writes probe_result.txt."
scriptIcon = "icon.png"
scriptPermissions = { "sql", "filesystem", "content", "http" }

local out = {}

local function dump(v, depth)
	depth = depth or 0
	if type(v) ~= "table" then return type(v) .. ":" .. tostring(v) end
	if depth > 2 then return "{...}" end
	local parts, n = {}, 0
	for k, x in pairs(v) do
		n = n + 1
		if n > 12 then table.insert(parts, "...") break end
		table.insert(parts, tostring(k) .. "=" .. dump(x, depth + 1))
	end
	return "{" .. table.concat(parts, ", ") .. "}"
end

local function log(name, ...)
	local vals = {}
	for i = 1, select("#", ...) do table.insert(vals, dump((select(i, ...)))) end
	local line = name .. ": " .. table.concat(vals, " | ")
	table.insert(out, line)
	if Script.SetStatus then Script.SetStatus(name) end
	-- save after every line so an error later never loses results
	pcall(FileSystem.WriteFile, Script.GetBasePath() .. "probe_result.txt", table.concat(out, "\r\n") .. "\r\n")
end

-- Names of the functions a library table exposes.
local function api(tbl)
	local names = {}
	if type(tbl) ~= "table" then return tostring(tbl) end
	for k, v in pairs(tbl) do table.insert(names, tostring(k) .. (type(v) == "function" and "()" or "")) end
	table.sort(names)
	return table.concat(names, " ")
end

local function try(name, fn)
	local ok, a, b, c = pcall(fn)
	if ok then log(name, a, b, c) else log(name .. " ERROR", a) end
	return ok, a
end

local function save()
	FileSystem.WriteFile(Script.GetBasePath() .. "probe_result.txt", table.concat(out, "\r\n") .. "\r\n")
end

local function now()
	local t = Aurora.GetTime()
	return (tonumber(t.Hour) or 0) * 3600 + (tonumber(t.Minute) or 0) * 60 + (tonumber(t.Second) or 0)
end

function main()
	local base = Script.GetBasePath()
	log("base", base)
	for _, lib in ipairs({ "Script", "Content", "FileSystem", "Aurora", "Sql", "Http", "Profile", "Thread", "AuroraUI", "Dvd" }) do
		log("api." .. lib, api(_G[lib]))
	end
	local globals = {}
	for k in pairs(_G) do table.insert(globals, tostring(k)) end
	table.sort(globals)
	log("globals", table.concat(globals, " "))
	try("dash", function() return Aurora.GetDashVersion() end)
	try("language", function() return Aurora.GetCurrentLanguage() end)
	try("langpack", function() return Sql.ExecuteFetchRows("SELECT Value FROM SystemSettings WHERE Name = 'LanguagePack'") end)
	try("lua", function() return _VERSION, type(package), type(require), type(io), type(os) end)

	-- SQL
	try("sql.count", function() return Sql.ExecuteFetchRows("SELECT COUNT(*) AS n FROM ContentItems")[1] end)
	try("sql.settings_visible", function() return Sql.ExecuteFetchRows("SELECT COUNT(*) AS n FROM UserHidden")[1] end)
	try("sql.settings_prefix", function() return Sql.ExecuteFetchRows("SELECT COUNT(*) AS n FROM settings.UserHidden")[1] end)
	try("sql.types", function()
		local r = Sql.ExecuteFetchRows("SELECT Id, TitleId, MediaId, TitleName FROM ContentItems WHERE MediaId < 0 LIMIT 1")[1]
			or Sql.ExecuteFetchRows("SELECT Id, TitleId, MediaId, TitleName FROM ContentItems LIMIT 1")[1]
		return r, type(r.Id), type(r.MediaId)
	end)
	try("sql.bad_query", function() return Sql.ExecuteFetchRows("SELECT nope FROM nothing") end)
	try("sql.execute_noop", function() return Sql.Execute("UPDATE ContentItems SET Id = Id WHERE 0") end)
	save()

	-- File system
	local firstDir
	try("fs.gamedata_dirs", function()
		local d = FileSystem.GetDirectories("Game:\\Data\\GameData\\*")
		firstDir = d and d[1] and (d[1].Name or d[1])
		return #d, d[1], d[2]
	end)
	if firstDir then
		try("fs.gamedata_files", function() return FileSystem.GetFiles("Game:\\Data\\GameData\\" .. firstDir .. "\\*") end)
		try("fs.exists_dir", function() return FileSystem.FileExists("Game:\\Data\\GameData\\" .. firstDir) end)
	end
	try("fs.drives", function() return FileSystem.GetDrives(false) end)
	try("fs.exists_base", function() return FileSystem.FileExists(base .. "Main.lua") end)
	try("fs.crc", function() return Aurora.Crc32HashFile(base .. "Main.lua") end)
	save()

	-- Profiles
	try("profile.xuid1", function() return Profile.GetXUID(1) end)

	-- Content
	try("content.getinfo_noarg", function() return Content.GetInfo() end)
	try("content.getinfo_first", function()
		local r = Sql.ExecuteFetchRows("SELECT Id FROM ContentItems LIMIT 1")[1]
		return Content.GetInfo(tonumber(r.Id))
	end)
	save()

	-- Timing of Thread.Sleep (milliseconds?)
	try("sleep", function()
		local t0 = now()
		Thread.Sleep(3000)
		return now() - t0
	end)

	-- HTTP
	try("net", function() return Aurora.HasInternetConnection() end)
	local coverUrl
	try("http.api_covers", function()
		local r = Http.Get("http://xboxunity.net/api/covers/545407F2")
		local body = r.OutputData or ""
		coverUrl = string.match(body, '"url":"(.-)"')
		if coverUrl then coverUrl = string.gsub(coverUrl, "\\/", "/") end
		return r.Success, #body, string.sub(body, 1, 100), coverUrl
	end)
	try("http.https_coverinfo", function()
		local r = Http.Get("https://xboxunity.net/Resources/Lib/CoverInfo.php?titleid=545407F2")
		return r.Success, r.OutputData and #r.OutputData, r.OutputData and string.sub(r.OutputData, 1, 60)
	end)
	local coverPath
	if coverUrl then
		try("http.download", function()
			local r = Http.Get(coverUrl, "probe_cover.jpg")
			coverPath = r.OutputPath or (base .. "probe_cover.jpg")
			local data = FileSystem.ReadFile(coverPath) or ""
			return r.Success, r.OutputPath, FileSystem.GetFileSize(coverPath), string.byte(data, 1), string.byte(data, 2)
		end)
	end
	try("http.notfound", function()
		local r = Http.Get("http://xboxunity.net/api/covers/FFFFFFFF")
		return r.Success, r.OutputData
	end)
	save()

	-- Dialogs
	local mb = Script.ShowMessageBox("Library Fixer", "Кириллица читается? Диск 2 — ёЁ «ок»\nIs the Cyrillic text above readable?", "Да / Yes", "Нет / No")
	log("ui.cyrillic", mb)
	local kb = Script.ShowKeyboard("Library Fixer", "Type: тест", "", 0)
	log("ui.keyboard", kb)

	-- Optional: which game does Content.SetAsset change?
	if coverPath then
		local r = Script.ShowMessageBox("Library Fixer",
			"Optional test: apply the GTA IV cover with Content.SetAsset to see which game it changes.\n"
			.. "Note which game was highlighted before you opened Utilities.\nRun the test?",
			"Skip", "Run test")
		if type(r) == "table" and r.Button == 2 then
			try("content.setasset(path,4)", function() return Content.SetAsset(coverPath, 4) end)
			try("content.setasset(path,4,0)", function() return Content.SetAsset(coverPath, 4, 0) end)
			local refresh = Script.SetRefreshListOnExit or Script.RefreshListOnExit
			if refresh then pcall(refresh, true) end
		else
			log("content.setasset", "skipped")
		end
	end

	save()
	Script.ShowMessageBox("Library Fixer", "Done. Results: " .. base .. "probe_result.txt", "OK")
end
