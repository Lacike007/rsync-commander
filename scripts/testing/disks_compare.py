#!/usr/bin/env python3
"""Porovná disky v ponuke okna Qt: pôvodný výber (QStorageInfo.mountedVolumes) a nový (tabuľka systému). Len číta.

    python3 scripts/testing/disks_compare.py        (Linux, Windows; treba PySide6)

Vypíše oba zoznamy vedľa seba: názov, cesta, ⏏. Riadok s „!“ je iný než pôvodný.
"""
import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "linux"))
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

from PySide6.QtCore import QStorageInfo  # noqa: E402

import rsync_commander as rc  # noqa: E402

letters: set = set()
if rc.ON_WINDOWS:
    letters = {v["letter"] for v in rc.rsc_devices.WindowsEject.volumes() if v["removable"]}


def rows(volumes: list) -> dict:
    disks, ejectable = rc.disk_rows(volumes, letters)
    return {path: f"{title}{'  ⏏' if (title, path) in ejectable else ''}" for title, path in disks}


old = rows(QStorageInfo.mountedVolumes())
rc.DISKS.WAIT, rc.DISKS.ANSWER = 30.0, 20.0
started = time.monotonic()
listed, fresh = rc.DISKS.get(rc.MainWindow.gvfs_folder())
new = rows(listed[0] if listed else [])
print(f"nový zoznam za {time.monotonic() - started:.2f} s, odpovedali všetky disky: {fresh}; priečinky gvfs sa pridávajú k obom rovnako")
print(f"{'':2}{'cesta':40} {'pôvodne':34} nové")
for path in sorted(set(old) | set(new)):
    print(f"{' ' if old.get(path) == new.get(path) else '!':2}{path:40} {old.get(path, '—'):34} {new.get(path, '—')}")
print(f"rozdielov: {sum(old.get(p) != new.get(p) for p in set(old) | set(new))}")
