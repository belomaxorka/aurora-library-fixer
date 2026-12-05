-- checks.lua: read-only analysis of the library. Produces findings, each
-- optionally carrying one or more fixes (applied later by actions.lua).
local U = require("util")
local DB = require("db")
local FS = require("fs")
local I = require("i18n")
local C = require("config")
local DESC = require("descfile")
local ORIGIN = require("origin")
local L = I.L

local M = {}

local function key(tid, mid) return U.hex8(tid) .. ":" .. U.hex8(mid) end

local function finding(list, level, name, text, fixes)
	local f = { level = level, name = name, text = text, fixes = fixes or {} }
	table.insert(list, f)
	return f
end

-- Load everything the checks need in one go (also used by actions).
function M.load()
	local st = {}
	st.items = DB.content()
	st.tus = DB.titleUpdates()
	st.drives = FS.drives()
	st.manifest = ORIGIN.annotate(st.tus, st.drives)
	st.hidden = DB.hidden()
	st.profiles = DB.profiles()
	st.byId = {}
	st.byTitle = {}
	for _, it in ipairs(st.items) do
		st.byId[it.Id] = it
		local t = st.byTitle[it.TitleId]
		if not t then t = {}; st.byTitle[it.TitleId] = t end
		table.insert(t, it)
	end
	return st
end

-- 1. Descriptions -----------------------------------------------------------
function M.descriptions(st)
	local out = {}
	local fromFile = DESC.load()
	local missing = {}
	for _, it in ipairs(st.items) do
		if C.metadataGroups[it.ContentGroup] then
			local d = U.trim(it.Description)
			local text
			if d == "" then
				text = L("desc_empty")
			elseif U.lower(d) == U.lower(U.trim(it.Publisher)) or U.lower(d) == U.lower(U.trim(it.Developer)) then
				text = L("desc_is_publisher", U.ucut(d, 40))
			elseif U.ulen(d) < C.minDescriptionLength then
				text = L("desc_short", U.ulen(d), U.ucut(d, 40))
			end
			if text then
				local new = DESC.lookup(fromFile, it)
				if not new then table.insert(missing, it) end
				finding(out, "warn", it.Name, text, { {
					kind = "edit_desc", title = L("fx_desc"), name = it.Name, prompt = L("fx_desc_prompt", it.Name),
					before = d == "" and "-" or U.ucut(d, 60),
					after = new and U.ucut(new, 120) or L("desc_after_keyboard", DESC.name),
					data = { id = it.Id, old = it.Description, new = new },
				} })
			end
		end
	end
	st.descriptionsTemplate = DESC.template(missing)
	return out
end

-- 2. Covers -----------------------------------------------------------------
function M.covers(st)
	local out = {}
	local dirs = FS.dirs(C.gameDataDir)
	if #dirs == 0 then
		st.coverCheckUnavailable = true
		return out
	end
	local set = {}
	for _, d in ipairs(dirs) do set[string.upper(d)] = true end
	st.missingCovers = {}
	for _, it in ipairs(st.items) do
		if C.metadataGroups[it.ContentGroup] then
			local dname = U.hex8(it.TitleId) .. "_" .. U.hex8(it.Id)
			local has = false
			if set[dname] then
				for _, f in ipairs(FS.files(C.gameDataDir .. dname)) do
					if string.find(string.upper(f), "^GC") then has = true break end
				end
			end
			if not has then
				table.insert(st.missingCovers, it)
				finding(out, "warn", it.Name, L("cover_missing"), { {
					kind = "cover", title = L("fx_cover"), name = it.Name,
					before = L("cover_missing"), after = "XboxUnity",
					data = { id = it.Id, titleId = it.TitleId },
				} })
			end
		end
	end
	return out
end

local function hiddenProfiles(st, id)
	local n, missing = 0, {}
	for _, p in ipairs(st.profiles) do
		if st.hidden[id .. "|" .. p] then n = n + 1 else table.insert(missing, p) end
	end
	return n, missing
end

