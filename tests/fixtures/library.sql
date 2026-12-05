-- Synthetic library for tests. Executed on content.db with settings.db
-- attached as "settings". IDs mirror real-world cases, no personal data.
-- TitleId/MediaId are stored as signed 32-bit integers, like Aurora does.

INSERT INTO settings.SystemSettings (Name, Value) VALUES ('LanguagePack', 'EN-US.xzp');
INSERT INTO settings.ScanPaths (Path, DeviceId, Depth, OptionsFlag) VALUES ('\Content\0000000000000000', '4D4F434B53455249414C', 3, 1);

-- Id, Directory, Executable, TitleId, MediaId, BaseVersion, DiscNum, DiscsInSet, TitleName, Description, Publisher, Developer, ContentGroup
INSERT INTO ContentItems (Id, Directory, Executable, TitleId, MediaId, BaseVersion, DiscNum, DiscsInSet, TitleName, Description, Publisher, Developer, ContentGroup, ScanPathId) VALUES
 (101, '\content\0000000000000000\alpha\41410001\00007000', 'AAAA', 0x41410001, 0x11111111, 0, 1, 1, 'Alpha Game', 'Alpha Game is a long enough description of a perfectly fine game entry.', 'Alpha Pub', 'Alpha Dev', 1, 3),
 (102, '\content\0000000000000000\racing sim 2', 'default.xex', 0x41410002, 0x22222222, 0, 1, 1, 'Racing Sim 2', 'Microsoft Game Studios', 'Microsoft Game Studios', 'Turn 10', 1, 3),
 (103, '\Content\0000000000000000\Prince', 'default.xex', 0x41410004, 0x44444444, 0, 1, 1, 'Prince', '', 'Ubisoft', 'Ubisoft Montreal', 1, 3),
 (104, '\content\0000000000000000\short\41410005\00007000', 'BBBB', 0x41410005, 0x55555555, 0, 1, 1, 'Short Desc Game', 'Fun.', 'Pub', 'Dev', 1, 3),
 (110, '\content\0000000000000000\mass effect 2\454108ce\00007000', 'CCC1', 0x454108CE, 0x0A064D08, 0, 1, 2, 'Mass Effect 2', 'В разных уголках галактики внезапно пустеют человеческие колонии.', 'EA', 'BioWare', 1, 3),
 (111, '\content\0000000000000000\mass effect 2\454108ce\00007000', 'CCC2', 0x454108CE, 0x592BA3B4, 0, 2, 2, 'Mass Effect 2', 'В разных уголках галактики внезапно пустеют человеческие колонии.', 'EA', 'BioWare', 1, 3),
 (112, '\content\0000000000000000\max payne 3\5454086b\00007000', 'DDD1', 0x5454086B, 0x1DFE6863, 0, 1, 2, 'Max Payne 3', 'Версия Games on Demand поддерживает английский и русский языки.', 'Rockstar', 'Rockstar Studios', 1, 3),
 (113, '\content\0000000000000000\max payne 3\5454086b\00007000', 'DDD2', 0x5454086B, 0x1FE2BB66, 0, 2, 2, 'Max Payne 3 (Диск 2)', 'Версия Games on Demand поддерживает английский и русский языки.', 'Rockstar', 'Rockstar Studios', 1, 3),
 (120, '\content\0000000000000000\red dead redemption\5454082b\00007000', 'EEE1', 0x5454082B, 0x3EE87B76, 0, 1, 2, 'Red Dead Redemption', 'Версия Games on Demand поддерживает английский и русский языки.', 'Rockstar', 'Rockstar San Diego', 1, 3),
 (121, '\content\0000000000000000\red dead redemption\5454082b\00007000', 'EEE2', 0x5454082B, 0x26302E11, 0, 2, 2, 'Red Dead Redemption: Undead Nightmare', 'Версия Games on Demand поддерживает английский и русский языки.', 'Rockstar', 'Rockstar San Diego', 1, 3),
 (122, '\content\0000000000000000\grand theft auto v\545408a7\00007000', 'FFF2', 0x545408A7, 0x79E465C5, 0, 2, 2, 'Grand Theft Auto V', 'В огромном и солнечном Лос-Сантосе три совершенно разных преступника.', 'Rockstar', 'Rockstar North', 1, 3),
 (130, '\content\0000000000000000\gta iv\545407f2\00007000', 'GGG1', 0x545407F2, 0x4A53F9F6, 6, 1, 1, 'Grand Theft Auto IV', 'Версия Games on Demand поддерживает английский, французский, итальянский языки.', 'Rockstar', 'Rockstar North', 1, 3),
 (131, '\content\0000000000000000\gta eflc\545407f2\00007000', 'GGG2', 0x545407F2, 0x06759F9C, 10, 1, 1, 'Grand Theft Auto IV', 'Версия Games on Demand поддерживает английский, французский, итальянский языки.', 'Rockstar', 'Rockstar North', 1, 3),
 (141, '\content\0000000000000000\gamma\41410003\00007000', 'HHHH', 0x41410003, 0x33333333, 2, 1, 1, 'Gamma', 'Gamma has a description that is long enough to pass the length check.', 'Pub', 'Dev', 1, 3),
 (150, '\content\0000000000000000\arcade\58410001\000d0000', 'IIII', 0x58410001, 0x00000000, 0, 0, 0, 'Arcade Game', 'An arcade game with a description that is long enough for the check.', 'Pub', 'Dev', 2, 3),
 (151, '\content\0000000000000000\minecraft\584111f7\000d0000', 'JJJJ', 0x584111F7, 0xCA457F99 - 4294967296, 0, 0, 0, 'Minecraft: Xbox 360', 'Придумывайте и воплощайте! Описание достаточно длинное для проверки.', 'Microsoft', 'Mojang', 2, 3),
 (160, '\content\0000000000000000\homebrew', 'default.xex', 0xFFFE07D1 - 4294967296, 0, 0, 0, 0, 'Some Homebrew', '', '', '', 5, 3);

