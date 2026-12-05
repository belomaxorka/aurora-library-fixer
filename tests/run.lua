-- tests/run.lua: run from the repository root with Lua 5.1:
--   lua tests/run.lua
-- Needs the sqlite3 command-line tool on PATH.

package.path = "./src/?.lua;./tests/?.lua;" .. package.path
local A = dofile("tests/mock/aurora.lua")
local WIN = package.config:sub(1, 1) == "\\"

local passed, failed = 0, 0
local current = "?"

local function ok(cond, what)
	if cond then
		passed = passed + 1
	else
		failed = failed + 1
		print("  FAIL [" .. current .. "] " .. tostring(what))
	end
	return cond
end

local function eq(a, b, what)
	return ok(a == b, (what or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a))
end

local function test(name, fn)
	current = name
	io.write("- " .. name .. "\n")
	local good, err = xpcall(fn, debug.traceback)
	if not good then
		failed = failed + 1
		print("  ERROR [" .. name .. "] " .. tostring(err))
	end
end

-- Fresh copies of the fixture DBs and drive tree ----------------------------
local WORK = "tests/.work"
local SERIAL = "4D4F434B53455249414C"

local function rmrf(p)
	if WIN then A.sh('if exist "' .. p:gsub("/", "\\") .. '" rmdir /s /q "' .. p:gsub("/", "\\") .. '"')
	else A.sh('rm -rf "' .. p .. '"') end
end

local function sqlite(db, file)
	local out = A.sh('sqlite3 "' .. db .. '" < "' .. file .. '"')
	assert(not out:find("rror"), out)
end

local function fresh()
	rmrf(WORK)
	A.mkdirp(WORK)
	local content, settings = WORK .. "/content.db", WORK .. "/settings.db"
	sqlite(content, "tests/fixtures/content_schema.sql")
	sqlite(settings, "tests/fixtures/settings_schema.sql")
	A.setup({ root = WORK, content = content, settings = settings, serial = SERIAL })
	A.sql(io.open("tests/fixtures/library.sql", "rb"):read("*a"), false)

	local gd = "Game:\\Data\\GameData\\"
	local function cover(tid, id, file)
		FileSystem.WriteFile(gd .. tid .. "_" .. string.format("%08X", id) .. "\\" .. (file or "GC1234.asset"), "asset")
	end
	cover("41410001", 101); cover("41410002", 102); cover("41410005", 104, "BK0001.asset")
	cover("454108CE", 110); cover("454108CE", 111); cover("5454086B", 112); cover("5454086B", 113)
	cover("5454082B", 120); cover("5454082B", 121); cover("545408A7", 122)
	cover("545407F2", 130); cover("545407F2", 131); cover("41410003", 141); cover("58410001", 150); cover("584111F7", 151)
	-- TU cache files (61 is intentionally missing)
	local tuc = "Game:\\Data\\TitleUpdates\\" .. SERIAL .. "\\"
	FileSystem.WriteFile(tuc .. "41410001\\A1A1\\tu00000003_00000000", string.rep("a", 64))
	FileSystem.WriteFile(tuc .. "41410001\\A2A2\\tu00000002_00000000", string.rep("b", 64))
	FileSystem.WriteFile(tuc .. "545407F2\\B1B1\\tu00000006_00000000", string.rep("4", 96))
	FileSystem.WriteFile(tuc .. "545407F2\\B2B2\\tu0000000A_00000000", string.rep("E", 96))
	FileSystem.WriteFile(tuc .. "4E4E0001\\C1C1\\TU_1AAAAAA_0000004000000.0000000000081", string.rep("c", 32))
	FileSystem.WriteFile(tuc .. "41410003\\D2D2\\tu00000002_00000000", string.rep("d", 32))
	FileSystem.WriteFile(tuc .. "584111F7\\E1E1\\tu00000009_00000000", string.rep("m", 32))
	FileSystem.WriteFile(tuc .. "41410004\\F1F1\\tu00000001_00000000", string.rep("p", 32))
	FileSystem.WriteFile(tuc .. "41410005\\F2F2\\tu00000001_00000000", string.rep("s", 32))
	-- TUs that came with their games sit at the live path too
	FileSystem.WriteFile("Hdd1:\\Content\\0000000000000000\\41410003\\000B0000\\tu00000002_00000000", string.rep("d", 32))
	FileSystem.WriteFile("Hdd1:\\Content\\0000000000000000\\41410005\\000B0000\\tu00000001_00000000", string.rep("s", 32))
	-- live TU folder of GTA IV exists but is empty (Aurora removed the files)
	FileSystem.CreateDirectory("Hdd1:\\Content\\0000000000000000\\545407F2\\000B0000")
	FileSystem.CreateDirectory("Game:\\User\\Scripts\\Utility\\LibraryFixer")
	-- release manifest (tools/make_manifest.py): what each release shipped with
	FileSystem.WriteFile("Game:\\User\\Scripts\\Utility\\LibraryFixer\\releases.txt", table.concat({
		"# test manifest",
		"G\t41410003:33333333\tGamma [RUS]",
		"T\t41410003:33333333\tD2D2\ttu00000002_00000000\tGamma [RUS]",
		"G\t41410001:11111111\tAlpha Game (no updates)",
		"G\t545407F2:4A53F9F6\tGTA IV (RUS-GOD)",
		"T\t545407F2:4A53F9F6\tB1B1\ttu00000006_00000000\tGTA IV (RUS-GOD)",
		"G\t545407F2:06759F9C\tGTA EFLC (RUS-GOD)",
		"T\t545407F2:06759F9C\tB2B2\ttu0000000A_00000000\tGTA EFLC (RUS-GOD)",
	}, "\r\n") .. "\r\n")

	-- reset module cache so every test starts clean
	for _, m in ipairs({ "json", "util", "i18n", "config", "db", "fs", "undo", "descfile", "origin", "checks", "actions", "unity", "app" }) do
		package.loaded[m] = nil
	end
	require("descfile").base = "Game:\\User\\Scripts\\Utility\\LibraryFixer\\"
	require("origin").base = "Game:\\User\\Scripts\\Utility\\LibraryFixer\\"
	local I = require("i18n")
	I.detect(require("db"))
	local UNDO = require("undo")
	UNDO.begin("Game:\\User\\Scripts\\Utility\\LibraryFixer\\Undo\\")
	local UNITY = require("unity")
	UNITY.base = "Game:\\User\\Scripts\\Utility\\LibraryFixer\\"
