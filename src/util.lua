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

function M.keys(t)
	local r = {}
	for k in pairs(t) do table.insert(r, k) end
	table.sort(r, function(a, b) return tostring(a) < tostring(b) end)
	return r
end

return M
