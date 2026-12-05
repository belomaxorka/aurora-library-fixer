-- "min" = only what exists in every Lua version, so 5.1-only globals such as
-- unpack/loadstring are flagged (Aurora 0.7b runs Lua 5.3).
std = "min"
max_line_length = false
unused_args = false

-- Aurora's script API and script header globals
globals = {
	"scriptTitle", "scriptAuthor", "scriptVersion", "scriptDescription", "scriptIcon", "scriptPermissions",
	"main", "LIBRARY_FIXER_VERSION",
	-- the test emulator installs these
	"Sql", "Content", "FileSystem", "Aurora", "Script", "Http", "Thread", "Profile", "Kernel", "Settings",
}

files["src/json.lua"] = { ignore = { "211", "212", "213", "311", "421", "431", "542" } }
files["tests"] = { std = "+lua51" }