end

-- Canonical dump of everything the script may change (no surrogate ids).
local function snapshot()
	local parts = {}
	local function add(sql)
		for _, r in ipairs(A.query(sql)) do
			local keys = {}
			for k in pairs(r) do table.insert(keys, k) end
			table.sort(keys)
			local vals = {}
			for _, k in ipairs(keys) do table.insert(vals, k .. "=" .. tostring(r[k])) end
			table.insert(parts, table.concat(vals, ","))
		end
		table.insert(parts, "--")
	end
	add("SELECT Id, TitleName, Description FROM ContentItems ORDER BY Id")
	add("SELECT * FROM TitleUpdates ORDER BY Id")
	add("SELECT TitleUpdateId FROM ActiveTitleUpdates ORDER BY TitleUpdateId")
	add("SELECT ContentId, ProfileId FROM UserHidden ORDER BY ContentId, ProfileId")
	return table.concat(parts, "\n")
end

local function findFix(report, kind, pred)
	for _, fx in ipairs(report.fixes) do
		if fx.kind == kind and (not pred or pred(fx)) then return fx end
	end
end

local function findText(report, pattern)
	for _, s in ipairs(report.sections) do
		for _, f in ipairs(s.findings) do
			if string.find(f.name .. ": " .. f.text, pattern) then return f end
		end
	end
end

