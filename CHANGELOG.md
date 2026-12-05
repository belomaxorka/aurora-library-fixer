# Changelog

## [0.1.0] - 2026-12-06

First release. Tested on Aurora 0.7b (Lua 5.3) with Dash Launch 3.21; the code also runs on Lua 5.1.

### Library report
- Problems first, each with the suggested fix, then the details. Shown on screen (paged to fit Aurora's message box) and saved to `report.txt`.
- Descriptions: empty, too short, or just the publisher's name.
- Covers: games without cover art.
- Multi-disc games: duplicate entries; separate content (RDR: Undead Nightmare) and install+play sets (GTA V) are left alone.
- Games sharing a TitleID with the same name (GTA IV / Episodes from Liberty City).
- Title updates: disabled, enabled for a game that is not installed, base version mismatch, two updates for one disc, permanently installed TUs that Aurora does not list, files Aurora would delete at the next game start.

### Fixes (each confirmed, all written to an undo log)
- Rename and hide disc 2+, rename by MediaID.
- Mass Apply for games sharing a TitleID: both discs keep their own update; works again after Aurora's title update scan re-registers the files.
- Title update origin and protection for translated/fixed builds: only updates proven to come with the release are enabled (release manifest, unknown to XboxUnity, or found disabled in the game's own folder); updates downloaded through Aurora or of unconfirmed origin are blocked (`tu_allow.txt` unblocks a TitleID). Allowed updates can be enabled all at once.
- Review list for enabled updates without proof of origin.
- Remove leftover Aurora entries next to a permanent install.
- Remove updates for games that are not installed (files moved to `LibraryFixer\Removed`, undoable).
- Descriptions from `descriptions.txt` (written on a PC, any language) or the on-screen keyboard (Latin only: Aurora's keyboard drops the high byte of other characters).
- Undo a previous session.

### Covers
- XboxUnity downloader over plain HTTP with retries (2/5/15/30/60 s), size and image checks, and a retry queue.
- Apply downloaded covers with `Content.SetAsset(contentId, ...)`; pick any cover for any game.

### PC tools
- `tools/make_manifest.py` builds `releases.txt` (games and TU hashes per release) from game sources.
- `tools/audit.py` and `tools/tu_inventory.py` audit the console over FTP (read-only).
- `tools/deploy.py`, `tools/fetch_db.py` for development.

### Known limitations
- Aurora keeps one active update per TitleID; GTA IV + EFLC therefore use Mass Apply, and after a title update scan Mass Apply has to be run again (the report says so).
- Proof of origin without a manifest is lost if Aurora deletes a disabled update before Library Fixer has seen it: run Library Fixer once after installing games, before starting them.
- Descriptions cannot be downloaded (no source exists anymore).