-- Title updates. Serial 4D4F434B53455249414C is a fake device id.
-- Id, DisplayName, FileName, LiveDeviceId, LivePath, TitleId, MediaId, BaseVersion, Version, Hash, BackupPath, FileSize
INSERT INTO TitleUpdates (Id, DisplayName, FileName, LiveDeviceId, LivePath, TitleId, MediaId, BaseVersion, Version, Hash, BackupPath, FileSize) VALUES
 (1,  'Alpha Game Title Update #3', 'tu00000003_00000000', '4D4F434B53455249414C', '\Content\0000000000000000\41410001\000B0000\', 0x41410001, 0x11111111, 3, 3, 'A1A1', 'Game:\Data\TitleUpdates\4D4F434B53455249414C\41410001\A1A1\tu00000003_00000000', 64),
 (63, 'Alpha Game Title Update (other region)', 'tu00000002_00000000', '4D4F434B53455249414C', '\Content\0000000000000000\41410001\000B0000\', 0x41410001, 0x99999999 - 4294967296, 2, 2, 'A2A2', 'Game:\Data\TitleUpdates\4D4F434B53455249414C\41410001\A2A2\tu00000002_00000000', 64),
 (50, 'Grand Theft Auto IV RUS Title Update #8', 'tu00000006_00000000', '4D4F434B53455249414C', '\Content\0000000000000000\545407F2\000B0000\', 0x545407F2, 0x4A53F9F6, 6, 8, 'B1B1', 'Game:\Data\TitleUpdates\4D4F434B53455249414C\545407F2\B1B1\tu00000006_00000000', '3.5 MB'),
 (51, 'Grand Theft Auto IV Title Update #8', 'tu0000000A_00000000', '4D4F434B53455249414C', '\Content\0000000000000000\545407F2\000B0000\', 0x545407F2, 0x06759F9C, 10, 8, 'B2B2', 'Game:\Data\TitleUpdates\4D4F434B53455249414C\545407F2\B2B2\tu0000000A_00000000', 96),
 (60, 'Not Installed Game Title Update', 'TU_1AAAAAA_0000004000000.0000000000081', '4D4F434B53455249414C', '\Cache\', 0x4E4E0001, 0x77777777, 1, 1, 'C1C1', 'Game:\Data\TitleUpdates\4D4F434B53455249414C\4E4E0001\C1C1\TU_1AAAAAA_0000004000000.0000000000081', 32),
 (61, 'Gamma Title Update #1', 'tu00000001_00000000', '4D4F434B53455249414C', '\Content\0000000000000000\41410003\000B0000\', 0x41410003, 0x33333333, 1, 1, 'D1D1', 'Game:\Data\TitleUpdates\4D4F434B53455249414C\41410003\D1D1\tu00000001_00000000', 32),
 (62, 'Gamma Title Update #2', 'tu00000002_00000000', '4D4F434B53455249414C', '\Content\0000000000000000\41410003\000B0000\', 0x41410003, 0x33333333, 2, 2, 'D2D2', 'Game:\Data\TitleUpdates\4D4F434B53455249414C\41410003\D2D2\tu00000002_00000000', 32),
 (64, 'Minecraft TU', 'tu00000009_00000000', '4D4F434B53455249414C', '\Content\0000000000000000\584111F7\000B0000\', 0x584111F7, 0xCA457F99 - 4294967296, 9, 81, 'E1E1', 'Game:\Data\TitleUpdates\4D4F434B53455249414C\584111F7\E1E1\tu00000009_00000000', 32),
 (65, 'Prince Title Update #1', 'tu00000001_00000000', '4D4F434B53455249414C', '\Content\0000000000000000\41410004\000B0000\', 0x41410004, 0x44444444, 1, 1, 'F1F1', 'Game:\Data\TitleUpdates\4D4F434B53455249414C\41410004\F1F1\tu00000001_00000000', 32),
 (66, 'Short Desc Game TU RUS R.G.Mechanics', 'tu00000001_00000000', '4D4F434B53455249414C', '\Content\0000000000000000\41410005\000B0000\', 0x41410005, 0x55555555, 1, 2, 'F2F2', 'Game:\Data\TitleUpdates\4D4F434B53455249414C\41410005\F2F2\tu00000001_00000000', 32);

INSERT INTO settings.ActiveTitleUpdates (Id, TitleUpdateId) VALUES (1, 1), (2, 63), (3, 51), (4, 60), (5, 64);

-- Disc 2 of Max Payne 3 is hidden only for "no profile"; the XUID comes from
-- another hidden item, so the profile list is ['', 'E000AAAABBBBCCCC'].
INSERT INTO settings.UserHidden (Id, ContentId, ProfileId) VALUES (1, 113, ''), (2, 999, 'E000AAAABBBBCCCC');
