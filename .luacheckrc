std = "lua51"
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
