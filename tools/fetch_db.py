"""Download Aurora's databases from the console for local testing.

  python tools/fetch_db.py            # -> .local/real/content.db, settings.db (+ timestamped backup)

Uses Aurora's FTP (see tools/ftp.py for the environment variables).
The files contain personal data (profile ids, Unity API key) and are
git-ignored - never commit them.
"""
import datetime
import os
import shutil
import sqlite3
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ftp  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, ".local", "real")


def main():
    f = ftp.connect()
    stamp = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
    bdir = os.path.join(OUT, "backup", stamp)
    for name in ("content.db", "settings.db"):
        local = os.path.join(bdir, name)
        ftp.get(f, "/Game/Data/Databases/" + name, local)
        con = sqlite3.connect(local)
        ok = con.execute("PRAGMA integrity_check").fetchone()[0]
        con.close()
        print(f"{name}: {os.path.getsize(local)} bytes, integrity={ok}")
        shutil.copy2(local, os.path.join(OUT, name))
    f.quit()
    print("saved to", bdir)


if __name__ == "__main__":
    main()
