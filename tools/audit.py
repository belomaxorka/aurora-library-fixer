"""Read-only audit of an Aurora console over FTP.

  python tools/audit.py            # report -> .local/audit/report.txt (and stdout)

Checks: database integrity and orphan rows, every game's folder and
executable on disk, descriptions and covers, multi-disc entries, title
updates (cache copies, live files, active/inactive state, permanent installs,
conflicts, origin vs releases.txt), and the Library Fixer files on the console.
Uses tools/ftp.py (AURORA_HOST / AURORA_FTP_USER / AURORA_FTP_PASS).
Nothing on the console is changed.
"""
import os
import sqlite3
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ftp  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, ".local", "audit")
os.makedirs(OUT, exist_ok=True)
lines = []
counts = {"ok": 0, "warn": 0, "fail": 0}


def say(level, text):
    tag = {"ok": "  ok ", "warn": "WARN ", "fail": "FAIL ", "info": "     ", "head": ""}[level]
    if level in counts:
        counts[level] += 1
    line = (("\n== " + text + " ==") if level == "head" else tag + text)
    lines.append(line)
    print(line, flush=True)


def u32(n):
    return (n or 0) & 0xFFFFFFFF


f = ftp.connect()
_cache = {}


def listing(path):
    """{NAME_UPPER: (name, size, is_dir)} or None if the folder does not exist."""
    key = path.upper()
    if key in _cache:
        return _cache[key]
    try:
        f.cwd(path)
        raw = []
        f.retrlines("LIST", raw.append)
    except Exception:
        _cache[key] = None
        return None
    d = {}
    for l in raw:
        p = l.split(None, 8)
        if len(p) == 9:
            d[p[8].upper()] = (p[8], int(p[4]) % 2**32, l.startswith("d"))
    _cache[key] = d
    return d


def exists(path):
    path = path.rstrip("/")
    parent, name = path.rsplit("/", 1)
    d = listing(parent)
    return d is not None and name.upper() in d, (d or {}).get(name.upper())


def ftp_path(drive, win_path):
    return "/" + drive + win_path.replace("\\", "/")


# ---------------------------------------------------------------------------
say("head", "Databases")
for n in ("content.db", "settings.db"):
    ftp.get(f, "/Game/Data/Databases/" + n, os.path.join(OUT, n))
for n in ("debug.log", "debug.log.last"):
    try:
        ftp.get(f, "/Game/Data/Logs/" + n, os.path.join(OUT, n))
    except Exception:
        pass
db = sqlite3.connect(os.path.join(OUT, "content.db"))
db.execute("attach ? as s", (os.path.join(OUT, "settings.db"),))
for schema in ("main", "s"):
    r = db.execute(f"pragma {schema}.integrity_check").fetchone()[0]
    say("ok" if r == "ok" else "fail", f"integrity_check {'content.db' if schema == 'main' else 'settings.db'}: {r}")
    r = db.execute(f"pragma {schema}.foreign_key_check").fetchall()
    if r:
        say("warn", f"foreign_key_check {schema}: {r}")

ids = {r[0] for r in db.execute("select Id from ContentItems")}
tu_ids = {r[0] for r in db.execute("select Id from TitleUpdates")}
for table in ("UserHidden", "UserFavorites", "UserRecentGames", "TitleSettings"):
    try:
        orphans = [r[0] for r in db.execute(f"select ContentId from s.{table}") if r[0] not in ids]
    except sqlite3.Error:
        continue
    if orphans:
        say("warn", f"{table}: {len(orphans)} row(s) for content that no longer exists: {orphans[:10]}")
    else:
        say("ok", f"{table}: no orphan rows")
orph = [r[0] for r in db.execute("select TitleUpdateId from s.ActiveTitleUpdates") if r[0] not in tu_ids]
say("warn" if orph else "ok", f"ActiveTitleUpdates: {len(orph)} orphan row(s) {orph if orph else ''}")
dups = list(db.execute("select Directory, Executable, count(*) from ContentItems group by lower(Directory), lower(Executable) having count(*) > 1"))
say("warn" if dups else "ok", f"duplicate content rows: {len(dups)} {dups[:5] if dups else ''}")