-- ---------------------------------------------------------------------------
test("util", function()
	local U = dofile("src/util.lua")
	eq(U.hex8(-901415015), "CA457F99", "hex8 negative")
	eq(U.hex8(0x545407F2), "545407F2", "hex8")
	eq(U.hex8(0xFFFFFFFF), "FFFFFFFF", "hex8 max")
	eq(U.i32(0xCA457F99), -901415015, "i32")
	eq(U.sqlint(0xCA457F99), "-901415015", "sqlint")
	eq(U.u32(-1), 4294967295, "u32")
	eq(U.basename("Mass Effect 2 (Диск 2)"), U.basename("Mass Effect 2"), "basename RU label")
	eq(U.basename("Max Payne 3 (Disc 2)"), "max payne 3", "basename EN label")
	eq(U.basename("Assassin’s Creed® III"), U.basename("assassin’s creed iii"), "basename ®")
	ok(U.basename("Red Dead Redemption: Undead Nightmare") ~= U.basename("Red Dead Redemption"), "different games")
	eq(U.lower("ДИСК Ёж"), "диск ёж", "cyrillic lower")
	ok(U.hasDiscLabel("Max Payne 3 (Диск 2)"), "has RU label")
	ok(not U.hasDiscLabel("Mass Effect 2"), "no label")
	eq(U.ulen("Диск"), 4, "ulen")
	local s = "a\tb\nc\\d\r"
	eq(U.unescape(U.escape(s)), s, "escape roundtrip")
	eq(U.xuid("0xe000aaaabbbbcccc"), "E000AAAABBBBCCCC", "xuid")
	-- wrapping for Aurora's message box
	local w = U.wrap("Проверяет библиотеку Авроры и исправляет частые проблемы: нет описания или обложки", 20)
	for _, l in ipairs(w) do ok(U.ulen(l) <= 20, "wrapped line too long: " .. l) end
	eq(table.concat(w, " "), "Проверяет библиотеку Авроры и исправляет частые проблемы: нет описания или обложки", "wrap keeps words")
	local long = U.wrap("\\Content\\0000000000000000\\545407F2\\000B0000\\", 20)
	eq(#long, 3, "long word split")
	local pages = U.paginate(string.rep("слово ", 100), 38, 8)
	ok(#pages > 1, "paginated")
	for _, p in ipairs(pages) do
		local n = 0
		for _ in string.gmatch(p, "[^\n]+") do n = n + 1 end
		ok(n <= 8, "page height")
	end
	eq(#U.wrap("a\n\nb", 10), 3, "blank line kept")
end)

test("json tolerates trailing garbage", function()
	fresh()
	local UNITY = require("unity")
	local v = UNITY.decode('[{"a":1}]\0\0garbage')
	ok(type(v) == "table" and v[1].a == 1, "decoded")
	eq(UNITY.decode("not json"), nil, "bad json")
end)

test("report on the fixture library", function()
	fresh()
	local CHECKS = require("checks")
	local r = CHECKS.run()
	eq(#r.state.items, 17, "items")
	eq(#r.state.profiles, 2, "profiles")
	ok(findText(r, "^Racing Sim 2: description is just the publisher"), "FM2-like description")
	ok(findText(r, "^Prince: no description"), "empty description")
	ok(findText(r, "^Short Desc Game: description is too short"), "short description")
	ok(not findText(r, "^Some Homebrew"), "homebrew ignored")
	ok(findText(r, "^Prince: no cover"), "cover missing (no dir)")
	ok(findText(r, "^Short Desc Game: no cover"), "cover missing (no GC file)")
	ok(not findText(r, "^Alpha Game: no cover"), "cover present")
	-- multi-disc
	local lab = findFix(r, "rename", function(fx) return fx.data.id == 111 end)
	ok(lab and lab.data.new == "Mass Effect 2 (Disc 2)", "label ME2 disc 2")
	ok(findFix(r, "hide", function(fx) return fx.data.id == 111 and #fx.data.profiles == 2 end), "hide ME2 disc 2 for both profiles")
	ok(not findFix(r, "rename", function(fx) return fx.data.id == 113 end), "MP3 disc 2 already labelled")
	local h = findFix(r, "hide", function(fx) return fx.data.id == 113 end)
	ok(h and #h.data.profiles == 1 and h.data.profiles[1] == "E000AAAABBBBCCCC", "hide MP3 disc 2 for missing profile only")
	ok(findText(r, "separate content %(\"Red Dead Redemption: Undead Nightmare\"%)"), "RDR Undead Nightmare left alone")
	ok(not findFix(r, "hide", function(fx) return fx.data.id == 121 end), "RDR disc 2 not hidden")
	ok(findText(r, "only disc 2 of 2"), "GTA V disc 2 only")
	-- shared TitleID
	local r130 = findFix(r, "rename", function(fx) return fx.data.id == 130 end)
	local r131 = findFix(r, "rename", function(fx) return fx.data.id == 131 end)
	ok(r130 == nil, "GTA IV keeps its (already correct) name")
	ok(r131 and r131.data.new == "GTA: Episodes from Liberty City", "EFLC renamed by MediaId")
	local ma = findFix(r, "mass_apply")
	ok(ma and #ma.data.tus == 2, "mass apply both GTA TUs")
	-- title updates
	ok(findFix(r, "tu_off", function(fx) return fx.data.tu.Id == 60 end), "orphan TU disabled")
	ok(findFix(r, "tu_off", function(fx) return fx.data.tu.Id == 63 end), "wrong-media TU disabled")
	ok(findFix(r, "tu_on", function(fx) return fx.data.tu.Id == 62 end), "latest Gamma TU enabled")
	ok(not findFix(r, "tu_on", function(fx) return fx.data.tu.Id == 61 end), "older Gamma TU not enabled")
	ok(findText(r, "missing from Aurora cache: tu00000001"), "missing cache file reported")
	ok(not findFix(r, "tu_off", function(fx) return fx.data.tu.Id == 64 and not fx.optional end), "Minecraft (negative MediaId) TU is fine")
	ok(findText(r, "multi active") or findText(r, "2 title updates enabled for one TitleID"), "multi active reported")
	ok(findText(r, "tu00000001_00000000 is for base version 1, but Gamma is base version 2"), "base version mismatch reported")
	-- enabling a TU is opt-in and flags custom builds
	local g = findFix(r, "tu_on", function(fx) return fx.data.tu.Id == 62 end)
	ok(g and g.optional and g.bulk and g.origin == "release", "Gamma TU shipped with the release: allowed")
	local p = findFix(r, "tu_blocked", function(fx) return fx.data.tu.Id == 65 end)
	ok(p and p.blocked and p.origin == "unknown", "TU of unknown origin is blocked")
	ok(p and string.find(p.info, "41410004", 1, true), "blocked note names the TitleID for tu_allow.txt")
	local s = findFix(r, "tu_on", function(fx) return fx.data.tu.Id == 66 end)
	ok(s and s.bulk and s.origin == "disk", "disabled TU found in the game's own folder came with the release")
	-- Alpha's release shipped without updates, but TU 1 is enabled
	ok(findText(r, "Alpha Game Title Update #3\" is enabled, but the release %(Alpha Game %(no updates%)%) shipped without updates"), "TU not in a release that had none")
	local mc = findFix(r, "tu_off", function(fx) return fx.data.tu.Id == 64 end)
	ok(mc and mc.optional and mc.group == "unconfirmed", "enabled TU without proof of origin is listed for review, not forced")
	ok(g and g.name == "Gamma", "TU fixes are named after the game")
	local lines = table.concat(CHECKS.render(r, "t"), "\n")
	ok(string.find(lines, "Problems: " .. r.problems), "summary")
	for _, sec in ipairs(r.sections) do
		for _, f in ipairs(sec.findings) do
			if f.fixes[1] and f.fixes[1].kind == "tu_on" then
				-- Gamma's TU file sits in the game folder: Aurora would delete it at launch
				local warn = string.find(f.text, "deletes it when the game starts", 1, true) ~= nil
				ok((f.level == "warn") == warn, "inactive TU is a problem only if Aurora would delete it")
				if f.fixes[1].data.tu.Id == 62 then ok(warn, "Gamma TU about to be deleted") end
			end
			if f.fixes[1] and f.fixes[1].kind == "tu_blocked" then ok(f.level == "info", "blocked TU stays info") end
		end
	end
end)

test("mass apply is refused when both TUs need the same file name", function()
	fresh()
	A.sql("UPDATE TitleUpdates SET FileName = 'tu00000006_00000000' WHERE Id = 51", false)
	local r = require("checks").run()
	ok(not findFix(r, "mass_apply"), "no mass apply")
	ok(findText(r, "same file name"), "clash reported")
end)

test("apply every fix, then undo restores the database", function()
	fresh()
	local CHECKS, ACTIONS, UNDO = require("checks"), require("actions"), require("undo")
	local before = snapshot()
	local r = CHECKS.run()
	local applied = 0
	for _, fx in ipairs(r.fixes) do
		if fx.kind == "edit_desc" then A.answers = { "A proper description typed on the console keyboard." } end
		if fx.kind ~= "cover" and fx.kind ~= "tu_blocked" then
			local good, err = ACTIONS.apply(fx)
			ok(good, fx.kind .. " " .. fx.name .. ": " .. tostring(err))
			applied = applied + 1
		end
	end
	ok(applied >= 10, "applied " .. applied)
	-- effects
	eq(A.query("SELECT TitleName AS n FROM ContentItems WHERE Id = 111")[1].n, "Mass Effect 2 (Disc 2)", "ME2 renamed")
	eq(A.query("SELECT TitleName AS n FROM ContentItems WHERE Id = 131")[1].n, "GTA: Episodes from Liberty City", "EFLC renamed")
	eq(A.query("SELECT COUNT(*) AS n FROM UserHidden WHERE ContentId = 111")[1].n, 2, "ME2 disc 2 hidden x2")
	eq(A.query("SELECT COUNT(*) AS n FROM UserHidden WHERE ContentId = 113")[1].n, 2, "MP3 disc 2 hidden x2")
	eq(A.query("SELECT COUNT(*) AS n FROM TitleUpdates WHERE TitleId = 1414793202")[1].n, 0, "GTA TUs no longer managed")
	local live = "Hdd1:\\Content\\0000000000000000\\545407F2\\000B0000\\"
	eq(FileSystem.ReadFile(live .. "tu00000006_00000000"), string.rep("4", 96), "GTA IV TU installed")
	eq(FileSystem.ReadFile(live .. "tu0000000A_00000000"), string.rep("E", 96), "EFLC TU installed")
	eq(A.query("SELECT COUNT(*) AS n FROM ActiveTitleUpdates WHERE TitleUpdateId IN (60, 63)")[1].n, 0, "bad TUs disabled")
	eq(A.query("SELECT COUNT(*) AS n FROM ActiveTitleUpdates WHERE TitleUpdateId = 62")[1].n, 1, "Gamma TU enabled")
	eq(A.query("SELECT Description AS d FROM ContentItems WHERE Id = 103")[1].d, "A proper description typed on the console keyboard.", "description written")

	-- second run: nothing left to fix
	local r2 = CHECKS.run()
	local left = {}
	for _, fx in ipairs(r2.fixes) do if fx.kind ~= "cover" and fx.kind ~= "tu_blocked" then table.insert(left, fx.kind .. ":" .. fx.name) end end
	eq(#left, 0, "fixes left after applying: " .. table.concat(left, ", "))

	-- undo
	local logs = UNDO.list(UNDO.dir)
	eq(#logs, 1, "one undo log")
	local records = UNDO.parse(FileSystem.ReadFile(UNDO.dir .. logs[1]))
	local done, bad = ACTIONS.undo(records)
	eq(bad, 0, "undo failures")
	ok(done > 0, "undo count")
	eq(snapshot(), before, "database identical after undo")
	ok(not FileSystem.FileExists(live .. "tu00000006_00000000"), "copied TU removed on undo")
end)

test("mass apply refuses to overwrite a different file", function()
	fresh()
	local CHECKS, ACTIONS = require("checks"), require("actions")
	local live = "Hdd1:\\Content\\0000000000000000\\545407F2\\000B0000\\"
	FileSystem.WriteFile(live .. "tu00000006_00000000", "something else")
	local fx = findFix(CHECKS.run(), "mass_apply")
	local good, err = ACTIONS.apply(fx)
	ok(not good and string.find(err, "different file"), "conflict detected: " .. tostring(err))
	eq(A.query("SELECT COUNT(*) AS n FROM TitleUpdates WHERE Id = 50")[1].n, 1, "conflicting TU still managed")
	eq(FileSystem.ReadFile(live .. "tu00000006_00000000"), "something else", "existing file untouched")
end)

test("mass apply accepts an identical file already in place", function()
	fresh()
	local CHECKS, ACTIONS = require("checks"), require("actions")
	local live = "Hdd1:\\Content\\0000000000000000\\545407F2\\000B0000\\"
	FileSystem.WriteFile(live .. "tu00000006_00000000", string.rep("4", 96))
	local good, err = ACTIONS.apply(findFix(CHECKS.run(), "mass_apply"))
	ok(good, "applied: " .. tostring(err))
	eq(A.query("SELECT COUNT(*) AS n FROM TitleUpdates WHERE TitleId = 1414793202")[1].n, 0, "both unmanaged")
end)

test("unity: retries, validation, queue", function()
	fresh()
	local UNITY, C = require("unity"), require("config")
	local jpeg = "\255\216\255\224" .. string.rep("x", 96)
	local list103 = '[{"titleid":"41410004","official":false,"rating":"5","filesize":"100","url":"http://assets/boxart/1"},'
		.. '{"titleid":"41410004","official":true,"rating":"3","filesize":"100","url":"http://assets/boxart/2"}]\0\0junk'
	A.http["http://xboxunity.net/api/covers/41410004"] = { { fail = true }, { body = "<html>502</html>" }, { body = list103 } }
	A.http["http://assets/boxart/2"] = { { body = "\255\216\255short" }, { body = jpeg } }
	A.http["http://xboxunity.net/api/covers/41410005"] = { { body = "[]" } }
	A.http["http://xboxunity.net/api/covers/41410002"] = { { fail = true } }
	local st = require("checks").load()
	local res = UNITY.run({ st.byId[103], st.byId[104], st.byId[102] })
	eq(#res.ok, 1, "downloaded")
	eq(#res.notfound, 1, "not found")
	eq(#res.failed, 1, "failed")
	ok(res.ok[1] and FileSystem.ReadFile(res.ok[1].path) == jpeg, "valid JPEG saved")
	-- 2 failed listings (2s + 5s), 1 bad download (2s), 4 failed listings for 102 (2+5+15+30)
	eq(A.slept, (2 + 5 + 2 + 2 + 5 + 15 + 30) * 1000, "backoff delays")
	eq(UNITY.queueCount(), 1, "queued for retry")
	ok(UNITY.loadQueue()[102] ~= nil, "102 in queue")
	-- retry the queue later: now it works
	A.http["http://xboxunity.net/api/covers/41410002"] = { { body = '[{"official":true,"filesize":"100","url":"http://assets/boxart/9"}]' } }
	A.http["http://assets/boxart/9"] = { { body = jpeg } }
	local res2 = UNITY.run({ st.byId[102] })
	eq(#res2.ok, 1, "queued item downloaded")
	eq(UNITY.queueCount(), 0, "queue empty")
	eq(C.unity.applyMode, "setasset", "covers are applied with SetAsset")
	local good, err = UNITY.apply(st.byId[103], res.ok[1].path)
	ok(good, "SetAsset: " .. tostring(err))
	local last = A.assets[#A.assets]
	ok(last and last.id == 103 and last.kind == 4, "SetAsset(contentId, path, Boxart)")
end)

test("descriptions from descriptions.txt (Cyrillic-safe)", function()
	fresh()
	local DESC, CHECKS, ACTIONS = require("descfile"), require("checks"), require("actions")
	-- first report writes a template with the games that need a description
	local r = CHECKS.run()
	ok(r.state.descriptionsTemplate, "template created")
	local tpl = FileSystem.ReadFile(DESC.path())
	ok(tpl and string.find(tpl, "41410004:44444444\t", 1, true) and string.find(tpl, "# Prince", 1, true), "template lists Prince")
	-- the user fills it in on a PC
	FileSystem.WriteFile(DESC.path(), "\239\187\191# Prince\r\n41410004:44444444\tПринц Персии (2008).\\nВторая строка.\r\n41410002\tRacing Sim 2 is a racing simulator with a long enough text.\r\n")
	r = CHECKS.run()
	ok(not r.state.descriptionsTemplate, "template not overwritten")
	local fx = findFix(r, "edit_desc", function(f) return f.data.id == 103 end)
	ok(fx and fx.data.new == "Принц Персии (2008).\nВторая строка.", "description read from file")
	A.strictDialogs = true
	A.answers = {}
	local good = ACTIONS.apply(fx)
	ok(good, "applied without keyboard")
	eq(A.query("SELECT Description AS d FROM ContentItems WHERE Id = 103")[1].d, "Принц Персии (2008).\nВторая строка.", "Cyrillic description stored")
	local fx2 = findFix(r, "edit_desc", function(f) return f.data.id == 102 end)
	ok(fx2 and fx2.data.new and string.find(fx2.data.new, "racing simulator"), "TitleID-only key works")
end)

test("UI: change a game's cover", function()
	fresh()
	local App = require("app")
	local jpeg = "\255\216\255\224" .. string.rep("z", 60)
	A.http["http://xboxunity.net/api/covers/545407F2"] = { { body = '[{"official":true,"rating":"5","filesize":"64","author":"76","url":"http://assets/boxart/212"},{"official":false,"rating":"4","filesize":"64","author":"74","url":"http://assets/boxart/968"}]' } }
	A.http["http://assets/boxart/968"] = { { body = jpeg } }
	-- find EFLC (Id 131) in the game picker order
	local st = require("checks").load()
	local idx, n = nil, 0
	for _, it in ipairs(st.items) do
		if it.ContentGroup ~= 5 then
			n = n + 1
			if it.Id == 131 then idx = n end
		end
	end
	A.strictDialogs = true
	A.answers = { 4, idx, 2, 1, 0 }
	App.main("test")
	local last = A.assets[#A.assets]
	ok(last and last.id == 131, "cover applied to the chosen game")
	ok(A.refresh, "list refresh")
end)

test("russian UI strings", function()
	fresh()
	A.sql("UPDATE SystemSettings SET Value = 'RU-RU.xzp' WHERE Name = 'LanguagePack'", false)
	local I = require("i18n")
	eq(I.detect(require("db")), "ru", "language")
	local r = require("checks").run()
	local lab = findFix(r, "rename", function(fx) return fx.data.id == 111 end)
	ok(lab and lab.data.new == "Mass Effect 2 (Диск 2)", "RU disc label")
	ok(findText(r, "нет описания"), "RU finding text")
	-- every key exists in both languages
	for k in pairs(I.strings.en) do ok(I.strings.ru[k] ~= nil, "ru missing " .. k) end
	for k in pairs(I.strings.ru) do ok(I.strings.en[k] ~= nil, "en missing " .. k) end
end)

test("UI: report, fix menu, undo menu", function()
	fresh()
	local App = require("app")
	-- main menu -> report -> (pages: Next until Close) -> main menu -> exit
	A.strictDialogs = false
	A.answers = { 1, 1, 1, 1, 1, 1, 1, 0 }
	App.main("test")
	ok(FileSystem.FileExists("Game:\\User\\Scripts\\Utility\\LibraryFixer\\report.txt"), "report.txt written")
	local txt = FileSystem.ReadFile("Game:\\User\\Scripts\\Utility\\LibraryFixer\\report.txt")
	ok(txt and string.find(txt, "Multi%-disc games"), "report has sections")
	ok(not A.refresh, "nothing changed -> no refresh")

	-- fix menu: pick the EFLC rename only, apply, then leave
	fresh()
	App = require("app")
	local r = require("checks").run()
	local idx
	local n = 0
	for _, fx in ipairs(r.fixes) do
		if fx.kind ~= "cover" and not fx.optional then
			n = n + 1
			if fx.kind == "rename" and fx.data.id == 131 then idx = n end
		end
	end
	A.strictDialogs = true
	A.answers = { 2, idx + 1, 1, 0, 0 }
	App.main("test")
	eq(A.query("SELECT TitleName AS n FROM ContentItems WHERE Id = 131")[1].n, "GTA: Episodes from Liberty City", "renamed via UI")
	ok(A.refresh, "list refresh requested")

	-- undo menu
	App = require("app")
	A.answers = { 5, 1, 1, 1, 0 }
	App.main("test")
	eq(A.query("SELECT TitleName AS n FROM ContentItems WHERE Id = 131")[1].n, "Grand Theft Auto IV", "rename undone via UI")
end)

test("bundled Main.lua runs", function()
	fresh()
	local lua = (arg and arg[-1]) or "lua"
	local out = A.sh('"' .. lua .. '" tools/bundle.lua test tests/.work/dist')
	ok(string.find(out, "wrote"), "bundle: " .. out)
	local chunk = assert(loadfile("tests/.work/dist/Main.lua"))
	chunk()
	eq(scriptTitle, "Library Fixer", "header")
	eq(scriptVersion, "test", "version")
	ok(type(main) == "function", "main()")
	A.strictDialogs = true
	A.answers = { 0 }
	main()
	ok(A.log[#A.log].title == "Library Fixer test", "main menu shown")
end)

test("XboxUnity lookup allows repacker TUs; bulk enable", function()
	fresh()
	-- Aurora already deleted Short Desc Game's TU file from the game folder
	-- (game launched with the TU disabled), so only XboxUnity can tell
	FileSystem.DeleteFile("Hdd1:\\Content\\0000000000000000\\41410005\\000B0000\\tu00000001_00000000")
	local CHECKS = require("checks")
	-- 41410005 (Short Desc Game): XboxUnity does not know F2F2 -> repacker's own TU
	A.http["https://xboxunity.net/Resources/Lib/TitleUpdateInfo.php?titleid=41410005"] = { { body = '{"Type":1,"MediaIDS":[{"MediaID":"55555555","Updates":[{"hash":"0000"}]}]}' } }
	-- 41410004 (Prince): XboxUnity knows F1F1 -> official TU of unknown origin, stays blocked
	A.http["https://xboxunity.net/Resources/Lib/TitleUpdateInfo.php?titleid=41410004"] = { { body = '{"Type":1,"MediaIDS":[{"MediaID":"44444444","Updates":[{"hash":"F1F1"}]}]}' } }
	local App = require("app")
	local r = CHECKS.run()
	local req = 0
	for _, fx in ipairs(r.fixes) do if fx.kind ~= "cover" and not fx.optional then req = req + 1 end end
	A.strictDialogs = true
	A.answers = { 2, req + 2, 1, 1, 1, 0, 0, 0, 2 }
	App.main("test")
	eq(A.query("SELECT COUNT(*) AS n FROM ActiveTitleUpdates WHERE TitleUpdateId IN (62, 66)")[1].n, 2, "release + repacker TUs enabled in bulk")
	eq(A.query("SELECT COUNT(*) AS n FROM ActiveTitleUpdates WHERE TitleUpdateId = 65")[1].n, 0, "official TU of unknown origin stays off")
	local origins = FileSystem.ReadFile(require("origin").base .. "tu_origin.txt") or ""
	ok(string.find(origins, "F2F2\tcommunity", 1, true), "remembered as repacker's own")
	ok(not string.find(origins, "F1F1", 1, true), "official TU not marked")
	-- tu_allow.txt unblocks a TitleID
	FileSystem.WriteFile(require("origin").base .. "tu_allow.txt", "# allowed\r\n41410004  Prince, I checked it\r\n")
	local p = findFix(CHECKS.run(), "tu_on", function(fx) return fx.data.tu.Id == 65 end)
	ok(p and p.bulk, "allowlisted TitleID can be enabled")
end)

test("origin rules: scenario matrix", function()
	-- Every way a TU can end up in Aurora's database, and what Library Fixer
	-- must conclude. Unsafe = an update that did not come with the game being
	-- allowed; that must never happen.
	local S = "4D4F434B53455249414C"
	local scenarios = {
		-- name, LivePath kind, active, file present, in download log, in manifest, allowlisted, expected origin, expected allowed
		{ "release TU, official, in manifest", "game", false, true, false, true, false, "release", true },
		{ "release TU, official, no manifest, disabled, file in game folder", "game", false, true, false, false, false, "disk", true },
		{ "release TU, file already deleted by Aurora, no manifest", "game", false, false, false, false, false, "unknown", false },
		{ "release TU enabled by the user, no manifest", "game", true, true, false, false, false, "unknown", false },
		{ "TU in Hdd1:\\Cache (downloaded earlier by Xbox Live/dashboard)", "cache", false, true, false, false, false, "unknown", false },
		{ "Aurora download, not enabled (file only in Aurora's cache)", "cache", false, false, true, false, false, "aurora", false },
		{ "Aurora download, enabled and game started (file copied to game folder)", "game", true, true, true, false, false, "aurora", false },
		{ "Aurora download, enabled+started, log already rotated", "game", true, true, false, false, false, "unknown", false },
		{ "Aurora download, enabled+started, then disabled, log present", "game", false, true, true, false, false, "aurora", false },
		{ "Aurora download of a TU that is also in the release (manifest)", "cache", true, false, true, true, false, "release", true },
		{ "unknown origin, TitleID allowlisted", "cache", false, false, false, false, true, "unknown", true },
	}
	for i, sc in ipairs(scenarios) do
		fresh()
		local tid = string.format("5A5A%04X", i)
		local hash = string.format("%040X", i)
		local file = "tu00000001_00000000"
		local live = sc[2] == "game" and ("\\Content\\0000000000000000\\" .. tid .. "\\000B0000\\") or "\\Cache\\"
		A.sql("INSERT INTO TitleUpdates (Id, DisplayName, FileName, LiveDeviceId, LivePath, TitleId, MediaId, BaseVersion, Version, Hash, BackupPath, FileSize) VALUES ("
			.. (900 + i) .. ", 'S" .. i .. "', '" .. file .. "', '" .. S .. "', '" .. live .. "', 0x" .. tid .. ", 0x12345678, 1, 1, '" .. hash .. "', 'Game:\\z', '1 KB')", false)
		if sc[3] then A.sql("INSERT INTO settings.ActiveTitleUpdates (TitleUpdateId) VALUES (" .. (900 + i) .. ")", false) end
		if sc[4] then FileSystem.WriteFile("Hdd1:" .. live .. file, "tu") end
		if sc[5] then
			FileSystem.WriteFile("Game:\\Data\\Logs\\debug.log.last", '{ "filter" : "HTTPEndpoint", "message" : "Closing file handle:  Game:\\\\Data\\\\TitleUpdates\\\\' .. S .. '\\\\' .. tid .. '\\\\' .. hash .. '\\\\' .. file .. ' - Success" }\r\n')
		end
		if sc[6] then FileSystem.WriteFile(require("origin").base .. "releases.txt", "T\t" .. tid .. ":12345678\t" .. hash .. "\t" .. file .. "\tRelease\r\n") end
		if sc[7] then FileSystem.WriteFile(require("origin").base .. "tu_allow.txt", tid .. "\r\n") end
		local st = require("checks").load()
		local tu
		for _, t in ipairs(st.tus) do if t.Id == 900 + i then tu = t end end
		eq(tu and tu.Origin, sc[8], sc[1] .. ": origin")
		eq(tu and tu.Allowed, sc[9], sc[1] .. ": allowed")
	end
	-- the "disk" fact survives Aurora deleting the file at the next launch
	fresh()
	A.sql("INSERT INTO TitleUpdates (Id, DisplayName, FileName, LiveDeviceId, LivePath, TitleId, MediaId, BaseVersion, Version, Hash, BackupPath, FileSize) VALUES (950, 'R', 'tu00000001_00000000', '" .. S .. "', '\\Content\\0000000000000000\\5A5A0099\\000B0000\\', 0x5A5A0099, 1, 1, 1, '" .. string.rep("AB", 20) .. "', 'Game:\\z', '1 KB')", false)
	FileSystem.WriteFile("Hdd1:\\Content\\0000000000000000\\5A5A0099\\000B0000\\tu00000001_00000000", "tu")
	require("checks").load()
	FileSystem.DeleteFile("Hdd1:\\Content\\0000000000000000\\5A5A0099\\000B0000\\tu00000001_00000000")
	local st = require("checks").load()
	local tu
	for _, t in ipairs(st.tus) do if t.Id == 950 then tu = t end end
	ok(tu and tu.Origin == "disk" and tu.Allowed, "disk origin remembered after Aurora deleted the file")
	-- "disk" entries written by older builds (any file at the live path) are dropped
	FileSystem.WriteFile(require("origin").base .. "tu_origin.txt", "# Library Fixer: where each title update came from\r\n" .. string.rep("AB", 20) .. "\tdisk\r\n")
	st = require("checks").load()
	for _, t in ipairs(st.tus) do if t.Id == 950 then tu = t end end
	ok(tu and tu.Origin == "unknown" and not tu.Allowed, "old-format disk entry ignored")
end)

test("permanent TU + Aurora-managed TU for the same disc", function()
	fresh()
	local CHECKS, ACTIONS = require("checks"), require("actions")
	ok(ACTIONS.apply(findFix(CHECKS.run(), "mass_apply")), "mass apply")
	local r = CHECKS.run()
	ok(findText(r, "tu00000006_00000000 is installed permanently"), "permanent TU reported")
	-- the user then downloads the official TU8 for GTA IV and EFLC in Aurora
	FileSystem.WriteFile("Game:\\Data\\Logs\\debug.log", '{ "time" : "20:04:01.000", "filter" : "HTTPEndpoint", "message" : "Closing file handle:  Game:\\\\Data\\\\TitleUpdates\\\\4D4F434B53455249414C\\\\545407F2\\\\B7C74692025990E34296A36782908293573A9A5C\\\\TU_1A581VI_000000O000000.0000000000206 - Success" }\r\n')
	A.sql([[INSERT INTO TitleUpdates (Id, DisplayName, FileName, LiveDeviceId, LivePath, TitleId, MediaId, BaseVersion, Version, Hash, BackupPath, FileSize) VALUES
		(70, 'GTA IV Title Update 8', 'TU_1A581VI_000000O000000.0000000000206', '4D4F434B53455249414C', '\Cache\', 0x545407F2, 0x4A53F9F6, 6, 8, 'B7C74692025990E34296A36782908293573A9A5C', 'Game:\x', '3.5 MB'),
		(71, 'GTA IV Title Update 8', 'TU_1A581VI_0000018000000.000000000020A', '4D4F434B53455249414C', '\Cache\', 0x545407F2, 0x06759F9C, 10, 8, '409B', 'Game:\y', '2.2 MB');
		INSERT INTO settings.ActiveTitleUpdates (TitleUpdateId) VALUES (70)]], false)
	r = CHECKS.run()
	ok(not findFix(r, "mass_apply"), "no second mass apply")
	local off = findFix(r, "tu_off", function(fx) return fx.data.tu.Id == 70 end)
	ok(off, "official TU conflicting with the permanent one can be disabled")
	ok(findText(r, "two different updates for one game"), "conflict reported")
	ok(not findFix(r, "tu_on", function(fx) return fx.data.tu.Id == 71 end), "EFLC duplicate not offered")
	local t70
	for _, tu in ipairs(r.state.tus) do if tu.Id == 70 then t70 = tu end end
	ok(t70 and t70.Origin == "aurora", "download found in Aurora's log")
	ok(not findText(r, "Title Update 8\" is enabled, but the release"), "conflict not reported twice")
	-- the disabled EFLC copy is a leftover entry: its row can be removed, the file stays
	local forget = findFix(r, "tu_forget", function(fx) return fx.data.tu.Id == 71 end)
	ok(forget, "leftover entry can be removed")
	local ACT = require("actions")
	ok(ACT.apply(forget), "removed")
	eq(A.query("SELECT COUNT(*) AS n FROM TitleUpdates WHERE Id = 71")[1].n, 0, "row gone")
	ok(FileSystem.FileExists("Hdd1:\\Content\\0000000000000000\\545407F2\\000B0000\\tu0000000A_00000000"), "permanent file untouched")
end)

test("remove TUs for games that are not installed (quarantine + undo)", function()
	fresh()
	local CHECKS, ACTIONS, UNDO = require("checks"), require("actions"), require("undo")
	local before = snapshot()
	local cache = "Game:\\Data\\TitleUpdates\\4D4F434B53455249414C\\4E4E0001\\C1C1\\TU_1AAAAAA_0000004000000.0000000000081"
	FileSystem.WriteFile("Hdd1:\\Cache\\TU_1AAAAAA_0000004000000.0000000000081", string.rep("c", 32))
	local r = CHECKS.run()
	local fx = findFix(r, "tu_remove", function(f) return f.data.tu.Id == 60 end)
	ok(fx and fx.optional and fx.group == "foreign", "TU 60 (TitleID 4E4E0001, not installed) can be removed")
	ok(not findFix(r, "tu_remove", function(f) return f.data.tu.Id == 62 end), "TUs of installed games are never offered")
	local good, err = ACTIONS.apply(fx, { base = "Game:\\User\\Scripts\\Utility\\LibraryFixer\\" })
	ok(good, "removed: " .. tostring(err))
	eq(A.query("SELECT COUNT(*) AS n FROM TitleUpdates WHERE Id = 60")[1].n, 0, "row gone")
	ok(not FileSystem.FileExists(cache), "cache copy moved away")
	ok(not FileSystem.FileExists("Hdd1:\\Cache\\TU_1AAAAAA_0000004000000.0000000000081"), "live file moved away")
	ok(FileSystem.FileExists("Game:\\User\\Scripts\\Utility\\LibraryFixer\\Removed\\C1C1\\live"), "kept in Removed\\")
	-- undo puts everything back
	local logs = UNDO.list(UNDO.dir)
	local done, bad = ACTIONS.undo(UNDO.parse(FileSystem.ReadFile(UNDO.dir .. logs[1])))
	eq(bad, 0, "undo failures")
	ok(done > 0, "undo ran")
	ok(FileSystem.FileExists(cache), "cache copy restored")
	ok(FileSystem.FileExists("Hdd1:\\Cache\\TU_1AAAAAA_0000004000000.0000000000081"), "live file restored")
	eq(snapshot(), before, "database identical after undo")
end)

test("title update scan re-registers permanent files: Mass Apply again", function()
	fresh()
	local CHECKS, ACTIONS = require("checks"), require("actions")
	ok(ACTIONS.apply(findFix(CHECKS.run(), "mass_apply")), "first mass apply")
	-- Aurora's TU scan finds the two files in 000B0000 again; such rows have no cache copy
	A.sql([[INSERT INTO TitleUpdates (Id, DisplayName, FileName, LiveDeviceId, LivePath, TitleId, MediaId, BaseVersion, Version, Hash, BackupPath, FileSize) VALUES
		(80, 'GTA IV RUS TU8', 'tu00000006_00000000', '4D4F434B53455249414C', '\Content\0000000000000000\545407F2\000B0000\', 0x545407F2, 0x4A53F9F6, 6, 8, 'B1B1', '', '3.5 MB'),
		(81, 'GTA IV TU8', 'tu0000000A_00000000', '4D4F434B53455249414C', '\Content\0000000000000000\545407F2\000B0000\', 0x545407F2, 0x06759F9C, 10, 8, 'B2B2', '', '2.2 MB')]], false)
	local fx = findFix(CHECKS.run(), "mass_apply")
	ok(fx, "mass apply offered again")
	local good, err = ACTIONS.apply(fx)
	ok(good, "applied without a cache copy: " .. tostring(err))
	eq(A.query("SELECT COUNT(*) AS n FROM TitleUpdates WHERE Id IN (80, 81)")[1].n, 0, "rows gone")
	local live = "Hdd1:\\Content\\0000000000000000\\545407F2\\000B0000\\"
	eq(FileSystem.ReadFile(live .. "tu00000006_00000000"), string.rep("4", 96), "GTA IV TU still in place")
	eq(FileSystem.ReadFile(live .. "tu0000000A_00000000"), string.rep("E", 96), "EFLC TU still in place")
end)

test("TU with another MediaID but the game's base version fits (GTA V)", function()
	fresh()
	A.sql("UPDATE ContentItems SET BaseVersion = 9 WHERE Id = 122", false)
	A.sql([[INSERT INTO TitleUpdates (Id, DisplayName, FileName, LiveDeviceId, LivePath, TitleId, MediaId, BaseVersion, Version, Hash, BackupPath, FileSize) VALUES
		(85, 'Grand Theft Auto V Title Update', 'tu00000009_00000000', '4D4F434B53455249414C', '\Content\0000000000000000\545408A7\000B0000\', 0x545408A7, 0x0C48794E, 9, 27, 'C5C5', '', '125 MB');
		INSERT INTO settings.ActiveTitleUpdates (TitleUpdateId) VALUES (85)]], false)
	local r = require("checks").run()
	ok(not findFix(r, "tu_off", function(fx) return fx.data.tu.Id == 85 and not fx.optional end), "not flagged as another disc version")
	ok(not findText(r, "another disc version %(MediaID 0C48794E%)"), "no wrong-media warning")
end)

test("bulk enable is offered even for a single allowed update; report lists problems first", function()
	fresh()
	-- only Gamma's TU (release) stays allowed
	FileSystem.DeleteFile("Hdd1:\\Content\\0000000000000000\\41410005\\000B0000\\tu00000001_00000000")
	local CHECKS, App = require("checks"), require("app")
	local r = CHECKS.run()
	local req = 0
	for _, fx in ipairs(r.fixes) do if fx.kind ~= "cover" and not fx.optional then req = req + 1 end end
	A.strictDialogs = true
	-- main menu -> fix menu -> disabled updates -> (look) -> back -> back -> exit
	A.answers = { 2, req + 2, 0, 0, 0 }
	App.main("test")
	local seen
	for _, e in ipairs(A.log) do
		if e.kind == "list" and e.title == "Enable a title update (one game at a time)" then seen = e.items end
	end
	ok(seen and seen[1] == "Enable all allowed updates (1)", "bulk entry shown for one update: " .. tostring(seen and seen[1]))
	-- report: problems first, with the suggested fix
	local lines = CHECKS.render(r, "t")
	local text = table.concat(lines, "\n")
	ok(string.find(lines[2], "Problems: " .. r.problems, 1, true), "summary counts problems")
	ok(string.find(text, "== Problems (", 1, true), "problems block")
	local p = string.find(text, "== Problems (", 1, true)
	local d = string.find(text, "== Descriptions (", 1, true) or math.huge
	ok(p and p < d, "problems before details")
	ok(string.find(text, "deletes it when the game starts unless the update is enabled -> Enable title update", 1, true), "problem shows its fix")
end)

test("confirmations fit on one screen", function()
	for _, lang in ipairs({ "en", "ru" }) do
		fresh()
		if lang == "ru" then A.sql("UPDATE SystemSettings SET Value = 'RU-RU.xzp' WHERE Name = 'LanguagePack'", false) end
		require("i18n").detect(require("db"))
		local App, U = require("app"), require("util")
		local r = require("checks").run()
		for _, fx in ipairs(r.fixes) do
			if fx.kind == "mass_apply" or fx.kind == "tu_off" or fx.kind == "rename" or fx.kind == "hide" then
				local pages = U.paginate(App.describe(fx), 40, 9)
				eq(#pages, 1, lang .. " " .. fx.kind .. " " .. fx.name .. " pages")
			end
		end
		eq(#U.paginate(require("i18n").L("restart_prompt"), 40, 9), 1, lang .. " restart prompt")
	end
end)

print(string.format("\n%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
