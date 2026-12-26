"""Vlastný dočasný priečinok pre jeden beh testu (importuje sa ako prvý modul v *_selftest.py).

Testy spúšťajú aj rscc, jadro a okno appky; tie si pomocné súbory (rsc-run-*, askpass, rsc-archive-*) robia v dočasnom
priečinku systému. Tu ho dostane celý beh vlastný (aj jeho podprocesy) a na konci sa zmaže so všetkým, čo v ňom ostalo.
Zabitý beh po sebe upratať nevie: jeho priečinok zmaže prvý ďalší beh, keď je starší než deň.
"""
import atexit
import os
import shutil
import tempfile
import time

PREFIX = "rsct-"
STALE_AFTER = 24 * 3600


def remove_stale(parent: str) -> None:
    limit = time.time() - STALE_AFTER
    try:
        with os.scandir(parent) as entries:
            old = [e.path for e in entries if e.name.startswith(PREFIX) and e.is_dir(follow_symlinks=False)
                   and e.stat(follow_symlinks=False).st_mtime < limit
                   and (os.name == "nt" or e.stat(follow_symlinks=False).st_uid == os.getuid())]
    except OSError:
        return
    for path in old:
        shutil.rmtree(path, ignore_errors=True)


_parent = tempfile.gettempdir()
remove_stale(_parent)
ROOT = tempfile.mkdtemp(prefix=PREFIX, dir=_parent)
_owner = os.getpid()


def _cleanup() -> None:
    if os.getpid() == _owner:   # nie v procese po fork()
        shutil.rmtree(ROOT, ignore_errors=True)


atexit.register(_cleanup)
tempfile.tempdir = ROOT
for _name in ("TMPDIR", "TEMP", "TMP"):
    os.environ[_name] = ROOT