# ---------------------------------------------------------------------------
say("head", "Games on disk")
scan = {r[0]: (r[1], r[2]) for r in db.execute("select Id, Path, DeviceId from s.ScanPaths")}
items = list(db.execute("""select Id, TitleName, Directory, Executable, printf('%08X', TitleId), printf('%08X', MediaId),
    DiscNum, DiscsInSet, ContentGroup, Description, Publisher, Developer, ScanPathId from ContentItems order by TitleName"""))
missing = 0
for (cid, name, d, exe, tid, mid, dn, ds, grp, desc, pub, dev, sp) in items:
    folder = ftp_path("Hdd1", d)
    lst = listing(folder)
    if lst is None:
        say("fail", f"{name}: folder missing {folder}")
        missing += 1
        continue
    e = lst.get(exe.upper())
    if not e:
        say("fail", f"{name}: executable missing {folder}/{exe}")
        missing += 1
        continue
    if not e[2] and exe.lower() != "default.xex" and "000d0000" in d.lower():
        # XBLA / arcade: a single STFS package file
        if e[1] < 0x10000:
            say("fail", f"{name}: package {exe} is only {e[1]} bytes")
            missing += 1
        else:
            say("ok", f"{name}: XBLA package {e[1] / 2**20:.0f} MiB")
    elif not e[2] and exe.lower() != "default.xex":
        # GOD: <hash> header + <hash>.data\Data####
        data = listing(folder + "/" + e[0] + ".data")
        if not data:
            say("fail", f"{name}: GOD data folder missing ({exe}.data)")
            missing += 1
            continue
        size = sum(v[1] for v in data.values())
        say("ok", f"{name}: GOD {len(data)} data file(s), {size / 2**30:.2f} GiB")
    else:
        say("ok", f"{name}: {exe} ({e[1]} bytes)")
say("info", f"{len(items)} games, {missing} with missing files")

# ---------------------------------------------------------------------------
say("head", "Descriptions and covers")
gd = listing("/Game/Data/GameData") or {}
for (cid, name, d, exe, tid, mid, dn, ds, grp, desc, pub, dev, sp) in items:
    if grp not in (1, 2):
        continue
    t = (desc or "").strip()
    if not t:
        say("warn", f"{name}: no description")
    elif t.lower() in ((pub or "").strip().lower(), (dev or "").strip().lower()) or len(t) < 40:
        say("warn", f"{name}: suspicious description: {t[:60]!r}")
    key = f"{tid}_{cid:08X}"
    files = listing("/Game/Data/GameData/" + key) if key.upper() in gd else None
    if not files or not any(k.startswith("GC") for k in files):
        say("warn", f"{name}: no cover ({key})")
say("info", "descriptions/covers checked")

# ---------------------------------------------------------------------------
say("head", "Multi-disc and hidden")
hidden = {}
for cid, prof in db.execute("select ContentId, ProfileId from s.UserHidden"):
    hidden.setdefault(cid, []).append(prof or "''")
for (cid, name, d, exe, tid, mid, dn, ds, grp, desc, pub, dev, sp) in items:
    if ds and ds > 1:
        say("info", f"{name}: disc {dn}/{ds}, MediaID {mid}, hidden for {hidden.get(cid, [])}")

# ---------------------------------------------------------------------------
say("head", "Title updates")
man_tus, man_games = {}, {}
mpath = os.path.join(ROOT, "dist", "LibraryFixer", "releases.txt")
if os.path.exists(mpath):
    for l in open(mpath, encoding="utf-8"):
        p = l.rstrip("\r\n").split("\t")
        if p[0] == "T" and len(p) > 2:
            man_tus[p[2].upper()] = p[4] if len(p) > 4 else "?"
        elif p[0] == "G" and len(p) > 2:
            man_games[p[1].upper()] = p[2]