-- 3. Multi-disc games -------------------------------------------------------
function M.multidisc(st)
	local out = {}
	local tids = {}
	for tid, list in pairs(st.byTitle) do
		for _, it in ipairs(list) do
			if it.DiscsInSet > 1 then tids[tid] = true break end
		end
	end
	for _, tid in ipairs(U.keys(tids)) do
		local list = st.byTitle[tid]
		local first
		for _, it in ipairs(list) do
			if it.DiscsInSet > 1 and it.DiscNum == 1 then first = it end
		end
		for _, it in ipairs(list) do
			if it.DiscsInSet > 1 and it.DiscNum >= 2 then
				if not first then
					finding(out, "info", it.Name, L("disc_only_n", it.DiscNum, it.DiscsInSet))
				elseif U.basename(it.Name) ~= U.basename(first.Name) then
					finding(out, "info", first.Name, L("disc_other_content", it.DiscNum, it.Name))
				else
					local fixes = {}
					local base = first.Name
					if U.hasDiscLabel(base) then base = string.gsub(base, "%s*%(.-%)%s*$", "") end
					if not U.hasDiscLabel(it.Name) then
						finding(out, "warn", it.Name, L("disc_needs_label", it.DiscNum), { {
							kind = "rename", title = L("fx_label", it.DiscNum), name = it.Name,
							before = it.Name, after = base .. I.disc_label(it.DiscNum),
							data = { id = it.Id, old = it.Name, new = base .. I.disc_label(it.DiscNum) },
						} })
					end
					local n, missing = hiddenProfiles(st, it.Id)
					if #missing > 0 then
						table.insert(fixes, {
							kind = "hide", title = L("fx_hide", it.DiscNum), name = it.Name,
							before = n == 0 and L("shown") or L("hidden", n),
							after = L("hidden", #st.profiles),
							data = { id = it.Id, profiles = missing },
						})
						finding(out, "warn", it.Name, L("disc_not_hidden", it.DiscNum), fixes)
					end
				end
			end
		end
	end
	return out
end

-- Items that are "one game per entry" (not 2nd+ discs of a set).
local function singleEntries(list)
	local r = {}
	for _, it in ipairs(list) do
		if it.DiscsInSet <= 1 or it.DiscNum <= 1 then table.insert(r, it) end
	end
	return r
end

-- TitleIDs used by several different games/discs (different MediaIDs).
function M.sharedTitleIds(st)
	local shared = {}
	for tid, list in pairs(st.byTitle) do
		local media, singles = {}, singleEntries(list)
		local n = 0
		for _, it in ipairs(singles) do
			if it.ContentGroup == 1 and not media[it.MediaId] then media[it.MediaId] = true; n = n + 1 end
		end
		if n > 1 then shared[tid] = singles end
	end
	st.shared = shared
	return shared
end

-- 4. Shared TitleIDs (GTA IV + EFLC) ----------------------------------------
function M.shared(st)
	local out = {}
	local shared = st.shared or M.sharedTitleIds(st)
	for _, tid in ipairs(U.keys(shared)) do
		local list = shared[tid]
		local byName = {}
		for _, it in ipairs(list) do
			local b = U.basename(it.Name)
			byName[b] = (byName[b] or 0) + 1
		end
		local names = {}
		for _, it in ipairs(list) do table.insert(names, it.Name) end
		local dup = false
		for _, it in ipairs(list) do
			if byName[U.basename(it.Name)] > 1 then
				dup = true
				local known = C.knownNames[key(it.TitleId, it.MediaId)]
				local fx = {
					kind = "rename", title = L("fx_rename"), name = it.Name,
					before = it.Name, after = known or "?",
					data = { id = it.Id, old = it.Name, new = known, prompt = L("fx_rename_prompt", U.hex8(it.MediaId)) },
				}
				if known and known == it.Name then fx = nil end
				finding(out, "warn", it.Name .. " [" .. U.hex8(it.MediaId) .. "]",
					L("shared_same_name", byName[U.basename(it.Name)], it.Name, U.hex8(tid)), fx and { fx } or nil)
			end
		end
		if not dup then
			finding(out, "info", U.hex8(tid), L("shared_ok", U.hex8(tid), table.concat(names, ", ")))
		end
	end
	return out
end

local function latest(list)
	local best
	for _, tu in ipairs(list) do
		if not best or tu.Version > best.Version
			or (tu.Version == best.Version and tu.BaseVersion > best.BaseVersion)
			or (tu.Version == best.Version and tu.BaseVersion == best.BaseVersion and tu.Id > best.Id) then
			best = tu
		end
	end
	return best
end
M.latest = latest

-- 5. Title updates ----------------------------------------------------------
function M.titleUpdates(st)
	local out = {}
	local shared = st.shared or M.sharedTitleIds(st)
	local byTitle = {}
	for _, tu in ipairs(st.tus) do
		local t = byTitle[tu.TitleId]
		if not t then t = {}; byTitle[tu.TitleId] = t end
		table.insert(t, tu)
	end

	for _, tid in ipairs(U.keys(byTitle)) do
		local tus = byTitle[tid]
		local items = st.byTitle[tid]
		local mediaInstalled = {}
		for _, it in ipairs(items or {}) do mediaInstalled[it.MediaId] = it end
		-- Which installed game does a TU belong to? Same MediaID, or - since the
		-- console matches updates by TitleID and base version - an installed disc
		-- of this TitleID with the same (known) base version. Example: every
		-- XboxUnity TU for GTA V names disc 1's MediaID, also for the play disc.
		local function fit(tu)
			if mediaInstalled[tu.MediaId] then return mediaInstalled[tu.MediaId] end
			for _, it in ipairs(items or {}) do
				if it.BaseVersion > 0 and tu.BaseVersion > 0
					and (it.BaseVersion == tu.BaseVersion or it.BaseVersion % 256 == tu.BaseVersion % 256) then
					return it
				end
			end
			return nil
		end
		local activeList = {}
		for _, tu in ipairs(tus) do if tu.Active then table.insert(activeList, tu) end end

		-- TUs per installed MediaId. A TU only loads for the disc whose MediaID
		-- and base version it was built for (the file name tuXXXXXXXX_ carries
		-- the base version), so mismatching TUs are never candidates.
		local perMedia = {}
		-- base versions already covered by a permanently installed TU file
		local permanent = {}
		do
			local managedNames = {}
			for _, tu in ipairs(tus) do managedNames[string.upper(tu.FileName)] = true end
			for _, file in ipairs(items and M.liveTuFiles(tid) or {}) do
				if not managedNames[string.upper(file)] then
					local b = tonumber(string.match(file, "^[tT][uU](%x%x%x%x%x%x%x%x)_"), 16)
					if b then permanent[b] = true end
				end
			end
		end
		for _, tu in ipairs(tus) do
			local it = items and fit(tu)
			-- TUs covered by a permanently installed file are handled by the
			-- permanent-TU check below
			local covered = permanent[tu.BaseVersion] or permanent[tu.BaseVersion % 256]
			if not covered and items and (it or tu.MediaId == 0) then
				-- ContentItems.BaseVersion sometimes holds the full version (0xA02)
				-- while the TU carries only its low byte (2): compare both ways.
				if it and it.BaseVersion > 0 and tu.BaseVersion > 0 and it.BaseVersion ~= tu.BaseVersion
					and (it.BaseVersion % 256) ~= (tu.BaseVersion % 256) then
					local fixes
					if tu.Active then
						fixes = { {
							kind = "tu_off", title = L("fx_disable_tu"), name = tu.DisplayName,
							before = L("active"), after = L("not_active"), data = { tu = tu },
						} }
					end
					finding(out, tu.Active and "warn" or "info", tu.DisplayName,
						L("tu_wrong_base", tu.FileName, tu.BaseVersion, it.Name, it.BaseVersion), fixes)
				else
					local k = tu.MediaId
					perMedia[k] = perMedia[k] or {}
					table.insert(perMedia[k], tu)
				end
			end
		end
		local mediaWithTu = U.keys(perMedia)

		if not items then
			for _, tu in ipairs(activeList) do
				tu.reported = true
				finding(out, "warn", tu.DisplayName, L("tu_orphan", tu.FileName), { {
					kind = "tu_off", title = L("fx_disable_tu"), name = tu.DisplayName,
					before = L("active"), after = L("not_active"), data = { tu = tu },
				} })
			end
			-- No game with this TitleID is installed: the update can never load.
			-- Offer to remove it (files go to the script's Removed\ folder).
			for _, tu in ipairs(tus) do
				finding(out, "info", tu.DisplayName, L("tu_no_game", U.hex8(tid)), { {
					kind = "tu_remove", optional = true, group = "foreign", bulk = true,
					title = L("fx_remove_tu"), name = tu.DisplayName,
					before = L("tu_listed", tu.DisplayName), after = L("tu_removed_to"),
					data = { tu = tu },
				} })
			end
		elseif shared[tid] and #mediaWithTu > 1 then
			-- Several discs with their own TUs under one TitleID: Aurora can keep
			-- only one active, so offer Mass Apply of the latest TU per disc.
			local chosen, names, clash = {}, {}, false
			for _, mid in ipairs(mediaWithTu) do
				local tu = latest(perMedia[mid])
				local fname = string.upper(tu.LivePath .. tu.FileName)
				if names[fname] then clash = true end
				names[fname] = true
				table.insert(chosen, tu)
			end
			local before, files = {}, {}
			for _, tu in ipairs(chosen) do
				local game = mediaInstalled[tu.MediaId]
				table.insert(before, U.ucut(game and game.Name or U.hex8(tu.MediaId), 30) .. " - "
					.. (tu.Active and L("active") or L("not_active")))
				table.insert(files, (string.gsub(tu.FileName, "_00000000$", "")))
			end
			local folder = string.gsub(chosen[1].LivePath, "^.*\\(.-\\.-)\\$", "%1")
			local after = { L("mass_after", table.concat(files, ", "), folder) }
			if clash then
				-- both TUs would need the same file name in the same folder
				finding(out, "warn", U.hex8(tid), L("shared_tu_clash", U.hex8(tid)))
			else
				finding(out, "warn", U.hex8(tid), L("shared_tu", U.hex8(tid), #chosen), { {
					kind = "mass_apply", title = L("fx_mass_apply"), name = "TitleID " .. U.hex8(tid),
					before = "\n" .. table.concat(before, "\n"), after = table.concat(after, "\n"),
					data = { tus = chosen },
				} })
			end
		else
			for _, tu in ipairs(activeList) do
				if tu.MediaId ~= 0 and not fit(tu) then
					tu.reported = true
					finding(out, "warn", tu.DisplayName, L("tu_wrong_media", U.hex8(tu.MediaId), tu.FileName), { {
						kind = "tu_off", title = L("fx_disable_tu"), name = tu.DisplayName,
						before = L("active"), after = L("not_active"), data = { tu = tu },
					} })
				end
			end
			if #activeList > 1 then
				finding(out, "warn", (items[1] and items[1].Name) or U.hex8(tid), L("tu_multi_active", #activeList))
			end
			if #activeList == 0 and #mediaWithTu > 0 then
				-- Not a problem as such: the game simply runs without the update.
				-- Only a TU that provably came with the release (or a TitleID the
				-- user allowed) may be enabled; anything else is blocked so that
				-- an official update cannot break a translated/fixed build.
				local cands = perMedia[mediaWithTu[1]]
				local allowed = {}
				for _, tu in ipairs(cands) do if tu.Allowed then table.insert(allowed, tu) end end
				local best = latest(#allowed > 0 and allowed or cands)
				local it = mediaInstalled[best.MediaId] or items[1]
				local note = L("tu_note_" .. best.Origin, U.hex8(tid))
				if best.Allowlisted and best.Origin ~= "release" and best.Origin ~= "community" then
					note = L("tu_note_allowlisted")
				end
				local fx = {
					kind = best.Allowed and "tu_on" or "tu_blocked", optional = true, group = "disabled", name = it.Name,
					title = best.Allowed and L("fx_enable_tu") or L("fx_blocked_tu"),
					before = L("not_active"), after = L("active") .. ": " .. best.DisplayName,
					info = note, bulk = best.Allowed, blocked = not best.Allowed, origin = best.Origin,
					data = { tu = best, tid = U.hex8(tid) },
				}
				finding(out, "info", it.Name, L("tu_inactive", best.DisplayName) .. " [" .. L("origin_" .. best.Origin) .. "]", { fx })
				-- An allowed TU whose file is in the game's folder right now: Aurora
				-- deletes files of disabled TUs when the game starts, so the game
				-- would lose an update it shipped with.
				local mp = st.drives and st.drives[string.upper(best.LiveDeviceId)]
				if best.Allowed and mp and FS.exists(mp .. best.LivePath .. best.FileName) then
					local f = out[#out]
					f.level = "warn"
					f.text = f.text .. ". " .. L("tu_will_be_removed")
				end
			end
		end

		for _, tu in ipairs(tus) do
			if tu.BackupPath ~= "" and not FS.exists(tu.BackupPath) then
				finding(out, "warn", tu.DisplayName, L("tu_no_backup", tu.FileName))
			end
		end
	end

	-- Title updates installed permanently (Mass Apply or copied by hand): files
	-- in the game's 000B0000 folder that Aurora does not manage. Aurora's list
	-- does not show them. If Aurora also has an *active* TU for the same disc
	-- (same base version), two different updates compete for one game.
	for _, tid in ipairs(U.keys(st.byTitle)) do
		local managed, activeByBase = {}, {}
		for _, tu in ipairs(byTitle[tid] or {}) do
			managed[string.upper(tu.FileName)] = true
			if tu.Active then
				activeByBase[tu.BaseVersion] = tu
				activeByBase[tu.BaseVersion % 256] = activeByBase[tu.BaseVersion % 256] or tu
			end
		end
		local permBases = {}
		for _, file in ipairs(M.liveTuFiles(tid)) do
			if not managed[string.upper(file)] then
				local base = tonumber(string.match(file, "^[tT][uU](%x%x%x%x%x%x%x%x)_"), 16)
				if base then permBases[base] = file end
				local game = st.byTitle[tid][1].Name
				local rival = base and activeByBase[base]
				if rival then
					rival.reported = true
					finding(out, "warn", game, L("tu_permanent_conflict", file, rival.DisplayName), { {
						kind = "tu_off", title = L("fx_drop_duplicate"), name = game,
						before = L("tu_two_for_one", file, rival.DisplayName),
						after = L("tu_keep_permanent", file),
						data = { tu = rival },
					} })
				else
					finding(out, "info", game, L("tu_permanent", file))
				end
			end
		end
		-- Disabled Aurora entries for a disc that already has a permanently
		-- installed TU: leftovers (e.g. the same TU downloaded again). Their
		-- database rows can go; the files in 000B0000 are not touched.
		for _, tu in ipairs(byTitle[tid] or {}) do
			local file = permBases[tu.BaseVersion] or permBases[tu.BaseVersion % 256]
			if file and not tu.Active then
				local game = st.byTitle[tid][1].Name
				finding(out, "info", game, L("tu_leftover", tu.DisplayName, file), { {
					kind = "tu_forget", title = L("fx_forget_tu"), name = game,
					before = L("tu_listed", tu.DisplayName), after = L("tu_keep_permanent", file),
					data = { tu = tu },
				} })
			end
		end
	end

	-- An enabled TU that the game's release did not ship with (the manifest
	-- knows the release, but not this TU): official updates on a translated or
	-- fixed build are the classic cause of crashes and lost translations.
	local man = st.manifest or { games = {}, gameTus = {} }
	for _, tu in ipairs(st.tus) do
		local gkey = U.hex8(tu.TitleId) .. ":" .. U.hex8(tu.MediaId)
		if tu.Active and not tu.reported and not tu.Allowed and (man.games[gkey] or tu.Origin == "aurora") and st.byTitle[tu.TitleId] then
			local game = st.byTitle[tu.TitleId][1].Name
			local text
			if man.games[gkey] then
				local shipped = 0
				for _ in pairs(man.gameTus[gkey] or {}) do shipped = shipped + 1 end
				text = L(shipped == 0 and "tu_not_in_release_none" or "tu_not_in_release", tu.DisplayName, man.games[gkey])
			else
				text = L("tu_downloaded_active", tu.DisplayName)
			end
			finding(out, "warn", game, text, { {
				kind = "tu_off", title = L("fx_disable_tu"), name = game,
				before = L("active") .. ": " .. tu.DisplayName, after = L("not_active") .. " (" .. L("origin_" .. tu.Origin) .. ")",
				data = { tu = tu },
			} })
		elseif tu.Active and not tu.reported and not tu.Allowed and st.byTitle[tu.TitleId] then
			-- Enabled, but nothing proves it came with the game (e.g. an old
			-- download in Hdd1:\Cache). Not an error; listed so the user can
			-- decide, one by one or all at once.
			local game = st.byTitle[tu.TitleId][1].Name
			local folder = false
			for _, it in ipairs(st.byTitle[tu.TitleId]) do
				if string.lower(it.Executable) == "default.xex" then folder = true end
			end
			finding(out, "info", game, L("tu_unconfirmed", tu.DisplayName), { {
				kind = "tu_off", optional = true, group = "unconfirmed", risky = folder,
				title = L("fx_disable_tu"), name = game,
				before = L("active") .. ": " .. tu.DisplayName, after = L("not_active"),
				info = folder and L("tu_unconfirmed_folder") or L("tu_unconfirmed_note"),
				data = { tu = tu },
			} })
		end
	end
	return out
end

-- tuXXXXXXXX_* files in Content\0000000000000000\<TitleID>\000B0000 on every
-- content drive.
function M.liveTuFiles(tid)
	local out = {}
	for _, mp in ipairs(C.contentDrives) do
		local dir = mp .. "\\Content\\0000000000000000\\" .. U.hex8(tid) .. "\\000B0000"
		for _, f in ipairs(FS.files(dir)) do
			if string.find(f, "^[tT][uU]%x%x%x%x%x%x%x%x_") then table.insert(out, f) end
		end
	end
	return out
end

-- Run all checks ------------------------------------------------------------
function M.run(progress)
	local st = M.load()
	M.sharedTitleIds(st)
	local sections = {
		{ key = "sec_desc", fn = M.descriptions },
		{ key = "sec_cover", fn = M.covers },
		{ key = "sec_disc", fn = M.multidisc },
		{ key = "sec_shared", fn = M.shared },
		{ key = "sec_tu", fn = M.titleUpdates },
	}
	local report = { state = st, sections = {}, fixes = {}, problems = 0 }
	for i, s in ipairs(sections) do
		if progress then progress(i, #sections, L(s.key)) end
		local findings = s.fn(st)
		table.insert(report.sections, { key = s.key, title = L(s.key), findings = findings })
		for _, f in ipairs(findings) do
			if f.level == "warn" then report.problems = report.problems + 1 end
			for _, fx in ipairs(f.fixes) do table.insert(report.fixes, fx) end
		end
	end
	return report
end

-- Plain-text rendering (report.txt and the on-screen pages).
function M.render(report, version)
	local lines = {}
	-- problems (warnings) first, each with what can be done; then the details
	local problems, fixable = {}, 0
	for _, s in ipairs(report.sections) do
		for _, f in ipairs(s.findings) do
			if f.level == "warn" then
				table.insert(problems, f)
				for _, fx in ipairs(f.fixes) do
					if fx.kind ~= "cover" and fx.kind ~= "tu_blocked" then fixable = fixable + 1 break end
				end
			end
		end
	end
	table.insert(lines, "Library Fixer " .. tostring(version or ""))
	table.insert(lines, L("report_summary", #report.state.items, #problems, fixable))
	if report.state.coverCheckUnavailable then
		table.insert(lines, "(" .. L("sec_cover") .. ": " .. C.gameDataDir .. " ?)")
	end
	if #problems > 0 then
		table.insert(lines, "")
		table.insert(lines, "== " .. L("sec_problems") .. " (" .. #problems .. ") ==")
		for _, f in ipairs(problems) do
			local how = f.fixes[1] and (" -> " .. f.fixes[1].title) or ""
			table.insert(lines, "[!] " .. f.name .. ": " .. f.text .. how)
		end
	end
	for _, s in ipairs(report.sections) do
		local infos = {}
		for _, f in ipairs(s.findings) do
			if f.level ~= "warn" then table.insert(infos, f) end
		end
		if #infos > 0 then
			table.insert(lines, "")
			table.insert(lines, "== " .. s.title .. " (" .. #infos .. ") ==")
			for _, f in ipairs(infos) do
				local fx = #f.fixes > 0 and " *" or ""
				table.insert(lines, "[i] " .. f.name .. ": " .. f.text .. fx)
			end
		end
	end
	return lines
end

return M
