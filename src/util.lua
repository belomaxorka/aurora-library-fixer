-- util.lua: helpers that behave identically on the console (Lua 5.1, 32-bit
-- `long`) and on a PC. Nothing here touches Aurora APIs.
local M = {}

local TWO32 = 4294967296

-- Unsigned 32-bit value of a DWORD read from the database (Aurora stores
-- TitleId/MediaId as signed 32-bit integers, e.g. MediaId -900366439).
function M.u32(n)
	n = tonumber(n) or 0
	n = n % TWO32
	if n < 0 then n = n + TWO32 end
	return n
end

-- Signed 32-bit value, the way Aurora binds DWORDs into SQLite.
function M.i32(n)
	n = M.u32(n)
	if n >= 2147483648 then n = n - TWO32 end
	return n
end

-- 8 upper-case hex digits. string.format("%X") overflows for values >= 2^31
-- on platforms where `long` is 32-bit (Windows, Xbox 360), so do it by hand.
local HEX = "0123456789ABCDEF"
function M.hex8(n)
	n = M.u32(n)
	local s = ""
	for _ = 1, 8 do
		local d = n % 16
		s = string.sub(HEX, d + 1, d + 1) .. s
		n = (n - d) / 16
	end
	return s
end

function M.parsehex(s)
	return tonumber(s, 16)
end

-- SQL literals ------------------------------------------------------------
function M.sqlstr(s)
	if s == nil then return "NULL" end
	return "'" .. (string.gsub(tostring(s), "'", "''")) .. "'"
end

function M.sqlint(n)
	if n == nil then return "NULL" end
	return string.format("%.0f", M.i32(n))
end

-- Plain integer (not a DWORD): Id, Version, FileSize...
function M.sqlnum(n)
	if n == nil then return "NULL" end
	return string.format("%.0f", tonumber(n) or 0)
end

-- Strings -----------------------------------------------------------------
function M.trim(s)
	if s == nil then return "" end
	return (string.gsub(tostring(s), "^%s*(.-)%s*$", "%1"))
end

-- Number of UTF-8 characters (continuation bytes 0x80-0xBF are not counted).
function M.ulen(s)
	if s == nil then return 0 end
	local _, n = string.gsub(s, "[^\128-\191]", "")
	return n
end

-- Cut to at most `max` UTF-8 characters without breaking a character.
function M.ucut(s, max)
	s = s or ""
	if M.ulen(s) <= max then return s end
	local count, i = 0, 1
	while i <= #s do
		local c = string.byte(s, i)
		if c < 128 or c >= 192 then
			count = count + 1
			if count > max then break end
		end
		i = i + 1
	end
	return string.sub(s, 1, i - 1) .. "..."
end

function M.split(s, sep)
	local out = {}
	if s == nil or s == "" then return out end
	local start = 1
	while true do
		local a, b = string.find(s, sep, start, true)
		if not a then
			table.insert(out, string.sub(s, start))
			break
		end
		table.insert(out, string.sub(s, start, a - 1))
		start = b + 1
	end
	return out
end

