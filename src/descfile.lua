-- descfile.lua: descriptions typed on a PC.
-- Aurora's on-screen keyboard hands only the low byte of each character to
-- scripts, so Cyrillic (and any non-Latin) text gets mangled. Instead, write
-- descriptions into descriptions.txt in the script folder (UTF-8):
--
--   # Game name                       <- comment
--   545407F2:4A53F9F6<TAB>Text...     <- TitleID:MediaID, or just TitleID
--
-- "\n" in the text becomes a line break.
local U = require("util")
local FS = require("fs")

local M = {}
M.base = ""
M.name = "descriptions.txt"

function M.path() return M.base .. M.name end

function M.load()
	local map = {}
	local text = FS.read(M.path())
	if not text then return map end
	text = string.gsub(text, "^\239\187\191", "") -- UTF-8 BOM
	for line in string.gmatch(text, "[^\n]+") do
		line = string.gsub(line, "\r$", "")
		if not string.find(line, "^%s*#") then
			local key, desc = string.match(line, "^%s*([%x:]+)\t(.*)$")
			desc = U.trim(desc and string.gsub(desc, "\\n", "\n") or "")
			if key and desc ~= "" then map[string.upper(key)] = desc end
		end
	end
	return map
end

function M.lookup(map, it)
	return map[U.hex8(it.TitleId) .. ":" .. U.hex8(it.MediaId)] or map[U.hex8(it.TitleId)]
end

-- Create a template listing the games that need a description (only if the
-- file does not exist yet). Returns true if a file was written.
function M.template(items)
	if #items == 0 or FS.exists(M.path()) then return false end
	local lines = {
		"# Library Fixer: descriptions for games without one.",
		"# Write the text after the TAB, save as UTF-8, run \"Fix problems\" again.",
		"# Format: TITLEID:MEDIAID<TAB>text   (\\n = new line)",
		"",
	}
	for _, it in ipairs(items) do
		table.insert(lines, "# " .. it.Name)
		table.insert(lines, U.hex8(it.TitleId) .. ":" .. U.hex8(it.MediaId) .. "\t")
	end
	return FS.write(M.path(), table.concat(lines, "\r\n") .. "\r\n")
end

return M
