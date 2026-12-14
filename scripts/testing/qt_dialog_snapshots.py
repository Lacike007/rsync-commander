#!/usr/bin/env python3
"""Vykreslí každé okno a dialóg Qt appky do PNG (na kontrolu rozloženia).

    QT_QPA_PLATFORM=offscreen python3 scripts/testing/qt_dialog_snapshots.py <out_dir>

Nič sa nepýta (žiadne exec()), nepotrebuje sieť, nastavenia používateľa sa nedotkne.
"""
import os
import shutil
import sys
import tempfile
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
os.environ["RSYNCCOMMANDER_LANG"] = "sk"
ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(ROOT / "linux"))

OUT = Path(sys.argv[1] if len(sys.argv) > 1 else "snapshots").resolve()
OUT.mkdir(parents=True, exist_ok=True)

base = Path(tempfile.mkdtemp(prefix="rsc-snap-"))
os.environ["HOME"] = os.environ["USERPROFILE"] = str(base / "home")
os.environ["XDG_DATA_HOME"] = str(base / "data")
os.environ["XDG_CONFIG_HOME"] = str(base / "config")
os.environ["XDG_CACHE_HOME"] = str(base / "cache")
for part in ("home", "data/Trash/files", "data/Trash/info", "config", "cache"):
    (base / part).mkdir(parents=True, exist_ok=True)

from PySide6.QtCore import QEventLoop, QSettings, QTimer  # noqa: E402
from PySide6.QtWidgets import QApplication, QDialog, QWidget  # noqa: E402

import rsync_commander as rc  # noqa: E402

SETTINGS = "rsync-commander-snapshots"
QSettings("rsync-commander", SETTINGS).clear()
rc.QSettings = lambda *a, **k: QSettings("rsync-commander", SETTINGS)
rc.TRASH_TOOLS = ()

work = base / "work"
(work / "Záloha").mkdir(parents=True)
other = base / "other"
other.mkdir()
(work / "faktura_2024_03.pdf").write_bytes(b"%PDF-1.4\n" + b"x" * 3000)
(work / "IMG_4411.jpg").write_bytes(b"\xff\xd8\xff" + b"y" * 5000)
(work / "poznámky.txt").write_text("prvý riadok\ndruhý riadok\n", encoding="utf-8")
(work / "Záloha" / "stará.txt").write_text("stará\n", encoding="utf-8")
(other / "poznámky.txt").write_text("prvý riadok\ninak\n", encoding="utf-8")
(other / "IMG_4411.jpg").write_bytes(b"\xff\xd8\xff" + b"z" * 4000)
(other / "kópia poznámok.txt").write_text("prvý riadok\ndruhý riadok\n", encoding="utf-8")

app = QApplication(sys.argv)
window = rc.MainWindow()

for key, value in (("aiApiEnabled", True), ("aiApiProvider", "custom"), ("aiApiBaseURL", "http://127.0.0.1:9/v1"),
                   ("aiApiModel.custom", "a-model")):
    rc.Prefs.set(key, value)

window.resize(1100, 700)
window.left.navigate(str(work))
window.right.navigate(str(other))
window.show()


def settle(ms: int = 400) -> None:
    for _ in range(3):
        app.processEvents()
    loop = QEventLoop()
    QTimer.singleShot(ms, loop.quit)
    loop.exec()
    app.processEvents()


settle(800)
results = {"ok": [], "skip": []}


def snap(name: str, make, wait: int = 400) -> None:
    widget = None
    try:
        widget = make()
        if widget is None:
            raise RuntimeError("no widget")
        widget.show()
        settle(wait)
        image = widget.grab()
        if image.isNull() or image.width() < 10:
            raise RuntimeError("empty image")
        if not image.save(str(OUT / f"{name}.png")):
            raise RuntimeError("cannot save png")
        results["ok"].append(name)
        print(f"ok {name} ({image.width()}x{image.height()})", flush=True)
    except Exception as error:  # noqa: BLE001
        results["skip"].append((name, repr(error)))
        print(f"skip {name}: {error!r}", flush=True)
    finally:
        try:
            if widget is not None and widget is not window:
                widget.close()
                widget.deleteLater()
            settle(50)
        except Exception:  # noqa: BLE001
            pass


JOB = {"mode": "copy", "sources": [str(work / "poznámky.txt"), str(work / "IMG_4411.jpg")],
       "destination": str(other), "contents": False, "flags": ["-a"]}


def schedule(kind: int, style: str | None = None):
    dialog = rc.ScheduleDialog(window, dict(JOB), "Záloha → other")
    dialog.kind.setCurrentIndex(kind)
    if style:
        index = dialog.style.findData(style) if hasattr(dialog, "style") and hasattr(dialog.style, "findData") else -1
        if index >= 0:
            dialog.style.setCurrentIndex(index)
    return dialog


