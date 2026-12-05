"""Shared FTP helpers for the console tools.

Connection settings come from environment variables (nothing is hardcoded):
  AURORA_HOST      console IP address (required)
  AURORA_FTP_USER  Aurora FTP user      (default: xboxftp)
  AURORA_FTP_PASS  Aurora FTP password  (default: xboxftp)
  AURORA_FTP_PORT  Aurora FTP port      (default: 21)

Aurora's FTP server maps the Aurora folder as /Game. Quirks handled here:
LIST/NLST ignore a path argument (CWD first), SIZE is int32 for files > 2 GB.
"""
import ftplib
import os
import sys


def connect():
    host = os.environ.get("AURORA_HOST")
    if not host:
        sys.exit("Set AURORA_HOST to your console's IP address (and AURORA_FTP_USER / AURORA_FTP_PASS if changed).")
    port = int(os.environ.get("AURORA_FTP_PORT", "21"))
    user = os.environ.get("AURORA_FTP_USER", "xboxftp")
    pw = os.environ.get("AURORA_FTP_PASS", "xboxftp")
    f = ftplib.FTP()
    f.connect(host, port, timeout=20)
    f.login(user, pw)
    f.voidcmd("TYPE I")
    return f


def listdir(f, path):
    """File/dir names in path. Aurora's FTP answers NLST in LIST format, so parse LIST."""
    f.cwd(path)
    lines = []
    f.retrlines("LIST", lines.append)
    names = []
    for l in lines:
        parts = l.split(None, 8)
        if len(parts) == 9 and l[:1] in "-dl":
            names.append(parts[8])
        elif l.strip():
            names.append(l.strip())
    return [n for n in names if n not in (".", "..")]


def mkdirs(f, path):
    cur = ""
    for part in path.strip("/").split("/"):
        cur += "/" + part
        try:
            f.mkd(cur)
        except ftplib.error_perm:
            pass


def put(f, local, remote):
    with open(local, "rb") as fh:
        f.storbinary("STOR " + remote, fh)


def get(f, remote, local):
    os.makedirs(os.path.dirname(local) or ".", exist_ok=True)
    with open(local, "wb") as fh:
        f.retrbinary("RETR " + remote, fh.write)
