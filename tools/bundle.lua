-- tools/bundle.lua: build dist/LibraryFixer/Main.lua from src/.
-- Usage: lua tools/bundle.lua [version] [outdir]
-- Modules are embedded as functions that receive a private `require`, so the
-- script does not depend on how Aurora resolves require() paths.

local version = arg[1] or "dev"
local outdir = arg[2] or "dist/LibraryFixer"
local loadstring = loadstring or load -- luacheck: ignore

local MODULES = { "json", "util", "i18n", "config", "db", "fs", "undo", "descfile", "origin", "checks", "actions", "unity", "app" }

local function read(path)
	local f = assert(io.open(path, "rb"))
	local s = f:read("*a")
	f:close()
	s = string.gsub(s, "\r\n", "\n")
	return s
end

local out = {}
local header = string.gsub(read("src/header.lua"), "@VERSION@", version)
table.insert(out, header)
table.insert(out, [[
local __mods, __cache = {}, {}
local __sysrequire = require
local function __require(name)
	local v = __cache[name]
	if v ~= nil then return v end
	local f = __mods[name]
	if not f then return __sysrequire(name) end
	v = f(__require)
	if v == nil then v = true end
	__cache[name] = v
	return v
end
]])

for _, m in ipairs(MODULES) do
	local code = read("src/" .. m .. ".lua")
	-- make sure the module compiles on its own
	assert(loadstring(code, "@src/" .. m .. ".lua"))
	table.insert(out, "__mods[\"" .. m .. "\"] = function(require)\n" .. code .. "\nend\n")
end

table.insert(out, [[
LIBRARY_FIXER_VERSION = "]] .. version .. [["

function main()
	__require("app").main(LIBRARY_FIXER_VERSION)
end
]])

local text = table.concat(out, "\n")
assert(loadstring(text, "@Main.lua"))

local sep = package.config:sub(1, 1)
if sep == "\\" then
	os.execute('if not exist "' .. outdir:gsub("/", "\\") .. '" mkdir "' .. outdir:gsub("/", "\\") .. '"')
else
	os.execute('mkdir -p "' .. outdir .. '"')
end
local f = assert(io.open(outdir .. "/Main.lua", "wb"))
f:write(text)
f:close()
print("wrote " .. outdir .. "/Main.lua (" .. #text .. " bytes, version " .. version .. ")")
