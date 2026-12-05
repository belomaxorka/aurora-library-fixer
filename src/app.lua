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

local function msg(title, text, ...)
	local buttons = { ... }
	if #buttons == 0 then buttons = { L("btn_ok") } end
	local r = Script.ShowMessageBox(title, text, unpack(buttons))
	if type(r) ~= "table" then return 0 end
	return tonumber(r.Button) or 0
end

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

-- Show long text page by page (message boxes have limited room).
local LINES_PER_PAGE = 12
local function pages(title, lines)
	local n = math.max(1, math.ceil(#lines / LINES_PER_PAGE))
	for p = 1, n do
		local chunk = {}
		for i = (p - 1) * LINES_PER_PAGE + 1, math.min(#lines, p * LINES_PER_PAGE) do
			table.insert(chunk, U.ucut(lines[i], 90))
		end
		local t = title .. "  " .. L("page", p, n)
		if p < n then
			if msg(t, table.concat(chunk, "\n"), L("btn_next"), L("btn_close")) ~= 1 then return end
		else
			msg(t, table.concat(chunk, "\n"), L("btn_close"))
		end
	end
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
	if report.problems == 0 then
		msg(L("app"), L("report_empty") .. "\n\n" .. L("report_saved", path))
		return
	end
	table.insert(lines, "")
	table.insert(lines, L("report_saved", path))
	pages(L("menu_report"), lines)
end

local function describe(fx)
	local text = string.format(L("fix_before_after"), fx.name .. "\n" .. fx.title, fx.before or "-", fx.after or "-")
	if fx.info then text = text .. "\n\n" .. fx.info end
	return text
end

-- Confirm and apply a list of fixes one by one.
function App.applyFixes(list)
	local applied, skipped, failed = 0, 0, 0
	for i, fx in ipairs(list) do
		local b = msg(L("fix_confirm_title", i, #list), describe(fx), L("btn_apply"), L("btn_skip"), L("btn_cancel"))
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
	msg(L("app"), L("fix_done", applied, skipped, failed))
end

local function fixable(report)
	local required, optional = {}, {}
	for _, fx in ipairs(report.fixes) do
		if fx.kind ~= "cover" then
			if fx.optional then table.insert(optional, fx) else table.insert(required, fx) end
		end
	end
	return required, optional
end

-- Opt-in title updates: one game per pick, never "apply all".
function App.optionalMenu()
	while true do
		local _, list = fixable(App.scan())
		if #list == 0 then
			msg(L("app"), L("fix_optional_none"))
			return
		end
		local items = {}
		for _, fx in ipairs(list) do
			table.insert(items, U.ucut((fx.risky and "(!) " or "") .. fx.name, 70))
		end
		local k = popup(L("fix_optional_pick"), items)
		if not k then return end
		App.applyFixes({ list[k] })
	end
end

function App.fixMenu()
	while true do
		local report = App.scan()
		local list, optional = fixable(report)
		if #list == 0 and #optional == 0 then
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
	if #res.ok > 0 then text = text .. "\n\n" .. L("unity_saved_only", App.base .. "Covers\\") end
	msg(L("unity_title"), text)
	for _, r in ipairs(res.ok) do
		if require("config").unity.applyMode == "setasset" then
			if msg(L("unity_title"), L("unity_apply", r.item.Name), L("btn_yes"), L("btn_no")) == 1 then
				if UNITY.apply(r.item, r.path) then App.changed = true end
			end
		end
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
