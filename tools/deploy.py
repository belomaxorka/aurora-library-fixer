"""Upload the built script (and optionally the API probe) to the console.

  python tools/deploy.py            # dist/LibraryFixer -> Game:\\User\\Scripts\\Utility\\LibraryFixer
  python tools/deploy.py --probe    # probe/ApiProbe   -> Game:\\User\\Scripts\\Utility\\LibraryFixerProbe
  python tools/deploy.py --pull     # download report.txt, probe_result.txt, Undo logs into .local/pull/

Build first:  lua tools/bundle.lua <version> dist/LibraryFixer
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ftp  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REMOTE = "/Game/User/Scripts/Utility/"


def upload_dir(f, local_dir, remote_dir):
    ftp.mkdirs(f, remote_dir)
    for name in sorted(os.listdir(local_dir)):
        p = os.path.join(local_dir, name)
        if os.path.isfile(p):
            ftp.put(f, p, remote_dir + "/" + name)
            print("  ->", remote_dir + "/" + name, os.path.getsize(p), "bytes")


def pull(f):
    out = os.path.join(ROOT, ".local", "pull")
    for folder in ("LibraryFixer", "LibraryFixerProbe"):
        rdir = REMOTE + folder
        try:
            names = ftp.listdir(f, rdir)
        except Exception:
            continue
        for n in names:
            if n.endswith((".txt", ".log", ".undone")):
                ftp.get(f, rdir + "/" + n, os.path.join(out, folder, n))
                print("  <-", folder + "/" + n)
        if "Undo" in names:
            for n in ftp.listdir(f, rdir + "/Undo"):
                ftp.get(f, rdir + "/Undo/" + n, os.path.join(out, folder, "Undo", n))
                print("  <-", folder + "/Undo/" + n)


def main():
    f = ftp.connect()
    if "--pull" in sys.argv:
        pull(f)
    elif "--probe" in sys.argv:
        tmp = os.path.join(ROOT, "probe", "ApiProbe")
        upload_dir(f, tmp, REMOTE + "LibraryFixerProbe")
        ftp.put(f, os.path.join(ROOT, "assets", "icon.png"), REMOTE + "LibraryFixerProbe/icon.png")
    else:
        dist = os.path.join(ROOT, "dist", "LibraryFixer")
        if not os.path.exists(os.path.join(dist, "Main.lua")):
            sys.exit("dist/LibraryFixer/Main.lua not found - run tools/bundle.lua first")
        upload_dir(f, dist, REMOTE + "LibraryFixer")
    f.quit()


if __name__ == "__main__":
    main()
