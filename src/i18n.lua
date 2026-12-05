-- i18n.lua: English / Russian UI strings. The language follows Aurora's
-- language pack (SystemSettings.LanguagePack, e.g. "RU-RU.xzp").
local M = {}

M.lang = "en"

local S = {}

S.en = {
	app = "Library Fixer",
	menu_title = "Library Fixer %s",
	menu_report = "Library report",
	menu_fix = "Fix problems (%d)",
	menu_fix_plain = "Fix problems",
	menu_fix_none = "Fix problems (nothing to fix)",
	menu_covers = "Download missing covers (XboxUnity)",
	menu_covers_queue = "Retry failed cover downloads (%d)",
	menu_undo = "Undo a previous session",
	menu_settings_info = "About",
	menu_exit = "Exit",
	scanning = "Scanning library...",
	report_saved = "Report saved to:\n%s",
	report_summary = "Games: %d   Problems: %d   Fixable: %d",
	report_empty = "No problems found. Your library looks clean!",
	page = "Page %d of %d",
	btn_next = "Next",
	btn_close = "Close",
	btn_apply = "Apply",
	btn_skip = "Skip",
	btn_apply_all = "Apply all",
	btn_cancel = "Cancel",
	btn_yes = "Yes",
	btn_no = "No",
	btn_ok = "OK",
	fix_pick = "Choose a fix",
	fix_apply_all = "Apply all %d fixes (each one is confirmed)",
	fix_before_after = "%s\n\nBefore: %s\nAfter:  %s",
	fix_confirm_title = "Confirm (%d of %d)",
	fix_done = "Applied: %d   Skipped: %d   Failed: %d",
	fix_failed = "Failed: %s",
	restart_prompt = "Title update settings changed. Aurora must be restarted for them to take effect.\nRestart Aurora now?",
	refresh_note = "The game list will refresh when you leave the script.",
	undo_none = "No undo logs found.",
	undo_pick = "Choose a session to undo",
	undo_confirm = "Undo %d change(s) from %s?",
	undo_done = "Undone: %d   Failed: %d",
	-- checks
	sec_desc = "Descriptions",
	sec_cover = "Covers",
	sec_disc = "Multi-disc games",
	sec_shared = "Games sharing a TitleID",
	sec_tu = "Title updates",
	desc_empty = "no description",
	desc_short = "description is too short (%d chars): \"%s\"",
	desc_is_publisher = "description is just the publisher/developer: \"%s\"",
	cover_missing = "no cover art",
	disc_only_n = "only disc %d of %d is installed (normal for install+play disc sets)",
	disc_other_content = "disc %d is separate content (\"%s\"), leaving it alone",
	disc_needs_label = "disc %d has the same name as disc 1",
	disc_not_hidden = "disc %d is shown in the list (start the game from disc 1)",
	shared_same_name = "%d entries named \"%s\" share TitleID %s",
	shared_ok = "TitleID %s is shared by: %s",
	shared_tu = "TitleID %s: %d title updates for different discs, but Aurora keeps only one active per TitleID",
	tu_inactive = "title update available but not enabled: %s",
	tu_orphan = "enabled title update for a game that is not installed: %s",
	tu_wrong_media = "enabled title update is for another disc version (MediaID %s): %s",
	tu_multi_active = "%d title updates enabled for one TitleID",
	tu_note_official = "This is an official title update. If your copy of the game is a repack with a translation or fixes, an official update can undo them or make the game crash. Enable it only if you know the build is unmodified.",
	tu_note_custom = "CAUTION: the game is installed as a folder with default.xex, which usually means an extracted or repacked build (translation, fixes). An official title update patches default.xex and may not work with a modified one: crashes, lost translation. Not recommended unless the repacker says the update is compatible.",
	tu_note_community = "This title update was made by a translator/repacker (see its name) for a specific build. It is fine for the build it came with.",
	custom_build = "custom build?",
	fix_optional = "Title updates you can enable (%d)",
	fix_optional_pick = "Enable a title update (one game at a time)",
	fix_optional_none = "There are no disabled title updates.",
	tu_wrong_base = "%s is for base version %d, but %s is base version %d (it will not load)",
	shared_tu_clash = "TitleID %s: the title updates of both discs use the same file name, Mass Apply is not possible",
	tu_no_backup = "title update file missing from Aurora cache: %s",
	-- fixes
	fx_label = "Rename disc %d",
	fx_hide = "Hide disc %d from the game list",
	fx_rename = "Rename by MediaID",
	fx_rename_prompt = "Enter a name for MediaID %s",
	fx_desc = "Write a description",
	fx_desc_prompt = "Description for %s",
	fx_enable_tu = "Enable title update",
	fx_disable_tu = "Disable title update",
	fx_mass_apply = "Install both title updates permanently (Mass Apply)",
	fx_mass_apply_info = "Copies each title update into the game's update folder and removes it from Aurora's title update manager. The console then picks the right update for each disc by itself.",
	fx_cover = "Download cover",
	shown = "shown",
	hidden = "hidden (%d profile(s))",
	not_active = "not enabled",
	active = "enabled",
	managed = "managed by Aurora",
	installed = "installed in %s",
	-- unity
	unity_title = "XboxUnity",
	unity_no_net = "No internet connection.",
	unity_listing = "Looking up covers: %s",
	unity_downloading = "Downloading cover: %s",
	unity_retry = "%s: attempt %d of %d failed (%s), retrying in %d s",
	unity_done = "Downloaded: %d   Not found on XboxUnity: %d   Failed (queued for retry): %d",
	unity_none_missing = "Every game already has a cover.",
	unity_apply = "Cover for %s downloaded.\nApply it now?",
	unity_saved_only = "Covers were saved to:\n%s",
	about = "Library Fixer %s\n\nChecks your Aurora library and fixes common problems: missing descriptions and covers, duplicate multi-disc entries, games sharing a TitleID (GTA IV / Episodes from Liberty City), title updates that are not enabled.\n\nEvery change is confirmed and written to an undo log.\n\nhttps://github.com/belomaxorka/aurora-library-fixer",
}