function M.startswith(s, prefix)
	return string.sub(s, 1, #prefix) == prefix
end

-- Escaping for one-line log records (tab-separated).
function M.escape(s)
	s = tostring(s == nil and "" or s)
	s = string.gsub(s, "\\", "\\\\")
	s = string.gsub(s, "\t", "\\t")
	s = string.gsub(s, "\r", "\\r")
	s = string.gsub(s, "\n", "\\n")
	return s
end

function M.unescape(s)
	local map = { ["\\"] = "\\", t = "\t", r = "\r", n = "\n" }
	return (string.gsub(s, "\\(.)", function(c) return map[c] or c end))
end

-- Lower-case ASCII letters and Cyrillic А-Я/Ё (UTF-8), so that names typed
-- with different case still compare equal.
function M.lower(s)
	s = string.lower(s or "")
	-- А-П (D0 90-9F) -> а-п (D0 B0-BF); Р-Я (D0 A0-AF) -> р-я (D1 80-8F); Ё -> ё
	s = string.gsub(s, "\208([\144-\159])", function(c) return "\208" .. string.char(string.byte(c) + 32) end)
	s = string.gsub(s, "\208([\160-\175])", function(c) return "\209" .. string.char(string.byte(c) - 32) end)
	s = string.gsub(s, "\208\129", "\209\145")
	return s
end

-- Name used to decide whether two discs are "the same game":
-- lower-case, no ®/™/©, no "(Disc N)" / "(Диск N)" / "Disc N" suffix,
-- punctuation collapsed.
function M.basename(s)
	s = M.lower(s)
	s = string.gsub(s, "\194\174", "") -- ®
	s = string.gsub(s, "\226\132\162", "") -- ™
	s = string.gsub(s, "\194\169", "") -- ©
	s = string.gsub(s, "%(%s*disc%s*%d+%s*%)", "")
	s = string.gsub(s, "%(%s*\208\180\208\184\209\129\208\186%s*%d+%s*%)", "") -- (диск N)
	s = string.gsub(s, "%s+disc%s*%d+%s*$", "")
	s = string.gsub(s, "%s+\208\180\208\184\209\129\208\186%s*%d+%s*$", "")
	s = string.gsub(s, "[%p%s]+", " ")
	return M.trim(s)
end

-- Does the title already carry a disc label?
function M.hasDiscLabel(s)
	local l = M.lower(s)
	return string.find(l, "disc%s*%d") ~= nil
		or string.find(l, "\208\180\208\184\209\129\208\186%s*%d") ~= nil
end

-- Normalise a profile id / XUID to 16 upper-case hex digits ('' stays '').
function M.xuid(s)
	s = M.trim(s)
	if s == "" then return "" end
	s = string.gsub(s, "^0[xX]", "")
	return string.upper(s)
end

function M.copy(t)
	local r = {}
	for k, v in pairs(t) do r[k] = v end
	return r
end

-- Split a UTF-8 string into characters.
local function chars(s)
	local out = {}
	for ch in string.gmatch(s, "[\1-\127\194-\244][\128-\191]*") do table.insert(out, ch) end
	return out
end

-- Word-wrap text to lines of at most `width` characters (UTF-8 aware).
-- Existing line breaks are kept; words longer than a line are split.
function M.wrap(text, width)
	local lines = {}
	text = string.gsub(text or "", "\r\n", "\n")
	for para in string.gmatch(text .. "\n", "(.-)\n") do
		local line, len = "", 0
		if para == "" then table.insert(lines, "") end
		for word in string.gmatch(para, "%S+") do
			local wl = M.ulen(word)
			while wl > width do
				if len > 0 then table.insert(lines, line); line, len = "", 0 end
				local cs = chars(word)
				table.insert(lines, table.concat(cs, "", 1, width))
				word = table.concat(cs, "", width + 1)
				wl = wl - width
			end
			if len == 0 then
				line, len = word, wl
			elseif len + 1 + wl <= width then
				line, len = line .. " " .. word, len + 1 + wl
			else
				table.insert(lines, line)
				line, len = word, wl
			end
		end
		if len > 0 then table.insert(lines, line) end
	end
	while #lines > 0 and lines[#lines] == "" do table.remove(lines) end
	return lines
end

-- Wrap and cut into pages of `height` lines; returns a list of strings.
function M.paginate(text, width, height)
	local lines = M.wrap(text, width)
	local pages, cur = {}, {}
	for _, l in ipairs(lines) do
		if #cur == 0 and l == "" then
			-- no blank line at the top of a page
		else
			table.insert(cur, l)
			if #cur >= height then
				table.insert(pages, table.concat(cur, "\n"))
				cur = {}
			end
		end
	end
	if #cur > 0 then table.insert(pages, table.concat(cur, "\n")) end
	if #pages == 0 then pages[1] = "" end
	return pages
end

function M.keys(t)
	local r = {}
	for k in pairs(t) do table.insert(r, k) end
	table.sort(r, function(a, b) return tostring(a) < tostring(b) end)
	return r
end

return M
