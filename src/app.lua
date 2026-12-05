-- main.lua: menus and dialogs.
local U = require("util")
local DB = require("db")
local FS = require("fs")
local I = require("i18n")
local CHECKS = require("checks")
local ACTIONS = require("actions")
local UNDO = require("undo")
local UNITY = require("unity")
local L = I.L

-- Aurora 0.7b runs Lua 5.3 (no global unpack); the tests run 5.1.
local unpack = table.unpack or unpack -- luacheck: ignore

local App = {}
App.version = "dev"
App.base = ""
App.needRestart = false
App.changed = false
App.unityChecked = {}

-- Aurora's message box shows about 8 lines of ~38 characters and does not
-- scroll, so long texts are wrapped and split into pages.
local BOX_WIDTH, BOX_LINES = 40, 9

local function box(title, text, buttons)
	local r = Script.ShowMessageBox(title, text, unpack(buttons))
	if type(r) ~= "table" then return 0 end
	return tonumber(r.Button) or 0
end

-- msg(title, text, button1, button2, ...) -> number of the pressed button of
-- the last page, or 0 if the user left on an earlier page.
local function msg(title, text, ...)
	local buttons = { ... }
	if #buttons == 0 then buttons = { L("btn_ok") } end
	local pages = U.paginate(text, BOX_WIDTH, BOX_LINES)
	local n = #pages
	for p = 1, n - 1 do
		if box(title .. "  " .. p .. "/" .. n, pages[p], { L("btn_next"), L("btn_cancel") }) ~= 1 then return 0 end
	end
	return box(n > 1 and (title .. "  " .. n .. "/" .. n) or title, pages[n], buttons)
end
App.msg = msg

local function popup(title, list)
	local r = Script.ShowPopupList(title, "-", list)
	if type(r) ~= "table" or r.Canceled or not r.Selected then return nil end
	return tonumber(r.Selected.Key)
end

local function status(text)
	if Script.SetStatus then Script.SetStatus(text) end
end

local function progress(i, n)
	if Script.SetProgress and n > 0 then Script.SetProgress(math.floor(i * 100 / n)) end
end

function App.scan()
	status(L("scanning"))
	local report = CHECKS.run(function(i, n, name) status(L("scanning") .. " " .. name); progress(i, n) end)
	App.report = report
	return report
end

function App.showReport()
	local report = App.scan()
	local lines = CHECKS.render(report, App.version)
	local path = App.base .. "report.txt"
	FS.write(path, table.concat(lines, "\r\n") .. "\r\n")
	if report.problems == 0 and #report.fixes == 0 then
		msg(L("app"), L("report_empty") .. "\n\n" .. L("report_saved", path))
		return
	end
	table.insert(lines, "")
	table.insert(lines, L("report_saved", path))
	if report.state.descriptionsTemplate then
		table.insert(lines, "")
		table.insert(lines, L("desc_template", require("descfile").name))
	end
	msg(L("report_short"), table.concat(lines, "\n"), L("btn_close"))
end

function App.describe(fx)
	local text = string.format(L("fix_before_after"), fx.name .. "\n" .. fx.title, fx.before or "-", fx.after or "-")
	if fx.info then text = text .. "\n\n" .. fx.info end
	return text
end

