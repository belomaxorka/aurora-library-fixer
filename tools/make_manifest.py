"""Build releases.txt: which title updates came with each game release.

  python tools/make_manifest.py E:\\XBOX [more source dirs...]  ->  dist/LibraryFixer/releases.txt

For every release (folder or .zip/.7z/.rar archive) it records:
  G <TAB> TITLEID:MEDIAID <TAB> release name                 the game itself
  T <TAB> TITLEID:MEDIAID <TAB> HASH <TAB> file <TAB> release   a title update shipped with it

HASH is the STFS header hash at offset 0x32C, the same value Aurora stores in
TitleUpdates.Hash and XboxUnity calls "tuhash". Library Fixer only allows
enabling a TU whose hash is listed here (or that XboxUnity does not know,
i.e. a translator's/repacker's own TU), so a release that shipped without
updates is protected from official ones.

Needs 7-Zip (7z.exe) for archives.
"""
import os
import re
import shutil
import struct
import subprocess
import sys

SEVENZ = shutil.which("7z") or r"C:\Program Files\7-Zip\7z.exe"
TU_NAME = re.compile(r"(^|[\\/])(tu[0-9a-f]{8}_[0-9a-f]{8}|TU_[0-9A-Z]{7}_[0-9A-Z.]+)$", re.I)
GOD_HDR = re.compile(r"(^|[\\/])([0-9a-f]{8})[\\/]00007000[\\/][0-9a-f]{16,42}$", re.I)
XEX = re.compile(r"(^|[\\/])default\.xex$", re.I)
ARCH = (".zip", ".7z", ".rar")


def stfs(head):
    """(title, media, header hash) of an STFS package (LIVE/CON/PIRS)."""
    if len(head) < 0x364 or head[:4] not in (b"LIVE", b"CON ", b"PIRS"):
        return None
    u32 = lambda o: struct.unpack(">I", head[o:o + 4])[0]
    return u32(0x360), u32(0x354), head[0x32C:0x340].hex().upper()


def xex(head):
    """(title, media) from a XEX2 execution-info optional header."""
    if head[:4] != b"XEX2":
        return None
    count = struct.unpack(">I", head[0x14:0x18])[0]
    for i in range(min(count, 64)):
        key, val = struct.unpack(">II", head[0x18 + i * 8:0x20 + i * 8])
        if key == 0x00040006 and val + 16 <= len(head):
            media, _ver, _base, title = struct.unpack(">IIII", head[val:val + 16])
            return title, media
    return None


def read_head(path, n=0x10000):
    with open(path, "rb") as f:
        return f.read(n)


def archive_entries(path):
    out = subprocess.run([SEVENZ, "l", "-slt", "-ba", path], capture_output=True, text=True, encoding="utf-8", errors="replace").stdout
    names = []
    for line in out.splitlines():
        if line.startswith("Path = "):
            names.append(line[7:])
    return names


def archive_head(path, member, n=0x10000):
    p = subprocess.Popen([SEVENZ, "e", "-so", path, member], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    data = p.stdout.read(n)
    p.kill()
    p.wait()
    return data


def scan_release(path):
    games, tus = set(), []
    if os.path.isdir(path):
        files = []
        for root, _dirs, fs in os.walk(path):
            for f in fs:
                files.append(os.path.relpath(os.path.join(root, f), path))
        head = lambda rel: read_head(os.path.join(path, rel))
    else:
        files = archive_entries(path)
        head = lambda rel: archive_head(path, rel)
    nested = []
    for rel in files:
        if TU_NAME.search(rel):
            s = stfs(head(rel))
            if s:
                tus.append((s[0], s[1], s[2], os.path.basename(rel)))
        elif GOD_HDR.search(rel):
            s = stfs(head(rel))
            if s:
                games.add((s[0], s[1]))
        elif XEX.search(rel) and rel.count(os.sep) + rel.count("/") <= 2:
            x = xex(head(rel))
            if x:
                games.add(x)
        elif rel.lower().endswith(ARCH) and os.path.isdir(path) and os.sep not in rel:
            # a release packed inside its folder (e.g. max-payne-3.7z\Max Payne 3.7z);
            # deeper archives are game data (Forza's Media\*.zip), not releases
            nested.append(os.path.join(path, rel))
    for n in nested:
        g, t = scan_release(n)
        games |= g
        tus += t
    return games, tus


def main():
    srcs = sys.argv[1:] or [r"E:\XBOX"]
    lines = ["# Library Fixer release manifest: title updates shipped with each release",
             "# G<TAB>TITLEID:MEDIAID<TAB>release   |   T<TAB>TITLEID:MEDIAID<TAB>HASH<TAB>file<TAB>release"]
    for src in srcs:
        for entry in sorted(os.listdir(src)):
            p = os.path.join(src, entry)
            if not (os.path.isdir(p) or entry.lower().endswith(ARCH)):
                continue
            games, tus = scan_release(p)
            name = entry.replace("\t", " ")
            for t, m in sorted(games):
                lines.append(f"G\t{t:08X}:{m:08X}\t{name}")
            for t, m, h, f in tus:
                lines.append(f"T\t{t:08X}:{m:08X}\t{h}\t{f}\t{name}")
            print(f"{entry}: {len(games)} game(s), {len(tus)} TU(s)")
    out = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "dist", "LibraryFixer", "releases.txt")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "w", encoding="utf-8", newline="\r\n") as fh:
        fh.write("\n".join(lines) + "\n")
    print("wrote", out)


if __name__ == "__main__":
    main()