S.ru = {
	app = "Library Fixer",
	menu_title = "Library Fixer %s",
	menu_report = "Отчёт о библиотеке",
	menu_fix = "Исправить проблемы (%d)",
	menu_fix_plain = "Исправить проблемы",
	menu_fix_none = "Исправить проблемы (нечего исправлять)",
	menu_covers = "Скачать недостающие обложки (XboxUnity)",
	menu_covers_queue = "Докачать обложки, которые не скачались (%d)",
	menu_undo = "Откатить прошлый сеанс",
	menu_settings_info = "О программе",
	menu_exit = "Выход",
	scanning = "Проверка библиотеки...",
	report_saved = "Отчёт сохранён:\n%s",
	report_summary = "Игр: %d   Проблем: %d   Можно исправить: %d",
	report_empty = "Проблем не найдено. Библиотека в порядке!",
	page = "Страница %d из %d",
	btn_next = "Далее",
	btn_close = "Закрыть",
	btn_apply = "Применить",
	btn_skip = "Пропустить",
	btn_apply_all = "Применить все",
	btn_cancel = "Отмена",
	btn_yes = "Да",
	btn_no = "Нет",
	btn_ok = "OK",
	fix_pick = "Выберите исправление",
	fix_apply_all = "Все исправления: %d (каждое с подтверждением)",
	fix_before_after = "%s\n\nБыло:   %s\nСтанет: %s",
	fix_confirm_title = "Подтверждение (%d из %d)",
	fix_done = "Применено: %d   Пропущено: %d   Ошибок: %d",
	fix_failed = "Ошибка: %s",
	restart_prompt = "Изменены настройки обновлений. Чтобы они вступили в силу, Аврору нужно перезапустить.\nПерезапустить сейчас?",
	refresh_note = "Список игр обновится после выхода из скрипта.",
	undo_none = "Журналов отката нет.",
	undo_pick = "Выберите сеанс для отката",
	undo_confirm = "Откатить изменений: %d (сеанс %s)?",
	undo_done = "Откачено: %d   Ошибок: %d",
	sec_desc = "Описания",
	sec_cover = "Обложки",
	sec_disc = "Многодисковые игры",
	sec_shared = "Игры с общим TitleID",
	sec_tu = "Обновления (TU)",
	desc_empty = "нет описания",
	desc_short = "слишком короткое описание (%d симв.): «%s»",
	desc_is_publisher = "вместо описания имя издателя/разработчика: «%s»",
	cover_missing = "нет обложки",
	disc_only_n = "установлен только диск %d из %d (нормально для игр с установочным диском)",
	disc_other_content = "диск %d — отдельная игра («%s»), не трогаем",
	disc_needs_label = "диск %d называется так же, как диск 1",
	disc_not_hidden = "диск %d виден в списке (игру запускают с диска 1)",
	shared_same_name = "%d записи «%s» с общим TitleID %s",
	shared_ok = "TitleID %s общий у: %s",
	shared_tu = "TitleID %s: %d обновления для разных дисков, а Аврора держит активным только одно на TitleID",
	tu_inactive = "есть обновление, но оно выключено: %s",
	tu_orphan = "включено обновление для неустановленной игры: %s",
	tu_wrong_media = "включено обновление для другой версии диска (MediaID %s): %s",
	tu_multi_active = "для одного TitleID включено обновлений: %d",
	tu_note_official = "Это официальное обновление. Если ваша копия игры — сборка с переводом или фиксами, официальное обновление может их отменить или вызвать вылет. Включайте, только если уверены, что сборка не изменена.",
	tu_note_custom = "ОСТОРОЖНО: игра установлена папкой с default.xex, обычно это распакованная или собранная репакером версия (перевод, фиксы). Официальное обновление патчит default.xex и может не работать с изменённым: вылеты, пропажа перевода. Не рекомендуется, если сборщик не пишет, что обновление совместимо.",
	tu_note_community = "Это обновление от переводчика/сборщика (видно по названию), сделанное под конкретную сборку. Для той сборки, с которой оно шло, подходит.",
	custom_build = "сборка?",
	fix_optional = "Обновления, которые можно включить (%d)",
	fix_optional_pick = "Включить обновление (по одной игре)",
	fix_optional_none = "Выключенных обновлений нет.",
	tu_wrong_base = "%s сделано для базовой версии %d, а у %s базовая версия %d (не загрузится)",
	shared_tu_clash = "TitleID %s: у обновлений обоих дисков одинаковое имя файла, Mass Apply невозможен",
	tu_no_backup = "файла обновления нет в кэше Авроры: %s",
	fx_label = "Подписать диск %d",
	fx_hide = "Скрыть диск %d из списка игр",
	fx_rename = "Переименовать по MediaID",
	fx_rename_prompt = "Введите название для MediaID %s",
	fx_desc = "Вписать описание",
	fx_desc_prompt = "Описание для %s",
	fx_enable_tu = "Включить обновление",
	fx_disable_tu = "Выключить обновление",
	fx_mass_apply = "Установить оба обновления насовсем (Mass Apply)",
	fx_mass_apply_info = "Каждое обновление копируется в папку обновлений игры и убирается из менеджера обновлений Авроры. Консоль сама подхватывает нужное обновление для каждого диска.",
	fx_cover = "Скачать обложку",
	shown = "виден",
	hidden = "скрыт (профилей: %d)",
	not_active = "не включено",
	active = "включено",
	managed = "под управлением Авроры",
	installed = "установлено в %s",
	unity_title = "XboxUnity",
	unity_no_net = "Нет подключения к интернету.",
	unity_listing = "Поиск обложек: %s",
	unity_downloading = "Загрузка обложки: %s",
	unity_retry = "%s: попытка %d из %d не удалась (%s), повтор через %d с",
	unity_done = "Скачано: %d   Нет на XboxUnity: %d   Не удалось (в очереди на повтор): %d",
	unity_none_missing = "Обложки есть у всех игр.",
	unity_apply = "Обложка для %s скачана.\nПрименить сейчас?",
	unity_saved_only = "Обложки сохранены в:\n%s",
	about = "Library Fixer %s\n\nПроверяет библиотеку Авроры и исправляет частые проблемы: нет описания или обложки, дубли многодисковых игр, игры с общим TitleID (GTA IV / Episodes from Liberty City), невключённые обновления.\n\nКаждое изменение подтверждается и записывается в журнал отката.\n\nhttps://github.com/belomaxorka/aurora-library-fixer",
}

M.strings = S

function M.set(lang)
	if S[lang] then M.lang = lang end
end

function M.disc_label(n)
	if M.lang == "ru" then return " (Диск " .. n .. ")" end
	return " (Disc " .. n .. ")"
end

-- L("key", args...) -> formatted string in the current language.
function M.L(key, ...)
	local s = S[M.lang][key] or S.en[key] or key
	if select("#", ...) > 0 then
		return string.format(s, ...)
	end
	return s
end

-- Pick the language from Aurora's language pack setting.
function M.detect(db)
	local pack = db.systemSetting("LanguagePack") or ""
	if string.find(string.upper(pack), "^RU") then
		M.set("ru")
	else
		M.set("en")
	end
	return M.lang
end

return M