active = {r[0] for r in db.execute("select TitleUpdateId from s.ActiveTitleUpdates")}
games_by_tid = {}
for it in items:
    games_by_tid.setdefault(it[4], []).append(it)
tus = list(db.execute("""select Id, DisplayName, FileName, LivePath, printf('%08X', TitleId), printf('%08X', MediaId),
    BaseVersion, upper(Hash), BackupPath from TitleUpdates order by TitleId"""))
per_tid_active = {}
for (i, name, fn, lp, tid, mid, base, h, bp) in tus:
    on = i in active
    if on:
        per_tid_active.setdefault(tid, []).append(name)
    ok_cache, _ = exists("/Game/" + bp.split(":\\", 1)[1].replace("\\", "/")) if ":\\" in bp else (False, None)
    live, _ = exists(ftp_path("Hdd1", lp) + fn)
    games = games_by_tid.get(tid)
    origin = "release" if h in man_tus else "?"
    state = f"{'ON ' if on else 'off'} live={'yes' if live else 'no '} cache={'yes' if ok_cache else 'NO '} origin={origin}"
    if not games:
        say("warn" if on else "info", f"{name} [{tid}]: game not installed; {state}")
    elif not ok_cache:
        say("warn", f"{name}: Aurora's cache copy is missing; {state}")
    elif not on and live:
        media_ok = any(g[5] == mid for g in games)
        say("warn" if media_ok else "info",
            f"{name}: disabled, file in the live folder, Aurora deletes it at the game's next start"
            + ("" if media_ok else " (it is for another disc version, so that is fine)") + f"; {state}")
    elif on and h not in man_tus and f"{tid}:{mid}" in man_games:
        say("warn", f"{name}: enabled, but not part of the release {man_games[tid + ':' + mid]}; {state}")
    else:
        say("ok", f"{name}: {state}")
for tid, names in per_tid_active.items():
    if len(names) > 1:
        say("warn", f"{tid}: {len(names)} updates enabled at once: {names}")

# permanent TU files (not managed by Aurora)
managed = {(t[4], t[2].upper()) for t in tus}
for tid in sorted(games_by_tid):
    lst = listing(f"/Hdd1/Content/0000000000000000/{tid}/000B0000") or {}
    for k, (n, size, isdir) in lst.items():
        if not isdir and (tid, k) not in managed:
            say("info", f"{games_by_tid[tid][0][1]}: {n} ({size} bytes) installed permanently (not in Aurora's list)")

# ---------------------------------------------------------------------------
say("head", "Library Fixer on the console")
lf = listing("/Game/User/Scripts/Utility/LibraryFixer") or {}
local_main = os.path.join(ROOT, "dist", "LibraryFixer", "Main.lua")
if "MAIN.LUA" in lf:
    same = os.path.exists(local_main) and os.path.getsize(local_main) == lf["MAIN.LUA"][1]
    say("ok" if same else "warn", f"Main.lua {lf['MAIN.LUA'][1]} bytes ({'same as' if same else 'differs from'} local build)")
else:
    say("warn", "Library Fixer is not installed")
for k in ("RELEASES.TXT", "TU_ORIGIN.TXT", "TU_ALLOW.TXT", "DESCRIPTIONS.TXT", "REPORT.TXT"):
    say("info", f"{k.lower()}: {'present' if k in lf else 'absent'}")
undo = listing("/Game/User/Scripts/Utility/LibraryFixer/Undo") or {}
say("info", f"undo logs: {sorted(v[0] for v in undo.values())}")

f.quit()
say("head", "Summary")
say("info", f"ok: {counts['ok']}   warnings: {counts['warn']}   failures: {counts['fail']}")
with open(os.path.join(OUT, "report.txt"), "w", encoding="utf-8") as fh:
    fh.write("\n".join(lines) + "\n")