-- Confirm and apply a list of fixes one by one.
function App.applyFixes(list)
	local applied, skipped, failed = 0, 0, 0
	for i, fx in ipairs(list) do
		local b = msg(L("fix_confirm_title", i, #list), App.describe(fx), L("btn_apply"), L("btn_skip"), L("btn_cancel"))
		if b == 3 or b == 0 then break end
		if b == 1 then
			local ok, err, flags = ACTIONS.apply(fx, App)
			if type(flags) == "table" and flags.restart then App.needRestart = true end
			if ok then
				applied = applied + 1
				App.changed = true
			elseif err == "canceled" then
				skipped = skipped + 1
			else
				failed = failed + 1
				msg(L("app"), L("fix_failed", tostring(err)))
			end
		else
			skipped = skipped + 1
		end
	end
	-- one successful fix needs no summary; several (or a failure) do
	if #list > 1 or failed > 0 then
		msg(L("app"), L("fix_done", applied, skipped, failed))
	end
end

-- required fixes, and optional ones of one group ("disabled" title updates
-- that may be enabled, or "unconfirmed" enabled ones that may be disabled)
local function fixable(report, group)
	group = group or "disabled"
	local required, optional = {}, {}
	for _, fx in ipairs(report.fixes) do
		if fx.kind ~= "cover" then
			if not fx.optional then
				table.insert(required, fx)
			elseif (fx.group or "disabled") == group then
				table.insert(optional, fx)
			end
		end
	end
	return required, optional
end

-- A list of optional fixes of one group, with "apply all" on top.
function App.groupMenu(group, pickKey, allKey)
	while true do
		local _, list = fixable(App.scan(), group)
		if #list == 0 then return end
		local items, actions = {}, {}
		table.insert(items, L(allKey, #list))
		table.insert(actions, function()
			local names = {}
			for _, fx in ipairs(list) do table.insert(names, "- " .. fx.name) end
			if msg(L(pickKey), L(allKey, #list) .. ":\n" .. table.concat(names, "\n"),
				L("btn_apply"), L("btn_cancel")) ~= 1 then return end
			local applied, failed = 0, 0
			for i, fx in ipairs(list) do
				progress(i, #list)
				local ok, _, flags = ACTIONS.apply(fx, App)
				if type(flags) == "table" and flags.restart then App.needRestart = true end
				if ok then applied = applied + 1; App.changed = true else failed = failed + 1 end
			end
			msg(L("app"), L("fix_done", applied, 0, failed))
		end)
		for _, fx in ipairs(list) do
			table.insert(items, U.ucut((fx.risky and "(!) " or "") .. fx.name, 60))
			table.insert(actions, function() App.applyFixes({ fx }) end)
		end
		local k = popup(L(pickKey), items)
		if not k then return end
		actions[k]()
	end
end

-- Enabled TUs without proof of origin: disable all at once or one by one.
function App.unconfirmedMenu()
	App.groupMenu("unconfirmed", "fix_unconfirmed_pick", "fix_unconfirmed_all")
end

-- TUs for games that are not installed: remove all at once or one by one.
function App.foreignMenu()
	App.groupMenu("foreign", "fix_foreign_pick", "fix_foreign_all")
end

-- Ask XboxUnity about TUs whose origin is still unknown: a hash XboxUnity
-- does not know is a repacker's own TU (and therefore allowed). Done once per
-- TitleID; the answer is remembered in tu_origin.txt.
function App.checkUnknownOrigins(list)
	if Aurora.HasInternetConnection and Aurora.HasInternetConnection() == false then return false end
	local ORIGIN = require("origin")
	local byTid, changed = {}, false
	for _, fx in ipairs(list) do
		local tu = fx.data.tu
		if fx.blocked and tu.Origin == "unknown" and not App.unityChecked[tu.TitleId] then
			byTid[tu.TitleId] = byTid[tu.TitleId] or {}
			table.insert(byTid[tu.TitleId], tu)
		end
	end
	local tids = U.keys(byTid)
	for i, tid in ipairs(tids) do
		progress(i, #tids)
		status(L("unity_tu_check", U.hex8(tid)))
		App.unityChecked[tid] = true
		local known = UNITY.knownTuHashes(tid)
		if known then
			-- also include the other TUs of that TitleID that Aurora knows
			if ORIGIN.recordUnity(byTid[tid], known) then changed = true end
		end
	end
	return changed
end

-- Opt-in title updates. Allowed ones (shipped with the release) can be
-- enabled in one go; blocked ones only show why they are blocked.
function App.enableBulk(list)
	local names = {}
	for _, fx in ipairs(list) do table.insert(names, "- " .. fx.name) end
	if msg(L("fix_optional_pick"), L("fix_bulk_confirm", table.concat(names, "\n")), L("btn_apply"), L("btn_cancel")) ~= 1 then
		return
	end
	local applied, failed = 0, 0
	for i, fx in ipairs(list) do
		progress(i, #list)
		local ok, _, flags = ACTIONS.apply(fx, App)
		if type(flags) == "table" and flags.restart then App.needRestart = true end
		if ok then applied = applied + 1; App.changed = true else failed = failed + 1 end
	end
	msg(L("app"), L("fix_bulk_done", applied, failed))
end

function App.optionalMenu()
	local _, first = fixable(App.scan())
	if App.checkUnknownOrigins(first) then App.scan() end
	while true do
		local _, list = fixable(App.report or App.scan())
		App.report = nil
		if #list == 0 then
			msg(L("app"), L("fix_optional_none"))
			return
		end
		local bulk = {}
		for _, fx in ipairs(list) do if fx.bulk then table.insert(bulk, fx) end end
		local items, actions = {}, {}
		if #bulk >= 1 then
			table.insert(items, L("fix_bulk", #bulk))
			table.insert(actions, function() App.enableBulk(bulk) end)
		end
		for _, fx in ipairs(list) do
			local suffix = "  [" .. L("origin_" .. fx.origin) .. (fx.blocked and (", " .. L("blocked_suffix")) or "") .. "]"
			table.insert(items, U.ucut(fx.name, 40) .. suffix)
			if fx.blocked then
				table.insert(actions, function()
					msg(L("fx_blocked_tu"), fx.name .. "\n" .. fx.data.tu.DisplayName .. "\n\n" .. fx.info)
				end)
			else
				table.insert(actions, function() App.applyFixes({ fx }) end)
			end
		end
		local k = popup(L("fix_optional_pick"), items)
		if not k then return end
		actions[k]()
	end
end

function App.fixMenu()
	while true do
		local report = App.scan()
		local list, optional = fixable(report)
		local _, unconfirmed = fixable(report, "unconfirmed")
		local _, foreign = fixable(report, "foreign")
		if #list == 0 and #optional == 0 and #unconfirmed == 0 and #foreign == 0 then
			msg(L("app"), L("report_empty"))
			return
		end
		local items, actions = {}, {}
		if #list > 0 then
			table.insert(items, L("fix_apply_all", #list))
			table.insert(actions, function() App.applyFixes(list) end)
		end
		for _, fx in ipairs(list) do
			table.insert(items, U.ucut(fx.title .. ": " .. fx.name, 70))
			table.insert(actions, function() App.applyFixes({ fx }) end)
		end
		if #optional > 0 then
			table.insert(items, L("fix_optional", #optional))
			table.insert(actions, App.optionalMenu)
		end
		if #unconfirmed > 0 then
			table.insert(items, L("fix_unconfirmed", #unconfirmed))
			table.insert(actions, App.unconfirmedMenu)
		end
		if #foreign > 0 then
			table.insert(items, L("fix_foreign", #foreign))
			table.insert(actions, App.foreignMenu)
		end
		local k = popup(L("fix_pick"), items)
		if not k then return end
		actions[k]()
	end
end

function App.covers(onlyQueue)
	if Aurora.HasInternetConnection and Aurora.HasInternetConnection() == false then
		msg(L("unity_title"), L("unity_no_net"))
		return
	end
	local items = {}
	if onlyQueue then
		local q = UNITY.loadQueue()
		local st = CHECKS.load()
		for id in pairs(q) do
			if st.byId[id] then table.insert(items, st.byId[id]) end
		end
	else
		local report = App.scan()
		items = report.state.missingCovers or {}
	end
	if #items == 0 then
		msg(L("unity_title"), L("unity_none_missing"))
		return
	end
	local res = UNITY.run(items, function(i, n) progress(i, n) end)
	local text = L("unity_done", #res.ok, #res.notfound, #res.failed)
	local apply = require("config").unity.applyMode == "setasset"
	if #res.ok > 0 and not apply then text = text .. "\n\n" .. L("unity_saved_only", App.base .. "Covers\\") end
	msg(L("unity_title"), text)
	if apply then
		for _, r in ipairs(res.ok) do
			if msg(L("unity_title"), L("unity_apply", r.item.Name), L("btn_yes"), L("btn_no")) == 1 then
				local ok, err = UNITY.apply(r.item, r.path)
				if ok then App.changed = true else msg(L("unity_title"), L("cover_failed", tostring(err))) end
			end
		end
	end
end

-- Pick any game and replace its cover with one from XboxUnity.
function App.coverForGame()
	local st = CHECKS.load()
	local games = {}
	for _, it in ipairs(st.items) do
		if it.ContentGroup ~= 5 then table.insert(games, it) end
	end
	local names = {}
	for i, it in ipairs(games) do names[i] = U.ucut(it.Name, 60) end
	local k = popup(L("cover_pick_game"), names)
	if not k then return end
	local it = games[k]
	status(L("unity_listing", it.Name))
	local list, err = UNITY.listCovers(it.TitleId)
	if not list then
		msg(L("unity_title"), L("cover_failed", tostring(err)))
		return
	end
	local covers = {}
	for _, c in ipairs(list) do
		if type(c) == "table" and type(c.url) == "string" then table.insert(covers, c) end
		if #covers >= 30 then break end
	end
	if #covers == 0 then
		msg(L("unity_title"), L("unity_notfound", it.Name))
		return
	end
	local entries = {}
	for i, c in ipairs(covers) do
		local who = (c.official == true or c.official == "1") and L("cover_official") or L("cover_user", tostring(c.author or "?"))
		entries[i] = L("cover_item", i, who, tostring(c.rating or "-"), math.floor((tonumber(c.filesize) or 0) / 1024))
	end
	local ci = popup(L("cover_pick", U.ucut(it.Name, 40)), entries)
	if not ci then return end
	status(L("unity_downloading", it.Name))
	local path, derr = UNITY.downloadCover(it, covers[ci])
	if not path then
		msg(L("unity_title"), L("cover_failed", tostring(derr)))
		return
	end
	local ok, aerr = UNITY.apply(it, path)
	if ok then
		App.changed = true
		msg(L("unity_title"), L("cover_applied", it.Name))
	else
		msg(L("unity_title"), L("cover_failed", tostring(aerr)))
	end
end

function App.undoMenu()
	local dir = App.base .. "Undo\\"
	local logs = UNDO.list(dir)
	if #logs == 0 then
		msg(L("app"), L("undo_none"))
		return
	end
	local k = popup(L("undo_pick"), logs)
	if not k then return end
	local name = logs[k]
	local records = UNDO.parse(FS.read(dir .. name))
	if msg(L("app"), L("undo_confirm", #records, name), L("btn_yes"), L("btn_no")) ~= 1 then return end
	local done, failed, restart = ACTIONS.undo(records)
	if restart then App.needRestart = true end
	if done > 0 then App.changed = true end
	FS.rename(dir .. name, dir .. name .. ".undone")
	msg(L("app"), L("undo_done", done, failed))
end

function App.finish()
	if App.changed then
		local refresh = Script.SetRefreshListOnExit or Script.RefreshListOnExit
		if refresh then pcall(refresh, true) end
	end
	if App.needRestart then
		if msg(L("app"), L("restart_prompt"), L("btn_yes"), L("btn_no")) == 1 then
			Aurora.Restart()
		end
	end
end

function App.main(version)
	App.version = version or App.version
	App.base = FS.withslash(Script.GetBasePath())
	I.detect(DB)
	UNITY.base = App.base
	UNITY.status = status
	require("descfile").base = App.base
	require("origin").base = App.base
	UNDO.begin(App.base .. "Undo\\")
	while true do
		local q = UNITY.queueCount()
		local entries = {
			{ L("menu_report"), App.showReport },
			{ L("menu_fix", 0), App.fixMenu },
			{ L("menu_covers"), function() App.covers(false) end },
		}
		if q > 0 then
			table.insert(entries, { L("menu_covers_queue", q), function() App.covers(true) end })
		end
		table.insert(entries, { L("menu_cover_game"), App.coverForGame })
		table.insert(entries, { L("menu_undo"), App.undoMenu })
		table.insert(entries, { L("menu_settings_info"), function() msg(L("app"), L("about", App.version)) end })
		local names = {}
		for i, e in ipairs(entries) do names[i] = e[1] end
		names[2] = L("menu_fix_plain")
		local k = popup(L("menu_title", App.version), names)
		if not k then break end
		entries[k][2]()
	end
	App.finish()
end

return App
