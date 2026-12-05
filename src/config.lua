-- config.lua: tunables and known names. Edit freely.
local C = {}

-- Descriptions shorter than this (in characters) are reported.
C.minDescriptionLength = 40

-- Names for games that share one TitleID but are different discs/games.
-- Key: "TITLEID:MEDIAID" (8 hex digits each). MediaIDs differ between
-- regions/editions, so unknown ones are asked for with the on-screen keyboard.
C.knownNames = {
	["545407F2:4A53F9F6"] = "Grand Theft Auto IV",
	["545407F2:06759F9C"] = "GTA: Episodes from Liberty City",
}

-- Content groups that are checked for descriptions/covers.
-- 1 = Xbox 360 games, 2 = Xbox Live Arcade. Others (homebrew, emulators,
-- Xbox classic) usually have no metadata on XboxUnity.
C.metadataGroups = { [1] = true, [2] = true }

-- XboxUnity downloader.
C.unity = {
	coversUrl = "http://xboxunity.net/api/covers/%s",
	tuInfoUrl = "https://xboxunity.net/Resources/Lib/TitleUpdateInfo.php?titleid=%s",
	attempts = 5,
	delays = { 2, 5, 15, 30, 60 }, -- seconds before attempt 2, 3, 4, 5...
	downloadDir = "Covers\\",       -- relative to the script folder
	queueFile = "unity_queue.txt",
	-- "setasset": apply downloaded covers with Content.SetAsset (asks first).
	-- "none": only download covers into the script folder.
	applyMode = "setasset",
}

-- Aurora's GameData folder (covers, backgrounds, screenshots).
C.gameDataDir = "Game:\\Data\\GameData\\"

-- Drives whose Content\0000000000000000 holds games and title updates.
C.contentDrives = { "Hdd1:" }

return C