def settings(tab: str, index: int, inner: int = 0):
    dialog = rc.SettingsDialog(window, tab)
    dialog.tabs.setCurrentIndex(index)
    current = dialog.tabs.currentWidget()
    if isinstance(current, rc.QTabWidget):
        current.setCurrentIndex(inner)
    return dialog


def overwrite():
    dialog = rc.OverwriteDialog(window)
    conflicts = [(str(work / "poznámky.txt").replace("\\", "/"), "líši sa", "24 B · včera 10:15", "26 B · dnes 09:02"),
                 ("IMG_4411.jpg", "líši sa", "4 kB", "5 kB"), ("faktura_2024_03.pdf", "líši sa", "3 kB", "3 kB")]
    dialog.show_conflict(conflicts, 0, str(other))
    return dialog


def transfers_window():
    return rc.TransfersWindow(window, window.transfers)


def review():
    return rc.AIAnswerDialog.review(window, "Zhrnutie porovnania", "system", "prompt",
                                    "poznámky.txt\nIMG_4411.jpg\nkópia poznámok.txt", "Odošlú sa len názvy rozdielov.", str(work))


def tidy():
    for name in ("a.pdf", "b.jpg"):
        (work / name).write_bytes(b"1")
    return rc.TidyDialog(window, str(work), False)


def style_dark(on: bool) -> None:
    rc.Prefs.set("appearance", "dark" if on else "light")
    rc.apply_appearance()
    settle(200)


snap("main_window", lambda: window)
for label, i, inner in (("general", 0, 0), ("looks", 1, 0), ("files", 2, 0), ("transfers", 2, 1), ("security", 3, 0),
                        ("terminal", 4, 0), ("ai", 5, 0), ("ai_key", 5, 1), ("mcp", 5, 2)):
    snap(f"settings_{label}", lambda i=i, inner=inner: settings("general", i, inner))
snap("transfers", transfers_window)
for i in range(5):
    snap(f"schedule_kind{i}", lambda i=i: schedule(i))
snap("schedule_snapshots", lambda: schedule(2, "snapshots"))
snap("jobs", lambda: rc.JobsDialog(window))
snap("multirename", lambda: rc.MultiRenameDialog(window, str(work), ["faktura_2024_03.pdf", "IMG_4411.jpg", "poznámky.txt"],
                                                  [e.name for e in window.left.model.all_entries]))
snap("search", lambda: rc.SearchDialog(window, str(work), False))
snap("checksum", lambda: rc.ChecksumDialog(window, str(work), ["faktura_2024_03.pdf", "IMG_4411.jpg"], set()))
snap("ask_ai", lambda: rc.AskAIDialog(window, [str(work / "faktura_2024_03.pdf")]))
snap("ai_answer", lambda: rc.AIAnswerDialog(window, "Vysvetliť chybu: Záloha", [], str(work),
                                            sent="rsync: connection unexpectedly closed (0 bytes received so far)"))
snap("ai_answer_review", review)
snap("tidy", tidy)
snap("file_diff", lambda: rc.FileDiffDialog(window, str(work / "poznámky.txt"), str(other / "poznámky.txt")))
snap("space", lambda: rc.SpaceDialog(window, str(work)), 800)
snap("duplicates", lambda: rc.DuplicatesDialog(window, str(work)), 800)
snap("tftp", lambda: rc.TFTPDialog(window, str(work), None))
snap("serial_console", lambda: rc.SerialConsoleDialog(window, str(work)))
snap("attributes", lambda: rc.AttributesDialog(window, [str(work / "poznámky.txt")]))
snap("compare", lambda: rc.CompareDialog(window, str(work), str(other), window.options), 800)
snap("favorites", lambda: rc.FavoritesDialog(window))
snap("favorite_edit", lambda: rc.FavoriteEditDialog(window, {"name": "Domáci server", "path": "user@server:/data", "icon": "🏠"}))
snap("overwrite", overwrite)
snap("convert", lambda: rc.ConvertDialog(window, 2))
snap("dependencies", lambda: rc.DependenciesDialog(window))

for name in ("connect_dialog", "copy_move_confirm"):
    results["skip"].append((name, "built inline inside MainWindow methods (connect_dialog/transfer), no separate class; not instantiable without exec()"))
    print(f"skip {name}: built inline inside MainWindow method", flush=True)

try:
    style_dark(True)
    snap("dark_main_window", lambda: window)
    snap("dark_schedule_kind2", lambda: schedule(2))
    snap("dark_settings_general", lambda: settings("general", 0))
except Exception as error:  # noqa: BLE001
    print(f"skip dark: {error!r}", flush=True)
finally:
    try:
        style_dark(False)
    except Exception:  # noqa: BLE001
        pass

print(f"done: {len(results['ok'])} ok, {len(results['skip'])} skipped", flush=True)
QSettings("rsync-commander", SETTINGS).clear()
shutil.rmtree(base, ignore_errors=True)
os._exit(0)
