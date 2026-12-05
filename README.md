# Library Fixer for Aurora

[![CI](https://github.com/belomaxorka/aurora-library-fixer/actions/workflows/ci.yml/badge.svg)](https://github.com/belomaxorka/aurora-library-fixer/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/belomaxorka/aurora-library-fixer?include_prereleases)](https://github.com/belomaxorka/aurora-library-fixer/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

**English** | [Русский](README.ru.md)

A utility script for the [Aurora](https://phoenix.xboxunity.net/) dashboard (Xbox 360 RGH/JTAG). It checks your game library and fixes common problems for you. It shows every change before making it and can undo it afterwards.

## What it does

**Library report.** Shown on screen and saved to `report.txt`. It lists:

- games with no description, a very short one, or one that is just the publisher's name;
- games without cover art;
- multi-disc games that show up twice in the list (*Mass Effect 2*, *Max Payne 3*...);
- different games that share one TitleID and get the same name (*GTA IV* and *Episodes from Liberty City*);
- title updates that are not enabled, are enabled for a game that isn't installed, or are for another disc version.

**Fixes.** Each fix is shown as *before → after* and applied only after you confirm it:

| Fix | What happens |
|---|---|
| Rename disc 2 | `Max Payne 3` → `Max Payne 3 (Disc 2)` |
| Hide disc 2 | Hidden for every profile. You start the game from disc 1, and disc swapping works as usual. |
| Rename by MediaID | `Grand Theft Auto IV` (second entry) → `GTA: Episodes from Liberty City` |
| Enable title update | Only TUs proven to come with the game's release, all at once. Others are blocked (see the [FAQ](#faq)). |
| Disable title update | Disables TUs for games that aren't installed or for another disc version. |
| Mass Apply for shared TitleIDs | Installs the TU of each disc permanently (see the [FAQ](#faq)). |
| Write a description | From `descriptions.txt` (written on a PC, any language) or with the on-screen keyboard (Latin only). |
| Change a game's cover | Pick any cover from XboxUnity. |

**Cover downloader with retries.** Downloads missing covers from XboxUnity:

- up to 5 attempts, waiting 2 → 5 → 15 → 30 → 60 s between them;
- every file is checked for the correct size and an image signature;
- downloads that fail go into a retry queue, available from the menu next time.

**Undo.** Every change is written to `Undo\<date>.log` before it is made. *Undo a previous session* rolls the whole session back.

## Installation

1. Download `LibraryFixer-x.y.z.zip` from [Releases](https://github.com/belomaxorka/aurora-library-fixer/releases).
2. Copy the `LibraryFixer` folder into Aurora's utility scripts folder:
   ```
   <Aurora folder>\User\Scripts\Utility\LibraryFixer\Main.lua
   <Aurora folder>\User\Scripts\Utility\LibraryFixer\icon.png
   ```
   - Over FTP (Aurora's FTP server, while Aurora is running): `/Game/User/Scripts/Utility/LibraryFixer/`
   - With a USB stick or a file manager: usually `Hdd1:\Aurora\User\Scripts\Utility\LibraryFixer\`
3. In Aurora open **Utilities** (the Back button menu → *Utilities*) and run **Library Fixer**.

> [!TIP]
> Before your first fix, back up `<Aurora folder>\Data\Databases\` (`content.db`, `settings.db`). The script has its own undo, but a backup costs nothing.

## Usage

The main menu has these entries:

- **Library report**. Only reads, never changes anything. Start here. Problems are listed first, each with its fix.
- **Fix problems**. Pick one fix or *Apply all*. Every fix still asks *Apply / Skip / Cancel*. Sub-lists:
  - *Disabled title updates*: enable all allowed ones at once; blocked ones explain why.
  - *Enabled without proof of origin*: review and disable, one by one or all at once.
  - *Updates for games that are not installed*: remove them (moved to `LibraryFixer\Removed`, undoable).
- **Download missing covers (XboxUnity)**.
- **Retry failed cover downloads**. Shown only when something failed earlier.
- **Change a game's cover (XboxUnity)**.
- **Undo a previous session**.

If title update settings changed, the script offers to restart Aurora when you exit. The game list refreshes by itself.

> [!TIP]
> After installing new games, run a library scan and a title update scan in Aurora, then open Library Fixer **before starting the new games**. Aurora deletes the files of disabled updates when a game starts. If Library Fixer has seen an update first, it remembers that the update came with the game.

The interface follows Aurora's language: Russian with the RU language pack, English otherwise.

## FAQ

<details>
<summary><b>Is it safe? What exactly does it change?</b></summary>

The script only changes Aurora's own database: titles, descriptions, hidden items and active title updates. It does this through Aurora's scripting API, never by editing the files directly. The only files it touches are title update files during Mass Apply. Mass Apply copies them and never deletes or overwrites anything it hasn't verified. Every change goes to an undo log first.
</details>

<details>
<summary><b>Why does Aurora keep disabling the TU for GTA IV or EFLC?</b></summary>

*GTA IV* and *Episodes from Liberty City* use the same TitleID (`545407F2`), but each disc has its own title update. Aurora allows only **one active title update per TitleID**. When the game starts, Aurora removes the files of inactive TUs from the game's update folder. So whenever you play one game, the other loses its update.

**Mass Apply** copies the newest TU of each disc into `Content\0000000000000000\545407F2\000B0000\`, checks it (size and CRC32), and removes it from Aurora's title update manager. Both files then stay in place, and the console loads the right one for the disc you start. You can roll it back with *Undo*.

Note that Aurora no longer manages these two TUs. If you install a newer TU for these games later, put it in place yourself or run Library Fixer again.
</details>

<details>
<summary><b>The second disc is hidden. How do I play it?</b></summary>

Start the game from disc 1. When the game asks for disc 2, Aurora or Dash Launch swaps discs (Dash Launch: `autoswap = true` in `launch.ini`). To show the disc again, undo the session in Library Fixer.
</details>

<details>
<summary><b>Why are Red Dead Redemption: Undead Nightmare and GTA V disc 2 left alone?</b></summary>

*Undead Nightmare* is disc 2 of RDR GOTY, but it is a separate game with its own name, so it is not a duplicate. For *GTA V*, usually only the play disc is installed. The script hides a disc only when disc 1 of the same game is installed and has the same name.
</details>

<details>
<summary><b>Why does Aurora's built-in cover download fail sometimes, and how is this different?</b></summary>

Some XboxUnity pages now redirect to HTTPS, which the console's old TLS stack often can't handle. The server also has occasional downtime. Library Fixer does three things differently:

- it uses XboxUnity's plain-HTTP API (`http://xboxunity.net/api/covers/<TitleID>` and `http://assets.xboxunity.net/...`);
- it retries with increasing delays and checks every file;
- it keeps a retry queue for downloads that failed.
</details>

<details>
<summary><b>How are covers applied?</b></summary>

With Aurora's `Content.SetAsset(contentId, imagePath, assetType)`. The script asks before applying each downloaded cover. Use *Change a game's cover* to pick any cover from XboxUnity for any game. To only download covers into `LibraryFixer\Covers\`, set `applyMode = "none"` in the `config` module of `Main.lua`.
</details>

<details>
<summary><b>Why can't I type a Russian description on the console?</b></summary>

Aurora's on-screen keyboard passes only the low byte of every character to scripts. Latin text survives, but Cyrillic turns into garbage (`тест` → `B5AB`). The report therefore creates `LibraryFixer\descriptions.txt`, listing the games that have no description. Fill it in on a PC (UTF-8, `TITLEID:MEDIAID<TAB>text`), copy it back, and run *Fix problems* again.
</details>

<details>
<summary><b>Why are title updates not enabled automatically?</b></summary>

A disabled title update is not an error: the game simply runs without it. Many games are repacks with a translation or fixes, and an official TU can undo them or crash the game. So Library Fixer only lets you enable a TU whose origin is proven:

| Origin | How it is proven | Can be enabled |
|---|---|---|
| **from the release** | its hash is in `releases.txt`, a manifest built from your game sources by `tools/make_manifest.py` | yes, all at once |
| **repacker's own** | XboxUnity does not know its hash, and Aurora downloads only from XboxUnity, so it came with the release | yes, all at once |
| **downloaded via Aurora** | Aurora's `debug.log` shows the download | blocked |
| **unknown** | none of the above | blocked |

Aurora stores the same hash as XboxUnity's `tuhash`: the STFS header hash at offset `0x32C` of the file.

To unblock a game, add its TitleID to `LibraryFixer\tu_allow.txt`, one per line. The script shows the TitleID when you select a blocked update.

The report also warns when an **enabled** TU is not part of the game's release: "the release shipped without updates" or "the release shipped a different update".

Do not use "the file sits next to the game" as proof. When Aurora starts a game, it copies the active TU into the same folder that repackers use, and it removes inactive ones.
</details>

<details>
<summary><b>Do I need the manifest (releases.txt)?</b></summary>

No, but it helps. Without it, repackers' own TUs are still recognised (via XboxUnity), and official TUs of unknown origin stay blocked. With it, official TUs that the repacker put into the release can be enabled too. To build it, run:

```sh
python tools/make_manifest.py E:\XBOX
```

It reads folders and `.zip`/`.7z`/`.rar` archives (7-Zip is required for archives). Copy `releases.txt` next to `Main.lua` on the console.
</details>

<details>
<summary><b>Which Aurora versions are supported?</b></summary>

It is developed and tested on Aurora 0.7b (its scripts run on Lua 5.3) with Dash Launch 3.21. The code also runs on Lua 5.1 for older builds. Please [open an issue](https://github.com/belomaxorka/aurora-library-fixer/issues) if it doesn't work for you.
</details>

## Development

```
src/            modules (bundled into one Main.lua)
probe/ApiProbe/ diagnostics script for the console
tests/          Aurora API emulator (Lua + sqlite3 CLI) and tests on a synthetic library
tools/          bundle.lua (build), make_manifest.py (release manifest), audit.py / tu_inventory.py (read-only console audit), deploy.py / fetch_db.py (FTP)
```

```sh
lua5.3 tests/run.lua                                  # tests (needs sqlite3 on PATH)
lua5.3 tools/bundle.lua 0.1.0 dist/LibraryFixer       # build
AURORA_HOST=192.168.1.50 python tools/deploy.py       # upload to the console
```

CI runs luacheck and the tests on every push. Pushing a `v*` tag builds the zip and publishes a GitHub release.

## License

[MIT](LICENSE). Bundles [rxi/json.lua](https://github.com/rxi/json.lua) (MIT).
