"""Inventory of every title update on the console (read-only).

  python tools/tu_inventory.py      # -> .local/audit/tu_inventory.txt

For every TU file on the console (each game's Content\\0000000000000000\\<TitleID>\\000B0000
folder and Hdd1:\\Cache) and every TU in Aurora's database it reports:
  - which installed game and disc it belongs to (TitleID + MediaID + base version
    from the file's own STFS header), or "no such game installed" / "other disc version"
  - official (XboxUnity knows its hash) or not (a repacker's/translator's own TU)
  - in releases.txt (shipped with a release) or not
  - whether Aurora lists it, enabled or disabled, and whether the file is in place
Uses tools/ftp.py for the connection. Nothing on the console is changed.
"""
import json
import os
import sqlite3
import struct
import sys
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ftp  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, ".local", "audit")
os.makedirs(OUT, exist_ok=True)
lines = []


def say(s=""):
    lines.append(s)
    print(s, flush=True)


f = ftp.connect()


class _Enough(Exception):
    pass


def head(path, n=0x1000):
    """First n bytes of a remote file. Aurora's FTP does not support aborting a
    transfer cleanly, so the download is cut off and the session reopened."""
    global f
    buf = bytearray()

    def cb(chunk):
        buf.extend(chunk)
        if len(buf) >= n:
            raise _Enough()
    try:
        f.retrbinary("RETR " + path, cb, blocksize=0x1000)
    except _Enough:
        try:
            f.close()
        except Exception:
            pass
        f = ftp.connect()
    return bytes(buf[:n])


def stfs(b):
    if len(b) < 0x412 or b[:4] not in (b"LIVE", b"CON ", b"PIRS"):
        return None
    u32 = lambda o: struct.unpack(">I", b[o:o + 4])[0]
    return {
        "title": f"{u32(0x360):08X}", "media": f"{u32(0x354):08X}", "base": u32(0x35C),
        "type": f"{u32(0x344):08X}", "hash": b[0x32C:0x340].hex().upper(),
        "name": b[0x411:0x491].decode("utf-16-be", "ignore").split("\x00")[0],
    }


def listing(path):
    try:
        f.cwd(path)
        raw = []
        f.retrlines("LIST", raw.append)
    except Exception:
        return []
    out = []
    for l in raw:
        p = l.split(None, 8)
        if len(p) == 9:
            out.append((p[8], int(p[4]) % 2**32, l.startswith("d")))
    return out


# database --------------------------------------------------------------------
for n in ("content.db", "settings.db"):
    ftp.get(f, "/Game/Data/Databases/" + n, os.path.join(OUT, n))
db = sqlite3.connect(os.path.join(OUT, "content.db"))
db.execute("attach ? as s", (os.path.join(OUT, "settings.db"),))
games = {}
for tid, mid, base, name in db.execute("select printf('%08X',TitleId & 4294967295), printf('%08X',MediaId & 4294967295), BaseVersion, TitleName from ContentItems"):
    games.setdefault(tid, []).append((mid, base, name))
active = {r[0] for r in db.execute("select TitleUpdateId from s.ActiveTitleUpdates")}
db_tus = {}
for i, name, fn, lp, tid, mid, base, h in db.execute(
        "select Id, DisplayName, FileName, LivePath, printf('%08X',TitleId), printf('%08X',MediaId), BaseVersion, upper(Hash) from TitleUpdates"):
    db_tus[h] = {"id": i, "name": name, "file": fn, "live": lp, "tid": tid, "mid": mid, "base": base, "on": i in active}

manifest = {}
mpath = os.path.join(ROOT, "dist", "LibraryFixer", "releases.txt")
if os.path.exists(mpath):
    for l in open(mpath, encoding="utf-8"):
        p = l.rstrip("\r\n").split("\t")
        if p[0] == "T" and len(p) > 4:
            manifest[p[2].upper()] = p[4]

unity_cache = {}


def unity(tid):
    if tid not in unity_cache:
        try:
            t = urllib.request.urlopen(f"https://xboxunity.net/Resources/Lib/TitleUpdateInfo.php?titleid={tid}", timeout=20).read().decode("utf-8", "replace")
            j = json.loads(t[: max(t.rfind("}"), t.rfind("]")) + 1])
            unity_cache[tid] = {u["hash"].upper(): (m["MediaID"], u["Version"]) for m in j.get("MediaIDS", []) for u in m.get("Updates", [])}
        except Exception:
            unity_cache[tid] = None
    return unity_cache[tid]


# files on disk ---------------------------------------------------------------
found = []   # (location, path, info)
for tid in sorted(games):
    for name, size, isdir in listing(f"/Hdd1/Content/0000000000000000/{tid}/000B0000"):
        if not isdir:
            p = f"/Hdd1/Content/0000000000000000/{tid}/000B0000/{name}"
            found.append(("game folder", p, size, stfs(head(p))))
for name, size, isdir in listing("/Hdd1/Cache"):
    if not isdir and name.upper().startswith("TU"):
        p = "/Hdd1/Cache/" + name
        found.append(("Hdd1:\\Cache", p, size, stfs(head(p))))
f.quit()

say(f"Title update inventory: {len(found)} file(s) on disk, {len(db_tus)} in Aurora's database\n")
seen = set()
problems = 0
for loc, path, size, info in found:
    if not info:
        say(f"?? {path}: not a title update package")
        problems += 1
        continue
    h = info["hash"]
    seen.add(h)
    tid, mid, base = info["title"], info["media"], info["base"]
    inst = games.get(tid)
    if not inst:
        fit = "NO SUCH GAME INSTALLED"
    elif not any(g[0] == mid for g in inst):
        same_base = [g for g in inst if g[1] and (g[1] == base or g[1] % 256 == base % 256)]
        if same_base:
            fit = f"fits {same_base[0][2]} by base version {base} (MediaID {mid} differs, the console matches by TitleID+base)"
        else:
            fit = f"other disc/region (MediaID {mid}; installed: {', '.join(g[0] for g in inst)})"
    else:
        g = [g for g in inst if g[0] == mid][0]
        fit = f"fits {g[2]}" + ("" if (g[1] == base or g[1] % 256 == base % 256 or not g[1]) else f" (base {base} vs game {g[1]}!)")
    u = unity(tid)
    off = "official" if (u and h in u) else ("NOT on XboxUnity (repacker's/translator's own)" if u is not None else "XboxUnity unreachable")
    rel = f"in release '{manifest[h]}'" if h in manifest else "not in releases.txt"
    d = db_tus.get(h)
    aur = (f"Aurora: {'ENABLED' if d['on'] else 'disabled'} (#{d['id']})") if d else "Aurora: not listed (permanent install)"
    bad = fit.startswith("NO SUCH") or fit.startswith("other") or "!" in fit
    problems += 1 if bad else 0
    say(f"{'!! ' if bad else '   '}{info['name']}  [{loc}, {size} bytes]")
    say(f"      {fit}; {off}; {rel}; {aur}")
for h, d in db_tus.items():
    if h not in seen:
        say(f"   {d['name']}  [only in Aurora's cache, not on disk]")
        say(f"      TitleID {d['tid']} MediaID {d['mid']}; Aurora: {'ENABLED' if d['on'] else 'disabled'} (#{d['id']}); "
            f"{'in release ' + manifest[h] if h in manifest else 'not in releases.txt'}")
say(f"\nProblems (wrong game/disc/base): {problems}")
with open(os.path.join(OUT, "tu_inventory.txt"), "w", encoding="utf-8") as fh:
    fh.write("\n".join(lines) + "\n")
