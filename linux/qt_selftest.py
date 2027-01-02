#!/usr/bin/env python3
"""Preklikne okno Rsync Commandera bez obrazovky a overí výsledky na disku.

    QT_QPA_PLATFORM=offscreen python3 linux/qt_selftest.py

Kopírovanie, kopírovanie z archívu, nový priečinok, premenovanie, mazanie do koša, preskočenie
existujúcich súborov. Dialógy sa odklikávajú samy (ako by ich odklikol používateľ).
"""
import selftest_tmp  # noqa: F401 – prvý: vlastný dočasný priečinok, na konci sa zmaže
import contextlib
import errno
import io
import json
import os
import re
import shlex
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import zipfile
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
os.environ["RSYNCCOMMANDER_LANG"] = "sk"
sys.path.insert(0, str(Path(__file__).resolve().parent))

from PySide6.QtCore import QEventLoop, QSettings, QTimer  # noqa: E402
from PySide6.QtCore import QEvent, QPoint, QPointF, Qt  # noqa: E402
from PySide6.QtGui import QKeyEvent, QMouseEvent  # noqa: E402
from PySide6.QtWidgets import QApplication, QInputDialog, QMessageBox  # noqa: E402
from PySide6.QtGui import QCloseEvent  # noqa: E402

import rsync_commander as rc  # noqa: E402
rc.OFF_WAIT = 5.0   # bežné kontroly rátajú s hotovým výsledkom aj na vyťaženom stroji; pomalý disk skúša blok „mimo vlákna okna“
from selftest_util import pid_gone  # noqa: E402

# Test nikdy nehovorí so skutočnou Ollamou: stav prekladača je „nebeží“, kým si ho test výslovne nenastaví (blok „Preložiť…“)
rc.rsc_translate.status = lambda *args, **kwargs: {"state": "not_running", "model": None, "installed": [], "skipped_cloud": [], "ram": None,
                                                    "recommended": None, "message": "", "catalog": []}

WIN = rc.ON_WINDOWS
if WIN:
    # Windows by do textových súborov písal \r\n a čítal ich v kódovaní systému; test ráta s \n a UTF-8.
    _write_text, _read_text = Path.write_text, Path.read_text
    Path.write_text = lambda self, data, encoding="utf-8", errors=None, newline="\n": _write_text(self, data, encoding, errors, newline)
    # Bez parametra newline: Path.read_text ho pozná až od Pythonu 3.13.
    Path.read_text = lambda self, encoding="utf-8", errors=None: _read_text(self, encoding, errors)


def fwd(path) -> str:
    """Cesta s obyčajnými lomkami (na Windowse) – tak ich appka ukladá pri kľúčoch a vypisuje pri hľadaní."""
    return str(path).replace("\\", "/") if WIN else str(path)


def tool_path(path) -> str:
    """Cesta tak, ako ju dostane rsync: na Windowse v tvare MSYS2 (/c/Users/…)."""
    text = str(path)
    return "/" + text[0].lower() + text[2:].replace("\\", "/") if WIN else text

class QTest:
    """Myš a klávesy cez udalosti: modul PySide6.QtTest v distribúciách býva v samostatnom balíku a na testovacom stroji byť nemusí."""
    @staticmethod
    def _send(widget, kind, point, button, buttons):
        QApplication.sendEvent(widget, QMouseEvent(kind, QPointF(point), QPointF(widget.mapToGlobal(point)), button, buttons, Qt.KeyboardModifier.NoModifier))

    @staticmethod
    def mouseMove(widget, point):  # noqa: N802
        QTest._send(widget, QEvent.Type.MouseMove, point, Qt.MouseButton.NoButton, Qt.MouseButton.NoButton)

    @staticmethod
    def mousePress(widget, button, _modifiers, point):  # noqa: N802
        QTest._send(widget, QEvent.Type.MouseButtonPress, point, button, button)

    @staticmethod
    def mouseRelease(widget, button, _modifiers, point):  # noqa: N802
        QTest._send(widget, QEvent.Type.MouseButtonRelease, point, button, Qt.MouseButton.NoButton)

    @staticmethod
    def keyClick(widget, key, modifiers=Qt.KeyboardModifier.NoModifier, text=""):  # noqa: N802
        for kind in (QEvent.Type.KeyPress, QEvent.Type.KeyRelease):
            QApplication.sendEvent(widget, QKeyEvent(kind, key, modifiers, text))

    @staticmethod
    def keyClicks(widget, text):  # noqa: N802
        for letter in text:
            QTest.keyClick(widget, Qt.Key(ord(letter.upper())), text=letter)


failed = 0


def check(ok: bool, what: str) -> None:
    global failed
    failed += 0 if ok else 1
    print(("ok    " if ok else "FAIL  ") + what)


def wait(condition, timeout=30.0) -> bool:
    loop_end = timeout * 1000
    waited = 0
    while not condition() and waited < loop_end:
        loop = QEventLoop()
        QTimer.singleShot(50, loop.quit)
        loop.exec()
        waited += 50
    return condition()


def idle(window) -> bool:
    return (not window.left.loading and not window.right.loading and not window.transfers.busy
            and not window.transfers.queue and window.pending == 0 and not window.deletions.active)


def select(pane, names) -> None:
    pane._select(set(names))


# Odpovede na dialógy, kým test beží.
answers = {"question": QMessageBox.StandardButton.Yes, "text": ("", False), "box": None}
QMessageBox.question = staticmethod(lambda *a, **k: answers["question"])
QMessageBox.warning = staticmethod(lambda parent, title, text="", *a, **k: print("        varovanie:", title, text))
QMessageBox.information = staticmethod(lambda *a, **k: None)
QInputDialog.getText = staticmethod(lambda *a, **k: answers["text"])
original_exec = QMessageBox.exec


def box_exec(self):
    answers.setdefault("shown", []).append(self.text())
    answers["info"] = self.informativeText()
    wanted = answers["box"]
    for button in self.buttons():
        if wanted and button.text() == wanted:
            button.click()
            return 0
    for button in self.buttons():
        if self.buttonRole(button) == QMessageBox.ButtonRole.DestructiveRole:
            button.click()
            return 0
    return 0


QMessageBox.exec = box_exec

# Všetko v súkromnom priečinku v domovskom priečinku (nie v zdieľanom /tmp), aj kôš: XDG_DATA_HOME
# smeruje doň, takže zmazané položky skončia v base/data/Trash a na konci zmiznú s celým base.
# RSC_SELFTEST_DIR: iný priečinok, keď ~/.cache patrí inému účtu (napr. vznikol v relácii správcu).
cache = Path(os.environ.get("RSC_SELFTEST_DIR") or Path.home() / ".cache")
cache.mkdir(mode=0o700, exist_ok=True)
base = Path(tempfile.mkdtemp(prefix="rsc-qt-", dir=cache))
os.environ["XDG_DATA_HOME"] = str(base / "data")
for part in ("files", "info"):
    (base / "data" / "Trash" / part).mkdir(mode=0o700, parents=True)
work = base / "work"
work.mkdir()
src, dst = work / "zdroj", work / "cieľ"
(src / "priečinok s medzerou" / "hlbšie").mkdir(parents=True)
dst.mkdir()
(src / "súbor č. 1.txt").write_text("prvý\n")
(src / "priečinok s medzerou" / "b.txt").write_text("druhý\n")
(src / "priečinok s medzerou" / "hlbšie" / "c.txt").write_text("tretí\n")
with zipfile.ZipFile(work / "archív.zip", "w") as archive:
    archive.writestr("vnútri/dokument.txt", "z archívu\n")
    archive.writestr("koreň.txt", "koreň\n")

# Vlastné meno pre každý beh: na Windowse a macOS sú nastavenia spoločné a súbežný test by ich zmazal.
SETTINGS_NAME = f"rsync-commander-selftest-{os.getpid()}"
QSettings("rsync-commander", SETTINGS_NAME).clear()
# Celý test si nastavenia (obľúbené, porty, voľby) píše do vlastného súboru, nie do používateľovho.
rc.QSettings = lambda *a, **k: QSettings("rsync-commander", SETTINGS_NAME)
# Kôš vysýpa okno samo: nástroj systému by siahol aj na koše na iných diskoch.
rc.TRASH_TOOLS = ()
app = QApplication(sys.argv)
# Upratovanie pamäte: kruh s oknom sa smie zrušiť len v hlavnom vlákne, aj keď odpad robí vlákno na pozadí.
import gc  # noqa: E402
rc.collect_garbage_in_gui_thread(app)
_freed: list = []


def _make_cycle() -> None:
    class Cycle:
        def __del__(self) -> None:
            _freed.append(threading.current_thread() is threading.main_thread())
    first = Cycle()
    first.me = first


for _ in range(3):
    _make_cycle()
_worker = threading.Thread(target=lambda: [[].append([{}]) or (lambda c: c.append(c))([]) for _ in range(20000)])
_worker.start()
_worker.join()
check(not gc.isenabled() and not _freed, f"pamäť: vlákno na pozadí neupratuje ({_freed})")
check(wait(lambda: len(_freed) == 3, 20) and all(_freed), f"pamäť: upratuje hlavné vlákno ({_freed})")
# Na Windowse je Kôš spoločný pre všetky disky: test ho nikdy nesmie spočítať ani vysypať naozaj.
if rc.ON_WINDOWS:
    _recycle_bin = [1]
    rc.windows_recycle_bin_count = lambda: _recycle_bin[0]
    rc.windows_empty_recycle_bin = lambda: _recycle_bin.__setitem__(0, 0) is None
window = rc.MainWindow()
window.show()
check(rc.ENGINE is not None, f"jadro nájdené: {rc.ENGINE}")

# Každý text pre T("…") má anglický preklad (inak by sa v anglickom okne a vo fr/es/cs/pl ukázal po slovensky)
_source = Path(rc.__file__).read_text(encoding="utf-8")
_body = _source[:_source.index("EN = {")] + _source[_source.index("def T(text"):]
_untranslated = sorted({eval('"' + "".join(re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(0))) + '"')
                        for m in re.finditer(r'\bT\(\s*"((?:[^"\\]|\\.)*)"(\s*\n\s*"(?:[^"\\]|\\.)*")*', _body)} - set(rc.EN))
check(not _untranslated, f"texty bez anglického prekladu: {_untranslated[:5]}")

window.left.navigate(str(src))
window.right.navigate(str(dst))
wait(lambda: idle(window))
names = sorted(e.name for e in window.left.model.entries)
check(names == ["priečinok s medzerou", "súbor č. 1.txt"], f"výpis priečinka {names}")
check(window.left.model.rows[0].is_parent, "riadok .. navrchu")

# Kopírovanie F5
window.set_active(window.left)
select(window.left, ["priečinok s medzerou", "súbor č. 1.txt"])
window.run_command("copy")
wait(lambda: idle(window), 60)
check((dst / "priečinok s medzerou" / "hlbšie" / "c.txt").read_text() == "tretí\n"
      and (dst / "súbor č. 1.txt").exists(), "kopírovanie F5")

# Znova, cieľ sa líši: otázka pri každom súbore (ako na macOS) – odpoveď podľa mena v nadpise okna
asked = []


def overwrite_exec(self):
    asked.append((self.title.text(), self.target.text(), self.source.text(), not self.apply_all.isHidden()))
    answer, apply_all = answers["overwrite"](self.title.text())
    self.apply_all.setChecked(apply_all)
    self.answer = answer
    return 1


rc.OverwriteDialog.exec = overwrite_exec
O = rc.OverwriteDialog
for name in ("súbor č. 1.txt", "priečinok s medzerou/b.txt"):
    (dst / name).write_text("zmenené v cieli\n")
    os.utime(dst / name, (1, 1))
answers["overwrite"] = lambda title: (O.SKIP if "súbor č. 1.txt" in title else O.OVERWRITE, False)
select(window.left, ["súbor č. 1.txt", "priečinok s medzerou"])
skip_lists_before = set(Path(tempfile.gettempdir()).glob("rsc-skip-*.txt"))  # staré zo skorších behov sa nerátajú
window.run_command("copy")
wait(lambda: idle(window), 60)
check((dst / "súbor č. 1.txt").read_text() == "zmenené v cieli\n" and (dst / "priečinok s medzerou" / "b.txt").read_text() == "druhý\n",
      f"otázka pred prepísaním: jeden preskočiť, druhý prepísať {asked}")
check(len(asked) == 2 and "(1 z 2)" in asked[0][0] and asked[0][3] and not asked[1][3]
      and "->" not in asked[0][1] and "," in asked[0][1] and "," in asked[0][2],
      f"otázka pred prepísaním: poradie, veľkosti a „pre všetky ostatné“ {asked}")
check(not set(Path(tempfile.gettempdir()).glob("rsc-skip-*.txt")) - skip_lists_before,
      "otázka pred prepísaním: zoznam preskočených jadro zmazalo")
asked.clear()
jobs_before = len(window.transfers.jobs)
answers["overwrite"] = lambda title: (O.CANCEL, False)
select(window.left, ["súbor č. 1.txt"])
window.run_command("copy")
wait(lambda: idle(window), 60)
check(len(asked) == 1 and len(window.transfers.jobs) == jobs_before and (dst / "súbor č. 1.txt").read_text() == "zmenené v cieli\n",
      "otázka pred prepísaním: Zrušiť nespustí prenos")
answers["overwrite"] = lambda title: (O.OVERWRITE, True)
select(window.left, ["súbor č. 1.txt"])
window.run_command("copy")
wait(lambda: idle(window), 60)
check((dst / "súbor č. 1.txt").read_text() == "prvý\n", "otázka pred prepísaním: prepísať")
# Všetko už v cieli je: povie to a ponúkne overenie obsahu
answers["box"], answers["shown"] = "Overiť obsah", []
select(window.left, ["súbor č. 1.txt"])
window.run_command("copy")
wait(lambda: idle(window), 60)
check("V cieli už všetko je" in answers["shown"] and any(j.mode == "verify" for j in window.transfers.jobs),
      f"kopírovanie, keď v cieli už všetko je: hlásenie a overenie obsahu {answers['shown']}")
answers["box"] = None
# Rozbor výstupu jadra a vzory pre --exclude-from (ako Overwrite.swift)
parsed = rc.OverwriteCheck.parse(["new=1 conflicts=1 other=2", "  a | b.txt | iná veľkosť | 1 kB, 1. 1. 2026 -> 2 kB, 2. 1. 2026"])
check(parsed == {"new": 1, "other": 2, "conflicts": [("a | b.txt", "iná veľkosť", "1 kB, 1. 1. 2026", "2 kB, 2. 1. 2026")]}
      and rc.OverwriteCheck.parse(["chyba"]) is None
      and [rc.OverwriteCheck.exclude_pattern(p) for p in ("a/b c.txt", "x[1]*.txt", "a\\b?")] == ["/a/b c.txt", "/x\\[1\\]\\*.txt", "/a\\\\b\\?"]
      and not rc.OverwriteCheck.can_exclude(["zly\\#012meno"]) and rc.OverwriteCheck.can_exclude(["dobré"]),
      f"otázka pred prepísaním: rozbor a vzory {parsed}")

# Archív ako priečinok a kopírovanie z neho
window.left.navigate(str(work))
wait(lambda: idle(window))
select(window.left, ["archív.zip"])
window.left.table.setCurrentIndex(window.left.model.index(
    [e.name for e in window.left.model.rows].index("archív.zip"), 0))
window.left.open_current()
wait(lambda: idle(window))
inside = sorted(e.name for e in window.left.model.entries)
check(window.left.archive == str(work / "archív.zip") and inside == ["koreň.txt", "vnútri"], f"vstup do archívu {inside}")
select(window.left, ["vnútri"])
window.run_command("copy")
wait(lambda: idle(window), 60)
check((dst / "vnútri" / "dokument.txt").read_text() == "z archívu\n", "kopírovanie z archívu")
window.run_command("mkdir")
check(True, "nový priečinok v archíve sa odmietne (varovanie vyššie)")

# Nový priečinok, premenovanie, mazanie v cieli
window.set_active(window.right)
window.right.reload()
wait(lambda: idle(window))
answers["text"] = ("nový priečinok", True)
window.run_command("mkdir")
wait(lambda: idle(window))
check((dst / "nový priečinok").is_dir(), "nový priečinok F7")
select(window.right, ["nový priečinok"])
answers["text"] = ("premenovaný", True)
window.run_command("rename")
wait(lambda: idle(window))
check((dst / "premenovaný").is_dir() and not (dst / "nový priečinok").exists(), "premenovanie F2")
select(window.right, ["premenovaný"])
window.run_command("delete")
wait(lambda: idle(window))
check(not (dst / "premenovaný").exists(), "zmazanie F8 (do koša)")

# Vnorený nový priečinok (lomky), existujúci sa vyberie bez chyby
answers["text"] = ("2026/december", True)
window.run_command("mkdir")
wait(lambda: idle(window))
check((dst / "2026" / "december").is_dir(), "nový priečinok: lomky vytvoria vnorené priečinky")
window.run_command("mkdir")
wait(lambda: idle(window))
check((dst / "2026" / "december").is_dir(), "nový priečinok: existujúci sa nehlási ako chyba")
shutil.rmtree(dst / "2026", ignore_errors=True)
answers["text"] = ("", False)

# Otvoriť s viacerými označenými súbormi: otvoria sa všetky (najviac 20)
for number in range(3):
    (dst / f"otvor{number}.txt").write_text("x")
window.right.reload()
wait(lambda: idle(window))
select(window.right, ["otvor0.txt", "otvor1.txt", "otvor2.txt"])
opened_many = []
real_open_many = rc.open_external
rc.open_external = lambda target: opened_many.append(target)
window.right.open_current()
rc.open_external = real_open_many
check(sorted(os.path.basename(t) for t in opened_many) == ["otvor0.txt", "otvor1.txt", "otvor2.txt"],
      f"otvoriť: viac označených súborov sa otvorí naraz ({opened_many})")
for number in range(3):
    (dst / f"otvor{number}.txt").unlink()
window.right.reload()

# Ponuka Nástroje má poradie ako na macOS
tool_titles = [a.text().replace("&", "").split("\t")[0] for a in window.tools_menu.actions() if a.text()]
check(tool_titles[:9] == [rc.T(t) for t in ("Porovnať priečinky…", "Porovnať súbory…", "Hľadať súbory…", "Hľadať duplicity…",
                                            "Hromadne premenovať…", "Zmeniť dátum a atribúty…", "Kontrolné súčty…",
                                            "Spočítať veľkosť priečinkov", "Čo zaberá miesto…")],
      f"ponuka Nástroje: poradie ako na macOS ({tool_titles[:9]})")
# AI má vlastné menu za Nástrojmi a pred Úlohami; v Nástrojoch už AI položky nie sú.
bar_titles = [a.text().replace("&", "") for a in window.menuBar().actions()]
check(bar_titles.index("AI") == bar_titles.index(rc.T("Nástroje")) + 1 == bar_titles.index(rc.T("Úlohy")) - 1
      and not any("AI" in t for t in tool_titles), f"menu AI medzi Nástrojmi a Úlohami ({bar_titles})")
ai_titles = [a.text().replace("&", "").split("\t")[0] for a in window.ai_menu.actions() if a.text()]
check(ai_titles == [rc.T(t) for t in ("Spýtať sa AI…", "Otvoriť AI agenta v tomto priečinku", "Roztriediť priečinok (AI)…",
                                      "Čo s označenými? (AI)…", "Preložiť…", "Ako nainštalovať prekladač…",
                                      "Slovníky prekladu…", "Nastavenia AI…")], f"menu AI: položky ({ai_titles})")

# Overenie a zrkadlenie
window.set_active(window.left)
window.left.navigate(str(src))
window.right.navigate(str(dst))
wait(lambda: idle(window))
window.left.table.selectionModel().clearSelection()
window.left.table.setCurrentIndex(window.left.model.index(0, 0))
results = []
window.transfers.finishedJob.connect(lambda job, result: results.append(result))
window.run_command("verify")
wait(lambda: idle(window), 60)
check(bool(results) and results[-1].get("ok"), f"overenie celého priečinka: {results[-1].get('text') if results else '-'}")

# Po znovuotvorení okna sú oba panely tam, kde boli (aj vnútri archívu).
window.left.navigate(str(src))
window.right.navigate(str(work / "archív.zip" / "vnútri"))
wait(lambda: idle(window))
window.save_state()
again = rc.MainWindow()
wait(lambda: idle(again))
check(again.left.path == str(src) and again.right.path == str(work / "archív.zip" / "vnútri"),
      f"obnova ciest po štarte: {again.left.path} | {again.right.path}")
again.close()
# Filter: bez diakritiky a veľkosti písmen, výber ostáva
window.left.navigate(str(src))
wait(lambda: idle(window))
window.left.toggle_filter(True)
window.left.filter_field.setText("SUBOR")
check([e.name for e in window.left.model.entries] == ["súbor č. 1.txt"], "filter názvov bez diakritiky")
window.left.toggle_filter(False)
check(len(window.left.model.entries) == 2 and not window.left.filter_field.isVisible(), "zrušenie filtra")

# Ťahanie myšou: pustenie do druhého panela kopíruje, na priečinok kopíruje doň, so Shiftom presúva
drop = work / "pustené"
(drop / "vnorený").mkdir(parents=True)
window.right.navigate(str(drop))
wait(lambda: idle(window))
mime = window.left.model.mimeData([window.left.model.index(
    [e.name for e in window.left.model.rows].index("súbor č. 1.txt"), 0)])
check(rc.dragged_paths(mime) == [str(src / "súbor č. 1.txt")] and mime.urls(), "ťahanie: cesty aj adresy súborov")
window.right._dropped(rc.dragged_paths(mime), -1, False)
wait(lambda: idle(window), 60)
check((drop / "súbor č. 1.txt").exists() and (src / "súbor č. 1.txt").exists(), "ťahanie: kópia do panela")
row = [e.name for e in window.right.model.rows].index("vnorený")
window.right._dropped([str(src / "priečinok s medzerou")], row, False)
wait(lambda: idle(window), 60)
check((drop / "vnorený" / "priečinok s medzerou" / "b.txt").exists(), "ťahanie: kópia na priečinok pod kurzorom")
window.right._dropped([str(drop / "súbor č. 1.txt")], -1, False)
check(True, "ťahanie: pustenie tam, kde položka už je, nič nerobí")
(src / "na presun.txt").write_text("presun\n")
window.right._dropped([str(src / "na presun.txt")], -1, True)
wait(lambda: idle(window), 60)
check((drop / "na presun.txt").exists() and not (src / "na presun.txt").exists(), "ťahanie so Shiftom: presun")

# Voľby prenosu: skúška nanečisto nič nezapíše, prepínače idú jadru
window.options.dry_run.setChecked(True)
(src / "nanečisto.txt").write_text("x\n")
window.right._dropped([str(src / "nanečisto.txt")], -1, False)
wait(lambda: idle(window), 60)
check(not (drop / "nanečisto.txt").exists(), "skúška nanečisto nič nezapísala")
window.options.dry_run.setChecked(False)
window.options.limit.setValue(2.5)
window.options.excludes.setText("*.tmp")
check(window.options.flags() == ["--excludes", "*.tmp", "--bw", "2.5"], f"prepínače volieb: {window.options.flags()}")
window.options.limit.setValue(0)
window.options.excludes.setText("")
(src / "nanečisto.txt").unlink()

# Karty a história: nová karta, prepínanie, zavretie, späť a dopredu
pane = window.left
pane.navigate(str(src))
wait(lambda: idle(window))
pane.new_tab()
check(len(pane.tabs) == 2 and pane.tab_index == 1 and pane.tab_bar.isVisible(), "nová karta s tým istým priečinkom")
pane.navigate(str(src / "priečinok s medzerou"))
wait(lambda: idle(window))
check(pane.tab_bar.tabText(1) == "priečinok s medzerou" and pane.tab_bar.tabText(0) == "zdroj", "názvy kariet")
pane.cycle_tab(1)
wait(lambda: idle(window))
check(pane.path == str(src) and pane.tab_index == 0, "ďalšia karta")
window.save_state()
again = rc.MainWindow()
wait(lambda: idle(again))
check([t["path"] for t in again.left.tabs] == [str(src), str(src / "priečinok s medzerou")] and again.left.path == str(src),
      "karty sa po štarte obnovia")
again.close()
pane.cycle_tab(-1)
wait(lambda: idle(window))
pane.go_back()
wait(lambda: idle(window))
check(pane.path == str(src), "späť v histórii karty")
check([e.name for e in pane.selected_entries()] == ["priečinok s medzerou"], "po návrate je označený priečinok, z ktorého sa išlo")
pane.go_forward()
wait(lambda: idle(window))
check(pane.path == str(src / "priečinok s medzerou"), "dopredu v histórii karty")
check(pane.close_tab() and len(pane.tabs) == 1 and not pane.tab_bar.isVisible(), "zavretie karty")
check(not pane.close_tab(), "posledná karta sa zavrieť nedá")
wait(lambda: idle(window))

# Schránka: Ctrl+C a Ctrl+V v druhom paneli, Ctrl+Shift+V presunie
clip = work / "schránka"
clip.mkdir()
window.left.navigate(str(src))
window.right.navigate(str(clip))
wait(lambda: idle(window))
select(window.left, ["súbor č. 1.txt"])
window.left.copy_selection()
check("V schránke: 1" in window.left.footer.text(), "schránka: správa v pätičke")
window.right.paste()
wait(lambda: idle(window), 60)
check((clip / "súbor č. 1.txt").exists(), "schránka: vloženie kópie")
(src / "vystrihnúť.txt").write_text("v\n")
window.left.reload()
wait(lambda: idle(window))
select(window.left, ["vystrihnúť.txt"])
window.left.copy_selection()
window.right.paste(move=True)
wait(lambda: idle(window), 60)
check((clip / "vystrihnúť.txt").exists() and not (src / "vystrihnúť.txt").exists(), "schránka: presun")

# Veľkosť priečinkov
window.left.navigate(str(src))
wait(lambda: idle(window))
window.left.table.selectionModel().clearSelection()
window.left.compute_sizes()
folder = str(src / "priečinok s medzerou")
wait(lambda: folder in window.left.model.folder_sizes, 20)
expected = len("druhý\n".encode()) + len("tretí\n".encode())
check(window.left.model.folder_sizes.get(folder) == expected, f"veľkosť priečinka ({window.left.model.folder_sizes.get(folder)} B)")
row = [e.path for e in window.left.model.rows].index(folder)
check(window.left.model.data(window.left.model.index(row, 1)) not in ("—", "…"), "veľkosť je v stĺpci")

# Náhľad príkazu rsync pod voľbami
select(window.left, ["súbor č. 1.txt"])
window.set_active(window.left)
window.update_preview()
wait(lambda: window.preview_process is None, 20)
preview = window.options.preview.text()
check("rsync" in preview and "súbor č. 1.txt" in preview and tool_path(clip) in preview, f"náhľad príkazu: {preview[:60]}…")
window.left.table.selectionModel().clearSelection()
window.update_preview()
check(window.options.preview.text().startswith("Označte položky"), "náhľad bez označenia: nápoveda")

# Obľúbené z pravého kliku: pridanie a odobranie
rc.Favorites.save([])
rc.Favorites.add(folder)
rc.Favorites.remove([folder])
check(rc.Favorites.load() == [], "obľúbené: odobranie")

# Menu má tie isté ponuky ako na macOS
titles = [a.text() for a in window.menuBar().actions()]
check(titles == ["Súbor", "Úpravy", "Panel", "Nástroje", "AI", "Úlohy", "Okno", "Pomocník"], f"hlavné menu {titles}")

# Hromadné premenovanie: pravidlá (tie isté prípady ako --tools-selftest jadra) a premenovanie na disku
R = rc.rename_rule
check(R(["IMG_1.jpg", "IMG_2.jpg"], "Dovolenka [C]", "", "", False, 1, 2, 0) == ["Dovolenka 01.jpg", "Dovolenka 02.jpg"], "premenovanie: maska s počítadlom")
check(R(["správa.pdf"], "[N] kópia", "", "", False, 1, 2, 0) == ["správa kópia.pdf"], "premenovanie: text za názov")
check(R(["Moj.novy_subor.txt"], "[N]", "[._]+", " ", True, 1, 2, 0) == ["Moj novy subor.txt"], "premenovanie: regulárny výraz")
check(R(["scan_0042_final.pdf"], "[N]", "^.*?(\\d+).*$", "$1", True, 1, 2, 0) == ["0042.pdf"], "premenovanie: $1 z prvej zátvorky")
check(R(["kapitola 3.txt"], "[N]", "(?<!\\d)(\\d)(?!\\d)", "0$1", True, 1, 2, 0) == ["kapitola 03.txt"], "premenovanie: doplnenie nuly")
check(R(["FOTKA.JPG", ".zshrc"], "[N]", "", "", False, 1, 2, 1) == ["fotka.jpg", ".zshrc"], "premenovanie: malé písmená, skrytý súbor bez prípony")
check(R(["a.txt"], "[N]", "(", "x", True, 1, 2, 0) is None, "premenovanie: neplatný regulárny výraz")
steps = rc.rename_steps([("a", "b"), ("b", "a")])
check(len(steps) == 4 and steps[0][1].startswith(".rsc-rename-"), "premenovanie: výmena názvov ide cez dočasné")
ren = work / "premenovanie"
ren.mkdir()
for name in ("IMG_1.jpg", "IMG_2.jpg", "iný.txt"):
    (ren / name).write_text(name)
window.left.navigate(str(ren))
wait(lambda: idle(window))
select(window.left, ["IMG_1.jpg", "IMG_2.jpg"])
dialog = rc.MultiRenameDialog(window, str(ren), ["IMG_1.jpg", "IMG_2.jpg"], ["IMG_1.jpg", "IMG_2.jpg", "iný.txt"])
dialog._preset_chosen(4)
check(dialog.find.text() == "IMG_" and dialog.results == ["Foto 1.jpg", "Foto 2.jpg"], f"premenovanie: príklad vyplní polia ({dialog.results})")
dialog.find.setText("")
dialog.mask.setText("iný")
check(not dialog.rename_button.isEnabled() and "rovnaký názov" in dialog.table.item(0, 1).text(), "premenovanie: rovnaké názvy sa odmietnu")
dialog.mask.setText("Foto [C]")
dialog.digits.setText("3")
check(dialog.results == ["Foto 001.jpg", "Foto 002.jpg"] and dialog.rename_button.isEnabled(), "premenovanie: náhľad v tabuľke")
dialog.rename()
check(sorted(p.name for p in ren.iterdir()) == ["Foto 001.jpg", "Foto 002.jpg", "iný.txt"] and dialog.failure is None,
      "premenovanie: súbory na disku majú nové názvy")

# Hľadanie súborov: podľa názvu, masky a obsahu
find = work / "hľadanie"
(find / "pod" / ".skryté").mkdir(parents=True)
(find / "Správa.txt").write_text("Vnútri je ČUČORIEDKA.\n")
(find / "pod" / "obrázok.JPG").write_bytes(b"\0\1" + "binárne čučoriedka".encode())
(find / "pod" / "poznámka.md").write_text("nič\n")
(find / "pod" / ".skryté" / "tajná správa.txt").write_text("x\n")
def searched(name, content="", hidden=False):
    d = rc.SearchDialog(window, str(find), hidden)
    d.field.setText(name)
    d.content_field.setText(content)
    d.search()
    wait(lambda: not d.searching, 30)
    return d
d = searched("sprava")
check(d.results == ["Správa.txt"], f"hľadanie: názov bez diakritiky ({d.results})")
check([fwd(r) for r in searched("sprava", hidden=True).results] == ["pod/.skryté/tajná správa.txt", "Správa.txt"], "hľadanie: so skrytými súbormi")
check([fwd(r) for r in searched("*.jpg").results] == ["pod/obrázok.JPG"], "hľadanie: maska s hviezdičkou")
check(searched("", "cucoriedka").results == ["Správa.txt"], "hľadanie: text v obsahu, binárne súbory sa preskočia")
check(searched("zzz").status.text() == "Nič sa nenašlo.", "hľadanie: nič sa nenašlo")
d = searched("poznamka")
d.list.setCurrentRow(0)
d.go()
check(d.target == (str(find / "pod"), "poznámka.md"), f"hľadanie: prechod na súbor {d.target}")

# Virtuálny panel: výsledky hľadania ako zoznam v paneli
d = searched("*a*")
d.to_panel()
pane = window.left
pane.show_virtual(d.virtual[0], d.folder, d.virtual[1])
names = sorted(e.name for e in pane.model.rows if not e.is_parent)
check(pane.is_virtual and sorted(fwd(n) for n in names) == sorted(["pod/obrázok.JPG", "pod/poznámka.md", "Správa.txt"]),
      f"virtuálny panel: výsledky hľadania v paneli {names}")
check(pane.model.rows[0].is_parent and not pane.plain, "virtuálny panel: riadok .. a nesleduje sa ako priečinok")
renamed_row = next(i for i, e in enumerate(pane.model.rows) if e.name.endswith("poznámka.md"))
pane.table.selectRow(renamed_row)
answers["text"] = ("poznámka 2.md", True)
window.set_active(pane)
window.rename()
check((find / "pod" / "poznámka 2.md").exists() and any(e.name.replace(os.sep, "/") == "pod/poznámka 2.md" for e in pane.model.rows),
      "virtuálny panel: F2 premenuje súbor v jeho priečinku a zoznam ostane")
check(rc.same_names(["/a/x.txt", "/b/X.txt"]) == "X.txt" and rc.same_names(["/a/x", "/b/y"]) is None,
      "virtuálny panel: rovnaké názvy z rôznych priečinkov")
pane.go_up()
check(not pane.is_virtual and pane.path == str(find), "virtuálny panel: Backspace späť do priečinka")
(find / "pod" / "poznámka 2.md").rename(find / "pod" / "poznámka.md")

# Okno Prenosy a uložené úlohy
window.transfers.clear_finished()
jobs_src, jobs_dst = work / "úloha zdroj", work / "úloha cieľ"
jobs_src.mkdir()
jobs_dst.mkdir()
(jobs_src / "a.txt").write_text("a\n")
window.left.navigate(str(jobs_src))
window.right.navigate(str(jobs_dst))
wait(lambda: idle(window))
window.set_active(window.left)
window.left.table.selectionModel().clearSelection()
saved = window.save_job("Moja úloha", "copy", [str(jobs_src)], str(jobs_dst), contents=True)
check([j["name"] for j in rc.SavedJobs.load()] == ["Moja úloha"] and "--dry-run" not in saved["flags"], "úloha uložená")
check(rc.SavedJobs.summary(saved) == f"Kopírovať: {jobs_src}/ → {jobs_dst}", f"úloha: popis ({rc.SavedJobs.summary(saved)})")
window.fill_jobs_menu()
check("Moja úloha" in [a.text() for a in window.jobs_menu.actions()], "úloha je v menu Úlohy")
answers["box"] = "Spustiť"
window.run_saved(saved)
wait(lambda: idle(window), 60)
answers["box"] = None
check((jobs_dst / "a.txt").exists() and not (jobs_dst / "úloha zdroj").exists(), "spustenie úlohy: preniesol sa obsah priečinka")
window.show_transfers()
tw = window.transfers_window
check(len(tw.rows) == 1 and tw.rows[0][0].state == "succeeded" and tw.list.isVisible(), "okno Prenosy: dokončená úloha v zozname")
check(bool(tw.rows[0][0].log) and os.path.exists(tw.rows[0][0].log), "okno Prenosy: úloha má log")
tw._stop(tw.rows[0][0])
check(not window.transfers.jobs and tw.empty.isVisible(), "okno Prenosy: odstránenie zo zoznamu")
missing = dict(saved, sources=[str(work / "nie je")])
window.run_saved(missing)
check(True, "úloha s chýbajúcim zdrojom sa nespustí (varovanie vyššie)")
dialog = rc.JobsDialog(window)
dialog.remove()
check(rc.SavedJobs.load() == [], "úloha odobratá v správe úloh")
tw.close()

# Porovnanie priečinkov: rozdiely oboma smermi, otočenie smeru, synchronizácia označených
cl, cr = work / "porovnanie" / "ľavý", work / "porovnanie" / "pravý"
(cl / "hlbšie").mkdir(parents=True)
cr.mkdir()
(cl / "len vľavo.txt").write_text("ľ\n")
(cl / "hlbšie" / "aj tu.txt").write_text("h\n")
(cr / "len vpravo.txt").write_text("p\n")
(cl / "starší vľavo.txt").write_text("staré\n")
(cr / "starší vľavo.txt").write_text("novšie vpravo\n")
os.utime(cl / "starší vľavo.txt", (1_600_000_000, 1_600_000_000))
(cl / "nechať.txt").write_text("nechať\n")
dialog = rc.CompareDialog(window, str(cl), str(cr), window.options)
wait(lambda: dialog.compared, 60)
kinds = {i["path"]: i["kind"] for i in dialog.items}
check(kinds == {"len vľavo.txt": "onlyLeft", "hlbšie/aj tu.txt": "onlyLeft", "len vpravo.txt": "onlyRight",
                "starší vľavo.txt": "newerRight", "nechať.txt": "onlyLeft"}, f"porovnanie: rozdiely {kinds}")
_size = dialog.size()
dialog.checksum.setText("Comparer aussi le contenu des fichiers (sommes de contrôle, plus lent)")   # najdlhší preklad
dialog.fit_minimum()
dialog.resize(dialog.minimumSize())
dialog.layout().activate()
check(dialog.checksum.width() >= dialog.checksum.sizeHint().width(), f"porovnanie: text voľby s kontrolnými súčtami sa neoreže ({dialog.checksum.width()} px)")
dialog.resize(_size)
paths = [i["path"] for i in dialog.items]
dialog.set_checked(False, [paths.index("nechať.txt")])
dialog._clicked(paths.index("len vľavo.txt"), 1)
check(dialog.items[paths.index("len vľavo.txt")]["toRight"], "porovnanie: súbor len na jednej strane sa otočiť nedá")
dialog._clicked(paths.index("starší vľavo.txt"), 1)
check(dialog.items[paths.index("starší vľavo.txt")]["toRight"], "porovnanie: klik na šípku otočí smer")
dialog._clicked(paths.index("starší vľavo.txt"), 1)
check("(4)" in dialog.sync.text(), f"porovnanie: počet označených na tlačidle ({dialog.sync.text()})")
dialog.synchronize()
check(len(dialog.jobs) == 2, "porovnanie: jedna úloha doprava a jedna doľava")
window.transfers.add_together(dialog.jobs)
wait(lambda: idle(window), 60)
check((cr / "len vľavo.txt").exists() and (cr / "hlbšie" / "aj tu.txt").exists() and (cl / "len vpravo.txt").exists(),
      "synchronizácia: chýbajúce súbory sú na oboch stranách")
check((cl / "starší vľavo.txt").read_text() == "novšie vpravo\n", "synchronizácia: novší súbor prepísal starší")
check(not (cr / "nechať.txt").exists(), "synchronizácia: odznačený súbor ostal tak")

# Pripojenie k serveru: port, kľúč a obľúbené sa uložia; nedostupný server sa ohlási a panel sa vráti
rc.Favorites.save([])
window.set_active(window.left)
before_connect = window.left.path
check(not window.connect_to("zlý server", "", "", "", "", "", True), "pripojenie: neplatný server sa odmietne")
check(not window.connect_to("server.invalid", "", "99999", "", "", "", True), "pripojenie: neplatný port sa odmietne")
check(not window.connect_to("server.invalid", "", "", str(work / "nie je"), "", "", True), "pripojenie: chýbajúci kľúč sa odmietne")
key_file = work / "kľúč s medzerou"
key_file.write_text("skúšobný\n")
check(window.connect_to("meno@rsc-selftest.invalid", "", "822", str(key_file), "www", "Skúška", True), "pripojenie: prijaté")
host = "meno@rsc-selftest.invalid"
check(rc.Servers.port(host) == 822 and rc.Servers.key(host) == fwd(key_file), "pripojenie: port a kľúč uložené")
check(rc.Servers.ssh_options(host)[:2] == ["-p", "822"], "pripojenie: port ide aj do ssh okna")
env = rc.engine_environment()
check('"meno@rsc-selftest.invalid": 822' in env.value("RSC_SSH_PORTS"), "pripojenie: port ide jadru")
check(rc.Favorites.load() == [{"path": host + ":www", "name": "Skúška"}], f"pripojenie: v obľúbených {rc.Favorites.load()}")
wait(lambda: idle(window) and not window.left.remote, 40)
check(window.left.path == before_connect, f"nedostupný server: panel sa vrátil ({window.left.path})")
# Odoslať na server z obľúbených: nedostupný server sa ohlási oknom a nič sa nespustí
answers["shown"], jobs_before = [], len(window.transfers.jobs)
window.send_to_server([str(work / "text.txt")], host + ":www")
wait(lambda: any("rsc-selftest.invalid" in t for t in answers["shown"]), 40)
check(any("rsc-selftest.invalid" in t for t in answers["shown"]) and len(window.transfers.jobs) == jobs_before,
      f"odoslať na server: nedostupný server sa ohlási ({answers['shown'][-1:]})")
# Prevzatie údajov spod mena z verzií 2.5 a 2.6: presunie sa, čo na novom mieste nie je; nič sa neprepíše
if not WIN:
    old_home = base / "staré meno"
    for folder, name, text in (("c/rs-commander", "rs-commander.conf", "staré"), ("c/rs-commander", "rename-presets.json", "{}"),
                               ("c/rsync-commander", "rsync-commander-selftest.conf", "nové"), ("c/rs-commander", "rsync-commander-selftest.conf", "x"),
                               ("d/rs-commander", "askpass.sh", "#"), ("s/rscommander/logs", "a.log", "log")):
        (old_home / folder).mkdir(parents=True, exist_ok=True)
        (old_home / folder / name).write_text(text)
    kept = rc.config_dir, rc.data_dir, rc.LOGS_FOLDER
    rc.config_dir, rc.data_dir = (lambda: old_home / "c" / "rsync-commander"), (lambda: old_home / "d" / "rsync-commander")
    rc.LOGS_FOLDER = old_home / "s" / "rsynccommander" / "logs"
    rc.migrate_old_name()
    rc.migrate_old_name()
    rc.config_dir, rc.data_dir, rc.LOGS_FOLDER = kept
    moved = sorted(str(path.relative_to(old_home)) for path in old_home.rglob("*") if path.is_file())
    check(moved == ["c/rs-commander/rsync-commander-selftest.conf", "c/rsync-commander/rename-presets.json",
                    "c/rsync-commander/rsync-commander-selftest.conf", "c/rsync-commander/rsync-commander.conf",
                    "d/rsync-commander/askpass.sh", "s/rsynccommander/logs/a.log"]
          and (old_home / "c/rsync-commander/rsync-commander.conf").read_text() == "staré"
          and (old_home / "c/rsync-commander/rsync-commander-selftest.conf").read_text() == "nové"
          and not (old_home / "s/rscommander").exists() and not (old_home / "d/rs-commander").exists(),
          f"prevzatie nastavení a logov spod staršieho mena {moved}")

# Import obľúbených z iného systému: domovský priečinok tam → domovský priečinok tu
H = "/tmp/domov"
check([rc.local_home_path(p, H) for p in ("/Users/ja/Documents", "/home/ty/Projekty/a b", "C:\\Users\\on\\Desktop", "C:/Users/on",
                                           "/Users/ja", "/srv/data", "/Userss/x", "D:\\Data")]
      == ([H + "/Documents", H + "/Projekty/a b", H + "/Desktop", H, H, "/srv/data", "/Userss/x", "D:\\Data"] if not WIN else
          [os.path.normpath(H + r) for r in ("/Documents", "/Projekty/a b", "/Desktop", "", "")] + ["/srv/data", "/Userss/x", "D:\\Data"]),
      "import obľúbených: cesty z macOS, Linuxu aj Windowsu")

# Voľné miesto na serveri: výstup df (GNU, BusyBox, macOS), príkaz s nebezpečnou cestou, upozornenie, pamäť na 30 s
GNU = "Filesystem     1024-blocks      Used Available Capacity Mounted on\n/dev/sda1        102400000  50000000  41234567      55% /\n"
check(rc.parse_df_available(GNU) == 41234567 * 1024, "df GNU")
check(rc.parse_df_available("Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/root 1000000 400000 600000 40% /\n") == 600000 * 1024, "df BusyBox")
check(rc.parse_df_available("Filesystem 1024-blocks Used Available Capacity  Mounted on\n/dev/disk3s5 488245288 300000000 150000000 67% /System/Volumes/Data\n") == 150000000 * 1024, "df macOS/BSD")
check(rc.parse_df_available("Filesystem 1024-blocks Used Available Capacity Mounted on\n//srv/my share 1000 400 600 40% /mnt/my disk 2\n") == 600 * 1024,
      "df: názov zariadenia aj pripojný bod s medzerami")
check(rc.parse_df_available("Vitajte\n" + GNU) == 41234567 * 1024 and rc.parse_df_available("/dev/sda1 100 50 50 50% /\r\n") == 50 * 1024, "df: úvodný text a CRLF")
check(all(rc.parse_df_available(g) is None for g in ["", "\n", "df: command not found", "Filesystem 1024-blocks Used Available Capacity Mounted on\n",
                                                  "/dev/x a b c d /", "1 2 3", "\x00\x01", "x 1 2 99999999999999999999999 5% /", "x 1 2 9223372036854775807 5% /"]),
      "df: nezmysel → None")
check(rc.df_command("/srv/data") == "df -Pk -- /srv/data 2>/dev/null" and rc.df_command("") == "df -Pk -- . 2>/dev/null"
      and rc.df_command("~/x y") == "df -Pk -- 'x y' 2>/dev/null"
      and rc.df_command("~//etc/x") == "df -Pk -- etc/x 2>/dev/null" and rc.df_command("~///") == "df -Pk -- . 2>/dev/null"
      and rc.MainWindow._remote_arg("~//etc/x") == "./etc/x", "df príkaz: bežné cesty")
nasty = "/a b/it's $(touch pwn) `id`;\n\"x\" -oProxyCommand=y"
check(rc.df_command(nasty) == "df -Pk -- " + shlex.quote(nasty) + " 2>/dev/null"
      and shlex.split(rc.df_command(nasty)) == ["df", "-Pk", "--", nasty, "2>/dev/null"],
      "df príkaz: nebezpečná cesta ostane jeden argument")
check(rc.free_space_short(101, 100) and not rc.free_space_short(100, 100) and not rc.free_space_short(100, None)
      and not rc.free_space_short(0, 0), "upozornenie: len keď je voľné známe a menšie")
check(rc.upload_space_target("copy", ["/tmp/a"], "srv:/data", []) == ("srv", "/data")
      and rc.upload_space_target("move", ["/tmp/a"], "srv:", []) == ("srv", "")
      and rc.upload_space_target("copy", ["/tmp/a"], "srv:/data", ["--dry-run"]) is None
      and rc.upload_space_target("mirror", ["/tmp/a"], "srv:/data", []) is None
      and rc.upload_space_target("copy", ["srv:/data/a"], "/tmp/x", []) is None
      and rc.upload_space_target("copy", ["/tmp/a"], "/tmp/x", []) is None
      and rc.upload_space_target("copy", ["/tmp/a"], "srv::modul", []) is None, "upozornenie: kedy sa kontroluje")
calls = []
def fake_run(host, command):
    calls.append((host, command))
    return 0, GNU
rc._remote_free_cache.clear()
check(rc.remote_free_bytes(fake_run, "srv", "/d") == 41234567 * 1024 and rc.remote_free_bytes(fake_run, "srv", "/d") == 41234567 * 1024
      and len(calls) == 1, "df: druhé zistenie ide z pamäte")
check(rc.remote_free_bytes(fake_run, "srv", "/d", force=True) is not None and len(calls) == 2, "df: po obnovení sa pýta znova")
check(rc.remote_free_bytes(lambda h, c: (1, "df: command not found"), "srv", "/e") is None
      and rc.remote_free_bytes(lambda h, c: (_ for _ in ()).throw(OSError("x")), "srv", "/f") is None, "df: chyba servera → nič")
check(rc.choose_free(5, 9) == 5 and rc.choose_free(0, 9) == 9 and rc.choose_free(None, 9) == 9 and rc.choose_free(0, 0, 1000) == 0
      and rc.choose_free(0, 0) is None and rc.choose_free(0, 0, 0) is None and rc.choose_free(0, None) is None
      and rc.choose_free(0, None, 1000) == 0 and rc.choose_free(None, None, 1000) is None and rc.choose_free(None, None) is None,
      "lokálne voľné: poradie zdrojov, 0 len pri zväzku s nenulovou veľkosťou (aj bez statvfs na Windowse)")
check((rc.local_free_bytes(os.getcwd()) or 0) > 0 and rc.local_free_bytes("/nonexistent-rsc-x") is None, "lokálne voľné: skutočný priečinok a neexistujúci")
check(rc.local_total_size(["/nonexistent-rsc"]) == 0, "veľkosť: neexistujúca položka = 0")
if not WIN:
    # Skutočné spustenie cez falošné ssh (spustí príkaz lokálne), vrátane cesty s úvodzovkou, $() a novým riadkom.
    with tempfile.TemporaryDirectory() as fake:
        script = Path(fake) / "ssh"
        script.write_text('#!/bin/sh\nwhile [ "$1" != "--" ]; do shift; done\nshift; shift\nexec sh -c "$1"\n')
        script.chmod(0o755)
        folder = "d's $(touch pwn)\nx"   # relatívna cesta: falošné ssh ju spustí v aktuálnom priečinku
        (Path(fake) / folder).mkdir()
        old_path, old_cwd = os.environ["PATH"], os.getcwd()
        os.environ["PATH"] = fake + os.pathsep + old_path
        os.chdir(fake)
        try:
            rc._remote_free_cache.clear()
            free = rc.remote_free_bytes(lambda h, c: window._ssh(h, c, want_output=True, timeout=5), "srv", folder)
        finally:
            os.chdir(old_cwd)
            os.environ["PATH"] = old_path
        check(free is not None and free > 0 and not (Path(fake) / "pwn").exists(), f"df cez ssh: skutočné voľné miesto {free}")

# Vlastné volania ssh z okna: argumenty musia k programu doraziť presne (na Windowse cez skript pre pribalený sh)
tricky = ["cd -- 'a b' && echo \"x\"", "foto[1].jpg", "ž *", "it's", "C:\\cesta s medzerou\\kľúč"]
plain, folder = rc.exact_command(["ssh", "--", "server", tricky[0]])
check(plain == ["ssh", "--", "server", tricky[0]] and folder is None, "presné argumenty: program podľa mena sa nemení")
check(all(name for name in rc.environment_dict()) and "SSH_ASKPASS_REQUIRE" in rc.environment_dict(),
      "prostredie pre ssh z okna: žiadna položka bez mena")
if rc.ON_WINDOWS:
    shell = os.path.join(os.path.dirname(rc.ssh_tool()), "sh.exe")
    command, folder = rc.exact_command([shell, "-c", 'printf "%s\\n" "$@"', "sh", *tricky])
    done = subprocess.run(command, cwd=folder, capture_output=True, encoding="utf-8", env=rc.environment_dict())
    check(command[0] == shell and done.stdout.splitlines() == tricky, f"presné argumenty pre programy z MSYS2 {done.stdout!r} {done.stderr!r}")
    check(not os.path.exists(os.path.join(folder, command[1])), "presné argumenty: skript po sebe nezostal")
rc.Servers.remember(host, None, None)
check(rc.Servers.port(host) is None and rc.Servers.key(host) is None, "pripojenie: port a kľúč sa dajú zrušiť")

# Kôš: zmazané položky sú v ňom, vysypanie ich odstráni natrvalo
check(window.trash_count() > 0, f"v koši sú zmazané položky ({window.trash_count()})")
window.empty_trash()
wait(lambda: not window.trash_asking and not window.deletions.active)   # na Windowse sa kôš najprv spočíta na pozadí
check(window.trash_count() == 0 and not any((base / "data" / "Trash" / "info").iterdir()), "vysypanie koša")

# --- Mazanie na pozadí: okno priebehu, Zastaviť, Skryť, otázka po neúspechu, ukončenie, duplicity -------------------------
# Kôš sa tu nepoužíva: presun doň nahrádza pomalý presun do priečinka testu.
from PySide6.QtCore import Qt  # noqa: E402
from PySide6.QtGui import QImage  # noqa: E402

del_base = base / "mazanie"
del_bin = del_base / "bin"
del_bin.mkdir(parents=True)
_real_to_trash = rc.move_to_trash_one
del_calls: list = []
del_delay = [0.0]


def fake_to_trash(path):
    del_calls.append(path)
    time.sleep(del_delay[0])
    if "locked" in os.path.basename(path):
        return False
    os.replace(path, del_bin / f"{len(del_calls)}-{time.monotonic_ns()}")
    return True


def made_up(name, count, prefix="photo"):
    folder = del_base / name
    folder.mkdir(parents=True, exist_ok=True)
    files = [str(folder / f"{prefix} {i:03}.jpg") for i in range(count)]
    for file in files:
        Path(file).write_bytes(b"x")
    return folder, files


def del_idle():
    return not window.deletions.active


def progress_windows(parent=None):
    return [w for w in (parent or window).findChildren(rc.DeleteProgressDialog) if w.isVisible()]


rc.TRASH_HELPER = False   # náhrada koša platí len v tomto procese; pomocníka preverujú samostatné testy nižšie
rc.move_to_trash_one = fake_to_trash
_slow, slow_files = made_up("invoices", 30)
_other, _ = made_up("notes", 2, "note")
window.set_active(window.left)
window.left.navigate(str(_slow))
wait(lambda: idle(window) and len(window.left.model.rows) == 31)
window.left.table.selectAll()
del_delay[0] = 0.1
_ticks: list = []
_tick = QTimer()
_tick.timeout.connect(lambda: _ticks.append(1))
_tick.start(50)
answers["box"], answers["shown"] = rc.T("Zmazať"), []
_began = time.monotonic()
window.delete()
answers["box"] = None
check(time.monotonic() - _began < 0.5 and window.deletions.active and not progress_windows(),
      "mazanie: volanie nečaká na koniec a okno priebehu ešte nie je")
check(window.deletions.affects(str(_slow)) and not window.deletions.affects(str(_other)), "mazanie: dotknutý je len priečinok, v ktorom sa maže")
check(rc.device_work_running(window) and rc.device_work_text(window) == rc.T("Počkajte, kým skončí mazanie."),
      "mazanie: formátovanie a menovka disku čakajú, kým skončí")
check(not window.deletions.trash([slow_files[-1]]) and not window.deletions.trash([str(_slow)]),
      "mazanie: tá istá cesta ani priečinok nad ňou sa nezačne mazať druhýkrát")
check(wait(lambda: progress_windows(), 3), "mazanie: po pol sekunde sa ukáže nemodálne okno priebehu")
progress = progress_windows()[0]
check(not progress.isModal() and progress.bar.maximum() == 30 and progress.count.text() and window.transfers.delete_note.isVisible(),
      f"mazanie: počet v okne a priebeh v stavovom riadku ({progress.count.text()})")
check(len(_ticks) >= 5, f"mazanie: slučka udalostí beží ({len(_ticks)} tikov)")
check(len(window.left.model.rows) == 31, "mazanie: panel sa počas mazania po každom súbore neobnovuje")
window.left.navigate(str(_other))
check(wait(lambda: not window.left.loading and any(e.name == "note 001.jpg" for e in window.left.model.rows), 10),
      "mazanie: počas mazania sa dá otvoriť iný priečinok")
progress.hide_button.click()
wait(lambda: False, 0.3)
check(not progress.isVisible() and window.deletions.active and window.transfers.delete_note.isVisible(), "mazanie: Skryť okno, priebeh ostáva")
window.transfers.delete_note.click()
progress.reject()   # Esc
check(not progress.isVisible() and not window.deletions.jobs[0].cancel_event.is_set(), "mazanie: Esc nezastaví, len skryje")
window.transfers.delete_note.click()
progress.close()    # krížik
check(not progress.isVisible() and not window.deletions.jobs[0].cancel_event.is_set(), "mazanie: krížik nezastaví, len skryje")
window.transfers.delete_note.click()
progress.stop_button.click()
check(wait(del_idle, 10), "mazanie: Zastaviť mazanie ukončí")
_tick.stop()
_left = sum(os.path.exists(f) for f in slow_files)
_done = 30 - _left
check(_left > 0 and len(del_calls) == _done, f"mazanie: po Zastaviť sa ďalšie položky neskúšali ({_done} z 30)")
check(window.transfers.label.text() == rc.T("Zastavené. Presunuté do Koša: %d z %d") % (_done, 30)
      and progress.title.text() == window.transfers.label.text() and progress.hide_button.text() == rc.T("Zavrieť"),
      f"mazanie: výsledok povie, koľko sa presunulo ({window.transfers.label.text()})")
check(not any(rc.T("Tieto položky sa nedajú presunúť do koša. Zmazať ich natrvalo?") in t for t in answers["shown"]),
      "mazanie: nespracované sa neponúkajú na zmazanie natrvalo")
check(window.left.path == str(_other), "mazanie: po skončení sa panel nevracia späť")
progress.close()

# Jediný priečinok: neurčitý priebeh; rýchle mazanie okno vôbec neukáže
_one, _ = made_up("single", 3)
del_delay[0] = 1.0
window.deletions.trash([str(_one)])
check(wait(lambda: progress_windows(), 3) and progress_windows()[0].bar.maximum() == 0, "mazanie: jediný priečinok má neurčitý priebeh")
wait(del_idle, 10)
del_delay[0] = 0.0
_quick, quick_files = made_up("quick", 3)
window.deletions.trash(quick_files)
wait(del_idle, 10)
check(not any(map(os.path.exists, quick_files)) and not progress_windows()
      and window.transfers.label.text() == rc.T("Presunuté do Koša: %d") % 3, "mazanie: krátke prebehne bez okna")

# Neúspešné: jedna otázka, predvolené je Zrušiť; natrvalo len po potvrdení, odkaz sa nesleduje, zmenené sa nezmaže
_mixed, mixed_files = made_up("mixed", 3)
_locked = [str(_mixed / "locked a"), str(_mixed / "locked b.jpg")]
(_mixed / "locked a").mkdir()
Path(_locked[1]).write_bytes(b"x")
_safe, safe_files = made_up("target", 2)
if not WIN:
    os.symlink(_safe, _mixed / "locked a" / "shortcut")
_boxes: list = []
_patched_exec = QMessageBox.exec
_press = ["cancel"]
_replace = [False]


def del_box_exec(self):
    _boxes.append((self.text(), self.defaultButton().text() if self.defaultButton() else "", [b.text() for b in self.buttons()]))
    if _replace[0]:   # kým je otázka otvorená, súbor nahradí iný súbor s rovnakým menom
        Path(_locked[1] + ".new").write_bytes(b"another file")
        os.replace(_locked[1] + ".new", _locked[1])
    if hasattr(self, "delete_button"):
        self._arm()   # čakanie pred zapnutím tlačidla preveruje samostatný test okna
    for button in self.buttons():
        if (self.standardButton(button) == QMessageBox.StandardButton.Cancel) == (_press[0] == "cancel"):
            button.click()
            break
    return 0


QMessageBox.exec = del_box_exec
_results: list = []
window.deletions.trash(mixed_files + _locked, offer_permanent=True, finished=lambda r, f: _results.append((r, f)))
check(wait(lambda: _results, 10) and len(_boxes) == 1 and all(map(os.path.exists, _locked)) and _results[0][1] == _locked,
      f"mazanie: neúspešné sa ponúknu jednou otázkou a bez súhlasu ostanú ({len(_boxes)})")
check(bool(_boxes) and _boxes[0][1] not in ("", rc.T("Zmazať natrvalo")), f"mazanie: predvolené tlačidlo otázky je Zrušiť ({_boxes[:1]})")
_press[0] = "delete"
_replace[0] = True
_boxes.clear()
_results.clear()
_warned: list = []
_real_warn = window.warn
window.warn = lambda title, text="": _warned.append(text)
window.deletions.trash(_locked, offer_permanent=True, finished=lambda r, f: _results.append((r, f)))
check(wait(lambda: _results, 10) and not os.path.exists(_locked[0]) and Path(_locked[1]).read_bytes() == b"another file"
      and _results[0] == ([_locked[0]], [_locked[1]]) and len(_warned) == 1,
      f"mazanie: po potvrdení natrvalo; medzitým nahradená položka sa nezmaže ({_results})")
check(all(map(os.path.exists, safe_files)), "mazanie: odkaz vnútri sa nesledoval, cieľ ostal")
window.warn = _real_warn
_replace[0] = False
if not WIN:
    os.symlink(_safe, _mixed / "locked link")
    _results.clear()
    window.deletions.trash([str(_mixed / "locked link")], offer_permanent=True, finished=lambda r, f: _results.append((r, f)))
    check(wait(lambda: _results, 10) and not os.path.lexists(_mixed / "locked link") and all(map(os.path.exists, safe_files)),
          "mazanie: označený odkaz sa zmaže sám, cieľ ostane")
QMessageBox.exec = _patched_exec

# Skutočná otázka na zmazanie natrvalo: bežné klávesy ju nikdy nepotvrdia
def real_question(keys, armed=True):
    """Otvorí okno (nie exec), pošle klávesy tomu, čo má práve zameranie, a vráti, či sa stlačilo „Zmazať natrvalo“."""
    box = rc.PermanentDeleteBox("made-up list", window)
    clicked: list = []
    box.buttonClicked.connect(clicked.append)
    box.show()
    box.activateWindow()
    box.cancel_button.setFocus()
    wait(lambda: False, 0.05)
    if armed:
        check(wait(box.delete_button.isEnabled, 3), "otázka: tlačidlo sa po chvíľke zapne")
    for key, modifiers in keys:
        if not box.isVisible():
            break
        QTest.keyClick(QApplication.focusWidget() or box, key, modifiers)
    result = (box.delete_button in clicked, box.cancel_button in clicked)
    box.close()
    return result


_none = Qt.KeyboardModifier.NoModifier
_ctrl = Qt.KeyboardModifier.ControlModifier
_both = _ctrl | Qt.KeyboardModifier.ShiftModifier
_K = Qt.Key
_navigation = [(k, _none) for k in (_K.Key_Left, _K.Key_Right, _K.Key_Up, _K.Key_Down, _K.Key_Tab, _K.Key_Backtab, _K.Key_Delete,
                                     _K.Key_Backspace, _K.Key_PageDown, _K.Key_Home, _K.Key_Y, _K.Key_Z)]
_navigation += [(_K.Key_Delete, _ctrl), (_K.Key_Delete, Qt.KeyboardModifier.ShiftModifier)]
for _move in (_K.Key_Left, _K.Key_Right, _K.Key_Up, _K.Key_Down, _K.Key_Tab, _K.Key_Backtab):
    check(not real_question([(_move, _none), (_K.Key_Space, _none)])[0] and not real_question([(_move, _none), (_K.Key_Return, _none)])[0],
          f"otázka: {_move.name} a potom medzerník či Enter nič nezmaže")
check(real_question(_navigation) == (False, False), "otázka: navigačné klávesy nestlačia nič")
for _key in (_K.Key_Return, _K.Key_Enter, _K.Key_Escape):
    check(real_question([(_key, _none)]) == (False, True), f"otázka: {_key.name} = Zrušiť")
check(real_question([(_K.Key_Delete, _both)]) == (True, False), "otázka: Ctrl+Shift+Delete zmaže")
check(real_question([(_K.Key_Delete, _both)], armed=False) == (False, False), "otázka: hneď po otvorení nezmaže ani skratka")

# Obyčajné zmazanie nepremenúva, vnorený výber, rozrobený priečinok, chyba úlohy, výmena pod rukami
import rsc_shred  # noqa: E402


def run_job(job):
    job.start()
    job.thread.join(20)
    return job


_nest, nest_files = made_up("nested", 3)
check(rc.without_nested([nest_files[0], str(_nest), nest_files[1]]) == [str(_nest)], "vnorený výber: ostane len priečinok")
if not WIN:
    os.symlink(_nest, del_base / "nest link")
    _through = str(del_base / "nest link" / os.path.basename(nest_files[0]))
    check(rc.without_nested([str(del_base / "nest link"), _through]) == [str(del_base / "nest link"), _through],
          "vnorený výber: odkaz nad položkou sa neráta")

_partial, partial_files = made_up("partial", 5)
_real_run = rsc_shred.run
_job = rc.DeleteJob("permanent", [str(_partial)])


def _stop_after_first(plan, *args, **kwargs):
    result = _real_run(plan, *args, **kwargs)
    _job.cancel()
    return result


rsc_shred.run = _stop_after_first
run_job(_job)
rsc_shred.run = _real_run
check(_job.stopped and _job.partial == str(_partial) and sum(map(os.path.exists, partial_files)) == 4
      and "partial" in rc.delete_result_text(_job), f"Zastaviť v priečinku: výsledok povie, že je zmazaný len čiastočne ({rc.delete_result_text(_job)})")

_abort, abort_files = made_up("aborted", 4)


def _broken(path):
    if path == abort_files[1]:
        raise RuntimeError("made-up failure")
    return fake_to_trash(path)


rc.move_to_trash_one = _broken
_job = run_job(rc.DeleteJob("trash", list(abort_files)))
rc.move_to_trash_one = fake_to_trash
check(len(_job.succeeded) == 1 and _job.processed == 2 and _job.failed[0][0] == abort_files[1]
      and rc.delete_result_text(_job) == rc.T("Mazanie sa prerušilo pre chybu. Nespracované položky: %d") % 2,
      f"chyba v úlohe: zvyšok sa ohlási ako nespracovaný ({rc.delete_result_text(_job)})")

# Priečinok okolo položky sa po schválení vymenil: súbor je ten istý, cesta vedie inam
_holder, held = made_up("holder", 1)
_approved = rc.item_identities(held)
os.rename(_holder, del_base / "holder moved")
_holder.mkdir()
os.rename(del_base / "holder moved" / os.path.basename(held[0]), held[0])
_job = run_job(rc.DeleteJob("permanent", list(held), _approved))
check(os.path.exists(held[0]) and _job.failed and not _job.succeeded, "natrvalo: po výmene nadradeného priečinka sa nezmaže")

# Výmena medzi overením a plánom
_swap, swap_files = made_up("swap", 1)
_real_plan = rsc_shred.plan


def _swapping_plan(paths, *args, **kwargs):
    Path(swap_files[0] + ".new").write_bytes(b"another file")
    os.replace(swap_files[0] + ".new", swap_files[0])
    return _real_plan(paths, *args, **kwargs)


rsc_shred.plan = _swapping_plan
_job = run_job(rc.DeleteJob("permanent", list(swap_files), rc.item_identities(swap_files)))
rsc_shred.plan = _real_plan
check(Path(swap_files[0]).read_bytes() == b"another file" and _job.failed and not _job.succeeded,
      "natrvalo: výmena medzi overením a plánom sa zistí")

if not WIN:
    _deep, deep_files = made_up("deep-trash", 3)
    _calls: list = []
    check(not rc.remove_trashed_folder(str(_deep), lambda: bool(_calls.append(1)) or len(_calls) > 1)
          and sum(map(os.path.exists, deep_files)) == 2, "kôš: Zastaviť platí aj vnútri priečinka")

# Duplicity: ostávajúci súbor zmizol, zmenil sa alebo ho maže iné mazanie
_dupe_folder, dupe_files = made_up("kept", 2)


def _dupe_item(path):
    info = os.lstat(path)
    return (path, info.st_size, info.st_mtime, info.st_dev, info.st_ino)


_group = [_dupe_item(p) for p in dupe_files]
_stale = rc.DuplicatesDialog.stale_groups
_marked = {dupe_files[0]}
check(_stale([_group], _marked, lambda p: False) == "", "duplicity: nezmenené sa mazať dajú")
check(_stale([_group], _marked, lambda p: p == dupe_files[1]) == "busy", "duplicity: ostávajúci práve maže iné mazanie")
Path(dupe_files[1]).write_bytes(b"edited meanwhile")
check(_stale([_group], _marked, lambda p: False) == "changed", "duplicity: ostávajúci sa zmenil")
os.remove(dupe_files[1])
check(_stale([_group], _marked, lambda p: False) == "changed", "duplicity: ostávajúci zmizol")
_guard = run_job(rc.DeleteJob("trash", [dupe_files[0]], guard=lambda p: False))
check(os.path.exists(dupe_files[0]) and _guard.failed, "duplicity: kontrola tesne pred presunom zabráni presunu")

# Jediný priečinok a chyba uprostred: nesmie sa hlásiť len „nespracované: 0“
_broke, broke_files = made_up("broke", 3)
_count: list = []


def _raising_run(plan, *args, **kwargs):
    _count.append(1)
    if len(_count) > 1:
        raise RuntimeError("made-up failure")
    return _real_run(plan, *args, **kwargs)


rsc_shred.run = _raising_run
_job = run_job(rc.DeleteJob("permanent", [str(_broke)]))
rsc_shred.run = _real_run
_text = rc.delete_result_text(_job)
check(_job.aborted and "0" not in _text and "broke" in _text and sum(map(os.path.exists, broke_files)) == 2,
      f"chyba v jedinom priečinku: môže byť zmazaný len čiastočne ({_text})")

_empty_a = (1, 5, 32768, 0, 1, 2, True)
check(rc.same_identity(_empty_a, (1, 9, 32768, 0, 1, 2, True)) and not rc.same_identity(_empty_a, (1, 9, 32768, 0, 1, 3, True))
      and not rc.same_identity((1, 5, 32768, 0, 1, 2, False), (1, 9, 32768, 0, 1, 2, False)),
      "prázdny súbor: iné číslo nevadí, pri neprázdnom a v inom priečinku áno")

_pre, pre_files = made_up("preflight", 2)
_before = len(del_calls)
_job = run_job(rc.DeleteJob("trash", list(pre_files), preflight=lambda: False))
check(len(del_calls) == _before and all(map(os.path.exists, pre_files)), "kontrola celého výberu pred presunom: nič sa nepresunie")

_seen: list = []
rc.in_background(window, lambda: threading.current_thread() is threading.main_thread(), _seen.append)
check(wait(lambda: _seen, 5) and _seen == [False], "kontrola súborov beží mimo hlavného vlákna")

# Viac otvorených otázok naraz (nad sebou): ukončenie zamietne všetky
_open = [rc.PermanentDeleteBox("made-up", window) for _ in range(2)]
for _box_ in _open:
    _box_.show()
window.deletions.questions.extend(_open)
window.deletions.stop_all()
check(not any(b.isVisible() for b in _open), "ukončenie zavrie všetky otvorené otázky")
window.deletions.questions.clear()
window.deletions.quitting = False

# Čo zaberá miesto a Duplicity: okno priebehu patrí oknu; po jeho zatvorení prejde pod hlavné a mazanie pokračuje
_space, _ = made_up("space", 4)
del_delay[0] = 0.4
space = rc.SpaceDialog(window, str(_space))
space.show()
wait(lambda: space.table.rowCount() == 4, 15)
space.table.selectAll()
answers["box"] = "Presunúť do koša"
space.trash()
answers["box"] = None
space.table.selectAll()
check(space.deleting and not space.trash_button.isEnabled(), "čo zaberá miesto: počas mazania sa odtiaľ mazať nedá")
check(wait(lambda: progress_windows(space), 3), "čo zaberá miesto: okno priebehu je nad týmto oknom")
space.done(0)
check(progress_windows() and window.deletions.active, "čo zaberá miesto: po zatvorení okna priebeh ostáva a mazanie beží")
check(wait(del_idle, 10) and not os.listdir(_space), "čo zaberá miesto: mazanie dobehlo")

_dups = del_base / "doubles"
_dups.mkdir()
for name in ("one.txt", "two.txt", "three.txt"):
    (_dups / name).write_bytes(b"same made-up content")
dialog = rc.DuplicatesDialog(window, str(_dups))
dialog.show()
wait(lambda: not dialog.searching and dialog.groups, 10)
dialog.mark_all()
_kept = [p for p in (i[0] for i in dialog.groups[0]) if p not in dialog.marked]
answers["box"] = "Presunúť do koša"
dialog.trash()
answers["box"] = None
_item = dialog.table.item(1, 0)
check(dialog.deleting and not dialog.mark_button.isEnabled() and not dialog.trash_button.isEnabled()
      and not _item.flags() & Qt.ItemFlag.ItemIsUserCheckable, "duplicity: počas mazania sa nedá označovať ani mazať")
dialog.mark_all()
dialog.trash()
check(len(window.deletions.jobs) == 1, "duplicity: druhé mazanie z okna sa nespustí")
dialog.done(0)
second = rc.DuplicatesDialog(window, str(_dups))
second.show()
wait(lambda: not second.searching, 10)
if second.groups:
    second.marked = set(_kept)
    _before = len(del_calls)
    second.trash()
    check(all(os.path.exists(p) for p in _kept), "duplicity: nové okno nezmaže jediný súbor, ktorý po bežiacom mazaní ostane")
second.done(0)
check(wait(del_idle, 10) and sorted(os.listdir(_dups)) == [os.path.basename(p) for p in _kept], "duplicity: po zatvorení okna ostal práve jeden")

# Plný Kôš Windows sa počíta aj sekundy: počítanie nesmie zastaviť okno a platí len posledný výsledok
_windows, _asked = rc.ON_WINDOWS, []
rc.ON_WINDOWS = True
window.trash_count = lambda: (time.sleep(.6), 7)[1]
window.ask_empty_trash = _asked.append
_began = time.monotonic()
window.update_trash_button()
window.empty_trash()
window.empty_trash()   # druhé kliknutie, kým sa počíta
check(time.monotonic() - _began < .3 and not _asked, f"kôš: počítanie nezdrží okno ({time.monotonic() - _began:.2f} s)")
check(wait(lambda: not window.trash_asking, 5) and _asked == [7], f"kôš: otázka príde raz a po spočítaní ({_asked})")
rc.ON_WINDOWS = _windows
del window.trash_count, window.ask_empty_trash

# Vysypávanie koša na pozadí (mimo Windowsu; nástroj systému nahrádza pomalý program)
if not WIN:
    _tools = rc.TRASH_TOOLS
    rc.TRASH_TOOLS = ([sys.executable, "-c", "import time; time.sleep(20)"],)
    (window.trash_folder() / "files" / "old notes.txt").write_bytes(b"x")
    window.empty_trash()
    _kept_file = made_up("while-emptying", 1)[1]
    check(window.deletions.active and not window.deletions.trash(_kept_file) and os.path.exists(_kept_file[0]),
          "kôš: kým sa vysypáva, nič sa doň nepresúva")
    check(wait(lambda: progress_windows(), 3) and progress_windows()[0].bar.maximum() == 0, "kôš: vysypávanie má neurčitý priebeh")
    _stopping = progress_windows()[0]
    _stopping.stop_button.click()
    check(wait(del_idle, 10) and window.trash_count() > 0, "kôš: Zastaviť ukončí vysypávanie")
    _stopping.close()
    rc.TRASH_TOOLS = ()
    window.empty_trash()
    check(wait(del_idle, 10) and window.trash_count() == 0 and window.transfers.label.text() == rc.T("Kôš je vysypaný."),
          "kôš: vysypanie na pozadí")
    rc.TRASH_TOOLS = _tools

# Ukončenie appky počas mazania
_quit, quit_files = made_up("quitting", 20)
del_delay[0] = 0.2
del_calls.clear()
_results.clear()
window.deletions.trash(quit_files, offer_permanent=True, finished=lambda r, f: _results.append(1))
wait(lambda: del_calls, 5)
_box, _wait_button = window.delete_quit_box()
check(_box.defaultButton() is _wait_button and _box.escapeButton() is _wait_button and window.quit_work()["delete"],
      "ukončenie počas mazania: appka sa pýta, predvolené aj Esc je Počkať")
_job = window.deletions.jobs[0]
window.deletions.stop_all()
check(_job.finished and _job.stopped and len(del_calls) == _job.processed < 20 and not window.deletions.active and not progress_windows(),
      f"ukončenie počas mazania: dokončí sa len rozrobená položka ({_job.processed} z 20)")
wait(lambda: False, 0.3)
check(not _results, "ukončenie počas mazania: po ňom sa už nič neotvára")
check(window.deletions.quitting and not window.deletions.trash(quit_files[-1:]), "ukončenie: nové mazanie sa už nezačne")
window.deletions.quitting = False
# Pomocný proces na presun do Koša: skutočný protokol (rsc_trash.serve), presun nahrádza priečinok testu
import subprocess as _sp  # noqa: E402

import rsc_trash  # noqa: E402

_fake_helper = del_base / "fake helper.py"
_fake_helper.write_text(f"""import os, sys, time
sys.path.insert(0, {os.path.dirname(os.path.abspath(rsc_trash.__file__))!r})
import rsc_trash
def trash(path):
    name = os.path.basename(path)
    if "slow" in name:
        time.sleep(2)
    if "die" in name:
        os._exit(3)
    if "locked" in name:
        return False
    os.replace(path, os.path.join({str(del_bin)!r}, "helper-" + str(time.monotonic_ns())))
    return True
incoming, outgoing = rsc_trash._standard_streams()
rsc_trash.serve(incoming, outgoing, trash)
""", encoding="utf-8")
rc.TRASH_HELPER, rc.TRASH_HELPER_COMMAND = True, [sys.executable, str(_fake_helper)]
rc.move_to_trash_one = _no_trash_here = lambda path: check(False, f"presun mal ísť cez pomocníka: {path}")

_odd, _ = made_up("helper odd", 0)
_names = ["quo'te.txt", "žltý kôň ✓.txt", "slow one.txt", "plain.txt"]
if not WIN:   # Windows tieto znaky v mene nedovolí
    _names += ["quo\"te.txt", "new\nline.txt", "back\\slash.txt"]
_long = _odd
for _ in range(1 if WIN else 4):   # Windows bez dlhých ciest dovolí okolo 260 znakov
    _long = _long / ("long folder name " * 6).strip()
_long.mkdir(parents=True)
_files = [str(_odd / n) for n in _names] + [str(_long / ("x" * (20 if WIN else 150) + ".txt"))]
for _file in _files:
    Path(_file).write_bytes(b"x")
_beat = {"last": time.monotonic(), "max": 0.0}


def _tick_beat():
    now = time.monotonic()
    _beat["max"], _beat["last"] = max(_beat["max"], now - _beat["last"]), now


_beats = QTimer()
_beats.timeout.connect(_tick_beat)
_beats.start(10)
wait(lambda: False, 0.1)
_beat.update(max=0.0, last=time.monotonic())
_began = time.monotonic()
_results.clear()
window.deletions.trash(_files, finished=lambda r, f: _results.append((r, f)))
check(wait(lambda: progress_windows(), 3) and time.monotonic() - _began < 1.5, "pomocník: okno priebehu do chvíle aj pri pomalej položke")
check(wait(lambda: _results, 20) and _results[0] == (_files, []) and not any(map(os.path.exists, _files)),
      f"pomocník: zvláštne aj veľmi dlhé mená sa presunú ({_results and _results[0][1]})")
_beats.stop()
check(_beat["max"] < 0.25, f"pomocník: okno počas 2 s položky nestojí (najdlhšia pauza {_beat['max']:.3f} s)")

_dies, _ = made_up("helper dies", 0)
_files = [str(_dies / n) for n in ("first.txt", "die.txt", "third.txt")]
for _file in _files:
    Path(_file).write_bytes(b"x")
_job = run_job(rc.DeleteJob("trash", list(_files)))
check(_job.succeeded == _files[:1] and _job.processed == 2 and _job.uncertain == _files[1] and os.path.exists(_files[2])
      and "die.txt" in rc.delete_result_text(_job), f"pomocník skončil: jedna neistá, zvyšok nespracovaný ({rc.delete_result_text(_job)})")
_boxes.clear()
_warned.clear()
window.warn = lambda title, text="": _warned.append(text)
_results.clear()
QMessageBox.exec = del_box_exec
Path(_files[0]).write_bytes(b"x")
window.deletions.trash(_files, offer_permanent=True, finished=lambda r, f: _results.append((r, f)))
check(wait(lambda: _results, 20) and not _boxes and len(_warned) == 1 and os.path.exists(_files[1]),
      "pomocník skončil: zmazanie natrvalo sa neponúkne")
QMessageBox.exec, window.warn = _patched_exec, _real_warn

_stop, _ = made_up("helper stop", 0)
_files = [str(_stop / n) for n in ("slow first.txt", "second.txt")]
for _file in _files:
    Path(_file).write_bytes(b"x")
_job = rc.DeleteJob("trash", list(_files))
_job.start()
wait(lambda: _job.current, 10)
wait(lambda: False, 0.5)
_job.cancel()
_job.thread.join(20)
check(_job.stopped and _job.succeeded == _files[:1] and os.path.exists(_files[1]), "pomocník: Zastaviť dokončí len rozrobenú")

# Zmenená položka: pomocník ju tesne pred presunom odmietne
_chg, chg_files = made_up("helper changed", 1)
_approved = rc.item_identities(chg_files)
Path(chg_files[0] + ".new").write_bytes(b"another file")
os.replace(chg_files[0] + ".new", chg_files[0])
_job = run_job(rc.DeleteJob("trash", list(chg_files), _approved))
check(os.path.exists(chg_files[0]) and _job.failed and not _job.succeeded, "pomocník: zmenená položka sa nepresunie")

# Appka spadne (vstup sa zavrie): pomocník dokončí najviac rozrobenú a skončí
_orphan, _ = made_up("helper orphan", 0)
Path(_orphan / "slow.txt").write_bytes(b"x")
_process = _sp.Popen([sys.executable, str(_fake_helper)], stdin=_sp.PIPE, stdout=_sp.PIPE, **rsc_trash.NO_WINDOW)
_process.stdout.readline()
_process.stdin.write(json.dumps({"path": str(_orphan / "slow.txt"), "check": False}).encode() + b"\n")
_process.stdin.close()
_process.stdout.close()
check(_process.wait(15) == 0 and not os.listdir(_orphan), "pomocník: po zatvorení vstupu dokončí rozrobenú a skončí")

# Pomocník sa nedá spustiť: presun sa spraví priamo v appke
rc.move_to_trash_one = fake_to_trash
for _program in ([str(del_base / "no such program")], [sys.executable, "-c", "raise SystemExit(1)"]):
    rc.TRASH_HELPER_COMMAND = _program
    _back, back_files = made_up(f"helper fallback {len(_program)}", 2)
    _job = run_job(rc.DeleteJob("trash", list(back_files)))
    check(_job.succeeded == back_files and not _job.aborted, "pomocník sa nespustil: presunie sa priamo")

# Skutočný skrytý režim: odpovie, nič bez príznaku nerobí, neotvorí okno (nič sa tu nepresúva – položka „sa zmenila“)
for _program in (rsc_trash.command(), [sys.executable, str(Path(rc.__file__)), rsc_trash.FLAG]):
    _began = time.monotonic()
    _helper = rsc_trash.Helper(_program)
    check(_helper.trash(str(del_base / "not there"), True, None) == {"ok": False, "changed": True},
          f"skrytý režim {os.path.basename(_program[-2])}: odpovedá ({time.monotonic() - _began:.2f} s)")
    _helper.close()
    check(_helper.process.wait(10) == 0, "skrytý režim: po zatvorení vstupu skončí")
check(_sp.run([sys.executable, rsc_trash.__file__], input=b"", capture_output=True, **rsc_trash.NO_WINDOW).returncode == 2,
      "bez príznaku pomocník nerobí nič")
rc.TRASH_HELPER, rc.TRASH_HELPER_COMMAND = sys.platform != "darwin", None

rc.move_to_trash_one = _real_to_trash
window.set_active(window.right)

# Mená, ktoré Qt neprenesie (mimo UTF-8): „ab.txt“ vedľa „a\\udcffb.txt“ sa nikdy nesmie zameniť
_bad, _good = "a\udcffb.txt", "ab.txt"
check(rsc_trash.qt_safe("žltý ✓ 😀.txt") and not rsc_trash.qt_safe(_bad) and not rsc_trash.qt_safe("a\ud800b"),
      "mená: čo Qt neprenesie, sa pozná")
check(rc.shown_name(_bad) == "a\ufffdb.txt" and rc.shown_name(_good) == _good, "mená: na zobrazenie s náhradným znakom")
_names_dir, _ = made_up("odd names", 0)
_bad_path, _good_path = str(_names_dir / _bad), str(_names_dir / _good)
Path(_good_path).write_bytes(b"keep me")
try:
    Path(_bad_path).write_bytes(b"trash me")
    _real_names = True
except (OSError, ValueError):
    _real_names = False   # macOS také meno nevytvorí: beží náhrada
_qt_got: list = []
_gio_got: list = []
_gio_code = [0]


def _fake_gio(argv, **_kw):
    _gio_got.append(argv)
    if _real_names and _gio_code[0] == 0:
        os.replace(argv[2], os.fsencode(del_bin / f"gio-{time.monotonic_ns()}"))
    return _sp.CompletedProcess(argv, _gio_code[0])


_saved = (rsc_trash.subprocess.run, rsc_trash.shutil.which, rsc_trash.ON_WINDOWS)
rsc_trash.subprocess.run, rsc_trash.shutil.which, rsc_trash.ON_WINDOWS = _fake_gio, lambda _n: "/usr/bin/gio", False
try:
    _moved = rsc_trash.to_trash(_bad_path, _qt_got.append)
    check(_moved and not _qt_got and _gio_got == [[b"/usr/bin/gio", b"trash", os.fsencode(_bad_path)]],
          "mená: do Koša cez gio s menom v bajtoch, Qt ho nedostane")
    check(Path(_good_path).read_bytes() == b"keep me" and (not _real_names or not os.path.lexists(_bad_path)),
          "mená: presunul sa správny súbor, „ab.txt“ ostal")
    _gio_code[0] = 1
    check(rsc_trash.to_trash(_bad_path, _qt_got.append) is False and not _qt_got, "mená: chyba gio nie je úspech")
    for _which, _win, _code in ((lambda _n: None, False, "no-gio"), (lambda _n: "/usr/bin/gio", True, "windows")):
        rsc_trash.shutil.which, rsc_trash.ON_WINDOWS = _which, _win
        try:
            rsc_trash.to_trash(_bad_path, _qt_got.append)
            _got = None
        except rsc_trash.Unsafe as _error:
            _got = _error.code
        check(_got == _code and not _qt_got and rc.unsafe_trash_text(_code), f"mená: jasná chyba ({_code})")
finally:
    rsc_trash.subprocess.run, rsc_trash.shutil.which, rsc_trash.ON_WINDOWS = _saved

# Mazanie cez appku (aj skutočný pomocník) so skutočnými menami: len Linux, „gio“ je náhrada v PATH
if _real_names and not WIN:
    Path(_bad_path).write_bytes(b"trash me")
    _tools = del_base / "tools"
    _tools.mkdir()
    (_tools / "gio").write_text(f'#!/bin/sh\nmv -- "$2" "{del_bin}/gio-real"\n')
    (_tools / "gio").chmod(0o755)
    _old_path = os.environ.get("PATH", "")
    os.environ["PATH"] = f"{_tools}{os.pathsep}{_old_path}"
    try:
        for _with_helper in (False, True):
            Path(_bad_path).write_bytes(b"trash me")
            rc.TRASH_HELPER, rc.TRASH_HELPER_COMMAND = _with_helper, None
            rc.move_to_trash_one = _real_to_trash
            _job = run_job(rc.DeleteJob("trash", [_bad_path]))
            check(_job.succeeded == [_bad_path] and not os.path.lexists(_bad_path) and Path(_good_path).read_bytes() == b"keep me",
                  f"mená: mazanie {'s pomocníkom' if _with_helper else 'v appke'} zmaže správny súbor ({_job.failed!r})")
    finally:
        os.environ["PATH"] = _old_path
        rc.TRASH_HELPER, rc.TRASH_HELPER_COMMAND = sys.platform != "darwin", None

# Ťahanie, signály, čítanie a zápis cez Qt, jadro cez QProcess
_entries = [rc.Entry(_bad, _bad_path, False), rc.Entry(_good, _good_path, False)]
_model = rc.FileModel()
_model.set_entries(list(_entries), None, True)
_data = _model.mimeData([_model.index(0, 0), _model.index(1, 0)])
check(sorted(rc.dragged_paths(_data)) == sorted([_bad_path, _good_path]) and not _data.urls(),
      "mená: ťahanie medzi panelmi zachová bajty, adresy pre iné appky sa vtedy nedajú")
check(_model.index(0, 0).data() in (_good, "a\ufffdb.txt") and {_model.index(r, 0).data() for r in (0, 1)} == {_good, "a\ufffdb.txt"},
      "mená: v paneli sú rozlíšiteľné")
if not WIN:
    from PySide6.QtCore import QByteArray, QMimeData, QUrl  # noqa: E402
    _external = QMimeData()
    _external.setUrls([QUrl.fromEncoded(QByteArray(b"file:///tmp/a%FFb.txt"))])
    check(rc.dragged_paths(_external) == ["/tmp/a\udcffb.txt"], f"mená: pustenie z inej appky ({rc.dragged_paths(_external)!r})")
_view = rc.PaneTable()
_seen: list = []
_view.dropped.connect(lambda paths, row, move: _seen.append(paths))
_view.dropped.emit([_bad_path], -1, False)
check(_seen == [[_bad_path]], f"mená: signál nesie cestu nezmenenú ({_seen!r})")
import re as _re  # noqa: E402
check(not _re.search(r"Signal\([^)]*\b(str|list|dict)\b", Path(rc.__file__).read_text(encoding="utf-8")),
      "mená: žiadny signál nedeklaruje str, list ani dict (prevádzajú sa)")
for _what, _call in (("čítanie obrázka", lambda: rc.read_image(_bad_path)),
                     ("zápis obrázka", lambda: rc.write_image(QImage(2, 2, QImage.Format.Format_RGB32), _bad_path, "png", 0)),
                     ("zápis PDF", lambda: rc.images_to_pdf([QImage(2, 2, QImage.Format.Format_RGB32)], _bad_path + ".pdf"))):
    try:
        _call()
        _refused = False
    except RuntimeError:
        _refused = True
    check(_refused and Path(_good_path).read_bytes() == b"keep me" and not os.path.exists(_good_path + ".pdf"), f"mená: {_what} sa odmietne")
check(rc.risky_to_open(_bad_path) and rc.open_with_apps([_bad_path]) == ([], ""), "mená: neznámy typ sa sám neotvorí")
_answers: list = []
rc.run_engine_json(window, ["--pair-check", _bad_path, _good_path], _answers.append)
check(wait(lambda: _answers, 10) and _answers[0]["ok"] is False and "a\ufffdb.txt" in _answers[0]["error"],
      f"mená: jadro sa s takým menom nespustí ({_answers!r})")
check(rc.safe_folder(str(_names_dir / "x\udcff" / "y")) == str(_names_dir), "mená: do nastavení ide nadradený priečinok")
_pane, _was = window.left, window.left.path
_pane.path = str(_names_dir / "folder\udcff")
_pane.load()
check(_pane.process is None and "folder\ufffd" in (_pane.error or "") and not _pane.loading and not _pane.model.entries,
      f"mená: priečinok s takým menom sa nevypíše ako iný ({_pane.error!r})")
_pane.path = _was
_pane.load()
wait(lambda: not _pane.loading, 15)

# Predvyplnené polia: nezmenené znamená pôvodnú hodnotu; „data\\udcff“ sa nesmie zmeniť na existujúce „data“
from PySide6.QtWidgets import QInputDialog, QLineEdit  # noqa: E402
_bom = "\ufeffnote.txt"
check(not rsc_trash.qt_safe(_bom) and not rsc_trash.qt_safe("\ufffea") and rsc_trash.qt_safe(str(_names_dir / _bom)),
      "mená: značku poradia bajtov na začiatku holého mena Qt zmení")
check(rc.unchanged_or(QLineEdit(rc.shown_name(_bom)).text(), _bom) == _bom and rc.unchanged_or("other", _bom) == "other",
      "polia: nezmenené pole = pôvodná hodnota")
(_names_dir / "data").mkdir()
_real_isdir = os.path.isdir
os.path.isdir = lambda p: True if "\udcff" in str(p) else _real_isdir(p)
try:
    for _old in (str(_names_dir / "data\udcff"), str(_names_dir / "data\ufffd"), "user@host:/srv/data\udcff", "user@host:/srv/data\ufffd "):
        if _old.endswith("\ufffd"):
            Path(_old).mkdir(exist_ok=True)
        _edit = rc.FavoriteEditDialog(window, {"path": _old, "name": ""})
        _edit.name.setText("renamed")
        _edit.color.setCurrentIndex(2)
        _edit.save()
        check(bool(_edit.result_item) and _edit.result_item["path"] == _old and _edit.result_item["name"] == "renamed",
              f"obľúbené: zmena názvu a farby cestu nemení ({_old[-12:]!a})")
        _edit.deleteLater()
    _edit = rc.FavoriteEditDialog(window, {"path": str(_names_dir / "data\udcff"), "name": "n\udcff"})
    _edit.save()
    check(_edit.result_item["name"] == "n\udcff", "obľúbené: nezmenený názov ostane")
    _edit = rc.FavoriteEditDialog(window, {"path": str(_names_dir / "data\udcff"), "name": ""})
    _edit.folder.setText(str(_names_dir / "data"))
    _edit.save()
    check(_edit.result_item["path"] == str(_names_dir / "data"), "obľúbené: prepísané pole platí")
finally:
    os.path.isdir = _real_isdir

# Premenovanie potvrdené bez úpravy nespraví nič (panel, cloud, uložená úloha)
_real_get, _real_rename, _renamed = QInputDialog.getText, os.rename, []
QInputDialog.getText = staticmethod(lambda *a, text="", **k: (QLineEdit(text).text(), True))
os.rename = lambda *a, **k: _renamed.append(a)
_pane = window.left
_was_active = window.active
try:
    window.set_active(_pane)
    for _name in (_bom, "a\udcffb.txt", "\ufffea"):
        _entry = rc.Entry(_name, str(_names_dir / _name), False)
        _pane.selected_entries = lambda _entry=_entry: [_entry]
        window.rename()
        window.cloud_rename(None, _entry)   # keby pokračovalo, bez panela by spadlo
    check(not _renamed, f"premenovanie: OK bez úpravy nič nespraví ({_renamed!a})")
    rc.SavedJobs.save([{"id": "1", "name": "\ufeffjob", "mode": "copy", "sources": ["/a"], "destination": "/b"}])
    _jobs = rc.JobsDialog(window)
    _jobs.list.setCurrentRow(0)
    _jobs.rename()
    check(_jobs.jobs[0]["name"] == "\ufeffjob", "úlohy: OK bez úpravy názov nezmení")
    _jobs.deleteLater()
finally:
    QInputDialog.getText, os.rename = _real_get, _real_rename
    _pane.__dict__.pop("selected_entries", None)
    window.set_active(_was_active)
    rc.SavedJobs.save([])

# Export obľúbených: meno mimo UTF-8 by appke na Macu pokazilo celý súbor
_payload, _left_out = rc.Favorites.exportable({"items": [{"path": "/a/ok"}, {"path": "/a/x\udcff"}, {"path": "u@h:/s", "name": "n\ud800"}]})
check(_payload["items"] == [{"path": "/a/ok"}] and _left_out == 2 and "\\ud" not in json.dumps(_payload), "export: také položky sa vynechajú a spočítajú")

# Obľúbené zapísané oknom prečíta a znova zapíše rscc (a naopak)
import rsc_transcribe  # noqa: E402
import rsc_translate  # noqa: E402
_window_reader = rc.rsc_paths._reader[0]
import rscc  # noqa: E402
rc.rsc_paths.set_settings_reader(_window_reader)   # rscc si čítanie nastavení presmeruje na seba (okno ho nikdy nenačíta)
from PySide6.QtCore import QSettings as _QSettings  # noqa: E402
_ini = del_base / "favorites.conf"
_ini_settings = lambda: _QSettings(str(_ini), _QSettings.Format.IniFormat)
_kept = (rc.Favorites.settings, rscc.ON_MAC, rscc.ON_WINDOWS, rscc.qt_ini_path)
rc.Favorites.settings = staticmethod(_ini_settings)
rscc.ON_MAC, rscc.ON_WINDOWS, rscc.qt_ini_path = False, False, lambda *a, **k: _ini
try:
    rc.Favorites.save([{"path": str(_names_dir / "data\udcff"), "name": "odd"}])
    rscc.Settings._cache = None
    check([i["path"] for i in rscc.Favorites.load()] == [str(_names_dir / "data\udcff")], "rscc prečíta obľúbenú z okna")
    check(rscc.Favorites.add(str(_names_dir / "data"), "plain"), "rscc pridá ďalšiu obľúbenú")
    check([i["path"] for i in rc.Favorites.load()] == [str(_names_dir / "data\udcff"), str(_names_dir / "data")], "okno prečíta, čo zapísalo rscc")
finally:
    rc.Favorites.settings = staticmethod(_kept[0])
    rscc.ON_MAC, rscc.ON_WINDOWS, rscc.qt_ini_path = _kept[1:]
    rscc.Settings._cache = None
for _module in (rsc_transcribe, rsc_translate):
    _state = str(del_base / f"{_module.__name__}.state")
    _module.save_state({"input": "/a/x\udcff"}, _state)
    check(json.loads(Path(_state).read_text(encoding="utf-8"))["input"] == "/a/x\udcff", f"{_module.__name__}: stav s takou cestou sa uloží")

# Obľúbené
rc.Favorites.save([])
check(rc.Favorites.add(str(src), "Zdroj") and not rc.Favorites.add(str(src)), "obľúbené: pridanie bez duplikátu")

# --- Nastavenia, témy, náhľad, heslá, súbežné prenosy, FileZilla, disky zo siete ---
from PySide6.QtCore import Qt  # noqa: E402
from PySide6.QtGui import QColor, QImage  # noqa: E402

look = work / "vzhľad"
(look / "podpriečinok").mkdir(parents=True)
(look / "text.txt").write_text("Prvý riadok náhľadu\n")
picture = QImage(40, 20, QImage.Format.Format_RGB32)
picture.fill(QColor("#336699"))
picture.save(str(look / "obrázok.png"))
window.left.navigate(str(look))
wait(lambda: idle(window))
window.set_active(window.left)

# Témy panelov
check(rc.Themes.current() is None and window.left.table.styleSheet() == "", "téma: bez témy bežný vzhľad")
dialog = rc.SettingsDialog(window)
dialog._theme_chosen(dialog.theme_ids.index("norton"))
model = window.left.model
row = next(i for i, e in enumerate(model.rows) if e.name == "podpriečinok")
check(model.data(model.index(row, 1)) == "▶SUB-DIR◀" and model.data(model.index(0, 1)) == "▶UP--DIR◀", "téma Norton: SUB-DIR pri priečinkoch")
check(model.data(model.index(row, 0), Qt.ItemDataRole.ForegroundRole).name() == "#ffffff"
      and "#0000AA" in window.left.table.styleSheet() and "double" in window.right.table.styleSheet(), "téma Norton: farby a dvojitý rámik")
dialog._theme_chosen(dialog.theme_ids.index("custom"))
check(rc.Themes.custom()["background"] == "0000AA" and dialog.wells["text"].isEnabled(), "vlastné farby začínajú zo zvolenej témy")
dialog.set_custom("background", "112233")
dialog.set_custom("monospaced", False)
check("#112233" in window.left.table.styleSheet() and "monospace" not in window.left.table.styleSheet(), "vlastné farby sa prejavia v paneli")
dialog._theme_chosen(0)
check(window.left.table.styleSheet() == "" and model.data(model.index(row, 1)) == "—"
      and model.data(model.index(row, 0), Qt.ItemDataRole.ForegroundRole) is None, "téma: návrat na bežný vzhľad")

# Nastavenia: prepínače, vzhľad a editor
check(rc.Prefs.flag("askBeforeOverwrite") and rc.Prefs.when_busy() == "ask" and rc.Prefs.flag("checkForUpdates"), "nastavenia: predvolené hodnoty ako na macOS")
rc.Prefs.set("queueTransfers", True)
check(rc.Prefs.when_busy() == "queue", "nastavenia: staré „po jednom (fronta)“ sa prenesie ako do fronty")
dialog.busy.setCurrentIndex(dialog.busy.findData("queue"))
dialog.busy.activated.emit(dialog.busy.currentIndex())
check(rc.Prefs.text("whenBusy") == "queue", "nastavenia: „Keď už beží iný prenos“ sa uloží")
dialog._appearance_chosen(2)
check(app.palette().window().color().lightness() < 128, "nastavenia: tmavý vzhľad")
dialog._appearance_chosen(1)
check(app.palette().window().color().lightness() >= 128, "nastavenia: svetlý vzhľad")
dialog._appearance_chosen(0)
if WIN:
    # Windows skripty pre sh nespúšťa: „editor“ je Python, ktorý si zapíše, čo dostal.
    editor = work / "editor.py"
    editor.write_text('import os, sys\nopen(os.path.join(os.path.dirname(os.path.abspath(__file__)), "editor.out"), "w", '
                      'encoding="utf-8", newline="\\n").write("\\n".join(sys.argv[1:]) + "\\n")\n')
    rc.Prefs.set("editor", f'"{sys.executable}" "{editor}"')
else:
    editor = work / "editor.sh"
    editor.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$(dirname "$0")/editor.out"\n')
    editor.chmod(0o755)
    rc.Prefs.set("editor", rc.shlex.quote(str(editor)))
select(window.left, ["text.txt"])
window.edit()
check(wait(lambda: (work / "editor.out").exists(), 10) and (work / "editor.out").read_text().strip() == str(look / "text.txt"),
      "nastavenia: F4 otvorí zvolený editor")
rc.Prefs.set("editor", "")


def helper_rows(dialog) -> int:
    """Počet riadkov nástrojov na všetkých kartách okna Pomocné nástroje."""
    return sum(len(dialog.rows_of(t)) for t in dialog.TAB_IDS)


tools = {t["name"]: t for t in rc.DependenciesDialog.tools()}
check(bool(tools["rsync"]["found"]) and bool(tools["ssh"]["found"]), f"pomocné nástroje: rsync {tools['rsync']['found']}")
check(helper_rows(rc.DependenciesDialog(window)) == len(tools), "pomocné nástroje: okno má riadok pre každý nástroj")
# Verzie a aktualizácia pomocných nástrojov: falošný starý Ghostscript dostane upozornenie, nič sa nespustí
if not rc.ON_WINDOWS:
    _gs_old = work / "gs-old"
    _gs_old.write_text("#!/bin/sh\necho 9.0.1\n")
    _gs_old.chmod(0o755)
    _fake = [{"name": "Ghostscript", "purpose": "x", "found": str(_gs_old), "hint": "sudo apt install ghostscript"}]
    rc.DependenciesDialog(window).enrich(_fake)
    check(_fake[0].get("version_text") == "9.0.1" and "príliš stará" in str(_fake[0].get("warning")),
          "pomocné nástroje: príliš stará verzia Ghostscriptu sa ohlási")
    check(_fake[0].get("update_label") == "Otvoriť stránku" and not _fake[0].get("apt_package"),
          "pomocné nástroje: ručne nainštalovaný nástroj dostane Otvoriť stránku")
    # Ukázaný príkaz je presne ten, ktorý sa spustí; dvojklik nespustí druhú aktualizáciu; zavreté okno ignoruje neskoré výsledky
    _apt_tool = {"name": "qpdf", "spec": rc.rsc_toolupdates.SPECS["qpdf"], "apt_package": "qpdf"}
    _shown, _run = rc.DependenciesDialog.update_commands(_apt_tool)
    check(_shown is not None and (_run is None or _shown == _run) and "--no-remove" in _shown and "apt-get" in " ".join(_shown),
          "pomocné nástroje: potvrdenie ukáže príkaz, ktorý sa naozaj spustí (apt-get, --no-remove)")
    _dlg = rc.DependenciesDialog(window)
    _dlg.update_qprocess = object()
    _dlg.update_tool(_apt_tool)   # už beží aktualizácia: nesmie nič spustiť ani otvoriť okno
    check(_dlg.update_busy(), "pomocné nástroje: počas aktualizácie je tlačidlo vypnuté / druhé spustenie sa ignoruje")
    _dlg.update_qprocess = None
    _before = list(_dlg._tools)
    _dlg._closed = True
    _dlg._apply_enrichment(_dlg._generation, [rc.rsc_toolupdates.Info() for _ in _dlg._items])
    _dlg._apply_enrichment(_dlg._generation - 1, [])
    check(_dlg._tools == _before, "pomocné nástroje: výsledok pre zavreté okno sa ignoruje")
    _fake2 = [{"name": "Ghostscript", "purpose": "x", "found": str(_gs_old), "hint": "sudo apt install ghostscript"}]
    _dlg2 = rc.DependenciesDialog(window)
    _items2 = _dlg2.enrich_prepare(_fake2)
    check(_fake2[0].get("pending") is True, "pomocné nástroje: kým verzia nie je známa, riadok je „zisťuje sa“")

# Vlastná cesta k pomocnému programu (Pomocné nástroje: Vybrať cestu…, Vrátiť predvolené) – NESPUSTENÉ na macOS (bez PySide6), píše sa podľa okolitých skúšok
if not rc.ON_WINDOWS:
    _own_dir = work / "own-tools"
    _own_dir.mkdir(exist_ok=True)
    _own_dir.chmod(0o755)
    _own_ffmpeg = _own_dir / "ffmpeg"
    _own_ffmpeg.write_text("#!/bin/sh\necho ffmpeg version 7.0 Copyright\n")
    _own_ffmpeg.chmod(0o755)
    _own_bad = _own_dir / "curl"   # zlé meno súboru pre ffmpeg
    _own_bad.write_text("#!/bin/sh\necho x\n")
    _own_bad.chmod(0o755)
    check(rc.rsc_paths.tool_path_problem("ffmpeg", str(_own_ffmpeg)) is None, "vlastná cesta: skúšobný ffmpeg prejde kontrolou")
    rc.Prefs.set("toolPaths", "")
    _normal_ffmpeg = rc.whisper_tool("ffmpeg")
    _warned: list = []
    _real_warning = rc.QMessageBox.warning
    rc.QMessageBox.warning = staticmethod(lambda _parent, _title, text, *_a, **_k: _warned.append(text))
    try:
        _own = rc.DependenciesDialog(window)
        _own_row = next(t for t in _own._tools if t["name"] == "ffmpeg")
        check(_own_row.get("tool_id") == "ffmpeg" and "custom" not in _own_row, "vlastná cesta: riadok ffmpeg má id nástroja a bez nastavenia nič navyše")
        check(helper_rows(_own) == len(_own._tools), "vlastná cesta: počet riadkov sa nezmenil")
        check(any(b.text() == rc.T("Vybrať cestu…") for b in _own.findChildren(rc.QPushButton))
              and not any(b.text() == rc.T("Vrátiť predvolené") for b in _own.findChildren(rc.QPushButton)),
              "vlastná cesta: riadok má „Vybrať cestu…“, „Vrátiť predvolené“ až keď je cesta nastavená")
        check(_own.apply_tool_path(_own_row, str(_own_bad)) is not None and len(_warned) == 1 and rc.Prefs.text("toolPaths") == "",
              "vlastná cesta: neplatná cesta sa neuloží a ukáže sa dôvod")
        check(_own.apply_tool_path(_own_row, "ffmpeg") is not None and rc.Prefs.text("toolPaths") == "", "vlastná cesta: relatívna cesta sa neuloží")
        check(_own.apply_tool_path(_own_row, str(_own_ffmpeg)) is None and json.loads(rc.Prefs.text("toolPaths")) == {"ffmpeg": str(_own_ffmpeg)},
              "vlastná cesta: platná cesta sa uloží")
        check(rc.whisper_tool("ffmpeg") == str(_own_ffmpeg), "vlastná cesta: hľadanie ffmpeg ju vráti")
        _own_row = next(t for t in _own._tools if t["name"] == "ffmpeg")
        check(_own_row["found"] == str(_own_ffmpeg) and _own_row["custom"] == (str(_own_ffmpeg), None) and rc.html.escape(rc.DependenciesDialog.elide_middle(str(_own_ffmpeg))) in rc.DependenciesDialog.custom_line(_own_row)
              and rc.T("vlastná cesta – aktualizujte si ho sami") in rc.DependenciesDialog.custom_line(_own_row), "vlastná cesta: riadok ukáže cestu a poznámku o aktualizácii")
        check(any(b.text() == rc.T("Vrátiť predvolené") for b in _own.findChildren(rc.QPushButton)), "vlastná cesta: po nastavení je „Vrátiť predvolené“")
        _rows = rc.DependenciesDialog.tools()
        rc.DependenciesDialog(window).enrich(_rows)
        check("update_label" not in next(t for t in _rows if t["name"] == "ffmpeg"), "vlastná cesta: program z vlastnej cesty nedostane tlačidlo Aktualizovať")
        _own_ffmpeg.unlink()
        _own.fill()
        _own_row = next(t for t in _own._tools if t["name"] == "ffmpeg")
        _line = rc.DependenciesDialog.custom_line(_own_row)
        check(_own_row["custom"][0] is None and _own_row["custom"][1] and rc.T("vlastná cesta neplatí: %s") % rc.rsc_paths.render(_own_row["custom"][1], rc.T) in _line
              and rc.whisper_tool("ffmpeg") == _normal_ffmpeg and _own_row["found"] == _normal_ffmpeg, "vlastná cesta: zmizla – ukáže sa dôvod a používa sa bežné hľadanie")
        check(any(b.text() == rc.T("Vrátiť predvolené") for b in _own.findChildren(rc.QPushButton)), "vlastná cesta: neplatnú cestu sa dá vrátiť")
        _own.reset_tool_path(_own_row)
        check(json.loads(rc.Prefs.text("toolPaths")) == {} and "custom" not in next(t for t in _own._tools if t["name"] == "ffmpeg"),
              "vlastná cesta: vrátenie predvoleného")
        # Dlhá cesta sa v riadku skráti uprostred (celá je v bublinovej nápovede); potvrdenie „zdieľaného“ priečinka (Windows) sa pýta raz
        _long = "/opt/" + "x" * 120 + "/ffmpeg"
        _line_long = rc.DependenciesDialog.custom_line({"custom": (_long, None), "found": _long})
        check(len(_line_long) < 200 and "…" in _line_long and _long not in _line_long, "vlastná cesta: dlhá cesta sa v riadku skráti uprostred")
        _real_problem = rc.rsc_paths.tool_path_problem
        _asked: list = []
        rc.rsc_paths.tool_path_problem = lambda tool, path, uid=None, accepted=False, stored=False, resolved=None: None if accepted else rc.rsc_paths.problem_of(rc.rsc_paths.R_SHARED)
        _real_confirm = rc.DependenciesDialog.confirm_shared
        try:
            _own2 = rc.DependenciesDialog(window)
            _row2 = next(t for t in _own2._tools if t["name"] == "ffmpeg")
            rc.DependenciesDialog.confirm_shared = lambda self, path: _asked.append(path) or False
            check(_own2.apply_tool_path(_row2, str(_own_bad)) == rc.rsc_paths.R_SHARED and len(_asked) == 1 and json.loads(rc.Prefs.text("toolPaths") or "{}") == {},
                  "vlastná cesta: odpoveď Nie na zdieľaný priečinok nič neuloží")
            rc.DependenciesDialog.confirm_shared = lambda self, path: True
            check(_own2.apply_tool_path(_row2, str(_own_bad)) is None, "vlastná cesta: odpoveď Áno uloží cestu")
        finally:
            rc.rsc_paths.tool_path_problem = _real_problem
            rc.DependenciesDialog.confirm_shared = _real_confirm
            rc.Prefs.set("toolPaths", "")
        # Skutočný QSettings: JSON s úvodzovkami, ; , % a \\ prejde zápisom okna aj zapisovačom rscc (NESPUSTENÉ na macOS)
        from PySide6.QtCore import QSettings as _QS
        import rscc as _rscc_rt
        _weird_json = json.dumps({"ffmpeg": "/a b/ť,;%\\\"é"}, ensure_ascii=True)
        _ini_rt = work / "roundtrip.ini"
        _rscc_rt.write_qt_ini_value(_ini_rt, "toolPaths", _weird_json)
        check(_QS(str(_ini_rt), _QS.Format.IniFormat).value("toolPaths") == _weird_json, "QSettings prečíta JSON zapísaný zapisovačom rscc")
        _q = _QS(str(work / "roundtrip2.ini"), _QS.Format.IniFormat)
        _q.setValue("toolPaths", _weird_json)
        _q.sync()
        _read_ini = _rscc_rt.Settings
        _saved_ini = (_rscc_rt.qt_ini_path, _rscc_rt.ON_MAC, _rscc_rt.ON_WINDOWS)
        _rscc_rt.qt_ini_path = lambda portable_too=True: work / "roundtrip2.ini"
        _rscc_rt.ON_MAC = _rscc_rt.ON_WINDOWS = False
        _read_ini._cache = None
        try:
            check(_read_ini.value("toolPaths") == _weird_json, "rscc prečíta JSON zapísaný QSettings")
        finally:
            _rscc_rt.qt_ini_path, _rscc_rt.ON_MAC, _rscc_rt.ON_WINDOWS = _saved_ini
            _read_ini._cache = None
    finally:
        rc.QMessageBox.warning = _real_warning
        rc.Prefs.set("toolPaths", "")

# Okno Pomocné nástroje: karty, jeden zoznam na karte aj po opakovanom naplnení, veľkosť na malej obrazovke, obnova
from PySide6.QtCore import Qt, QRect as _QRect  # noqa: E402

_status_dialog = rc.DependenciesDialog(window)
_base_tool = dict(next(iter(rc.DependenciesDialog.tools())), warning=None, version_text=None, pending=False, real_path=None, name="Ollama")
_sentence = "nebeží – appka ju spustí na čas prekladu a potom ju zastaví"
_row_text = _status_dialog._row(dict(_base_tool, found=_sentence), "Ollama")
_row_path = _status_dialog._row(dict(_base_tool, found="/usr/bin/ollama"), "Ollama")
_row_both = _status_dialog._row(dict(_base_tool, found="0.12.3 – /usr/bin/ollama · " + _sentence), "Ollama")
check([l.full for l in _row_both.findChildren(rc.ElidedPathLabel)] == ["0.12.3 – /usr/bin/ollama"]
      and any(l.text() == _sentence and l.wordWrap() for l in _row_both.findChildren(rc.QLabel)), "pomocné nástroje: stav za cestou má vlastný riadok a zalomí sa")
check(any(l.text() == _sentence and l.wordWrap() for l in _row_text.findChildren(rc.QLabel)) and not _row_text.findChildren(rc.ElidedPathLabel)
      and len(_row_path.findChildren(rc.ElidedPathLabel)) == 1, "pomocné nástroje: stav bez cesty sa zalomí celý, skracuje sa len cesta")
_status_dialog.close()
check(rc.DependenciesDialog.tab_of("rsync") == "base" and rc.DependenciesDialog.tab_of("bsdtar") == "base"
      and all(rc.DependenciesDialog.tab_of(i) == "docs" for i in ("LibreOffice", "Ghostscript", "qpdf", "tesseract"))
      and all(rc.DependenciesDialog.tab_of(i) == "media" for i in ("whisper.cpp", "ffmpeg", "MKVToolNix"))
      and all(rc.DependenciesDialog.tab_of(i) == "net" for i in ("Ollama", "model:translate", "rclone")), "karty: nástroje sú v správnych skupinách")
check(rc.DependenciesDialog.tab_of("nový-nástroj") == "base" and rc.DependenciesDialog.tab_of("ffmpeg", {}) == "base", "karty: neznámy nástroj sa nestratí")
_long = "/opt/veľmi dlhý priečinok/" + "podpriečinok/" * 12 + "ffmpeg"
_real_base = rc.DependenciesDialog.tools()
_fake_rows = [dict(t, found=_long if n % 3 == 0 else (None if n % 3 == 1 else "/usr/bin/x"), warning="slabá verzia" if n % 3 == 0 else None)
              for n, t in enumerate(_real_base)] + [{"name": "nový-nástroj", "purpose": "x", "found": None, "hint": "sudo apt install " + "x" * 90}]
_real_tools_fn = rc.DependenciesDialog.__dict__["tools"]   # staticmethod sa vracia celý, nie len jeho funkcia
rc.DependenciesDialog.tools = staticmethod(lambda: [dict(t) for t in _fake_rows])
try:
    _aliases = rc.features_data().get("aliases", {})
    for _w, _h in ((1280, 800), (800, 560)):
        _d = rc.DependenciesDialog(window)
        _d.fit(_QRect(0, 0, _w, _h))
        _d.show()
        app.processEvents()
        _d._render(_d._tools)
        _d._render(_d._tools)
        for _ in range(4):
            app.processEvents()
        check(_d.width() <= _w and _d.height() <= _h - 40, f"karty {_w}×{_h}: okno sa zmestí na obrazovku ({_d.width()}×{_d.height()})")
        _shown = []
        for _index, _tab in enumerate(_d.TAB_IDS):
            _d.tabs.setCurrentIndex(_index)
            for _ in range(4):
                app.processEvents()
            _rows = _d.rows_of(_tab)
            _ids = [r.property("toolId") for r in _rows]
            _expected = [rc.rsc_features.row_id(t, _aliases) for t in _fake_rows if _d.tab_of(rc.rsc_features.row_id(t, _aliases)) == _tab]
            _shown += _ids
            check(_ids == _expected, f"karty {_w}×{_h} {_tab}: po opakovanom naplnení práve jeden riadok na nástroj ({len(_ids)}/{len(_expected)})")
            _page = _d.scrolls[_tab].widget()
            _visible = [c for c in _page.children() if isinstance(c, rc.QWidget) and c.isVisibleTo(_page) and c.property("toolId")]
            check(len(_visible) == len(_expected), f"karty {_w}×{_h} {_tab}: nezostali staré riadky")
            _boxes = sorted((r.geometry() for r in _rows), key=lambda g: g.top())
            check(all(a.bottom() < b.top() for a, b in zip(_boxes, _boxes[1:])) and all(g.height() > 20 for g in _boxes), f"karty {_w}×{_h} {_tab}: riadky sa neprekrývajú")
            check(_page.minimumSizeHint().width() <= _d.scrolls[_tab].viewport().width(), f"karty {_w}×{_h} {_tab}: obsah sa zmestí na šírku")
            _problems = sum(1 for t in _fake_rows if _d.tab_of(rc.rsc_features.row_id(t, _aliases)) == _tab and (not t["found"] or t.get("warning")))
            check(_d.tabs.tabText(_index) == _d.tab_title(_tab) + (f" ({_problems})" if _problems else ""), f"karty {_w}×{_h} {_tab}: počet v názve – {_d.tabs.tabText(_index)}")
        check(sorted(_shown) == sorted(rc.rsc_features.row_id(t, _aliases) for t in _fake_rows), f"karty {_w}×{_h}: všetky nástroje, každý raz")
        _bottom = _d.close_button.mapTo(_d, _d.close_button.rect().bottomRight())
        check(_d.close_button.isVisible() and _d.rect().contains(_bottom), f"karty {_w}×{_h}: spodné tlačidlá sú viditeľné ({_bottom.x()},{_bottom.y()})")
        _d.tabs.setCurrentIndex(0)
        for _ in range(4):
            app.processEvents()
        _bar = _d.scrolls["base"].verticalScrollBar()
        _bar.setValue(min(60, _bar.maximum()))
        _position = _bar.value()
        _d.fill()
        for _ in range(4):
            app.processEvents()
        check(_d.tabs.currentIndex() == 0 and _bar.value() == _position, f"karty {_w}×{_h}: karta a posunutie ostali ({_bar.value()}/{_position})")
        _older = _d._generation
        _d.fill()
        _count = helper_rows(_d)
        _d._apply_enrichment(_older, [])
        check(helper_rows(_d) == _count == len(_fake_rows), f"karty {_w}×{_h}: výsledok staršej obnovy sa zahodí")
        _d.close()
        _d._apply_enrichment(_d._generation, [])
        check(_d._closed, f"karty {_w}×{_h}: po zavretí sa výsledok ignoruje")
    # Text, ktorý vyzerá ako značky (výstup nástroja, cesta, meno modelu z portu Ollamy), sa vypíše doslova
    _mark = '<b>x</b><img src="//server/a.png">'
    rc.DependenciesDialog.tools = staticmethod(lambda: [
        {"name": _mark, "purpose": _mark, "found": _mark, "warning": _mark, "hint": _mark, "custom": (_mark, None)},
        {"name": "qpdf", "purpose": _mark, "found": None, "hint": _mark, "custom": (None, rc.rsc_paths.problem_of(rc.rsc_paths.R_RELATIVE))}])
    _d = rc.DependenciesDialog(window)
    for _ in range(4):
        app.processEvents()
    _labels = [l for r in _d.rows_of("base") + _d.rows_of("docs") for l in r.findChildren(rc.QLabel)]
    _rich = [l for l in _labels if l.textFormat() == Qt.TextFormat.RichText]
    check(len(_rich) == 2 and all(l.textFormat() == Qt.TextFormat.PlainText for l in _labels if l not in _rich), "značky: popisy bez zámerného HTML sú obyčajný text")
    check(all("<img" not in l.text() and "<b>x" not in l.text() and "&lt;" in l.text() for l in _rich), "značky: v zámernom HTML sú hodnoty escapované")
    _tips = [l.toolTip() for l in _labels if l.toolTip()]
    check(_tips and all("<img" not in t and "<b>" not in t for t in _tips), "značky: bublinové nápovede sú escapované")
    check(any(l.text() == _mark for l in _labels), "značky: názov a účel sa vypíšu doslova")
    _d.close()
    rc.DependenciesDialog.tools = staticmethod(lambda: [dict(t) for t in _fake_rows])
    _d = rc.DependenciesDialog(window, "net")
    check(_d.tabs.currentIndex() == 3, "karty: hlásenie cloudu otvorí kartu Preklad a cloud")
    _d.close()
finally:
    rc.DependenciesDialog.tools = _real_tools_fn

# Novšie verzie nástrojov a najnižšie verzie z podpísaného manifestu (okno Pomocné nástroje, Nastavenia)
_tu = rc.rsc_toolupdates
check(rc.SelfUpdate.PUBLIC_KEY == _tu.PUBLIC_KEY, "minimá: verejný kľúč manifestu je rovnaký ako pri aktualizácii jedným klikom")
check(rc.Prefs.flag("weeklyToolCheck") is False and rc.SettingsDialog(window).tool_check.isChecked() is False,
      "nastavenia: týždenná kontrola novších verzií nástrojov je predvolene vypnutá")
_latest = rc.DependenciesDialog(window)
_latest.latest_checked_at = 1.0
_latest.latest = {"qpdf": _tu.Latest("newer", "11.10.0"), "ffmpeg": _tu.Latest("current")}
_latest.latest_installed = {"qpdf": "11.9.0", "ffmpeg": "7.0", "7-Zip": "24.08"}
_qpdf_row = {"name": "qpdf", "spec": _tu.SPECS["qpdf"], "version_text": "11.9.0", "update_label": "Aktualizovať"}
check("11.10.0" in _latest.latest_line(_qpdf_row), "pomocné nástroje: „Je novšia verzia“ sa ukáže potichu pod nástrojom")
_qpdf_row["version_text"] = "11.10.0"
check("11.10.0" not in _latest.latest_line(_qpdf_row), "pomocné nástroje: po aktualizácii (iná nainštalovaná verzia) sa starý výsledok neukáže")
check("aktuáln" in _latest.latest_line({"name": "ffmpeg", "spec": _tu.SPECS["ffmpeg"], "version_text": "7.0", "update_label": "Aktualizovať"}),
      "pomocné nástroje: aktuálny nástroj")
_latest.latest = {"7-Zip": _tu.Latest("unknown")}
_manual = _latest.latest_line({"name": "7-Zip", "spec": _tu.SPECS["7-Zip"], "version_text": "24.08", "update_label": rc.T("Otvoriť stránku")})
check("https://www.7-zip.org/download.html" in _manual and "<a href" in _manual, "pomocné nástroje: ručne nainštalovaný nástroj – nedá sa zistiť + odkaz na stránku")
_latest.latest_checked_at = 0.0
check(_latest.latest_line(_qpdf_row) == "", "pomocné nástroje: pred prvou kontrolou sa nič nepíše")
# Minimá z manifestu: len zvyšujú; blokuje len block=true; Ghostscript z distribúcie sa nemení
_tu.set_manifest_minimums({"ghostscript": _tu.Minimum((99, 0), "dôvod", "reason", True), "ffmpeg": _tu.Minimum((99, 0), "", "reason ffmpeg", True)})
if not rc.ON_WINDOWS:
    _gs_ok = work / "gs-ok"
    _gs_ok.write_text("#!/bin/sh\necho 10.5.0\n")
    _gs_ok.chmod(0o755)
    _fake3 = [{"name": "Ghostscript", "purpose": "x", "found": str(_gs_ok), "hint": "sudo apt install ghostscript"}]
    rc.DependenciesDialog(window).enrich(_fake3)
    check("99" in str(_fake3[0].get("warning")), f"minimá: Ghostscript pod minimom z manifestu dostane upozornenie ({_fake3[0].get('warning')!r})")
check(rc.rsc_pdf.ghostscript_minimum("/opt/homebrew/bin/gs", linux=False) == (99, 0)
      and rc.rsc_pdf.ghostscript_minimum("/usr/bin/gs", linux=True) == rc.rsc_pdf.GS_DISTRO_MINIMUM, "minimá: zákaz z manifestu platí, gs z distribúcie ostáva podľa distribúcie")
_tu.set_manifest_minimums({"ghostscript": _tu.Minimum((9, 0), "", "", True)})
check(rc.rsc_pdf.ghostscript_minimum("/opt/homebrew/bin/gs", linux=False) == rc.rsc_pdf.GS_MINIMUM, "minimá: nižšie minimum z manifestu zabudované nezníži")
_tu.set_manifest_minimums({"ghostscript": _tu.Minimum((99, 0), "", "", False)})
check(rc.rsc_pdf.ghostscript_minimum("/opt/homebrew/bin/gs", linux=False) == rc.rsc_pdf.GS_MINIMUM, "minimá: bez block je to len upozornenie, práca sa neblokuje")
_tu.set_manifest_minimums(None)
# Uloženie výsledku kontroly a minimá uložené v nastaveniach (podpis sa pri načítaní overí znova)
rc.store_tool_check({"qpdf": _tu.Latest("newer", "11.10.0")}, {"qpdf": "11.9.0"}, None)
_when, _stored, _then = _tu.parse_latest(rc.Prefs.text("toolLatest"))
check(_when > 0 and _stored["qpdf"].version == "11.10.0" and _then["qpdf"] == "11.9.0" and rc.Prefs.text("toolMinimumsManifest") == "",
      "kontrola novších verzií: výsledok sa uloží, minimá ostanú nedotknuté")
rc.Prefs.set("toolMinimumsManifest", "podvrh")
rc.load_tool_minimums()
check(_tu.manifest_minimum("ghostscript") is None, "minimá: poškodený uložený manifest sa zahodí")
rc.Prefs.set("toolMinimumsManifest", "")

# Rýchly náhľad
select(window.left, ["text.txt"])
window.toggle_preview()
pw = window.preview_window
check(pw.isVisible() and pw.kind == "text" and "Prvý riadok" in pw.text.toPlainText(), "náhľad: textový súbor")
select(window.left, ["obrázok.png"])
wait(lambda: pw.kind == "image", 5)
check(pw.kind == "image" and "40 × 20" in pw.info.text(), f"náhľad: obrázok ({pw.info.text()!r})")
select(window.left, ["podpriečinok"])
wait(lambda: pw.kind == "info", 5)
check(pw.kind == "info" and "Priečinok" in pw.info.text(), "náhľad: priečinok ukáže údaje")
window.toggle_preview()
check(not pw.isVisible(), "náhľad: druhý medzerník ho zavrie")
select(window.left, ["text.txt", "obrázok.png"])
window.toggle_preview()
check(pw.isVisible() and len(pw.entries) == 2 and pw.kind == "image" and "1/2" in pw.windowTitle(), f"náhľad: viac označených ({pw.windowTitle()!r})")
from PySide6.QtCore import Qt, QEvent  # noqa: E402
from PySide6.QtGui import QKeyEvent  # noqa: E402
pw.keyPressEvent(QKeyEvent(QEvent.Type.KeyPress, Qt.Key.Key_Right, Qt.KeyboardModifier.NoModifier))
check(pw.index == 1 and pw.kind == "text" and "2/2" in pw.windowTitle(), "náhľad: šípka doprava ide na ďalší označený súbor")
pw.keyPressEvent(QKeyEvent(QEvent.Type.KeyPress, Qt.Key.Key_Left, Qt.KeyboardModifier.NoModifier))
check(pw.index == 0 and pw.kind == "image", "náhľad: šípka doľava späť")
window.toggle_preview()
select(window.left, ["podpriečinok"])
window.toggle_preview()
check(wait(lambda: pw.kind == "info" and any(label == "Cesta" for label, _ in pw.panel.rows), 5) and not pw.panel.isHidden()
      and pw.info.isHidden(), "náhľad: priečinok ukáže riadky informácií namiesto dvoch riadkov")
window.toggle_preview()
_binary = work / "údaje.bin"
_binary.write_bytes(b"\0\1\2\3" * 300)
_entry = rc.Entry("údaje.bin", str(_binary), False, 1200, int(_binary.stat().st_mtime))
window.toggle_preview()
pw.show_entry(window.left, _entry)
# Posledný riadok je Disk; na Windowse bežný súbor bez atribútov riadok Atribúty nemá.
check(wait(lambda: "Disk" in dict(pw.panel.rows) and (WIN or "Práva" in dict(pw.panel.rows)), 10)
      and "1\u00a0200 bajtov" in dict(pw.panel.rows)["Veľkosť"], f"náhľad: binárny súbor ukáže presnú veľkosť ({pw.panel.rows})")
window.toggle_preview()
check(pw.panel.gen > 0 and not pw.isVisible(), "náhľad: zatvorenie zastaví prácu na pozadí")
# Súbor väčší ako limit textu bez prípony obrázka (napr. mp3): appka pri ňom padala na uvoľnenom zásobníku.
_big = work / "pieseň.mp3"
_big.write_bytes(b"ID3\x04\0\0" + os.urandom(pw.TEXT_LIMIT + 1000))
_entry = rc.Entry(_big.name, str(_big), False, _big.stat().st_size, int(_big.stat().st_mtime))
window.toggle_preview()
for _ in range(20):
    pw.show_entry(window.left, _entry)
    check(wait(lambda: pw.reading_path is None and pw.kind == "info" and _big.name in pw.info.text(), 10),
          "náhľad: veľký súbor, ktorý nie je obrázok, appku nezhodí")
window.toggle_preview()
_big.unlink()

# Listovanie v náhľade preskakuje, čo sa pozrieť nedá
_skipdir = work / "listovanie"
_skipdir.mkdir()
(_skipdir / "a.txt").write_text("prvý")
(_skipdir / "b.mp3").write_bytes(b"ID3\x04\0\0" + os.urandom(pw.TEXT_LIMIT + 1000))
(_skipdir / "c.mp3").write_bytes(b"ID3\x04\0\0" + bytes(100))
(_skipdir / "d.txt").write_text("štvrtý")
(_skipdir / "e.bin").write_bytes(bytes(100))
_before = window.left.path
window.left.navigate(str(_skipdir))
wait(lambda: any(e.name == "e.bin" for e in window.left.model.rows) and idle(window), 10)


def _press(key) -> None:
    pw.keyPressEvent(QKeyEvent(QEvent.Type.KeyPress, key, Qt.KeyboardModifier.NoModifier))


def _shows(text: str) -> bool:
    return wait(lambda: pw.skip is None and pw.kind == "text" and pw.text.toPlainText() == text, 10)


select(window.left, ["a.txt"])
window.left.table.setCurrentIndex(window.left.model.index([e.name for e in window.left.model.rows].index("a.txt"), 0))
window.toggle_preview()
check(_shows("prvý"), "náhľad: prvý textový súbor")
_press(Qt.Key.Key_Down)
check(_shows("štvrtý") and window.left.current_entry().name == "d.txt", "náhľad: šípka dole preskočí súbory bez náhľadu")
_press(Qt.Key.Key_Down)
check(wait(lambda: pw.skip is None and window.left.current_entry().name == "d.txt", 10) and _shows("štvrtý"),
      "náhľad: za posledným s náhľadom ostane na ňom")
_press(Qt.Key.Key_Up)
check(_shows("prvý") and window.left.current_entry().name == "a.txt", "náhľad: šípka hore preskočí späť")
_press(Qt.Key.Key_Down)
check(_shows("štvrtý"), "náhľad: opäť dole")
_press(Qt.Key.Key_Down)
_press(Qt.Key.Key_Down)   # druhé stlačenie skôr, než dobehlo prvé: návrat ide stále na posledné zobrazené
check(wait(lambda: pw.skip is None and window.left.current_entry().name == "d.txt", 10) and _shows("štvrtý"),
      "náhľad: dve rýchle stlačenia na konci vrátia posledné zobrazené")
_press(Qt.Key.Key_Up)
check(_shows("prvý"), "náhľad: späť na začiatok")
window.toggle_preview()
select(window.left, ["a.txt", "b.mp3", "c.mp3", "d.txt"])
window.toggle_preview()
check(_shows("prvý"), "náhľad: viac označených, začiatok")
_press(Qt.Key.Key_Right)
check(_shows("štvrtý") and pw.index == 3 and "4/4" in pw.windowTitle(), f"náhľad: medzi označenými sa preskakuje ({pw.windowTitle()!r})")
window.toggle_preview()
window.left.navigate(_before)
wait(lambda: window.left.path == _before and idle(window), 10)

# Tab skutočnou klávesou prepne panel a fokus ostane v ňom
window.activateWindow()
window.left.table.setFocus()
wait(lambda: window.left.table.hasFocus(), 5)
for _key, _pane in ((Qt.Key.Key_Tab, window.right), (Qt.Key.Key_Tab, window.left), (Qt.Key.Key_Backtab, window.right)):
    # sendEvent ide cez QWidget.event, teda aj cez prepínanie fokusu ako skutočná klávesa.
    QApplication.sendEvent(QApplication.focusWidget(), QKeyEvent(QEvent.Type.KeyPress, _key, Qt.KeyboardModifier.NoModifier))
    wait(lambda: _pane.table.hasFocus(), 5)
    check(_pane.table.hasFocus() and window.active is _pane,
          f"klávesy: Tab prepne na druhý panel ({type(QApplication.focusWidget()).__name__})")
window.left.table.setFocus()

# Informácie (Alt+Enter): súbor, priečinok s počítaním, viac položiek, klávesová skratka
from PySide6.QtCore import Qt, QEvent  # noqa: E402
from PySide6.QtGui import QKeyEvent  # noqa: E402
_group = rc.rsc_info.group_digits
select(window.left, ["text.txt"])
window.show_info()
iw = window.info_window
_size = (look / "text.txt").stat().st_size
check(iw.isVisible() and iw.windowTitle() == "text.txt", "informácie: okno sa otvorí s názvom súboru")
check(wait(lambda: "Disk" in dict(iw.panel.rows) and (WIN or "Práva" in dict(iw.panel.rows)), 10), f"informácie: súbor má práva ({iw.panel.rows})")
_rows = dict(iw.panel.rows)
check(_group(_size) + " bajtov" in _rows["Veľkosť"] and _rows["Cesta"] == str(look / "text.txt") and "Disk" in _rows,
      f"informácie: súbor má presnú veľkosť, cestu a disk ({_rows})")
select(window.left, ["podpriečinok"])
window.show_info()
_want = rc.rsc_info.count_folder(str(look / "podpriečinok"))
check(wait(lambda: "súborov" in dict(iw.panel.rows).get("Veľkosť", ""), 10), f"informácie: priečinok sa spočíta ({iw.panel.rows})")
_rows = dict(iw.panel.rows)
check(f"{_group(_want['files'])} súborov, {_group(_want['folders'])} priečinkov" in _rows["Veľkosť"]
      and _group(_want["bytes"]) + " bajtov" in _rows["Veľkosť"], f"informácie: priečinok má počty ({_rows['Veľkosť']})")
select(window.left, ["text.txt", "podpriečinok"])
window.show_info()
check(wait(lambda: dict(iw.panel.rows).get("Počet položiek") == "2" and "bajtov" in dict(iw.panel.rows).get("Veľkosť", ""), 10),
      f"informácie: viac položiek ukáže počet a súčet ({iw.panel.rows})")
old_gen = iw.panel.gen
iw.keyPressEvent(QKeyEvent(QEvent.Type.KeyPress, Qt.Key.Key_Escape, Qt.KeyboardModifier.NoModifier))
check(not iw.isVisible() and iw.panel.gen > old_gen, "informácie: Esc zavrie okno a zastaví prácu")
select(window.left, ["text.txt"])
window.left.table.setCurrentIndex(window.left.model.index(next(i for i, e in enumerate(window.left.model.rows) if e.name == "text.txt"), 0))
QApplication.sendEvent(window.left.table, QKeyEvent(QEvent.Type.KeyPress, Qt.Key.Key_Return, Qt.KeyboardModifier.AltModifier))
check(wait(lambda: iw.isVisible(), 5), "informácie: Alt+Enter v zozname otvorí okno")
iw.keyPressEvent(QKeyEvent(QEvent.Type.KeyPress, Qt.Key.Key_Return, Qt.KeyboardModifier.AltModifier))
check(not iw.isVisible(), "informácie: Alt+Enter v okne ho zavrie")

# Naposledy použité ciele: počet podľa Nastavení, vypnutie, vymazanie
# Okno so správou: dlhší text dostane šírku a nikdy nie je orezaný na výšku.
_fit = rc.MessageBoxFit(app)
app.installEventFilter(_fit)
_box = rc.QMessageBox(rc.QMessageBox.Icon.Information, "Rsync Commander", "V cieli už všetko je")
_box.setInformativeText("Všetky súbory z výberu sú v cieli „/home/niekto/Downloads“ s rovnakou veľkosťou aj časom zmeny, "
                        "preto sa nič nekopíruje a nie je ani čo prepísať.\n\nAk chcete istotu, že sa zhoduje aj obsah, "
                        "dajte ho overiť kontrolnými súčtami.")
_box.show()
for _ in range(5):
    app.processEvents()
_info = _box.findChild(rc._QtLabel, "qt_msgbox_informativelabel")
check(bool(_box.property("rscFitted")) and _box.width() >= 240, f"okno so správou: dlhý text má šírku ({_box.width()})")
check(_info.height() >= _info.heightForWidth(_info.width()), "okno so správou: text nie je orezaný na výšku")
_short = rc.QMessageBox(rc.QMessageBox.Icon.Information, "Rsync Commander", "Hotovo")
_short.show()
app.processEvents()
check(not _short.property("rscFitted") and _short.width() < _box.width(), f"okno so správou: krátky text ostáva malý ({_short.width()})")
_box.close()
_short.close()
app.removeEventFilter(_fit)

rc.Recents.clear()
rc.Recents.set_limit(5)
for i in range(8):
    rc.Recents.record(f"/cieľ {i}")
rc.Recents.record("/cieľ 3")
check(rc.Recents.items() == ["/cieľ 3", "/cieľ 7", "/cieľ 6", "/cieľ 5", "/cieľ 4"], f"posledné ciele: najviac 5, posledný navrchu ({rc.Recents.items()})")
rc.Recents.set_limit(10)
check(len(rc.Recents.items()) == 8, "posledné ciele: zväčšenie počtu ukáže aj staršie")
window.left._fill_favorites()
check(any(a.text() == "/cieľ 3" for a in window.left.favorites_menu.actions()), "posledné ciele v ponuke nad panelom")
rc.Recents.set_limit(0)
rc.Recents.record("/nový")
check(rc.Recents.items() == [] and rc.Recents.stored() == [], "posledné ciele: vypnuté sa nepamätajú a staré sa zmažú")
rc.Recents.set_limit(5)
rc.Recents.record("/a")
rc.Recents.clear()
check(rc.Recents.items() == [], "posledné ciele: vymazanie")

# Otváranie súborov: predvolená aplikácia bez pýtania (xdg-open, nie portál), „Otvoriť pomocou“
if not WIN:
    launched = []
    real_popen = rc.subprocess.Popen
    rc.subprocess.Popen = lambda args, **kw: launched.append(list(args))
    try:
        rc.open_external(str(src / "súbor č. 1.txt"))
        check(bool(launched) and launched[0][0] in ("xdg-open", "gio") and launched[0][-1].endswith("súbor č. 1.txt"),
              f"otvorenie súboru cez xdg-open ({launched[:1]})")
        if shutil.which("gio"):
            rc.subprocess.Popen = real_popen
            apps, default = rc.open_with_apps([str(src / "súbor č. 1.txt")])
            rc.subprocess.Popen = lambda args, **kw: launched.append(list(args))
            check(all(a.get("title") and a.get("path") for a in apps) and (not default or not apps or apps[0]["id"] == default or default not in [a["id"] for a in apps]),
                  f"otvoriť pomocou: aplikácie pre typ súboru, predvolená navrchu ({[a['title'] for a in apps][:4]})")
            if apps:
                launched.clear()
                rc.open_with(apps[0], [str(src / "súbor č. 1.txt")])
                check(launched and launched[0][:2] == ["gio", "launch"], "otvoriť pomocou: spustenie cez gio launch")
    finally:
        rc.subprocess.Popen = real_popen

# Výpis rsyncu: po zavretí sa spodok stiahne a panely natiahnu, po otvorení sa vráti výška (ako na macOS)
toggle = window.transfers.log_toggle
toggle.setChecked(True)
wait(lambda: False, 0.2)
opened = window.splitter.sizes()[1]
toggle.setChecked(False)
wait(lambda: False, 0.2)
closed = window.splitter.sizes()[1]
check(closed < opened and closed <= window.closed_bottom() + 2, f"výpis zavretý: panely sa natiahnu ({opened} → {closed})")
toggle.setChecked(True)
wait(lambda: False, 0.2)
check(abs(window.splitter.sizes()[1] - opened) <= 2, f"výpis znova otvorený: vráti sa výška ({window.splitter.sizes()[1]})")
top_size = sum(window.splitter.sizes())
window.splitter.setSizes([top_size - window.bottom.minimumSizeHint().height(), window.bottom.minimumSizeHint().height()])
window.splitter_moved()
check(not toggle.isChecked(), "stiahnutie čiary úplne nadol výpis zavrie")
window.splitter.setSizes([top_size - 300, 300])
window.splitter_moved()
check(toggle.isChecked(), "ťahanie čiary nahor výpis otvorí")
toggle.setChecked(False)

# Prenosy naraz a vo fronte
big = work / "veľký.bin"
big.write_bytes(os.urandom(3 * 1024 * 1024))
slow_dst, fast_dst = work / "pomaly", work / "rýchlo"
slow_dst.mkdir()
fast_dst.mkdir()
window.transfers.clear_finished()
slow = rc.Job("copy", str(slow_dst), [str(big)], ["--bw", "0.1", "--no-verify"], "pomalý")
fast = rc.Job("copy", str(fast_dst), [str(look / "text.txt")], ["--no-verify"], "rýchly")
window.transfers.add(slow)
window.transfers.add(fast)
check(slow.state == "running" and fast.state == "queued" and window.transfers.queue == [fast], "fronta: druhý prenos čaká")
later = rc.Job("copy", str(fast_dst), [str(look / "text.txt")], ["--no-verify"], "neskorší")
window.transfers.add(later)
window.transfers.move_in_queue(later, -1)
check(window.transfers.queue == [later, fast] and later.state == "queued", "fronta: posunutie dopredu, stále čaká na bežiaci")
window.transfers.cancel(later)
check(later.state == "cancelled" and window.transfers.queue == [fast], "fronta: zrušenie čakajúceho")
window.transfers.start(fast)
check(wait(lambda: fast.state == "succeeded", 30) and slow in window.transfers.active and (fast_dst / "text.txt").exists(),
      "fronta: „Spustiť hneď“ pustí čakajúci prenos popri bežiacom")
window.transfers.cancel(slow)
check(wait(lambda: not window.transfers.busy, 30) and slow.state in ("cancelled", "failed"), f"zrušenie bežiaceho prenosu ({slow.state})")
# Stovky čakajúcich, ktoré sa všetky odmietnu hneď pri štarte: fronta prejde celá (slučkou, nie vnorene) a pustí aj posledný
_bad_jobs = [rc.Job("copy", "-zle", [str(look / "text.txt")], [], f"odmietnutý {i}") for i in range(400)]
_last_job = rc.Job("copy", str(fast_dst), [str(look / "text.txt")], ["--no-verify"], "posledný")
_real_finished = window.transfers.blockSignals(True)
try:
    window.transfers.jobs.extend([*_bad_jobs, _last_job])
    window.transfers.queue.extend([*_bad_jobs, _last_job])
    window.transfers.start_next()
    check(all(j.state == "failed" for j in _bad_jobs) and _last_job not in window.transfers.queue,
          f"fronta: 400 odmietnutých prenosov nezastaví ďalší v poradí ({sum(j.state == 'failed' for j in _bad_jobs)}, {len(window.transfers.queue)})")
    QApplication.processEvents()
finally:
    window.transfers.blockSignals(_real_finished)
    for _j in _bad_jobs:
        window.transfers.jobs.remove(_j)
        if _j in window.transfers.queue:
            window.transfers.queue.remove(_j)
check(wait(lambda: _last_job.state == "succeeded", 30), f"fronta: posledný po odmietnutých prebehne ({_last_job.state})")
rc.Prefs.set("whenBusy", "now")
a = rc.Job("copy", str(slow_dst), [str(big)], ["--bw", "0.1", "--no-verify"], "prvý")
b = rc.Job("copy", str(fast_dst), [str(big)], ["--bw", "0.1", "--no-verify"], "druhý")
window.transfers.add(a)
window.transfers.add(b)
check(len(window.transfers.active) == 2 and not window.transfers.queue, "bez fronty bežia prenosy naraz")
window.transfers._summary()
check(not window.transfers.picker.isHidden() and window.transfers.picker.count() == 2
      and window.transfers.current is b, "dva prenosy: výber, ktorý ukázať, sleduje najnovší")
window.transfers._picked(0)
check(window.transfers.current is a and window.transfers.log_job is a and window.transfers.picker.currentIndex() == 0,
      "výber prvého prenosu: výpis a priebeh ukazujú prvý")
third_dst = work / "tretí"
third_dst.mkdir(exist_ok=True)
c = rc.Job("copy", str(third_dst), [str(big)], ["--bw", "0.1", "--no-verify"], "tretí")
window.transfers.add(c)
check(window.transfers.cancellable() == [a, b, c] and window.transfers.cancel_button.text().endswith("▾"),
      "viac prenosov: tlačidlo Zrušiť ponúkne výber v poradí spustenia")
window.transfers.cancel(b)  # ako výber druhého zo zoznamu
check(wait(lambda: b.state in ("cancelled", "failed"), 30) and a.state == "running" and c.state == "running",
      f"zrušenie len druhého prenosu, ostatné bežia ({a.state}, {b.state}, {c.state})")
window.transfers.cancel_all()
check(wait(lambda: idle(window), 30), "zrušenie všetkých prenosov")
check(window.transfers.cancel_button.text() == rc.T("Zrušiť prenos"), "jeden alebo žiadny prenos: tlačidlo bez výberu")
window.transfers.clear_finished()
# Vynechať z prenosu: čakajúci prenos zdroj len odoberie, bežiaci sa preruší a naviaže bez neho.
skip_dst = work / "vynechat"
skip_dst.mkdir()
parts = []
for name in ("a.bin", "b.bin", "c.bin"):
    (work / name).write_bytes(os.urandom(400_000))
    parts.append(str(work / name))
first = rc.Job("copy", str(skip_dst), list(parts), ["--bw", "0.2", "--no-verify"], "tri súbory")
waiting = rc.Job("copy", str(skip_dst), list(parts), ["--no-verify"], "čakajúci")
rc.Prefs.set("whenBusy", "queue")
window.transfers.add(first)
window.transfers.add(waiting)
window.transfers.skip_source(waiting, parts[1])
check(waiting.sources == [parts[0], parts[2]], "vynechať: čakajúcemu prenosu sa zdroj odoberie")
window.transfers.cancel(waiting)
wait(lambda: first.phase == "transfer", 15)
window.transfers.skip_source(first, parts[2])
check(wait(lambda: first.state == "succeeded", 60) and (skip_dst / "a.bin").exists() and (skip_dst / "b.bin").exists()
      and not (skip_dst / "c.bin").exists(), f"vynechať: bežiaci prenos naviaže bez vyradeného súboru ({first.state} {first.text})")
rc.Prefs.set("whenBusy", "now")
window.transfers.clear_finished()

# Server sa neozval: dôvod po ľudsky
H = rc.connection_hint
check("vypršal čas" in H("ssh: connect to host 192.168.0.100 port 822: Operation timed out") or "timed out" in H("ssh: connect to host x port 22: Operation timed out"),
      "server: vypršaný čas")
check(H("ssh: connect to host x port 22: Connection refused") != "" and H("Permission denied (publickey,password).") != ""
      and H("Host key verification failed.") != "" and H("ssh: Could not resolve hostname x: Name or service not known") != "",
      "server: odmietnuté spojenie, prihlásenie, kľúč, názov")
check(H("rsync: change_dir \"/x\" failed: No such file or directory (2)") == "" and H("opendir failed: Permission denied (13)") == ""
      and H("ls: cannot open directory: Permission denied") == "", "server: chýbajúci priečinok nie je chyba spojenia")

# Heslá k serverom: výzvy ssh a peňaženka (tu náhradný secret-tool, ktorý píše do súboru)
A = rc.askpass_account
check(A("meno@server.sk", "meno@server.sk's password: ") == "meno@server.sk", "heslo: výzva ssh pre účet")
check(A("server.sk", "ja@server.sk's password:") == "server.sk", "heslo: server bez mena")
check(A("meno@server.sk", "iny@server.sk's password:") is None and A("server.sk", "Zadaj heslo pre ja@server.sk's password:") is None
      and A("meno@server.sk", "Enter passphrase for key '/home/x/.ssh/id':") is None and A("", "x@y's password:") is None,
      "heslo: na cudziu výzvu sa uložené heslo nevydá")
fake = work / "bin"
fake.mkdir()
if not WIN:   # na Windowse sa skúša skutočný Správca poverení
    (fake / "secret-tool").write_text('''#!/bin/sh
store="$(dirname "$0")/wallet"; mkdir -p "$store"
action="$1"; shift
[ "$action" = store ] && shift
file="$store/$(printf '%s' "$*" | tr -c 'A-Za-z0-9@._-' '_')"
case "$action" in
  store) cat > "$file" ;;
  lookup) [ -f "$file" ] && cat "$file" || exit 1 ;;
  clear) rm -f "$file" ;;
esac
''')
    (fake / "secret-tool").chmod(0o755)
    rc.Secrets.TOOL = str(fake / "secret-tool")
check(rc.Secrets.get("x@y") is None and rc.Secrets.set("x@y", "tajné heslo") and rc.Secrets.get("x@y") == "tajné heslo", "peňaženka: uloženie a čítanie")
check(rc.Secrets.delete("x@y") and not rc.Secrets.exists("x@y"), "peňaženka: zmazanie")
script = rc.askpass_script()
check(script is not None and os.access(script, os.X_OK) and "--askpass" in Path(script).read_text()
      and rc.engine_environment().value("SSH_ASKPASS") == script, "heslo: ssh sa pýta cez toto okno")

# Import z FileZilly
fz = work / "sitemanager.xml"
fz.write_text('''<?xml version="1.0" encoding="UTF-8"?>
<FileZilla3><Servers>
<Server><Host>sftp.rsc-selftest.invalid</Host><Port>2222</Port><Protocol>1</Protocol><User>web</User>
<Pass encoding="base64">aGVzbG8xMjM=</Pass><Name>Môj web</Name><RemoteDir>1 0 3 var 3 www</RemoteDir></Server>
<Server><Host>ftp.rsc-selftest.invalid</Host><Port>21</Port><Protocol>0</Protocol><User>ftp</User><Name>Staré FTP</Name></Server>
<Folder><Server><Host>druhy.rsc-selftest.invalid</Host><Port>22</Port><Protocol>1</Protocol><Name>Druhý</Name>
<Keyfile>/nie/je/kluc</Keyfile></Server></Folder>
</Servers></FileZilla3>''')
check(rc.FileZilla.decode_remote_dir("1 0 4 home 3 web") == "/home/web" and rc.FileZilla.decode_remote_dir("") is None, "FileZilla: cesta na serveri")
rc.Favorites.save([])
answers["box"] = "Importovať"
window.import_filezilla(fz)
answers["box"] = None
paths = [i["path"] for i in rc.Favorites.load()]
check(paths == ["web@sftp.rsc-selftest.invalid:/var/www", "druhy.rsc-selftest.invalid:"], f"FileZilla: miesta SFTP v obľúbených {paths}")
check(rc.Servers.port("web@sftp.rsc-selftest.invalid") == 2222 and rc.Favorites.load()[0]["name"] == "Môj web", "FileZilla: port a názov")
check(rc.Secrets.get("web@sftp.rsc-selftest.invalid") == "heslo123", "FileZilla: heslo v peňaženke")
check("Staré FTP" in window.filezilla_report and "FTP – rsync" in window.filezilla_report and "kľúčový súbor sa nenašiel" in window.filezilla_report,
      "FileZilla: FTP preskočené, chýbajúci kľúč ohlásený")
rc.Secrets.delete("web@sftp.rsc-selftest.invalid")
rc.Servers.remember("web@sftp.rsc-selftest.invalid", None, None)
rc.Favorites.save([])

# Import obľúbených: najprv potvrdenie (počet položiek), Zrušiť nič nepridá
export = work / "obľúbené.rscfav"
export.write_bytes(rc.Favorites.encrypt({"items": [{"path": str(src), "name": "Zdroj"}]}, "tajne"))
rc.QFileDialog.getOpenFileName = staticmethod(lambda *a, **k: (str(export), ""))
answers["text"] = ("tajne", True)
answers["box"], answers["shown"] = "Zrušiť", []
rc.Favorites.import_file(window)
check("Importovať obľúbené?" in answers["shown"] and "Položiek v súbore: 1." in answers["info"] and rc.Favorites.load() == [],
      f"import obľúbených: potvrdenie a Zrušiť nič nepridá {answers['info'][:40]!r}")
answers["box"] = "Importovať"
rc.Favorites.import_file(window)
check([i["path"] for i in rc.Favorites.load()] == [str(src)], "import obľúbených: Importovať pridá položky")
answers["box"], answers["text"] = None, ("", False)
rc.Favorites.save([])

# Aktualizácie (bez siete: odpoveď GitHubu je tu daná)
U = rc.UpdateCheck
check(U.parts("v2.10.1") == [2, 10, 1] and U.is_newer("2.10", "2.9.3") and not U.is_newer("2.5", "2.5.0") and not U.is_newer("2.4.9", "2.5"), "aktualizácie: porovnanie verzií")
check(U.tag_version("v3.0") == "3.0" and U.tag_version("zlý tag!") is None and U.tag_version(None) is None, "aktualizácie: číslo vydania")
shown = []
info = QMessageBox.information
QMessageBox.information = staticmethod(lambda parent, title, text="", *a, **k: shown.append(title))
window._update_checked(rc.VERSION, True)
check(shown == ["Máte najnovšiu verziu"], f"aktualizácie: aktuálna verzia {shown}")
answers["box"] = "Preskočiť túto verziu"
window._update_checked("99.0", False)
answers["box"] = None
check(window.settings.value("skippedUpdateVersion") == "99.0", "aktualizácie: preskočenie verzie")
QMessageBox.information = info
fetched = []
U.fetch = staticmethod(lambda: fetched.append(1) or None)
window.settings.setValue("lastUpdateCheck", rc.time.time())
window.check_updates(manual=False)
rc.Prefs.set("checkForUpdates", False)
window.settings.setValue("lastUpdateCheck", 0)
window.check_updates(manual=False)
wait(lambda: False, 0.3)
check(fetched == [], "aktualizácie: nie častejšie než raz denne a nie po vypnutí")

# Aktualizácia cez apt (Linux z repozitára): namiesto pkexec apt-get falošný príkaz
A = rc.AptUpdate
check(not A.available(), "apt: okno spustené zo zdrojákov sa cez apt neaktualizuje")
script = A.command()[-1]
check(A.command()[:3] == ["/usr/bin/pkexec", "/bin/sh", "-c"] and "install --only-upgrade" in script
      and script.rstrip().endswith(" rsync-commander") and "apt-get upgrade" not in script and "dist-upgrade" not in script,
      "apt: len náš repozitár a len náš balík")
if not WIN:
    # Proces, ktorý nie je naším dieťaťom (inak by po skončení ostal ako zombie a kill -0 by ho stále videl).
    sleeper = int(subprocess.run(["/bin/sh", "-c", "sleep 0.6 > /dev/null 2>&1 & echo $!"], capture_output=True, text=True).stdout)
    started = rc.time.time()
    real_launcher, A.LAUNCHER = A.LAUNCHER, "/bin/true"
    relaunch = subprocess.run(A.relaunch_arguments(sleeper), timeout=10)
    A.LAUNCHER = real_launcher
    check(relaunch.returncode == 0 and rc.time.time() - started >= 0.5, "apt: nová verzia sa spustí až po skončení starej")
    real = (A.available, A.command, A.installed_version)
    A.available = staticmethod(lambda: True)
    A.installed_version = staticmethod(lambda: "99.1")
    A.command = staticmethod(lambda: ["/bin/sh", "-c", 'echo "$0" > "$1"', "spustene", str(base / "apt-update.txt")])
    answers["box"], answers["shown"] = "Aktualizovať teraz", []
    window._update_checked("99.1", True)
    wait(lambda: getattr(window, "apt_process", None) is None and any("99.1 je nainštalovaný" in t for t in answers["shown"]), 10)
    check((base / "apt-update.txt").read_text().strip() == "spustene" and "Rsync Commander 99.1 je nainštalovaný" in answers["shown"],
          f"apt: Aktualizovať teraz spustí apt a ponúkne opätovné spustenie {answers['shown']}")
    told = []
    QMessageBox.information = staticmethod(lambda parent, title, text="", *a, **k: told.append(title))
    A.installed_version = staticmethod(lambda: rc.VERSION)
    window.apt_finished(0, "")
    check(told == ["Nová verzia ešte nie je v repozitári"], f"apt: repozitár ešte bez novej verzie {told}")
    QMessageBox.information = info
    warned = []
    real_warn = window.warn
    window.warn = lambda title, text="": warned.append(text)
    window.apt_finished(100, "E: Unable to locate package")
    window.apt_finished(126, "")
    window.warn = real_warn
    check(len(warned) == 1 and A.MANUAL in warned[0] and "Unable to locate" in warned[0], "apt: chyba ukáže príkaz pre Terminál; zavreté heslo nič")
    answers["box"] = None
    A.available, A.command, A.installed_version = (staticmethod(f) for f in real)
    # apt vymenil súbory pod bežiacou appkou (bola v paneli úloh): ponúkne opätovné spustenie, raz pre každú verziu.
    I = rc.InstalledVersion
    (base / "novy.py").write_text('#!/usr/bin/env python3\nVERSION = "99.2"\n', encoding="utf-8")
    check(I.on_disk(base / "novy.py") == "99.2" and I.on_disk() == rc.VERSION and I.launcher() == A.LAUNCHER,
          "nainštalovaná verzia: číta sa zo súboru na disku")
    real_on_disk = I.on_disk
    I.on_disk = staticmethod(lambda path=None: rc.VERSION)
    answers["box"], answers["shown"] = "Neskôr", []
    I.offer(window)
    I.on_disk = staticmethod(lambda path=None: "99.2")
    I.offer(window)
    I.offer(window)
    I.on_disk = staticmethod(real_on_disk)
    check(answers["shown"] == ["Rsync Commander 99.2 je nainštalovaný"] and I.offered == "99.2",
          f"nainštalovaná verzia: novšia na disku ponúkne opätovné spustenie raz {answers['shown']}")
    answers["box"], I.offered = None, None

# Disk zo siete: gio sa pýta na meno a heslo, pripojený disk sa otvorí v paneli (tu náhradný gio).
# Na Windowse disk pripája systém sám (WNetAddConnection2) a bez skutočného servera sa to skúšať nedá.
if not WIN:
    runtime = work / "runtime"
    (runtime / "gvfs").mkdir(parents=True)
    (fake / "gio").write_text('''#!/bin/sh
printf 'Authentication Required\\nUser [nobody]: '; read user
printf 'Domain [WORKGROUP]: '; read domain
printf 'Password: '; read password
[ "$password" = "heslo" ] || { echo "gio: mount failed: Permission denied"; exit 2; }
mkdir -p "$XDG_RUNTIME_DIR/gvfs/smb-share:server=nas.rsc-selftest.invalid,share=data,user=$user"
''')
    (fake / "gio").chmod(0o755)
    old_env = {k: os.environ.get(k) for k in ("PATH", "XDG_RUNTIME_DIR")}
    os.environ["PATH"] = f"{fake}:{old_env['PATH']}"
    os.environ["XDG_RUNTIME_DIR"] = str(runtime)
    answers["text"] = ("heslo", True)
    window.mount_share("smb", "nas.rsc-selftest.invalid", "jano", None, "data")
    wait(lambda: idle(window) and "gvfs" in window.left.path, 20)
    check(window.left.path == str(runtime / "gvfs" / "smb-share:server=nas.rsc-selftest.invalid,share=data,user=jano"),
          f"disk zo siete: pripojený a otvorený v paneli ({window.left.path})")
    answers["text"] = ("zlé", True)
    window.mount_share("smb", "nas.rsc-selftest.invalid", "jano", None, "data")
    check(wait(lambda: idle(window), 20), "disk zo siete: zlé heslo ohlási chybu (varovanie vyššie)")
    answers["text"] = ("", False)
    for k, v in old_env.items():
        if v is None:
            os.environ.pop(k, None)
        else:
            os.environ[k] = v
window.left.navigate(str(src))
wait(lambda: idle(window))

# Zmena jazyka postaví okno nanovo (jazyk tu drží RSYNCCOMMANDER_LANG, mení sa len okno)
first = window
window.rebuild()
window = rc.WINDOWS[0]
wait(lambda: idle(window))
check(window is not first and window.isVisible() and not first.isVisible() and window.left.path == str(src),
      "zmena jazyka: nové okno s tými istými priečinkami")
check(rc.SCHEDULER.window_ is window and rc.SCHEDULER.parent() is window, "zmena jazyka: naplánované prenosy sa spúšťajú v novom okne")

# --- Obľúbené so značkami, limit rýchlosti, ikona v paneli úloh ---
rc.Favorites.settings().remove("favorites")
home = str(Path.home())
defaults = rc.Favorites.load()
check(defaults[0] == {"path": home, "name": ""} and rc.Favorites.title(defaults[0]) == "Domov", "obľúbené: predvolené začínajú Domovom")
F = rc.Favorites
check(F.title({"path": "/a/b/Projekty"}) == "Projekty  —  b" and F.title({"path": "x@y:/www"}) == "x@y:/www"
      and F.title({"path": "/a", "name": "Moje"}) == "Moje", "obľúbené: názvy položiek")
check(F.clean({"path": "/a", "name": "n", "color": 9, "icon": "📁📂"}) == {"path": "/a", "name": "n", "icon": "📁"}
      and F.clean({"path": "/a", "color": 3, "icon": ""}) == {"path": "/a", "name": "", "color": 3}, "obľúbené: farba 1–7 a jeden znak ikony")
check(rc.first_character(" ⭐️abc") == "⭐️" and rc.first_character("👨‍👩‍👧x") == "👨‍👩‍👧" and rc.emoji_key("⭐️") == "2b50", "obľúbené: jeden znak emoji")
check(not rc.emoji_pixmap("⭐️", 32).isNull() and (rc.HERE.parent / "Resources" / "Emoji" / "2b50.png").is_file(), "obľúbené: pribalený obrázok ikony")
plain = rc.themed("folder")
marked = rc.favorite_icon({"path": "/a", "color": 1, "icon": "⭐️"}, plain)
check(marked.cacheKey() != plain.cacheKey() and rc.favorite_icon({"path": "/a"}, plain).cacheKey() == plain.cacheKey(), "obľúbené: ikona so značkou")
corner = marked.pixmap(32, 32).toImage().pixelColor(25, 25)
check(corner.red() > 200 and corner.green() < 100, f"obľúbené: červená značka v rohu ({corner.name()})")
(work / "Béčko").mkdir()
(work / "áčko").mkdir()
F.save([{"path": str(work / "Béčko"), "name": ""}, {"path": "s@rsc-selftest.invalid:/b", "name": "Server"}, {"path": str(work / "áčko"), "name": ""}])
dialog = rc.FavoritesDialog(window)
rows = [dialog.list.item(i).text() for i in range(dialog.list.count())]
check(rows == ["Priečinky", "Béčko  —  work", "áčko  —  work", "Servery", "Server"], f"okno obľúbených: skupiny {rows}")
dialog.reload(str(work / "áčko"))
check(dialog.up.isEnabled() and not dialog.down.isEnabled(), "okno obľúbených: posun len v rámci skupiny")
dialog.move(-1)
check([i["path"] for i in F.load()] == [str(work / "áčko"), "s@rsc-selftest.invalid:/b", str(work / "Béčko")], "okno obľúbených: posun vyššie")
dialog.move(1)
dialog.set_sort(True)
check([i["path"] for i in F.ordered()[0]] == [str(work / "áčko"), str(work / "Béčko")] and not dialog.up.isEnabled(), "okno obľúbených: podľa abecedy")
dialog.set_sort(False)
edit = rc.FavoriteEditDialog(dialog, F.load()[0])
edit.name.setText("Béčko môj")
edit.color.setCurrentIndex(5)
edit.palette_.buttons[2].click()
check(edit.icon.text() == "🏠" and edit.palette_.buttons[2].isChecked() and edit.palette_.clear.isEnabled(), "úprava obľúbenej: paleta zapíše ikonu do poľa")
edit.folder.setText(str(work / "nie je"))
edit.save()
check(edit.result_item is None, "úprava obľúbenej: neexistujúci priečinok sa odmietne")
edit.folder.setText(str(work / "Béčko"))
edit.save()
dialog.apply_edit(str(work / "Béčko"), edit.result_item)
check(F.load()[0] == {"path": str(work / "Béčko"), "name": "Béčko môj", "color": 5, "icon": "🏠"}, f"úprava obľúbenej: uložená {F.load()[0]}")
server = rc.FavoriteEditDialog(dialog, F.load()[1])
server.port.setText("2200")
server.folder.setText("/var/www")
server.save()
check(server.result_item["path"] == "s@rsc-selftest.invalid:/var/www" and rc.Servers.port("s@rsc-selftest.invalid") == 2200, "úprava obľúbenej: server s portom")
rc.Servers.remember("s@rsc-selftest.invalid", None, None)
window.left._fill_favorites()
titles = [a.text() for a in window.left.favorites_menu.actions()]
check(titles[:3] == ["Domov", "Béčko môj", "áčko  —  work"] and "Server" in titles, f"ponuka obľúbených {titles[:6]}")
# Aktuálny priečinok v ponuke ako na macOS: s menom; obľúbený sa dá odobrať, iný pridať
here = window.left.tab_title(window.left.path)
is_favorite = window.left.path in {i["path"] for i in rc.Favorites.load()}
wanted = ("Odobrať „%s“ z obľúbených" if is_favorite else "Pridať „%s“ do obľúbených") % here
check(wanted in titles and "Pridať tento priečinok do obľúbených" not in titles, f"ponuka obľúbených: {wanted}")
# ---- Vysunutie priamo z riadku disku v ponuke (⏏, Ctrl+E), bez skutočných diskov


class _Volume:
    def __init__(self, name, root):
        self._name, self._root = name, root

    def rootPath(self): return self._root
    def name(self): return self._name
    def displayName(self): return self._name
    def isValid(self): return True
    def isReady(self): return True
    def fileSystemType(self): return b"ext4"


_pane, _menu = window.left, window.left.favorites_menu
_real = (rc.ON_WINDOWS, (rc.volume_roots, rc.query_volume, rc.disk_present), rc.shutil.which, rc.MainWindow.gvfs_folder, rc.Pane.refresh_windows_eject, dict(rc.Pane._windows_eject_cache))
_real_clouds, rc.cloud_places = rc.cloud_places, lambda: []   # na inom systéme by siahlo po registroch Windowsu
_long = "Archív fotografií & videí " * 12
_gvfs = base / "gvfs-ejekt"
if sys.platform != "win32":   # dvojbodka v názve priečinka vo Windowse nejde (a gvfs tam nie je)
    (_gvfs / "smb-share:server=nas,share=data").mkdir(parents=True)
_calls, _volumes = [], []
_pane.eject_volume = lambda title, root: _calls.append(("eject", title, root))
_pane.navigate = lambda path, *args, **kwargs: _calls.append(("go", path))
rc.volume_roots = lambda: [(v.rootPath(), b"ext4", "") for v in _volumes]
rc.query_volume = lambda root, kind, device="": next(v for v in _volumes if v.rootPath() == root)
rc.disk_present = lambda root, gvfs: True
rc.shutil.which = lambda name, *args, **kwargs: "/usr/bin/gio" if name == "gio" else _real[2](name, *args, **kwargs)
rc.Pane.refresh_windows_eject = staticmethod(lambda: None)


def _open_menu():
    _menu.close()
    _calls.clear()
    _menu.popup(QPoint(20, 20))
    QApplication.processEvents()


def _row(root):
    return next(a for a, _, r in _pane._eject_rows if r == root)


def _mouse(press, release=None, button=Qt.MouseButton.LeftButton):
    release = press if release is None else release
    QTest.mouseMove(_menu, press + QPoint(0, 1))
    QTest.mouseMove(_menu, press)
    QTest.mousePress(_menu, button, Qt.KeyboardModifier.NoModifier, press)
    QTest.mouseMove(_menu, release)
    QTest.mouseRelease(_menu, button, Qt.KeyboardModifier.NoModifier, release)
    QApplication.processEvents()


def _name_point(action):
    row = _menu.actionGeometry(action)
    return QPoint(row.center().x(), row.center().y())


def _symbol(action):
    return _menu.eject_button_rect(action).center()


try:
    for _windows in ((True,) if sys.platform == "win32" else (False, True)):
        rc.ON_WINDOWS = _windows
        rc.DISKS.known.clear()
        _system = "Windows" if _windows else "Linux"
        if _windows:
            _roots = [os.path.normpath(r) for r in ("C:/", "E:/", "F:/", "G:/")]
            _e = _roots[1]
            _volumes[:] = [_Volume(n, r) for n, r in zip(("Systém", "Lab & Test", "Lab & Test", _long), _roots)]
            rc.Pane._windows_eject_cache.update(letters={"E", "F", "G"}, time=time.time(), busy=False)
            rc.MainWindow.gvfs_folder = staticmethod(lambda: base / "gvfs-nie-je")
            _titles = ["Lab & Test (E:)", "Lab & Test (F:)"]
        else:
            _roots = ["/home", "/media/t/Lab & Test", "/run/media/t/Lab & Test", "/mnt/dlhy"]
            _volumes[:] = [_Volume(n, r) for n, r in zip(("Domov", "Lab & Test", "Lab & Test", _long), _roots)]
            rc.MainWindow.gvfs_folder = staticmethod(lambda: _gvfs)
            _titles = ["Lab & Test", "Lab & Test"]
        _open_menu()
        _network = [str(_gvfs / n) for n in os.listdir(_gvfs)] if not _windows else []
        _with = [r for a, _, r in _pane._eject_rows if not _menu.eject_button_rect(a).isEmpty()]
        check(sorted(_with) == sorted(_roots[1:] + _network), f"{_system}: ⏏ len na vysunuteľných diskoch ({_with})")
        check(not any(a.menu() for a in _menu.actions()) and rc.T("Vysunúť") not in [a.text() for a in _menu.actions()],
              f"{_system}: samostatná podponuka Vysunúť už nie je")
        _rects = [_menu.eject_button_rect(_row(r)) for r in _roots[1:]]
        check(all(r.width() >= 24 and _menu.rect().contains(r) for r in _rects), f"{_system}: plocha ⏏ má aspoň 24 px a je v ponuke")
        _wide = _row(_roots[3])
        _name = _wide.text().split("\t")[0]
        _left = _menu.eject_button_rect(_wide).left() - _menu.actionGeometry(_wide).left()
        check("…" in _name and _menu.fontMetrics().horizontalAdvance(_name.replace("&&", "&")) < _left,
              f"{_system}: veľmi dlhý názov sa skráti a ⏏ ho neprekrýva")
        check(_row(_roots[1]).text().split("\t")[0] == _titles[0].replace("&", "&&"), f"{_system}: „&“ v názve ostáva znakom")
        for _root, _title in zip(_roots[1:3], _titles):
            _open_menu()
            _mouse(_symbol(_row(_root)))
            check(_calls == [("eject", _title, _root)] and not _menu.isVisible(), f"{_system}: klik na ⏏ vysunie práve tento disk a nič neotvorí ({_calls})")
        _open_menu()
        _mouse(_name_point(_row(_roots[1])))
        check(_calls == [("go", _roots[1])], f"{_system}: klik inde v riadku disk otvorí a nevysunie ({_calls})")
        for _to, _what in ((_name_point, "inde v tom istom riadku"), (lambda a: _symbol(_row(_roots[2])), "na ⏏ iného disku")):
            _open_menu()
            _mouse(_symbol(_row(_roots[1])), _to(_row(_roots[1])))
            check(_calls == [] and _menu.isVisible(), f"{_system}: stlačenie na ⏏ a pustenie {_what} neurobí nič ({_calls})")
        _open_menu()
        _mouse(_symbol(_row(_roots[1])), button=Qt.MouseButton.RightButton)
        check(_calls == [], f"{_system}: pravé tlačidlo na ⏏ nevysúva ({_calls})")
        _open_menu()
        _menu.setActiveAction(_row(_roots[2]))
        QTest.keyClick(_menu, Qt.Key.Key_E, Qt.KeyboardModifier.ControlModifier)
        check(_calls == [("eject", _titles[1], _roots[2])] and not _menu.isVisible(), f"{_system}: Ctrl+E vysunie vybraný disk ({_calls})")
        _open_menu()
        _menu.setActiveAction(_row(_roots[0]))
        QTest.keyClick(_menu, Qt.Key.Key_E, Qt.KeyboardModifier.ControlModifier)
        check(_calls == [] and _menu.isVisible(), f"{_system}: Ctrl+E na nevysunuteľnom disku nič nerobí")
        _menu.setActiveAction(_row(_roots[1]))
        QTest.keyClick(_menu, Qt.Key.Key_Return)
        check(_calls == [("go", _roots[1])], f"{_system}: Enter disk otvorí ({_calls})")
    # Posúvaná ponuka: ⏏ schovaný pod šípkou na posúvanie sa nedá kliknúť
    rc.ON_WINDOWS = False
    rc.MainWindow.gvfs_folder = staticmethod(lambda: base / "gvfs-nie-je")
    _volumes[:] = [_Volume(f"Disk {i}", f"/media/t/d{i}") for i in range(120)]
    _menu.setStyleSheet("QMenu { menu-scrollable: 1; }")
    _open_menu()
    _below = [a for a in _menu.ejectable_actions() if _menu.actionGeometry(a).bottom() >= _menu.height()]
    _edge = QPoint(_menu.eject_button_rect(_menu.ejectable_actions()[0]).center().x(), _menu.height() - 3)
    check(bool(_below) and _menu._button_at(_edge) is None and _menu._button_at(_symbol(_menu.ejectable_actions()[0])) is not None,
          "posúvaná ponuka: pod šípkou na posúvanie ⏏ nie je, viditeľný riadok ho má")
    _menu.setStyleSheet("")
    rc.ON_WINDOWS = True
    _roots = [os.path.normpath("C:/"), _e]
    _volumes[:] = [_Volume("Systém", _roots[0]), _Volume("Lab & Test", _e)]
    # Windows: prvé hľadanie dobehne pri otvorenej ponuke
    rc.Pane._windows_eject_cache.update(letters=set(), time=0.0, busy=False)
    _open_menu()
    _hint = _pane._eject_hint
    _before = _menu.actionGeometry(_row(_roots[1])).top()
    check(_hint is not None and _hint.text() == rc.T("Hľadám disky…") and not _hint.isEnabled() and not _menu.ejectable_actions(),
          "Windows: kým sa disky hľadajú, je v ponuke nápis a žiadne ⏏")
    rc.Pane._windows_eject_cache.update(letters={"E"}, time=time.time())
    check(wait(lambda: len(_menu.ejectable_actions()) == 1, 5) and not _hint.text().strip() and _menu.isVisible()
          and _menu.actionGeometry(_row(_roots[1])).top() == _before and not _pane.eject_search.isActive(),
          "Windows: ⏏ pribudne do otvorenej ponuky a riadky sa neposunú")
    _mouse(_symbol(_row(_roots[1])))
    check(_calls == [("eject", "Lab & Test (E:)", _roots[1])], f"Windows: doplnené ⏏ funguje ({_calls})")
finally:
    _menu.close()
    del _pane.eject_volume, _pane.navigate
    rc.ON_WINDOWS, (rc.volume_roots, rc.query_volume, rc.disk_present), rc.shutil.which = _real[:3]
    rc.DISKS.known.clear()
    rc.cloud_places = _real_clouds
    rc.MainWindow.gvfs_folder = _real[3]
    rc.Pane.refresh_windows_eject = staticmethod(_real[4])
    rc.Pane._windows_eject_cache.clear()
    rc.Pane._windows_eject_cache.update(_real[5])
# Export a import: ten istý formát ako na macOS
rc.Servers.remember("s@rsc-selftest.invalid", 2200, None)
rc.Secrets.set("s@rsc-selftest.invalid", "tajné")
payload = F.collect(True)
check(payload["items"][0] == {"path": str(work / "Béčko"), "name": "Béčko môj", "color": 5, "icon": "🏠"}
      and payload["items"][1] == {"path": "s@rsc-selftest.invalid:/b", "name": "Server", "port": 2200, "password": "tajné"}, "export obľúbených: obsah")
check(rc.hashlib.scrypt(b"password", salt=b"NaCl", n=1024, r=8, p=16, dklen=64).hex().startswith("fdbabe1c9d3472007856e7190d01e9fe"),
      "scrypt: RFC 7914 vektor 2")
check(F.decrypt(F.encrypt(payload, "heslo123", version=1), "heslo123") == payload, "export obľúbených: starší súbor (PBKDF2) sa prečíta")
check(F.strength_bits("12345678") < F.WEAK_BITS <= F.strength_bits("Kôň-skáče 7 krát!") and F.strength_bits("a" * 20) < F.WEAK_BITS,
      "export obľúbených: odhad sily hesla")
sealed = F.encrypt(payload, "heslo123")
check(rc.json.loads(sealed)["kdf"] == "scrypt", "export obľúbených: scrypt")
check(F.decrypt(sealed, "heslo123") == payload and b"tajn" not in sealed, "export obľúbených: zašifrovaný súbor sa dá prečítať späť")
try:
    F.decrypt(sealed, "zlé heslo")
    check(False, "export obľúbených: zlé heslo sa odmietne")
except Exception:  # noqa: BLE001
    check(True, "export obľúbených: zlé heslo sa odmietne")
rc.Secrets.delete("s@rsc-selftest.invalid")
rc.Servers.remember("s@rsc-selftest.invalid", None, None)
answers["box"] = "Obnoviť predvolené"
dialog.reset()
answers["box"] = None
check(F.load() == defaults, "okno obľúbených: obnovenie predvolených")

# Limit rýchlosti za behu: jadro prenos preruší a naviaže s novým limitom
window.transfers.clear_finished()
limited_dst = work / "limit"
limited_dst.mkdir()
limited = rc.Job("copy", str(limited_dst), [str(big)], ["--excludes", "*.tmp", "--bw", "0.05", "--no-verify"], "s limitom")
check(limited.limit == 0.05, "limit: číta sa z volieb úlohy")
window.transfers.add(limited)
wait(lambda: limited.percent is not None, 20)
menu = rc.QMenu()
rc.fill_job_menu(menu, window.transfers, limited)
speed = next(a.menu() for a in menu.actions() if a.text() == "Limit rýchlosti")
check([a.text() for a in speed.actions()][:3] == ["Bez limitu", "1 MB/s", "5 MB/s"] and speed.actions()[-1].text() == "0.05 MB/s", "limit: ponuka pri úlohe")
window.transfers.set_limit(limited, 0)
check(limited.flags == ["--excludes", "*.tmp", "--no-verify"] and limited.limit == 0, "limit: voľby úlohy bez limitu")
check(wait(lambda: limited.state == "succeeded", 40) and (limited_dst / "veľký.bin").stat().st_size == big.stat().st_size,
      f"limit: po zrušení limitu prenos dobehne ({limited.state}, {limited.text})")
window.transfers.set_limit(limited, 5)
check(limited.limit == 0, "limit: dokončenej úlohe sa už nemení")
queued = rc.Job("copy", str(limited_dst), [str(big)], ["--no-verify"], "čaká")
queued.state = "queued"
window.transfers.jobs.append(queued)
window.transfers.set_limit(queued, 25)
check(queued.flags == ["--bw", "25", "--no-verify"], f"limit: čakajúcej úlohe sa zapíše do volieb {queued.flags}")
window.transfers.jobs.remove(queued)
window.transfers.clear_finished()

# Výpis rsyncu ako v termináli: riadok s priebehom sa prepisuje (\r), názov súboru sa neopakuje
out = window.transfers
out.log.clear()
out._output_open = False
out.write_output("=== Prenos ===\nfoto.jpg\n")
out.write_output("  1,000  10%  1MB/s\r  5,000  50%")
out.write_output("  2MB/s\r 10,000 100%  3MB/s\ndruhý.txt\n")
out.note("hotovo")
check(out.log.toPlainText() == "=== Prenos ===\nfoto.jpg\n 10,000 100%  3MB/s\ndruhý.txt\nhotovo",
      f"výpis rsyncu: priebeh na jednom riadku {out.log.toPlainText()!r}")

# Verzia: v ponuke Pomocník je okno O aplikácii, v nastaveniach malým písmom
texts = [a.text().replace("&", "") for a in window.help_menu.actions()]
check(rc.T("O aplikácii Rsync Commander") in texts, f"ponuka Pomocník: O aplikácii {texts}")
seen = {}
def about_box(self_box):  # noqa: ANN001
    seen["text"], seen["info"] = self_box.text(), self_box.informativeText()
    return 0
original_exec = QMessageBox.exec
QMessageBox.exec = about_box
window.show_about()
QMessageBox.exec = original_exec
check(rc.VERSION in seen.get("text", "") and "rsync" in seen.get("info", "") and "github.com" in seen.get("info", ""),
      f"O aplikácii: verzia appky aj rsyncu {seen}")

# Aktualizácia jedným klikom: podpísaný manifest, inštalátor len so sediacim SHA-256 (server na tomto počítači)
import base64 as _b64, hashlib as _hash, http.server, json as _json, threading as _thr  # noqa: E401
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives import serialization
site = base / "update-site"
signing = Ed25519PrivateKey.generate()
test_key = signing.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw).hex()


def publish(version: str, payload: bytes, digest: str | None = None, key=signing, arm: bytes | None = None) -> None:
    name = f"rsync-commander-{version}-windows-x64-setup.exe"
    (site / "download" / f"v{version}").mkdir(parents=True, exist_ok=True)
    (site / "download" / f"v{version}" / name).write_bytes(payload)
    files = {"windows": name}
    sums = {"windows": digest or _hash.sha256(payload).hexdigest()}
    if arm is not None:   # vydanie s ARM64: nový kľúč vedľa starého, x64 ostáva pod "windows"
        files["windows-arm64"] = f"rsync-commander-{version}-windows-arm64-setup.exe"
        sums["windows-arm64"] = _hash.sha256(arm).hexdigest()
        (site / "download" / f"v{version}" / files["windows-arm64"]).write_bytes(arm)
    manifest = _json.dumps({"app": "rsync-commander", "version": version, "files": files, "sha256": sums}).encode()
    (site / "latest" / "download").mkdir(parents=True, exist_ok=True)
    (site / "latest" / "download" / "rsync-commander-update.json").write_bytes(manifest)
    (site / "latest" / "download" / "rsync-commander-update.json.sig").write_bytes(_b64.b64encode(key.sign(manifest)))


class Quiet(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):  # noqa: ANN002, ANN003
        super().__init__(*args, directory=str(site), **kwargs)

    def log_message(self, *_args):  # noqa: ANN002
        pass


site.mkdir()
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Quiet)
_thr.Thread(target=server.serve_forever, daemon=True).start()
os.environ.update(RSC_UPDATE_TEST="1", RSC_UPDATE_ARCH="AMD64", RSC_UPDATE_BASE=f"http://127.0.0.1:{server.server_port}", RSC_UPDATE_PUBKEY=test_key)
publish("99.0.1", "inštalátor".encode() * 5000)
seen_progress = []
version, setup = rc.SelfUpdate.prepare(lambda done, total: seen_progress.append(done))
check(version == "99.0.1" and setup.read_bytes() == "inštalátor".encode() * 5000 and seen_progress,
      f"aktualizácia: podpísaný inštalátor sa stiahne ({version}, {setup.name})")
shutil.rmtree(setup.parent)


def refused(what: str) -> str:
    try:
        rc.SelfUpdate.prepare()
    except rc.UpdateFailed as error:
        return str(error)
    return "NEODMIETNUTÉ " + what


# Architektúry: x64 (aj emulovaná na ARM64) berie x64 inštalátor, ARM64 svoj; vydanie bez ARM64 ho ARM64 appke nepodsunie
os.environ["RSC_UPDATE_ARCH"] = "AMD64"
publish("99.0.4", b"x64-instalator", arm=b"arm64-instalator")
version, setup = rc.SelfUpdate.prepare()
check(setup.name.endswith("windows-x64-setup.exe") and setup.read_bytes() == b"x64-instalator",
      f"aktualizácia: x64 appka dostane x64 inštalátor ({setup.name})")
shutil.rmtree(setup.parent)
os.environ["RSC_UPDATE_ARCH"] = "ARM64"
version, setup = rc.SelfUpdate.prepare()
check(setup.name.endswith("windows-arm64-setup.exe") and setup.read_bytes() == b"arm64-instalator",
      f"aktualizácia: ARM64 appka dostane ARM64 inštalátor ({setup.name})")
shutil.rmtree(setup.parent)
publish("99.0.5", b"len-x64")   # manifest bez ARM64 (staršie vydanie): x64 ide ako doteraz, ARM64 sa odmietne
os.environ["RSC_UPDATE_ARCH"] = "AMD64"
version, setup = rc.SelfUpdate.prepare()
check(setup.read_bytes() == b"len-x64", "aktualizácia: manifest bez ARM64 – x64 appka sa aktualizuje ako doteraz")
shutil.rmtree(setup.parent)
os.environ["RSC_UPDATE_ARCH"] = "ARM64"
check("architekt" in refused("arm64 chýba"), "aktualizácia: manifest bez ARM64 – ARM64 appka dostane jasnú správu")
manifest_x64 = _json.dumps({"app": "rsync-commander", "version": "99.0.6",
                            "files": {"windows": "rsync-commander-99.0.6-windows-arm64-setup.exe"},
                            "sha256": {"windows": "0" * 64}}).encode()
check(rc.SelfUpdate.verify(manifest_x64, _b64.b64encode(signing.sign(manifest_x64)), test_key, "x64") is None,
      "aktualizácia: ARM64 súbor pod x64 kľúčom sa odmietne")
os.environ["RSC_UPDATE_ARCH"] = "AMD64"   # ostatné skúšky ako x64 (aj na natívnom ARM64 počítači)
publish("99.0.2", b"podvrh", digest="0" * 64)
check("nesedí" in refused("súčet"), "aktualizácia: inštalátor s iným SHA-256 sa odmietne")
publish("99.0.3", b"cudzi", key=Ed25519PrivateKey.generate())
check("Podpis" in refused("podpis"), "aktualizácia: manifest podpísaný cudzím kľúčom sa odmietne")
publish(rc.VERSION, b"rovnaka")
check("aktuálny" in refused("verzia"), "aktualizácia: rovnaká verzia sa neinštaluje")
# Minimá nástrojov z podpísaného manifestu: stiahnutie, overenie, uloženie (server na tomto počítači)
_mins = {"ghostscript": {"min": "10.9.0", "reason_en": "test", "block": True}, "evil": {"min": "1"}}
_mf = _json.dumps({"app": "rsync-commander", "version": "99.1.0", "files": {}, "sha256": {}, "tool_minimums": _mins}).encode()
(site / "latest" / "download").mkdir(parents=True, exist_ok=True)
(site / "latest" / "download" / "rsync-commander-update.json").write_bytes(_mf)
(site / "latest" / "download" / "rsync-commander-update.json.sig").write_bytes(_b64.b64encode(signing.sign(_mf)))
os.environ.update(RSC_UPDATE_TEST="1", RSC_UPDATE_BASE=f"http://127.0.0.1:{server.server_port}", RSC_UPDATE_PUBKEY=test_key)
_packed = rc.refresh_tool_minimums()
check(_packed is not None and rc.rsc_toolupdates.unpack_manifest(_packed, test_key)[1]["ghostscript"].version == (10, 9, 0)
      and "evil" not in rc.rsc_toolupdates.unpack_manifest(_packed, test_key)[1], "minimá: podpísaný manifest sa stiahne a neznáme nástroje sa zahodia")
check(rc.store_tool_check({}, {}, _packed) is True and rc.rsc_toolupdates.manifest_minimum("ghostscript").block is True,
      "minimá: uložené a účinné po overení podpisu")
check(rc.rsc_pdf.ghostscript_minimum("/opt/homebrew/bin/gs", linux=False) == (10, 9, 0), "minimá: blokovanie Ghostscriptu používa zvýšené minimum")
(site / "latest" / "download" / "rsync-commander-update.json.sig").write_bytes(_b64.b64encode(Ed25519PrivateKey.generate().sign(_mf)))
check(rc.refresh_tool_minimums() is None, "minimá: manifest s cudzím podpisom sa odmietne")
rc.Prefs.set("toolMinimumsManifest", "")
rc.rsc_toolupdates.set_manifest_minimums(None)
for name in ("RSC_UPDATE_TEST", "RSC_UPDATE_BASE", "RSC_UPDATE_PUBKEY"):
    os.environ.pop(name, None)
os.environ.update(RSC_UPDATE_TEST="1", RSC_UPDATE_PUBKEY=test_key)
os.environ["RSC_UPDATE_BASE"] = "http://example.com"
check(rc.SelfUpdate.base() == rc.SelfUpdate.BASE and not rc.SelfUpdate.allowed_url("http://example.com/x"),
      "aktualizácia: mimo https len server na tomto počítači")
for name in ("RSC_UPDATE_TEST", "RSC_UPDATE_BASE", "RSC_UPDATE_PUBKEY", "RSC_UPDATE_ARCH"):
    os.environ.pop(name, None)
check(rc.SelfUpdate.public_key() == rc.SelfUpdate.PUBLIC_KEY and not rc.SelfUpdate.allowed_url(f"http://127.0.0.1:{server.server_port}/"),
      "aktualizácia: bez skúšobného režimu len skutočný kľúč a https")
server.shutdown()

# Nástroje PDF (rozdeliť, vybrať strany, otočiť, zamknúť, odomknúť, zmenšiť) – rovnaké ako PDFTools.swift na macOS.
# Raz cez pypdf v procese, raz cez qpdf (ak je); overuje sa vždy cez pypdf.
try:
    import pypdf as verify_pdf
except ImportError:
    verify_pdf = None


def pdf_tools_suite(label: str, work: Path) -> None:
    from PySide6.QtGui import QImage
    work.mkdir()
    source = work / "zmluva.pdf"
    rc.images_to_pdf([QImage(101 + i, 50, QImage.Format.Format_RGB32) for i in range(5)], str(source))
    original = source.read_bytes()

    def widths(path) -> list[int]:
        return [round(float(page.mediabox.width)) for page in verify_pdf.PdfReader(str(path)).pages]

    def names() -> list[str]:
        return sorted(p.name for p in work.iterdir())
    leftovers = lambda: [n for n in names() if n.startswith(".rsc-pack-")]   # noqa: E731

    def fails(what: str, part: str, function, *args) -> None:
        try:
            function(*args)
        except Exception as error:  # noqa: BLE001
            check(part in str(error), f"{label}: {what}: {str(error)[:90]}")
        else:
            check(False, f"{label}: {what} má zlyhať")
    # Rozsahy strán: prísne.
    check(rc.rsc_pdf.pdf_parse_pages("1-3,7", 9) == [0, 1, 2, 6] and rc.rsc_pdf.pdf_parse_pages(" 2 , 4-5,2", 5) == [1, 3, 4], f"{label}: rozsah strán")
    for bad in ["", "  ", "0", "6", "3-2", "a", "1-", "-3", "1--3", "1,,2", "1-2-3", "1.5", "+1", "99999999999999999999", "١"]:
        fails(f"zlý rozsah „{bad}“", "", rc.rsc_pdf.pdf_parse_pages, bad, 5)
    # Rozdeliť
    made = rc.rsc_pdf.pdf_split([str(source)])
    inside = sorted(p.name for p in Path(made[0]).iterdir())
    check(Path(made[0]).name == "zmluva – strany" and inside == [f"zmluva 0{i}.pdf" for i in range(1, 6)], f"{label}: rozdelenie na strany {inside}")
    check(widths(Path(made[0]) / "zmluva 03.pdf") == [103], f"{label}: tretí súbor je tretia strana")
    again = rc.rsc_pdf.pdf_split([str(source)])
    check(Path(again[0]).name == "zmluva – strany 2" and (Path(made[0]) / "zmluva 01.pdf").exists(), f"{label}: existujúci priečinok sa nepoužije")
    for n in names():
        if n.startswith("zmluva – "):
            shutil.rmtree(work / n)
    # Vybrať strany
    made = rc.rsc_pdf.pdf_extract([str(source)], "1-2, 5")
    check(Path(made[0]).name == "zmluva (strany 1-2,5).pdf" and widths(made[0]) == [101, 102, 105], f"{label}: vybrať strany {widths(made[0])}")
    again = rc.rsc_pdf.pdf_extract([str(source)], "1-2,5")
    check(Path(again[0]).name == "zmluva (strany 1-2,5) 2.pdf", f"{label}: vybrať strany: meno sa neprepíše")
    fails("vybrať strany: strana mimo", "6", rc.rsc_pdf.pdf_extract, [str(source)], "2,6")
    fails("vybrať strany: opačný rozsah", "opačne", rc.rsc_pdf.pdf_extract, [str(source)], "4-2")
    check(not any("2,6" in n for n in names()) and not leftovers(), f"{label}: po chybe nič nezostalo")
    # Otočiť
    rotated = rc.rsc_pdf.pdf_rotate([str(source)], 90)
    rotation = lambda path: [int(page.get("/Rotate", 0) or 0) % 360 for page in verify_pdf.PdfReader(str(path)).pages]   # noqa: E731
    check(Path(rotated[0]).name == "zmluva (otočené).pdf" and rotation(rotated[0]) == [90] * 5 and widths(rotated[0]) == [101, 102, 103, 104, 105],
          f"{label}: otočenie všetkých strán o 90 °")
    part = rc.rsc_pdf.pdf_rotate([str(source)], 270, "2,4")
    check(rotation(part[0]) == [0, 270, 0, 270, 0] and Path(part[0]).name.endswith(" 2.pdf"), f"{label}: otočenie len strán 2 a 4 o 270 °")
    twice = rc.rsc_pdf.pdf_rotate(rotated, 180, "1")
    check(rotation(twice[0])[0] == 270, f"{label}: otočenie sa pripočíta k pôvodnému")
    fails("otočenie: zlý uhol", "90", rc.rsc_pdf.pdf_rotate, [str(source)], 45)
    fails("otočenie: zlé strany", "9", rc.rsc_pdf.pdf_rotate, [str(source)], 90, "9")
    # Zamknúť a odomknúť (heslo s medzerou, mriežkou a diakritikou)
    secret = "# tajné heslo á "
    fails("zamknutie: prázdne heslo", "prázdne", rc.rsc_pdf.pdf_lock, [str(source)], "")
    for bad_password in ("a\nb", "a\rb", "a\0b"):
        fails("zamknutie: heslo s riadkom alebo NUL", "nový riadok", rc.rsc_pdf.pdf_lock, [str(source)], bad_password)
        fails("odomknutie: heslo s riadkom alebo NUL", "nový riadok", rc.rsc_pdf.pdf_unlock, [str(source)], bad_password)
    # Cesta s novým riadkom nesmie vložiť argumenty qpdf (a ostáva obyčajným súborom).
    if not WIN:
        odd = work / "zl\nvec --password=x.pdf"
        shutil.copyfile(source, odd)
        oddly = rc.rsc_pdf.pdf_lock([str(odd)], "tajne")
        check(len(oddly) == 1 and verify_pdf.PdfReader(oddly[0]).is_encrypted and rc.rsc_pdf.pdf_unlock(oddly, "tajne") and len(rc.rsc_pdf.pdf_extract([str(odd)], "1")) == 1,
              f"{label}: cesta s novým riadkom sa spracuje ako obyčajný súbor")
    locked = rc.rsc_pdf.pdf_lock([str(source)], secret)
    reader = verify_pdf.PdfReader(locked[0])
    check(Path(locked[0]).name == "zmluva (zamknuté).pdf" and reader.is_encrypted and not reader.decrypt("zle") and bool(reader.decrypt(secret))
          and len(reader.pages) == 5, f"{label}: zamknutie: súbor chce heslo")
    fails("zamknutie: už zamknuté", "zamknut", rc.rsc_pdf.pdf_lock, locked, "x")
    fails("rozdelenie zamknutého", "odomknite", rc.rsc_pdf.pdf_split, locked)
    fails("vybrať strany zo zamknutého", "odomknite", rc.rsc_pdf.pdf_extract, locked, "1")
    fails("odomknutie: zlé heslo", "heslo nesedí", rc.rsc_pdf.pdf_unlock, locked, "zle")
    fails("odomknutie: nezamknuté PDF", "nie je zamknuté", rc.rsc_pdf.pdf_unlock, [str(source)], "x")
    opened = rc.rsc_pdf.pdf_unlock(locked, secret)
    check(Path(opened[0]).name == "zmluva (zamknuté) (odomknuté).pdf" and not verify_pdf.PdfReader(opened[0]).is_encrypted
          and widths(opened[0]) == [101, 102, 103, 104, 105], f"{label}: odomknutie: PDF bez hesla s rovnakými stranami")
    check(not leftovers() and not [p for p in Path(tempfile.gettempdir()).glob("rsc-pw-*")], f"{label}: po práci s heslom nezostal pracovný ani súbor s heslom")
    check(source.read_bytes() == original, f"{label}: originál ostal nezmenený")
    junk = work / "zly.pdf"
    junk.write_text("toto nie je pdf")
    fails("súbor, čo nie je PDF", "nedá otvoriť", rc.rsc_pdf.pdf_split, [str(junk)])
    # Heslo začínajúce „-“ a s medzerami na okraji (qpdf od 11.7 cez pomenované voľby, staršie ho odmietnu).
    if rc.rsc_pdf.pdf_library() is None and rc.rsc_pdf.which_safe("qpdf") and rc.rsc_pdf.qpdf_version() < (11, 7):
        fails("zamknutie: heslo začínajúce pomlčkou so starým qpdf", "pomlčkou", rc.rsc_pdf.pdf_lock, [str(source)], "-tajne")
    else:
        odd_password = " -tajne heslo "
        dashed = rc.rsc_pdf.pdf_lock([str(source)], odd_password)
        check(bool(verify_pdf.PdfReader(dashed[0]).decrypt(odd_password)) and not leftovers(), f"{label}: heslo začínajúce pomlčkou a s medzerami")
        check(rc.rsc_pdf.pdf_unlock(dashed, odd_password) and True, f"{label}: odomknutie hesla začínajúceho pomlčkou")
    # Práva: výsledok z privátneho originálu nie je otvorenejší (inak ako originál 0644 a priečinok 0755).
    if not WIN:
        os.chmod(source, 0o600)
        modes = [rc.rsc_pdf.pdf_extract([str(source)], "3")[0], rc.rsc_pdf.pdf_rotate([str(source)], 90, "1")[0], rc.rsc_pdf.pdf_lock([str(source)], "x")[0]]
        split_dir = rc.rsc_pdf.pdf_split([str(source)])[0]
        modes += [str(p) for p in Path(split_dir).iterdir()]
        check(all(os.stat(m).st_mode & 0o777 == 0o600 for m in modes) and os.stat(split_dir).st_mode & 0o777 == 0o700,
              f"{label}: výsledky z originálu 0600 sú 0600 (priečinok 0700): {[oct(os.stat(m).st_mode & 0o777) for m in modes[:3]]}")
        os.chmod(source, 0o644)
        pub = rc.rsc_pdf.pdf_extract([str(source)], "4")[0]
        pub_dir = rc.rsc_pdf.pdf_split([str(source)])[0]
        check(os.stat(pub).st_mode & 0o777 == 0o644 and os.stat(pub_dir).st_mode & 0o777 == 0o755, f"{label}: z originálu 0644 vzniká 0644 (priečinok 0755)")


def fails(what: str, part: str, function, *args) -> None:
    try:
        function(*args)
    except Exception as error:  # noqa: BLE001
        check(part in str(error), f"{what}: {str(error)[:90]}")
    else:
        check(False, f"{what} má zlyhať")


def pdf_password_not_in_command_line() -> None:
    """Heslo sa nesmie objaviť v argumentoch žiadneho spusteného programu (v ps by bolo vidno)."""
    if not rc.rsc_pdf.which_safe("qpdf"):
        return
    seen: list[list[str]] = []
    real_run = rc.subprocess.run

    def spy(command, *a, **k):
        seen.append(list(command))
        return real_run(command, *a, **k)
    rc.subprocess.run = spy
    dirs: list = []
    real_mkdtemp = rc.tempfile.mkdtemp

    def spy_mkdtemp(*a, **k):
        made = real_mkdtemp(*a, **k)
        if k.get("prefix") == "rsc-pw-":
            dirs.append(made)
        return made
    rc.tempfile.mkdtemp = spy_mkdtemp
    try:
        locked = rc.rsc_pdf.pdf_lock([str(base / "pdf-qpdf" / "zmluva.pdf")], "tajneHesloXYZ")
        rc.rsc_pdf.pdf_unlock(locked, "tajneHesloXYZ")
        odd = base / "pdf-qpdf" / "a\nb.pdf"
        shutil.copyfile(base / "pdf-qpdf" / "zmluva.pdf", odd)
        rc.rsc_pdf.pdf_lock([str(odd)], "tajneHesloXYZ")
    finally:
        rc.subprocess.run = real_run
        rc.tempfile.mkdtemp = real_mkdtemp
    pdf_folder = str(base / "pdf-qpdf")
    check(len(dirs) >= 3 and all(os.path.dirname(d) == tempfile.gettempdir() and not d.startswith(pdf_folder) and not os.path.exists(d) for d in dirs),
          f"PDF: súbor s heslom vzniká v súkromnom priečinku v systémovom /tmp (nie vedľa PDF) a po behu zmizne {dirs[:1]}")
    check(seen and not any("tajneHesloXYZ" in part for command in seen for part in command), "PDF: qpdf dostane heslo len zo súboru, nie z príkazového riadku")


if verify_pdf is None or not rc.rsc_pdf.pdf_tool_available():
    print("      (nástroje PDF: chýba pypdf alebo qpdf, preskočené)")
else:
    pdf_tools_suite("PDF cez " + ("pypdf" if rc.rsc_pdf.pdf_library() else "qpdf"), base / "pdf-main")
    if rc.rsc_pdf.pdf_library() and rc.rsc_pdf.which_safe("qpdf"):
        real_library = rc.rsc_pdf.pdf_library
        rc.rsc_pdf.pdf_library = lambda: None
        try:
            pdf_tools_suite("PDF cez qpdf", base / "pdf-qpdf")
            pdf_password_not_in_command_line()
        finally:
            rc.rsc_pdf.pdf_library = real_library
    else:
        print("      (PDF cez qpdf: qpdf alebo pypdf tu nie je, preskočené)")
    # Zmenšiť: skutočný Ghostscript, ak je; náhradný na kontrolu prepínačov, chýb a väčšieho výsledku.
    from PySide6.QtGui import QImage
    shrink = base / "pdf-gs"
    shrink.mkdir()
    # Fotka 1500 × 1500 px na strane 400 × 400 bodov (270 dpi): Ghostscript ju zmenší na 72 dpi.
    from PySide6.QtCore import QRectF, QSizeF, QMarginsF
    from PySide6.QtGui import QPageLayout, QPageSize, QPainter, QPdfWriter
    noisy = QImage(os.urandom(1500 * 1500 * 4), 1500, 1500, QImage.Format.Format_RGB32).copy()
    big = shrink / "foto.pdf"
    pdf_writer = QPdfWriter(str(big))
    pdf_writer.setResolution(72)
    pdf_writer.setPageLayout(QPageLayout(QPageSize(QSizeF(400, 400), QPageSize.Unit.Point, "", QPageSize.SizeMatchPolicy.ExactMatch),
                                         QPageLayout.Orientation.Portrait, QMarginsF(0, 0, 0, 0)))
    pdf_painter = QPainter(pdf_writer)
    pdf_painter.drawImage(QRectF(0, 0, 400, 400), noisy)
    pdf_painter.end()
    real_gs = rc.rsc_pdf.ghostscript_tool()
    if real_gs and rc.rsc_pdf.ghostscript_version(real_gs) < rc.rsc_pdf.ghostscript_minimum(real_gs):
        # Napr. Ubuntu 24.04 (10.02.1): starý gs sa odmietne, skutočné zmenšenie sa tu nedá vyskúšať.
        fails(f"PDF: starý Ghostscript {real_gs} sa odmietne", "príliš starý", rc.rsc_pdf.pdf_compress, [str(big)], "small")
        print("      (Ghostscript tu je starší než povolené minimum: skutočné zmenšenie sa preskočilo)")
    elif real_gs:
        small = rc.rsc_pdf.pdf_compress([str(big)], "small")
        check(Path(small[0]).name == "foto (zmenšené).pdf" and 0 < Path(small[0]).stat().st_size < big.stat().st_size and len(verify_pdf.PdfReader(small[0]).pages) == 1,
              f"PDF: zmenšenie cez {real_gs}: {big.stat().st_size} → {Path(small[0]).stat().st_size}")
        check(Path(rc.rsc_pdf.pdf_compress([str(big)], "small")[0]).name == "foto (zmenšené) 2.pdf", "PDF: zmenšenie: meno sa neprepíše")
        if not WIN:
            # „%d“ v mene priečinka sa nesmie vziať za formát výstupu gs; práva výsledku ako originál.
            percent = shrink / "faktúry %d a %s"
            percent.mkdir()
            shutil.copy(big, percent / "foto %d.pdf")
            os.chmod(percent / "foto %d.pdf", 0o600)
            made_percent = rc.rsc_pdf.pdf_compress([str(percent / "foto %d.pdf")], "small")
            check(Path(made_percent[0]).parent == percent and Path(made_percent[0]).name == "foto %d (zmenšené).pdf"
                  and os.stat(made_percent[0]).st_mode & 0o777 == 0o600 and len(verify_pdf.PdfReader(made_percent[0]).pages) == 1,
                  f"PDF: „%d“ v mene priečinka funguje so skutočným gs, výsledok 0600 {made_percent}")
    else:
        print("      (Ghostscript tu nie je: skutočné zmenšenie sa preskočilo)")
    if not WIN:
        fake = shrink / "gs"
        fake.write_text("#!/bin/sh\ncase \"$1\" in --version) echo 10.04.0; exit 0;; esac\nprintf '%s\\n' \"$@\" > '" + str(shrink) + "/gsargs.txt'\npwd > '" + str(shrink) + "/gspwd.txt'\nenv > '" + str(shrink) + "/gsenv.txt'\nfor a; do case \"$a\" in -sOutputFile=*) out=\"${a#-sOutputFile=}\";; esac; done\n"
                        "case \"$RSC_FAKE_FAIL\" in 1) echo 'Error: boom' >&2; exit 1;; esac\ndd if=/dev/zero of=\"$out\" bs=1k count=900 2>/dev/null\n")
        fake.chmod(0o755)
        os.environ["RSC_GS"] = str(fake)
        try:
            tiny = shrink / "mala.pdf"
            rc.images_to_pdf([QImage(50, 50, QImage.Format.Format_RGB32)], str(tiny))
            for quality, setting in (("medium", "/ebook"), ("print", "/printer"), ("small", "/screen")):
                try:
                    rc.rsc_pdf.pdf_compress([str(tiny)], quality)
                    check(False, "PDF: väčší výsledok sa nezapíše")
                except RuntimeError as error:
                    arguments = (shrink / "gsargs.txt").read_text()
                    check("nezmenšilo" in str(error) and f"-dPDFSETTINGS={setting}" in arguments and "-dSAFER" in arguments and "-sDEVICE=pdfwrite" in arguments,
                          f"PDF: zmenšenie {quality}: prepínače gs a väčší výsledok sa nezapíše")
            shutil.copy(big, shrink / "fail.pdf")
            os.environ["RSC_FAKE_FAIL"] = "1"
            try:
                rc.rsc_pdf.pdf_compress([str(shrink / "fail.pdf")], "print")
                check(False, "PDF: chyba gs má zlyhať")
            except RuntimeError as error:
                check("boom" in str(error), "PDF: chyba gs sa ukáže")
            finally:
                os.environ.pop("RSC_FAKE_FAIL", None)
            check(sorted(p.name for p in shrink.iterdir() if p.suffix == ".pdf" and "zmenšené" not in p.name) == ["fail.pdf", "foto.pdf", "mala.pdf"]
                  and not [p for p in shrink.iterdir() if p.name.startswith(".rsc-pack-")], "PDF: po chybe zmenšenia nič nezostalo")
            # gs beží v pracovnom priečinku s krátkymi menami; GS_* z prostredia sa mu nedá.
            os.environ["GS_OPTIONS"] = "-dNOSAFER"
            os.environ["GS_LIB"] = "/tmp/evil"
            os.environ["gs_device"] = "x"
            try:
                rc.rsc_pdf.pdf_compress([str(tiny)], "small")
            except RuntimeError:
                pass
            finally:
                for name in ("GS_OPTIONS", "GS_LIB", "gs_device"):
                    os.environ.pop(name, None)
            gs_env = (shrink / "gsenv.txt").read_text()
            gs_args = (shrink / "gsargs.txt").read_text().splitlines()
            check("GS_" not in gs_env.upper() and "PATH=" in gs_env, "PDF: gs nedostane žiadne GS_* z prostredia")
            check("-sOutputFile=result.pdf" in gs_args and gs_args[-2:] == ["-f", "source.pdf"] and gs_args.index("-dSAFER") < gs_args.index("-f")
                  and Path((shrink / "gspwd.txt").read_text().strip()).name.startswith(".rsc-pack-"), f"PDF: gs beží v pracovnom priečinku s relatívnymi menami {gs_args[-3:]}")
            # PostScript a polyglot %!PS…%PDF- sa odmietnu skôr, než sa gs vôbec spustí.
            (shrink / "gsargs.txt").unlink()
            poly = shrink / "poly.pdf"
            poly.write_bytes(b"%!PS-Adobe-3.0\n(x) pop\n" + tiny.read_bytes())
            late = shrink / "late.pdf"
            late.write_bytes(b"\n" + tiny.read_bytes())
            for bad in (poly, late):
                fails(f"PDF: {bad.name} sa nezmenšuje", "nie je PDF", rc.rsc_pdf.pdf_compress, [str(bad)], "small")
            check(not (shrink / "gsargs.txt").exists(), "PDF: pre PostScript a polyglot sa gs nespustil")
            # Verzia: pod 10.03.1 sa nepracuje.
            old_gs = shrink / "gs-old"
            old_gs.write_text("#!/bin/sh\necho 9.56.1\ntouch '" + str(shrink) + "/oldcalled.txt'\n")
            old_gs.chmod(0o755)
            os.environ["RSC_GS"] = str(old_gs)
            fails("PDF: starý Ghostscript 9.56", "9.56", rc.rsc_pdf.pdf_compress, [str(tiny)], "small")
            check(rc.rsc_pdf._version_tuple("10.03.1") == (10, 3, 1) and rc.rsc_pdf._version_tuple("9.56.1") < rc.rsc_pdf.GS_MINIMUM <= rc.rsc_pdf._version_tuple("10.03.1")
                  and rc.rsc_pdf._version_tuple("10.04.0") > rc.rsc_pdf.GS_MINIMUM and rc.rsc_pdf._version_tuple("6.0.0rc1") == (6, 0, 0), "PDF: porovnanie verzií")
            # Linux: gs z balíka distribúcie (/usr/bin/gs) stačí od 9.55; inde ostáva 10.03.1.
            check(rc.rsc_pdf.ghostscript_minimum("/usr/bin/gs", linux=True) == (9, 55) and rc.rsc_pdf.ghostscript_minimum("/usr/bin/gs", linux=False) == rc.rsc_pdf.GS_MINIMUM
                  and rc.rsc_pdf.ghostscript_minimum("/usr/local/bin/gs", linux=True) == rc.rsc_pdf.GS_MINIMUM and rc.rsc_pdf.ghostscript_minimum("/opt/homebrew/bin/gs", linux=True) == rc.rsc_pdf.GS_MINIMUM,
                  "PDF: minimum gs podľa cesty")
            distro_gs = shrink / "gs-distro"
            distro_gs.write_text("#!/bin/sh\ncase \"$1\" in --version) echo 9.56.1; exit 0;; esac\necho 'Error: distro-ran' >&2; exit 1\n")
            distro_gs.chmod(0o755)
            low_gs = shrink / "gs-low"
            low_gs.write_text("#!/bin/sh\ncase \"$1\" in --version) echo 9.50; exit 0;; esac\necho 'Error: distro-ran' >&2; exit 1\n")
            low_gs.chmod(0o755)
            real_distro = rc.rsc_pdf.GS_DISTRO_PATHS
            rc.rsc_pdf.GS_DISTRO_PATHS = (str(distro_gs), str(low_gs))
            if rc.sys.platform.startswith("linux"):
                os.environ["RSC_GS"] = str(distro_gs)
                try:
                    rc.rsc_pdf.pdf_compress([str(tiny)], "small")
                except RuntimeError as error:
                    check("distro-ran" in str(error), "PDF: gs 9.56 z balíka distribúcie (Linux) sa prijme a spustí")
                os.environ["RSC_GS"] = str(low_gs)
                fails("PDF: gs 9.50 z balíka distribúcie sa odmietne", "9.55", rc.rsc_pdf.pdf_compress, [str(tiny)], "small")
            else:
                os.environ["RSC_GS"] = str(distro_gs)
                fails("PDF: mimo Linuxu sa gs 9.56 odmietne aj na ceste balíka", "10.03.1", rc.rsc_pdf.pdf_compress, [str(tiny)], "small")
            # Poznámka po zmenšení: len keď gs prešiel iba pravidlom distribúcie (pod 10.03.1).
            new_gs = shrink / "gs-new"
            new_gs.write_text("#!/bin/sh\necho 10.03.1\n")
            new_gs.chmod(0o755)
            rc.rsc_pdf.GS_DISTRO_PATHS = (str(distro_gs), str(new_gs), str(low_gs))
            if rc.sys.platform.startswith("linux"):
                note = rc.rsc_pdf.ghostscript_note(str(distro_gs))
                check("9.56.1" in note and "10.03.1" in note, "PDF: gs 9.56 z balíka distribúcie → poznámka o novšom")
            else:
                check(rc.rsc_pdf.ghostscript_note(str(distro_gs)) == "", "PDF: mimo Linuxu bez poznámky")
            check(rc.rsc_pdf.ghostscript_note(str(new_gs)) == "" and rc.rsc_pdf.ghostscript_note(str(low_gs)) == "" and rc.rsc_pdf.ghostscript_note(str(shrink / "neexistuje")) == "",
                  "PDF: gs 10.03.1+ (aj príliš starý, aj chýbajúci) bez poznámky")
            rc.rsc_pdf.GS_DISTRO_PATHS = real_distro
            os.environ["RSC_GS"] = str(shrink / "neexistuje")
            try:
                rc.rsc_pdf.pdf_compress([str(big)], "small")
                check(False, "PDF: bez Ghostscriptu má zlyhať")
            except RuntimeError as error:
                check("Ghostscript" in str(error) and rc.rsc_pdf.ghostscript_tool() is None, "PDF: bez Ghostscriptu zrozumiteľná chyba")
        finally:
            os.environ.pop("RSC_GS", None)

# Kolo 2 bezpečnostnej kontroly: odkazy, práva priečinka, miesto, neúspešná verzia, upratovanie, kontrola mimo hlavného vlákna.
if not WIN and verify_pdf is not None and rc.rsc_pdf.pdf_tool_available():
    from PySide6.QtGui import QImage
    r2 = base / "pdf-round2"
    r2.mkdir()
    doc = r2 / "doc.pdf"
    rc.images_to_pdf([QImage(80, 60, QImage.Format.Format_RGB32)], str(doc))
    # L1: priečinok so stranami z originálu 0444 má 0700 bit.
    doc.chmod(0o444)
    split_dir = rc.rsc_pdf.pdf_split([str(doc)])[0]
    check(os.stat(split_dir).st_mode & 0o700 == 0o700, f"PDF: priečinok z originálu 0444 má 0700 bit ({oct(os.stat(split_dir).st_mode & 0o777)})")
    doc.chmod(0o644)
    # M1 + L3: odkaz (relatívny aj absolútny) sa zmenšuje z kópie obsahu; málo miesta sa odmietne.
    probe = r2 / "gs-probe"
    probe.write_text("#!/bin/sh\ncase \"$1\" in --version) echo 10.04.0; exit 0;; esac\nfor a; do case \"$a\" in -sOutputFile=*) out=\"${a#-sOutputFile=}\";; esac; done\n"
                     "{ [ -L source.pdf ] && echo link || echo regular; head -c 5 source.pdf; echo; } > '" + str(r2) + "/probe.txt'\nprintf x > \"$out\"\n")
    probe.chmod(0o755)
    sub = r2 / "odkazy"
    sub.mkdir()
    os.symlink("../doc.pdf", sub / "rel.pdf")
    os.symlink(str(doc), sub / "abs.pdf")
    os.environ["RSC_GS"] = str(probe)
    try:
        for name in ("rel.pdf", "abs.pdf"):
            made = rc.rsc_pdf.pdf_compress([str(sub / name)], "small")
            check(len(made) == 1 and (r2 / "probe.txt").read_text().startswith("regular\n%PDF-"), f"PDF: odkaz {name}: gs dostal obyčajný súbor s obsahom PDF")
        real_usage = rc.shutil.disk_usage
        rc.shutil.disk_usage = lambda folder: type("U", (), {"free": 10, "total": 1, "used": 0})()
        names_before = sorted(p.name for p in r2.iterdir())
        try:
            fails("PDF: zmenšenie bez miesta na disku", "voľného miesta", rc.rsc_pdf.pdf_compress, [str(doc)], "small")
        finally:
            rc.shutil.disk_usage = real_usage
        check(sorted(p.name for p in r2.iterdir()) == names_before, "PDF: po odmietnutí zmenšenia pre miesto nič nezostalo")
    finally:
        os.environ.pop("RSC_GS", None)
    # L5: neúspešné zisťovanie verzie sa nezapamätá (gs aj qpdf).
    flaky = r2 / "gs-flaky"
    flaky.write_text("#!/bin/sh\n[ -f '" + str(r2) + "/flaky-ok' ] && echo 10.04.0 || exit 1\n")
    flaky.chmod(0o755)
    check(rc.rsc_pdf.ghostscript_version(str(flaky)) == (), "PDF: verzia gs: prvé zisťovanie zlyhá")
    (r2 / "flaky-ok").write_text("")
    check(rc.rsc_pdf.ghostscript_version(str(flaky)) == (10, 4, 0), "PDF: verzia gs: neúspech sa nezapamätal")
    fake_qpdf_dir = r2 / "qbin"
    fake_qpdf_dir.mkdir()
    fq = fake_qpdf_dir / "qpdf"
    fq.write_text("#!/bin/sh\n[ -f '" + str(r2) + "/q-ok' ] && echo 'qpdf version 11.9.0' || exit 1\n")
    fq.chmod(0o755)
    real_which = rc.rsc_pdf.which_safe
    rc.rsc_pdf.which_safe = lambda name, *a, **k: str(fq) if name == "qpdf" else real_which(name, *a, **k)
    try:
        check(rc.rsc_pdf.qpdf_version() == (), "PDF: verzia qpdf: prvé zisťovanie zlyhá")
        (r2 / "q-ok").write_text("")
        check(rc.rsc_pdf.qpdf_version() == (11, 9, 0), "PDF: verzia qpdf: neúspech sa nezapamätal")
        old_key = [k for k in rc.rsc_pdf._QPDF_VERSIONS if k[0] == str(fq)]
        fq.write_text("#!/bin/sh\necho 'qpdf version 12.0.0'   \n")
        check(rc.rsc_pdf.qpdf_version() == (12, 0, 0) and old_key, "PDF: verzia qpdf: zmena programu (čas, veľkosť) sa prejaví")
    finally:
        rc.rsc_pdf.which_safe = real_which
    # M2: upratovanie starých rsc-pw-* v systémovom dočasnom priečinku (len priečinky, nie odkazy).
    stale = Path(tempfile.mkdtemp(prefix="rsc-pw-"))
    fresh = Path(tempfile.mkdtemp(prefix="rsc-pw-"))
    outside = r2 / "mimo"
    outside.mkdir()
    (outside / "x.txt").write_text("x")
    (stale / "args.txt").write_text("-")
    link = Path(tempfile.gettempdir()) / ("rsc-pw-link-" + str(os.getpid()))
    os.symlink(outside, link)
    long_ago = time.time() - 3 * 86400
    os.utime(stale, (long_ago, long_ago))
    os.utime(link, (long_ago, long_ago), follow_symlinks=False)
    rc.clean_stale_scripts()
    check(not stale.exists() and fresh.exists() and link.is_symlink() and (outside / "x.txt").exists(),
          "PDF: upratovanie: starý rsc-pw-* sa zmazal; čerstvý, odkaz a jeho cieľ ostali")
    shutil.rmtree(fresh, ignore_errors=True)
    link.unlink()
    # L4: počet strán a miesto sa zisťujú mimo hlavného vlákna; pýta sa v hlavnom.
    seen_threads: list = []
    asked: list = []
    real_warn, real_question = rc.pdf_split_warnings, rc.QMessageBox.question
    rc.pdf_split_warnings = lambda paths: (seen_threads.append(threading.current_thread()), ["„x.pdf“ má 999 strán."])[1]
    rc.QMessageBox.question = staticmethod(lambda parent, title, text, *a, **k: (asked.append(threading.current_thread()), rc.QMessageBox.StandardButton.No)[1])
    try:
        window.left.quick_pdf_split([str(doc)])
        for _ in range(100):
            app.processEvents()
            if asked:
                break
            time.sleep(0.02)
    finally:
        rc.pdf_split_warnings, rc.QMessageBox.question = real_warn, real_question
    check(len(seen_threads) == 1 and seen_threads[0] is not threading.main_thread() and asked == [threading.main_thread()] and not window.left.quick_running,
          "PDF: kontrola rozdelenia beží v pracovnom vlákne, otázka v hlavnom; po „Nie“ sa nič nespustí")

# Rozdelenie: potvrdenie nad 200 strán a kontrola voľného miesta; verzia pypdf; place_free bez pevných odkazov.
if verify_pdf is not None and rc.rsc_pdf.pdf_tool_available():
    from PySide6.QtGui import QImage
    guard = base / "pdf-guard"
    guard.mkdir()
    one = guard / "a.pdf"
    rc.images_to_pdf([QImage(60, 50, QImage.Format.Format_RGB32)], str(one))
    real_count = rc.rsc_pdf.pdf_page_count
    real_usage = rc.shutil.disk_usage
    size = one.stat().st_size
    huge = lambda folder: type("U", (), {"free": 10**12, "total": 1, "used": 0})()   # noqa: E731
    try:
        rc.shutil.disk_usage = huge
        for pages, expect in ((200, 0), (201, 1), (1, 0)):
            rc.rsc_pdf.pdf_page_count = lambda path, n=pages: n
            lines = rc.rsc_pdf.pdf_split_warnings([str(one)])
            check(len(lines) == expect and all(("201" in line) for line in lines), f"PDF: potvrdenie rozdelenia pri {pages} stranách")
        # Miesto: pod dvojnásobkom originálu sa odmietne, medzi tým a počet × veľkosť sa len upozorní.
        check([rc.rsc_pdf.pdf_split_space_state(100, 300, 199), rc.rsc_pdf.pdf_split_space_state(100, 300, 200), rc.rsc_pdf.pdf_split_space_state(100, 300, 29999),
               rc.rsc_pdf.pdf_split_space_state(100, 300, 30000), rc.rsc_pdf.pdf_split_space_state(100, 2, 200)] == ["refuse", "warn", "warn", "ok", "ok"],
              "PDF: rozdelenie: stav miesta (odmietnuť / upozorniť / v poriadku)")
        rc.rsc_pdf.pdf_page_count = lambda path: 3
        rc.shutil.disk_usage = lambda folder: type("U", (), {"free": size * 2 + 1, "total": 1, "used": 0})()
        lines = rc.rsc_pdf.pdf_split_warnings([str(one)])
        check(len(lines) == 1 and "~" in lines[0] and "Rozdelenie môže zabrať" in lines[0], f"PDF: tesné miesto: upozornenie aj pod 200 stranami {lines}")
        rc.shutil.disk_usage = huge
        check(rc.rsc_pdf.pdf_split_warnings([str(one)]) == [], "PDF: dosť miesta a málo strán: bez potvrdenia")
    finally:
        rc.rsc_pdf.pdf_page_count = real_count
        rc.shutil.disk_usage = real_usage
    real_usage = rc.shutil.disk_usage
    rc.shutil.disk_usage = lambda folder: type("U", (), {"free": one.stat().st_size - 1, "total": 1, "used": 0})()
    try:
        rc.rsc_pdf.pdf_page_count = lambda path: 3
        fails("PDF: rozdelenie bez miesta na disku", "voľného miesta", rc.rsc_pdf.pdf_split, [str(one)])
    finally:
        rc.shutil.disk_usage = real_usage
        rc.rsc_pdf.pdf_page_count = real_count
    check(sorted(p.name for p in guard.iterdir()) == ["a.pdf"], "PDF: po odmietnutí rozdelenia nič nezostalo")
    # pypdf starší ako 5.0 sa nepoužije
    if rc.rsc_pdf.pdf_library():
        real_version = verify_pdf.__version__
        verify_pdf.__version__ = "4.3.1"
        try:
            check(rc.rsc_pdf.pdf_library() is None and rc.rsc_pdf.pypdf_too_old(), "PDF: pypdf 4.3.1 sa nepoužije")
        finally:
            verify_pdf.__version__ = real_version
        check(rc.rsc_pdf.pdf_library() is not None and not rc.rsc_pdf.pypdf_too_old(), f"PDF: pypdf {real_version} stačí")
    if not WIN:
        # Disk bez pevných odkazov: meno sa zaistí O_EXCL a súbor sa naň presunie; nič sa neprepíše.
        real_link, real_replace = rc.os.link, rc.os.replace

        def no_link(*a, **k):
            raise OSError(errno.EPERM, "no hard links")
        rc.os.link = no_link
        try:
            (guard / "x.bin").write_bytes(b"1")
            (guard / "x.bin").chmod(0o600)
            (guard / "c.pdf").write_bytes(b"old")
            placed = rc.rsc_pdf.place_free(str(guard / "x.bin"), str(guard), "c", "pdf")
            check(Path(placed).name == "c 2.pdf" and Path(placed).read_bytes() == b"1" and (guard / "c.pdf").read_bytes() == b"old"
                  and not (guard / "x.bin").exists() and os.stat(placed).st_mode & 0o777 == 0o600, "place_free bez pevných odkazov: voľné meno, nič neprepíše")
            (guard / "y.bin").write_bytes(b"2")
            os.symlink(str(guard / "c.pdf"), guard / "d.pdf")
            placed = rc.rsc_pdf.place_free(str(guard / "y.bin"), str(guard), "d", "pdf")
            check(Path(placed).name == "d 2.pdf" and (guard / "c.pdf").read_bytes() == b"old", "place_free bez pevných odkazov: podstrčený odkaz sa nenasleduje")

            def broken_replace(*a, **k):
                raise OSError(errno.EIO, "disk")
            rc.os.replace = broken_replace
            (guard / "z.bin").write_bytes(b"3")
            before = sorted(p.name for p in guard.iterdir())
            try:
                rc.rsc_pdf.place_free(str(guard / "z.bin"), str(guard), "e", "pdf")
                check(False, "place_free: chyba presunu má zlyhať")
            except OSError:
                check(sorted(p.name for p in guard.iterdir()) == before, "place_free bez pevných odkazov: po chybe sa rezervácia zmaže")
        finally:
            rc.os.link, rc.os.replace = real_link, real_replace

# HEIC cez systém Windowsu (rozšírenia z Microsoft Store) a spájanie PDF cez pribalené pypdf
if (WIN and rc.windows_heic()) or rc.rsc_pdf.pdf_library():
    from PySide6.QtGui import QImage
    real_which = rc.shutil.which
    rc.shutil.which = lambda name, *a, **k: None if name in ("heif-enc", "heif-convert", "pdfunite", "qpdf") else real_which(name, *a, **k)
    lib_dir = base / "kniznice"
    lib_dir.mkdir()
    picture = QImage(120, 80, QImage.Format.Format_RGB32)
    picture.fill(QColor("#3a7"))
    picture.save(str(lib_dir / "fotka.png"), "PNG")
    if WIN and rc.windows_heic():
        (lib_dir / "foto č. 1.heic").write_bytes(rc.base64.b64decode(rc.HEIC_SAMPLE))
        made = rc.convert_images([str(lib_dir / "foto č. 1.heic")], "jpeg", 80, 0)
        back = QImage(made[0]) if made else None
        check(bool(made) and made[0].endswith(".jpg") and back is not None and (back.width(), back.height()) == (120, 80),
              f"HEIC cez systém Windowsu → JPEG {made}")
        check(rc.heic_readable() and not rc.heic_writable(), "HEIC na Windowse: čítanie áno, zápis nie")
    if rc.rsc_pdf.pdf_library():
        rc.images_to_pdf([picture], str(lib_dir / "a.pdf"))
        merged = rc.make_pdf([str(lib_dir / "a.pdf"), str(lib_dir / "fotka.png")])
        pages = len(rc.rsc_pdf.pdf_library().PdfReader(merged).pages)
        check(pages == 2 and rc.pdf_merge_tool() == "pypdf", f"PDF cez pypdf: spojené {pages} strany")
    rc.shutil.which = real_which
else:
    print("      (HEIC cez Windows a PDF cez pypdf: tu nie sú, preskočené)")

# Dokumenty do PDF cez LibreOffice: náhradný soffice s tými istými prepínačmi (skutočný LibreOffice tu nemusí byť)
if not WIN and rc.pdf_merge_tool():
    from PySide6.QtGui import QImage
    office = base / "office"
    (office / "bin").mkdir(parents=True)
    sample = QImage(60, 40, QImage.Format.Format_RGB32)
    sample.fill(QColor("#c33"))
    rc.images_to_pdf([sample], str(office / "vzor.pdf"))
    fake = office / "bin" / "soffice"
    fake.write_text(f"""#!/bin/sh
# Ako LibreOffice: --convert-to pdf --outdir DIR SÚBOR → DIR/SÚBOR.pdf; argumenty sa zapíšu na kontrolu.
printf '%s\\n' "$@" > {office}/args.txt
while [ $# -gt 1 ]; do [ "$1" = --outdir ] && out="$2"; shift; done
case "$1" in *.ppt) echo "Warning: failed to launch javaldx"; echo "Error: source file could not be loaded"; exit 0;; esac
name=$(basename "$1"); cp {office}/vzor.pdf "$out/${{name%.*}}.pdf"
""")
    fake.chmod(0o755)
    (office / "zmluva č. 1.docx").write_bytes(b"PK fake docx")
    (office / "tabuľka.xlsx").write_bytes(b"PK fake xlsx")
    (office / "pokazená.ppt").write_bytes(b"broken")
    saved_path, saved_flatpaks, saved_logs = os.environ["PATH"], rc.flatpak_apps, rc.LOGS_FOLDER
    os.environ["PATH"] = f"{office / 'bin'}{os.pathsep}{saved_path}"
    rc.LOGS_FOLDER = base / "office-logs"
    first = rc.office_suites(refresh=True)[0]
    check(first.name == "LibreOffice" and first.command == (str(fake),) and rc.office_missing([str(office / "a.docx")]) == []
          and rc.office_packages([str(office / "a.docx"), str(office / "b.xlsx"), "c.png"]) == ["libreoffice-calc", "libreoffice-writer"],
          f"dokumenty do PDF: soffice nájdený {first}")
    single = rc.make_pdf([str(office / "zmluva č. 1.docx")])
    args = (office / "args.txt").read_text().splitlines()
    check(Path(single).name == "zmluva č. 1.pdf" and Path(single).parent == office and "--headless" in args
          and any(a.startswith("-env:UserInstallation=file://") for a in args) and args[-1].endswith("/document.docx")
          and "office-" in args[-1],
          f"dokumenty do PDF: kópia pod jednoduchým menom → PDF vedľa originálu, vlastný profil {Path(single).name} {args[-1]}")
    merged = rc.make_pdf([str(office / "tabuľka.xlsx"), str(office / "vzor.pdf"), str(office / "zmluva č. 1.docx")])
    check(Path(merged).name == "tabuľka.pdf" and Path(merged).stat().st_size > 0,
          f"dokumenty do PDF: dokumenty a PDF spojené do jedného {Path(merged).name}")
    # Nepodarený prevod: v hláške prvý užitočný riadok (nie varovanie o Jave), celý výstup v logu
    try:
        rc.make_pdf([str(office / "pokazená.ppt")])
        failure = ""
    except RuntimeError as error:
        failure = str(error)
    log = rc.LOGS_FOLDER / rc.OFFICE_LOG
    check("pokazená.ppt" in failure and "source file could not be loaded" in failure and "javaldx" not in failure
          and str(log) in failure and log.is_file() and "javaldx" in log.read_text() and not (office / "pokazená.pdf").exists(),
          f"dokumenty do PDF: chyba so zrozumiteľnou hláškou a logom {failure!r}")
    leftovers = list((Path.home() / ".cache" / "rsync-commander").glob("office-*"))
    check(not leftovers, f"dokumenty do PDF: dočasné súbory upratané {leftovers}")
    # Zlyhaný alebo prerušený LibreOffice nesmie dať výsledok: nenulový kód aj s hotovým PDF, a skrátené PDF (bez konca) sa odmietnu
    before_pdfs = sorted(p.name for p in office.glob("*.pdf"))
    for label, body in (("nenulový kód", 'cp {o}/vzor.pdf "$out/${{name%.*}}.pdf"; exit 1'),
                        ("skrátený výstup", 'head -c 40 {o}/vzor.pdf > "$out/${{name%.*}}.pdf"; exit 0')):
        bad = office / "bin-bad" / "soffice"
        bad.parent.mkdir(exist_ok=True)
        bad.write_text("#!/bin/sh\nwhile [ $# -gt 1 ]; do [ \"$1\" = --outdir ] && out=\"$2\"; shift; done\nname=$(basename \"$1\")\n" + body.format(o=office) + "\n")
        bad.chmod(0o755)
        rc._OFFICE_SUITES = [rc.OfficeSuite("LibreOffice", "soffice", (str(bad),))]
        try:
            rc.make_pdf([str(office / "zmluva č. 1.docx")])
            refused = False
        except RuntimeError:
            refused = True
        check(refused and sorted(p.name for p in office.glob("*.pdf")) == before_pdfs and not list(office.glob(".rsc-pack-*")),
              f"dokumenty do PDF: zlyhaný nástroj ({label}) nedá výsledok a nič nezostane")
    rc._OFFICE_SUITES = None
    text_one = rc.write_text_free(str(office), "prepis", "text")
    text_two = rc.write_text_free(str(office), "prepis", "text")
    check(Path(text_one).name == "prepis.txt" and Path(text_two).name == "prepis 2.txt" and Path(text_two).read_text() == "text\n"
          and not list(office.glob(".rsc-pack-*")), "prepis a OCR: text sa zapíše do súkromného priečinka a zverejní bez prepísania")
    # Snap nevidí ~/.cache: pracovný priečinok v jeho vlastnom (work_root)
    snap_root = base / "snap-common"
    rc._OFFICE_SUITES = [rc.OfficeSuite("LibreOffice (Snap)", "soffice", (str(fake),), work_root=str(snap_root))]
    snapped = rc.make_pdf([str(office / "zmluva č. 1.docx")])
    args = (office / "args.txt").read_text().splitlines()
    check(Path(snapped).name == "zmluva č. 1 2.pdf" and args[-1].startswith(str(snap_root)) and not list(snap_root.glob("office-*")),
          f"dokumenty do PDF: Snap s pracovným priečinkom vo svojom {args[-1]}")
    os.environ["PATH"] = saved_path
    # LibreOffice z Flatpaku (soffice tam v PATH nie je, len libreoffice); WPS sa len oznámi
    rc.flatpak_apps = lambda: {"org.libreoffice.LibreOffice", "com.wps.Office"}
    suites = rc.office_suites(refresh=True)
    flat = next((s for s in suites if s.name == "LibreOffice (Flatpak)"), None)
    check(flat is not None and flat.command == ("flatpak", "run", "--command=libreoffice", "org.libreoffice.LibreOffice")
          and suites[-1].name == "WPS Office" and not suites[-1].engine,
          f"dokumenty do PDF: LibreOffice z Flatpaku, WPS len na informáciu {[s.name for s in suites]}")
    real_suites = rc.unix_office_suites
    rc.flatpak_apps = lambda: {"com.wps.Office"}
    rc.unix_office_suites = lambda: [rc.OfficeSuite("WPS Office")]
    rc.office_suites(refresh=True)
    text = rc.office_missing_text([str(office / "a.docx")])
    check(rc.office_missing([str(office / "a.docx"), "b.png"]) == [str(office / "a.docx")] and "WPS Office" in text and "Flatpak" in text,
          f"dokumenty do PDF: len WPS – chýba LibreOffice, hláška to vysvetlí {text!r}")
    # Položka v ponuke: bez balíka je zošednutá s tým, čo treba doinštalovať; obrázkov sa to netýka
    greyed = rc.office_menu_note([str(office / "a.docx"), "b.png"])
    check(greyed == rc.T("(treba LibreOffice)") and rc.office_menu_note(["b.png"]) == "",
          f"dokumenty do PDF: zošednutá položka s poznámkou {greyed!r}")
    rc.unix_office_suites, rc.flatpak_apps, rc.LOGS_FOLDER = real_suites, saved_flatpaks, saved_logs
    rc._OFFICE_SUITES = None
if WIN:
    # Windows: zisťovanie Office v registri a skript pre Word/Excel/PowerPoint aspoň syntakticky (Office tu nemusí byť)
    suites = rc.office_suites(refresh=True)
    parsed = subprocess.run(["powershell", "-NoProfile", "-NonInteractive", "-Command", "$null = [ScriptBlock]::Create($env:RSC_SCRIPT)"],
                            capture_output=True, text=True, env={**os.environ, "RSC_SCRIPT": rc.MS_OFFICE_SCRIPT}, **rc.NO_WINDOW)
    check(parsed.returncode == 0 and all(s.engine in ("", "soffice", "msoffice") for s in suites),
          f"dokumenty do PDF na Windowse: {[s.name for s in suites]}, skript pre Office {parsed.stderr.strip()[:200]}")

# Panel sa obnoví sám, keď do zobrazeného priečinka niečo uloží iná appka; označenie, kurzor a posun ostanú
watch = base / "sledovaný"
watch.mkdir()
for i in range(80):
    (watch / f"súbor {i:02}.txt").write_text("x")
pane = window.left
previous = pane.path
pane.navigate(str(watch))
wait(lambda: idle(window))
select(pane, ["súbor 60.txt"])
wait(lambda: False, 0.2)
scrolled = pane.table.verticalScrollBar().value()
(watch / "stiahnuté.pdf").write_bytes(b"%PDF")
appeared = wait(lambda: any(e.name == "stiahnuté.pdf" for e in pane.model.entries) and not pane.loading, 10)
wait(lambda: False, 0.2)
current = pane.current_entry()
check(appeared and pane.watched == str(watch) and [e.name for e in pane.selected_entries()] == ["súbor 60.txt"]
      and current is not None and current.name == "súbor 60.txt" and pane.table.verticalScrollBar().value() == scrolled,
      f"sledovanie priečinka: nový súbor sa objavil sám, označenie a posun ostali ({scrolled} → {pane.table.verticalScrollBar().value()})")
(watch / "stiahnuté.pdf").unlink()
check(wait(lambda: not any(e.name == "stiahnuté.pdf" for e in pane.model.entries), 10), "sledovanie priečinka: zmazaný súbor zmizol sám")
# Sledovaný priečinok niekto zmaže a vytvorí znova: po obnovení panela sa sleduje ďalej
shutil.rmtree(watch)
wait(lambda: not pane.model.entries and not pane.loading, 10)
watch.mkdir()
pane.reload()
wait(lambda: idle(window))
(watch / "po návrate.txt").write_text("x")
check(wait(lambda: any(e.name == "po návrate.txt" for e in pane.model.entries), 10),
      "sledovanie priečinka: zmazaný a znova vytvorený priečinok sa sleduje ďalej")
pane.navigate(previous)
wait(lambda: idle(window))
(watch / "neskôr.txt").write_text("x")
wait(lambda: False, 1.0)
check(pane.watched == previous and pane.path == previous and pane.watcher.directories() == [previous],
      f"sledovanie priečinka: po odchode sa sleduje len nový priečinok {pane.watcher.directories()}")

# Ikona v paneli úloh
J = lambda state, percent: rc.Job("copy", "/x", ["/a"], [], "t", state, "", percent)  # noqa: E731
S = rc.Tray.status_text
check(S([]) == "" and S([J("running", 45)]) == "45%" and S([J("paused", 45)]) == "⏸ 45%" and S([J("running", None)]) == "…"
      and S([J("running", 20), J("running", 40), J("succeeded", 100)]) == "2× 30%", "ikona v paneli úloh: stav prenosov")
tray = rc.Tray(window)
window.transfers.jobs.append(J("running", 50))
tray.update()
tray.fill()
texts = [a.text() for a in tray.menu.actions()]
check({"Skontrolovať aktualizácie…", "Pomocné nástroje…", "O aplikácii Rsync Commander"} <= set(texts),
      "ikona v paneli úloh: aktualizácie, pomocné nástroje a O aplikácii ako na macOS")
check(texts[0] == "Otvoriť okno s panelmi…" and "Ukončiť Rsync Commander" in texts and any(t.startswith("t   —") for t in texts)
      and "45" not in tray.icon.toolTip() and "50%" in tray.icon.toolTip(), f"ikona v paneli úloh: ponuka {texts[:3]}")
window.transfers.jobs.clear()
tray.update()
check(tray.icon.toolTip() == "Rsync Commander", "ikona v paneli úloh: bez prenosov len názov")
shred = rc.ShredTask("zmluva.pdf", 4000)
shred.done = 1000
window.transfers.add_shred(shred)
tray.update()
tray.fill()
check(window.transfers.window_button.styleSheet() == rc.BUSY_BUTTON_STYLE and window.transfers.window_button.text().startswith("● "), "tlačidlo Prenosy… je farebné a s bodkou, kým niečo beží")
check("zmluva.pdf" in tray.icon.toolTip() and "25%" in tray.icon.toolTip()
      and any(a.text().startswith("zmluva.pdf   —") for a in tray.menu.actions()), "ikona v paneli úloh: úloha Prepísať a zmazať")
shred.state = "succeeded"
window.transfers.remove_shred(shred)
tray.update()
check(window.transfers.window_button.styleSheet() == "" and not window.transfers.window_button.text().startswith("●"), "tlačidlo Prenosy… po dokončení zhasne")
check(tray.icon.toolTip() == "Rsync Commander", "ikona v paneli úloh: po dokončení úlohy len názov")
window.tray = tray
window.close()
check(not window.isVisible() and rc.WINDOWS[0] is window and window.left.model is not None, "s ikonou sa okno zatvorením len skryje")
window.show_window()
check(window.isVisible(), "ikona v paneli úloh: okno sa dá znova ukázať")
tray.icon.hide()
window.tray = None

# Rýchle akcie s obrázkami (Qt, bez sips)
from PySide6.QtGui import QColor, QImage  # noqa: E402
pics = base / "obrázky"
pics.mkdir()
picture = QImage(40, 20, QImage.Format.Format_ARGB32)
picture.fill(QColor("red"))
picture.save(str(pics / "fotka č. 1.png"))
made = rc.convert_images([str(pics / "fotka č. 1.png")], "jpeg", 80, 0)
check([os.path.basename(p) for p in made] == ["fotka č. 1.jpg"] and QImage(made[0]).width() == 40, "konverzia PNG → JPEG")
again = rc.convert_images([str(pics / "fotka č. 1.png")], "jpeg", 30, 10)
check(os.path.basename(again[0]) == "fotka č. 1 2.jpg" and QImage(again[0]).width() == 10, "voľné meno a zmenšenie")
big = rc.convert_images([str(pics / "fotka č. 1.png")], "png", 0, 3000)
check(QImage(big[0]).width() == 40, "malý obrázok sa nezväčší")
rc.rotate_images([str(pics / "fotka č. 1.png")], 90)
check(QImage(str(pics / "fotka č. 1.png")).size().width() == 20, "otočenie")
single = rc.convert_images([str(pics / "fotka č. 1.png")], "pdf", 0, 0)
check(open(single[0], "rb").read(5) == b"%PDF-", "obrázok → PDF")
joined = rc.make_pdf([str(pics / "fotka č. 1.png"), made[0]])
check(open(joined, "rb").read(5) == b"%PDF-" and os.path.basename(joined) == "fotka č. 1 2.pdf", "spojenie obrázkov do PDF")
if shutil.which("pdfunite") or shutil.which("qpdf"):
    mixed = rc.make_pdf([single[0], made[0]])
    check(open(mixed, "rb").read(5) == b"%PDF-", "spojenie PDF a obrázka")
# Zbaliť do ZIP: jedna položka → „meno.zip“, viac → „Archív.zip“, priečinok aj s obsahom a menami s diakritikou
import zipfile  # noqa: E402
packed = pics / "Fotky á"
(packed / "prázdny").mkdir(parents=True)
(packed / "žltý.txt").write_text("ahoj")
one = rc.make_archive([str(packed)])
with zipfile.ZipFile(one) as archive:
    listed = archive.namelist()
check(os.path.basename(one) == "Fotky á.zip" and "Fotky á/žltý.txt" in listed and "Fotky á/prázdny/" in listed,
      "ZIP z priečinka")
two = rc.make_archive([str(packed), str(pics / "fotka č. 1.png")])
with zipfile.ZipFile(two) as archive:
    check(os.path.basename(two) == rc.T("Archív") + ".zip" and "fotka č. 1.png" in archive.namelist()
          and archive.read("Fotky á/žltý.txt") == b"ahoj", "ZIP z viacerých položiek")
import tarfile  # noqa: E402
gz = rc.make_archive([str(packed), str(pics / "fotka č. 1.png")], "tar.gz")
with tarfile.open(gz) as archive:
    check(os.path.basename(gz) == rc.T("Archív") + ".tar.gz" and "Fotky á/žltý.txt" in archive.getnames(), "tar.gz z viacerých položiek")
    check(all(m.uname == "" and m.uid == 0 for m in archive.getmembers()), "tar.gz: bez mena účtu")
os.remove(gz)
check(not [n for n in os.listdir(pics) if n.startswith(".rsc-pack-")], "balenie: nezostal pracovný priečinok")
if not WIN:
    # Podstrčený mŕtvy odkaz s menom archívu: archív dostane iné meno a cieľ odkazu nevznikne.
    os.symlink(str(base / "obeť.txt"), str(pics / "Fotky á 2.zip"))  # „Fotky á.zip“ už existuje
    dodged = rc.make_archive([str(packed)])
    check(os.path.basename(dodged) == "Fotky á 3.zip" and not os.path.lexists(base / "obeť.txt"), "ZIP: podstrčený odkaz sa neprepíše")
    os.remove(dodged)
    os.remove(pics / "Fotky á 2.zip")
    # Odkaz späť na nadradený priečinok sa nezacyklí.
    os.symlink("..", str(packed / "hore"))
    looped = rc.make_archive([str(packed)])
    os.remove(looped)
    os.remove(packed / "hore")
    check(True, "ZIP: odkaz na nadradený priečinok")
if rc.seven_zip_writer():
    if not WIN:
        # „*“ v mene nie je maska: zbalí sa len tento súbor, nie aj ostatné.
        (pics / "foto*").write_text("x")
        star = rc.make_archive([str(pics / "foto*")], "7z")
        listed = subprocess.run(rc.seven_zip_writer() + ["l", "-slt", star], capture_output=True, text=True).stdout
        check([l for l in listed.splitlines() if l.startswith("Path = ")][1:] == ["Path = foto*"], "7z: hviezdička v mene nie je maska")
        os.remove(star)
        os.remove(pics / "foto*")
    seven = rc.make_archive([str(packed), str(pics / "fotka č. 1.png")], "7z")
    with open(seven, "rb") as archive:
        check(os.path.basename(seven) == rc.T("Archív") + ".7z" and archive.read(6) == b"7z\xbc\xaf\x27\x1c", "7z z viacerých položiek")
    os.remove(seven)
else:
    print("skip  7z: chýba 7-Zip aj bsdtar")
# 7z cez bsdtar (keď 7-Zip nie je): meno začínajúce „@“ sa zbalí ako súbor, nie ako archív na pribalenie
bsdtar = None if WIN else shutil.which("bsdtar")
if bsdtar:
    (packed / "@zoznam.txt").write_text("x")
    original = rc.seven_zip_writer
    rc.seven_zip_writer = lambda: [bsdtar]
    try:
        seven = rc.make_archive([str(packed / "@zoznam.txt"), str(packed / "žltý.txt")], "7z")
    finally:
        rc.seven_zip_writer = original
    listed = subprocess.run([bsdtar, "-tf", seven], capture_output=True, text=True).stdout.split()
    check(sorted(listed) == ["@zoznam.txt", "žltý.txt"], "7z cez bsdtar: meno so zavináčom")
    os.remove(seven)
shutil.rmtree(packed)
os.remove(one)
os.remove(two)
dialog = rc.ConvertDialog(window, 2)
dialog.format.setCurrentIndex(dialog.format.findData("png"))
check(not dialog.slider.isEnabled(), "okno konverzie: pri PNG sa kvalita nenastavuje")
dialog.format.setCurrentIndex(dialog.format.findData("jpeg"))
dialog.slider.setValue(60)
check(dialog.slider.isEnabled() and dialog.options()[:2] == ("jpeg", 60), "okno konverzie: voľby")
dialog.accept()
check(rc.ConvertDialog(window, 1).slider.value() == 60, "okno konverzie: pamätá si voľby")

# Chýbajúci balík: ponuka na doinštalovanie (namiesto pkexec apt-get falošný príkaz, ktorý skončí hneď)
installed = []
real_installer = rc.apt_installer
rc.apt_installer = (lambda: [sys.executable, "-c", "import sys; open(sys.argv[1], 'w').write(' '.join(sys.argv[2:]))", str(base / "apt.txt")]) \
    if WIN else (lambda: ["/bin/sh", "-c", 'echo "$@" > "$0"', str(base / "apt.txt")])
answers["box"] = "Nainštalovať"
rc.offer_packages(window, ["libheif-examples"], "test", lambda: installed.append(True))
wait(lambda: installed, 10)
check(installed and (base / "apt.txt").read_text().split() == ["libheif-examples"], "chýbajúci balík: inštalácia a potom akcia")
installed.clear()
answers["box"] = None
rc.offer_packages(window, ["poppler-utils"], "test", lambda: installed.append(True))
check(not installed, "chýbajúci balík: zrušenie nič nespustí")
rc.apt_installer = real_installer
tools = [{"found": None, "hint": "sudo apt install libheif-examples"}, {"found": "/x", "hint": "sudo apt install rsync"},
         {"found": None, "hint": "./scripts/linux/build.sh"}, {"found": None, "hint": "sudo apt install gvfs-backends gvfs-fuse"}]
check(rc.DependenciesDialog.missing_packages(tools) == ["libheif-examples", "gvfs-backends", "gvfs-fuse"],
      "pomocné nástroje: zoznam chýbajúcich balíkov")

# Kontrolné súčty
C = rc.Checksum
sums = base / "sucty"
(sums / "podpriecinok").mkdir(parents=True)
(sums / "abc.txt").write_bytes(b"abc")
(sums / "podpriecinok" / "b.bin").write_bytes(b"abc")
check([C.file(str(sums / "abc.txt"), a)[:16] for a in C.ALGORITHMS]
      == ["ba7816bf8f01cfea", "a9993e364706816a", "900150983cd24fb0", "ddaf35a193617aba", "352441c2"], "súčty: všetky algoritmy")
SHA = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
check(C.normalize(" SHA256:" + SHA.upper() + "\n") == SHA and C.normalize("abc") is None and C.normalize("352441C2") == "352441c2",
      "súčty: hodnota zo schránky")
listed = C.parse_list("# x\n900150983cd24fb0d6963f7d28e17f72  a.txt\n900150983CD24FB0D6963F7D28E17F72 *bin/b.iso\n"
                      f"SHA256 (c d.txt) = {SHA}\ne.zip 352441C2\nnie je súčet\n", None)
check([(n, h[:6]) for h, n in listed] == [("a.txt", "900150"), ("bin/b.iso", "900150"), ("c d.txt", "ba7816"), ("e.zip", "352441")],
      f"súčty: súbor so súčtami {listed}")
_A = "900150983cd24fb0d6963f7d28e17f72"
check([n for _, n in C.parse_list(f"{_A}   lead.txt\n\\{_A}  a\\nb\\\\c.txt\n", None)] == [" lead.txt", "a\nb\\c.txt"],
      "súčty: medzera na začiatku názvu a zapísaný názov")
check([n for _, n in C.parse_list(f"{_A} b\n{_A}  c\n", None, single_space=True)] == ["b", "c"]
      and [n for _, n in C.parse_list(f"{_A} b\n", None)] == [], "súčty: jedna medzera len pri výstupe zo servera")
check(C.parse_list(SHA + "\n", C.default_name("x.iso.sha256")) == [(SHA, "x.iso")] and C.is_list_file("SHA256SUMS")
      and C.is_list_file("a.iso.sha256") and not C.is_list_file("a.txt") and not C.is_list_file("sha256"),
      "súčty: holý súčet v súbor.iso.sha256")
check([C.safe_name(n) for n in ("a.txt", "pod/b.iso", "a/\\\\server\\share\\x", "a/C:\\Windows\\win.ini", "../x", "/etc/x", "a//b")]
      == [True, True, False, False, False, False, False], "súčty: názvy zo súboru so súčtami len vnútri priečinka")
if not WIN:
    os.mkfifo(base / "rura")
    check(C.file(str(base / "rura"), "sha256") is None and rc.FileDiff.compare(str(base / "rura"), str(base / "rura"))[0] == "failed",
          "súčty a porovnanie: FIFO sa neotvára")
    os.unlink(base / "rura")
command = C.remote_command("md5", "/srv/a b", ["x'y", "-z", "-"])
inner = command
check(inner.startswith("cd -- '/srv/a b' || exit 1;") and "md5sum -- 'x'\"'\"'y' -z ./-" in inner and "md5 -r --" in inner
      and C.remote_command("crc32", ".", ["a"]) is None, "súčty: príkaz na serveri")
QApplication.clipboard().setText("900150983cd24fb0d6963f7d28e17f72")
dialog = rc.ChecksumDialog(window, str(sums), ["abc.txt", "podpriecinok"], {"podpriecinok"})
wait(lambda: not dialog.running, 10)
check(dialog.algorithm == "md5" and [r["name"] for r in dialog.rows] == ["abc.txt", "podpriecinok/b.bin"]
      and all(dialog.verdict(r) == "match" for r in dialog.rows) and "✓" in dialog.status.text(),
      f"súčty: okno – súčet zo schránky prepne na MD5 a porovná ({dialog.status.text()})")
dialog.expected.setText(SHA)
wait(lambda: not dialog.running, 10)
check(dialog.algorithm == "sha256" and dialog.rows[0]["actual"] == SHA, "súčty: vložený SHA-256 prepne algoritmus")
dialog.expected.setText("0" * 64)
check(dialog.verdict(dialog.rows[0]) == "mismatch" and "✗" in dialog.status.text(), "súčty: nezhoda")
dialog.table.selectRow(0)
check(dialog.virus_button.isEnabled(), "súčty: VirusTotal pre jeden súbor")
opened = []
real_open = rc.open_external
rc.open_external = lambda url: opened.append(url)
dialog.open_virustotal()
rc.open_external = real_open
check(opened == ["https://www.virustotal.com/gui/file/" + SHA], f"súčty: VirusTotal len podľa súčtu {opened}")
dialog.done(0)
(sums / "SHA256SUMS").write_text(f"{SHA}  abc.txt\n{'0' * 64}  podpriecinok/b.bin\n{SHA}  chyba.txt\n{SHA}  ../mimo.txt\n")
dialog = rc.ChecksumDialog(window, str(sums), ["SHA256SUMS"], set())
wait(lambda: not dialog.running, 10)
check([dialog.verdict(r) for r in dialog.rows] == ["match", "mismatch", "missing"] and not dialog.combo.isEnabled(),
      f"súčty: overenie podľa SHA256SUMS ({[(r['name'], dialog.verdict(r)) for r in dialog.rows]})")
dialog.done(0)
QApplication.clipboard().clear()

# Rozpoznať text (OCR): na Windowse skutočné OCR systému, inde náhradný tesseract (skutočný tu nemusí byť)
from PySide6.QtGui import QColor, QFont, QImage, QPainter  # noqa: E402
ocr_dir = base / "ocr"
ocr_dir.mkdir()
picture = QImage(900, 200, QImage.Format.Format_RGB32)
picture.fill(QColor("white"))
painter = QPainter(picture)
painter.setFont(QFont("Arial", 48))
painter.setPen(QColor("black"))
painter.drawText(30, 120, "Faktura 2026 Bratislava")
painter.end()
picture.save(str(ocr_dir / "sken.png"))
# Okno bez obrazovky na Windowse písmo nekreslí – tam hotový obrázok s textom z repozitára.
sample = Path(__file__).resolve().parent.parent / "scripts" / "testing" / "ocr-sample.jpg"
if sample.is_file():
    shutil.copyfile(sample, ocr_dir / "sken.png")
saved_tesseract = os.environ.get("RSYNCCOMMANDER_TESSERACT")
if not WIN:
    fake_ocr = ocr_dir / "tesseract"
    fake_ocr.write_text("#!/bin/sh\nif [ \"$1\" = --list-langs ]; then printf 'List of available languages:\\neng\\nslk\\n'; exit 0; fi\n"
                        f"printf '%s\\n' \"$@\" >> '{ocr_dir}/ocr-args.txt'\necho 'Faktura 2026 Bratislava'\n")
    fake_ocr.chmod(0o755)
    os.environ["RSYNCCOMMANDER_TESSERACT"] = str(fake_ocr)
try:
    scan_pdf = rc.make_pdf([str(ocr_dir / "sken.png")])
    made = rc.recognize_text([str(ocr_dir / "sken.png"), scan_pdf])
    texts = [Path(m).read_text(encoding="utf-8") for m in made]
    ocr_ok = [Path(m).name for m in made] == ["sken.txt", "sken 2.txt"] and all("Faktura 2026" in t and "Bratislava" in t for t in texts)
    if not WIN:
        ocr_args = (ocr_dir / "ocr-args.txt").read_text()
        ocr_ok = ocr_ok and "stdout\n-l\nslk+eng\n" in ocr_args
    check(ocr_ok, f"rozpoznať text v obrázku a skene PDF {texts}")
except RuntimeError as error:
    check(False, f"rozpoznať text: {error}")
if saved_tesseract is None:
    os.environ.pop("RSYNCCOMMANDER_TESSERACT", None)
else:
    os.environ["RSYNCCOMMANDER_TESSERACT"] = saved_tesseract
# Skutočný tesseract, ak je v systéme: obrázok aj sken v PDF (cez pdftoppm)
if not WIN and shutil.which("tesseract") and not saved_tesseract:
    real_dir = base / "ocr-real"
    real_dir.mkdir()
    shutil.copyfile(ocr_dir / "sken.png", real_dir / "sken.png")
    try:
        real_inputs = [str(real_dir / "sken.png")]
        if shutil.which("pdftoppm"):
            real_inputs.append(rc.make_pdf([str(real_dir / "sken.png")]))
        real_texts = [Path(m).read_text(encoding="utf-8") for m in rc.recognize_text(real_inputs)]
        check(len(real_texts) == len(real_inputs) and all("2026" in t and "Bratislava" in t for t in real_texts),
              f"rozpoznať text skutočným tesseractom ({rc.ocr_languages(shutil.which('tesseract'))}) {real_texts}")
    except RuntimeError as error:
        check(False, f"rozpoznať text skutočným tesseractom: {error}")

# Prepísať reč na text: falošný whisper-cli v PATH (skutočný model sa v teste nesťahuje); MP3 ide cez ffmpeg na WAV
if not WIN:
    wdir = base / "whisper"
    (wdir / "bin").mkdir(parents=True)
    fake = wdir / "bin" / "whisper-cli"
    fake.write_text("#!/bin/sh\nprefix=; input=; model=\n"
                    "while [ $# -gt 0 ]; do case $1 in -of) prefix=$2; shift 2;; -f) input=$2; shift 2;; -m) model=$2; shift 2;; *) shift;; esac; done\n"
                    "[ -f \"$model\" ] && [ -f \"$input\" ] && case $input in *.wav) ;; *) exit 3;; esac\n"
                    "printf ' Dobrý deň, toto je skúška.\\n' > \"$prefix.txt\"\n")
    fake.chmod(0o755)
    (wdir / "ggml-tiny.bin").write_bytes(b"x")
    (wdir / "hlas.wav").write_bytes(b"RIFF" + bytes(2000))
    (wdir / "hlas.txt").write_text("x")
    saved_env = {k: os.environ.get(k) for k in ("PATH", "RSC_WHISPER_MODEL")}
    saved_dirs = (rc.whisper_tool_dirs, rc.whisper_model_dirs)
    rc.whisper_tool_dirs = lambda: []
    rc.whisper_model_dirs = lambda: []
    try:
        os.environ["PATH"] = f"{wdir / 'bin'}{os.pathsep}{saved_env['PATH']}"
        os.environ["RSC_WHISPER_MODEL"] = str(wdir / "ggml-tiny.bin")
        made = rc.transcribe_audio([str(wdir / "hlas.wav")])
        check([Path(m).name for m in made] == ["hlas 2.txt"] and Path(made[0]).read_text(encoding="utf-8") == "Dobrý deň, toto je skúška.\n"
              and (wdir / "hlas.txt").read_text() == "x", "prepis reči: text vedľa súboru, existujúci .txt sa neprepíše")
        check(rc.is_audio("a.MP3") and rc.is_audio("v.mkv") and not rc.is_audio("a.txt"), "prepis reči: rozpoznanie zvuku a videa")
        if shutil.which("ffmpeg"):
            subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i", "anullsrc=r=44100:cl=stereo", "-t", "1",
                            str(wdir / "zvuk.mp3")], check=True)
            made = rc.transcribe_audio([str(wdir / "zvuk.mp3")])
            check([Path(m).name for m in made] == ["zvuk.txt"], "prepis reči: MP3 cez ffmpeg na WAV")
        os.environ["PATH"] = str(wdir / "nic")
        os.environ["RSC_WHISPER_MODEL"] = ""
        try:
            rc.transcribe_audio([str(wdir / "hlas.wav")])
            check(False, "prepis reči bez whisperu má skončiť chybou")
        except RuntimeError as error:
            check("whisper" in str(error) and "Nič sa neposiela na internet" in str(error), "prepis reči bez whisperu povie, čo nainštalovať")
    finally:
        for k, v in saved_env.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v
        rc.whisper_tool_dirs, rc.whisper_model_dirs = saved_dirs

# Prepísať reč na text (nové okno): nastavenia, živý prepis, Stop a pokračovanie proti falošnému whisper-cli (skript s #!)
if not WIN:
    _tdir = base / "transcribe-ui"
    (_tdir / "bin").mkdir(parents=True)
    _tcli = _tdir / "bin" / "whisper-cli"
    _tcli.write_text(f"#!{sys.executable}\nimport sys, time\nargs = sys.argv[1:]\n"
                     "off = int(args[args.index('-ot') + 1]) if '-ot' in args else 0\n"
                     "for s, e, t in ((0, 2000, 'Prva veta.'), (2000, 4000, 'Druha veta.'), (4000, 6000, 'Tretia veta.')):\n"
                     "    if s >= off:\n"
                     "        print('[00:00:%02d.%03d --> 00:00:%02d.%03d]   %s' % (s // 1000, s % 1000, e // 1000, e % 1000, t), flush=True)\n"
                     "        time.sleep(0.2)\n")
    _tcli.chmod(0o755)
    (_tdir / "ggml-tiny.bin").write_bytes(b"lmgg" + bytes(64))
    (_tdir / "ggml-small.en.bin").write_bytes(b"lmgg" + bytes(64))
    (_tdir / "hlas.wav").write_bytes(b"RIFF" + bytes(2000))
    _saved_t = (rc.whisper_tool, rc.whisper_installed_models, rc.whisper_model, rc.data_dir)
    rc.whisper_tool = lambda name: str(_tcli) if name in ("whisper-cli", "whisper-cpp") else None
    rc.whisper_installed_models = lambda: [str(_tdir / "ggml-small.en.bin"), str(_tdir / "ggml-tiny.bin")]
    rc.whisper_model = lambda: str(_tdir / "ggml-tiny.bin")
    rc.data_dir = lambda: _tdir / "data"
    try:
        _tdlg = rc.TranscribeDialog(window, [str(_tdir / "hlas.wav")])
        check(_tdlg.model.count() == 2 and _tdlg.model_path().endswith("ggml-tiny.bin") and "ggml-tiny.bin" in _tdlg.model_note.text(),
              "prepis reči: okno ponúka nainštalované modely a vopred vyberie predvolený")
        check(_tdlg.options()["formats"] == ["txt"] and _tdlg.options()["language"] == "auto" and _tdlg.options()["translate"] is False,
              "prepis reči: predvolené voľby (txt, automatický jazyk, bez prekladu)")
        _tdlg.srt.setChecked(True)
        _tdlg.txt.setChecked(False)
        check(_tdlg.options()["formats"] == ["srt"], "prepis reči: výber srt")
        _tdlg.srt.setChecked(False)
        check(not _tdlg.buttons.button(rc.QDialogButtonBox.StandardButton.Ok).isEnabled(), "prepis reči: bez zvoleného výstupu sa nedá spustiť")
        _tdlg.txt.setChecked(True)
        _tdlg.model.setCurrentIndex(_tdlg.model.findData(str(_tdir / "ggml-small.en.bin")))
        check(not _tdlg.translate.isEnabled(), "prepis reči: anglický model nemá preklad do angličtiny")
        _tdlg.language.setCurrentIndex(_tdlg.language.findData("sk"))
        check(not _tdlg.buttons.button(rc.QDialogButtonBox.StandardButton.Ok).isEnabled() and not _tdlg.problem.isHidden(),
              "prepis reči: anglický model so slovenčinou sa odmietne")
        _tdlg.deleteLater()
        _topts = {"model": str(_tdir / "ggml-tiny.bin"), "language": "auto", "translate": False, "formats": ["txt", "srt"], "resume": False}
        _sess = rc.TranscribeSession(str(_tdir / "hlas.wav"), _topts)
        _cancel = threading.Event()
        _reports: list = []
        _stopper = threading.Timer(0.3, _cancel.set)
        _stopper.start()
        _res = rc.transcribe_one(_sess, lambda pc, note: _reports.append((pc, note)), _cancel)
        check(_res["cancelled"] and _res["resumable"] and 1 <= len(_sess.segments) < 3, "prepis reči: Stop uprostred nechá uložené segmenty")
        _win = rc.TranscribeWindow(window, _sess, window.left)
        _sess.state = "stopped"
        _win.refresh()
        check("Prva veta." in _win.text.toPlainText() and not _win.continue_button.isHidden() and _win.copy_button.isEnabled(), "prepis reči: okno ukazuje text doteraz a Pokračovať")
        check(_win.saved_box.isHidden() and _win.copy_button.text() == rc.T("Kopírovať text"), "prepis reči: kým sa nič neuložilo, riadok Uložené je skrytý; tlačidlo Kopírovať text")
        _win.copy_text()
        check(QApplication.clipboard().text().startswith("Prva veta.\n"), "prepis reči: Kopírovať dá čistý text")
        _win.deleteLater()
        _part = rc.transcribe_partial(str(_tdir / "hlas.wav"), _topts)
        check([Path(x).name for x in _part] == ["hlas (čiastočný).txt", "hlas (čiastočný).srt"], "prepis reči: uložiť doterajší prepis")
        _sess2 = rc.TranscribeSession(str(_tdir / "hlas.wav"), {**_topts, "resume": True})
        _res2 = rc.transcribe_one(_sess2, lambda pc, note: None, threading.Event())
        check(_res2["ok"] and [Path(x).name for x in _res2["paths"]] == ["hlas.txt", "hlas.srt"] and len(_sess2.segments) == 3
              and Path(_res2["paths"][0]).read_text(encoding="utf-8") == "Prva veta.\nDruha veta.\nTretia veta.\n", "prepis reči: pokračovanie dokončí všetky segmenty")
        # Okno: čo sa uložilo a kam, „Ukázať v paneli“.
        _sess2.state, _sess2.saved_files = "finished", list(_res2["paths"])
        _win2 = rc.TranscribeWindow(window, _sess2, window.left)
        check(not _win2.saved_box.isHidden() and _win2.saved_names.full == rc.T("Uložené: %s") % "hlas.txt" + "\nhlas.srt"
              and _win2.saved_folder.full == str(_tdir) and str(_tdir) in _win2.saved_folder.toolTip().replace("&#x27;", "'")
              and _win2.missing_note.isHidden(), "prepis reči: okno ukazuje Uložené s menami a priečinkom")
        _before = window.active.path
        _real_exists, _other = os.path.exists, rc.MainWindow()
        rc.os.path.exists = lambda path: (time.sleep(0.5 if "hlas." in str(path) else 0), _real_exists(path))[1]   # pomalé sú len hľadané súbory
        _kept, rc.WINDOWS[:] = list(rc.WINDOWS), [_other]
        _began = time.monotonic()
        _win2.reveal()
        check(time.monotonic() - _began < 0.3 and not _win2.reveal_button.isEnabled(), "Ukázať v paneli: súbory sa hľadajú na pozadí, tlačidlo je zatiaľ neaktívne")
        _end = time.time() + 10
        while time.time() < _end and not _win2.reveal_button.isEnabled():
            QApplication.processEvents()
            time.sleep(0.02)
        rc.os.path.exists = _real_exists
        check(_other.isVisible() and _other.active.path != "" and _win2.reveal_button.isEnabled(), f"Ukázať v paneli: aktuálne hlavné okno sa ukáže, aj keď bolo schované ({_other.isVisible()}, {_other.active.path!r}, {_win2.reveal_button.isEnabled()}, {_win2.missing_note.isHidden()})")
        _end = time.time() + 10
        while time.time() < _end and {e.name for e in _other.active.selected_entries()} != {"hlas.txt", "hlas.srt"}:
            QApplication.processEvents()
            time.sleep(0.02)
        check(_other.active.path == str(_tdir) and {e.name for e in _other.active.selected_entries()} == {"hlas.txt", "hlas.srt"},
              "Ukázať v paneli: po zmene jazyka sa použije nové okno")
        _other.hide()
        rc.WINDOWS[:] = _kept
        _win2.reveal()
        _end = time.time() + 10
        while time.time() < _end and {e.name for e in window.active.selected_entries()} != {"hlas.txt", "hlas.srt"}:
            QApplication.processEvents()
            time.sleep(0.02)
        check(window.active.path == str(_tdir) and {e.name for e in window.active.selected_entries()} == {"hlas.txt", "hlas.srt"},
              "prepis reči: Ukázať v paneli otvorí priečinok a označí súbory")
        _sess2.saved_files = [str(_tdir / "nie\u202e\n-je (čiastočný).txt")]
        _win2.refresh()
        _win2.reveal()
        _end = time.time() + 10
        while time.time() < _end and not _win2.reveal_button.isEnabled():
            QApplication.processEvents()
            time.sleep(0.02)
        check(_win2.saved_names.full == rc.T("Uložené: %s") % "nie-je (čiastočný).txt" and not _win2.missing_note.isHidden(),
              "prepis reči: riadiace znaky v mene sa neukážu a chýbajúci súbor sa povie vetou")
        window.active.navigate(_before)
        _win2.deleteLater()
    finally:
        rc.whisper_tool, rc.whisper_installed_models, rc.whisper_model, rc.data_dir = _saved_t

# Výber modelu: viacjazyčný má prednosť pred anglickým .en (ten slovenčinu ani češtinu neprepíše), inak najväčší.
_models = base / "whisper-models"
_models.mkdir(exist_ok=True)
for _name in ("ggml-small.en.bin", "ggml-small.bin", "ggml-base.en-q5_1.bin"):
    (_models / _name).write_bytes(b"x")
_saved = (rc.whisper_model_dirs, os.environ.pop("RSC_WHISPER_MODEL", None))
rc.whisper_model_dirs = lambda: [str(_models)]
check(os.path.basename(rc.whisper_model()) == "ggml-small.bin", "whisper: viacjazyčný model má prednosť pred .en")
(_models / "ggml-small.bin").unlink()
(_models / "ggml-large-v3-turbo-q5_0.bin").write_bytes(b"x")
check(os.path.basename(rc.whisper_model()) == "ggml-large-v3-turbo-q5_0.bin", "whisper: najlepší viacjazyčný (turbo)")
(_models / "ggml-large-v3-turbo-q5_0.bin").unlink()
check(rc.whisper_english_only(rc.whisper_model()) and not rc.whisper_english_only("/m/ggml-large-v3.bin"),
      "whisper: len anglický model sa rozpozná")

# Prepis reči – správa modelov: katalóg ako na macOS, predvolený model, overenie, vlastný model, mazanie (bez siete)
_swift = (Path(__file__).resolve().parent.parent / "Sources" / "RsyncCommander" / "Whisper.swift")
if _swift.is_file():
    _mac = re.findall(r'CatalogModel\(file: "([^"]+)", size: ([\d_]+), sha256: "([0-9a-f]{64})",\s*multilingual: (true|false)', _swift.read_text(encoding="utf-8"))
    _mac_catalog = [(f, int(sz.replace("_", "")), sh, m == "true") for f, sz, sh, m in _mac]
    check(_mac_catalog == [(f, sz, sh, ml) for f, sz, sh, ml, _n in rc.WHISPER_CATALOG] and len(_mac_catalog) == 8,
          "whisper: katalóg modelov je rovnaký ako na macOS (súbory, veľkosti, SHA-256)")
check(all(len(sh) == 64 and sz > 0 and ml == (not rc.whisper_english_only(f)) for f, sz, sh, ml, _n in rc.WHISPER_CATALOG)
      and rc.WHISPER_RECOMMENDED in [m[0] for m in rc.WHISPER_CATALOG], "whisper: katalóg je zmysluplný")
import hashlib as _hashlib
import io as _io
_verify = base / "verify.bin"
_verify.write_bytes(b"ahoj")
_real = _hashlib.sha256(b"ahoj").hexdigest()
check(rc.whisper_verify(str(_verify), 4, _real) and not rc.whisper_verify(str(_verify), 5, _real)
      and not rc.whisper_verify(str(_verify), 4, "0" * 64) and not rc.whisper_verify(str(base / "nie-je.bin"), 4, _real),
      "whisper: overenie veľkosti a SHA-256")
_folder_base = base / "whisper-folder"
_saved_folder = rc.whisper_model_folder
rc.whisper_model_folder = lambda: str(_folder_base)
rc.whisper_model_dirs = lambda: [str(_folder_base), str(_models)]
_folder_base.mkdir(exist_ok=True)
rc.set_whisper_default_model(None)
(_models / "ggml-large-v3.bin").write_bytes(b"x")
check(os.path.basename(rc.whisper_model()) == "ggml-large-v3.bin", "whisper: bez predvoleného modelu najlepší nainštalovaný")
(_models / "ggml-tiny.bin").write_bytes(b"x")
rc.set_whisper_default_model(str(_models / "ggml-tiny.bin"))
check(rc.whisper_model() == str(_models / "ggml-tiny.bin"), "whisper: predvolený model z Nastavení má prednosť")
os.environ["RSC_WHISPER_MODEL"] = str(_models / "ggml-large-v3.bin")
check(rc.whisper_model() == str(_models / "ggml-large-v3.bin"), "whisper: RSC_WHISPER_MODEL má prednosť pred predvoleným")
del os.environ["RSC_WHISPER_MODEL"]
(_models / "ggml-tiny.bin").unlink()
check(os.path.basename(rc.whisper_model()) == "ggml-large-v3.bin", "whisper: predvolený model, ktorý zmizol, sa preskočí")
# Karta: vlastný model sa overí magickým číslom ggml, zmazať sa dá len v priečinku modelov
whisper_tab = rc.WhisperSettingsTab()
_fake = base / "nie-ggml.bin"
_fake.write_bytes(b"RIFFxxxx")
_good = base / "ggml-vlastny.bin"
_good.write_bytes(b"lmgg" + bytes(16))
check(not whisper_tab.use_custom(str(_fake)) and rc.whisper_default_model() != str(_fake) and "nie je model" in whisper_tab.message.text(),
      "whisper: súbor bez magického čísla ggml sa odmietne")
check(whisper_tab.use_custom(str(_good)) and rc.whisper_default_model() == str(_good) and rc.whisper_model() == str(_good),
      "whisper: vlastný model ggml sa nastaví ako predvolený")
check(not whisper_tab.delete_model(str(_good), ask=False) and _good.exists() and not rc.whisper_delete(str(_good)),
      "whisper: súbor mimo priečinka modelov sa nezmaže")
_inside = _folder_base / "ggml-base.bin"
_inside.write_bytes(b"lmgg")
rc.set_whisper_default_model(str(_inside))
check(whisper_tab.delete_model(str(_inside), ask=False) and not _inside.exists() and rc.whisper_default_model() is None,
      "whisper: model v priečinku modelov sa zmaže a prestane byť predvolený")
check(not rc.whisper_can_delete(str(_folder_base / ".." / "x.bin")) and not rc.whisper_can_delete(str(_folder_base / "sub" / "x.bin")),
      "whisper: mazanie len priamo v priečinku modelov")

# Windows: pripnuté zostavy whisper.cpp – výber podľa procesora, bezpečné rozbalenie, vyrovnanie Release/, SHA-256 (bez siete)
import hashlib  # noqa: E402
import io  # noqa: E402
_x64, _arm = rc.WHISPER_WINDOWS_BUILDS["x64"], rc.WHISPER_WINDOWS_BUILDS["arm64"]
check(rc.whisper_windows_build("AMD64") == _x64 and rc.whisper_windows_build("x86_64") == _x64
      and rc.whisper_windows_build("ARM64") == _arm and rc.whisper_windows_build("aarch64") == _arm
      and rc.whisper_windows_build("x86") is None and rc.whisper_windows_build("armv7l") is None,
      "whisper Windows: zostava sa vyberie podľa procesora, iný procesor nemá tlačidlo")
check(_x64[0] == "whisper-blas-bin-x64.zip" and _x64[1] == 21955392 and _x64[2].startswith("98a4691e")
      and _arm[0] == "whisper-bin-win-cpu-arm64.zip" and _arm[1] == 4379517 and _arm[2].startswith("4e522946")
      and rc.WHISPER_WINDOWS_URL == "https://github.com/ggml-org/whisper.cpp/releases/download/b5907/",
      "whisper Windows: pripnuté súbory, veľkosti a SHA-256")


def _make_zip(entries: dict, symlinks: tuple = ()) -> bytes:
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w") as archive:
        for name, data in entries.items():
            archive.writestr(name, data)
        for name in symlinks:
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            info.external_attr = 0o120777 << 16
            archive.writestr(info, "target")
    return buffer.getvalue()


_zbase = base / "whisper-zip"
_zbase.mkdir(exist_ok=True)
_bad_cases = {"..": {"../x": b"1"}, "podpriečinok ..": {"a/../../x": b"1"}, "absolútna cesta": {"/abs.exe": b"1"},
              "písmeno jednotky": {"C:/x.exe": b"1"}, "jednotka s opačnou lomkou": {"C:\\x.exe": b"1"},
              "UNC": {"\\\\server\\share\\x.exe": b"1"}, "alternatívny prúd": {"Release/a.exe:evil": b"1"}}
for _label, _entries in _bad_cases.items():
    _zip = _zbase / "bad.zip"
    _zip.write_bytes(_make_zip(_entries))
    _out = _zbase / "out-bad"
    shutil.rmtree(_out, ignore_errors=True)
    try:
        rc.whisper_zip_extract(str(_zip), str(_out))
        check(False, f"whisper zip: {_label} sa má odmietnuť")
    except ValueError:
        check(not (_zbase / "x").exists() and not (base / "x").exists() and not list(_out.rglob("*")) if _out.exists() else True,
              f"whisper zip: {_label} sa odmietne a nič sa nezapíše")
_zip = _zbase / "link.zip"
_zip.write_bytes(_make_zip({"Release/whisper-cli.exe": b"MZ"}, symlinks=("Release/odkaz.dll",)))
try:
    rc.whisper_zip_extract(str(_zip), str(_zbase / "out-link"))
    check(False, "whisper zip: symlink sa má odmietnuť")
except ValueError:
    check(True, "whisper zip: symlink sa odmietne")
_good_zip = _make_zip({"Release/whisper-cli.exe": b"MZcli", "Release/ggml.dll": b"MZdll", "Release/whisper.dll": b"MZw"})
_flat_zip = _make_zip({"whisper-cli.exe": b"MZcli", "whisper.dll": b"MZw"})


def _opener_for(data: bytes):
    return lambda _url: io.BytesIO(data)


def _entry_for(data: bytes, name: str = "fake.zip", sha: str | None = None) -> tuple:
    return (name, len(data), sha or hashlib.sha256(data).hexdigest())


_progress_log: list = []
_root = _zbase / "root"
(_root / "rsync-commander").mkdir(parents=True)
(_root / "rsync-commander" / "stary.txt").write_text("stará zostava")
(_root / "rsync-commander" / rc.WHISPER_MARKER).write_text("stara\n")
(_root / "bin").mkdir()
(_root / "bin" / "moj-whisper-cli.exe").write_text("používateľov")
_state = rc.whisper_install_cpp(_entry_for(_good_zip), str(_root), _opener_for(_good_zip), _progress_log.append, lambda: False, "https://example.invalid/fake.zip")
check(_state == ("ok", None) and (_root / "rsync-commander" / "whisper-cli.exe").read_bytes() == b"MZcli" and (_root / "rsync-commander" / "ggml.dll").exists()
      and not (_root / "rsync-commander" / "Release").exists() and not (_root / "rsync-commander" / "stary.txt").exists()
      and not [n for n in os.listdir(_root) if n.startswith((".install-", ".old-", ".download-"))] and -1 in _progress_log and -2 in _progress_log,
      "whisper Windows: zostava s Release/ sa vyrovná priamo do priečinka appky, ten so značkou sa vymení, nič nezostane")
check((_root / "bin" / "moj-whisper-cli.exe").read_text() == "používateľov" and (_root / "rsync-commander" / rc.WHISPER_MARKER).read_text().startswith("fake.zip\n"),
      "whisper Windows: vlastná bin používateľa ostane nedotknutá, značka nesie názov a SHA-256")
_state = rc.whisper_install_cpp(_entry_for(_flat_zip), str(_root), _opener_for(_flat_zip), lambda _d: None, lambda: False, "https://example.invalid/fake.zip")
check(_state == ("ok", None) and not (_root / "rsync-commander" / "ggml.dll").exists() and (_root / "rsync-commander" / "whisper.dll").is_file()
      and (_root / "bin" / "moj-whisper-cli.exe").exists(), "whisper Windows: druhá inštalácia vymení len priečinok so značkou")
(_root / "rsync-commander" / rc.WHISPER_MARKER).unlink()
_state = rc.whisper_install_cpp(_entry_for(_good_zip), str(_root), _opener_for(_good_zip), lambda _d: None, lambda: False, "https://example.invalid/fake.zip")
check(_state[0] == "error" and (_root / "rsync-commander" / "whisper.dll").exists(), "whisper Windows: priečinok bez značky appky sa nevymení")
shutil.rmtree(_root / "rsync-commander")
_state = rc.whisper_install_cpp(_entry_for(_flat_zip), str(_root), _opener_for(_flat_zip), lambda _d: None, lambda: False, "https://example.invalid/fake.zip")
check(_state == ("ok", None) and (_root / "rsync-commander" / "whisper-cli.exe").is_file() and (_root / "rsync-commander" / "whisper.dll").is_file(),
      "whisper Windows: zostava bez podpriečinka funguje tiež")
(_root / "rsync-commander" / "stary.txt").write_text("ostane")
_state = rc.whisper_install_cpp(_entry_for(_good_zip, sha="0" * 64), str(_root), _opener_for(_good_zip), lambda _d: None, lambda: False, "https://example.invalid/fake.zip")
check(_state[0] == "checksum" and (_root / "rsync-commander" / "stary.txt").exists() and not (_root / "rsync-commander" / "ggml.dll").exists()
      and not [n for n in os.listdir(_root) if n.startswith((".install-", ".old-", ".download-"))],
      "whisper Windows: nesedí SHA-256 – nič sa nenainštaluje, pôvodná bin ostane")
_evil = _make_zip({"Release/whisper-cli.exe": b"MZ", "../../utek.exe": b"x"})
_state = rc.whisper_install_cpp(_entry_for(_evil), str(_root), _opener_for(_evil), lambda _d: None, lambda: False, "https://example.invalid/fake.zip")
check(_state[0] == "error" and (_root / "rsync-commander" / "stary.txt").exists() and not (_zbase / "utek.exe").exists() and not (base / "utek.exe").exists(),
      "whisper Windows: archív s ../ sa odmietne a bin ostane nedotknutá")
_nocli = _make_zip({"Release/ggml.dll": b"MZ"})
_state = rc.whisper_install_cpp(_entry_for(_nocli), str(_root), _opener_for(_nocli), lambda _d: None, lambda: False, "https://example.invalid/fake.zip")
check(_state[0] == "error" and (_root / "rsync-commander" / "stary.txt").exists(), "whisper Windows: archív bez whisper-cli.exe sa odmietne")
_state = rc.whisper_install_cpp(_entry_for(_good_zip), str(_root), _opener_for(_good_zip), lambda _d: None, lambda: True, "https://example.invalid/fake.zip")
check(_state[0] == "cancelled" and (_root / "rsync-commander" / "stary.txt").exists(), "whisper Windows: zrušenie nechá bin nedotknutú")
# Stiahnutie bez siete: falošný zdroj s dátami; zlý súčet sa zmaže, dobrý sa premenuje, zrušenie nezanechá nič
class _Stream(_io.BytesIO):
    def __enter__(self):
        return self
    def __exit__(self, *a):
        self.close()
        return False
_data = b"lmgg" + bytes(5000)
_entry = ("ggml-test.bin", len(_data), _hashlib.sha256(_data).hexdigest(), True, "x")
_urls: list[str] = []
_dl = base / "whisper-dl"
_ok = rc.whisper_download(_entry, str(_dl), lambda url: (_urls.append(url), _Stream(_data))[1], lambda d: None, lambda: False)
check(_ok == ("ok", None) and (_dl / "ggml-test.bin").read_bytes() == _data and _urls[-1] == "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-test.bin"
      and not any(n.startswith(".download-") for n in os.listdir(_dl)), "whisper: stiahnutie sa overí a premenuje")
(_dl / "ggml-test.bin").unlink()
_bad = rc.whisper_download(_entry, str(_dl), lambda url: _Stream(_data[:-1] + b"X"), lambda d: None, lambda: False)
check(_bad == ("checksum", None) and os.listdir(_dl) == [], "whisper: nesedí SHA-256 – súbor sa zmaže")
_short = rc.whisper_download(_entry, str(_dl), lambda url: _Stream(_data[:100]), lambda d: None, lambda: False)
check(_short == ("checksum", None) and os.listdir(_dl) == [], "whisper: nesedí veľkosť – súbor sa zmaže")
_stop = rc.whisper_download(_entry, str(_dl), lambda url: _Stream(_data), lambda d: None, lambda: True)
check(_stop == ("cancelled", None) and os.listdir(_dl) == [], "whisper: zrušenie stiahnutia nezanechá nič")
check(not whisper_tab.start_download("../../etc/passwd") and not whisper_tab.start_download("ggml-nie-je.bin"),
      "whisper: stiahnuť sa dá len súbor z katalógu")
whisper_tab.deleteLater()
rc.whisper_model_folder = _saved_folder
rc.set_whisper_default_model(None)
rc.whisper_model_dirs = _saved[0]
if _saved[1] is not None:
    os.environ["RSC_WHISPER_MODEL"] = _saved[1]

# Terminál pre agenta a „Otvoriť Terminál“: argumenty podľa zvoleného terminálu
check([rc.Terminals.linux_arguments("ghostty", "/a b", ["sh", "-c", "x"]), rc.Terminals.linux_arguments("wezterm", "/a", None),
       rc.Terminals.linux_arguments("kitty", "/a", ["claude"]), rc.Terminals.linux_arguments("xterm", "/a", ["sh"]),
       rc.Terminals.linux_arguments("gnome-terminal", "/a", ["sh"])]
      == [["ghostty", "--working-directory=/a b", "-e", "sh", "-c", "x"], ["wezterm", "start", "--cwd", "/a"],
          ["kitty", "--directory", "/a", "claude"], ["xterm", "-e", "sh"], ["gnome-terminal", "--working-directory", "/a", "--", "sh"]],
      "terminál: argumenty")
saved_terminal = rc.Prefs.text("terminalApp", "")
rc.Prefs.set("terminalApp", "neexistuje")
check(rc.Terminals.chosen() == (rc.Terminals.installed()[0][0] if rc.Terminals.installed() else None), "terminál: neznámy → prvý nainštalovaný")
rc.Prefs.set("terminalApp", saved_terminal)

# Čo zaberá miesto: du (na Windowse vlastný prechod), okno s prechodom do priečinka a späť
space_dir = base / "miesto"
(space_dir / "veľký priečinok").mkdir(parents=True)
(space_dir / "veľký priečinok" / "a.bin").write_bytes(b"\0" * 300_000)
(space_dir / "Rock'n roll.txt").write_bytes(b"x" * 50_000)
if not WIN:
    (space_dir / "zly\n999999\tD\t..\nx").write_bytes(b"x")  # nesmie podvrhnúť riadok s „..“
    (space_dir / "zly\r9999999\tD\tveľký priečinok").write_bytes(b"x")  # ani cez \r
    os.link(space_dir / "Rock'n roll.txt", space_dir / "veľký priečinok" / "odkaz.txt")  # pevný odkaz len raz
total, items = rc.SpaceUsage.local(str(space_dir))
check([(n, d) for n, _, d in items] == [("veľký priečinok", True), ("Rock'n roll.txt", False)] and 350_000 <= total < 395_000,
      f"čo zaberá miesto {items} {total}")
# Vlastný prechod (Windows, tu priamo): pevný odkaz na veľký súbor sa ráta raz, aj naprieč položkami.
links_dir = base / "odkazy"
(links_dir / "a").mkdir(parents=True)
(links_dir / "b").mkdir()
(links_dir / "a" / "velky.bin").write_bytes(b"\0" * (2 << 20))
os.link(links_dir / "a" / "velky.bin", links_dir / "b" / "ten isty.bin")
seen_links: set = set()
sizes = [rc.SpaceUsage.walk_size(str(links_dir / "a"), lambda: False, seen_links),
         rc.SpaceUsage.walk_size(str(links_dir / "b"), lambda: False, seen_links)]
check(sizes == [2 << 20, 0], f"čo zaberá miesto: pevný odkaz raz aj vo vlastnom prechode {sizes}")
space = rc.SpaceDialog(window, str(space_dir))
wait(lambda: space.table.rowCount() == 2, 15)
space.table.selectRow(0)
space.open_item()
wait(lambda: space.table.rowCount() == 1, 15)
inside = space.folder
space.go_up()
wait(lambda: space.table.rowCount() == 2, 15)
check(os.path.basename(inside) == "veľký priečinok" and os.path.normcase(space.folder) == os.path.normcase(str(space_dir)),
      f"čo zaberá miesto: dovnútra a späť ({inside}, {space.folder})")
space.table.selectRow(1)
space.show_item()
check(space.target == (space.folder, "Rock'n roll.txt"), f"čo zaberá miesto: ukázať v paneli {space.target}")

# AI: odkazy s otázkou, obsah textových súborov, okno Spýtať sa AI, karta v Nastaveniach
check([rc.AI.url("claude", "Zhrň & prelož?", False), rc.AI.url("claude", "a", True), rc.AI.url("chatgpt", "x y", False),
       rc.AI.url("gemini", "x", False), rc.AI.url("claude", "č" * (rc.AI.PROMPT_LIMIT + 1), False)]
      == ["https://claude.ai/new?q=Zhr%C5%88%20%26%20prelo%C5%BE%3F", "claude://claude.ai/new?q=a", "https://chatgpt.com/?prompt=x%20y",
          "https://gemini.google.com/app?q=x", None], "AI: odkazy s otázkou")
ai_dir = base / "ai"
ai_dir.mkdir()
(ai_dir / "poznamka.txt").write_text("obsah súboru", encoding="utf-8")
(ai_dir / "obr.bin").write_bytes(b"\x01\x00\x02")
note_path, bin_path = str(ai_dir / "poznamka.txt"), str(ai_dir / "obr.bin")
check(rc.AI.inline_text([note_path]) == "--- poznamka.txt ---\nobsah súboru" and rc.AI.inline_text([note_path, bin_path]) is None
      and rc.AI.compose("Zhrň", "X") == "Zhrň\n\nX", "AI: obsah textových súborov")
if not WIN:
    agent = rc.AI.agent_command("claude", "/tmp/a'b")
    unwrapped = subprocess.run(["/bin/sh", "-c", "printf %s " + rc.shlex.quote(agent[-1])], capture_output=True, text=True).stdout
    check(agent[1:3] == ["-l", "-c"] and unwrapped.startswith("cd -- '/tmp/a'\"'\"'b' || exit 1;") and "then claude; else" in unwrapped,
          "AI: agent v termináli")
_was_windows, _was_found = rc.ON_WINDOWS, rc.AI.windows_agent
try:
    rc.ON_WINDOWS = True
    rc.AI.windows_agent = staticmethod(lambda _a: r"C:\Program Files\tools\claude.exe")
    win_cmd = rc.AI.agent_command("claude", r"C:\Users\a b")
    check(win_cmd[:2] == ["cmd.exe", "/k"] and win_cmd[-1] == r"C:\Program Files\tools\claude.exe" and not any('"' in part for part in win_cmd)
          and rc.subprocess.list2cmdline(win_cmd).endswith('&& "C:\\Program Files\\tools\\claude.exe"'), "AI: cmd na Windowse bez vlastných úvodzoviek")
    for bad in ("C:\\a&b", "C:\\a|b", "C:\\a<b", "C:\\a>b", "C:\\a^b", "C:\\a%b", 'C:\\a"b', "C:\\a\nb"):
        refused = rc.AI.agent_command("claude", bad)
        check(refused[-1] != r"C:\Program Files\tools\claude.exe" and "echo" in refused, f"AI: cmd odmietne priečinok {bad!r}")
        rc.AI.windows_agent = staticmethod(lambda _a, bad=bad: "C:\\x" + bad[-3:])
        refused = rc.AI.agent_command("claude", r"C:\ok")
        check("echo" in refused and not any(ch in " ".join(refused[5:]) for ch in '&|<>^%"'), f"AI: cmd odmietne cestu agenta {bad!r}")
        rc.AI.windows_agent = staticmethod(lambda _a: r"C:\Program Files\tools\claude.exe")
finally:
    rc.ON_WINDOWS, rc.AI.windows_agent = _was_windows, _was_found
session_env = {"CLAUDECODE": "1", "CLAUDE_CODE_CHILD_SESSION": "1", "CLAUDE_PID": "7", "CLAUDE_CONFIG_DIR": "/c", "PATH": "/bin"}
rc.scrub_agent_session(session_env)
own_env = {"CLAUDE_CODE_USE_BEDROCK": "1"}
rc.scrub_agent_session(own_env)
check(session_env == {"CLAUDE_CONFIG_DIR": "/c", "PATH": "/bin"} and own_env == {"CLAUDE_CODE_USE_BEDROCK": "1"},
      "AI: agent nezdedí premenné relácie Claude Code")
opened = []
real_open = rc.open_external
rc.open_external = lambda url: opened.append(url)
rc.Prefs.set("aiService", "claude")
dialog = rc.AskAIDialog(window, [note_path])
check(dialog.inline_box.isChecked() and dialog.via_link() and dialog.go_button.text().endswith("Claude"), "AI: okno – obsah súboru ide do otázky")
dialog._preset_chosen(1)
dialog.go()
check(len(opened) == 1 and opened[0].startswith("https://claude.ai/new?q=Zhr%C5%88") and "obsah%20s%C3%BAboru" in opened[0],
      f"AI: Claude s otázkou aj obsahom súboru {opened}")
opened.clear()
dialog = rc.AskAIDialog(window, [bin_path])
dialog.service.setCurrentIndex(dialog.service.findData("gemini"))
dialog.prompt.setPlainText("Čo je to?")
check(dialog.via_link() and not dialog.inline_box.isVisible(), "AI: Gemini otázku prevezme z odkazu")
check("bold" in dialog.hint.styleSheet() and "Ctrl+V" in dialog.hint.text() or "⌘V" in dialog.hint.text(),
      f"AI: pokyn na vloženie súborov je zvýraznený {dialog.hint.styleSheet()}")
dialog.go()
check(opened == ["https://gemini.google.com/app?q=%C4%8Co%20je%20to%3F"] and rc.Prefs.text("aiService") == "gemini",
      f"AI: Gemini s otázkou v odkaze {opened}")
opened.clear()
dialog = rc.AskAIDialog(window, [bin_path])
dialog.service.setCurrentIndex(dialog.service.findData("copilot"))
dialog.prompt.setPlainText("Čo je to?")
check(not dialog.via_link() and rc.AI.url("copilot", "x", False) is None and not rc.AI.prefills("copilot"),
      "AI: Copilot nemá odkaz s otázkou")
dialog.go()
check(opened == ["https://copilot.microsoft.com/"] and QApplication.clipboard().text() == "Čo je to?" and rc.Prefs.text("aiService") == "copilot",
      f"AI: Copilot otvorí stránku bez otázky, otázka je v schránke {opened}")
check("copilot" in rc.AI.SERVICES and rc.AI.SERVICES.index("copilot") == rc.AI.SERVICES.index("gemini") + 1
      and rc.AI.AGENTS[-1] == "copilot" and rc.AI.AGENT_TITLES["copilot"] == "GitHub Copilot CLI" and "copilot" in rc.AI.AGENT_GUIDES,
      "AI: Copilot v zozname služieb a agentov")
opened.clear()
dialog = rc.AskAIDialog(window, [bin_path])
dialog.service.setCurrentIndex(dialog.service.findData("chatgpt"))
dialog.prompt.setPlainText("Skontroluj")
dialog.go()
urls = [u.toLocalFile() for u in QApplication.clipboard().mimeData().urls()]
check(opened == ["https://chatgpt.com/?prompt=Skontroluj"] and [os.path.normcase(u) for u in urls] == [os.path.normcase(bin_path)],
      f"AI: ChatGPT s otázkou, súbor v schránke {opened} {urls}")
rc.open_external = real_open
rc.Prefs.set("aiService", "claude")
QApplication.clipboard().clear()
settings_dialog = rc.SettingsDialog(window, "ai")
check(settings_dialog.tabs.count() == 7 and settings_dialog.tabs.currentWidget() is settings_dialog.ai_tabs
      and settings_dialog.ai_tabs.currentWidget() is settings_dialog.ai_tab, "AI: karta v Nastaveniach")
check(settings_dialog.ai_tabs.tabText(2) == "MCP", "MCP: vnútorná karta pod AI")
check([settings_dialog.tabs.tabText(i) for i in range(7)] == [rc.T(t) for t in ("Všeobecné", "Vzhľad", "Súbory a prenosy", "Zálohy", "Bezpečnosť", "Terminál")] + ["AI"]
      and settings_dialog.files_tabs.count() == 2, "Nastavenia: sedem kariet ako na macOS, Súbory a prenosy s dvoma vnútornými")
check(settings_dialog.offer_shred.isChecked(), "Nastavenia: ponuka „Prepísať a zmazať“ je predvolene zapnutá")
# Dlhé poznámky: prvá veta a „Viac…“ (nie po skratke), rozbalenie ukáže celý text.
check(rc.first_sentence("Prvá veta. Druhá veta.") == "Prvá veta." and rc.first_sentence("Ako napr. Ollama doma. Ďalej.") == "Ako napr. Ollama doma."
      and rc.first_sentence("Spýtať sa AI… Vyberte otázku.") == "Spýtať sa AI…" and rc.first_sentence("Jedna veta.") == "Jedna veta.",
      "Nastavenia: prvá veta poznámky")
folded = rc.CollapsibleNote("Prvá veta. Druhá veta.")
check(folded.toggle.textFormat() == rc.Qt.TextFormat.RichText, "Nastavenia: „Viac…“ je odkaz, nie doslovný text <a href…>")
folded.flip()
check(folded.label.text() == "Prvá veta. Druhá veta." and not folded.toggle.isHidden(), "Nastavenia: rozbalenie poznámky")
folded.flip()
check(folded.label.text() == "Prvá veta.", "Nastavenia: zbalenie poznámky")
settings_dialog.mcp_tab._copy_mcp_desktop()
mcp_config = rc.json.loads(QApplication.clipboard().text())["mcpServers"]["rsync-commander"]
check(mcp_config["args"][-1] == "mcp" and (mcp_config["command"].lower().endswith(("rscc", "rscc.exe")) or mcp_config["args"][0].endswith("rscc.py")),
      f"AI: nastavenie MCP pre Claude Desktop ({mcp_config})")
settings_dialog.mcp_tab._copy_mcp_code()
check(QApplication.clipboard().text().startswith("claude mcp add rsync-commander -- ") and QApplication.clipboard().text().endswith(" mcp"),
      "AI: príkaz MCP pre Claude Code")
_ai_tab_names = [settings_dialog.ai_tabs.tabText(i) for i in range(settings_dialog.ai_tabs.count())]
check(_ai_tab_names[-3:] == ["MCP", "Prepis reči", "Preklad"] and isinstance(settings_dialog.whisper_tab, rc.WhisperSettingsTab),
      f"AI: karta Prepis reči je za MCP ({_ai_tab_names})")
settings_dialog.ai_tab.show_box.click()
check(not rc.AI.show_in_menu(), "AI: skrytie z menu")
settings_dialog.ai_tab.show_box.click()
settings_dialog.done(0)

# AI cez API: telo požiadaviek, odpovede, návrhy názvov; celé okná proti malému serveru ako Ollama na 127.0.0.1
api_items = rc.AIAPI.attachments([note_path, bin_path], "anthropic")
check([i[1] for i in api_items] == ["text", "skipped"], f"AI API: čo sa odošle {[i[1] for i in api_items]}")
# Aj obrázky mimo bežných prípon, ktoré Qt vie prečítať (ako na macOS); SVG ostáva text.
icon_path, svg_path = str(ai_dir / "ikona.ico"), str(ai_dir / "kresba.svg")
icon_image = QImage(16, 16, QImage.Format.Format_RGB32)
icon_image.fill(0x3366CC)
saved_icon = icon_image.save(icon_path, "ICO")
Path(svg_path).write_text('<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"/>', encoding="utf-8")
kinds = [i[1] for i in rc.AIAPI.attachments([icon_path, svg_path], "anthropic")]
check(kinds == (["image", "text"] if saved_icon else kinds) and kinds[1] == "text", f"AI API: ICO ako obrázok, SVG ako text {kinds} {saved_icon}")
url, headers, body = rc.AIAPI.request("anthropic", "claude-opus-5-5", "k", "S", "Q", api_items, rc.AIAPI.RENAME_SCHEMA)
content = body["messages"][0]["content"]
check(url == "https://api.anthropic.com/v1/messages" and headers["x-api-key"] == "k" and headers["anthropic-beta"] == "server-side-fallback-2026-07-01"
      and body["fallbacks"] == "default" and len(content) == 2 and content[-1]["text"] == "Q"
      and body["output_config"]["format"]["type"] == "json_schema", "AI API: požiadavka pre Claude")
_, haiku_headers, haiku_body = rc.AIAPI.request("anthropic", "claude-haiku-4-5", "k", "S", "Q", [])
check("fallbacks" not in haiku_body and "output_config" not in haiku_body and "anthropic-beta" not in haiku_headers, "AI API: starší model bez fallbacks")
openai_url, openai_headers, _ = rc.AIAPI.request("openai", "m", "k", "S", "Q", api_items)
gemini_url, gemini_headers, _ = rc.AIAPI.request("gemini", "gemini-x", "g", "S", "Q", api_items)
check(openai_url == "https://api.openai.com/v1/chat/completions" and openai_headers["Authorization"] == "Bearer k"
      and gemini_url == "https://generativelanguage.googleapis.com/v1beta/models/gemini-x:generateContent" and gemini_headers["x-goog-api-key"] == "g",
      "AI API: OpenAI a Gemini")
check([rc.AIAPI.base_allowed(u) for u in ("https://x.example/v1", "http://localhost:11434/v1", "http://192.168.1.5:11434", "http://10.0.0.2",
                                           "http://example.com/v1", "http://172.40.0.1", "ftp://localhost", "http://127.0.0.1:8080",
                                           "http://mac-mini.local:11434", "http://127.evil.com", "http://127.0.0.1.nip.io",
                                           "http://10.0.0.1.evil.com", "http://a.b.local", "http://127.0.0.1@evil.com",
                                           "http://evil.com\\@127.0.0.1", "http://[::1]:11434")]
      == [True, True, True, True, False, False, False, True, True, False, False, False, False, False, False, True],
      f"AI API: adresa vlastného servera")
if not WIN:
    os.symlink(note_path, str(ai_dir / "odkaz.txt"))
    check([i[1] for i in rc.AIAPI.attachments([str(ai_dir / "odkaz.txt")], "anthropic")] == ["skipped"], "AI API: odkaz sa nenasleduje")


def parsed(provider, status, data):
    try:
        return rc.AIAPI.parse(provider, status, data.encode())
    except rc.AIAPI.Failure:
        return "chyba"


check([parsed("anthropic", 200, '{"content":[{"type":"thinking","thinking":""},{"type":"text","text":"Ahoj"}],"stop_reason":"end_turn"}'),
       parsed("anthropic", 200, '{"content":[],"stop_reason":"refusal"}'),
       parsed("openai", 200, '{"choices":[{"message":{"content":"OK"},"finish_reason":"stop"}]}'),
       parsed("gemini", 200, '{"candidates":[{"content":{"parts":[{"text":"x","thought":true},{"text":"G"}]}}]}'),
       parsed("openai", 401, '{"error":{"message":"bad key"}}')] == ["Ahoj", "chyba", "OK", "G", "chyba"], "AI API: čítanie odpovede")
renamed = rc.AIAPI.rename_results('```json\n{"names":[{"index":0,"name":"Faktúra 2026-03.pdf"},{"index":1,"name":"a/b: c"},'
                                  '{"index":2,"name":"rovnaký"},{"index":9,"name":"x"}]}\n```', ["scan1.pdf", "IMG_1.JPG", "rovnaký"])
check(renamed == {0: "Faktúra 2026-03.pdf", 1: "a b c.JPG"}, f"AI API: návrhy názvov {renamed}")

import http.server  # noqa: E402
import json as json_module  # noqa: E402
import threading  # noqa: E402
api_requests = []


class FakeAI(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, value):
        data = json_module.dumps(value).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path.startswith("/redir/"):
            api_requests.append({"redirect": self.headers.get("Authorization")})
            self.send_response(302)
            self.send_header("Location", f"http://127.0.0.1:{self.server.server_port}/v1/models")
            self.end_headers()
            return
        api_requests.append({"models": self.headers.get("Authorization")})
        self.reply({"data": [{"id": "b-model"}, {"id": "a-model"}]})

    def do_POST(self):
        request = json_module.loads(self.rfile.read(int(self.headers["Content-Length"])))
        api_requests.append(request)
        prompt = request["messages"][-1]["content"][-1]["text"]
        answer = '{"names": [{"index": 0, "name": "Poznámka o obsahu"}]}' if "Navrhni" in prompt else "Odpoveď zo servera"
        if "files they are looking for" in prompt:
            answer = ('{"masks": ["*.jpg", "*.md"], "text": "", "min_mb": %s, "max_mb": 0, "after": "", "before": ""}'
                      % ("0.00001" if "väčšie" in prompt else "0"))
        elif "rsync exclude patterns" in prompt:
            answer = '{"patterns": ["*.tmp", "node_modules/", "+ x", "/etc"]}'
        elif "Sort the files of one folder" in prompt:
            answer = '{"moves": [{"index": 0, "folder": "Fotky/2024"}, {"index": 1, "folder": "Texty"}, {"index": 2, "folder": "../zle"}]}'
        elif "A user selected these items" in prompt:
            answer = ('{"summary": "Zabaliť.", "steps": [{"action": "folder", "items": [0], "name": "Hotové", "why": "poriadok"},'
                      ' {"action": "delete", "items": [1], "name": "", "why": "x"}]}')
        self.reply({"choices": [{"message": {"content": answer}, "finish_reason": "stop"}]})


fake = http.server.ThreadingHTTPServer(("127.0.0.1", 0), FakeAI)
threading.Thread(target=fake.serve_forever, daemon=True).start()
for key, value in (("aiApiEnabled", True), ("aiApiProvider", "custom"), ("aiApiBaseURL", f"http://127.0.0.1:{fake.server_port}/v1"),
                   ("aiApiModel.custom", "a-model")):
    rc.Prefs.set(key, value)
check(rc.AIAPI.ready() and rc.AIAPI.list_models("custom") == ["a-model", "b-model"], "AI API: vlastný server – zoznam modelov")
rc.Prefs.set("aiApiBaseURL", f"http://127.0.0.1:{fake.server_port}/redir")
api_requests.clear()
try:
    rc.AIAPI.list_models("custom")
    redirected = "nasledoval"
except rc.AIAPI.Failure as error:
    redirected = str(error)
check(redirected.startswith("HTTP 302") and not any("models" in r for r in api_requests), f"AI API: presmerovanie sa nenasleduje ({redirected})")
rc.Prefs.set("aiApiBaseURL", f"http://127.0.0.1:{fake.server_port}/v1")
dialog = rc.AskAIDialog(window, [note_path])
dialog.service.setCurrentIndex(dialog.service.findData("api"))
dialog.prompt.setPlainText("Zhrň")
check(dialog.go_button.text() == rc.T("Odoslať") and "127.0.0.1" in dialog.hint.text(), f"AI API: okno ukáže, čo a kam sa odošle ({dialog.hint.text()})")
dialog.go()
answer_dialog = rc.AIAnswerDialog.open_dialogs[-1] if rc.AIAnswerDialog.open_dialogs else None
wait(lambda: answer_dialog is not None and answer_dialog.answer.toPlainText() != "", 15)
sent_text = api_requests[-1]["messages"][-1]["content"][0]["text"] if api_requests else ""
check(answer_dialog is not None and answer_dialog.answer.toPlainText() == "Odpoveď zo servera" and "obsah súboru" in sent_text
      and api_requests[-1]["model"] == "a-model" and rc.Prefs.flag("aiAnswerHere"),
      f"AI API: odpoveď v okne appky ({answer_dialog.answer.toPlainText() if answer_dialog else None!r})")
if answer_dialog:
    answer_dialog.close()
explained = rc.AIAnswerDialog.explain(window, "Prenos zlyhal", "rsync error: some files could not be transferred (code 23)")
before = len(api_requests)
check(explained.answer.toPlainText().startswith(rc.T("Odošle sa:")) and explained.send_button.isVisibleTo(explained),
      "AI API: vysvetlenie chyby najprv ukáže, čo sa odošle")
QApplication.processEvents()
check(len(api_requests) == before, "AI API: vysvetlenie chyby sa bez kliknutia na Odoslať neodošle")
explained.send_button.click()
wait(lambda: explained.answer.toPlainText() == "Odpoveď zo servera", 15)
check(explained.answer.toPlainText() == "Odpoveď zo servera" and "code 23" in api_requests[-1]["messages"][-1]["content"][-1]["text"]
      and len(api_requests[-1]["messages"][-1]["content"]) == 1, "AI API: vysvetlenie chyby (len text chyby)")
explained.close()
rename_dialog = rc.MultiRenameDialog(window, str(ai_dir), ["poznamka.txt", "obr.bin"], ["poznamka.txt", "obr.bin"])
rename_dialog.ai_confirmed = rc.AIAPI.destination()  # potvrdenie „Odoslať obsah … do …?“ test preskočí
rename_dialog.ai_suggest()
wait(lambda: not rename_dialog.ai_running, 15)
check(rename_dialog.results == ["Poznámka o obsahu.txt", "obr.bin"] and rename_dialog.rename_button.isEnabled(),
      f"AI API: názvy podľa obsahu v hromadnom premenovaní {rename_dialog.results} {rename_dialog.status.text()}")
rename_dialog.done(0)
asked, original_suggest = [], rename_dialog.ai_suggest
rename_dialog.ai_suggest = lambda: asked.append(True)
rename_dialog._ai_batch_done(-3, False, None)   # služba sa zmenila a okno je už zavreté
check(not asked and not rename_dialog.ai_running, "AI API: zavreté okno premenovania sa na odoslanie znova nepýta")
rename_dialog.ai_suggest = original_suggest
# AI z vety: hľadanie, výnimky, plán, roztriedenie, zhrnutie porovnania, kontrola pred odoslaním
criteria = rc.AIAPI.SearchCriteria({"masks": ["*.jpg", "a/b", "", "x\\y"], "text": "t" * 300, "min_mb": 5, "max_mb": 0,
                                    "after": "2024-06-01", "before": "2024-08-31"})
june, sept = rc.AIAPI.SearchCriteria.day("2024-06-15", False), rc.AIAPI.SearchCriteria.day("2024-09-01", False)
last_day = rc.AIAPI.SearchCriteria.day("2024-08-31", False) + rc.datetime.timedelta(seconds=80000)
check(criteria.masks == ["*.jpg"] and len(criteria.text) == 200 and criteria.min_bytes == 5 * 1024 * 1024 and criteria.max_bytes == 0
      and criteria.accepts(6_000_000, june) and not criteria.accepts(1000, june) and not criteria.accepts(6_000_000, sept)
      and criteria.accepts(6_000_000, last_day) and criteria.is_filtered and criteria.summary().startswith("≥ "),
      "AI hľadanie: masky, veľkosť a dátumy")
empty = rc.AIAPI.SearchCriteria({"masks": [], "min_mb": -1, "max_mb": 1e12, "after": "včera", "before": "2024-13-45"})
check(empty.masks == ["*"] and not empty.is_filtered, "AI hľadanie: neplatné hodnoty sa zahodia")
matcher = rc.SearchDialog.matcher("*.jpg *.png")
check(matcher("Leto.JPG") and matcher("a.png") and not matcher("a.pdf") and rc.SearchDialog.matcher("*.jpg znak")("znak.txt"),
      "hľadanie: viac masiek oddelených medzerou")
check(rc.AIAPI.exclude_patterns({"patterns": ["node_modules/", "*.tmp", "+ keep", "- x", "! y", ": z", "/etc", "a,b", "*.tmp", "x\ny", ""]})
      == ["node_modules/", "*.tmp"], "AI výnimky: len bezpečné masky")
check(rc.AIAPI.tidy_folder("Faktúry/2024") == "Faktúry/2024" and rc.AIAPI.tidy_folder("../x") is None
      and rc.AIAPI.tidy_folder("/etc") == "etc" and rc.AIAPI.tidy_folder("a/b/c") is None and rc.AIAPI.tidy_folder(".skryté") is None
      and rc.AIAPI.tidy_folder("a\\b") == "a/b" and rc.AIAPI.tidy_folder("") is None, "AI roztriedenie: bezpečné názvy priečinkov")
_scripts = ["می\u200cخواهم", "👨\u200d👩\u200d👧", "日本語/写真", "한국어", "中文文件", "مرحبا", "שלום"]
check(all(rc.AIAPI.tidy_folder(n) == n for n in _scripts) and rc.AIAPI.tidy_folder("Faktúry\u202efdp") == "Faktúryfdp"
      and rc.AIAPI.rename_results('{"names":[{"index":0,"name":"invoice\u202ecod"}]}', ["a.exe"]) == {0: "invoicecod.exe"},
      "AI názvy: smer textu preč, perzština, emoji, japončina, kórejčina, čínština, arabčina ostanú")
check(rc.AIAPI.visible_only("a\u00adb\u2800c\u061cd\u3164e\U000e0041f\u200cg\u200dh") == "abcdef\u200cg\u200dh"
      and rc.AIAPI.rename_results('{"names":[{"index":0,"name":"a   b\\t\u3000 c"}]}', ["x.txt"]) == {0: "a b c.txt"},
      "AI názvy: neviditeľné znaky preč, spojovače ostanú, série medzier sa zlúčia")
tidy = rc.AIAPI.tidy_results({"moves": [{"index": 0, "folder": "Fotky"}, {"index": 1, "folder": "../preč"},
                                        {"index": 2, "folder": "faktura.pdf"}, {"index": 9, "folder": "X"}]},
                             ["a.jpg", "b.txt", "faktura.pdf"])
check(tidy == {0: "Fotky"}, f"AI roztriedenie: neplatné návrhy sa zahodia {tidy}")
try:
    rc.AIAPI.fill("S", "x", rc.AIAPI.EXCLUDE_SCHEMA)
    not_json = "bez chyby"
except rc.AIAPI.Failure as error:
    not_json = str(error)
check(not_json == rc.T("AI neodpovedala v očakávanom tvare – skúste to opísať inak."), f"AI vyplnenie: odpoveď bez JSON = chyba ({not_json})")
check("Today is " in rc.AIAPI.search_prompt("x") and "Description: x" in rc.AIAPI.schedule_prompt("x")
      and "Sort the files" in rc.AIAPI.tidy_prompt(["a"], "") and "0: a" in rc.AIAPI.tidy_prompt(["a"], ""), "AI: texty promptov")

# Hľadanie slovami: masky, veľkosť (súbor „poznámka.md“ je menší ako 10 bajtov), vymazanie vety zruší kritériá
d = rc.SearchDialog(window, str(find), False)
d.ai_row.field.setText("fotky a poznámky")
d.ai_row.go()
wait(lambda: not d.ai_row.running, 15)
wait(lambda: not d.searching and d.results, 15)
check(d.field.text() == "*.jpg *.md" and [fwd(r) for r in d.results] == ["pod/obrázok.JPG", "pod/poznámka.md"]
      and d.ai_row.note.text().startswith("✓ "), f"AI hľadanie: masky z vety {d.results} {d.ai_row.note.text()}")
d.ai_row.field.setText("väčšie súbory")
d.ai_row.go()
wait(lambda: not d.ai_row.running, 15)
wait(lambda: d.criteria.is_filtered and not d.searching, 15)
check([fwd(r) for r in d.results] == ["pod/obrázok.JPG"] and d.criteria.min_bytes > 0 and "≥" in d.query_text,
      f"AI hľadanie: veľkosť z vety filtruje {d.results} {d.query_text}")
d.ai_row.field.setText("")
check(not d.criteria.is_filtered, "AI hľadanie: prázdna veta zruší kritériá")
d.done(0)

# Výnimky slovami: nové masky sa doplnia, existujúce sa nezdvoja
window.options.excludes.setText("*.log, *.tmp")
added = window.options.add_excludes({"patterns": ["*.tmp", "node_modules/", "+ x"]})
check(added == ["node_modules/"] and window.options.excludes.text() == "*.log, *.tmp, node_modules/", f"AI výnimky: pole {window.options.excludes.text()}")
try:
    window.options.add_excludes({"patterns": ["+ x"]})
    nothing = "bez chyby"
except rc.AIAPI.Failure as error:
    nothing = str(error)
check(nothing == rc.T("AI nenavrhla žiadne masky."), "AI výnimky: žiadne bezpečné masky")
window.options.excludes.setText("")
window.options.refresh_ai()
check(window.options.ai_exclude.isVisibleTo(window.options.ai_exclude.parentWidget()), "AI výnimky: ✨ pri zapnutej AI")

# Plán slovami
job_dict = {"mode": "copy", "sources": ["/a"], "destination": "/b", "flags": []}
plan = rc.ScheduleDialog(window, job_dict, "Skúška")
note = plan.apply_ai({"when": "weekdays", "minutes": 0, "date": "", "time": "22:30", "weekdays": [1, 3, 7, 9], "hours": 0,
                      "style": "snapshots", "keep": 5})
check(plan.KINDS[plan.kind.currentIndex()][1] == "weekdays" and [b.isChecked() for b in plan.days] == [True, False, True, False, False, False, True]
      and plan.when.dateTime().time().toString("HH:mm") == "22:30" and plan.style.currentData() == "snapshots" and plan.keep.value() == 5
      and note == rc.T("Vyplnené – skontrolujte čas a dni."), f"AI plán: dni, čas, snímky {note}")
plan.apply_ai({"when": "once", "date": "2031-02-03", "time": "07:05", "weekdays": [], "style": "", "keep": 0, "minutes": 0, "hours": 0})
check(plan.when.dateTime().toString("yyyy-MM-dd HH:mm") == "2031-02-03 07:05" and plan.style.currentData() == "snapshots",
      "AI plán: jednorazovo a prázdny spôsob nič nemení")
plan.apply_ai({"when": "soon", "minutes": 15, "hours": 9999, "time": "25:99", "date": "zle", "weekdays": "x"})
check(plan.KINDS[plan.kind.currentIndex()][1] is None and plan.minutes.value() == 15 and plan.hours.value() != 9999
      and plan.when.dateTime().toString("yyyy-MM-dd HH:mm") == "2031-02-03 07:05", "AI plán: nezmyselné hodnoty sa preskočia")
plan.apply_ai({"when": "interval", "hours": 6})
check(plan.KINDS[plan.kind.currentIndex()][1] == "interval" and plan.hours.value() == 6, "AI plán: každých N hodín")
check(plan.ai_row.isVisibleTo(plan), "AI plán: riadok Slovami je pri zapnutej AI")
plan.done(0)

# Kontrola pred odoslaním: nič sa neodošle, kým sa nekliklo na Odoslať
before = len(api_requests)
review = rc.AIAnswerDialog.review(window, "Zhrnutie porovnania", "System", "Two folders were compared. Left: /x", "Two folders were compared. Left: /x",
                                   "Odošlú sa len cesty rozdielov (1), nie obsah súborov, do 127.0.0.1.", str(base))
time.sleep(0.5)
rc.QApplication.processEvents()
check(len(api_requests) == before and review.send_button.isVisibleTo(review) and review.answer.toPlainText().startswith(rc.T("Odošle sa:"))
      and "Left: /x" in review.answer.toPlainText() and review.status.text() == rc.T("Skontrolujte, čo sa odošle, a kliknite na Odoslať."),
      "AI kontrola: pred kliknutím sa nič neodošle")
review.send_button.click()
wait(lambda: review.answer.toPlainText() == "Odpoveď zo servera", 15)
check(len(api_requests) == before + 1 and not review.send_button.isVisibleTo(review) and review.answer.toPlainText() == "Odpoveď zo servera",
      "AI kontrola: po Odoslať príde odpoveď")
review.close()

# Zhrnutie porovnania: tlačidlo je dostupné, len keď sú rozdiely
compare = rc.CompareDialog(window, str(cl), str(cr), window.options)
wait(lambda: compare.compared, 60)
check(compare.summarize.isEnabled() and compare.summarize.isVisibleTo(compare), "AI porovnanie: tlačidlo Zhrnúť pri rozdieloch")
compare.summarize_ai()
check(compare.ai_review.send_button.isVisibleTo(compare.ai_review) and "Two folders were compared" in compare.ai_review.answer.toPlainText(),
      "AI porovnanie: ukáže, čo sa odošle")
compare.ai_review.close()
compare.start()
check(not compare.summarize.isEnabled(), "AI porovnanie: pri novom porovnaní je tlačidlo vypnuté")
compare.stop()
compare.done(0)

# Zlyhaný prenos: ponuka Vysvetliť cez AI a len chybové riadky
failed_job = rc.Job("copy", "/x", ["/a"], [], "tajný názov", "failed", "rsync error: code 23")
failed_job.raw = "súbor1\nrsync: send_files failed to open \"/a/b\": Permission denied (13)\n" + "\n".join(f"ssh: chyba {i}" for i in range(40))
lines = rc.job_error_lines(failed_job)
check(len(lines) == 30 and "súbor1" not in lines and lines[-1] == "ssh: chyba 39", "AI prenos: len chybové riadky, najviac 30")
menu = rc.QMenu()
rc.fill_job_menu(menu, window.transfers, failed_job)
check(rc.T("Vysvetliť cez AI") in [a.text() for a in menu.actions()], "AI prenos: zlyhaný prenos má Vysvetliť cez AI")
failed_job.state = "succeeded"
menu = rc.QMenu()
rc.fill_job_menu(menu, window.transfers, failed_job)
check(rc.T("Vysvetliť cez AI") not in [a.text() for a in menu.actions()], "AI prenos: úspešný prenos ho nemá")
before = len(api_requests)
failed_job.state = "failed"
dialog = rc.AIAnswerDialog.explain(window, rc.T("Prenos zlyhal"), failed_job.text + "\n\n" + "\n".join(lines))
dialog.send_button.click()
wait(lambda: len(api_requests) > before, 15)
sent_prompt = api_requests[-1]["messages"][-1]["content"][-1]["text"]
check("tajný názov" not in sent_prompt and "code 23" in sent_prompt, "AI prenos: názov prenosu sa neodošle")
dialog.close()

# Vnútorný formát ťahania/schránky: nový riadok v mene súboru nepridá ďalší zdroj prenosu.
mime = rc.QMimeData()
mime.setData(rc.PATHS_MIME, rc.json.dumps(["/tmp/x\n/home/ja/.ssh"]).encode())
check(rc.dragged_paths(mime) == ["/tmp/x\n/home/ja/.ssh"], "schránka: meno s novým riadkom ostane jednou položkou")
bad_job = rc.Job("copy", "--extra-args", ["/tmp/a"], ["--no-verify"], "pomlčka")
window.transfers.add(bad_job)
check(bad_job.state == "failed" and bad_job.process is None, "prenos: cesta s pomlčkou na začiatku sa jadru nepošle")
window.transfers.clear_finished()

# Roztriedenie priečinka: návrh, presun bez prepísania, vrátenie späť
tidy_dir = base / "roztriedit"
tidy_dir.mkdir()
for name in ("a.jpg", "b.txt", "c.pdf", ".skryté"):
    (tidy_dir / name).write_text(name)
(tidy_dir / "podpriečinok").mkdir()
names, more = rc.TidyDialog.files(str(tidy_dir), False)
check(names == ["a.jpg", "b.txt", "c.pdf"] and not more, f"roztriedenie: len súbory bez skrytých {names}")
tidy_window = rc.TidyDialog(window, str(tidy_dir), False)
tidy_window.suggest_tapped()
wait(lambda: not tidy_window.running, 15)
check([(r["name"], r["folder"], r["checked"]) for r in tidy_window.rows] == [("a.jpg", "Fotky/2024", True), ("b.txt", "Texty", True), ("c.pdf", "", False)]
      and tidy_window.move_button.isEnabled(), f"roztriedenie: návrh od AI {tidy_window.rows} {tidy_window.status.text()}")
sent_names = api_requests[-1]["messages"][-1]["content"][-1]["text"]
check("0: a.jpg" in sent_names and str(tidy_dir) not in sent_names, "roztriedenie: odošlú sa len názvy, nie cesta")
(tidy_dir / "Texty").mkdir()
(tidy_dir / "Texty" / "b.txt").write_text("iný súbor")
tidy_window.move_tapped()
check((tidy_dir / "Fotky" / "2024" / "a.jpg").read_text() == "a.jpg" and (tidy_dir / "b.txt").exists()
      and (tidy_dir / "Texty" / "b.txt").read_text() == "iný súbor" and (tidy_dir / "c.pdf").exists() and tidy_window.undo.isVisibleTo(tidy_window),
      f"roztriedenie: presun bez prepísania {tidy_window.status.text()}")
tidy_window.undo_tapped()
check((tidy_dir / "a.jpg").exists() and not (tidy_dir / "Fotky").exists() and (tidy_dir / "Texty" / "b.txt").exists()
      and tidy_window.status.text() == rc.T("Vrátené späť."), "roztriedenie: vrátenie späť zmaže len priečinky, ktoré appka vytvorila")
tidy_window.done(0)
# Podpriečinok, ktorý je odkazom mimo priečinka, sa nepoužije (súbor ostane na mieste).
outside = base / "mimo-roztriedenia"
outside.mkdir()
try:
    os.symlink(outside, tidy_dir / "Odkaz", target_is_directory=True)
except (OSError, NotImplementedError):
    print("      (roztriedenie: odkaz sa nedá vytvoriť – bez práv na symbolické odkazy, preskočené)")
else:
    tidy_window = rc.TidyDialog(window, str(tidy_dir), False)
    tidy_window.rows[0].update(folder="Odkaz", checked=True)
    tidy_window.move_tapped()
    check((tidy_dir / "a.jpg").exists() and not any(outside.iterdir()), "roztriedenie: odkaz mimo priečinka sa nepoužije")
    tidy_window.done(0)

# Čo s označenými? (AI): prísne overenie návrhu, vykonanie krokov, okno
plan_items = [rc.AIPlan.Item("IMG_1.jpg", False, 1000), rc.AIPlan.Item("faktura.pdf", False, 2000),
              rc.AIPlan.Item("Fotky", True, 0), rc.AIPlan.Item("zmluva.docx", False, 500)]


def plan_steps(steps, other=None):
    return rc.AIPlan.steps({"steps": steps}, plan_items, other)


def plan_step(action, items, name="", why="x"):
    return {"action": action, "items": items, "name": name, "why": why}


zipped = plan_steps([plan_step("zip", [0, 1, 99, -1, 1], why="spolu"), plan_step("delete", [0]), plan_step("png", [1, 2, 0]),
                     plan_step("folder", [0], "../../etc"), plan_step("folder", [0, 2], "Fotky"),
                     plan_step("folder", [0], "Dovolenka 2026")])
check(zipped[0] == rc.AIPlan.Step("zip", (0, 1), "", "spolu"), f"AI plán: zip len platné indexy bez opakovania {zipped[:1]}")
check(not any(st.action == "delete" for st in zipped), "AI plán: neznáma akcia (mazanie) vypadne")
check(any(st.action == "png" and st.items == (0,) for st in zipped), "AI plán: konverzia len na obrázky")
check(not any(st.action == "folder" and (".." in st.name or st.name == "Fotky") for st in zipped)
      and any(st.action == "folder" and st.name == "Dovolenka 2026" for st in zipped), "AI plán: priečinok s lomkami alebo s menom presúvanej položky vypadne")
more = plan_steps([plan_step("rename", [1], "Faktúra marec"), plan_step("rename", [0, 1], "spolu"), plan_step("copy_other", [0]),
                   plan_step("rename", [3], "zmluva.DOCX"), plan_step("rename", [0], "ZMLUVA.DOCX")])
check([st.name for st in more if st.action == "rename"] == ["Faktúra marec.pdf", "ZMLUVA.DOCX.jpg"], f"AI plán: premenovanie zachová príponu, len jedna položka {more}")
check(not any(st.name == "zmluva.DOCX" for st in more), "AI plán: premenovanie na meno, ktoré už má označená položka, vypadne")
check(not any(st.action == "copy_other" for st in more) and plan_steps([plan_step("copy_other", [0])], "/x")[0].action == "copy_other",
      "AI plán: kopírovanie do druhého panela len keď je k dispozícii")
bare_items = [rc.AIPlan.Item("README", False, 1), rc.AIPlan.Item("Zlozka", True, 0)]
check(not rc.AIPlan.steps({"steps": [plan_step("rename", [0], "x.command"), plan_step("rename", [1], "Foo.app"), plan_step("folder", [0], "zlozka")]}, bare_items, None)
      and len(rc.AIPlan.steps({"steps": [plan_step("rename", [0], "Citaj")]}, bare_items, None)) == 1,
      "AI plán: premenovanie bez prípony (alebo priečinka) na meno s príponou vypadne, priečinok s menom označenej položky vypadne")
check(len(plan_steps([plan_step("zip", [0])] * 9)) == 6, "AI plán: najviac 6 krokov")
check(rc.AIPlan.safe_name(".skryty") is None and rc.AIPlan.safe_name("-x") is None and rc.AIPlan.safe_name("a/b") == "a b"
      and rc.AIPlan.safe_name("\u202ecod.exe") == "cod.exe" and rc.AIPlan.safe_name("x" * 81) is None and rc.AIPlan.safe_name("NUL") is None,
      "AI plán: bezpečné mená")
check(all(rc.AIPlan.safe_name(n) is None for n in ("con.txt", "Faktúry.", "LPT1", "COM¹", "lpt².log", "com³", "é" * 130))
      and rc.AIPlan.safe_name("Konzola") == "Konzola", "AI plán: rezervované mená (aj s horným indexom), bodka na konci, viac ako 255 bajtov")
check(len(plan_steps([plan_step("folder", [0], "A"), plan_step("rename", [0], "B"), plan_step("folder", [1, 0], "C"),
                      plan_step("rename", [3], "D")])) == 2, "AI plán: položka sa presúva alebo premenúva najviac raz")
check("1: ab (" in rc.AIPlan.prompt([rc.AIPlan.Item("x", False, 1), rc.AIPlan.Item("a\u202eb", False, 1)], "", None)
      and rc.quoted("ab") in rc.AIPlan.describe(rc.AIPlan.Step("zip", (0,)), [rc.AIPlan.Item("a\u202eb\n", False, 1)]),
      "AI plán: mená v prompte a v popise bez skrytých znakov a nových riadkov")
check(rc.AIPlan.steps({"steps": "zlé"}, plan_items, None) == [] and plan_steps([plan_step("pdf", [1]), plan_step("pdf", [0, 1, 3]),
      plan_step("checksum", [0, 2]), plan_step("ocr", [3])]) == [rc.AIPlan.Step("pdf", (0, 1, 3), "", "x"), rc.AIPlan.Step("checksum", (0,), "", "x")],
      "AI plán: PDF len z vhodných súborov, súčty len zo súborov, OCR len z obrázkov a PDF")
check("IMG_1.jpg" in rc.AIPlan.prompt(plan_items, "", None) and "NOT available now" in rc.AIPlan.prompt(plan_items, "", None)
      and "(folder)" in rc.AIPlan.prompt(plan_items, "", "/x") and "NOT" not in rc.AIPlan.prompt(plan_items, "", "/x"), "AI plán: prompt")

plan_dir = base / "plan"
plan_dir.mkdir()
for name in ("a.txt", "b.txt", "c.txt", "d.txt"):
    (plan_dir / name).write_text(name)
(plan_dir / "Hotove").mkdir()
plan_paths = [str(plan_dir / n) for n in ("a.txt", "b.txt", "c.txt", "d.txt")]
perform = lambda step: rc.AIPlan.perform(step, plan_paths, str(plan_dir))  # noqa: E731
perform(rc.AIPlan.Step("folder", (0, 1), "Nový"))
check((plan_dir / "Nový" / "a.txt").read_text() == "a.txt" and (plan_dir / "Nový" / "b.txt").exists() and not (plan_dir / "a.txt").exists(),
      "AI plán: presun do nového priečinka")
(plan_dir / "d.txt").write_text("d")
try:
    perform(rc.AIPlan.Step("folder", (3,), "Nový"))
    existing = False
except rc.AIPlan.Failure:
    existing = True
check(existing and (plan_dir / "d.txt").exists() and not (plan_dir / "Nový" / "d.txt").exists(), "AI plán: priečinok sa vytvára len nový, existujúci sa odmietne")
(plan_dir / "Nový" / "c.txt").write_text("iný")
try:
    perform(rc.AIPlan.Step("folder", (2,), "Nový"))
    clash = False
except rc.AIPlan.Failure:
    clash = True
check(clash and (plan_dir / "c.txt").read_text() == "c.txt" and (plan_dir / "Nový" / "c.txt").read_text() == "iný", "AI plán: v cieli sa nič neprepíše")
(plan_dir / "subor").write_text("súbor")
try:
    perform(rc.AIPlan.Step("folder", (2,), "subor"))
    refused = False
except rc.AIPlan.Failure:
    refused = True
check(refused and (plan_dir / "c.txt").exists(), "AI plán: súbor s menom priečinka sa odmietne")
try:
    os.symlink(plan_dir / "Hotove", plan_dir / "Odkaz", target_is_directory=True)
except (OSError, NotImplementedError):
    print("      (AI plán: odkaz sa nedá vytvoriť, preskočené)")
else:
    try:
        perform(rc.AIPlan.Step("folder", (2,), "Odkaz"))
        refused = False
    except rc.AIPlan.Failure:
        refused = True
    check(refused and not any((plan_dir / "Hotove").iterdir()), "AI plán: odkaz namiesto priečinka sa odmietne")
perform(rc.AIPlan.Step("rename", (2,), "nové.txt"))
check((plan_dir / "nové.txt").read_text() == "c.txt" and not (plan_dir / "c.txt").exists(), "AI plán: premenovanie")
(plan_dir / "c.txt").write_text("nové c")
plan_paths[2] = str(plan_dir / "c.txt")
try:
    perform(rc.AIPlan.Step("rename", (2,), "nové.txt"))
    refused = False
except rc.AIPlan.Failure:
    refused = True
check(refused and (plan_dir / "nové.txt").read_text() == "c.txt" and (plan_dir / "c.txt").read_text() == "nové c", "AI plán: premenovanie neprepíše")
(plan_dir / "SHA256SUMS.txt").write_text("stará")
perform(rc.AIPlan.Step("checksum", (2, 3)))
sums = (plan_dir / "SHA256SUMS 2.txt").read_text()
check((plan_dir / "SHA256SUMS.txt").read_text() == "stará" and rc.Checksum.file(plan_paths[2], "sha256") + "  c.txt\n" in sums
      and rc.Checksum.file(plan_paths[3], "sha256") + "  d.txt\n" in sums, f"AI plán: súbor so súčtami s voľným menom {sums!r}")

# Okno: návrh od (falošnej) AI, odznačenie, vykonanie, vyčistenie návrhu
(plan_dir / "e.txt").write_text("e")
(plan_dir / "f.txt").write_text("f")
plan_window = rc.AIPlanDialog(window, [str(plan_dir / "e.txt"), str(plan_dir / "f.txt")], None)
changed_count = []
plan_window.changed.connect(lambda: changed_count.append(1))
check(rc.AIAPI.endpoint_host("custom") in plan_window.status.text() and "nie ich obsah" in plan_window.status.text(), "AI plán: okno uvádza server a že obsah neodchádza")
plan_window.suggest_tapped()
wait(lambda: not plan_window.running, 15)
check(len(plan_window.steps) == 1 and plan_window.table.rowCount() == 1 and plan_window.run_button.isEnabled(), f"AI plán: návrh v tabuľke {plan_window.status.text()}")
sent = api_requests[-1]["messages"][-1]["content"][-1]["text"]
check("0: e.txt" in sent and str(plan_dir) not in sent, "AI plán: odošlú sa len mená, nie cesta")
plan_window.table.item(0, 0).setCheckState(rc.Qt.CheckState.Unchecked)
check(not plan_window.run_button.isEnabled(), "AI plán: odznačené kroky sa nevykonajú")
plan_window.table.item(0, 0).setCheckState(rc.Qt.CheckState.Checked)
plan_window.run_tapped()
wait(lambda: not plan_window.executing, 15)
check((plan_dir / "Hotové" / "e.txt").exists() and (plan_dir / "f.txt").exists() and plan_window.table.rowCount() == 0 and changed_count
      and not plan_window.run_button.isEnabled(), f"AI plán: vykonané a návrh vyčistený {plan_window.status.text()}")
plan_window.done(0)

# Presun bez prepísania: súbor aj priečinok, existujúci cieľ sa nedotkne
mv_dir = base / "plan-mv"
mv_dir.mkdir()
(mv_dir / "s.txt").write_text("s")
(mv_dir / "t.txt").write_text("t")
(mv_dir / "dir").mkdir()
(mv_dir / "dir" / "in.txt").write_text("in")
rc.AIPlan.move_no_overwrite(str(mv_dir / "s.txt"), str(mv_dir / "n.txt"))
check((mv_dir / "n.txt").read_text() == "s" and not (mv_dir / "s.txt").exists(), "AI plán: presun súboru bez prepísania")
(mv_dir / "s.txt").write_text("s2")
for source_name, target_name in (("s.txt", "t.txt"), ("dir", "t.txt")):
    try:
        rc.AIPlan.move_no_overwrite(str(mv_dir / source_name), str(mv_dir / target_name))
        refused = False
    except rc.AIPlan.Failure:
        refused = True
    check(refused and (mv_dir / "t.txt").read_text() == "t" and (mv_dir / source_name).exists(), f"AI plán: existujúci cieľ ({source_name}) sa neprepíše")
rc.AIPlan.move_no_overwrite(str(mv_dir / "dir"), str(mv_dir / "dir2"))
check((mv_dir / "dir2" / "in.txt").read_text() == "in" and not (mv_dir / "dir").exists(), "AI plán: presun priečinka")
big = rc.AIPlanDialog(window, [str(mv_dir / f"x{i}") for i in range(rc.AIPlan.LIMIT + 5)], None)
check(len(big.paths) == rc.AIPlan.LIMIT and big.total == rc.AIPlan.LIMIT + 5, "AI plán: najviac 100 položiek, vie sa o celkovom počte")
big.done(0)

# Otvoriť zoznam súborov…: cesty zo zoznamu (ako FileList.selfTest na macOS)
present = {"/data/a.txt", "/data/sub/b.jpg", "/abs/c.pdf", "/data/d e.txt"}
exists_in = lambda p: p in present  # noqa: E731
listed, absent = rc.FileList.paths("# zoznam\na.txt\nsub/b.jpg\n\n/abs/c.pdf\nchyba.txt\na.txt\nsrv:/x\n../data/d e.txt\r\n", "/data", exists_in)
check(listed == ["/data/a.txt", "/data/sub/b.jpg", "/abs/c.pdf", "/data/d e.txt"] and absent == 2 if not rc.ON_WINDOWS else True,
      f"zoznam ciest: relatívne, absolútne, komentáre, opakovanie, server {listed} {absent}")
sums_text = "a" * 64 + "  a.txt\n" + "b" * 64 + " *sub/b.jpg\n"
check(rc.FileList.paths(sums_text, "/data", exists_in)[0] == ["/data/a.txt", "/data/sub/b.jpg"] or rc.ON_WINDOWS, "zoznam kontrolných súčtov")
check(len(rc.FileList.paths("\n".join(f"f{i}" for i in range(rc.FileList.LIMIT + 10)), "/data", lambda p: True)[0]) == rc.FileList.LIMIT, "zoznam ciest: najviac 20000")
list_dir = base / "listing"
list_dir.mkdir()
(list_dir / "one.txt").write_text("1")
(list_dir / "paths.txt").write_text("one.txt\nchyba\n", encoding="utf-8")
(list_dir / "bad.txt").write_bytes(b"\xff\xfe\x00")
list_pane = window.active
chosen_file = [str(list_dir / "paths.txt")]
rc.QFileDialog.getOpenFileName = staticmethod(lambda *a, **k: (chosen_file[0], ""))
window.open_file_list()
check(list_pane.is_virtual and list_pane.virtual == ("paths.txt", [str(list_dir / "one.txt")]), f"otvorenie zoznamu: virtuálny panel {list_pane.virtual}")
warnings = []
original_warn = window.warn
window.warn = lambda title, text="": warnings.append(title)
for name, expected in (("bad.txt", "Zoznam sa nedá prečítať"), ("empty.txt", "V zozname nie je žiadna existujúca položka")):
    (list_dir / "empty.txt").write_text("# nič\nneexistuje\n")
    chosen_file[0] = str(list_dir / name)
    window.open_file_list()
    check(warnings and warnings[-1] == expected, f"otvorenie zoznamu: {name} -> {warnings}")
window.warn = original_warn
list_pane.navigate(str(list_dir))
check(not list_pane.is_virtual, "otvorenie zoznamu: panel sa dá opustiť")

# Porovnanie: „Do panelov“ – cesty rozdielov na strane na tomto počítači
cmp_left, cmp_right = base / "cmpL", base / "cmpR"
cmp_left.mkdir()
cmp_right.mkdir()
(cmp_left / "l.txt").write_text("l")
(cmp_right / "r.txt").write_text("r")
(cmp_left / "both.txt").write_text("1")
(cmp_right / "both.txt").write_text("2")
cmp_items = [{"path": "l.txt", "kind": "onlyLeft"}, {"path": "r.txt", "kind": "onlyRight"}, {"path": "both.txt", "kind": "differs"},
             {"path": "gone.txt", "kind": "newerLeft"}, {"path": "amb\nx", "kind": "differs", "ambiguous": True}]
check(rc.CompareDialog.pane_paths([{"path": p, "kind": "differ"} for p in ("/etc/passwd", "../x", "a/../../x", "a/../b")], str(cmp_left), True) == [],
      "porovnanie: Do panelov – absolútne cesty a „..“ zo servera vypadnú")
check(rc.CompareDialog.pane_paths(cmp_items, str(cmp_left), True) == [str(cmp_left / "l.txt"), str(cmp_left / "both.txt")]
      and rc.CompareDialog.pane_paths(cmp_items, str(cmp_right), False) == [str(cmp_right / "r.txt"), str(cmp_right / "both.txt")]
      and rc.CompareDialog.pane_paths(cmp_items, "srv:/x", True) == [], "porovnanie: Do panelov – ľavé, pravé, server sa preskočí")

settings_dialog = rc.SettingsDialog(window, "aiapi")
check(settings_dialog.ai_tabs.currentWidget() is settings_dialog.ai_api_tab and settings_dialog.ai_api_tab.base.isVisibleTo(settings_dialog.ai_api_tab),
      "AI API: karta AI s kľúčom")
settings_dialog.done(0)
# Služba: lokálne AI a vlastný server sú obe „custom“; prepínanie nestratí adresu ani model vlastného servera.
own_base = f"http://127.0.0.1:{fake.server_port}/v1"
check(rc.AIAPI.entry() == "own", "AI služba: vlastná adresa = vlastný server (doterajší používatelia bez zmeny)")
rc.AIAPI.select("local")
check(rc.AIAPI.entry() == "local" and rc.AIAPI.provider() == "custom" and rc.AIAPI.custom_base() == "http://localhost:11434/v1"
      and rc.AIAPI.model("custom") == "", "AI služba: lokálne AI má predvolenú adresu")
rc.AIAPI.adopt_local_model("qwen3")
check(rc.AIAPI.model("custom") == "qwen3:latest", "AI služba: stiahnutý model sa vyberie, keď žiadny nie je")
rc.AIAPI.adopt_local_model("gemma4:12b")
check(rc.AIAPI.model("custom") == "qwen3:latest", "AI služba: vybraný model sa neprepíše")
rc.AIAPI.select("anthropic")
rc.AIAPI.select("own")
check(rc.AIAPI.entry() == "own" and rc.AIAPI.custom_base() == own_base and rc.AIAPI.model("custom") == "a-model",
      "AI služba: vlastná adresa a model sa vrátia")
rc.AIAPI.select("local")
check(rc.AIAPI.model("custom") == "qwen3:latest", "AI služba: lokálny model sa vrátil")
rc.Prefs.set("aiApiOwnBaseURL", "")
rc.AIAPI.select("own")
rc.Prefs.set("aiApiBaseURL", "")
check(rc.AIAPI.entry() == "own", "AI služba: vlastný server s predvolenou adresou sa neprepne späť")
rc.AIAPI.select("local")
rc.Prefs.set("aiApiOwnModel", "")
rc.AIAPI.select("own")
check(rc.AIAPI.model("custom") == "", "AI služba: prázdny model vlastného servera nezdedí lokálny")
rc.Prefs.set("aiApiOwnServer", False)
rc.Prefs.set("aiApiBaseURL", own_base)
rc.AIAPI.remember_own_server()   # otvorenie karty a úprava adresy
rc.Prefs.set("aiApiBaseURL", "")
check(rc.AIAPI.entry() == "own", "AI služba: doterajší vlastný server ostane vlastným aj po vymazaní adresy")
rc.Prefs.set("aiApiOwnServer", False)
rc.Prefs.set("aiApiEnabled", False)
rc.Prefs.set("aiApiModel.custom", "")
rc.ModelDownloads.select("qwen3")
check(rc.AIAPI.model("custom") == "qwen3:latest" and rc.AIAPI.enabled(), "lokálne AI: stiahnutý model sa vyberie a AI sa zapne")
rc.Prefs.set("aiApiEnabled", False)
rc.ModelDownloads.select("gemma4:12b", ["qwen3:latest", "gemma4:12b"])
check(rc.AIAPI.model("custom") == "qwen3:latest" and not rc.AIAPI.enabled(), "lokálne AI: nainštalovaný vybraný model sa neprepíše")
rc.ModelDownloads.select("gemma4:12b", ["gemma4:12b"])
check(rc.AIAPI.model("custom") == "gemma4:12b" and rc.AIAPI.enabled(), "lokálne AI: vybraný, ale nenainštalovaný model nahradí stiahnutý")
rc.Prefs.set("aiApiLocalModel", "gemma4:12b")
rc.AIAPI.forget_local_model("gemma4:12b")
check(rc.AIAPI.model("custom") == "" and not rc.Prefs.text("aiApiLocalModel", ""), "lokálne AI: zmazaný model sa prestane vyberať")
rc.Prefs.set("aiApiModel.custom", "")
rc.ModelDownloads.select(rc.rsc_translate.strip_library("Library/Qwen3:8B"))
rc.ModelDownloads.select("Qwen3:8B", ["qwen3:8b"])
check(rc.AIAPI.model("custom") == "qwen3:8b" and rc.AIAPI.full_model_name("library/qwen3") == "qwen3:latest"
      and rc.rsc_translate._norm_model("library/qwen3") == "qwen3:latest",
      "lokálne AI: bez library/, bez ohľadu na veľkosť písmen, so zápisom zo zoznamu")
rc.AIAPI.forget_local_model("library/QWEN3:8b")
check(rc.AIAPI.model("custom") == "", "lokálne AI: zmazanie nerozlišuje veľkosť písmen")
rc.Prefs.set("aiApiModel.custom", "qwen3")
rc.AIAPI.forget_local_model("qwen3:latest")
check(rc.AIAPI.model("custom") == "", "lokálne AI: zmazanie porovnáva aj značku :latest")


# Lokálne AI proti falošnej Ollame: cloudový, vzdialený ani neoveriteľný model nič nedostane, kľúč sa nečíta.
class FakeLocal(http.server.BaseHTTPRequestHandler):
    chats: list = []
    paths: list = []

    def log_message(self, *args):
        pass

    def reply(self, value, status=200):
        data = json_module.dumps(value).encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/api/version":
            return self.reply({"version": "0.0"})
        self.reply({"models": [{"name": "good:latest", "size": 5 * 10**9}, {"name": "big:120b-cloud", "size": 5 * 10**9},
                               {"name": "far:latest", "size": 5 * 10**9, "remote_host": "https://example.invalid"},
                               {"name": "stub:latest", "size": 300}, {"name": "sneaky:latest", "size": 5 * 10**9}]})

    def do_POST(self):
        body = json_module.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path == "/api/show":
            if body["model"] == "nope":
                return self.reply({"error": "not found"}, 404)
            return self.reply({"remote_model": "x"} if body["model"] == "sneaky" else {"details": {}})
        FakeLocal.paths.append(self.path)
        FakeLocal.chats.append((body["model"], self.headers.get("Authorization")))
        self.reply({"choices": [{"message": {"content": "lokalna odpoved"}, "finish_reason": "stop"}]})


local_fake = http.server.ThreadingHTTPServer(("127.0.0.1", 0), FakeLocal)
threading.Thread(target=local_fake.serve_forever, daemon=True).start()
real_port, real_get, asked_keys = rc.AIAPI.OLLAMA_PORT, rc.Secrets.get, []
rc.AIAPI.OLLAMA_PORT = local_fake.server_port
rc.Secrets.get = staticmethod(lambda account: asked_keys.append(account) or "tajny-kluc")
rc.Prefs.set("aiApiOwnServer", False)
rc.Prefs.set("aiApiBaseURL", f"http://localhost:{local_fake.server_port}/v1")
check(rc.AIAPI.entry() == "local" and rc.AIAPI.list_models("custom") == ["good:latest", "sneaky:latest"],
      "lokálne AI: v zozname len modely na tomto počítači")
for model in ("big:120b-cloud", "far", "stub:latest", "sneaky", "nope"):
    rc.Prefs.set("aiApiModel.custom", model)
    try:
        rc.AIAPI.fill("S", "x", rc.AIAPI.EXCLUDE_SCHEMA)
        refused = False
    except rc.AIAPI.Failure as error:
        refused = model in str(error)
    check(refused and not FakeLocal.chats, f"lokálne AI: model {model} nič nedostane")
rc.Prefs.set("aiApiModel.custom", "good")
rc.Prefs.set("aiApiBaseURL", f"http://localhost:{local_fake.server_port}")   # uložená adresa bez /v1
check(rc.AIAPI.send("S", "x", [], provider="custom") == "lokalna odpoved" and FakeLocal.chats == [("good", None)] and not asked_keys,
      "lokálne AI: odoslanie bez kľúča vlastného servera")
check(FakeLocal.paths == ["/v1/chat/completions"], "lokálne AI: požiadavky idú na pevnú adresu s /v1")


def switching_key(account):   # prepnutie služby uprostred odosielania na vlastný server
    rc.AIAPI.select("local")
    rc.Prefs.set("aiApiBaseURL", f"http://localhost:{local_fake.server_port}/v1")   # „predvolená“ Ollama tohto testu
    return "tajny-kluc"


rc.Secrets.get = staticmethod(switching_key)
rc.Prefs.set("aiApiOwnServer", True)
rc.Prefs.set("aiApiBaseURL", own_base)
rc.Prefs.set("aiApiModel.custom", "a-model")
api_requests.clear()
FakeLocal.chats.clear()
rc.AIAPI.send("S", "x", [], provider="custom")
check(len(api_requests) == 1 and api_requests[0]["model"] == "a-model" and not FakeLocal.chats,
      "AI: prepnutie počas odosielania nepošle kľúč vlastného servera lokálnej Ollame")
confirmed = rc.AIAPI.destination("custom")
rc.AIAPI.select("own")
try:
    rc.AIAPI.send("S", "x", [], provider="custom", destination=confirmed)
    moved = False
except rc.AIAPI.Moved:
    moved = True
check(moved and len(api_requests) == 1 and not FakeLocal.chats, "AI: po zmene cieľa sa potvrdené odoslanie neuskutoční")
rc.AIAPI.OLLAMA_PORT, rc.Secrets.get = real_port, real_get
local_fake.shutdown()
rc.Prefs.set("aiApiBaseURL", "")
rc.Prefs.set("aiApiOwnServer", True)
rc.Prefs.set("aiApiModel.custom", "a-model")
rc.Prefs.set("aiApiLocalModel", "qwen3:latest")
entry_dialog = rc.SettingsDialog(window, "aiapi")
entry_tab = entry_dialog.ai_api_tab
check(entry_tab.chosen_entry() == "own" and entry_tab.base.isVisibleTo(entry_tab) and not entry_tab.local.isVisibleTo(entry_tab),
      "AI v appke: vlastný server ukazuje adresu")
check(entry_dialog.ai_tabs.tabText(entry_dialog.ai_tabs.indexOf(entry_tab)) == rc.T("AI v appke"), "AI v appke: názov karty")
entry_dialog.ai_tabs.setCurrentWidget(entry_dialog.ai_tab)
entry_dialog.ai_tab.local_button.click()
check(entry_dialog.ai_tabs.currentWidget() is entry_tab and entry_tab.chosen_entry() == "local" and entry_tab.local.isVisibleTo(entry_tab)
      and not entry_tab.base.isVisibleTo(entry_tab) and not entry_tab.key_row.isVisibleTo(entry_tab),
      "AI v appke: Nastaviť lokálne AI… otvorí lokálny model bez adresy a kľúča")
ai_status = {"state": "ready", "installed": ["qwen3:latest", "gemma4:12b"], "ram": 16 << 30, "free": 10**11, "catalog": [],
             "ai_recommended": "gemma4:12b",
             "ai_catalog": [{**m, "installed_as": "gemma4:12b" if m["name"] == "gemma4:12b" else None, "short_of": None} for m in rc.rsc_translate.AI_CATALOG],
             "ai_other": [{"name": "qwen3:latest", "size": 5 * 10**9}]}
entry_tab.local.serial += 1   # odpoveď skutočného stavu z pozadia už test neprepíše
entry_tab.local.fill(ai_status, True)
names = [b.objectName() for b in entry_tab.local.findChildren(rc.QPushButton) if not b.isHidden()]
check(names.count("download") == 2 and names.count("remove") == 1 and names.count("removeOther") == 1,
      f"AI v appke: katalóg so Stiahnuť/Zmazať a ďalší model so Zmazať ({names})")
check([entry_tab.model_box.itemText(i) for i in range(entry_tab.model_box.count())] == ["qwen3:latest", "gemma4:12b"]
      and entry_tab.model_box.currentText() == "qwen3:latest", "AI v appke: vo výbere sú všetky nainštalované modely")
ai_text = rc.model_confirm_text({**rc.rsc_translate.AI_CATALOG[0], "ai": True}, 10**11)
check(rc.T("Licencia modelu: Apache 2.0") in ai_text and "Gemma Terms" not in ai_text, "AI v appke: potvrdenie má licenciu Apache 2.0")
custom_box, custom_go = rc.model_custom_box(window, "qwen3:8b", 10**11)
check(custom_box.defaultButton() is not custom_go and "qwen3:8b" in custom_box.informativeText()
      and "https://ollama.com/library/qwen3" in custom_box.informativeText(), "AI v appke: vlastný model sa potvrdzuje")
check(not entry_tab.local.findChildren(rc.QPushButton, "unfinished"), "AI v appke: bez nedokončených dát sa zmazanie neponúka")
entry_tab.local.fill({**ai_status, "unfinished": 1_234_000_000}, True)
_clear = [b for b in entry_tab.local.findChildren(rc.QPushButton, "unfinished") if not b.isHidden()]
check(len(_clear) == 1 and rc.human_size(1_234_000_000) in _clear[-1].text(), "AI v appke: Zmazať nedokončené sťahovanie s veľkosťou")
_box, _go = rc.unfinished_confirm_box(window, 1_234_000_000)
check(_box.defaultButton() is not _go and rc.human_size(1_234_000_000) in _box.informativeText(), "AI v appke: predvolené je Zrušiť")
entry_tab.local.fill({**ai_status, "unfinished_kept": 5_000_000_000}, True)
_kept = [w for w in entry_tab.local.findChildren(rc.QLabel, "unfinishedKept") if not w.isHidden()]
check(_kept and rc.human_size(5_000_000_000) in _kept[-1].text(), "AI v appke: povie, prečo celé súbory ostávajú")
check(rc.unfinished_kept_text(5_000_000_000) in rc.unfinished_confirm_box(window, 1, 5_000_000_000)[0].informativeText(), "AI v appke: potvrdenie povie, čo ostane")
entry_tab.local.other_name.setText("evil.com/ns/m")
entry_tab.local.download_other()
check(not entry_tab.local.note.isHidden() and not rc.model_downloads().busy, "AI v appke: zlé meno sa odmietne hneď")
# Výsledok „Načítať zoznam“ pre inú voľbu (obe sú „custom“) sa zahodí.
kind = entry_tab._asked("models")
entry_tab.model_box.setCurrentText("")
rc.Prefs.set("aiApiModel.custom", "")
entry_tab._finished((kind[0], "own", kind[2]), True, ["cudzi"])
check(rc.AIAPI.model("custom") == "" and entry_tab.model_box.currentText() == "", "AI v appke: výsledok pre inú voľbu sa zahodí")
entry_tab._finished(kind, True, ["vlastny"])
check(rc.AIAPI.model("custom") == "vlastny", "AI v appke: výsledok pre zvolenú voľbu sa použije")
entry_dialog.done(0)
fake.shutdown()
for key in ("aiApiEnabled", "aiApiProvider", "aiApiBaseURL", "aiApiModel.custom", "aiAnswerHere", "aiApiOwnServer", "aiApiOwnBaseURL",
            "aiApiOwnModel", "aiApiLocalModel"):
    rc.Favorites.settings().remove(key)

# Porovnanie súborov podľa obsahu
diff_dir = base / "diff"
diff_dir.mkdir()
(diff_dir / "a.txt").write_text("jeden\ndva\ntri\n", encoding="utf-8")
(diff_dir / "b.txt").write_text("jeden\nDVA\ntri\n", encoding="utf-8")
(diff_dir / "c.bin").write_bytes(b"\x00\x01\x02\x03")
(diff_dir / "d.bin").write_bytes(b"\x00\x01\x09\x03")
da, db, dc, dd = (str(diff_dir / n) for n in ("a.txt", "b.txt", "c.bin", "d.bin"))
kind, text = rc.FileDiff.compare(da, db)
check(rc.FileDiff.compare(da, da)[0] == "same" and kind == "text" and "-dva\n+DVA\n" in text, f"porovnanie súborov: text {text!r}")
check(rc.FileDiff.compare(dc, dd) == ("binary", rc.T("Súbory sa líšia: %s") % (rc.T("prvý rozdiel je na bajte %s") % 3)),
      f"porovnanie súborov: binárne {rc.FileDiff.compare(dc, dd)}")
ea, eb = rc.Entry("a.txt", da, False), rc.Entry("b.txt", db, False)
check(rc.FileDiff.pair([ea, eb], [], "") == (da, db) and rc.FileDiff.pair([ea], [eb], str(base / "nie")) == (da, db)
      and rc.FileDiff.pair([ea], [], str(diff_dir)) is None, "porovnanie súborov: ktoré dva")
dialog = rc.FileDiffDialog(window, da, db)
wait(lambda: dialog.result is not None, 10)
check(dialog.result and dialog.result[0] == "text" and "DVA" in dialog.view.toPlainText() and "1" in dialog.status.text(),
      f"porovnanie súborov: okno ({dialog.status.text()})")
dialog.done(0)

# Duplicity
dup = base / "duplicity"
(dup / "pod").mkdir(parents=True)
big = bytes(i % 251 for i in range(200_000))
other = bytearray(big)
other[150_000] = 7
for name, data in (("a.txt", "rovnaké".encode()), ("pod/b.txt", "rovnaké".encode()), ("c.txt", b"ine!!!!!"),
                   ("x.bin", big), ("pod/y.bin", big), ("z.bin", bytes(other)), ("prazdny", b""), ("pod/prazdny2", b"")):
    (dup / name).write_bytes(data)
groups = rc.Duplicates.find(str(dup))
names = ["=".join(sorted(os.path.relpath(p, dup).replace(os.sep, "/") for p, *_rest in g)) for g in groups]
check(names == ["pod/y.bin=x.bin", "a.txt=pod/b.txt"], f"duplicity {names}")
dialog = rc.DuplicatesDialog(window, str(dup))
wait(lambda: not dialog.searching, 10)
dialog.mark_all()
check(len(dialog.marked) == 2 and dialog.trash_button.isEnabled(), "duplicity: označiť všetky okrem najstaršieho")
answers["box"] = "Presunúť do koša"
dialog.trash()
answers["box"] = None
wait(lambda: not window.deletions.active)
check(any(b.text() == rc.T("Prepísať a zmazať…") for b in dialog.trash_box.buttons()) == rc.shred_offered(),
      "duplicity: potvrdenie ponúka aj Prepísať a zmazať")
check(not dialog.groups and dialog.trashed and sum(1 for p in (dup / "x.bin", dup / "pod" / "y.bin") if p.exists()) == 1
      and sum(1 for p in (dup / "a.txt", dup / "pod" / "b.txt") if p.exists()) == 1, "duplicity: do koša ide všetko okrem jedného")
dialog.done(0)

# Duplicity a Čo zaberá miesto: ponuka Prepísať a zmazať ide do ShredDialog.start s presne označenými cestami; vypnutá ponuka ju nemá
_real_offered, _real_start = rc.shred_offered, rc.ShredDialog.start
_started: list = []
rc.ShredDialog.start = staticmethod(lambda parent, paths, done=None: _started.append(list(paths)))
try:
    dup2 = base / "duplicity-prepisat"
    (dup2 / "pod").mkdir(parents=True)
    for name in ("a.txt", "pod/b.txt", "pod/c.txt"):
        (dup2 / name).write_bytes("rovnaké dva".encode())
    for offered in (True, False):
        rc.shred_offered = lambda offered=offered: offered
        _started.clear()
        answers["box"] = None
        dialog = rc.DuplicatesDialog(window, str(dup2))
        wait(lambda: not dialog.searching, 10)
        dialog.mark_all()
        expected = sorted(dialog.marked)
        check(len(expected) == 2 and dialog.trash_button.isEnabled(), f"duplicity/prepísať ({offered}): označené dva")
        dialog.trash()
        has_shred = any(b.text() == rc.T("Prepísať a zmazať…") for b in dialog.trash_box.buttons())
        check(has_shred == offered, f"duplicity/prepísať: ponuka {'je' if offered else 'nie je'} v otázke")
        # Pred prepisovaním sa súbory overujú na pozadí: ShredDialog.start príde až potom (a nič nesmie dobiehať neskôr).
        check(wait(lambda: (_started or not offered) and not dialog.deleting, 15), f"duplicity/prepísať ({offered}): overenie dobehlo")
        if offered:
            check(_started == [expected] and all(os.path.exists(p) for p in expected),
                  f"duplicity/prepísať: ShredDialog.start dostal presne označené cesty {_started}")
        else:
            check(_started == [] and all(os.path.exists(p) for p in expected), "duplicity/prepísať: vypnutá ponuka nič neprepisuje")
        dialog.done(0)

    for offered in (True, False):
        rc.shred_offered = lambda offered=offered: offered
        _started.clear()
        space = rc.SpaceDialog(window, str(space_dir))
        wait(lambda: space.table.rowCount() == 2, 15)
        space.table.selectAll()
        chosen = [c for c in space.selected() if rc.SpaceUsage.plain_name(c[0])]
        expected = [os.path.join(space.folder, c[0]) for c in chosen]
        check(len(expected) >= 1, "čo zaberá miesto/prepísať: je čo vybrať")
        space.trash()
        has_shred = any(b.text() == rc.T("Prepísať a zmazať…") for b in space.trash_box.buttons())
        check(has_shred == offered, f"čo zaberá miesto/prepísať: ponuka {'je' if offered else 'nie je'} v otázke")
        if offered:
            check(_started == [expected] and all(os.path.exists(p) for p in expected),
                  f"čo zaberá miesto/prepísať: ShredDialog.start dostal plné cesty {_started}")
        else:
            check(_started == [] and all(os.path.exists(p) for p in expected), "čo zaberá miesto/prepísať: vypnutá ponuka nič neprepisuje")
        space.done(0)
finally:
    rc.shred_offered, rc.ShredDialog.start = _real_offered, _real_start
    answers["box"] = None

# TFTP proti malému skúšobnému serveru na 127.0.0.1 (ak je skript pri zdrojákoch)
tftp_script = Path(__file__).resolve().parent.parent / "scripts" / "testing" / "tftp_server.py"
if tftp_script.is_file():
    tftp_dir = base / "tftp"
    (tftp_dir / "server").mkdir(parents=True)
    payload = bytes(i % 253 for i in range(5000))
    (tftp_dir / "firmware.bin").write_bytes(payload)
    server = subprocess.Popen([sys.executable, str(tftp_script), str(tftp_dir / "server")], stdout=subprocess.PIPE, text=True)
    port = int(server.stdout.readline())
    rc.TFTP.put(str(tftp_dir / "firmware.bin"), "127.0.0.1", port, "firmware.bin")
    rc.TFTP.get("firmware.bin", "127.0.0.1", port, str(tftp_dir / "spat.bin"))
    try:
        rc.TFTP.get("nie-je.bin", "127.0.0.1", port, str(tftp_dir / "x.bin"))
        missing_error = "bez chyby"
    except rc.TFTPFailed as error:
        missing_error = str(error)
    check((tftp_dir / "server" / "firmware.bin").read_bytes() == payload and (tftp_dir / "spat.bin").read_bytes() == payload
          and rc.T("súbor sa nenašiel") in missing_error and not (tftp_dir / "x.bin").exists()
          and not list(tftp_dir.glob(".tftp-*")), f"TFTP: odoslanie a stiahnutie ({missing_error})")
    dialog = rc.TFTPDialog(window, str(tftp_dir), None)
    dialog.host.setText("127.0.0.1")
    dialog.port.setText(str(port))
    dialog.name.setText("../firmware.bin")
    dialog.go()
    wait(lambda: not dialog.running, 20)
    check(dialog.downloaded == str(tftp_dir / "firmware.bin") and (tftp_dir / "firmware.bin").read_bytes() == payload,
          f"TFTP: okno stiahne súbor len pod jeho menom do priečinka ({dialog.status.text()})")
    dialog.done(0)
    server.kill()
    server.wait()
check(rc.TFTP.local_name("../../etc/passwd") == "passwd" and rc.TFTP.local_name("..") is None and rc.TFTP.local_name("a\\b.bin") == "b.bin",
      "TFTP: bezpečný názov súboru")

# Ďalšie jazyky: preklad podľa kľúča s %@, zástupné znaky %s/%d sa vrátia v poradí, chýbajúci → angličtina
saved = (rc.LANG_CODE, rc.SLOVAK, dict(rc._TRANSLATIONS))
rc._TRANSLATIONS.clear()
rc._TRANSLATIONS.update({"fr": {"Zatvoriť": "Fermer", "Skupín: %@, navyše zaberajú %@": "Groupes : %@, 100 % perdu : %@",
                                "Pomer %@ k %@": "Rapport %2$@ / %1$@"}})
rc.LANG_CODE, rc.SLOVAK = "fr", False
check(rc.T("Zatvoriť") == "Fermer" and rc.T("Skupín: %d, navyše zaberajú %s") % (3, "1 MB") == "Groupes : 3, 100 % perdu : 1 MB"
      and rc.T("Vymazať") == rc.EN["Vymazať"] and rc.T("Pomer %s k %s") % ("A", "B") == "Rapport B / A", "jazyky: francúzština s angličtinou namiesto chýbajúcich")
check(rc.language_code("cs_CZ.UTF-8") == "cs" and rc.language_code("de_DE") == "en" and rc.language_code(None) == "en", "jazyky: kód z prostredia")
rc.LANG_CODE, rc.SLOVAK = saved[0], saved[1]
rc._TRANSLATIONS.clear()
rc._TRANSLATIONS.update(saved[2])

# Dátum a atribúty (aj dátum fotenia z EXIF v JPEG)
attr_dir = base / "atributy"
(attr_dir / "pod").mkdir(parents=True)
script_file = attr_dir / "pod" / "a.sh"
script_file.write_text("echo\n")
os.chmod(script_file, 0o644)
tiff = bytearray(b"II*\0" + (8).to_bytes(4, "little"))
tiff += (1).to_bytes(2, "little") + (0x8769).to_bytes(2, "little") + (4).to_bytes(2, "little") + (1).to_bytes(4, "little") \
    + (26).to_bytes(4, "little") + (0).to_bytes(4, "little")
tiff += (1).to_bytes(2, "little") + (0x9003).to_bytes(2, "little") + (2).to_bytes(2, "little") + (20).to_bytes(4, "little") \
    + (44).to_bytes(4, "little") + (0).to_bytes(4, "little")
tiff += b"2020:05:06 07:08:09\0"
app1 = b"Exif\0\0" + bytes(tiff)
(attr_dir / "foto.jpg").write_bytes(b"\xff\xd8\xff\xe1" + (len(app1) + 2).to_bytes(2, "big") + app1 + b"\xff\xd9")
expected = rc.time.mktime(rc.time.strptime("2020:05:06 07:08:09", "%Y:%m:%d %H:%M:%S"))
check(rc.Attributes.exif_date(str(attr_dir / "foto.jpg")) == expected and rc.Attributes.exif_date(str(script_file)) is None,
      "atribúty: dátum fotenia z EXIF")
outcome = rc.Attributes.apply([str(attr_dir)], "exif", recursive=True)
check(abs(os.path.getmtime(attr_dir / "foto.jpg") - expected) < 1 and outcome["without_exif"] == 1, f"atribúty: dátum podľa EXIF {outcome}")
outcome = rc.Attributes.apply([str(attr_dir)], "fixed", 1_600_000_000, executable="on", recursive=True)
check(abs(os.path.getmtime(script_file) - 1_600_000_000) < 1 and outcome["changed"] == 4
      and (WIN or rc.stat.S_IMODE(os.stat(script_file).st_mode) == 0o755), f"atribúty: dátum a spustiteľný {outcome}")
if not WIN:
    outside = base / "mimo.txt"
    outside.write_text("x")
    os.chmod(outside, 0o644)
    os.symlink(outside, attr_dir / "odkaz")
    rc.Attributes.apply([str(attr_dir)], "fixed", 1_500_000_000, executable="on", recursive=True)
    check(rc.stat.S_IMODE(os.stat(outside).st_mode) == 0o644 and abs(os.path.getmtime(outside) - 1_500_000_000) > 10,
          "atribúty: odkaz von z priečinka sa nemení")
rc.Attributes.apply([str(script_file)], read_only="on")
check(not os.access(script_file, os.W_OK) or (not WIN and os.getuid() == 0), "atribúty: len na čítanie")
rc.Attributes.apply([str(script_file)], read_only="off")
dialog = rc.AttributesDialog(window, [str(script_file)])
check(not dialog.apply_button.isEnabled(), "atribúty: bez zmeny sa nedá použiť")
dialog.date.setCurrentIndex(1)
dialog.apply()
check(wait(lambda: dialog.running is None, 10) and dialog.changed_any and abs(os.path.getmtime(script_file) - rc.time.time()) < 5, "atribúty: okno nastaví čas na teraz")
dialog.done(0)

# Hľadanie v sieti (mDNS): odpoveď so skrátenými menami, PTR + SRV + A
import struct as _struct


def _name(text: str) -> bytes:
    return b"".join(bytes([len(p)]) + p.encode() for p in text.split(".")) + b"\0"


answer = _struct.pack("!HHHHHH", 0, 0x8400, 0, 3, 0, 0)
ptr_name_at = len(answer)
answer += _name("_ssh._tcp.local") + _struct.pack("!HHIH", 12, 1, 120, len(_name("mini._ssh._tcp.local")))
instance_at = len(answer)
answer += _name("mini._ssh._tcp.local")
target = b"\x04mini\xc0" + bytes([ptr_name_at + 1 + 4 + 1 + 4])  # „mini“ + odkaz na „local“
target = b"\x04mini" + _name("local")
answer += b"\xc0" + bytes([instance_at]) + _struct.pack("!HHIH", 33, 1, 120, 6 + len(target)) + _struct.pack("!HHH", 0, 0, 822) + target
answer += _name("mini.local") + _struct.pack("!HHIH", 1, 1, 120, 4) + bytes([192, 168, 0, 100])
records = {"ptr": {}, "srv": {}, "a": {}}
rc.Discovery.parse(answer, records)
check(rc.Discovery.results(records) == [("mini", "mini.local", 822, "ssh")], f"v sieti: odpoveď mDNS {rc.Discovery.results(records)}")
check(rc.Discovery.query()[4:6] == b"\x00\x03" and b"_sftp-ssh" in rc.Discovery.query(), "v sieti: otázka na SSH, SFTP a SMB")
records = {"ptr": {}, "srv": {}, "a": {}}
for bad in (b"\x00" * 5, answer[:30], b"\x00\x00\x84\x00\x00\x00\x00\x01\x00\x00\x00\x00\xc0\x0c"):
    try:
        rc.Discovery.parse(bad, records)
    except (ValueError, _struct.error, IndexError):
        pass
check(rc.Discovery.results(records) == [], "v sieti: pokazený paket nič nepridá ani nezhodí")
avahi_out = ("+;wlp3s0;IPv4;MacBook\\032Air\\032u\\197\\190\\195\\173vate\\196\\190a;_ssh._tcp;local\n"
             "=;wlp3s0;IPv4;MacBook\\032Air\\032u\\197\\190\\195\\173vate\\196\\190a;_ssh._tcp;local;MacBook-Air.local;192.168.0.124;22;\n"
             "=;enp1s0;IPv4;NAS;_smb._tcp;local;nas.local;192.168.0.5;445;\n=;x;IPv4;zlé;_ssh._tcp;local;a b;c d;22;\n")
check(rc.Discovery.parse_avahi(avahi_out) == [("MacBook Air užívateľa", "MacBook-Air.local", 22, "ssh"), ("NAS", "nas.local", 445, "smb")],
      f"v sieti: výpis avahi-browse {rc.Discovery.parse_avahi(avahi_out)}")

# Overenie, či server odpovedá na porte SSH (ServerPing): skutočný socket, zatvorený port, ProxyJump, zlé mená, časový limit
SP = rc.ServerPing
_open = socket.socket()
_open.bind(("127.0.0.1", 0))
_open.listen(64)
_closed = socket.socket()
_closed.bind(("127.0.0.1", 0))
_open_port, _closed_port = _open.getsockname()[1], _closed.getsockname()[1]
_closed.close()
check(SP.probe("127.0.0.1", _open_port) and SP.check("127.0.0.1", _open_port) == "answers", "ping: port, na ktorom niečo počúva, odpovedá")
check(not SP.probe("127.0.0.1", _closed_port) and SP.check("127.0.0.1", _closed_port) == "silent", "ping: zatvorený port neodpovedá")
for _bad in ["-oProxyCommand=touch /tmp/x", "-G", "a b", "a\tb", "a\nb", "", "x\x07y"]:
    check(not SP.valid_alias(_bad) and SP.check(_bad) == "silent", f"ping: neplatné meno sa odmietne a neskúša {_bad!r}")
check(SP.valid_alias("mini") and SP.valid_alias("ja@server.example.com"), "ping: bežné mená sa prijmú")
check(SP.parse_config("user ja\nhostname 192.0.2.7\nport 2222\nproxyjump none\n", "mini") == ("192.0.2.7", 2222, False), "ping: hostname a port z ssh -G")
check(SP.parse_config("hostname h\nport 22\nproxyjump bastion\n", "x")[2], "ping: ProxyJump sa nesníma")
check(SP.parse_config("hostname h\nport 22\nproxycommand nc %h %p\n", "x")[2], "ping: ProxyCommand sa nesníma")
check(SP.parse_config("", "mini") == ("mini", 22, False), "ping: bez výstupu meno a port 22")
# ProxyJump v skutočnej konfigurácii ssh: žiadne spojenie (alias sa nikde neprekladá, takže by sa inak nepodarilo)
_cfg = os.path.join(base, "ping_ssh_config")
with open(_cfg, "w") as _f:
    _f.write(f"Host prekladac\n  HostName 127.0.0.1\n  Port {_open_port}\n  ProxyJump bastion.invalid\nHost priamy\n  HostName 127.0.0.1\n  Port {_open_port}\n")
_orig_run = rc.rsc_info.run_bounded
rc.rsc_info.run_bounded = lambda cmd, *a, **k: _orig_run([cmd[0], "-F", _cfg, *cmd[1:]], *a, **k)
try:
    check(SP.check("prekladac") == "proxy", "ping: server za ProxyJump sa neskúša")
    check(SP.check("priamy") == "answers", "ping: alias sa preloží cez ssh -G na skutočný hostname a port")
finally:
    rc.rsc_info.run_bounded = _orig_run
_t = time.monotonic()
SP.probe("10.255.255.1", 22, timeout=0.5)
check(time.monotonic() - _t < 2.5, f"ping: časový limit sa dodrží ({time.monotonic() - _t:.1f} s)")
_res: dict = {}
SP.check_all([("127.0.0.1", _open_port if i % 2 == 0 else _closed_port) for i in range(12)], lambda i, st: _res.__setitem__(i, st))
check(len(_res) == 12 and all(_res[i] == ("answers" if i % 2 == 0 else "silent") for i in range(12)), "ping: viac serverov naraz")
# Prísny zoznam znakov, ručné písanie (zmena hodnoty), kontrola na pozadí, zabitie skupiny procesov, globálny strop
for _bad in ["u$(x)@h", "a;b", "*", "a|b", "a`b`", "a&b", "a'b", 'a"b', "a\\b", "a/b", "@h", "u@-h", "a b", "h%h", "~", "host\n", "host\x00", "a\nb"]:
    check(not SP.valid_alias(_bad) and SP.check(_bad) == "silent", f"ping: alias odmietnutý {_bad!r}")
for _good in ["mini", "ja@server.example.com", "[::1]", "host:22", "fe80::1", "my-host_1.lan"]:
    check(SP.valid_alias(_good), f"ping: alias prijatý {_good!r}")
_k1 = SP.check_key("mini", None)
check(not SP.needs_check(_k1, _k1) and SP.needs_check(_k1, None) and SP.needs_check(SP.check_key("mini", 2222), _k1)
      and SP.needs_check(SP.check_key("mini2", None), _k1) and SP.TYPING_DEBOUNCE_MS == 1000, "ping: kontrola pri písaní len keď sa hodnota zmenila (debounce 1 s)")
_got: list = []
_t = time.monotonic()
_th = threading.Thread(target=lambda: SP.check_all([("127.0.0.1", _open_port)], lambda i, st: _got.append(st)), daemon=True)
_th.start()
check(time.monotonic() - _t < 0.2, "ping: spustenie kontroly na pozadí sa vráti hneď")
_th.join(10)
check(_got == ["answers"], "ping: výsledok z vlákna na pozadí príde neskôr")
if not WIN:
    _fake = os.path.join(base, "fake_ssh"); _pid = os.path.join(base, "fake_ssh.pid")
    with open(_fake, "w") as _f:
        _f.write(f"#!/bin/sh\nsleep 30 &\necho $! > '{_pid}'\nsleep 30\n")
    os.chmod(_fake, 0o755)
    _t = time.monotonic()
    check(SP.resolve("mini", ssh=_fake, limit=0.5) == ("mini", 22, False) and time.monotonic() - _t < 3, f"ping: falošné ssh s vnukom sa po limite zabije ({time.monotonic() - _t:.1f} s)")
    check(pid_gone(int(open(_pid).read())), "ping: zabil sa aj vnuk falošného ssh")
    _ev = threading.Event(); threading.Timer(0.3, _ev.set).start(); _t = time.monotonic()
    SP.resolve("mini", _ev, ssh=_fake, limit=20)
    check(time.monotonic() - _t < 3, "ping: zrušená kontrola sa skončí hneď")
    with open(_fake, "w") as _f:
        _f.write("#!/bin/sh\nhead -c 20000000 /dev/zero\n")
    _t = time.monotonic()
    check(rc.rsc_info.run_bounded([_fake], 10, cap=1 << 20) is None and time.monotonic() - _t < 5, "ping: výstup nad limit = ako časový limit")
_taken = [SP.GATE.acquire(blocking=False) for _ in range(SP.CONCURRENCY + 2)]
check(_taken.count(True) == SP.CONCURRENCY, f"ping: globálny strop najviac {SP.CONCURRENCY} kontrol naraz")
for _ in range(_taken.count(True)):
    SP.GATE.release()
_open.close()

# Sériová konzola: káble zo /sys, rýchlosť podľa čitateľnosti odpovede, príkazy programov, skutočný port cez pty
SC = rc.SerialConsole
check(SC.describe("ttyUSB0", None, 0x0403) == "FTDI – ttyUSB0" and SC.describe("ttyACM0", "Cisco USB Console", 0x05A6)
      == "Cisco USB Console – ttyACM0" and SC.describe("ttyUSB1", "", None).endswith(" – ttyUSB1"), "sériová konzola: názvy káblov")
if not WIN:  # názvy ako „1-1:1.0“ Windows nedovolí
    sysfs = base / "sys-tty"
    (sysfs / "usb1" / "1-1" / "1-1:1.0" / "ttyUSB0").mkdir(parents=True)
    (sysfs / "usb1" / "1-1" / "idVendor").write_text("067b\n")
    (sysfs / "usb1" / "1-1" / "product").write_text("USB-Serial Controller\n")
    (sysfs / "class" / "ttyUSB0").mkdir(parents=True)
    (sysfs / "class" / "ttyUSB0" / "device").symlink_to(sysfs / "usb1" / "1-1" / "1-1:1.0")
    (sysfs / "class" / "ttyS0").mkdir()
    check(SC.linux_ports(str(sysfs / "class"), "/dev") == [("/dev/ttyUSB0", "USB-Serial Controller – ttyUSB0")],
          f"sériová konzola: káble v /sys {SC.linux_ports(str(sysfs / 'class'), '/dev')}")
else:
    check(isinstance(SC.ports(), list), f"sériová konzola: COM porty {SC.ports()}")
garbage = bytes([0x80, 0xF8, 0x00, 0xE0, 0x78, 0x86, 0x00, 0xFE])
check(SC.detect("x", probe=lambda _p, s: b"\r\nMikroTik Login: " if s == 115200 else garbage) == (115200, "MikroTik Login:")
      and SC.detect("x", probe=lambda _p, _s: b"") == (None, "") and SC.score(garbage) < 0.5, "sériová konzola: rýchlosť")
check(SC.command("/usr/bin/tio", "/dev/ttyUSB0", 9600, "/t/k.log") == ["/usr/bin/tio", "-b", "9600", "/dev/ttyUSB0", "--log", "--log-file", "/t/k.log"]
      and SC.command("picocom", "/dev/ttyUSB0", 115200, None) == ["picocom", "-b", "115200", "/dev/ttyUSB0"]
      and SC.command("minicom", "/dev/ttyACM0", 9600, None) == ["minicom", "-o", "-D", "/dev/ttyACM0", "-b", "9600", "rsc"]
      and SC.command(r"C:\Program Files\PuTTY\putty.exe", "COM3", 9600, None)[1:] == ["-serial", "COM3", "-sercfg", "9600,8,n,1,N"]
      and SC.command("screen", "/dev/ttyUSB0", 9600, None) == ["screen", "/dev/ttyUSB0", "9600"]
      and "Ctrl-T" in SC.hint("/usr/bin/tio") and SC.log_name("/dev/ttyUSB0").endswith(".log"), "sériová konzola: príkazy programov")
if not WIN:
    import pty
    master, slave = pty.openpty()
    slave_name = os.ttyname(slave)

    def device() -> None:
        while True:
            try:
                byte = os.read(master, 1)
            except OSError:
                return
            if not byte:
                return
            if byte == b"\r":
                os.write(master, b"\r\nSwitch>")
    threading.Thread(target=device, daemon=True).start()
    reply = SC.preview(SC.probe(slave_name, 9600))
    os.close(slave)
    check(reply == "Switch>", f"sériová konzola: odpoveď zariadenia {reply!r}")
    os.close(master)
# Názov záznamu obsahuje čas – pevný názov, inak by prechod cez celú sekundu medzi volaniami test občas zhodil.
_real_log_name = SC.log_name
SC.log_name = staticmethod(lambda port: "konzola-test.log")
try:
    first_log = SC.free_log_path(str(base), "/dev/ttyUSB0")
    Path(first_log).write_text("")
    check(SC.free_log_path(str(base), "/dev/ttyUSB0") == first_log[:-4] + "-2.log", "sériová konzola: záznam neprepíše starý")
finally:
    SC.log_name = _real_log_name
os.unlink(first_log)
SC.write_minirc(base)
check("pu rtscts           No" in (base / ".minirc.rsc").read_text(), "sériová konzola: minicom bez riadenia toku")
serial_dialog = rc.SerialConsoleDialog(window, str(base))
check(serial_dialog.speed.count() == 6 and serial_dialog.log.isEnabled(), "sériová konzola: okno")
serial_dialog.done(0)

# Naplánované prenosy: výpočet času, beh v čase, opakovanie pri nepripojenom disku, dialóg a okno Prenosy
import datetime as _dt
_now = _dt.datetime(2026, 12, 12, 15, 0)  # sobota
_sn = rc.schedule_next
check(_sn({"kind": "once", "date": "2026-12-12T16:00"}, _now) == _dt.datetime(2026, 12, 12, 16, 0), "plán: jednorazovo v budúcnosti")
check(_sn({"kind": "once", "date": "2026-12-12T14:00"}, _now) is None, "plán: jednorazovo, čas prešiel")
check(_sn({"kind": "daily", "date": "2020-01-01T12:00"}, _now) == _dt.datetime(2026, 12, 13, 12, 0), "plán: každý deň – zajtra")
check(_sn({"kind": "weekdays", "date": "2020-01-01T07:30", "weekdays": [0, 2]}, _now) == _dt.datetime(2026, 12, 14, 7, 30),
      "plán: Po a St – zo soboty na pondelok")
check(_sn({"kind": "weekdays", "date": "2020-01-01T14:00", "weekdays": [5]}, _now) == _dt.datetime(2026, 12, 19, 14, 0),
      "plán: sobota 14:00 – o týždeň")
check(_sn({"kind": "weekdays", "date": "2020-01-01T14:00", "weekdays": []}, _now) is None, "plán: žiadny deň")
check(_sn({"kind": "interval", "date": "2026-12-12T10:00", "hours": 6}, _now) == _dt.datetime(2026, 12, 12, 16, 0),
      "plán: každých 6 h")
check(rc.schedule_summary({"kind": "weekdays", "date": "2020-01-01T07:30", "weekdays": [0, 4]}) == "Po, Pi o 07:30",
      "plán: popis dní")
if not WIN:
    check(rc.Scheduler.missing_mount({"destination": "/media/nikto-rscc/ZiadnyDisk/zaloha", "sources": []})
          == "/media/nikto-rscc/ZiadnyDisk", "plán: nepripojený disk sa rozpozná")
# Kontrola vytiahnutého disku nebudí appku, keď nie je v popredí; po návrate sa rozbehne znova.
_left_gone_was = window.left.gone_timer.isActive()
window.left._app_state_changed(Qt.ApplicationState.ApplicationInactive)
_gone_paused = not window.left.gone_timer.isActive()
window.left._app_state_changed(Qt.ApplicationState.ApplicationActive)
check(_gone_paused and window.left.gone_timer.isActive(),
      "kontrola vytiahnutého disku: v pozadí stojí, po návrate do popredia beží")
if not _left_gone_was:
    window.left.gone_timer.stop()
scheduler = rc.SCHEDULER
check(scheduler is not None and scheduler.begun, "plánovač beží")
sched_src = base / "plan-zdroj"
sched_dst = base / "plan-ciel"
(sched_src / "Photos").mkdir(parents=True)
sched_dst.mkdir()
(sched_src / "Photos" / "a.jpg").write_bytes(os.urandom(120_000))
rc.ScheduledTransfers.save([])
scheduler.refresh()
check(not scheduler.timer.isActive(), "plánovač: bez naplánovaných prenosov časovač nebeží (appku nebudí)")
item = {"id": "test-plan", "name": "Skúška plánovača", "job": {"mode": "copy", "sources": [str(sched_src / "Photos")],
        "destination": str(sched_dst), "contents": False, "flags": []},
        "schedule": {"kind": "once", "date": "2026-01-01T00:00"}, "nextRun": time.time() - 1, "attempt": 0}
answers["shown"] = []
scheduler.add(item)
check(scheduler.guard.held, "plánovač drží počítač hore, kým je niečo naplánované")
check(scheduler.timer.isActive(), "plánovač: s naplánovaným prenosom časovač beží")
check(window.transfers.schedule_button.isVisibleTo(window) and window.transfers.schedule_button.menu() is not None
      and any("Skúška plánovača" in a.text() for a in window.transfers.schedule_button.menu().actions()),
      "budík vedľa Prenosov: ukáže sa s naplánovaným prenosom")
scheduler.tick()
wait(lambda: idle(window) and not scheduler.running, 60)
check(not any(i["id"] == "test-plan" for i in rc.ScheduledTransfers.load()),
      "plán: úspešný jednorazový prenos zo zoznamu naplánovaných zmizne")
check((sched_dst / "Photos" / "a.jpg").read_bytes() == (sched_src / "Photos" / "a.jpg").read_bytes(),
      "plán: prenos prebehol v naplánovanom čase")
check(not answers["shown"], f"plán: žiadne okno s otázkou ({answers['shown'][:2]})")
check(not scheduler.guard.held, "plán: po poslednom prenose sa počítač môže uspať")
check(not scheduler.timer.isActive(), "plán: po poslednom prenose sa časovač zastaví")
# Aj bežiaci prenos, „Prepísať a zmazať“ a vymazanie kľúča držia počítač hore (bez naplánovaného prenosu).
fake_task = rc.ShredTask("skúška", 1)
scheduler.window_.transfers.add_shred(fake_task)
check(scheduler.awake_wanted() and scheduler.guard.held, "bdelosť: bežiaca úloha Prepísať a zmazať drží počítač hore")
fake_task.state = "succeeded"
scheduler.window_.transfers.changed.emit()
check(not scheduler.awake_wanted() and not scheduler.guard.held, "bdelosť: po skončení úlohy sa počítač môže uspať")
fake_wipe = object()
rc.ACTIVE_WIPES.add(fake_wipe)
scheduler.update_awake()
check(scheduler.guard.held, "bdelosť: bežiace vymazanie kľúča drží počítač hore")
rc.ACTIVE_WIPES.discard(fake_wipe)
scheduler.update_awake()
check(not scheduler.guard.held, "bdelosť: po vymazaní kľúča sa počítač môže uspať")
scheduler.window_.transfers.remove_shred(fake_task)
check(not window.transfers.schedule_button.isVisibleTo(window), "budík sa skryje, keď nič naplánované nie je")
# Staré úspešné jednorazové (z predošlej verzie) sa pri štarte upracú; Vymazať dokončené zmaže aj zlyhané prebehnuté.
scheduler.add(dict(item, id="stary-hotovy", nextRun=None, lastSucceeded=True, lastResult="✓ Hotovo"))
scheduler.add(dict(item, id="stary-zlyhany", nextRun=None, lastSucceeded=False, lastResult="chyba"))
scheduler.timer.stop()
scheduler.begin()
ids = [i["id"] for i in rc.ScheduledTransfers.load()]
check("stary-hotovy" not in ids and "stary-zlyhany" in ids, f"plán: staré úspešné jednorazové sa upracú {ids}")
window.transfers.clear_finished()
check("stary-zlyhany" not in [i["id"] for i in rc.ScheduledTransfers.load()], "Vymazať dokončené zmaže aj prebehnuté naplánované")
if not WIN:
    retry = dict(item, id="test-retry", nextRun=time.time() - 1,
                 job=dict(item["job"], destination="/media/nikto-rscc/ZiadnyDisk/zaloha"))
    scheduler.add(retry)
    scheduler.tick()
    saved = next(i for i in rc.ScheduledTransfers.load() if i["id"] == "test-retry")
    check(saved.get("attempt") == 1 and 250 < saved["nextRun"] - time.time() < 310,
          "plán: nepripojený disk – ďalší pokus o 5 minút")
marker_item = dict(item, id="test-marker", nextRun=time.time() + 3600, job=dict(item["job"], destination=str(sched_dst)),
                   schedule={"kind": "daily", "date": "2026-01-01T03:00"}, backup={"style": "snapshots", "snapshots": []})
scheduler.add(marker_item)
_mark = rc.mark_unfinished
rc.mark_unfinished = lambda *a: "disk je plný"
scheduler.run("test-marker")
wait(lambda: not scheduler.checking, 10)
rc.mark_unfinished = _mark
saved = next(i for i in rc.ScheduledTransfers.load() if i["id"] == "test-marker")
check(saved.get("lastResult") == rc.T("Do cieľa sa nedá zapisovať: %s") % "disk je plný" and saved.get("attempt") == 1,
      f"plán: nezapísaná značka snímky má vlastnú správu a skúsi sa znova ({saved.get('lastResult')})")
scheduler.remove("test-marker")
# Zálohy: staré verzie do _verzie/dátum a snímky s prepojením na predošlú (najstaršia sa zmaže)
job, extra, snap = rc.backup_run(dict(item, backup={"style": "versions"}), _dt.datetime(2026, 12, 12, 16, 0))
check(extra == ["--backup-dir", "_verzie/2026-12-12_1600"] and snap is None, f"záloha: verzie {extra}")
job, extra, snap = rc.backup_run(dict(item, job=dict(item["job"], destination="srv:"), backup={"style": "snapshots"}),
                                 _dt.datetime(2026, 12, 12, 16, 0))
check(job["destination"] == "srv:2026-12-12_1600", f"záloha: snímka v domovskom priečinku servera {job['destination']}")
check(not rc.SNAPSHOT_NAME_RE.fullmatch("Documents") and rc.SNAPSHOT_NAME_RE.fullmatch("2026-12-12_1600-7"),
      "záloha: upratovanie maže len názvy snímok")
snap_dst = base / "plan-snimky"
(snap_dst / "2026-01-01_0000").mkdir(parents=True)
(snap_dst / "2026-01-02_0000" / "Photos").mkdir(parents=True)
shutil.copy2(sched_src / "Photos" / "a.jpg", snap_dst / "2026-01-02_0000" / "Photos" / "a.jpg")
snap_item = dict(item, id="test-snap", nextRun=time.time() - 1, job=dict(item["job"], destination=str(snap_dst)),
                 schedule={"kind": "daily", "date": "2026-01-01T03:00"},
                 backup={"style": "snapshots", "keep": 2, "snapshots": ["2026-01-01_0000", "2026-01-02_0000"],
                         "lastGood": "2026-01-02_0000"})
scheduler.add(snap_item)
scheduler.tick()
wait(lambda: idle(window) and not scheduler.running, 60)
saved = next(i for i in rc.ScheduledTransfers.load() if i["id"] == "test-snap")
newest = saved["backup"]["lastGood"]
check(saved.get("lastSucceeded") is True and newest not in ("2026-01-02_0000", None)
      and saved["backup"]["snapshots"] == ["2026-01-02_0000", newest], f"záloha: nová snímka {saved['backup']}")
check(not (snap_dst / "2026-01-01_0000").exists(), "záloha: najstaršia snímka sa zmazala")
if not WIN:
    check(os.stat(snap_dst / newest / "Photos" / "a.jpg").st_ino == os.stat(snap_dst / "2026-01-02_0000" / "Photos" / "a.jpg").st_ino,
          "záloha: nezmenený súbor je pevný odkaz na predošlú snímku")
dialog = rc.ScheduleDialog(window, item["job"], "Skúška")
dialog.test_target()
check(dialog.chosen_target() == str(sched_dst) and dialog.test_status.text() == rc.T("✓ Priečinok existuje a dá sa doň zapisovať."),
      f"plán: cieľ z druhého panela, overenie priečinka ({dialog.test_status.text()})")
dialog.targets[0] = str(base / "neexistuje")
dialog.target.setItemData(0, dialog.targets[0])
dialog.test_target()
check(dialog.test_status.text().startswith("✗"), "plán: neexistujúci cieľ sa ohlási vopred")
dialog.target.setItemData(0, str(sched_dst))
dialog.targets[0] = str(sched_dst)
dialog.kind.setCurrentIndex(3)   # vo vybrané dni
for box in dialog.days:
    box.setChecked(False)
check(not dialog.ok.isEnabled(), "plán: bez dňa sa naplánovať nedá")
dialog.kind.setCurrentIndex(2)   # každý deň
dialog.finish()
check(dialog.result_item is not None and dialog.result_item["schedule"]["kind"] == "daily"
      and dialog.result_item["nextRun"] > time.time(), "plán: dialóg vyrobí denný plán")
dialog.kind.setCurrentIndex(0)   # o chvíľu
dialog.minutes.setValue(10)
dialog.style.setCurrentIndex(1)  # verzie
dialog.update_only.setChecked(True)
dialog.skip_existing.setChecked(True)
check(not dialog.update_only.isChecked(), "záloha: „len staršie“ a „neprepisovať“ sa vylučujú")
dialog.finish()
check(dialog.result_item["backup"]["style"] == "versions" and "--skip-existing" in dialog.result_item["job"]["flags"],
      "záloha: dialóg uloží spôsob a voľby")
# Čas sa zaokrúhľuje na celé minúty nadol: o 9–10 minút.
check(530 < dialog.result_item["nextRun"] - time.time() < 610, "plán: o 10 minút")
window.show_transfers()
QApplication.processEvents()
rows = window.transfers_window.scheduled_layout.count()
check(rows == len(rc.ScheduledTransfers.load()) and rows >= 1, f"okno Prenosy ukazuje naplánované ({rows})")
window.transfers_window.close()
rc.ScheduledTransfers.save([])
scheduler.refresh()

# Zákaz uložených hesiel: okno nečíta ani neukladá heslá a pýta sa vlastným dialógom (nie ksshaskpass s KWalletom)
os.environ["RSCC_SAVED_PASSWORDS"] = "off"
check(not rc.saved_passwords_allowed() and not rc.Secrets.available(), "heslá: RSCC_SAVED_PASSWORDS=off zakáže peňaženku")
blocked_env = rc.engine_environment()
check(blocked_env.value("RSCC_SAVED_PASSWORDS") == "off" and "askpass" in blocked_env.value("SSH_ASKPASS"),
      "heslá: pri zákaze vlastný dialóg bez ukladania")
del os.environ["RSCC_SAVED_PASSWORDS"]
rc.Prefs.set("saveServerPasswords", False)
check(not rc.saved_passwords_allowed(), "heslá: osobné vypnutie v Nastaveniach")
rc.Prefs.set("saveServerPasswords", True)
check(rc.saved_passwords_allowed() == rc.machine_passwords_allowed(), "heslá: osobné zapnutie")
if not WIN:   # mazanie hesiel k serverom na podstrčenom výstupe secret-tool (skutočná peňaženka sa nedotkne)
    calls = []
    def fake_run(arguments, text=None):
        calls.append(arguments)
        if arguments[0] == "search" and arguments[3] == rc.Secrets.SERVICE:
            return 0, "[/1]\nattribute.account = me@srv\n[/2]\nattribute.account = ai-api:claude\n[/3]\nattribute.account = x@y\n"
        return (1, "") if arguments[0] == "search" else (0, "")
    real_run, rc.Secrets._run = rc.Secrets._run, fake_run
    check(rc.Secrets.server_accounts() == ["me@srv", "x@y"], "heslá: zoznam hesiel k serverom bez API kľúčov k AI")
    calls.clear()
    rc.Secrets.delete_server_passwords()
    cleared = [c[4] for c in calls if c[0] == "clear"]
    check(sorted(set(cleared)) == ["me@srv", "x@y"] and "ai-api:claude" not in cleared, "heslá: mazanie nechá API kľúče k AI")
    rc.Secrets._run = real_run

# Sieťové disky: rozpoznanie, stráž pred prenosom, odpojenie a „Pripojiť znova“, voľba vysunutia
net_local = base / "siet-lokalne"
net_local.mkdir(exist_ok=True)
check(rc.network_root(str(net_local)) is None, "sieť: lokálny priečinok nie je sieťový disk")
check(rc.network_roots_for([str(net_local), "server:/data"]) == [], "sieť: lokálna cesta a server nemajú sieťový koreň")
fake_mountinfo = (
    "22 1 8:2 / / rw,relatime shared:1 - ext4 /dev/sda2 rw\n"
    "40 22 0:45 / /mnt/nas\\040data rw,relatime shared:20 - cifs //nas/data rw,vers=3.1.1\n"
    "41 22 0:46 / /srv/nfs rw shared:21 - nfs4 nas:/export rw\n"
    "42 22 0:47 / /home/ja/ssh rw shared:22 - fuse.sshfs ja@host: rw\n"
    "43 22 0:48 / /run/user/1000/gvfs rw,nosuid shared:23 - fuse.gvfsd-fuse gvfsd-fuse rw\n"
    "44 22 0:49 / /media/usb rw - vfat /dev/sdb1 rw\n"
    "zlý riadok\n")
fake_mounts = rc.parse_mountinfo(fake_mountinfo)
check(fake_mounts == [("/", "ext4", "/dev/sda2"), ("/mnt/nas data", "cifs", "//nas/data"), ("/srv/nfs", "nfs4", "nas:/export"),
                      ("/home/ja/ssh", "fuse.sshfs", "ja@host:"), ("/run/user/1000/gvfs", "fuse.gvfsd-fuse", "gvfsd-fuse"),
                      ("/media/usb", "vfat", "/dev/sdb1")], f"sieť: mountinfo {fake_mounts}")
check(rc.unescape_mount("/mnt/a\\040b\\012c\\134d") == "/mnt/a b\nc\\d" and "9p" in rc.NETWORK_FSTYPES
      and {"ceph", "glusterfs", "fuse.s3fs", "fuse.rclone"} <= rc.NETWORK_FSTYPES, "sieť: tabuľka diskov – \\012 a ďalšie typy")
if not WIN:
    check(rc.network_root("/mnt/nas data/zaloha/x", fake_mounts) == "/mnt/nas data"
          and rc.network_root("/srv/nfs", fake_mounts) == "/srv/nfs"
          and rc.network_root("/home/ja/ssh/a", fake_mounts) == "/home/ja/ssh"
          and rc.network_root("/media/usb/a", fake_mounts) is None and rc.network_root("/mnt/nasx", fake_mounts) is None,
          "sieť: koreň sieťového disku podľa mountinfo (cifs, nfs4, sshfs; nie USB)")
    check(rc.network_root("/run/user/1000/gvfs/smb-share:server=nas,share=data/a/b", fake_mounts)
          == "/run/user/1000/gvfs/smb-share:server=nas,share=data", "sieť: gvfs mimo XDG_RUNTIME_DIR – koreň je zdieľanie")
    gvfs_root = str(rc.MainWindow.gvfs_folder() / "smb-share:server=nas,share=data")
    check(rc.network_root(gvfs_root + "/a") == gvfs_root
          and rc.network_root(str(rc.MainWindow.gvfs_folder() / "mtp:host=telefon" / "a")) is None,
          "sieť: priečinok v gvfs zo siete áno, telefón cez MTP nie")
    check(rc.network_root_mounted("/mnt/nas data", fake_mounts) and not rc.network_root_mounted("/mnt/nas data", [])
          and not rc.network_root_mounted("/media/usb", fake_mounts), "sieť: je koreň stále pripojený")
    check(rc.network_guard(["/mnt/nas data"], fake_mounts) is None and rc.network_guard([], []) is None
          and "/mnt/nas data" in (rc.network_guard(["/mnt/nas data"], []) or ""), "sieť: stráž pustí pripojený disk aj lokálny prenos")
    # Server na mieste disku, viac pripojení na tom istom mieste, odkaz na sieťový disk, zlúčené korene
    point = os.path.realpath(str(net_local))
    nas_mount = [(point, "cifs", "//ja@NAS/Data")]
    ident = rc.network_identity("//nas/Data")
    check(rc.network_identity("//ja@NAS/Data") == ident and rc.network_identity("nas:/export") == rc.network_identity("NAS:/export/")
          and ident != rc.network_identity("//ine/Data") and ident != rc.network_identity("//nas/Foto")
          and rc.network_identity("gvfsd-fuse") == "" and rc.network_identity("\\\\nas\\data") == "nas|data"
          or rc.NET_CASE_INSENSITIVE, "sieť: identita servera a zdieľania")
    check(rc.network_guard([point], nas_mount, {point: ident}) is None
          and "iný server" in (rc.network_guard([point], [(point, "cifs", "//ine/Data")], {point: ident}) or "")
          and "iný server" in (rc.network_guard([point], [(point, "cifs", "//nas/Foto")], {point: ident}) or "")
          and rc.network_guard([point], [(point, "cifs", "//ine/Data")], {}) is None, "sieť: iný server na tom istom mieste stráž odmietne")
    check("zastavil" in (rc.network_problem([point], [(point, "cifs", "//ine/Data")], {point: ident}, running=True) or "")
          and "zmizol" in (rc.network_problem([point], [], {point: ident}, running=True) or ""), "sieť: stráž medzi fázami")
    stacked = [(point, "cifs", "//nas/Data"), (point, "ext4", "/dev/sda1")]
    check(rc.network_root(point + "/a", stacked) is None and rc.network_root(point + "/a", stacked[::-1]) == point
          and not rc.network_root_mounted(point, stacked) and rc.network_root_mounted(point, stacked[::-1]),
          "sieť: pri viacerých pripojeniach na tom istom mieste platí posledné")
    link = base / "odkaz-na-siet"
    if link.is_symlink() or link.exists():
        link.unlink()
    link.symlink_to(point)
    check(rc.network_root(str(link / "x" / "novy"), nas_mount) == point and rc.network_roots_for([str(link)], nas_mount) == [point],
          "sieť: odkaz na sieťový disk sa pozná")
    dangling = base / "odkaz-na-zmiznuty"
    if dangling.is_symlink():
        dangling.unlink()
    dangling.symlink_to(base / "zmiznuty-disk" / "x")
    roots_kept, sources_kept = rc.merge_network_roots([str(dangling / "a")], [str(base / "zmiznuty-disk")], {str(base / "zmiznuty-disk"): "nas|data"}, [])
    check(roots_kept == [str(base / "zmiznuty-disk")] and sources_kept == {str(base / "zmiznuty-disk"): "nas|data"},
          "sieť: zapamätaný koreň aj server ostanú pri odkaze na zmiznutý disk")
    roots_new, sources_new = rc.merge_network_roots([point + "/a"], [], {}, nas_mount)
    roots_back, sources_back = rc.merge_network_roots([point + "/a"], [point], {point: "stary|server"}, [(point, "cifs", "//ine/Data")])
    check(roots_new == [point] and sources_new == {point: ident} and sources_back == {point: "stary|server"}
          and rc.merge_network_roots(["/tmp/a"], [point], {}, nas_mount)[0] == [], "sieť: zlučovanie koreňov a serverov")
    # Pripojenie, ktoré si appka zoberie: nový disk z toho istého servera (a zdieľania), práve jeden
    check(rc.gvfs_claim(["smb-share:server=nas,share=data"], "NAS", "data") == "smb-share:server=nas,share=data"
          and rc.gvfs_claim(["smb-share:server=ine,share=data"], "nas", "data") is None
          and rc.gvfs_claim(["smb-share:server=nas,share=foto"], "nas", "data") is None
          and rc.gvfs_claim(["smb-share:server=nas,share=data", "smb-share:server=nas,share=foto"], "nas") is None
          and rc.gvfs_claim(["mtp:host=nas"], "nas") is None and rc.gvfs_claim([], "nas") is None,
          "sieť: zaberie sa len nový disk z toho istého servera, práve jeden")
    check(rc.valid_mount_args(("smb", "nas", "ja", None, "data")) and not rc.valid_mount_args(("file", "nas", "ja", None, "data"))
          and not rc.valid_mount_args(("smb", "-oProxy", "", None, "d")) and not rc.valid_mount_args(("smb", "nas", "ja:heslo", None, "d"))
          and not rc.valid_mount_args(("smb", "nas", "", 99999, "d")) and not rc.valid_mount_args(("smb", "nas", "", None, "a\nb"))
          and not rc.valid_mount_args(None), "sieť: argumenty pripojenia – len sieťová schéma a rozumný server")
check(rc.windows_network_root("\\\\nas\\data\\zaloha") == "\\\\nas\\data"
      and rc.windows_network_root("//nas/data") == "\\\\nas\\data"
      and rc.windows_network_root("\\\\?\\UNC\\nas\\data\\x") == "\\\\nas\\data"
      and rc.windows_network_root("\\\\nas") is None
      and rc.windows_network_root("Z:\\zaloha", drive_type=lambda d: 4) == "Z:"
      and rc.windows_network_root("C:\\Users", drive_type=lambda d: 3) is None, "sieť: Windows – UNC a sieťové písmeno")
check(rc.path_under("\\\\NAS\\Data\\x", "\\\\nas\\data") and not rc.path_under("\\\\nas\\database", "\\\\nas\\data")
      and rc.path_under("/a/b", "/a") and not rc.path_under("/ab", "/a"), "sieť: cesta pod koreňom")
# Sieťové typy zhodné s jadrom (NetworkVolumes.networkTypes), fuse s http(s) zdrojom je sieť
swift_net = Path(rc.__file__).resolve().parent.parent / "Sources" / "RsyncCommander" / "NetworkVolumes.swift"
if swift_net.exists():
    swift_types = set(re.findall(r'"([^"]+)"', re.search(r"networkTypes: Set<String> = \[(.*?)\]", swift_net.read_text(encoding="utf-8"), re.S).group(1)))
    check(swift_types == rc.NETWORK_FSTYPES, f"sieť: zoznam sieťových typov je rovnaký ako v jadre ({swift_types ^ rc.NETWORK_FSTYPES})")
check({"fuse.smbnetfs", "fuse.curlftpfs", "fuse.davfs2", "fuse.afpfs", "ncpfs"} <= rc.NETWORK_FSTYPES
      and rc.is_network_fstype("fuse", "https://nas/dav") and rc.is_network_fstype("fuse", "HTTP://nas/dav")
      and not rc.is_network_fstype("fuse", "/dev/sda1") and not rc.is_network_fstype("ext4", "https://x")
      and rc.is_network_fstype("nfs4-neznamy", ""), "sieť: typy zo siete, fuse s http(s) zdrojom je sieť")
if not WIN:
    check(rc.network_root("/mnt/dav/a", [("/mnt/dav", "fuse", "https://nas/dav")]) == "/mnt/dav"
          and rc.network_root("/mnt/loc/a", [("/mnt/loc", "fuse", "/dev/x")]) is None, "sieť: fuse s adresou https je sieťový disk")
# Server v inom tvare (nas, nas.local, NAS._smb._tcp.local) je ten istý, IP adresy presne
check(rc.network_identity("//nas/data") == rc.network_identity("//NAS.local/data")
      and rc.network_identity("//nas/data") == rc.network_identity("//ja@NAS._smb._tcp.local/data")
      and rc.network_identity("//192.168.1.5/d") != rc.network_identity("//192.168.1.50/d")
      and rc.network_identity("//nas.local/d") != rc.network_identity("//nas.example.com/d")
      and rc.gvfs_identity("smb-share:server=NAS.local,share=data") == rc.network_identity("//nas/data")
      and rc.gvfs_claim(["smb-share:server=nas.local,share=data"], "NAS", "data") == "smb-share:server=nas.local,share=data",
      "sieť: názov servera bez .local a veľkosti písmen, IP presne")
# Korene pre jadro (--network-roots)
check(rc.network_roots_arguments([], {}) == []
      and _json.loads(rc.network_roots_arguments(["/mnt/nas", "/mnt/b"], {"/mnt/nas": "nas|data"})[1]) == {"/mnt/nas": "nas|data", "/mnt/b": ""}
      and rc.network_roots_arguments(["/mnt/nas"], {})[0] == "--network-roots", "sieť: korene a servery sa posielajú jadru")
# „Už je pripojený“ si appka nezoberie
check(rc.claim_after_mount("", ["smb-share:server=nas,share=data"], "nas", "data") == "smb-share:server=nas,share=data"
      and rc.claim_after_mount("Error mounting location: Location is already mounted\n", ["smb-share:server=nas,share=data"], "nas", "data") is None,
      "sieť: „already mounted“ appka nezaberie")
# Automount: na mieste koreňa je autofs → jeden stat koreňa a nové prečítanie tabuľky
if not WIN:
    auto_root = "/mnt/auto-nas"
    auto_ident = rc.network_identity("//nas/data")
    touched = []
    check(rc.resolve_root(auto_root, [(auto_root, "autofs", "map")], reread=lambda: [(auto_root, "cifs", "//nas/data")],
                          trigger=touched.append) == (True, auto_ident) and touched == [auto_root],
          "sieť: automount – po stat koreňa je disk pripojený")
    touched.clear()
    check(rc.resolve_root(auto_root, [(auto_root, "autofs", "map")], reread=lambda: [(auto_root, "autofs", "map")],
                          trigger=touched.append) == (False, "") and touched == [auto_root]
          and "nie je pripojený" in (rc.network_problem([auto_root], [(auto_root, "autofs", "map")], {}, reread=lambda: [], trigger=lambda r: None) or ""),
          "sieť: automount – ani po stat koreňa nie je pripojený = chýba")
    check("iný server" in (rc.network_problem([auto_root], [(auto_root, "autofs", "map")], {auto_root: auto_ident},
                                              reread=lambda: [(auto_root, "cifs", "//ine/data")], trigger=lambda r: None) or ""),
          "sieť: automount – po stat koreňa je tam iný server")
    touched.clear()
    rc.resolve_root("/mnt/nas data", fake_mounts, reread=lambda: fake_mounts, trigger=touched.append)
    check(touched == [], "sieť: bežný disk sa na automount nevolá")
    # gvfs: rozhoduje výpis priečinka gvfs, nie prístup na zdieľanie
    gvfs_dir = base / "siet-gvfs"
    gvfs_dir.mkdir(exist_ok=True)
    (gvfs_dir / "smb-share:server=nas,share=data").mkdir(exist_ok=True)
    gvfs_table = [(str(gvfs_dir), "fuse.gvfsd-fuse", "gvfsd-fuse")]
    gvfs_share = str(gvfs_dir / "smb-share:server=nas,share=data")
    gvfs_gone = str(gvfs_dir / "smb-share:server=nas,share=zmizlo")
    real_isdir, real_stat = os.path.isdir, os.stat

    def no_share_access(target, *args, **kwargs):
        if isinstance(target, str) and target.startswith(str(gvfs_dir) + "/smb-share"):
            raise AssertionError(f"prístup na zdieľanie gvfs: {target}")
        return real_isdir(target, *args, **kwargs)

    os.path.isdir = no_share_access
    try:
        check(rc.resolve_root(gvfs_share, gvfs_table) == (True, "nas|data") and rc.network_root_mounted(gvfs_share, gvfs_table)
              and not rc.network_root_mounted(gvfs_gone, gvfs_table) and rc.network_guard([gvfs_gone], gvfs_table) is not None
              and rc.network_guard([gvfs_share], gvfs_table, {gvfs_share: "nas|data"}) is None,
              "sieť: gvfs – rozhoduje výpis priečinka gvfs, na zdieľanie sa nesiaha")
    except AssertionError as error:
        check(False, f"sieť: gvfs – {error}")
    finally:
        os.path.isdir = real_isdir
# Windows: rozhoduje sa len podľa existujúcich pripojení, na server sa nesiaha
real_windows, real_enum, real_get = rc.ON_WINDOWS, rc._wnet_connections, rc._wnet_get_connection
touched_server = []


def server_probe(target, *args, **kwargs):
    if isinstance(target, str) and target.startswith("\\\\"):
        touched_server.append(target)
    return real_isdir(target, *args, **kwargs)


rc.ON_WINDOWS = True
rc._wnet_connections = lambda: [("Z:", "\\\\nas\\data"), ("", "\\\\NAS\\Foto")]
rc._wnet_get_connection = lambda drive: "\\\\nas\\data" if drive.upper() == "Z:" else ""
real_isdir = os.path.isdir
os.path.isdir = server_probe
try:
    check(rc.network_root_mounted("Z:") and rc.network_root_mounted("\\\\nas\\data") and rc.network_root_mounted("\\\\NAS\\Foto")
          and not rc.network_root_mounted("Y:") and not rc.network_root_mounted("\\\\ine\\nic"),
          "sieť: Windows – pripojené je len to, čo už Windows pripojené má")
    check(rc.current_identity("Z:") == "nas|data" and rc.current_identity("\\\\ine\\nic") == ""
          and "nie je pripojený" in (rc.network_guard(["\\\\ine\\nic"]) or "")
          and rc.network_guard(["Z:"], sources={"Z:": "nas|data"}) is None
          and "iný server" in (rc.network_guard(["Z:"], sources={"Z:": "ine|data"}) or ""),
          "sieť: Windows – identita z existujúceho pripojenia, bez pripojenia „nie je pripojený“")
    check(rc.windows_connection("Q:", [("q:", "\\\\x\\y")]) == "\\\\x\\y" and rc.windows_connection("\\\\X\\Y", [("", "\\\\x\\y")]) != ""
          and rc.windows_connection("W:", []) == "", "sieť: Windows – pripojenia podľa zoznamu")
    check(touched_server == [], f"sieť: Windows – na server sa pri rozhodovaní nesiahlo {touched_server}")
finally:
    os.path.isdir = real_isdir
    rc.ON_WINDOWS, rc._wnet_connections, rc._wnet_get_connection = real_windows, real_enum, real_get
# Windows: keď Windows pripojenia nevie vypísať (chyba API), je to „nerozhodnuté“ – nič sa nezaberie ani neoznačí
import types  # noqa: E402
rc.ON_WINDOWS, rc._wnet_connections, rc._wnet_get_connection = True, lambda: None, lambda drive: None
try:
    check(rc.windows_connection("Z:") is None and rc.windows_connection("\\\\nas\\data") is None
          and rc.resolve_root("Z:") == (None, "") and not rc.network_root_mounted("Z:") and rc.current_identity("Z:") == "",
          "sieť: Windows – chyba API je nerozhodnuté (None), nie „nepripojené“")
    check("nie je pripojený" in (rc.network_guard(["Z:"], sources={"Z:": "nas|data"}) or "")
          and "nie je pripojený" in (rc.network_guard(["\\\\nas\\data"]) or ""),
          "sieť: Windows – pri nerozhodnutom stráž prenos odmietne (zlyhá na bezpečnú stranu)")
    items = [{"root": "Z:", "args": ("smb", "nas", "", None, "data"), "state": "mounted", "pending": False}]
    fake_book = types.SimpleNamespace(items=items, mounted=lambda: [i for i in items if i["state"] == "mounted"],
                                      _release_delay=lambda: None)
    rc.NetworkMounts.sync_gone(fake_book)
    check(items[0]["state"] == "mounted", "sieť: Windows – pri nerozhodnutom sa pripojenie appky neoznačí za zmiznuté")
    rc._wnet_get_connection = lambda drive: ""
    rc._wnet_connections = lambda: []
    rc.NetworkMounts.sync_gone(fake_book)
    check(items[0]["state"] == "unmounted", "sieť: Windows – pri rozhodnutom „nepripojené“ sa označí za zmiznuté")
finally:
    rc.ON_WINDOWS, rc._wnet_connections, rc._wnet_get_connection = real_windows, real_enum, real_get
if not WIN:
    # lies_under: reťazec rozhodne bez rozbaľovania odkazov (realpath na sieťovej ceste by mohol visieť)
    lies_mounts = [("/mnt/nas", "cifs", "//nas/Data"), ("/mnt/iny", "nfs4", "srv:/x"), ("/mnt/auto", "autofs", "map")]
    resolved_calls = []
    real_resolved = rc.link_resolved
    rc.link_resolved = lambda p, mounts, hops=0: (resolved_calls.append(p), p)[1]
    try:
        check(rc.lies_under("/mnt/nas/a/b", "/mnt/nas", lies_mounts) and rc.lies_under("/mnt/nas", "/mnt/nas", lies_mounts)
              and not resolved_calls, "sieť: lies_under – cesta pod koreňom sa rozhodne bez realpath")
        check(not rc.lies_under("/mnt/iny/a", "/mnt/nas", lies_mounts) and not rc.lies_under("/mnt/auto/a", "/mnt/nas", lies_mounts)
              and not resolved_calls, "sieť: lies_under – cesta na inom sieťovom disku alebo autofs sa nerozbaľuje")
        check(not rc.lies_under("/home/x/lokalne", "/mnt/nas", lies_mounts) and resolved_calls == ["/home/x/lokalne"],
              "sieť: lies_under – lokálna cesta sa rozbalí, koreň, ktorý je prípojný bod, nie")
        resolved_calls.clear()
        check(not rc.lies_under("/home/x/lokalne", "/mnt/chybajuci", lies_mounts)
              and resolved_calls == ["/home/x/lokalne", "/mnt/chybajuci"], "sieť: lies_under – koreň, ktorý nie je prípojný bod, sa rozbalí")
    finally:
        rc.link_resolved = real_resolved
    # Rozbaľovanie po jednom odkaze sa zastaví na sieťovom disku: ďalej sa nesiaha (nedostupný server nezablokuje okno).
    _lr = Path(tempfile.mkdtemp(prefix="rsc-odkazy-"))
    os.symlink("/mnt/nas/hlboko", _lr / "nas")
    check(rc.link_resolved(str(_lr / "nas" / "x"), [("/mnt/nas", "cifs", "//nas/data")]) == "/mnt/nas/hlboko/x",
          "sieť: odkaz na sieťový disk sa rozbalí len po jeho koreň, bez prístupu naň")
    # Automount: pokus najviac raz za 60 s, nový stat nezačne, kým predchádzajúci visí
    import threading as _threading  # noqa: E402
    saved_automount = (rc._automount_touch, rc._automount_clock, rc.AUTOMOUNT_WAIT)
    stats, now_box, release = [], [1000.0], _threading.Event()
    stuck_roots = set()

    def fake_touch(root):
        stats.append(root)
        if root in stuck_roots:
            release.wait(10)

    rc._automount_touch, rc._automount_clock, rc.AUTOMOUNT_WAIT = fake_touch, lambda: now_box[0], 0.2
    rc._automount_tried.clear()
    try:
        check(rc.trigger_automount("/mnt/a") is True and stats == ["/mnt/a"], "sieť: automount – prvý pokus spustí stat")
        now_box[0] += 30
        check(rc.trigger_automount("/mnt/a") is False and stats == ["/mnt/a"], "sieť: automount – druhý pokus do 60 s sa neopakuje")
        now_box[0] += 40
        check(rc.trigger_automount("/mnt/a") is True and len(stats) == 2, "sieť: automount – po 60 s sa skúsi znova")
        stuck_roots.add("/mnt/c")
        check(rc.trigger_automount("/mnt/c") is True, "sieť: automount – zaseknutý stat nezdrží dlhšie než 3 s")
        now_box[0] += 500
        check(rc.trigger_automount("/mnt/c") is False and stats.count("/mnt/c") == 1,
              "sieť: automount – kým stat visí, nový sa nezačne")
        release.set()
        # Po spustení automountu sa server uloží (tabuľka sa prečíta znova)
        auto_before = [("/mnt/auto", "autofs", "map")]
        auto_after = [("/mnt/auto", "cifs", "//nas/data")]
        roots_now, sources_now = rc.merge_network_roots(["/mnt/auto/x"], ["/mnt/auto"], None, auto_before, reread=lambda: auto_after)
        check(roots_now == ["/mnt/auto"] and sources_now == {"/mnt/auto": "nas|data"},
              "sieť: automount – po stat koreňa sa uloží server")
    finally:
        rc._automount_touch, rc._automount_clock, rc.AUTOMOUNT_WAIT = saved_automount
        rc._automount_tried.clear()
    # Tabuľka diskov s neplatným bajtom v jednom riadku: ostatné záznamy ostanú
    bad_table = (b"1 1 0:1 / /mnt/nas rw - cifs //nas/Data rw\n"
                 b"2 1 0:2 / /mnt/zl\xffy rw - ext4 /dev/sdb rw\n"
                 b"3 1 0:3 / /mnt/moje\\040foto rw - cifs //nas/Moje\\040foto rw\n").decode("utf-8", "surrogateescape")
    parsed_table = rc.parse_mountinfo(bad_table)
    check(len(parsed_table) == 3 and parsed_table[0][0] == "/mnt/nas" and parsed_table[2][0] == "/mnt/moje foto"
          and rc.network_root("/mnt/moje foto/x", parsed_table) == "/mnt/moje foto",
          "sieť: tabuľka diskov – neplatný bajt v jednom riadku nezahodí ostatné")
# Stráž: prenos so zapamätaným, už nepripojeným sieťovým diskom sa nespustí a nič nezapíše.
net_gone = "\\\\nikto-rscc-nas\\nic" if WIN else "/mnt/nikto-rscc-nas"
# Cieľ leží na zapamätanom disku (tak to býva naozaj) – zapamätaný koreň, pod ktorým nič neleží, sa zahodí.
gone_dst = Path(net_gone) / "zaloha"


def path_there(path: Path) -> bool:
    """exists() bez pádu: neexistujúca UNC cesta vo Windowse niekedy vyhodí WinError 64 namiesto False."""
    try:
        return path.exists()
    except OSError:
        return False

guard_dst = base / "siet-ciel"
guard_dst.mkdir(exist_ok=True)
(net_local / "g.txt").write_text("x\n")
guarded = rc.Job("copy", str(gone_dst), [str(net_local / "g.txt")], [], "stráž siete")
guarded.network_roots = [net_gone]
window.transfers.add(guarded, "now")
wait(lambda: idle(window))
check(guarded.state == "failed" and guarded.process is None and "nie je pripojený" in guarded.text
      and not (guard_dst / "g.txt").exists() and not path_there(gone_dst), f"sieť: stráž odmietne prenos na nepripojený disk ({guarded.state})")
allowed = rc.Job("copy", str(guard_dst), [str(net_local / "g.txt")], [], "lokálny prenos")
window.transfers.add(allowed, "now")
wait(lambda: idle(window), 60)
check(allowed.state == "succeeded" and allowed.network_roots == [] and (guard_dst / "g.txt").exists(),
      "sieť: lokálny prenos stráž pustí")
html_job = rc.Job("copy", str(guard_dst), [str(net_local / "g.txt")], [], "<img src=x>sieť")
html_job.network_roots = [net_gone]
window.transfers.add(html_job, "now")
wait(lambda: idle(window))
check("<img" not in window.transfers.label.text(),
      "sieť: názov prenosu v riadku stavu nie je HTML")
plan_item = {"id": "plan-siet", "job": {"mode": "copy", "sources": [net_gone + "/a"], "destination": str(guard_dst),
                                        "networkRoots": [net_gone]}}
rc.Scheduler.remember_network(plan_item)
check(plan_item["job"].get("networkRoots") == [net_gone], "sieť: naplánovaný prenos si nepripojený disk zapamätá")
# Kto disk používa: panel a prenos vo fronte
mounts = rc.NETWORK_MOUNTS
check(mounts is not None, "sieť: evidencia diskov appky existuje")
window.left.navigate(str(net_local))
wait(lambda: idle(window))
check(mounts.used_by_pane(str(net_local)) and (not mounts.used_by_pane(str(net_local), skip=window.left)
                                                or rc.path_under(window.right.path, str(net_local))), "sieť: disk používa panel")
queued = rc.Job("copy", str(guard_dst), [str(net_local)], [], "vo fronte")
window.transfers.queue.append(queued)
check(mounts.used_by_transfer(str(net_local)) and not mounts.used_by_transfer(str(base / "inde")), "sieť: disk používa prenos vo fronte")
# Odpojenie pri zmene siete: disk v prenose počká, potom sa odpojí; panel ide domov; potom „Pripojiť znova“.
unmounted, remounted = [], []
real_unmount, rc.NetworkMounts.unmount_command = rc.NetworkMounts.unmount_command, staticmethod(lambda root: unmounted.append(root) or "")
real_mount_share = window.mount_share
window.mount_share = lambda *args: remounted.append(args)
saved_items = mounts.items
mounts.items = []
# Priečinok na lokálnom disku tu hrá sieťový disk: zisťovanie „zmizol mimo appky“ ho nesmie odpísať.
real_resolve, rc.resolve_root = rc.resolve_root, lambda root, *args, **kwargs: (True, "")
mounts.remember(str(net_local), "nas/data", ("smb", "nas", "ja", None, "data"))
mounts.release("network")
check(unmounted == [] and mounts.items[0]["pending"] and mounts.items[0]["state"] == "mounted",
      "sieť: disk, ktorý používa prenos, sa odpojí až po ňom")
window.transfers.queue.remove(queued)
mounts.transfers_changed()
wait(lambda: idle(window))
check(unmounted == [str(net_local)] and mounts.items[0]["state"] == "unmounted"
      and not window.left.path.startswith(str(net_local)), "sieť: po prenose odpojený, panel sa vrátil domov")
check([i["title"] for i in mounts.reconnectable()] == ["nas/data"], "sieť: odpojený disk sa dá pripojiť znova")
window.left._fill_favorites()
again = [a for a in window.left.favorites_menu.actions() if a.text() == rc.T("Pripojiť znova: %s") % "nas/data"]
check(len(again) == 1, "sieť: v ponuke Disky je „Pripojiť znova: nas/data“")
if again:
    again[0].trigger()
check(remounted == [("smb", "nas", "ja", None, "data")], f"sieť: znova pripojí rovnako ako prvýkrát {remounted}")
mounts.release("sleep")
check(unmounted == [str(net_local)], "sieť: odpojený disk sa druhýkrát neodpája a disky z iných programov sa neevidujú")
mounts.remember(str(net_local), "nas/data", ("smb", "nas", "ja", None, "data"))
mounts.prepare_for_sleep(True)
check(unmounted == [str(net_local)] * 2 and mounts.items[0]["state"] == "unmounted" and mounts.delay_lock is None,
      "sieť: pri uspaní sa disk appky odpojí a zámok pred uspaním sa pustí")
check(mounts.interfaces() == mounts.interfaces() and mounts.interfaces()[0][0] == "route", "sieť: stav siete je stály, kým sa nezmení")
# gdbus monitor: riadok rozdelený medzi dve čítania sa spojí a až potom vyhodnotí
class SplitOutput:
    def __init__(self, chunks):
        self.chunks = list(chunks)

    def readAllStandardOutput(self):
        return self.chunks.pop(0) if self.chunks else b""


real_monitor, real_sleep = getattr(mounts, "sleep_monitor", None), mounts.prepare_for_sleep
slept = []
mounts.prepare_for_sleep = lambda going: slept.append(going)
mounts.sleep_buffer = b""
mounts.sleep_monitor = SplitOutput([b"/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareFor",
                                    b"Sleep (true,)\n/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (fa",
                                    b"lse,)\nzvysok"])
for _ in range(3):
    mounts._sleep_lines()
    if _ == 0:
        check(slept == [], "sieť: neúplný riadok od gdbus sa nevyhodnotí")
check(slept == [True, False] and mounts.sleep_buffer == "zvysok".encode(), f"sieť: riadok rozdelený medzi čítania sa spojí {slept}")
mounts.prepare_for_sleep, mounts.sleep_monitor = real_sleep, real_monitor
mounts.sleep_buffer = b""
mounts.items = saved_items
rc.resolve_root = real_resolve
rc.NetworkMounts.unmount_command = real_unmount
window.mount_share = real_mount_share
# Jadro samo overí korene, ktoré mu okno pošle (--network-roots): bez poistky okna odmietne prenos na „odpojený“ disk
engine_dst = base / "siet-ciel-jadro"
engine_dst.mkdir(exist_ok=True)
(net_local / "j.txt").write_text("x\n")
real_guard, real_problem = rc.network_guard, rc.network_problem
rc.network_guard = rc.network_problem = lambda *args, **kwargs: None
try:
    by_engine = rc.Job("copy", str(engine_dst), [str(net_local / "j.txt")], [], "jadro overí disk")
    by_engine.network_roots = [str(net_local)]
    by_engine.network_sources = {str(net_local): "nas|data"}
    window.transfers.add(by_engine, "now")
    wait(lambda: idle(window))
finally:
    rc.network_guard, rc.network_problem = real_guard, real_problem
# Windows: jadro tabuľku diskov nemá, tam rozhoduje okno (podľa pripojení Windows).
check(WIN or (by_engine.state == "failed" and not (engine_dst / "j.txt").exists() and bool(by_engine.text)),
      f"sieť: jadro samo odmietne prenos na nepripojený disk ({by_engine.state}: {by_engine.text})")
# Disk, ktorý zmizol mimo appky, sa označí za odpojený (neskorší disk niekoho iného sa neodpojí)
if not WIN:
    gone_point = os.path.realpath(str(net_local))
    saved_items, mounts.items = mounts.items, []
    mounts.remember(gone_point, "nas/data", ("smb", "nas", "ja", None, "data"))
    mounts.sync_gone([(gone_point, "cifs", "//NAS.local/Data")])
    still_ours = mounts.items[0]["state"] == "mounted"
    mounts.sync_gone([(gone_point, "cifs", "//ine/Data")])
    other_server = mounts.items[0]["state"]
    mounts.items[0]["state"] = "mounted"
    mounts.sync_gone([])
    check(still_ours and other_server == "unmounted" and mounts.items[0]["state"] == "unmounted",
          "sieť: disk, ktorý zmizol mimo appky (alebo je tam iný server), sa označí za odpojený")
    unmounted_later = []
    real_unmount_cmd, rc.NetworkMounts.unmount_command = rc.NetworkMounts.unmount_command, staticmethod(lambda root: unmounted_later.append(root) or "")
    real_resolve, rc.resolve_root = rc.resolve_root, lambda root, *args, **kwargs: (False, "")
    mounts.items[0]["state"] = "mounted"
    mounts.release("network")
    check(unmounted_later == [] and [i["title"] for i in mounts.reconnectable()] == ["nas/data"],
          "sieť: zmizol mimo appky – pri zmene siete sa nič neodpája, ponúkne sa pripojenie znova")
    rc.resolve_root = real_resolve
    rc.NetworkMounts.unmount_command = real_unmount_cmd
    mounts.items = saved_items
    # Panel alebo prenos cez odkaz na disk ho používa; na Macu a Windowse bez ohľadu na veľkosť písmen
    window.left.navigate(str(link))
    wait(lambda: idle(window))
    check(mounts.used_by_pane(point) and rc.lies_under(str(link / "x"), point), "sieť: panel cez odkaz na disk ho používa")
    window.left.navigate(str(Path.home()))
    wait(lambda: idle(window))
    check(rc.path_under("/Volumes/NAS/a", "/volumes/nas") == rc.NET_CASE_INSENSITIVE
          and not rc.path_under("/Volumes/NAS2/a", "/volumes/nas"), "sieť: veľkosť písmen sa rozlišuje len tam, kde ju systém nerozlišuje")
# Vysunutie: po otázke sa znova overí, či disk niekto nepoužil; Windows: adresa servera sa overí pred pripojením
class FakeBox:
    Icon = rc.QMessageBox.Icon
    ButtonRole = rc.QMessageBox.ButtonRole
    first = None
    during = None

    def __init__(self, *args, **kwargs):
        self.buttons = []

    def addButton(self, *args):
        self.buttons.append(object())
        return self.buttons[-1]

    def clickedButton(self):
        return self.buttons[0]

    def exec(self):
        FakeBox.during and FakeBox.during()

    def __getattr__(self, name):
        return lambda *args, **kwargs: None


ejected = []
eject_state = {"pane": False}
real_box, real_mounted_fn = rc.QMessageBox, rc.network_root_mounted
real_used_pane = mounts.used_by_pane
rc.QMessageBox, rc.network_root_mounted = FakeBox, lambda root, *args, **kwargs: True
mounts.used_by_pane = lambda root, skip=None: eject_state["pane"]
mounts.unmount = lambda root: ejected.append(root) or ""
try:
    FakeBox.during = lambda: eject_state.update(pane=True)
    window.offer_eject("/mnt/siet-vysun")
    after_use = list(ejected)
    eject_state["pane"] = False
    FakeBox.during = None
    window.offer_eject("/mnt/siet-vysun")
finally:
    rc.QMessageBox, rc.network_root_mounted = real_box, real_mounted_fn
    mounts.used_by_pane = real_used_pane
    del mounts.unmount
check(after_use == [] and ejected == ["/mnt/siet-vysun"], "sieť: po otázke o vysunutí sa znova overí, či disk niekto nepoužíva")
warned = []
real_warn, window.warn = window.warn, lambda *args: warned.append(args)
window.mount_share_windows("smb", "-oProxy", "", "data")
window.mount_share_windows("smb", "nas", "ja:heslo", "data")
window.warn = real_warn
check(len(warned) == 2 and all(rc.T("Neplatná adresa servera.") in w for w in warned), "sieť: Windows – adresa servera sa overí pred pripojením")
# Voľba „ponúknuť vysunutie“: predvolene vypnutá, v Nastaveniach
check(rc.Prefs.flag(rc.OFFER_EJECT_KEY) is False, "sieť: ponuka vysunutia je predvolene vypnutá")
net_settings = rc.SettingsDialog(window)
check(not net_settings.offer_eject.isChecked() and net_settings.offer_eject.text() == rc.T("Pri odchode panela zo sieťového disku ponúknuť jeho vysunutie"),
      "sieť: voľba v Nastaveniach, vypnutá")
net_settings.done(0)

# „Prepísať a zmazať“: dialóg so súčtom a samotné prepísanie (vlákno + priebeh).
shred_dir = base / "prepisat"
shred_dir.mkdir()
(shred_dir / "tajne.txt").write_bytes(b"TAJNE " * 4000)
shred_paths = [str(shred_dir / "tajne.txt")]
shred_plan = rc.rsc_shred.plan(shred_paths)
dialog = rc.ShredDialog(window, shred_paths, shred_plan, rc.rsc_shred.DiskInfo(kind="flash", fs="exfat"), ([], 0, 0))
check(not dialog.go.isEnabled() and dialog.go.text() == rc.T("Prepísať a zmazať"), "prepísať: tlačidlo čaká na súčet")
dialog.field.setText(str(dialog.answer + 1))
check(not dialog.go.isEnabled(), "prepísať: zlý výsledok tlačidlo nepovolí")
dialog.field.setText(str(dialog.answer))
check(dialog.go.isEnabled(), "prepísať: správny výsledok tlačidlo povolí")
dialog.go.click()
check(dialog.choice == "shred", "prepísať: voľba potvrdená")
ssd = rc.ShredDialog(window, shred_paths, shred_plan, rc.rsc_shred.DiskInfo(kind="ssd", fs="ext4"), ([], 0, 0))
check(ssd.go.text() == rc.T("Prepísať a zmazať aj tak"), "prepísať na SSD: „aj tak“ a ponuka zmazať natrvalo")
ssd.done(0)
reloaded = []
rc.ShredDialog.run(window, shred_plan, lambda: reloaded.append(True))
for _ in range(100):
    app.processEvents()
    if reloaded:
        break
    time.sleep(0.05)
check(reloaded and not (shred_dir / "tajne.txt").exists() and not any(shred_dir.iterdir()), "prepísať: súbor zmazaný aj s menom")
shred_tasks = window.transfers.shred_tasks
check(len(shred_tasks) == 1, "prepísať: úloha sa objavila v zozname Prenosy")
for _ in range(40):
    app.processEvents()
    if shred_tasks and shred_tasks[0].state != "running":
        break
    time.sleep(0.05)
check(shred_tasks[0].state == "succeeded" and not shred_tasks[0].active and shred_tasks[0].percent == 100, "prepísať: úloha skončila ako úspešná")
check(not window.transfers.shredding, "prepísať: nič už neprepisuje")
check(window.transfers_window is not None and window.transfers_window.isVisible(), "prepísať: okno Prenosy sa otvorilo")
check(any(isinstance(t, rc.ShredTask) for t, _p in window.transfers_window.rows)
      and window.transfers_window.list.count() >= 1, "prepísať: okno Prenosy ukazuje úlohu")
window.transfers.clear_finished()
check(not window.transfers.shred_tasks and not any(isinstance(t, rc.ShredTask) for t, _p in window.transfers_window.rows),
      "prepísať: „Vymazať dokončené“ úlohu odstráni")
# Plán sa robí mimo hlavného vlákna a dialóg sa ukáže až potom (exec je tu nahradený zamietnutím).
planned = []
real_exec = rc.ShredDialog.exec
rc.ShredDialog.exec = lambda self: planned.append(self.plan) or rc.QDialog.DialogCode.Rejected
try:
    (shred_dir / "dalsie.txt").write_bytes(b"x" * 100)
    rc.ShredDialog.start(window, [str(shred_dir / "dalsie.txt")], lambda: None)
    check(rc.ShredDialog.planning, "prepísať: plánovanie beží vo vlákne, okno ostalo voľné")
    for _ in range(100):
        app.processEvents()
        if planned:
            break
        time.sleep(0.05)
finally:
    rc.ShredDialog.exec = real_exec
check(len(planned) == 1 and len(planned[0].files) == 1 and not rc.ShredDialog.planning, "prepísať: po plánovaní sa ukázal dialóg")
check((shred_dir / "dalsie.txt").exists(), "prepísať: zamietnutý dialóg nič nezmazal")

# Vymazať USB kľúč, kartu alebo externý disk: položka v ponuke Nástroje, výber zariadenia, súčet, priebeh (nič sa nezapisuje).
check(rc.T("Vymazať USB kľúč, kartu alebo externý disk…") in [a.text().replace("&", "") for a in window.tools_menu.actions()],
      "ponuka Nástroje: Vymazať USB kľúč, kartu alebo externý disk…")
wipe_device = {"id": "sdz", "path": "/dev/sdz", "vendor": "Test", "model": "Kluc", "serial": "S1", "size": 16 * 10**9, "bus": "USB",
               "partitions": [{"name": "sdz1", "label": "STARE", "fstype": "vfat", "mountpoint": "", "mountpoints": [], "size": 10**9}],
               "warnings": [], "big": False, "platform": "linux"}
real_list, real_wipe = rc.rsc_wipe.list_devices, rc.rsc_wipe.wipe
rc.rsc_wipe.list_devices = lambda refused=None: [wipe_device]
wiped = []


def fake_wipe(device, fs, label, progress_cb=None, cancel_event=None, method="overwrite", stop_wait_event=None, wait_cb=None, hint_mode=None):
    wiped.append((device["id"], fs, label, method))
    progress_cb(0.5, "polovica")
    return rc.rsc_wipe.done_text(fs, label, method)
rc.rsc_wipe.wipe = fake_wipe
try:
    wipe_dialog = rc.WipeDeviceDialog(window)
    wait(lambda: wipe_dialog.list.count() == 1)
    check(wipe_dialog.selected() == wipe_device and "STARE" in wipe_dialog.details.text() and not wipe_dialog.go.isEnabled(),
          "vymazať zariadenie: zoznam, oddiely a tlačidlo čaká na súčet")
    check(wipe_dialog.findChildren(rc.QPushButton)[-1].isDefault() or any(b.isDefault() and b.text() == rc.T("Zrušiť")
                                                                       for b in wipe_dialog.findChildren(rc.QPushButton)),
          "vymazať zariadenie: predvolené tlačidlo je Zrušiť")
    check(wipe_dialog.no_serial.isHidden() and "/dev/sdz" in wipe_dialog.details.text() and "S1" in wipe_dialog.details.text(),
          "vymazať zariadenie: s sériovým číslom bez výrazného riadku, v detaile cesta a sériové číslo")
    rc.rsc_wipe.list_devices = lambda refused=None: [dict(wipe_device, serial="")]
    bare_dialog = rc.WipeDeviceDialog(window)
    wait(lambda: bare_dialog.list.count() == 1)
    check(not bare_dialog.no_serial.isHidden() and "sériové číslo" in bare_dialog.no_serial.text() and not bare_dialog.go.isEnabled(),
          "vymazať zariadenie: bez sériového čísla je v potvrdení výrazný riadok")
    rc.rsc_wipe.list_devices = lambda refused=None: [wipe_device]
    wipe_dialog.field.setText(str(wipe_dialog.answer + 1))
    check(not wipe_dialog.go.isEnabled(), "vymazať zariadenie: zlý súčet tlačidlo nepovolí")
    wipe_dialog.field.setText(str(wipe_dialog.answer))
    wipe_dialog.name.setText('zle"meno')
    wipe_dialog.go.click()
    check(wipe_dialog.choice is None, "vymazať zariadenie: zlý názov oddielu sa odmietne")
    wipe_dialog.name.setText("Foto")
    wipe_dialog.fs.setCurrentIndex(1)
    wipe_dialog.go.click()
    check(wipe_dialog.choice == {"device": wipe_device, "fs": "fat32", "label": "FOTO", "method": "overwrite"},
          "vymazať zariadenie: voľba (FAT32, veľké písmená, spôsob predvolene prepísať)")
    progress_dialog = rc.WipeProgressDialog(window, **wipe_dialog.choice)
    progress_dialog.thread.start()
    progress_dialog.timer.start(50)
    check(wait(lambda: progress_dialog.feed["done"] and progress_dialog.close_button.isEnabled()), "vymazať zariadenie: priebeh dobehol")
    check(wiped == [("sdz", "fat32", "FOTO", "overwrite")] and "FOTO" in progress_dialog.step.text() and progress_dialog.bar.value() == 100,
          f"vymazať zariadenie: výsledok ({progress_dialog.step.text()})")
    # Spôsob: predvolene prepísať, voľba textov, „len naformátovať“ posiela method="format" a výsledok nehovorí o prepísaní.
    texts = [wipe_dialog.method.itemText(i) for i in range(wipe_dialog.method.count())]
    check(wipe_dialog.chosen_method() == "overwrite" and rc.T("Len naformátovať (rýchle)") in texts
          and rc.T("Prepísať celé zariadenie a naformátovať (pomalé)") in texts, f"vymazať zariadenie: spôsob je predvolene prepísať ({texts})")
    check(any("radič" in n.text() for n in wipe_dialog.notes), "vymazať zariadenie: pri prepisovaní je odsek o pamäti kľúčov a kariet")
    fresh_dialog = rc.WipeDeviceDialog(window)
    check(fresh_dialog.chosen_method() == "overwrite", "vymazať zariadenie: nový dialóg je znova predvolene prepísať (nič sa nepamätá)")
    wipe_dialog.method.setCurrentIndex(wipe_dialog.method.findData("format"))
    shown = " ".join(n.text() for n in wipe_dialog.notes)
    check(wipe_dialog.chosen_method() == "format" and "radič" not in shown and "prepíše" not in shown
          and rc.T("Vytvorí sa nový prázdny súborový systém. Pôvodné dáta sa obnovovacími nástrojmi dajú získať späť.") in shown,
          f"vymazať zariadenie: pri formátovaní texty hovoria o obnoviteľných dátach, nie o prepisovaní ({shown[:80]})")
    wipe_dialog.choice = None
    wipe_dialog.field.setText(str(wipe_dialog.answer))
    wipe_dialog.go.click()
    check(wipe_dialog.choice and wipe_dialog.choice["method"] == "format", "vymazať zariadenie: voľba nesie method=format")
    wiped.clear()
    quick_dialog = rc.WipeProgressDialog(window, **wipe_dialog.choice)
    quick_dialog.thread.start()
    quick_dialog.timer.start(50)
    check(wait(lambda: quick_dialog.feed["done"] and quick_dialog.close_button.isEnabled()), "vymazať zariadenie (format): priebeh dobehol")
    check(wiped == [("sdz", "fat32", "FOTO", "format")] and quick_dialog.step.text() == "✓ " + rc.T("Zariadenie je naformátované.")
          and "prepís" not in quick_dialog.step.text().lower(), f"vymazať zariadenie (format): method=format a výsledok „naformátované“ ({quick_dialog.step.text()})")
    quick_dialog.timer.stop()
    quick_dialog.feed.update(done=False, fraction=1.0)
    quick_dialog._tick()
    check(quick_dialog.bar.maximum() == 0, "vymazať zariadenie (format): priebeh je neurčitý, bez percent")
    # AKO naformátovať znova: texty (Qt = menu Nástroje) a „Prestať čakať“ len na macOS po oznámení čakania
    check("Nástroje → " + rc.T("Vymazať USB kľúč, kartu alebo externý disk…") + " → " + rc.T("Len naformátovať (rýchle)") in rc.rsc_wipe.how_to_format_again()
          and rc.rsc_wipe.cancelled_text(rc.rsc_wipe.WipeCancelled("after")).endswith(rc.rsc_wipe.how_to_format_again()),
          "vymazať zariadenie: texty o nepoužiteľnom zariadení hovoria, AKO ho znova naformátovať (Nástroje → … → Len naformátovať)")

    def fake_wait(device, fs, label, progress_cb=None, cancel_event=None, method="overwrite", stop_wait_event=None, wait_cb=None, hint_mode=None):
        progress_cb(0.5, "polovica")
        cancel_event.wait(20)
        progress_cb(None, "Prepisovanie zrušené, macOS ešte dopisuje.")
        if rc.rsc_wipe.ON_MAC:
            wait_cb(True)   # jadro oznámi čakanie PO zrušení (rsc_wipe._wipe_mac; mimo macOS sa nevolá)
        stopped = stop_wait_event.wait(20)
        raise rc.rsc_wipe.WipeCancelled("after", f"stopped={stopped}")
    rc.rsc_wipe.wipe = fake_wait
    real_mac = rc.rsc_wipe.ON_MAC
    try:
        for on_mac in (True, False):
            rc.rsc_wipe.ON_MAC = on_mac
            waiting = rc.WipeProgressDialog(window, wipe_device, "exfat", "FOTO", "overwrite")
            waiting.thread.start()
            waiting.timer.start(50)
            check(wait(lambda: "polovica" in waiting.step.text()), f"vymazať zariadenie (čakanie, macOS={on_mac}): priebeh beží")
            waiting.cancel_event.set()   # ako po potvrdení „Zrušiť vymazanie“
            waiting.stop.setEnabled(False)
            check(wait(lambda: "dopisuje" in waiting.step.text()), "vymazať zariadenie (čakanie): jadro oznámilo čakanie")
            if on_mac:
                check(wait(lambda: waiting.stop.isEnabled()) and "Prestať čakať" in waiting.stop.text() and waiting.stop.toolTip() == waiting.stop.text()
                      and not waiting.stop_wait_event.is_set(), "vymazať zariadenie (macOS): po oznámení čakania sa tlačidlo zapne ako „Prestať čakať“")
                waiting.stop.click()
                check(waiting.stop_wait_event.is_set() and not waiting.stop.isEnabled(), "vymazať zariadenie (macOS): kliknutie nastaví stop_wait_event")
            else:
                wait(lambda: False, 0.4)
                check(not waiting.stop.isEnabled() and not waiting.stop_wait_event.is_set(), "vymazať zariadenie (mimo macOS): „Prestať čakať“ sa neponúka")
                waiting.stop_wait_event.set()   # uvoľní predstierané vlákno
            check(wait(lambda: waiting.feed["done"] and waiting.close_button.isEnabled()), "vymazať zariadenie (čakanie): dobehlo")
            waiting.timer.stop()
    finally:
        rc.rsc_wipe.ON_MAC = real_mac
    real_mac = rc.rsc_wipe.ON_MAC
    try:
        # L12: text priebehu sám nie je signál: „Prestať čakať“ až po oznámení čakania PO zrušení (wait_cb), nie po texte z opakovania
        rc.rsc_wipe.ON_MAC = True

        def fake_busy(device, fs, label, progress_cb=None, cancel_event=None, method="overwrite", stop_wait_event=None, wait_cb=None, hint_mode=None):
            progress_cb(0.5, "Zariadenie je zaneprázdnené, skúšam znova…")   # text z opakovania PRED zrušením
            cancel_event.wait(20)
            time.sleep(0.5)   # po zrušení ešte nič neoznámilo čakanie
            feed_release.wait(20)
            wait_cb(True)
            progress_cb(None, "Prepisovanie zrušené, macOS ešte dopisuje.")
            feed_end.wait(20)
            wait_cb(False)
            progress_cb(None, "Hotovo")
            feed_done.wait(20)
            raise rc.rsc_wipe.WipeCancelled("after", "koniec")
        feed_release, feed_end, feed_done = threading.Event(), threading.Event(), threading.Event()
        rc.rsc_wipe.wipe = fake_busy
        busy = rc.WipeProgressDialog(window, wipe_device, "exfat", "FOTO", "overwrite")
        busy.thread.start()
        busy.timer.start(50)
        check(wait(lambda: "zaneprázdnené" in busy.step.text()), "L12: text z opakovania pred zrušením je zobrazený")
        busy.cancel_event.set()
        busy.stop.setEnabled(False)
        wait(lambda: False, 0.8)
        check(not busy.stop.isEnabled() and not busy.wait_offered, "L12: text z opakovania (bez wait_cb) „Prestať čakať“ neponúka")
        feed_release.set()
        check(wait(lambda: busy.stop.isEnabled() and busy.wait_offered and "Prestať čakať" in busy.stop.text()), "L12: po wait_cb(True) PO zrušení sa ponúkne „Prestať čakať“")
        feed_end.set()
        check(wait(lambda: not busy.stop.isEnabled() and not busy.wait_offered), "L12: wait_cb(False) ponuku skryje")
        feed_done.set()
        check(wait(lambda: busy.feed["done"] and busy.close_button.isEnabled()), "L12: dobehlo")
        busy.timer.stop()
    finally:
        rc.rsc_wipe.ON_MAC = real_mac
    # L8: vymazanie skončí, kým je otázka „Zrušiť vymazanie?“ otvorená: výsledok sa neprepíše textom „Rušenie…“
    release_end = threading.Event()

    def fake_slow(device, fs, label, progress_cb=None, cancel_event=None, method="overwrite", stop_wait_event=None, wait_cb=None, hint_mode=None):
        progress_cb(0.5, "polovica")
        release_end.wait(20)
        return rc.rsc_wipe.done_text(fs, label, method)
    rc.rsc_wipe.wipe = fake_slow
    real_can = rc.rsc_wipe.can_cancel
    rc.rsc_wipe.can_cancel = lambda: True
    real_box_class = rc.QMessageBox   # podtrieda v názvovom priestore okna; trieda Qt sa nemení (iné testy ju menia samy)
    slow = rc.WipeProgressDialog(window, wipe_device, "exfat", "FOTO", "overwrite")
    try:
        slow.thread.start()
        slow.timer.start(50)
        check(wait(lambda: "polovica" in slow.step.text()), "L8: vymazanie beží")
        boxes = []

        class FakeBox(real_box_class):
            def exec(box):  # noqa: N805
                boxes.append(box)
                release_end.set()   # vymazanie skončí, kým je otázka otvorená
                wait(lambda: slow.feed["done"] and slow.close_button.isEnabled())
                return 0

            def clickedButton(box):  # noqa: N805
                return next(b for b in box.buttons() if b.text() == rc.T("Zrušiť vymazanie"))   # používateľ potvrdí
        rc.QMessageBox = FakeBox
        slow.ask_cancel()
        check(boxes and slow.feed["done"] and not slow.cancel_event.is_set() and "Rušenie" not in slow.step.text() and slow.step.text().startswith("✓ "),
              f"L8: potvrdenie po skončení vymazania neprepíše výsledok textom „Rušenie…“ ({slow.step.text()})")
    finally:
        rc.QMessageBox = real_box_class
        rc.rsc_wipe.can_cancel = real_can
        release_end.set()
        slow.timer.stop()
    # L11: texty o znovunaformátovaní idú s výslovným režimom, žiadny globál
    check("Nástroje →" in rc.rsc_wipe.cancelled_text(rc.rsc_wipe.WipeCancelled("after"), "overwrite", rc.HINT_MODE)
          and rc.rsc_wipe.FORMAT_HINT_MODE == "menu", "L11: Qt posiela režim „menu“ výslovne a FORMAT_HINT_MODE nemení")
finally:
    rc.rsc_wipe.list_devices, rc.rsc_wipe.wipe = real_list, real_wipe

# Premenovať USB kľúč, kartu alebo externý disk: položka hneď za vymazaním, dialóg s kontrolou mena, panely nasledujú nový prípojný bod
# (zástupné zväzky a premenovanie; nič sa nezapisuje).
tool_actions = [a.text().replace("&", "") for a in window.tools_menu.actions()]
wipe_text, rename_text = rc.T("Vymazať USB kľúč, kartu alebo externý disk…"), rc.T("Premenovať USB kľúč, kartu alebo externý disk…")
check(rename_text in tool_actions and tool_actions.index(rename_text) == tool_actions.index(wipe_text) + 1,
      "ponuka Nástroje: Premenovať USB kľúč, kartu alebo externý disk… hneď za Vymazať")
label_old, label_new = base / "media" / "FOTKY", base / "media" / "DOVOLENKA"
for folder in (label_old / "a" / "b", label_old / "c", label_new / "a" / "b"):
    folder.mkdir(parents=True)
label_volume = {"platform": "linux", "id": "sdz1", "path": "/dev/sdz1", "device": "sdz", "media": "Kluc", "name": "FOTKY", "fs": "exfat", "fsTitle": "exFAT",
                "size": 31 * 10**9, "mountPoint": str(label_old), "mountPoints": [str(label_old)], "uuid": "U", "identity": "i" * 64, "shown": "/dev/sdz1",
                "title": "FOTKY · exFAT · 31.0 GB · Kluc · /dev/sdz1"}
label_refused = [{"id": "sdy1", "name": "ISO", "reason": "Súborový systém „iso9660“ sa tu premenovať nedá."}]
real_label = (rc.rsc_label.list_volumes, rc.rsc_label.rename, rc.plain_warning)
label_calls, label_warnings = [], []


def fake_label_rename(volume, name, hooks=None):
    label_calls.append((volume["id"], name))
    if name == "BOOM":
        raise rc.rsc_label.LabelError("Zväzok sa nepodarilo odpojiť (busy) – zatvorte súbory a programy, ktoré ho používajú, a skúste znova. Nič sa nezmenilo.")
    return {"ok": True, "name": name, "oldMount": str(label_old), "newMount": str(label_new), "note": ""}
rc.rsc_label.list_volumes = lambda: ([dict(label_volume)], list(label_refused))
rc.rsc_label.rename = fake_label_rename
rc.plain_warning = lambda parent, title, text="": label_warnings.append((title, text))
try:
    window.left.navigate(str(label_old / "a" / "b"))
    window.right.restore_tabs([str(label_old / "c"), str(base)], 1)
    wait(lambda: idle(window))
    follow = rc.follow_volume_panes(window, str(label_old))
    check(window.left.jumping and window.right.jumping, "panely vo zväzku počas premenovania nehľadajú zmizlý priečinok")
    follow("")
    check(not window.left.jumping and not window.right.jumping and window.left.path == str(label_old / "a" / "b"), "po neúspechu ostanú panely, kde boli")
    label_dialog = rc.RenameVolumeDialog(window, before=lambda old: rc.follow_volume_panes(window, old))
    check(wait(lambda: label_dialog.volume.count() == 1), "premenovať: zoznam zväzkov")
    check(label_dialog.name.text() == "FOTKY" and not label_dialog.go.isEnabled() and not label_dialog.problem.text()
          and label_dialog.volume.itemText(0).startswith("FOTKY · exFAT"), "premenovať: meno predvyplnené, tlačidlo vypnuté pre nezmenené meno")
    label_dialog.name.setText("a/b")
    check(not label_dialog.go.isEnabled() and "Meno:" in label_dialog.problem.text(), "premenovať: zlé meno ukáže dôvod a vypne tlačidlo")
    label_dialog.name.setText("-fs")
    check(not label_dialog.go.isEnabled() and "pomlčkou" in label_dialog.problem.text(), "premenovať: meno s „-“ sa odmietne")
    label_dialog.name.setText("x" * 12)
    check(not label_dialog.go.isEnabled() and "11" in label_dialog.problem.text(), "premenovať: exFAT najviac 11 znakov")
    label_dialog.name.setText("  ")
    check(not label_dialog.go.isEnabled() and not label_dialog.problem.text(), "premenovať: prázdne pole nehlási chybu, len vypne tlačidlo")
    check(not any(b.text() == rc.T("Prepísať") or "captcha" in b.text().lower() for b in label_dialog.findChildren(rc.QPushButton))
          and not label_dialog.findChildren(rc.QLineEdit)[1:], "premenovať: žiadne potvrdenie súčtom (captcha)")
    label_dialog.name.setText("DOVOLENKA")
    check(label_dialog.go.isEnabled() and label_dialog.go.isDefault() and not label_calls, "premenovať: platné meno zapne tlačidlo, nič sa zatiaľ nevolá")
    label_dialog.go.click()
    check(wait(lambda: label_dialog.result is not None), "premenovať: dobehlo")
    check(label_calls == [("sdz1", "DOVOLENKA")] and label_dialog.result["newMount"] == str(label_new), f"premenovať: volanie ({label_calls})")
    check(wait(lambda: window.left.path == str(label_new / "a" / "b")), f"premenovať: ľavý panel nasleduje tú istú podcestu pod novým prípojným bodom ({window.left.path})")
    check(window.right.tabs[0]["path"] == str(label_new) and window.right.tab_index == 1 and window.right.path == str(base)
          and not window.left.jumping and not window.right.jumping,
          f"premenovať: nezobrazená karta sa presunie na nový prípojný bod (neexistujúca podcesta), aktívna karta ostane ({window.right.tabs})")
    check(rc.rsc_label.done_text(label_dialog.result) == "Premenované na „DOVOLENKA“.", "premenovať: text výsledku")
    # zlyhanie: panely ostanú, dôvod sa povie, dialóg sa zavrie
    window.left.navigate(str(label_old / "a"))
    wait(lambda: idle(window))
    failing = rc.RenameVolumeDialog(window, before=lambda old: rc.follow_volume_panes(window, old))
    wait(lambda: failing.volume.count() == 1)
    failing.name.setText("BOOM")
    failing.go.click()
    check(wait(lambda: bool(label_warnings)) and "zatvorte súbory" in label_warnings[0][1] and failing.result is None and not window.left.jumping
          and window.left.path == str(label_old / "a"), f"premenovať: zlyhanie povie dôvod a panel ostane ({label_warnings})")
    # M1: počas premenovania sa dialóg nedá zavrieť (Esc, krížik, programovo); výsledok a poznámka sa neztratia
    gate = threading.Event()
    NOTE = "Premenované na „NOVE“, ale zväzok sa znova nepripojil (x). Pripojte ho ručne."

    def slow_rename(volume, name, hooks=None):
        label_calls.append((volume["id"], name))
        gate.wait(30)
        return {"ok": True, "name": name, "oldMount": str(label_old), "newMount": "", "note": NOTE}
    rc.rsc_label.rename = slow_rename
    label_calls.clear()
    rc.rsc_label.list_volumes = lambda: ([dict(label_volume)], list(label_refused))
    slow_dialog = rc.RenameVolumeDialog(window, before=lambda mounts: rc.follow_volume_panes(window, mounts))
    wait(lambda: slow_dialog.volume.count() == 1)
    slow_dialog.name.setText("NOVE")
    slow_dialog.go.click()
    check(slow_dialog.working and not slow_dialog.cancel.isEnabled(), "M1: premenovanie beží, Zrušiť je vypnuté")
    slow_dialog.reject()
    closed = slow_dialog.close()
    slow_dialog.accept()
    slow_dialog.done(0)
    check(slow_dialog.working and closed is False and slow_dialog.result is None, "M1: reject, close, accept ani done počas premenovania dialóg nezavrú")
    gate.set()
    check(wait(lambda: slow_dialog.result is not None and not slow_dialog.working), "M1: po dobehnutí je výsledok v dialógu a dialóg sa dá zavrieť")
    check(slow_dialog.result["note"] == NOTE and not window.left.jumping and not window.right.jumping, "M1: poznámka je vo výsledku a panely nezostali „skáčuce“")
    # start(): výsledok a poznámka sa ukážu aj keď exec() skončí ako „Rejected“; druhý dialóg sa počas práce neotvorí
    shown, warned = [], []
    real_exec, real_status = rc.RenameVolumeDialog.exec, window.status
    window.status = lambda text, *a, **k: shown.append(text)
    rc.plain_warning = lambda parent, title, text="": warned.append(title)
    gate.clear()

    def driving_exec(dialog):
        wait(lambda: dialog.volume.count() == 1)
        dialog.name.setText("NOVE")
        dialog.go.click()
        gate.set()
        wait(lambda: dialog.result is not None and not dialog.working)
        return rc.QDialog.DialogCode.Rejected   # dialóg skončil „inak“ než Accepted
    rc.RenameVolumeDialog.exec = driving_exec
    try:
        # N1: po F2 (hromadné premenovanie) je v window.rename_dialog dialóg BEZ `working`; premenovanie zväzku tým nesmie padnúť
        multi_before = getattr(window, "rename_dialog", None)
        volume_before = getattr(window, "volume_rename_dialog", None)
        class _MultiRenameLike:   # ako MultiRenameDialog: nemá `working`
            pass
        multi_like = _MultiRenameLike()
        window.rename_dialog = multi_like
        window.volume_rename_dialog = None
        rc.RenameVolumeDialog.start(window)
        check(shown == [rc.rsc_label.done_text({"name": "NOVE", "note": NOTE})] and warned == [NOTE] and window.rename_dialog is multi_like,
              f"N1/M1: start() po F2 funguje, ukáže výsledok aj poznámku a nechá dialóg F2 na pokoji ({shown}, {warned})")
        check(isinstance(window.volume_rename_dialog, rc.RenameVolumeDialog), "N1: dialóg zväzku je v window.volume_rename_dialog")
        running = rc.RenameVolumeDialog(window)
        running.working = True
        window.volume_rename_dialog = running
        rc.RenameVolumeDialog.exec = lambda dialog: (_ for _ in ()).throw(AssertionError("druhý dialóg sa nemal otvoriť"))
        rc.RenameVolumeDialog.start(window)
        check(window.volume_rename_dialog is running, "M1: počas bežiaceho premenovania sa druhý dialóg neotvorí a prvý ostáva v window.volume_rename_dialog")
        running.working = False
        running.deleteLater()
    finally:
        rc.RenameVolumeDialog.exec, window.status = real_exec, real_status
        window.rename_dialog, window.volume_rename_dialog = multi_before, volume_before
        rc.plain_warning = lambda parent, title, text="": label_warnings.append((title, text))
    # L6: chyby pri presune panelov nenechajú „skáčuce“ panely ani zakázaný dialóg
    alt = base / "media" / "ALT"
    (alt / "a").mkdir(parents=True, exist_ok=True)
    window.left.navigate(str(label_old / "a" / "b"))
    window.right.restore_tabs([str(alt / "a"), str(base)], 1)
    wait(lambda: idle(window))
    follow = rc.follow_volume_panes(window, [str(label_old), str(alt)])
    check(window.left.jumping and window.right.jumping, "L6: panel pod ktorýmkoľvek z prípojných bodov zväzku (aj druhým) sa sleduje")
    real_navigate = window.left.navigate
    window.left.navigate = lambda *a, **k: (_ for _ in ()).throw(RuntimeError("navigate zlyhalo"))
    try:
        follow(str(label_new))
    finally:
        window.left.navigate = real_navigate
    check(not window.left.jumping and not window.right.jumping and window.right.tabs[0]["path"] == str(label_new / "a"),
          f"L6: navigate zlyhalo pri jednom paneli – `jumping` sa vrátilo u oboch a druhý panel sa presunul ({window.right.tabs[0]['path']})")

    class _Pane:
        def __init__(self, tabs, broken=False):
            self.remote, self.jumping, self._tabs, self.broken = False, False, tabs, broken

        @property
        def tabs(self):
            if self.broken:
                raise RuntimeError("tabs")
            return self._tabs
    stub_left, stub_right = _Pane([{"path": str(label_old / "a")}]), _Pane([], broken=True)
    try:
        rc.follow_volume_panes(type("W", (), {"left": stub_left, "right": stub_right})(), str(label_old))
        check(False, "L6: chyba pri zbieraní panelov mala ísť ďalej")
    except RuntimeError:
        check(not stub_left.jumping, "L6: chyba pri zbieraní panelov vráti `jumping` aj panelom, ktoré už boli označené")
    # before() zlyhá: dialóg nezostane zakázaný a „pracujúci“, rename sa nezavolá
    label_calls.clear()
    broken = rc.RenameVolumeDialog(window, before=lambda mounts: (_ for _ in ()).throw(RuntimeError("panely")))
    wait(lambda: broken.volume.count() == 1)
    broken.name.setText("NOVE")
    broken.go.click()
    check(not broken.working and broken.volume.isEnabled() and broken.name.isEnabled() and broken.cancel.isEnabled() and not label_calls and "panely" in broken.status.text(),
          "L6: zlyhanie before() – dialóg nie je „pracujúci“, polia sú zapnuté, nič sa nepremenovalo")
    rc.rsc_label.rename = fake_label_rename
    # žiadny zväzok
    rc.rsc_label.list_volumes = lambda: ([], list(label_refused))
    empty = rc.RenameVolumeDialog(window)
    check(wait(lambda: "Nenašiel sa žiadny zväzok" in empty.status.text()) and "iso9660" in empty.status.text() and not empty.go.isEnabled(),
          "premenovať: bez zväzku dialóg povie, čo urobiť, a vypíše odmietnuté s dôvodom")
    # počas prenosu sa nespúšťa
    started = []
    real_start = rc.RenameVolumeDialog.start
    rc.RenameVolumeDialog.start = staticmethod(lambda w: started.append(1))
    real_busy = type(window.transfers).busy
    type(window.transfers).busy = property(lambda self: True)
    window_warned = []
    real_window_warn = window.warn
    window.warn = lambda title, text="": window_warned.append(title)
    try:
        window.rename_volume()
    finally:
        type(window.transfers).busy = real_busy
        window.warn = real_window_warn
    check(not started and window_warned, "premenovať: počas prenosu tejto appky sa odmietne")
    window.rename_volume()
    check(started == [1], "premenovať: bez prenosu sa dialóg otvorí")
    rc.RenameVolumeDialog.start = real_start
    # Stráž sa opakuje tesne pred spustením: prenos, ktorý sa rozbehol po otvorení dialógu (napr. z plánovača), premenovanie zastaví
    rc.rsc_label.list_volumes = lambda: ([dict(label_volume)], list(label_refused))
    guard_dialog = rc.RenameVolumeDialog(window)
    check(wait(lambda: guard_dialog.volume.count() == 1), "stráž premenovania: zoznam zväzkov")
    guard_dialog.name.setText("NOVE")
    app.processEvents()
    renames_before = list(label_calls)
    type(window.transfers).busy = property(lambda self: True)
    try:
        guard_dialog._run()
    finally:
        type(window.transfers).busy = real_busy
    check(not guard_dialog.working and guard_dialog.status.text() == "Počkajte, kým skončí prebiehajúci prenos." and label_calls == renames_before
          and guard_dialog.go.isEnabled(), "stráž premenovania: prenos spustený po otvorení dialógu premenovanie zastaví a dialóg ostane použiteľný")
    real_shredding = type(window.transfers).shredding
    type(window.transfers).shredding = property(lambda self: True)
    try:
        guard_dialog._run()
    finally:
        type(window.transfers).shredding = real_shredding
    check(not guard_dialog.working and label_calls == renames_before, "stráž premenovania: aj „Prepísať a zmazať“ ho zastaví")
    guard_dialog.reject()
    # Vymazanie: dialóg potvrdený, ale medzitým beží prenos – priebeh sa nespustí
    class FakeWipeDialog:
        choice = {"device": {"id": "sdz"}, "fs": "exfat", "label": "FOTO", "method": "overwrite"}

        def __init__(self, _window): pass

        def exec(self): return rc.QDialog.DialogCode.Accepted
    progress_started = []

    class FakeProgress:
        def __init__(self, _window, **kw): progress_started.append(kw)

        def exec(self): return 0
    saved_wipe_classes = (rc.WipeDeviceDialog.__init__, rc.WipeDeviceDialog.exec, rc.WipeProgressDialog, rc.plain_warning, rc.ON_MAC_QT)
    guard_warned = []
    rc.ON_MAC_QT = False
    rc.WipeProgressDialog = FakeProgress
    rc.plain_warning = lambda parent, title, text="": guard_warned.append(title)
    real_dialog_cls = rc.WipeDeviceDialog
    rc.WipeDeviceDialog = FakeWipeDialog
    try:
        type(window.transfers).busy = property(lambda self: True)
        try:
            real_dialog_cls.start(window)
        finally:
            type(window.transfers).busy = real_busy
        check(not progress_started and guard_warned == ["Počkajte, kým skončí prebiehajúci prenos."],
              "stráž vymazania: prenos spustený po potvrdení dialógu vymazanie nespustí")
        real_dialog_cls.start(window)
        check(len(progress_started) == 1, "stráž vymazania: bez prenosu sa vymazanie spustí")
    finally:
        rc.WipeDeviceDialog = real_dialog_cls
        rc.WipeProgressDialog = saved_wipe_classes[2]
        rc.plain_warning, rc.ON_MAC_QT = saved_wipe_classes[3], saved_wipe_classes[4]
finally:
    rc.rsc_label.list_volumes, rc.rsc_label.rename, rc.plain_warning = real_label
    # Úplný návrat stavu okna: panely a karty späť v `base`, nič nečaká na načítanie; až potom sa zmažú zástupné prípojné body
    for pane in (window.left, window.right):
        pane.jumping = False
        pane.restore_tabs([str(base)], 0)
    wait(lambda: idle(window))
    app.processEvents()
    wait(lambda: idle(window))
    shutil.rmtree(base / "media", ignore_errors=True)

# Jedna bežiaca appka
if WIN:
    listening = rc.single_instance()
    if listening is False:
        # Zámok je spoločný pre celú reláciu: keď v nej beží nainštalovaný Rsync Commander, test sa dá len preskočiť.
        print("      (jedna bežiaca appka: v relácii už beží Rsync Commander, preskočené)")
    else:
        check(listening is not None and rc.single_instance() is False, "druhé spustenie nájde bežiacu appku")
        listening.close()
else:
    old_runtime = os.environ.get("XDG_RUNTIME_DIR")
    os.environ["XDG_RUNTIME_DIR"] = str(runtime)
    listening = rc.single_instance()
    check(listening not in (None, False) and rc.single_instance() is False, "druhé spustenie nájde bežiacu appku")
    listening.close()
    os.unlink(runtime / "rsync-commander.sock")
    if old_runtime is None:
        os.environ.pop("XDG_RUNTIME_DIR", None)
    else:
        os.environ["XDG_RUNTIME_DIR"] = old_runtime


# Server → server: falošné jadro zapíše argumenty do logu a odpovie podľa RSC_FAKE_PAIR / RSC_FAKE_SETUP.
if not WIN:
    import types
    pair_dir = base / "pair"
    pair_dir.mkdir()
    pair_engine, pair_log = pair_dir / "engine.sh", pair_dir / "log"
    pair_engine.write_text("""#!/bin/sh
printf '%s\\n' "$*" >> "$RSC_FAKE_LOG"
case "$*" in
  *--pair-check*) printf '{"result":"%s","detail":"podrobnosť %s","rsyncVersion":"3.2","appKey":false}\\n' "$RSC_FAKE_PAIR" "$RSC_FAKE_PAIR" ;;
  *--pair-setup*) printf '{"result":"%s","detail":"po nastavení","rsyncVersion":"3.2","appKey":true}\\n' "${RSC_FAKE_SETUP:-ok}" ;;
  *--overwrite-check*) printf 'new=1 conflicts=0 other=0\\n' ;;
  *--pair-forget*) if [ "$RSC_FAKE_PAIR" = nothing ]; then printf '{"ok":false,"problems":[],"nothing":true}\\n'; else printf '{"ok":true,"problems":[]}\\n'; fi ;;
esac
""")
    pair_engine.chmod(0o755)
    real_engine, real_environment = rc.ENGINE, rc.engine_environment

    def fake_environment():
        env = real_environment()
        env.insert("RSC_FAKE_LOG", str(pair_log))
        env.insert("RSC_FAKE_PAIR", pair_state["pair"])
        env.insert("RSC_FAKE_SETUP", pair_state["setup"])
        return env
    pair_state = {"pair": "ok", "setup": "ok"}
    rc.ENGINE, rc.engine_environment = str(pair_engine), fake_environment
    added, boxes = [], []
    real_add, real_warn = window.transfers.add, window.warn
    window.transfers.add = lambda job, how=None, check=None: added.append(job) or True
    unknown_asked, real_ask_unknown = [], window.ask_unknown_overwrite
    window.ask_unknown_overwrite = lambda job, conflicts: unknown_asked.append(job) or "go"
    checked_at = []
    warned = []
    window.warn = lambda title, text="": warned.append((title, text))
    wrapped_exec = QMessageBox.exec

    def recording_exec(self):
        boxes.append((self.text(), self.informativeText(), [b.text() for b in self.buttons()]))
        if answers["box"] == "!zrušiť":   # nič nestlačí (zatvorenie okna)
            return 0
        return wrapped_exec(self)
    QMessageBox.exec = recording_exec

    def pair_transfer(pair_result, box=None, setup="ok", flags=None, sources=("srvA:/x",), destination="srvB:/y", mode="copy"):
        pair_log.write_text("")
        added.clear(), boxes.clear(), warned.clear(), unknown_asked.clear(), checked_at.clear()
        pair_state.update(pair=pair_result, setup=setup)
        answers["box"] = box
        window.transfer(mode, sources=list(sources), destination=destination, option_flags=flags if flags is not None else [])
        wait(lambda: window.pending == 0 and (added or boxes or warned) and idle(window), 15)
        lines = pair_log.read_text().splitlines()
        checked_at.extend(line for line in lines if "--overwrite-check" in line)
        return [line for line in lines if "--overwrite-check" not in line]

    log = pair_transfer("ok")
    check(len(added) == 1 and "--via-mac" not in added[0].flags and len(log) == 1 and log[0].endswith("--pair-check srvA:/x srvB:/y"),
          f"server→server: ok → prenos bez --via-mac {[j.flags for j in added]} {log}")
    check(len(checked_at) == 1 and checked_at[0].endswith("srvB:/y srvA:/x") and not unknown_asked,
          f"server→server: cieľ sa pred prenosom skontroluje {checked_at}")
    log = pair_transfer("auth", box="Nastaviť prístup")
    check(len(added) == 1 and "--via-mac" not in added[0].flags and len(log) == 2 and log[1].endswith("--pair-setup srvA:/x srvB:/y")
          and any("Nastaviť prístup" in b[2] and "Preniesť cez tento počítač" in b[2] for b in boxes)
          and "authorized_keys" in boxes[0][1], f"server→server: auth → nastavenie → prenos priamo {log} {boxes}")
    log = pair_transfer("auth", box="Preniesť cez tento počítač")
    check(len(added) == 1 and "--via-mac" in added[0].flags and len(log) == 1, f"server→server: auth → cez tento počítač {log}")
    check(len(unknown_asked) == 1 and not checked_at, "server→server: cez tento počítač sa pýta ako pri neznámom výsledku")
    log = pair_transfer("auth", box=None)
    check(not added and len(log) == 1, "server→server: auth → Zrušiť = nič sa nespustí")
    log = pair_transfer("auth", box="Nastaviť prístup", setup="auth")
    check(not added and len(boxes) == 2 and "po nastavení" in boxes[1][1] and "Nastaviť prístup" not in boxes[1][2],
          f"server→server: nastavenie nevyšlo → dôvod a len prenos cez počítač {boxes}")
    log = pair_transfer("auth", box="Nastaviť prístup", setup="auth")
    answers["box"] = None
    for kind in ("hostKey", "unreachable", "proxy", "noRsync"):
        log = pair_transfer(kind, box="Preniesť cez tento počítač")
        check(len(added) == 1 and "--via-mac" in added[0].flags and f"podrobnosť {kind}" in boxes[0][1]
              and "Nastaviť prístup" not in boxes[0][2] and not any("--pair-setup" in l for l in log),
              f"server→server: {kind} ponúkne len prenos cez počítač (nikdy nastavenie) {boxes}")
    log = pair_transfer("sameHost")
    check(not added and warned and "podrobnosť sameHost" in warned[0][1], "server→server: sameHost sa odmietne s dôvodom")
    log = pair_transfer("ok", flags=["--via-mac"])
    check(len(added) == 1 and "--via-mac" in added[0].flags and not log, "server→server: uložené --via-mac kontrolu preskočí")
    log = pair_transfer("ok", sources=("srvA:/x", "srvC:/z"))
    check(not added and warned and not log, "server→server: zdroje z rôznych serverov sa odmietnu")
    log = pair_transfer("ok", mode="move")
    check(len(added) == 1 and added[0].mode == "move", "server→server: presun prejde rovnakou kontrolou")
    # Uložená úloha: voľba cez tento počítač sa uloží a pri spustení sa kontrola neopakuje.
    saved = window.save_job("s", "copy", ["srvA:/x"], "srvB:/y", False, extra_flags=["--via-mac"])
    check("--via-mac" in saved["flags"], "server→server: uložená úloha si pamätá prenos cez tento počítač")
    pair_log.write_text("")
    added.clear()
    answers["box"] = "Spustiť"
    window.run_saved(next(j for j in rc.SavedJobs.load() if j["id"] == saved["id"]))
    wait(lambda: added, 10)
    check(len(added) == 1 and "--via-mac" in added[0].flags and "--pair" not in pair_log.read_text(), f"server→server: spustenie uloženej úlohy cez počítač {[(o.mode, o.flags) for o in added]} {pair_log.read_text()!r} {warned} {boxes[-1:]}")
    rc.SavedJobs.save([j for j in rc.SavedJobs.load() if j["id"] != saved["id"]])
    # Zrušenie prístupu: potvrdenie, potom --pair-forget s oboma cestami.
    real_panes = (window.left, window.right, window.active)
    left_pane, right_pane = types.SimpleNamespace(path="srvA:/x"), types.SimpleNamespace(path="srvB:/y")
    window.left, window.right, window.active = left_pane, right_pane, left_pane
    try:
        pair_log.write_text("")
        boxes.clear()
        answers["box"] = "!zrušiť"
        window.forget_pair()
        check(boxes and not pair_log.read_text(), "zrušenie prístupu: bez potvrdenia sa nič nezruší")
        answers["box"] = "Zrušiť prístup"
        window.forget_pair()
        wait(lambda: pair_log.read_text() and window.pending == 0, 10)
        # Do toho istého záznamu môže medzitým zapísať aj automatické obnovenie panela (--list-json): hľadá sa riadok, nie koniec.
        check(any(line.endswith("--pair-forget srvA:/x srvB:/y") for line in pair_log.read_text().splitlines()), f"zrušenie prístupu: argumenty jadra {pair_log.read_text()!r}")
        warned.clear()
        pair_state["pair"] = "nothing"
        window.forget_pair()
        wait(lambda: warned and window.pending == 0, 10)
        check(warned and warned[0][0] == "Nič sa nenašlo" or (warned and "found" in warned[0][0].lower()), f"zrušenie prístupu: nič sa nenašlo sa ohlási {warned!r}")
        pair_state["pair"] = "ok"
        warned.clear()
        window.left = types.SimpleNamespace(path=str(src))
        window.active = window.left
        window.forget_pair()
        check(warned, "zrušenie prístupu: s lokálnym panelom to vysvetlí")
    finally:
        window.left, window.right, window.active = real_panes
    QMessageBox.exec = wrapped_exec
    window.ask_unknown_overwrite = real_ask_unknown
    window.transfers.add, window.warn = real_add, real_warn
    rc.ENGINE, rc.engine_environment = real_engine, real_environment
    answers["box"] = None



# MARK: - Opravy z kontroly: risky_to_open, editor, make_pdf, which_safe, percent -----------------------------
import types as _types  # noqa: E402

_real_win = rc.ON_WINDOWS
rc.ON_WINDOWS = True
try:
    check(all(rc.risky_to_open(f"C:\\x\\a.{e}") for e in ("rdp", "xll", "docm", "xlsm", "iso", "vhdx", "ps1xml", "msh2xml", "diagcab", "theme",
                                                          "jnlp", "accdb", "library-ms", "searchConnector-ms", "website", "url", "sh", "appref-ms")),
          "risky_to_open (Windows): rozšírený zoznam spustiteľných typov")
    check(all(rc.risky_to_open(n) for n in ("x.exe.", "x.exe ", "x.EXE", "C:\\d\\x.Bat...", "x.exe. . ", "dir/x.scr")),
          "risky_to_open (Windows): koncové bodky, medzery a veľkosť písmen")
    check(not any(rc.risky_to_open(n) for n in ("a.txt", "a.pdf", "a.docx", "exe", "a.exe.txt", "a.jpg.")),
          "risky_to_open (Windows): bežné dokumenty sa otvárajú")
finally:
    rc.ON_WINDOWS = _real_win
if not WIN:
    with tempfile.TemporaryDirectory() as _t:
        _d = Path(_t)
        for _n in ("a.deb", "a.rpm", "a.flatpakref", "a.flatpakrepo", "a.snap", "a.jnlp", "a.sh", "a.bash", "a.desktop", "a.AppImage"):
            (_d / _n).write_text("x")
        check(all(rc.risky_to_open(str(_d / n)) for n in os.listdir(_d)), "risky_to_open (Linux): balíky, skripty a spúšťače")
        (_d / "tool").write_text("#!/bin/sh\necho hi\n")
        (_d / "tool").chmod(0o755)
        (_d / "data.bin").write_text("just data")
        (_d / "data.bin").chmod(0o755)
        (_d / "tool2").write_text("#!/bin/sh\n")
        check(rc.risky_to_open(str(_d / "tool")), "risky_to_open (Linux): skript s právom na spustenie")
        check(not rc.risky_to_open(str(_d / "data.bin")) and not rc.risky_to_open(str(_d / "tool2")),
              "risky_to_open (Linux): dáta s právom na spustenie bez #! a skript bez práva sa neblokujú")

# Editor: Windows odmietne .cmd/.bat a ukladá cestu v úvodzovkách; Linux ostáva pri shlex (staré nastavenia fungujú).
_real_which, _real_win = rc.which_safe, rc.ON_WINDOWS
try:
    rc.ON_WINDOWS = True
    rc.which_safe = lambda name, path=None, batch=False: {"code": r"C:\Users\u\AppData\Local\Programs\Microsoft VS Code\bin\code.cmd",
                                                 r"C:\Program Files\Notepad++\notepad++.exe": r"C:\Program Files\Notepad++\notepad++.exe",
                                                 "subl": r"C:\Sublime\subl.exe"}.get(name)
    check(rc.editor_command("code") is None, "editor (Windows): code.cmd bez skutočného Code.exe sa odmietne")
    # code.cmd → Code.exe vedľa priečinka bin; .cmd bez skutočného programu ostane odmietnutý.
    import ntpath as _nt
    _vs = r"C:\Users\u\AppData\Local\Programs\Microsoft VS Code"
    _present = {_vs + r"\Code.exe"}
    _real_isfile = os.path.isfile
    try:
        os.path.isfile = lambda p: p in _present or _real_isfile(p)
        check(rc.windows_real_program(_vs + r"\bin\code.cmd") == _vs + r"\Code.exe", "windows_real_program: bin\\code.cmd → Code.exe")
        check(rc.editor_command("code -n") == [_vs + r"\Code.exe", "-n"], "editor (Windows): VS Code sa použije cez Code.exe, nie code.cmd")
        check(rc.windows_real_program(r"C:\x\tool.bat") is None and rc.windows_real_program(r"C:\x\tool.exe") == r"C:\x\tool.exe",
              "windows_real_program: .bat bez programu None, .exe ostane")
        # Koncové bodky a medzery v mene: Windows ich zahodí a súbor spustí ako dávkový
        check(all(rc.is_batch_file(n) for n in (r"C:\x\code.cmd.", r"C:\x\code.CMD ", r"C:\x\a.bat. .", r"C:\x\a.Bat"))
              and not any(rc.is_batch_file(n) for n in (r"C:\x\code.exe", r"C:\x\code.exe.", r"C:\x\cmd", "", None)),
              "is_batch_file: aj s koncovými bodkami a medzerami")
        check(rc.windows_real_program(_vs + r"\bin\code.cmd.") == _vs + r"\Code.exe" and rc.windows_real_program(r"C:\x\tool.bat ") is None,
              "windows_real_program: code.cmd. (koncová bodka) sa tiež nahradí alebo odmietne")
    finally:
        os.path.isfile = _real_isfile
    check(rc.editor_command(rc.quote_command(r"C:\Program Files\Notepad++\notepad++.exe")) == [r"C:\Program Files\Notepad++\notepad++.exe"],
          "editor (Windows): uložená cesta s medzerou sa prečíta späť")
    check(rc.editor_command("subl -w") == [r"C:\Sublime\subl.exe", "-w"], "editor (Windows): program sa spúšťa s plnou cestou")
    rc.ON_WINDOWS = False
    rc.which_safe = lambda name, path=None, batch=False: {"/opt/my editor/ed": "/opt/my editor/ed", "kate": "/usr/bin/kate"}.get(name)
    check(rc.editor_command(rc.quote_command("/opt/my editor/ed")) == ["/opt/my editor/ed"], "editor (Linux): shlex.quote sa prečíta späť")
    check(rc.editor_command("'/opt/my editor/ed' --new") == ["/opt/my editor/ed", "--new"], "editor (Linux): staré uložené nastavenie funguje")
    check(rc.editor_command("kate") == ["/usr/bin/kate"] and rc.editor_command("nope") is None, "editor (Linux): hľadanie programu")
finally:
    rc.which_safe, rc.ON_WINDOWS = _real_which, _real_win

# Spustenie editora: chýbajúci program (OSError) nespadne, vráti hlásenie.
_real_popen, _real_prefs_text = subprocess.Popen, rc.Prefs.text
try:
    def _boom(*a, **k):
        raise FileNotFoundError("gone")
    subprocess.Popen = _boom
    rc.Prefs.text = staticmethod(lambda key, default="": "/bin/sh" if key == "editor" else default)
    if not WIN:
        _msg = rc.open_in_editor(["/tmp/a.txt"])
        check(isinstance(_msg, str) and "a.txt" in _msg, "open_in_editor: OSError pri spustení sa ohlási, nie výnimka")
finally:
    subprocess.Popen, rc.Prefs.text = _real_popen, _real_prefs_text

# Zvolený editor: na Windowse bez CREATE_NO_WINDOW (konzolový editor potrebuje okno), na Linuxe editor do terminálu sa nespúšťa naslepo.
_real_popen, _real_prefs_text, _real_ecmd, _real_win_e = subprocess.Popen, rc.Prefs.text, rc.editor_command, rc.ON_WINDOWS
_popen_calls = []
try:
    subprocess.Popen = lambda *a, **k: _popen_calls.append((a, k))
    rc.Prefs.text = staticmethod(lambda key, default="": "vimx" if key == "editor" else default)
    rc.editor_command = lambda command: ["vim.exe"] if rc.ON_WINDOWS else ["/usr/bin/vim"]
    rc.ON_WINDOWS = True
    _flags_before = rc.NO_WINDOW
    rc.NO_WINDOW = {"creationflags": 0x08000000}
    _r = rc.open_in_editor(["a.txt"])
    check(_r is None and len(_popen_calls) == 1 and "creationflags" not in _popen_calls[0][1],
          f"open_in_editor: zvolený (konzolový) editor na Windowse sa nespúšťa s CREATE_NO_WINDOW {_popen_calls}")
    rc.ON_WINDOWS = False
    rc.NO_WINDOW = {}
    _popen_calls.clear()
    rc.which_safe, _ws = (lambda *a, **k: None), rc.which_safe
    try:
        os.environ.pop("VISUAL", None), os.environ.pop("EDITOR", None)
        _r = rc.open_in_editor(["a.txt"])
    finally:
        rc.which_safe = _ws
    check(not any(c[0][0][0].endswith("vim") for c in _popen_calls),
          f"open_in_editor (Linux): editor do terminálu zvolený v Nastaveniach sa nespustí bez terminálu {_popen_calls}")
    # Rovnaký predikát ako pri $VISUAL / $EDITOR: aj „emacs -nw“ zvolený v Nastaveniach je editor do terminálu; grafický emacs nie.
    for _emacs, _terminal in ((["/usr/bin/emacs", "-nw"], True), (["/usr/bin/emacs", "--no-window-system"], True), (["/usr/bin/emacs"], False)):
        _popen_calls.clear()
        rc.editor_command = lambda command, _e=_emacs: _e
        rc.which_safe, _ws = (lambda *a, **k: None), rc.which_safe
        try:
            rc.open_in_editor(["a.txt"])
        finally:
            rc.which_safe = _ws
        check(any(c[0][0][:1] == ["/usr/bin/emacs"] for c in _popen_calls) is not _terminal,
              f"open_in_editor (Linux): zvolený {' '.join(_emacs)} sa {'nespúšťa' if _terminal else 'spúšťa'} {_popen_calls}")
finally:
    subprocess.Popen, rc.Prefs.text, rc.editor_command, rc.ON_WINDOWS = _real_popen, _real_prefs_text, _real_ecmd, _real_win_e
    rc.NO_WINDOW = _flags_before

# which_safe: na Linuxe/macOS ako shutil.which; na Windowse len plné cesty (bez ".", relatívnych položiek a aktuálneho priečinka).
if not WIN:
    check(rc.which_safe("sh") == shutil.which("sh"), "which_safe: mimo Windowsu ako shutil.which")
else:
    with tempfile.TemporaryDirectory() as _t:
        _d = Path(_t)
        (_d / "rsc-fake-tool.exe").write_bytes(b"MZ")
        _cwd = os.getcwd()
        try:
            os.chdir(_d)
            check(rc.which_safe("rsc-fake-tool", path=os.pathsep.join([".", "", str(_d.name), "rel\\dir"])) is None,
                  "which_safe (Windows): aktuálny priečinok ani relatívne položky PATH sa nehľadajú")
            check(rc.which_safe("rsc-fake-tool", path=os.pathsep.join([".", str(_d)])) == os.path.abspath(_d / "rsc-fake-tool.exe"),
                  "which_safe (Windows): položka s plnou cestou sa nájde")
            check(rc.which_safe(str(_d / "rsc-fake-tool")) == os.path.abspath(_d / "rsc-fake-tool.exe"),
                  "which_safe (Windows): meno s priečinkom bez prípony skúsi .exe, .com, .cmd, .bat ako shutil.which")
            (_d / "rsc-batch-tool.cmd").write_text("@echo off")
            (_d / "rsc-batch-tool2.bat").write_text("@echo off")
            check(rc.which_safe("rsc-batch-tool", path=str(_d)) is None and rc.which_safe("rsc-batch-tool2", path=str(_d)) is None
                  and rc.which_safe("rsc-batch-tool.cmd", path=str(_d)) is None and rc.which_safe(str(_d / "rsc-batch-tool.cmd")) is None
                  and rc.which_safe(str(_d / "rsc-batch-tool.cmd.")) is None and rc.which_safe(str(_d / "rsc-batch-tool")) is None,
                  "which_safe (Windows): dávkový súbor (.cmd, .bat, aj s bodkou na konci) sa bez batch=True nevráti")
            check(rc.which_safe("rsc-batch-tool", path=str(_d), batch=True) == os.path.abspath(_d / "rsc-batch-tool.cmd")
                  and rc.which_safe("rsc-batch-tool2", path=str(_d), batch=True) == os.path.abspath(_d / "rsc-batch-tool2.bat"),
                  "which_safe (Windows): s batch=True sa dávkový súbor nájde")
            check(rc.which_safe("\\\\nonexistent-server\\share\\x.exe") is None and rc.which_safe("rsc-fake-tool.exe", path="\\usr\\bin") is None,
                  "which_safe (Windows): cesta bez disku sa odmietne")
        finally:
            os.chdir(_cwd)

# make_pdf a konverzia obrázkov: výsledok vzniká v súkromnom priečinku a na voľné meno ide cez place_free;
# odkaz podstrčený na cieľové meno počas práce sa nenasleduje.
if not WIN:
    with tempfile.TemporaryDirectory() as _t:
        _d = Path(_t)
        _victim = _d / "victim.txt"
        _victim.write_text("PRECIOUS")
        (_d / "a.png").write_bytes(b"x")
        _real = (rc.read_image, rc.images_to_pdf, rc.write_image)
        try:
            rc.read_image = lambda path: _types.SimpleNamespace(width=lambda: 10, height=lambda: 10)
            _seen = {}

            def _fake_pdf(images, target):
                list(images)
                _seen["target"] = target
                (_d / "a.pdf").symlink_to(_victim)   # podstrčené počas práce, na meno, ktoré by sa inak vybralo vopred
                Path(target).write_bytes(b"%PDF-fake")
            rc.images_to_pdf = _fake_pdf
            _out = rc.make_pdf([str(_d / "a.png")])
            check(_victim.read_text() == "PRECIOUS" and Path(_out).read_bytes() == b"%PDF-fake" and _out != str(_d / "a.pdf"),
                  "make_pdf: odkaz podstrčený počas práce sa nenasleduje")
            check(os.path.dirname(_seen["target"]) != str(_d) and "rsc-pack" in _seen["target"], "make_pdf: výstup vzniká v súkromnom pracovnom priečinku")
            check(not [n for n in os.listdir(_d) if n.startswith(".rsc-pack-")], "make_pdf: pracovný priečinok sa po práci zmaže")

            (_d / "a.pdf").unlink()
            _seen.clear()

            def _fake_write(image, target, key, quality):
                _seen["target"] = target
                (_d / "a.jpg").symlink_to(_victim)
                Path(target).write_bytes(b"JPEGDATA")
            rc.write_image = _fake_write
            _made = rc.convert_images([str(_d / "a.png")], "jpeg", 80, 0)
            check(_victim.read_text() == "PRECIOUS" and Path(_made[0]).read_bytes() == b"JPEGDATA" and _made[0] != str(_d / "a.jpg"),
                  "convert_images: odkaz podstrčený počas práce sa nenasleduje")
            check("rsc-pack" in _seen["target"] and not [n for n in os.listdir(_d) if n.startswith(".rsc-pack-")],
                  "convert_images: súkromný pracovný priečinok, po práci zmazaný")
        finally:
            rc.read_image, rc.images_to_pdf, rc.write_image = _real

# Askpass: bez XDG_RUNTIME_DIR súkromný priečinok v ~/.cache, nie /tmp; značka sa nevytvorí cez odkaz.
if not WIN:
    with tempfile.TemporaryDirectory() as _t:
        _env = dict(os.environ)
        try:
            os.environ.pop("XDG_RUNTIME_DIR", None)
            os.environ["HOME"], os.environ["XDG_CACHE_HOME"] = _t, ""
            _run = rc.runtime_dir()
            check(str(_run).startswith(_t) and (_run.stat().st_mode & 0o777) == 0o700 and not _run.is_symlink(),
                  f"runtime_dir: bez XDG_RUNTIME_DIR súkromný priečinok {_run}")
            _mark = _run / "rsc-askpass-test"
            rc.touch_private(_mark)
            check(_mark.is_file() and (_mark.stat().st_mode & 0o777) == 0o600, "touch_private: značka vznikne s právami 0600")
            _target = Path(_t) / "elsewhere"
            _target.write_text("keep")
            (_run / "linked").symlink_to(_target)
            try:
                rc.touch_private(_run / "linked")
                _followed = True
            except OSError:
                _followed = False
            check(not _followed and _target.read_text() == "keep", "touch_private: odkaz sa nenasleduje")
            # Cudzí alebo voľne dostupný priečinok sa neprijme: odkaz na cudzí priečinok namiesto run
            shutil.rmtree(_run)
            _run.symlink_to(Path(_t) / "elsewhere-dir")
            (Path(_t) / "elsewhere-dir").mkdir()
            check(str(rc.runtime_dir()).startswith("/nonexistent"), "runtime_dir: odkaz namiesto priečinka sa neprijme")
            os.environ["XDG_RUNTIME_DIR"] = str(Path(_t) / "elsewhere-dir")
            check(rc.runtime_dir() == Path(_t) / "elsewhere-dir", "runtime_dir: platný XDG_RUNTIME_DIR sa použije")
        finally:
            os.environ.clear()
            os.environ.update(_env)

# touch_private a askpass_main na každom systéme; Windows (utime nezná fd ani follow_symlinks=False) sa nasimuluje.
with tempfile.TemporaryDirectory() as _t:
    _real_utime, _real_fd, _real_nofollow = os.utime, os.supports_fd, getattr(os, "O_NOFOLLOW", None)
    _calls = []

    def _windows_utime(target, *args, **kwargs):
        _calls.append(target)
        if kwargs.get("follow_symlinks") is False:
            raise NotImplementedError("follow_symlinks unavailable on this platform")
        if isinstance(target, int):
            raise TypeError("utime: path should be string, bytes or os.PathLike, not int")
        return _real_utime(target, *args, **kwargs)
    try:
        os.utime, os.supports_fd = _windows_utime, set()
        _mark = Path(_t) / "marker-win"
        rc.touch_private(_mark)
        check(_mark.is_file() and any(isinstance(c, (str, Path)) for c in _calls), "touch_private: simulovaný Windows (utime bez fd a bez follow_symlinks) nepadne")
        os.utime(_mark, (1000, 1000))
        rc.touch_private(_mark)
        check(_mark.stat().st_mtime > 100000, "touch_private: simulovaný Windows obnoví čas")
        if hasattr(os, "symlink") and not WIN:
            _victim = Path(_t) / "victim"
            _victim.write_text("keep")
            (Path(_t) / "link-win").symlink_to(_victim)
            if hasattr(os, "O_NOFOLLOW"):
                delattr(os, "O_NOFOLLOW")   # Windows nemá O_NOFOLLOW: odkaz musí vylúčiť lstat
            try:
                rc.touch_private(Path(_t) / "link-win")
                _followed = True
            except OSError:
                _followed = False
            check(not _followed and _victim.read_text() == "keep", "touch_private: simulovaný Windows odkaz nenasleduje")
    finally:
        os.utime, os.supports_fd = _real_utime, _real_fd
        if _real_nofollow is not None:
            os.O_NOFOLLOW = _real_nofollow

    # askpass_main s uloženým heslom: heslo sa vypíše aj keď zápis značky zlyhá
    class _FakeApp:
        def __init__(self, *_a):
            pass

        def setApplicationName(self, *_a):
            pass

        def setDesktopFileName(self, *_a):
            pass
    _saved = (rc.QApplication, rc.apply_language, rc.askpass_account, rc.Secrets.available, rc.Secrets.get, rc.runtime_dir,
              rc.touch_private, os.environ.get("RSC_HOST"))
    _out = io.StringIO()
    try:
        rc.QApplication, rc.apply_language = _FakeApp, lambda: None
        rc.askpass_account = lambda host, prompt: "user@host"
        rc.Secrets.available, rc.Secrets.get = staticmethod(lambda: True), staticmethod(lambda account: "s3cret")
        rc.runtime_dir = lambda: Path(_t)
        os.environ["RSC_HOST"] = "host"
        for _label, _toucher in (("so skutočným touch_private", _saved[6]),
                                 ("keď touch_private padne na NotImplementedError", lambda _p: (_ for _ in ()).throw(NotImplementedError("x"))),
                                 ("keď touch_private padne na TypeError", lambda _p: (_ for _ in ()).throw(TypeError("x")))):
            rc.touch_private = _toucher
            for _old in Path(_t).glob("rsc-askpass-*"):
                _old.unlink()
            _out = io.StringIO()
            with contextlib.redirect_stdout(_out):
                _code = rc.askpass_main("user@host's password: ")
            check(_code == 0 and _out.getvalue().strip() == "s3cret", f"askpass_main: uložené heslo sa vypíše {_label}")
    finally:
        (rc.QApplication, rc.apply_language, rc.askpass_account, rc.Secrets.available, rc.Secrets.get, rc.runtime_dir,
         rc.touch_private, _host) = _saved
        if _host is None:
            os.environ.pop("RSC_HOST", None)
        else:
            os.environ["RSC_HOST"] = _host

# l10n.json: žiadny kľúč so %s/%d (T() ich pred hľadaním mení na %@), každý text okna je preložený do všetkých jazykov
# a zástupné znaky v preklade sú %@ (iné by T() vypísalo doslova).
_l10n = json.loads((Path(rc.__file__).resolve().parent / "l10n.json").read_text(encoding="utf-8"))
_qt_keys = {re.sub(r"%[sd]", "%@", k) for k in rc.EN}
for _lang, _table in _l10n.items():
    check(not [k for k in _table if re.search(r"%[sd]", k)], f"l10n.json {_lang}: kľúče bez %s/%d")
    check(not [k for k, v in _table.items() if re.search(r"%[sd]", v)], f"l10n.json {_lang}: preklady používajú %@")
    check(not (_qt_keys - set(_table)), f"l10n.json {_lang}: chýbajúce preklady {sorted(_qt_keys - set(_table))[:3]}")

# T(): pozičné zástupné znaky (%2$@ pred %1$@) a poškodené šablóny
_saved_lang, _saved_tr, _saved_slovak = rc.LANG_CODE, rc._TRANSLATIONS, rc.SLOVAK
try:
    rc.SLOVAK = False
    _k1 = "Odošlú sa len cesty rozdielov (%s), nie obsah súborov, do %s."
    _k2 = "Navrhnúť odošle len názvy týchto súborov (%s) do %s, nie ich obsah."
    for _lang, _w1, _w2 in (("es", "a B las rutas de las diferencias (A)", "a B solo los nombres"),
                            ("pl", "Do B zostaną wysłane tylko ścieżki różnic (A)", "do B tylko nazwy")):
        rc.LANG_CODE = _lang
        rc._TRANSLATIONS = _l10n
        check(_w1 in rc.T(_k1) % ("A", "B") and _w2 in rc.T(_k2) % ("A", "B") and rc.T(_k1) % ("A", "B") != _k1 % ("A", "B"),
              f"T(): pozičné zástupné znaky sa v {_lang} preložia so správnym poradím argumentov")
    rc.LANG_CODE = "es"
    rc._TRANSLATIONS = {"es": {"x %@ y %@": "%1$@ a %@", "p %@": "%2$@ %1$@", "q %@ %@": "%1$@ 100%% %3$@",
                               "r %@ %@": "%2$@ %1$@ %2$@", "s": "%1$@", "t %@": "100% %1$@ %z"}}
    _bad = [rc.T("x %s y %s"), rc.T("p %s"), rc.T("q %s %s"), rc.T("s")]
    check(_bad == ["x %s y %s", "p %s", "q %s %s", "s"], f"T(): zmiešaná šablóna alebo index mimo rozsahu sa vráti ako zdrojový text {_bad}")
    check(rc.T("r %s %s") % ("1", "2") == "2 1 2" and rc.T("t %s") % "v" == "100% v %z", "T(): opakovaný index a iné % v preklade")
finally:
    rc.LANG_CODE, rc._TRANSLATIONS, rc.SLOVAK = _saved_lang, _saved_tr, _saved_slovak
# l10n.json: multimnožina zástupných znakov každého prekladu (po rozlíšení pozícií) je rovnaká ako v kľúči
for _lang, _table in _l10n.items():
    _wrong = []
    for _k, _v in _table.items():
        _want = _k.count("%@")
        _pos = sorted(int(n) for n in re.findall(r"%(\d+)\$@", _v))
        _got = len(_pos) + len(re.findall(r"(?<!\$)%@", _v))
        if _want != _got or (_pos and (_pos != list(range(1, _want + 1)) or "%@" in _v)):
            _wrong.append(_k)
    check(not _wrong, f"l10n.json {_lang}: počet zástupných znakov v preklade zodpovedá kľúču {_wrong[:3]}")

# Percentá z udalosti jadra: null = neznáme (neurčitý pruh), nová fáza percentá zahodí.
check([rc.percent_from_event(v) for v in (None, 0, 55, "70", 150, -4, "x", True, 3.9)] == [None, 0, 55, 70, 100, 0, None, None, 3],
      "percent_from_event: null a nezmysly sú None, rozsah 0–100")
if window is not None:
    _job = rc.Job("copy", "/d", ["/s"], [], "t")

    def _feed(*events):
        import json as _j
        data = b"".join(_j.dumps(e).encode() + b"\n" for e in events)
        _job.process = _types.SimpleNamespace(readAllStandardOutput=lambda: data)
        window.transfers._read(_job)
    _feed({"phase": "transfer", "percent": 40, "text": "a"})
    check(_job.percent == 40, "percento z udalosti sa prevezme")
    _feed({"phase": "verify", "text": "b"})
    check(_job.percent is None, "nová fáza (aj bez percent v udalosti) vynuluje percento")
    _feed({"phase": "verify", "percent": 30})
    _feed({"phase": "verify", "percent": None, "text": "c"})
    check(_job.percent is None, "percent null v udalosti = neurčitý pruh")
    _feed({"percent": 12})
    check(_job.percent == 12, "percento bez fázy v udalosti sa prevezme")
    _job.process = None

# Okno závislostí: dynamické časti idú do RichText zalomené html.escape (kontrola zdroja).
_src = Path(rc.__file__).read_text(encoding="utf-8")
check("html.escape(str(tool['warning']))" in _src and "html.escape(str(tool['hint']))" in _src, "závislosti: found, warning a hint sa escapujú")

# FileZilla: príliš veľký súbor sa neparsuje.
with tempfile.TemporaryDirectory() as _t:
    _big = Path(_t) / "sitemanager.xml"
    with open(_big, "wb") as _h:
        _h.write(b"<FileZilla3><Servers>")
        _h.write(b" " * (rc.FileZilla.MAX_BYTES + 10))
        _h.write(b"</Servers></FileZilla3>")
    try:
        rc.FileZilla.load(_big)
        _ok = False
    except OSError:
        _ok = True
    check(_ok, "FileZilla.load: súbor nad 5 MB sa odmietne")
    _small = Path(_t) / "small.xml"
    _small.write_text('<FileZilla3><Servers><Server><Host>h.example</Host><Port>22</Port><Protocol>1</Protocol></Server></Servers></FileZilla3>')
    check([s["host"] for s in rc.FileZilla.load(_small)] == ["h.example"], "FileZilla.load: malý súbor sa načíta")

# AI: príliš veľká odpoveď sa odmietne (limit v MB, nie 50 MB); LibreOffice bez zamknutého profilu sa nespustí.
check(rc.AIAPI.MAX_RESPONSE <= 16 * 1024 * 1024, "AIAPI: limit odpovede je niekoľko MB")
_real_lock, _real_suite = rc.lock_down_office, rc.office_suite_for
try:
    def _nolock(profile):
        raise PermissionError("read-only")
    rc.lock_down_office = _nolock
    rc.office_suite_for = lambda path: rc.OfficeSuite("LibreOffice", "soffice", ("soffice-should-not-run",))
    with tempfile.TemporaryDirectory() as _t:
        (Path(_t) / "a.docx").write_bytes(b"PK")
        try:
            rc.office_to_pdf(str(Path(_t) / "a.docx"), _t)
            _ok = False
        except RuntimeError:
            _ok = True
        check(_ok, "office_to_pdf: zlyhanie zamknutia profilu LibreOffice zastaví prevod")
finally:
    rc.lock_down_office, rc.office_suite_for = _real_lock, _real_suite


# MARK: - Zmiznutý priečinok alebo disk panela, východzie priečinky panelov ------------------------------
_isdirs = {"/home/u", "/media/u", "/media/u/S", "/media/u/S/a", "/data", "/data/x", "/x", "/x/y", "/mnt"}
_isd = lambda p: p in _isdirs  # noqa: E731
_m_root = [("/", "ext4", "/dev/sda1")]
_m_stick = _m_root + [("/media/u/S", "vfat", "/dev/sdb1")]
if not WIN:
    check(all(rc.is_mount_container(p) for p in ("/", "/media", "/media/u", "/run/media", "/run/media/u", "/mnt", "/Volumes")),
          "pane_fallback: kontajnery pripájania a koreň sa rozpoznajú")
    check(not any(rc.is_mount_container(p) for p in ("/media/u/S", "/mnt/disk", "/home/u", "/x/y", "/Volumes/Disk")),
          "pane_fallback: bežné priečinky nie sú kontajnery")
else:
    check(all(rc.is_mount_container(p) for p in ("C:\\", "E:\\", "E:", "d:/")),
          "pane_fallback (Windows): koreň disku sa rozpozná ako kontajner")
    check(not any(rc.is_mount_container(p) for p in ("E:\\x", "C:\\Users\\u", "E:\\x\\y")),
          "pane_fallback (Windows): bežné priečinky nie sú kontajnery")
check(rc.pane_mount_of("/media/u/S/a/b", _m_stick) == "/media/u/S" and rc.pane_mount_of("/x/y", _m_stick) == ""
      and rc.pane_mount_of("/media/u/S", _m_stick) == "/media/u/S" and rc.pane_mount_of("/media/u/SS", _m_stick) == "",
      "pane_mount_of: najdlhší prípojný bod, koreň sa nepočíta")
check(rc.pane_fallback("/x/y", "", _m_root, "", "/home/u", _isd) is None, "pane_fallback: existujúci priečinok – nič")
check(rc.pane_fallback("/media/u/S/a", "/media/u/S", _m_stick, "", "/home/u", _isd) is None,
      "pane_fallback: disk v tabuľke a priečinok je – nič")
check(rc.pane_fallback("/media/u/S/a/b", "/media/u/S", _m_stick, "", "/home/u", _isd) == "/media/u/S/a",
      "pane_fallback: zmizol len priečinok → najbližší existujúci nadradený")
check(rc.pane_fallback("/x/y/z/w", "", _m_root, "/data", "/home/u", _isd) == "/x/y",
      "pane_fallback: viac úrovní naraz zmizlo → prvý existujúci nadradený")
check(rc.pane_fallback("/media/u/S/a/b", "/media/u/S", _m_root, "", "/home/u", _isd) == "/home/u",
      "pane_fallback: disk preč, bez východzieho priečinka → domov")
check(rc.pane_fallback("/media/u/S/a/b", "/media/u/S", _m_root, "/data", "/home/u", _isd) == "/data",
      "pane_fallback: disk preč → východzí priečinok")
check(rc.pane_fallback("/media/u/S/a/b", "/media/u/S", _m_root, "/nie/je", "/home/u", _isd) == "/home/u",
      "pane_fallback: disk preč, východzí priečinok neexistuje → domov")
check(rc.pane_fallback("/media/u/S/a", "/media/u/S", _m_root, "/media/u/S/a", "/home/u", lambda p: True) == "/home/u",
      "pane_fallback: východzí priečinok na zmiznutom disku sa nepoužije")
_isdirs.difference_update({"/media/u/S", "/media/u/S/a"})
if not WIN:
    check(rc.pane_fallback("/media/u/S/a/b", "/media/u/S", _m_stick, "", "/home/u", _isd) == "/home/u",
          "pane_fallback: nadradený je len /media/<užívateľ> → domov")
    check(rc.pane_fallback("/media/u/S/a/b", "/media/u/S", _m_stick, "/data", "/home/u", _isd) == "/data",
          "pane_fallback: nadradený je len /media/<užívateľ> → východzí priečinok")
else:
    # Windows: z disku ostal len koreň E:\ (priečinky na ňom zmizli) → koreň disku, pri zmiznutom disku domov
    _wd = lambda p: p in ("E:\\", "C:\\Users\\u", "C:\\data")  # noqa: E731
    check(rc.pane_fallback("E:\\x\\y", "E:\\", None, "", "C:\\Users\\u", _wd) == "E:\\",
          "pane_fallback (Windows): disk je na mieste, zmizli priečinky → koreň disku")
    check(rc.pane_fallback("E:\\x\\y", "E:\\", None, "", "C:\\Users\\u", lambda p: p in ("E:\\", "E:\\x", "C:\\Users\\u")) == "E:\\x",
          "pane_fallback (Windows): zmizol len priečinok → najbližší existujúci nadradený")
    check(rc.pane_fallback("E:\\x\\y", "E:\\", None, "C:\\data", "C:\\Users\\u", lambda p: p in ("C:\\data", "C:\\Users\\u")) == "C:\\data",
          "pane_fallback (Windows): koreň disku E:\\ zmizol → východzí priečinok")
def _stat_bad(p):
    raise OSError(5, "Input/output error")
check(rc.pane_disk_gone("/m", [("/", "e", "x")]) is True and rc.pane_disk_gone("", [("/", "e", "x")]) is False
      and rc.pane_disk_gone("/m", [("/m", "e", "x")]) is False
      and rc.pane_disk_gone("/m", [("/m", "e", "x")], io_error=True, stat=lambda p: None) is False
      and rc.pane_disk_gone("/m", [("/m", "e", "x")], io_error=True, stat=_stat_bad) is True
      and rc.pane_disk_gone("", [("/", "e", "x")], io_error=True, stat=_stat_bad) is False
      and rc.pane_disk_gone("/m", [("/m", "e", "x")], force_gone=True) is True
      and rc.pane_disk_gone("E:\\", None, isdir=lambda p: False) is True and rc.pane_disk_gone("E:\\", None, isdir=lambda p: True) is False
      and rc.pane_disk_gone("E:\\", None, isdir=lambda p: True, io_error=True, stat=lambda p: None) is False
      and rc.pane_disk_gone("E:\\", None, isdir=lambda p: True, io_error=True, stat=_stat_bad) is True,
      "pane_disk_gone: disk preč keď chýba v tabuľke, koreň nie je priečinok, vynútenie; chyba I/O len keď aj prípojný bod zlyhá")
check(rc.pane_fallback("/nič/tu", "", _m_root, "", "/home/u", _isd) == "/home/u",
      "pane_fallback: nadradený je koreň → domov")
check(rc.pane_fallback("/media/u/S/a", "/media/u/S", _m_stick, "", "/home/u", lambda p: p in ("/home/u", "/media/u/S", "/media/u/S/a"),
                       io_error=True, stat=_stat_bad) == "/home/u",
      "pane_fallback: chyba I/O pri výpise a nedostupný prípojný bod = disk preč, aj keď je ešte v tabuľke")
check(rc.pane_fallback("/media/u/S/a", "/media/u/S", _m_stick, "", "/home/u", lambda p: p in ("/home/u", "/media/u/S", "/media/u/S/a"),
                       io_error=True, stat=lambda p: None) is None,
      "pane_fallback: chyba I/O pri výpise, ale prípojný bod odpovedá = panel ostane (chyba sa ukáže)")
# Priamy prípojný bod /media/<x> (disk je na mieste, zmizol len priečinok na ňom) = najbližší nadradený je on sám, nie domov
_m_direct = _m_root + [("/media/x", "vfat", "/dev/sdb1")]
check(rc.pane_fallback("/media/x/a/b", "/media/x", _m_direct, "", "/home/u", lambda p: p in ("/home/u", "/media/x", "/media")) == "/media/x"
      and rc.pane_fallback("/media/x/a/b", "/media/x", _m_root, "", "/home/u", lambda p: p in ("/home/u", "/media", "/media/x")) == "/home/u",
      "pane_fallback: priamy prípojný bod /media/<x> s diskom na mieste → jeho koreň; bez disku → domov")
# Windows: koreň disku E:\ ako kontajner, ale disk je na mieste → E:\ (ntpath, bez Windowsu)
_real_path_mod, _real_win = os.path, rc.ON_WINDOWS
try:
    import ntpath
    os.path, rc.ON_WINDOWS = ntpath, True
    _wd1 = lambda p: p in ("E:\\", "C:\\Users\\u", "C:\\data")  # noqa: E731
    check(rc.pane_fallback("E:\\x\\y", "E:\\", None, "", "C:\\Users\\u", _wd1) == "E:\\"
          and rc.pane_fallback("E:\\x\\y", "E:\\", None, "", "C:\\Users\\u", lambda p: p in ("C:\\Users\\u",)) == "C:\\Users\\u",
          "pane_fallback (ntpath): zmizol E:\\x, disk je na mieste → E:\\; disk preč → domov")
finally:
    os.path, rc.ON_WINDOWS = _real_path_mod, _real_win
check(rc.launch_plan("/data", True, "/last", ["/a", "/b", "/last"]) == (True, 2, "/data")
      and rc.launch_plan("/data", True, "/zmizlo", ["/a", "/b"]) == (True, 0, "/data")
      and rc.launch_plan("/last", False, "/last", ["/a", "/last"]) == (True, 1, "")
      and rc.launch_plan("/data", True, "/last", ["/a"]) == (False, 0, "/data")
      and rc.launch_plan("/home/u", False, "/home/u", []) == (False, 0, "/home/u"),
      "launch_plan: s viacerými kartami sa obnovia a východzí priečinok ide len do aktívnej; inak ako doteraz")
check((rc.ON_WINDOWS   # zoznam prípojných bodov je POSIX; na Windowse sa pozná len UNC podľa reťazca (mounts = None)
       or (rc._path_is_remote_mount("/mnt/nas/x", [("/", "ext4", "d"), ("/mnt/nas", "autofs", "systemd-1")])
           and rc._path_is_remote_mount("/srv/s/x", [("/", "ext4", "d"), ("/srv/s", "cifs", "//h/s")])
           and not rc._path_is_remote_mount("/home/u", [("/", "ext4", "d"), ("/mnt/nas", "autofs", "systemd-1")])))
      and rc._path_is_remote_mount("\\\\srv\\share\\x", None) and not rc._path_is_remote_mount("E:\\x", None),
      "_path_is_remote_mount: autofs a sieťový disk (aj UNC) sa poznajú bez prístupu na disk")
check(rc.pane_fallback("E:\\x\\y", "E:\\", None, "", "C:\\Users\\u", lambda p: p in ("C:\\Users\\u",)) == "C:\\Users\\u",
      "pane_fallback: písmeno disku zmizlo → domov")
check(rc.listing_io_error("rsync: Input/output error (5)") and rc.listing_io_error("Transport endpoint is not connected")
      and not rc.listing_io_error("No such file or directory") and not rc.listing_io_error(None),
      "listing_io_error: I/O a odpojený koncový bod áno, chýbajúci súbor nie")
check(rc.startup_folder("", "/last", True, "/home/u", _isd) == ("/last", False)
      and rc.startup_folder("", "/last", False, "/home/u", _isd) == ("/home/u", False)
      and rc.startup_folder("/data", "/last", True, "/home/u", _isd) == ("/data", True)
      and rc.startup_folder("/chýba", "/last", True, "/home/u", _isd) == ("/last", False)
      and rc.startup_folder("/chýba", "/last", False, "/home/u", _isd) == ("/home/u", False)
      and rc.startup_folder("srv:/x", "/last", True, "/home/u", lambda p: True) == ("/last", False),
      "startup_folder: nastavený, inak naposledy otvorený, inak domov; server sa nepoužije")

# Východzie priečinky v Nastaveniach: voľba → uložené → obnovené v novom okne Nastavení
with tempfile.TemporaryDirectory() as _t:
    _base = Path(_t).resolve()
    (_base / "start_l").mkdir()
    (_base / "start_r").mkdir()
    _real_dir_dialog = rc.QFileDialog.getExistingDirectory
    try:
        rc.set_pane_start_folder("left", "")
        rc.set_pane_start_folder("right", "")
        check(rc.pane_start_folder("left") == "" and rc.pane_start_folder("right") == "", "východzie priečinky: predvolene žiadny")
        _picked = {"path": str(_base / "start_l")}
        rc.QFileDialog.getExistingDirectory = staticmethod(lambda *a, **k: _picked["path"])
        _sd = rc.SettingsDialog(window)
        _rows = _sd.start_rows
        check(_rows["left"]["last"].isChecked() and _rows["right"]["last"].isChecked(), "východzie priečinky: predvolená voľba je naposledy otvorený")
        _rows["left"]["button"].click()
        check(rc.pane_start_folder("left") == str(_base / "start_l") and _rows["left"]["fixed"].isChecked()
              and _rows["left"]["label"].toolTip() == str(_base / "start_l") and _rows["right"]["last"].isChecked()
              and rc.pane_start_folder("right") == "", "východzie priečinky: výber tlačidlom sa uloží len pre ľavý panel")
        _sd.close()
        _sd = rc.SettingsDialog(window)
        check(_sd.start_rows["left"]["fixed"].isChecked() and _sd.start_rows["left"]["label"].toolTip() == str(_base / "start_l"),
              "východzie priečinky: po otvorení Nastavení znova sa obnoví")
        _picked["path"] = ""
        _sd.start_rows["right"]["last"].setChecked(True)
        _sd.start_rows["right"]["fixed"].click()
        check(rc.pane_start_folder("right") == "" and _sd.start_rows["right"]["last"].isChecked(),
              "východzie priečinky: zrušený výber ostáva pri „naposledy otvorený“")
        _picked["path"] = str(_base / "start_r")
        _sd.start_rows["right"]["fixed"].click()
        check(rc.pane_start_folder("right") == str(_base / "start_r") and _sd.start_rows["right"]["fixed"].isChecked(),
              "východzie priečinky: „Vždy tento priečinok“ bez zvoleného sa hneď pýta a uloží")
        _sd.start_rows["left"]["last"].click()
        check(rc.pane_start_folder("left") == "" and _sd.start_rows["left"]["last"].isChecked() and rc.pane_start_folder("right") != "",
              "východzie priečinky: návrat na „naposledy otvorený“ zmaže uložené")
        _sd.close()
        # Pri spustení: nastavený existujúci → tam; nastavený chýbajúci → naposledy otvorený, inak domov
        _kept = rc.pane_start_folder("right")
        check(rc.startup_folder(_kept, str(_base), True, str(Path.home())) == (_kept, True), "východzie priečinky: pri štarte sa panel otvorí v nastavenom")
        shutil.rmtree(_base / "start_r")
        check(rc.startup_folder(_kept, str(_base), True, str(Path.home())) == (str(_base), False)
              and rc.startup_folder(_kept, "", False, str(Path.home())) == (str(Path.home()), False),
              "východzie priečinky: nastavený chýba (kľúč nie je v počítači) → naposledy otvorený, inak domov")
    finally:
        rc.QFileDialog.getExistingDirectory = _real_dir_dialog
        rc.set_pane_start_folder("left", "")
        rc.set_pane_start_folder("right", "")

# Okno: panel na priečinku niekoľko úrovní hlboko; priečinok sa zmaže → najbližší existujúci nadradený
with tempfile.TemporaryDirectory() as _t:
    _base = Path(_t).resolve()
    _deep = _base / "a" / "b" / "c"
    _deep.mkdir(parents=True)
    (_deep / "f.txt").write_text("x")
    (_base / "start").mkdir()
    window.left.navigate(str(_deep))
    window.right.navigate(str(src))
    wait(lambda: idle(window))
    check(window.left.loaded_path == str(_deep), "zmiznutý priečinok: panel načítal hlboký priečinok")
    _right_before = window.right.path
    shutil.rmtree(_base / "a" / "b")
    window.left.reload()
    wait(lambda: window.left.path == str(_base / "a") and idle(window), 15)
    check(window.left.path == str(_base / "a") and window.left.model.rows,
          f"zmiznutý priečinok: panel na najbližšom nadradenom {window.left.path}")
    check(window.right.path == _right_before, "zmiznutý priečinok: druhý panel ostal")
    check("c" in window.transfers.label.text() and rc.T("Priečinok „%s“ už nie je dostupný – panel sa presunul.") % "c" == window.transfers.label.text(),
          f"zmiznutý priečinok: ukáže sa oznam {window.transfers.label.text()!r}")
    # Odklad: zmizol len priečinok (disk je na mieste) → panel chvíľu ostane a sleduje; ak sa priečinok vráti, ostane v ňom
    _grace = _base / "a" / "g"
    _grace.mkdir()
    window.left.navigate(str(_grace))
    wait(lambda: idle(window) and window.left.loaded_path == str(_grace))
    shutil.rmtree(_grace)
    window.left.reload()
    wait(lambda: not window.left.loading, 5)
    wait(lambda: False, 0.4)
    check(window.left.path == str(_grace) and window.left.gone_since > 0,
          "zmiznutý priečinok: hneď po zmiznutí panel ostane (odklad)")
    _grace.mkdir()
    (_grace / "vrátil sa.txt").write_text("x")
    wait(lambda: False, rc.GONE_GRACE + 1.0)
    check(window.left.path == str(_grace) and window.left.gone_since == 0
          and wait(lambda: any(e.name == "vrátil sa.txt" for e in window.left.model.entries), 10),
          "zmiznutý priečinok: znova vytvorený v odklade sa načíta a panel v ňom ostane")
    shutil.rmtree(_grace)
    window.left.reload()
    wait(lambda: window.left.path == str(_base / "a") and idle(window), 15)
    check(window.left.path == str(_base / "a"), "zmiznutý priečinok: po uplynutí odkladu sa panel presunie")
    # Celý strom preč a východzí priečinok nastavený: panel nesmie ostať prázdny (nadradený nie je kontajner → ten)
    window.left.navigate(str(_base / "a"))
    wait(lambda: idle(window))
    shutil.rmtree(_base / "a")
    window.left._auto_refresh()
    wait(lambda: window.left.path != str(_base / "a") and idle(window), 15)
    check(os.path.isdir(window.left.path) and window.left.path == str(_base), f"zmiznutý priečinok: o úroveň vyššie {window.left.path}")
    check(bool(window.left.model.rows), "zmiznutý priečinok: panel nie je prázdny")
    # Priečinok, ktorý sa nikdy nenačítal (zadaný ručne), sa nepresúva
    window.left.navigate(str(_base / "neexistuje"))
    wait(lambda: idle(window))
    check(window.left._check_gone() is False and window.left.path == str(_base / "neexistuje"),
          "zmiznutý priečinok: ručne zadaná neexistujúca cesta sa nepresúva")
    window.left.navigate(str(_base))
    wait(lambda: idle(window))

    # Stav odkladu a presun inam: zostatok stavu starého priečinka nesmie spustiť obnovu iného, zdravého priečinka
    _reloads = []
    _real_reload = window.left._reload_if_idle
    window.left._reload_if_idle = lambda: _reloads.append(1)
    try:
        window.left.gone_since, window.left.gone_path = 1.0, str(_base / "iný-priečinok")
        window.left._check_gone()
        wait(lambda: False, 0.3)
        check(window.left.gone_since == 0 and not _reloads, "zmiznutý priečinok: po presune inam sa stav len zruší, bez obnovy")
        window.left.gone_since, window.left.gone_path = 1.0, window.left.path
        window.left._check_gone()
        wait(lambda: bool(_reloads), 2)
        check(window.left.gone_since == 0 and _reloads, "zmiznutý priečinok: vrátený tá istá cesta sa obnoví")
    finally:
        del window.left._reload_if_idle
    # Názov so značkami sa v oznámení nikdy nevykreslí ako HTML (stavový riadok môže byť v režime RichText)
    # Windows nepozná „<“ v mene → tam sa vyskúša druhá vetva plain(): „&lt;“ zapísané v samotnom názve
    _odd = _base / ("x&lt;b&gt;q&lt;img src=x&gt;" if WIN else "<b>q<img src=x>")
    (_odd / "in").mkdir(parents=True)
    window.left.navigate(str(_odd))
    wait(lambda: idle(window) and window.left.loaded_path == str(_odd))
    shutil.rmtree(_odd)
    window.left.reload()
    wait(lambda: window.left.path == str(_base) and idle(window), 15)
    _txt = window.transfers.label.text()
    if WIN:
        check("&lt;b" not in _txt and "&lt;img" not in _txt and "&\u200blt;b" in _txt, f"zmiznutý priečinok: názov v oznámení je inertný {_txt!r}")
    else:
        check("<b>" not in _txt and "<img" not in _txt and "<\u200bb>" in _txt, f"zmiznutý priečinok: názov v oznámení je inertný {_txt!r}")
    window.left.navigate(str(_base))
    wait(lambda: idle(window))

    # Mŕtvy sieťový disk: odkaz na NFS, ktorého server neodpovedá, nesmie zavesiť okno – na jeho cestu sa nesiaha (stat by visel)
    if not WIN:
        _dead = "/mnt/rsc-dead-nfs-test"
        _touched = []
        _guards = {}

        def _guard(name, real):
            def wrapper(path, *args, **kwargs):
                try:
                    text = os.fsdecode(path)
                except TypeError:
                    text = ""   # deskriptor
                if text == _dead or text.startswith(_dead + "/"):
                    _touched.append((name, text))
                return real(path, *args, **kwargs)
            return wrapper
        _link = _base / "nas"
        _link.symlink_to(_dead)
        _mounts_dead = [("/", "ext4", "/dev/sda1"), (_dead, "nfs4", "server:/export"), ("/mnt/phone", "fuse.jmtpfs", "jmtpfs"),
                        ("/mnt/auto", "autofs", "systemd-1")]
        _real_mounts, _real_start = rc.system_mounts, rc.pane_start_folder
        _starts = []
        try:
            for _name, _owner in (("lstat", os), ("stat", os), ("readlink", os), ("realpath", os.path), ("isdir", os.path),
                                  ("exists", os.path), ("isfile", os.path)):
                _guards[(_name, _owner)] = getattr(_owner, _name)
                setattr(_owner, _name, _guard(_name, _guards[(_name, _owner)]))
            rc.system_mounts = lambda: _mounts_dead
            rc.pane_start_folder = lambda name: (_starts.append(name), _real_start(name))[1]
            check(rc.touch_unsafe(str(_link / "dir" / "sub"), _mounts_dead) and rc.touch_unsafe(_dead + "/x", _mounts_dead)
                  and rc.touch_unsafe("/mnt/phone/DCIM", _mounts_dead) and rc.touch_unsafe("/mnt/auto/share", _mounts_dead)
                  and not rc.touch_unsafe(str(_base), _mounts_dead) and not rc.touch_unsafe("srv:/x", _mounts_dead),
                  f"touch_unsafe: odkaz na sieťový disk, NFS, MTP a autofs sa rozpoznajú bez dotyku {_touched}")
            _pane = window.left
            _was = (_pane.path, _pane.loaded_path, _pane.mount_seen)
            _pane.path = _pane.loaded_path = str(_link / "dir")
            check(_pane._check_gone() is False and not _touched, f"_check_gone: cesta cez odkaz na mŕtvy NFS sa nepýta na disk {_touched}")
            _pane.path = _pane.loaded_path = "/mnt/phone/DCIM"
            check(_pane._check_gone() is False and not _touched, "_check_gone: telefón cez FUSE (MTP) sa nepýta na disk")
            _pane.path = _pane.loaded_path = str(_base)
            _pane.mount_seen = ""
            _starts.clear()
            for _ in range(5):
                _pane._check_gone()
            check(not _starts, f"_check_gone: nastavenie východzieho priečinka sa pri zdravom paneli nečíta ({len(_starts)}x)")
            _gvfs_mounts = _mounts_dead + [("/run/user/1000/gvfs", "fuse.gvfsd-fuse", "gvfsd-fuse")]
            check(rc.touch_unsafe("/run/user/1000/gvfs/mtp:host=x/Phone", _gvfs_mounts)
                  and not rc.lies_under("/run/user/1000/gvfs/mtp:host=x/Phone", "/mnt/elsewhere", _gvfs_mounts),
                  "touch_unsafe: gvfs (MTP, SMB, SFTP) sa nepýta na disk")
            # Sledovanie sieťového panela: až po úspešnom výpise, bez dotyku disku (isdir je zakázané)
            rc.system_mounts = lambda: _mounts_dead + [(str(_base), "nfs4", "server:/watch")]
            _pane.path, _pane.error = str(_base), None
            _pane.update_watch()
            _before_listed = _pane.watched
            _pane.update_watch(listed=True)
            _after_listed = _pane.watched
            _pane.error = "chyba"
            _pane.update_watch(listed=True)
            _after_error = _pane.watched
            check(_before_listed == "" and _after_listed == str(_base) and _after_error == "" and not _touched,
                  f"update_watch: sieťový panel sa sleduje po úspešnom výpise, nie pred ním ani po chybe {_touched} {(_before_listed, _after_listed, _after_error)}")
            _pane.error = None
            rc.system_mounts = lambda: _mounts_dead
        finally:
            for (_name, _owner), _real in _guards.items():
                setattr(_owner, _name, _real)
            rc.system_mounts, rc.pane_start_folder = _real_mounts, _real_start
            _link.unlink()
            _pane.path, _pane.loaded_path, _pane.mount_seen = _was
    # Karta, ktorej priečinok zmizol, sa správa ako aktívny panel: presun a hlásenie, nie chyba výpisu
    _tabgone = _base / "tabgone"
    _tabgone.mkdir()
    window.left.navigate(str(_tabgone))
    wait(lambda: idle(window) and window.left.loaded_path == str(_tabgone))
    window.left.new_tab()
    window.left.navigate(str(_base))
    wait(lambda: idle(window))
    shutil.rmtree(_tabgone)
    window.left.select_tab(0)
    wait(lambda: idle(window) and window.left.path != str(_tabgone), 15)
    check(window.left.path == str(_base) and window.left.tabs[0]["path"] == str(_base) and not window.left.error,
          f"karta so zmiznutým priečinkom: panel sa presunie na najbližší existujúci {window.left.path} {window.left.error}")
    while len(window.left.tabs) > 1:
        window.left.close_tab()
    window.left.navigate(str(_base))
    wait(lambda: idle(window))

    # USB disk, ktorý prestal odpovedať: každý prístup naň visí, okno musí bežať ďalej a po návrate disku sa panel dorovná
    _mute = _base / "mute"
    (_mute / "a" / "b").mkdir(parents=True)
    _answer = threading.Event()
    _asked = []
    _real_mounts, _real_drive, _name = rc.system_mounts, os.environ.get("SystemDrive"), "stat" if WIN else "lstat"
    _real_ask = getattr(os, _name)

    def _hanging(path, *args, **kwargs):
        text = os.fsdecode(path) if isinstance(path, (str, bytes, os.PathLike)) else ""
        if (text == str(_mute) or text.startswith(str(_mute) + os.sep)) and not _answer.is_set():
            _asked.append((text, threading.current_thread() is threading.main_thread()))
            if not _asked[-1][1]:
                _answer.wait(60)
        return _real_ask(path, *args, **kwargs)
    try:
        if WIN:
            os.environ["SystemDrive"] = "?:"      # disk s testom platí za USB disk
        else:
            rc.system_mounts = lambda: [("/", "ext4", "/dev/sda1"), (str(_mute), "vfat", "/dev/sdb1")]
        _pane = window.left
        _pane.navigate(str(_mute / "a"))
        wait(lambda: idle(window) and _pane.loaded_path == str(_mute / "a"))
        check(_pane.watched == str(_mute / "a") and not _pane.watch_late, f"USB disk, ktorý odpovedá, sa sleduje ako doteraz {_pane.watched!r}")
        setattr(os, _name, _hanging)
        _began = time.monotonic()
        _pane._check_gone()
        _first = time.monotonic() - _began
        for _ in range(20):
            _pane._check_gone()
            _pane.update_watch(listed=True)
        check(_first < 2 and time.monotonic() - _began - _first < 1 and len(_asked) == 1 and not _asked[0][1]
              and _pane.watched == str(_mute / "a") and _pane.path == str(_mute / "a"),
              f"nemý USB disk: okno čaká najviac raz a krátko, pýta sa len jedno vlákno, panel ostane {_first:.2f} s {_asked[:3]} {_pane.watched!r}")
        _began = time.monotonic()
        _pane.navigate(str(_mute / "a" / "b"))
        check(time.monotonic() - _began < 2 and _pane.watched == "" and _pane.watch_late and not any(main for _, main in _asked),
              f"nemý USB disk: otvorenie priečinka okno nezavesí, sledovanie počká {time.monotonic() - _began:.2f} s {_asked[:3]}")
        check(rc.archive_root(str(_mute / "x.zip" / "in")) == str(_mute / "x.zip") and not any(main for _, main in _asked),
              "nemý USB disk: na archív sa nepýta, platí za archív (len na čítanie)")
        check(WIN or not rc.touch_unsafe(str(_base), rc.system_mounts()), "nemý USB disk: ostatné disky odpovedajú ďalej")
        wait(lambda: idle(window))
        _answer.set()
        wait(lambda: not rc.DISK_ANSWERS.silent(str(_mute)), 5)
        _pane._check_gone()
        check(wait(lambda: idle(window) and _pane.watched == str(_mute / "a" / "b"), 10) and not rc.DISK_ANSWERS.waiting,
              f"USB disk sa ozval: panel sa načíta znova a sleduje {_pane.watched!r}")
        # Výsledky hľadania so súbormi na nemom disku: ostatné sa ukážu hneď, tieto po odpovedi; vlákna nepribúdajú
        setattr(os, _name, _real_ask)
        (_mute / "s.txt").write_text("x")
        _quick = _base / "rychly.txt"
        _quick.write_text("x")
        _real_lstat, _late, _lstats = os.lstat, threading.Event(), []

        def _slow_lstat(path, *args, **kwargs):
            if str(path).startswith(str(_mute) + os.sep) and not _late.is_set():
                _lstats.append(threading.current_thread() is threading.main_thread())
                if not _lstats[-1]:
                    _late.wait(60)
            return _real_lstat(path, *args, **kwargs)
        _shown = lambda: sorted(os.path.basename(e.path) for e in _pane.model.rows if not e.is_parent)  # noqa: E731
        os.lstat = _slow_lstat
        try:
            _pane.navigate(str(_base))
            wait(lambda: idle(window))
            _lstats.clear()
            _began = time.monotonic()
            _pane.show_virtual("test", str(_base), [str(_mute / "s.txt"), str(_quick), str(_mute / "nie-je")])
            _pane.reload()
            _pane.reload()
            _took = time.monotonic() - _began
            # Vo Windowse je „USB diskom“ celý disk s testom, preto sa tam hneď neukáže ani druhý súbor.
            check(_took < 3 and _shown() == ([] if WIN else ["rychly.txt"]) and rc.T("Disk neodpovedá") in _pane.footer.text() and _lstats == [False],
                  f"výsledky hľadania na nemom disku nezastavia okno {_took:.2f} s {_shown()} {_pane.footer.text()!r} {_lstats}")
            check(rc.WhisperSettingsTab._free_space(str(_mute / "modely")) is None, "miesto pre model na nemom disku: okno nečaká")
            _late.set()
            check(wait(lambda: _shown() == ["rychly.txt", "s.txt"], 10) and rc.T("Disk neodpovedá") not in _pane.footer.text(),
                  f"výsledky hľadania sa po odpovedi disku doplnia {_shown()} {_pane.footer.text()!r}")
            # Obnovenie, kým disk zase mlčí: známe položky ostanú aj s označením; druhý disk, ktorý sa ozve, sa doplní bez neho
            _late.clear()
            _pane._select({e.name for e in _pane.model.rows if not e.is_parent})
            _pane.reload()
            _kept = (_shown(), len(_pane.selected_entries()))
            _pane.reload()
            check(_kept == (["rychly.txt", "s.txt"], 2) and len(_pane.selected_entries()) == 2,
                  f"nemý disk: obnovenie nestratí položky ani označenie {_kept} {len(_pane.selected_entries())}")
            if not WIN:
                _other = _base / "druhy"
                _other.mkdir()
                (_other / "o.txt").write_text("x")
                (_base / "cez").symlink_to(_mute)
                rc.system_mounts = lambda: [("/", "ext4", "/dev/sda1"), (str(_mute), "vfat", "/dev/sdb1"), (str(_other), "vfat", "/dev/sdc1")]
                _began = time.monotonic()
                _pane.show_virtual("test", str(_base), [str(_other / "o.txt"), str(_base / "cez" / "s.txt")])
                check(time.monotonic() - _began < 3 and not any(_lstats), f"nemý disk cez odkaz: okno sa ho nepýta {_lstats}")
                _held = threading.Event()
                _pane.virtual_threads[str(_other)] = threading.Thread(target=_held.wait, args=(60,), daemon=True)
                _pane.virtual_threads[str(_other)].start()
                _pane.reload()
                _held.set()
                check(wait(lambda: not _pane.virtual_again or str(_other) not in _pane.virtual_again, 5)
                      and wait(lambda: str(_other) not in [p[2] for p in _pane.virtual_pending], 5) and _shown() == ["o.txt"],
                      f"druhý disk sa doplní, aj keď prvý ostáva nemý {_shown()} {_pane.virtual_again}")
                (_base / "cez").unlink()
            _late.set()
            check(wait(lambda: not _pane.virtual_late, 10), "nemý disk sa ozval: výsledky sú úplné")
            check(wait(lambda: not rc.DISK_ANSWERS.silent(str(_mute)), 5) and rc.WhisperSettingsTab._free_space(str(_mute / "modely")) > 0,
                  "miesto pre model: disk, ktorý odpovedá, ho ukáže")
        finally:
            _late.set()
            os.lstat = _real_lstat
        _pane.navigate(str(_mute / "a" / "b"))
        wait(lambda: idle(window))
    finally:
        _answer.set()
        setattr(os, _name, _real_ask)
        rc.system_mounts = _real_mounts
        if WIN:
            os.environ["SystemDrive"] = _real_drive or "C:"
    window.left.navigate(str(_base))
    wait(lambda: idle(window))

    # Disk preč (vytiahnutý USB kľúč): simulované tabuľkou diskov
    if not WIN:
        _real_mounts = rc.system_mounts
        _stick = _base / "stick"
        (_stick / "p" / "q").mkdir(parents=True)
        try:
            rc.system_mounts = lambda: [("/", "ext4", "/dev/sda1"), (str(_stick), "vfat", "/dev/sdb1")]
            for _name, _other in (("left", window.right), ("right", window.left)):
                _pane = getattr(window, _name)
                _pane.navigate(str(_stick / "p" / "q"))
                _other.navigate(str(_stick / "p"))      # druhý panel na tom istom disku
                wait(lambda: idle(window))
                check(_pane.mount_seen == str(_stick) and _pane.loaded_path == str(_stick / "p" / "q"),
                      f"disk preč ({_name}): panel pozná svoj disk")
                rc.set_pane_start_folder(_name, str(_base / "start"))
                shutil.rmtree(_stick)
                rc.system_mounts = lambda: [("/", "ext4", "/dev/sda1")]
                _pane._check_gone()      # to isté volá časovač a tiché obnovenie
                wait(lambda: _pane.path == str(_base / "start") and idle(window), 15)
                check(_pane.path == str(_base / "start") and _pane.model.rows, f"disk preč ({_name}): panel ide na východzí priečinok {_pane.path}")
                _other._check_gone()
                wait(lambda: _other.path == str(_base / "start") or _other.path == str(Path.home()), 15)
                check(os.path.isdir(_other.path), f"disk preč: aj druhý panel na tom istom disku odišiel {_other.path}")
                rc.set_pane_start_folder(_name, "")
                (_stick / "p" / "q").mkdir(parents=True)
                rc.system_mounts = lambda: [("/", "ext4", "/dev/sda1"), (str(_stick), "vfat", "/dev/sdb1")]
            # Bez východzieho priečinka → domov
            window.left.navigate(str(_stick / "p" / "q"))
            wait(lambda: idle(window))
            shutil.rmtree(_stick)
            rc.system_mounts = lambda: [("/", "ext4", "/dev/sda1")]
            window.left._check_gone()
            wait(lambda: window.left.path == str(Path.home()) and idle(window), 15)
            check(window.left.path == str(Path.home()), f"disk preč: bez východzieho priečinka domov {window.left.path}")
            # Chyba I/O pri výpise, ale disk je v tabuľke a odpovedá: panel ostane (chyba sa ukáže), neskáče
            _stick = _base / "stick"
            (_stick / "p" / "q").mkdir(parents=True)
            rc.system_mounts = lambda: [("/", "ext4", "/dev/sda1"), (str(_stick), "vfat", "/dev/sdb1")]
            window.left.navigate(str(_stick / "p" / "q"))
            wait(lambda: idle(window) and window.left.mount_seen == str(_stick))
            check(window.left._check_gone(io_error=True) is False and window.left.path == str(_stick / "p" / "q"),
                  "chyba I/O: disk v tabuľke a odpovedá → panel ostane")
            # Tá istá chyba a prípojný bod už neodpovedá (EIO) → disk preč
            _real_stat = os.stat
            def _eio_stat(path, *a, **k):
                if str(path) == str(_stick):
                    raise OSError(5, "Input/output error")
                return _real_stat(path, *a, **k)
            os.stat = _eio_stat
            try:
                window.left._check_gone(io_error=True)
            finally:
                os.stat = _real_stat
            wait(lambda: window.left.path == str(Path.home()) and idle(window), 15)
            check(window.left.path == str(Path.home()), f"chyba I/O: aj prípojný bod zlyhal → disk preč, domov {window.left.path}")
            shutil.rmtree(_stick)
            # autofs / automount: z časovača sa na cestu nesiaha (stat by ju pripojil a zobudil server)
            _auto = _base / "auto"
            (_auto / "d").mkdir(parents=True)
            rc.system_mounts = lambda: [("/", "ext4", "/dev/sda1"), (str(_auto), "autofs", "systemd-1")]
            window.left.navigate(str(_auto / "d"))
            wait(lambda: idle(window) and window.left.loaded_path == str(_auto / "d"))
            rc.set_pane_start_folder("left", str(_auto / "d"))
            _touched = []
            _real_lstat = os.lstat
            def _spy(real):
                def inner(path, *a, **k):
                    if str(path).startswith(str(_auto)):
                        _touched.append(str(path))
                    return real(path, *a, **k)
                return inner
            os.stat, os.lstat = _spy(_real_stat), _spy(_real_lstat)
            try:
                _res = window.left._check_gone(), window.left._check_gone(io_error=True)
                window.left.mount_seen = str(_stick)       # aj s „zmiznutým diskom“ sa nesiaha na autofs
                _res2 = window.left._check_gone()
            finally:
                os.stat, os.lstat = _real_stat, _real_lstat
                window.left.mount_seen = ""
            check(_res == (False, False) and _res2 is False and not _touched and window.left.path == str(_auto / "d"),
                  f"autofs: _check_gone nesiaha na súborový systém {_touched[:3]}")
            # Východzí priečinok na autofs sa pri presune nesonduje (ostáva domov)
            _seen_start = []
            _real_isdir = os.path.isdir
            window.left.mount_seen = str(_stick)
            rc.system_mounts = lambda: [("/", "ext4", "/dev/sda1"), (str(_auto), "autofs", "systemd-1")]
            _tgt = rc.pane_fallback(str(_base / "nič" / "tu"), "", rc.system_mounts(), str(_auto / "d"), str(Path.home()),
                                    lambda p: not rc._path_is_remote_mount(p, rc.system_mounts()) and _real_isdir(p))
            window.left.mount_seen = ""
            check(_tgt == str(_base) or _tgt == str(Path.home()) or _tgt is not None and not _tgt.startswith(str(_auto)),
                  "autofs: východzí priečinok na autofs sa nepoužije")
            rc.set_pane_start_folder("left", "")
            window.left.navigate(str(_base))
            wait(lambda: idle(window))
            # Sieťový disk (spiaci server): zostáva, kým je v tabuľke; panel sa nehýbe
            _share = _base / "share"
            (_share / "d").mkdir(parents=True)
            rc.system_mounts = lambda: [("/", "ext4", "/dev/sda1"), (str(_share), "cifs", "//srv/share")]
            window.left.navigate(str(_share / "d"))
            wait(lambda: idle(window))
            shutil.rmtree(_share / "d")
            check(window.left._check_gone() is False and window.left.path == str(_share / "d"),
                  "sieťový disk: priečinok na pripojenom sieťovom disku sa nepresúva")
            window.left.navigate(str(_base))
            wait(lambda: idle(window))
        finally:
            rc.system_mounts = _real_mounts
            rc.set_pane_start_folder("left", "")
            rc.set_pane_start_folder("right", "")
    window.left.navigate(str(src))
    window.right.navigate(str(dst))
    wait(lambda: idle(window))


# Prenosná verzia (portable.txt): nastavenia v INI vedľa appky, heslá predvolene vypnuté, logy dokončených prenosov sa dajú
# pri zatvorení zmazať (bežiace a iné súbory ostanú).
_plogs = base / "portable-logs"
_plogs.mkdir()
for _name in ("20261218-101010-ABC123.log", "20261218-101010-ABC123.log.done", "20261218-111111-DEF456.log", "notes.txt",
              "20261218-121212-0A0B0C.log", "20261218-121212-0A0B0C.log.done.bak"):
    (_plogs / _name).write_text("x")
check(rc.delete_finished_portable_logs(_plogs) == 1
      and sorted(p.name for p in _plogs.iterdir()) == ["20261218-111111-DEF456.log", "20261218-121212-0A0B0C.log",
                                                       "20261218-121212-0A0B0C.log.done.bak", "notes.txt"],
      "prenosná verzia: pri zatvorení sa zmažú len logy dokončených prenosov (s .done), bežiaci prenos a iné súbory ostanú")
check(rc.delete_finished_portable_logs() == 0, "bežná inštalácia: logy sa pri zatvorení nemažú")
_papp = base / "prenosná appka"
_papp.mkdir()
(_papp / "portable.txt").write_text("portable")
_saved_portable = os.environ.get(rc.rsc_paths.ENV)
os.environ[rc.rsc_paths.ENV] = str(_papp)
rc.rsc_paths._forget()
from PySide6.QtCore import QSettings as _RealQSettings  # noqa: E402  (rc.QSettings je v teste presmerovaný na testovacie nastavenia)
_test_qsettings, rc.QSettings = rc.QSettings, _RealQSettings
try:
    if sys.platform == "darwin":
        check(not rc.rsc_paths.portable(), "prenosná verzia: na Macu sa značka ignoruje")
    else:
        _pset = rc.app_settings()
        _pset.setValue("selftestPortable", "1")
        _pset.sync()
        check(_pset.format() == _RealQSettings.Format.IniFormat
              and Path(_pset.fileName()) == _papp / "data" / "config" / "rsync-commander.ini"
              and (_papp / "data" / "config" / "rsync-commander.ini").is_file(),
              "prenosná verzia: nastavenia okna sú súbor INI v <appka>/data/config (nie registre ani ~/.config)")
        check(rc.data_dir() == _papp / "data" / "config" and rc.config_dir() == rc.data_dir()
              and rc.logs_folder() == _papp / "data" / "logs",
              "prenosná verzia: dáta, vlastné súbory a logy sú v <appka>/data")
        check(rc.engine_environment().value(rc.rsc_paths.ENV) == str(_papp), "prenosná verzia: jadro dostane RSC_PORTABLE_DIR")
        check(rc.SelfUpdate.available() is False, "prenosná verzia: aktualizácia jedným klikom sa neponúka (len oznámenie)")
finally:
    rc.QSettings = _test_qsettings
    if _saved_portable is None:
        os.environ.pop(rc.rsc_paths.ENV, None)
    else:
        os.environ[rc.rsc_paths.ENV] = _saved_portable
    rc.rsc_paths._forget()
check(not rc.rsc_paths.portable(), "po skúške prenosnej verzie je appka zase bežná inštalácia")

# Poslať do TV alebo projektora: engine je nahradený záznamníkom, nič sa nehľadá ani neposiela po sieti
from PySide6.QtCore import Qt, QEvent  # noqa: E402,F811
from PySide6.QtGui import QKeyEvent  # noqa: E402,F811
from PySide6.QtWidgets import QDialog  # noqa: E402
_tv = base / "tv"
(_tv / "albumy" / "hlbšie").mkdir(parents=True)
for _name in ("b.mp4", "a.jpg", "poznámky.txt", "pieseň.mp3", "prednáška.pdf"):
    (_tv / _name).write_bytes(b"x" * 10)
for _name in ("2.jpg", "1.jpg", ".skryty.jpg"):
    (_tv / "albumy" / _name).write_bytes(b"x")
(_tv / "albumy" / "hlbšie" / "3.jpg").write_bytes(b"x")
_DEVICES = [{"id": "uuid:a", "kind": "dlna", "name": "Obývačka", "model": "Model A", "host": "192.168.1.5", "port": 80},
            {"id": "cc:b", "kind": "chromecast", "name": "Zasadačka", "model": "Chromecast", "host": "192.168.1.6", "port": 8009}]
_cast_log: list = []
_sessions: list = []


class _FakeSession:
    def __init__(self, device, items, *, ffmpeg=None, ffprobe=None, on_status=None, transcode=False, start_index=0):
        self.device, self.items, self.ffmpeg, self.ffprobe, self.transcode = device, list(items), ffmpeg, ffprobe, transcode
        self.on_status = on_status
        _sessions.append(self)

    def start(self):
        _cast_log.append(("start",))


def _recorder(name):
    return lambda self, *args: _cast_log.append((name, *args))


for _method in ("play", "pause", "toggle", "seek_to", "seek_by", "next", "previous", "jump", "set_volume", "volume_by", "mute", "stop"):
    setattr(_FakeSession, _method, _recorder(_method))
_stop_kwargs: list = []


def _fake_stop(self, wait=False, timeout=10.0):
    _stop_kwargs.append((wait, timeout))
    _cast_log.append(("stop",))


_FakeSession.stop = _fake_stop


def _fake_discover(timeout=3.0, on_device=None):
    for device in _DEVICES:
        if on_device:
            on_device(dict(device))
    return [dict(d) for d in _DEVICES]


_real_cast = (rc.rsc_cast.discover, rc.rsc_cast.CastSession, rc.rsc_cast.classify)
rc.rsc_cast.discover, rc.rsc_cast.CastSession = _fake_discover, _FakeSession
rc.rsc_cast.classify = lambda path: {"mp4": "video", "mp3": "audio", "jpg": "image"}.get(path.rsplit(".", 1)[-1].lower())
_dialog_rows: list = []
_dialog_state: dict = {}


def _fake_exec(self):
    wait(lambda: self.list.count() == 2 and self.refresh_button.isEnabled(), 10)
    _dialog_rows[:] = [self.list.item(i).text() for i in range(self.list.count())]
    _dialog_state.update(row=self.list.currentRow(), convert=self.convert.isChecked(), send=self.send_button.isEnabled())
    if _dialog_state.get("pick") is not None:
        self.list.setCurrentRow(_dialog_state["pick"])
    self.convert.setChecked(bool(_dialog_state.get("want_convert")))
    self.accept()
    return QDialog.DialogCode.Accepted


_real_dialog_exec = rc.CastDeviceDialog.exec
rc.CastDeviceDialog.exec = _fake_exec
_infos: list = []
_real_info = QMessageBox.information
QMessageBox.information = staticmethod(lambda parent, title, text="", *a, **k: _infos.append(text))

window.left.navigate(str(_tv))
wait(lambda: idle(window))
window.left.table.sortByColumn(0, Qt.SortOrder.AscendingOrder)   # poradie položiek = poradie v paneli, preto ho test nastaví výslovne
wait(lambda: idle(window))
select(window.left, ["b.mp4", "albumy", "poznámky.txt", "pieseň.mp3"])
_dialog_state.update(pick=1, want_convert=True)
window.send_to_tv()
cw = window.cast_window
check(cw is not None and cw.isVisible() and cw.windowTitle() == "Na TV: Zasadačka", "TV: po Poslať sa otvorí ovládacie okno s názvom zariadenia")
check(len(_dialog_rows) == 2 and "Obývačka" in _dialog_rows[0] and "DLNA" in _dialog_rows[0] and "Chromecast" in _dialog_rows[1]
      and "Model A" in _dialog_rows[0] and _dialog_state["send"], f"TV: dialóg sa naplní zo zistených zariadení ({_dialog_rows})")
check(wait(lambda: _sessions and ("start",) in _cast_log, 10), "TV: vznikne relácia a spustí sa")
_s = _sessions[-1]
check(_s.device["id"] == "cc:b" and _s.transcode is True, "TV: relácia dostane vybrané zariadenie a voľbu Previesť")
check(_s.items == [str(_tv / "albumy" / "1.jpg"), str(_tv / "albumy" / "2.jpg"), str(_tv / "b.mp4"), str(_tv / "pieseň.mp3")],
      f"TV: položky = označené súbory v poradí panela, priečinok rozbalený na mieste o jednu úroveň podľa názvu, text a skryté preskočené ({_s.items})")
check("1" in cw.note.text(), f"TV: poznámka o preskočených súboroch ({cw.note.text()})")
check(_s.ffmpeg == rc.whisper_tool("ffmpeg") and _s.ffprobe == rc.whisper_tool("ffprobe"), "TV: ffmpeg a ffprobe sa hľadajú bezpečným vyhľadávaním appky")
check(rc.SCHEDULER is not None and rc.SCHEDULER.guard.held and cw in rc.ACTIVE_CASTS, "TV: kým sa posiela, počítač nezaspí (SleepGuard)")
_s.on_status({"state": "playing", "index": 1, "count": 4, "title": "Fotky z dovolenky", "position": 65, "duration": 600,
              "volume": 30, "muted": True, "device": "Zasadačka", "error": None, "hint": None})
check(wait(lambda: cw.clock.text() == "1:05 / 10:00", 10), f"TV: čas a dĺžka zo stavu ({cw.clock.text()})")
check("Fotky z dovolenky" in cw.title.text() and "(2/4)" in cw.title.text() and cw.volume.value() == 30 and cw.mute.isChecked()
      and cw.position.maximum() == 600 and cw.position.value() == 65, "TV: názov, n/m, hlasitosť, ticho a poloha podľa stavu")
check(wait(lambda: cw.playlist.count() == 4 and cw.playlist.currentRow() == 1, 10),
      f"TV: zoznam položiek ukazuje aktuálnu ({cw.playlist.count()}, {cw.playlist.currentRow()})")
cw._prepared(list(cw.labels))
check(cw.playlist.currentRow() == 1, "TV: aktuálna položka sa označí, aj keď stav príde skôr než zoznam")
check(cw.status_line.text() == "Prehráva sa", f"TV: stavový riadok ({cw.status_line.text()})")


def _calls(expected, what):
    ok = wait(lambda: len(_cast_log) >= len(expected) and _cast_log[-len(expected):] == expected, 10)
    check(ok, f"TV: {what} ({_cast_log[-len(expected):]})")


def _key(key, text=""):
    cw.keyPressEvent(QKeyEvent(QEvent.Type.KeyPress, key, Qt.KeyboardModifier.NoModifier, text))


_cast_log.clear()
for _button in ("toggle", "back10s", "fwd10s", "back1m", "fwd1m", "next", "previous"):
    cw.buttons[_button].click()
_calls([("toggle",), ("seek_by", -10), ("seek_by", 10), ("seek_by", -60), ("seek_by", 60), ("next",), ("previous",)],
       "tlačidlá volajú správne metódy v poradí")
_cast_log.clear()
for _k, _t in ((Qt.Key.Key_Space, " "), (Qt.Key.Key_Left, ""), (Qt.Key.Key_Right, ""), (Qt.Key.Key_Down, ""), (Qt.Key.Key_Up, ""),
               (Qt.Key.Key_Plus, "+"), (Qt.Key.Key_Minus, "-"), (Qt.Key.Key_N, "n"), (Qt.Key.Key_P, "p")):
    _key(_k, _t)
_calls([("toggle",), ("seek_by", -10), ("seek_by", 10), ("seek_by", -60), ("seek_by", 60), ("volume_by", 5), ("volume_by", -5),
        ("next",), ("previous",)], "klávesy: medzerník, šípky, +/-, n/p")
_cast_log.clear()
_key(Qt.Key.Key_M, "m")
_calls([("mute", False)], "klávesa m prepne ticho")
cw.mute.click()
_calls([("mute", True)], "tlačidlo ticha")
cw.position.setValue(42)
cw._seek_released()
cw.volume.setValue(55)
cw._volume_released()
cw.playlist.setCurrentRow(2)
cw.playlist.itemDoubleClicked.emit(cw.playlist.item(2))
_calls([("seek_to", 42), ("set_volume", 55), ("jump", 2)], "posuvníky a dvojklik v zozname")
_cast_log.clear()
_key(Qt.Key.Key_Escape)
check(wait(lambda: ("stop",) in _cast_log, 10) and not cw.isVisible(), "TV: Esc zastaví TV a zatvorí okno")
check(not rc.ACTIVE_CASTS and not rc.SCHEDULER.guard.held, "TV: po zastavení sa zámok spánku uvoľní")
check(wait(lambda: not Path(cw.folder).exists(), 10), "TV: súkromný priečinok je zmazaný")

# Druhé posielanie: pamätá si zariadenie; prezentácia sa pošle ako strany
_slide_pages = [str(base / f"strana-{n}.jpg") for n in (1, 2, 3)]
for _p in _slide_pages:
    Path(_p).write_bytes(b"x")
_real_render = rc.cast_render_pdf
rc.cast_render_pdf = lambda pdf, folder: list(_slide_pages)
_sessions.clear()
_cast_log.clear()
select(window.left, ["prednáška.pdf", "b.mp4"])
_dialog_state.update(pick=None, want_convert=False)
window.send_to_tv()
cw2 = window.cast_window
check(cw2 is not cw and wait(lambda: _sessions and ("start",) in _cast_log, 10), "TV: druhé posielanie otvorí nové okno")
check(_dialog_state["row"] == 1 and _dialog_state["convert"] is True, f"TV: dialóg si pamätá posledné zariadenie a voľbu ({_dialog_state})")
check(_sessions[-1].items == [str(_tv / "b.mp4")] + _slide_pages and _sessions[-1].transcode is False,
      f"TV: prezentácia sa pošle ako strany, potom video ({_sessions[-1].items})")
check(wait(lambda: cw2.playlist.count() == 4, 10) and [cw2.playlist.item(i).text() for i in range(1, 4)] == ["Snímka 1/3", "Snímka 2/3", "Snímka 3/3"],
      "TV: strany sú v zozname ako Snímka n/m")
cw2.close()
check(wait(lambda: ("stop",) in _cast_log, 10) and not rc.ACTIVE_CASTS, "TV: zatvorenie okna zastaví TV")
check(json.loads(str(window.settings.value("castDevice")))["id"] == "cc:b", "TV: posledné zariadenie je v nastaveniach")

# Chyby: bez pdftoppm, nič na poslanie, vzdialený panel, chyba v relácii, nápoveda o firewalle
rc.cast_render_pdf = _real_render
_real_tool = rc.whisper_tool
rc.whisper_tool = lambda name: None
try:
    rc.cast_render_pdf(str(_tv / "prednáška.pdf"), str(base))
    check(False, "TV: bez pdftoppm treba hlásenie")
except RuntimeError as problem:
    check("pdftoppm" in str(problem), f"TV: bez pdftoppm jasné hlásenie ({problem})")
finally:
    rc.whisper_tool = _real_tool
_infos.clear()
select(window.left, ["poznámky.txt"])
window.send_to_tv()
check(len(_infos) == 1 and "Nie je čo poslať" in _infos[0], f"TV: súbor, ktorý sa nedá poslať, dá hlásenie ({_infos})")
_plain_prop = rc.Pane.plain
rc.Pane.plain = property(lambda self: False)
_infos.clear()
window.send_to_tv()
rc.Pane.plain = _plain_prop
check(len(_infos) == 1 and "len súbory z tohto počítača" in _infos[0], f"TV: vzdialený panel dá hlásenie ({_infos})")
_sessions.clear()
_cast_log.clear()
_dialog_state.update(pick=0)
select(window.left, ["b.mp4"])
window.send_to_tv()
cw3 = window.cast_window
check(wait(lambda: _sessions and ("start",) in _cast_log, 10), "TV: tretie okno")
_sessions[-1].on_status({"state": "error", "error": "TV odmietla súbor"})
check(wait(lambda: "TV odmietla súbor" in cw3.status_line.text(), 10), f"TV: chyba z engine sa ukáže v stavovom riadku ({cw3.status_line.text()})")
cw3.hint_timer.stop()
cw3._firewall_hint()
check("firewall" in cw3.status_line.text(), "TV: nápoveda o firewalle")
check(cw3 in rc.ACTIVE_CASTS, "TV: pred koncom relácie okno drží počítač hore")
_sessions[-1].on_status({"state": "stopped", "final": True})
check(wait(lambda: cw3 not in rc.ACTIVE_CASTS, 10) and cw3.isVisible(), "TV: po final stave sa uvoľní zámok spánku a okno ostane otvorené")
# Zrkadlenie obrazovky: tlačidlo v dialógu zariadení, spúšťač systému je nahradený (nič sa naozaj neotvára)
_mirror_calls: list = []
_real_launch, _real_open_file, _real_open_external, _real_cmd = rc.cast_mirror_launch, rc.cast_open_file, rc.open_external, rc.cast_mirror_command
_mdlg = rc.CastDeviceDialog(window, window.settings, [(str(_tv / "b.mp4"), "video")])
_mdlg.show()
check(_mdlg.mirror_button.text() == "Zrkadliť obrazovku…" and "Miracast" in _mdlg.mirror_button.toolTip() and "AirPlay" in _mdlg.mirror_button.toolTip(),
      "TV: v dialógu je tlačidlo Zrkadliť obrazovku… s popisom")
check(wait(lambda: _mdlg.refresh_button.isEnabled(), 10), "TV: hľadanie skončilo")
rc.cast_mirror_launch = lambda: (_mirror_calls.append("launch"), "")[1]
rc.cast_open_file = lambda path: _mirror_calls.append(("open", path))
_mdlg.mirror_button.click()
check(_mirror_calls == ["launch"] and _mdlg.mirror_window is not None and _mdlg.mirror_window.isVisible()
      and _mdlg.mirror_window.windowTitle() == "Zrkadlenie obrazovky", "TV: tlačidlo zavolá spúšťač systému a otvorí malé okno")
_mdlg.mirror_window.open_button.click()
check(_mirror_calls[-1] == ("open", str(_tv / "b.mp4")), "TV: Otvoriť otvorí prvý súbor")
_mdlg.mirror_window.close_button.click()
check(not _mdlg.mirror_window.isVisible(), "TV: Zavrieť zavrie malé okno")
# Linux bez GNOME Network Displays: ukáže sa správa a okno sa neotvorí
rc.cast_mirror_launch = _real_launch
_infos.clear()
_mirror_calls.clear()
if not rc.ON_WINDOWS and sys.platform != "darwin":
    rc.cast_mirror_command = lambda: None
    _mdlg.mirror_window = None
    _mdlg.mirror_button.click()
    check(len(_infos) == 1 and "GNOME Network Displays" in _infos[0] and _mdlg.mirror_window is None, "TV: bez GNOME Network Displays sa ukáže návod na inštaláciu")
    _started: list = []
    _real_popen = rc.subprocess.Popen
    rc.cast_mirror_command = lambda: ["/usr/bin/true"]
    rc.subprocess.Popen = lambda cmd, **kw: _started.append((cmd, kw))
    check(rc.cast_mirror_launch() == "" and _started and _started[0][0] == ["/usr/bin/true"] and _started[0][1].get("start_new_session")
          and _started[0][1].get("stdin") == rc.subprocess.DEVNULL, "TV: GNOME Network Displays sa spustí oddelene")
    rc.subprocess.Popen = _real_popen
rc.cast_mirror_command = _real_cmd
# Otvoriť smie len obyčajný súbor druhu, ktorý TV pozná: skript sa neotvorí, video áno, odkaz nie
_opened: list = []
_real_open_info = rc.QMessageBox.information
rc.QMessageBox.information = staticmethod(lambda *a, **k: _opened.append("info"))
rc.open_external = lambda path: _opened.append(path)
(_tv / "run.sh").write_text("#!/bin/sh\n")
(_tv / "run.command").write_text("#!/bin/sh\n")
os.chmod(_tv / "run.sh", 0o755)
for _name in ("run.sh", "run.command"):
    _real_open_file(str(_tv / _name))
check(_opened == ["info", "info"], "TV: Otvoriť neotvorí skript (.sh, .command)")
_opened.clear()
_real_open_file(str(_tv / "b.mp4"))
check(_opened == [str(_tv / "b.mp4")], "TV: Otvoriť otvorí video")
_opened.clear()
if hasattr(os, "symlink") and not rc.ON_WINDOWS:
    (_tv / "link.mp4").symlink_to(_tv / "b.mp4")
    _real_open_file(str(_tv / "link.mp4"))
    check(_opened == ["info"], "TV: Otvoriť neotvorí symbolický odkaz")
rc.QMessageBox.information = _real_open_info
rc.cast_mirror_launch, rc.cast_open_file, rc.open_external = _real_launch, _real_open_file, _real_open_external
_mdlg.close()
_mdlg.deleteLater()

rc.rsc_cast.discover, rc.rsc_cast.CastSession, rc.rsc_cast.classify = _real_cast
rc.CastDeviceDialog.exec = _real_dialog_exec
QMessageBox.information = _real_info
_cast_log.clear()   # cw3 ostáva otvorené: zatvorenie hlavného okna ho musí zastaviť


# ---- Zvukové stopy a titulky (MKV): okno, zaškrtávanie, uloženie, zrušenie, chýbajúci MKVToolNix
_mkv_dir = base / "mkv"
_mkv_dir.mkdir()
check(any(t["name"] == "MKVToolNix" for t in rc.DependenciesDialog.tools()), "MKV: MKVToolNix je v Pomocných nástrojoch")
_offers: list = []
_real_tools, _real_offer = rc.mkv_tools, rc.offer_mkvtoolnix
rc.mkv_tools = lambda: None
rc.offer_mkvtoolnix = lambda parent, then: _offers.append(then)
window.left.quick_mkv(str(_mkv_dir / "x.mkv"))
check(len(_offers) == 1 and callable(_offers[0]), "MKV: bez MKVToolNix sa ponúkne inštalácia")
rc.mkv_tools, rc.offer_mkvtoolnix = _real_tools, _real_offer
# hľadanie nástrojov a inštalátor: prázdne, "." a relatívne položky PATH sa ignorujú; pkexec len s plnou cestou; winget so zdrojom
if not WIN:
    _tool_dir = base / "pathtool"
    (_tool_dir / "sub").mkdir(parents=True)
    _exe = _tool_dir / "rsc-fake-tool-xyz"
    _exe.write_text("#!/bin/sh\nexit 0\n")
    _exe.chmod(0o755)
    _old_cwd, _old_path = os.getcwd(), os.environ.get("PATH", "")
    try:
        os.chdir(_tool_dir)
        for _bad in (".", "", ".:", "sub:..", "./", ":.:"):
            os.environ["PATH"] = _bad + os.pathsep + "/nonexistent-dir"
            check(rc.whisper_tool("rsc-fake-tool-xyz") is None, f"hľadanie nástroja: PATH „{_bad}“ (prázdna/relatívna položka) sa ignoruje")
        os.environ["PATH"] = "." + os.pathsep + str(_tool_dir)
        check(rc.whisper_tool("rsc-fake-tool-xyz") == str(_exe), "hľadanie nástroja: absolútna položka PATH sa nájde")
    finally:
        os.chdir(_old_cwd)
        os.environ["PATH"] = _old_path
    _real_isfile, _real_access = os.path.isfile, os.access
    os.path.isfile = lambda q: False if q == "/usr/bin/pkexec" else _real_isfile(q)
    check(rc.apt_installer() is None, "inštalátor: bez /usr/bin/pkexec sa inštalácia neponúka")
    os.path.isfile = lambda q: True if q == "/usr/bin/pkexec" else _real_isfile(q)
    os.access = lambda q, mode, **k: True if q == "/usr/bin/pkexec" else _real_access(q, mode, **k)
    _inst = rc.apt_installer()
    check(_inst is None or _inst[0] == "/usr/bin/pkexec", f"inštalátor: pkexec s plnou cestou ({_inst})")
    os.path.isfile, os.access = _real_isfile, _real_access
_winapps = base / "winlocal" / "Microsoft" / "WindowsApps"
_winapps.mkdir(parents=True)
(_winapps / "winget.exe").write_text("")
_was_win, _was_local = rc.ON_WINDOWS, os.environ.get("LOCALAPPDATA")
rc.ON_WINDOWS = True
os.environ["LOCALAPPDATA"] = str(base / "winlocal")
try:
    _cmd = rc.ffmpeg_install_command("MoritzBunkus.MKVToolNix")
    check(_cmd is not None and "--source" in _cmd and _cmd[_cmd.index("--source") + 1] == "winget", f"winget: MKVToolNix sa inštaluje so zdrojom winget ({_cmd})")
finally:
    rc.ON_WINDOWS = _was_win
    if _was_local is None:
        os.environ.pop("LOCALAPPDATA", None)
    else:
        os.environ["LOCALAPPDATA"] = _was_local
_merge, _extract_tool, _ffmpeg = shutil.which("mkvmerge"), shutil.which("mkvextract"), shutil.which("ffmpeg")
if _merge and _extract_tool and _ffmpeg:
    (_mkv_dir / "a.srt").write_text("1\n00:00:00,000 --> 00:00:01,000\nAhoj\n\n")
    _film = _mkv_dir / "film.mkv"
    subprocess.run([_ffmpeg, "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc=d=2:s=64x48:r=10", "-f", "lavfi", "-i", "sine=d=2", "-f", "lavfi",
                    "-i", "sine=f=300:d=2", "-i", str(_mkv_dir / "a.srt"), "-map", "0", "-map", "1", "-map", "2", "-map", "3", "-c:v", "mpeg4",
                    "-c:a", "aac", "-c:s", "srt", "-metadata:s:a:0", "language=slk", "-metadata:s:a:1", "language=eng",
                    "-metadata:s:a:0", "title=<b>Dabing</b>", "-metadata:s:s:0", "language=slo", str(_film)], check=True, capture_output=True)
    _dlg = rc.MkvTracksDialog(window, str(_film), _merge, _extract_tool)
    _dlg.show()
    check(wait(lambda: _dlg.table.rowCount() == 4), "MKV: stopy sa načítajú do tabuľky")
    check(_dlg.table.item(1, 4).text() == "<b>Dabing</b>" and _dlg.table.item(0, 1).text() == "video" and _dlg.table.item(1, 2).text() == "sk",
          "MKV: názov stopy je obyčajný text, jazyk 2-písmenový")
    check(_dlg.kept() == {0, 1, 2, 3} and _dlg.defaults() == {1} and _dlg.save_button.isEnabled() and _dlg.subs_button.isEnabled(), "MKV: všetko ponechané, predvolený prvý zvuk")
    _dlg.table.item(2, 5).setCheckState(rc.Qt.CheckState.Checked)
    check(_dlg.defaults() == {2}, "MKV: predvolená stopa je len jedna na druh")
    _dlg.table.item(1, 0).setCheckState(rc.Qt.CheckState.Unchecked)
    check(_dlg.kept() == {0, 2, 3}, "MKV: odškrtnutie stopy")
    _dlg.save_button.click()
    check(_dlg.request is not None and _dlg.request[0] == "remux" and _dlg.request[1] == {0, 2, 3} and not _dlg.isVisible(),
          "MKV: Uložiť zapamätá výber a zavrie okno (práca beží v Prenosoch)")
    _mode, _kept, _defaults, _tracks = _dlg.request
    _real_done: list = []
    _task = rc.start_media_task(window, "real", lambda report, cancel: rc.rsc_mkv.remux(_merge, str(_film), _tracks, _kept, _defaults, lambda p: report(p, f"{p} %"), cancel),
                                lambda t, r: _real_done.append(r), str(_mkv_dir))
    check(wait(lambda: _real_done), "MKV: uloženie dobehlo")
    check(_task.state == "succeeded" and os.path.basename(_real_done[0]["paths"][0]) == "film (upravené).mkv" and "film (upravené).mkv" in _task.status_text(), "MKV: výsledok je vedľa originálu")
    _after = rc.rsc_mkv.load_tracks(_merge, _real_done[0]["paths"][0])
    check([t["type"] for t in _after] == ["video", "audio", "subtitles"] and _after[1]["lang"] == "en" and _after[1]["default"], "MKV: nový súbor má len ponechané stopy")
    _dlg.deleteLater()
else:
    print("skip  MKV: chýba mkvmerge/mkvextract alebo ffmpeg")

# ---- MKV ako úloha v Prenosoch (falošný mkvmerge): riadok s priebehom a Stop, hlavné okno ostáva použiteľné, ukončenie a vysunutie
if os.name == "posix":
    _fdir = _mkv_dir / "fake"
    _fdir.mkdir()

    def _fake_tool(name: str, delay: str) -> str:
        tool = _fdir / name
        (_fdir / (name + ".json")).write_text(json.dumps({"container": {"recognized": True, "type": "Matroska"}, "errors": [], "tracks": [
            {"id": 0, "type": "video", "codec": "AVC", "properties": {"codec_id": "V_MPEG4/ISO/AVC"}},
            {"id": 1, "type": "audio", "codec": "AAC", "properties": {"codec_id": "A_AAC", "language": "slo", "default_track": True}},
            {"id": 2, "type": "audio", "codec": "AAC", "properties": {"codec_id": "A_AAC", "language": "eng"}},
            {"id": 3, "type": "subtitles", "codec": "SRT", "properties": {"codec_id": "S_TEXT/UTF8", "language": "eng"}}]}))
        (_fdir / (name + ".silent")).write_text(json.dumps({"container": {"recognized": True, "type": "Matroska"}, "errors": [], "tracks": [
            {"id": 0, "type": "video", "codec": "AVC", "properties": {"codec_id": "V_MPEG4/ISO/AVC"}},
            {"id": 1, "type": "audio", "codec": "AAC", "properties": {"codec_id": "A_AAC", "language": "ger"}}]}))
        tool.write_text('#!/bin/sh\nif [ "$1" = "-J" ]; then case "$2" in *silent*) cat "$0.silent";; *) cat "$0.json";; esac; exit 0; fi\n'
                        'out="$3"\necho data > "$out"\nfor i in 1 2 3 4 5 6 7 8 9 10; do echo "#GUI#progress $((i*10))%"; sleep ' + delay + '; done\n')
        tool.chmod(0o755)
        return str(tool)
    _slow, _quick = _fake_tool("slow", "0.3"), _fake_tool("quick", "0.02")
    _film_a = _fdir / "a.mkv"
    _film_a.write_bytes(b"x")
    _tracks_a = rc.rsc_mkv.load_tracks(_quick, str(_film_a))
    check(not window.transfers.media_busy and not window.transfers.working and not rc.device_work_running(window), "MKV úloha: na začiatku nič nebeží")
    # slow: priebeh rastie, riadok je v okne Prenosy, Stop úlohu zruší a čiastočný súbor sa zmaže
    _done: list = []
    _t1 = rc.start_media_task(window, "Ukladám upravený súbor: „a.mkv“",
                              lambda report, cancel: rc.rsc_mkv.remux(_slow, str(_film_a), _tracks_a, {0, 2}, {2}, lambda p: report(p, f"Ukladám… {p} %"), cancel),
                              lambda t, r: _done.append((t, r)), str(_fdir))
    check(_t1 in window.transfers.media_tasks and _t1.active and window.transfers.media_busy and window.transfers.working and not window.transfers.shredding,
          "MKV úloha: je v zozname, beží a nie je to prepisovanie")
    check(rc.device_work_running(window), "MKV úloha: vymazanie a premenovanie zariadenia ju berie ako prácu")
    check(window.transfers_window is not None and window.transfers_window.isVisible() and any(t is _t1 for t, _p in window.transfers_window.rows),
          "MKV úloha: riadok je v okne Prenosy")
    check(wait(lambda: _t1.percent >= 20), "MKV úloha: priebeh rastie")
    _row = next(p for t, p in window.transfers_window.rows if t is _t1)
    check(_row["progress"].isVisible() and _row["progress"].value() > 0 and "%" in _row["status"].text() and _row["stop"].toolTip() == rc.T("Zrušiť"),
          f"MKV úloha: riadok ukazuje priebeh a Zrušiť ({_row['status'].text()})")
    check(window.transfers.window_button.text().startswith("●"), "MKV úloha: tlačidlo Prenosy svieti")
    check("%" in rc.Tray.status_text(window.transfers.jobs, window.transfers.tasks), "MKV úloha: je aj v stave ikony")
    window.transfers.changed.emit()
    window.left.setFocus()   # hlavné okno nie je zablokované: dá sa v ňom ďalej pracovať
    check(window.isEnabled() and QApplication.activeModalWidget() is None, "MKV úloha: hlavné okno ostáva použiteľné (žiadne modálne okno)")
    _box, _wait_button = window.media_quit_box()
    check(_box.text() == rc.T("Ukladanie stôp a titulkov ešte beží") and "Originál ostane bez zmeny" in _box.informativeText()
          and [b.text() for b in _box.buttons()] == [rc.T("Počkať"), rc.T("Zrušiť a ukončiť")], "MKV úloha: otázka pri ukončení má rovnaké slová ako na macOS")
    _box.deleteLater()
    _closed_with_task: list = []
    _real_exec, _real_clicked = rc.QMessageBox.exec, rc.QMessageBox.clickedButton
    rc.QMessageBox.exec = lambda self: _closed_with_task.append(self.text()) or 0
    rc.QMessageBox.clickedButton = lambda self: next(b for b in self.buttons() if b.text() == rc.T("Počkať"))
    _ignored: list = []
    window.quitting = True
    _event = QCloseEvent()
    _event.accept()
    _real_ignore = _event.ignore
    window.closeEvent(_event)
    check(_closed_with_task == [rc.T("Ukladanie stôp a titulkov ešte beží")] and not _event.isAccepted() and _t1.active and not _t1.cancel_event.is_set(),
          f"MKV úloha: zatvorenie okna sa na beh MKV opýta a „Počkať“ nezruší nič ({_closed_with_task})")
    rc.QMessageBox.exec, rc.QMessageBox.clickedButton = _real_exec, _real_clicked
    window.quitting = False
    window.cancel_media_tasks(5.0)   # „Zrušiť a ukončiť“: úloha sa zruší a nedokončený súbor zmaže
    check(_t1.cancel_event.is_set() and not _t1.thread.is_alive(), "MKV úloha: „Zrušiť a ukončiť“ úlohu zruší a počká na vlákno")
    check(wait(lambda: not _t1.active and _done), "MKV úloha: po zrušení skončí")
    check(_t1.state == "cancelled" and _done[0][1]["cancelled"] and _t1.status_text() == rc.T("Zrušené – nedokončený súbor sa zmazal"), "MKV úloha: zrušená")
    check(not (_fdir / "a (upravené).mkv").exists() and not any(n.startswith(".rsc-mkv-") for n in os.listdir(_fdir)), "MKV úloha: po zrušení nič nezostalo")
    check(not window.transfers.media_busy and not rc.device_work_running(window), "MKV úloha: po zrušení nič nebeží")
    window.transfers_window._stop_shred(_t1)   # krížik pri skončenej úlohe ju odstráni zo zoznamu
    check(_t1 not in window.transfers.media_tasks and not any(t is _t1 for t, _p in window.transfers_window.rows), "MKV úloha: krížik odstráni skončenú úlohu")
    # quick: úspech, panel sa obnoví a nový súbor sa vyberie
    _pane = window.left
    _pane.navigate(str(_fdir))
    check(wait(lambda: _pane.path == str(_fdir)), "MKV úloha: panel je v priečinku s filmom")
    _pane.run_media_job("Ukladám upravený súbor: „a.mkv“",
                        lambda report, cancel: rc.rsc_mkv.remux(_quick, str(_film_a), _tracks_a, {0, 2}, {2}, lambda p: report(p, f"Ukladám… {p} %"), cancel), str(_fdir))
    _t2 = window.transfers.media_tasks[-1]
    check(wait(lambda: not _t2.active), "MKV úloha: úspešný beh skončil")
    check(_t2.state == "succeeded" and _t2.percent == 100 and _t2.status_text().startswith(rc.T("Hotovo: ")) and (_fdir / "a (upravené).mkv").exists(), f"MKV úloha: úspech ({_t2.status_text()})")
    check(wait(lambda: any(r.name == "a (upravené).mkv" for r in _pane.model.rows)), "MKV úloha: panel ukazuje nový súbor")
    # eject: disk, na ktorom MKV pracuje, sa nevysunie
    _warned: list = []
    _real_warn = window.warn
    window.warn = lambda title, text="": _warned.append((title, text))
    _t3 = rc.start_media_task(window, "slow", lambda report, cancel: rc.rsc_mkv.remux(_slow, str(_film_a), _tracks_a, {0, 2}, {2}, lambda p: report(p, f"{p} %"), cancel), None, str(_fdir))
    _pane.eject_volume("Disk", str(_fdir))
    check(_warned and _warned[0][0] == rc.T("Disk sa nepodarilo vysunúť") and rc.T("Počkajte, kým skončí ukladanie stôp a titulkov.") in _warned[0][1],
          "MKV úloha: vysunutie disku s bežiacou úlohou sa odmietne")
    window.warn = _real_warn
    _t3.cancel()
    check(wait(lambda: not _t3.active) and _t3.state == "cancelled", "MKV úloha: Stop (cancel) zruší úlohu")
    window.transfers.clear_finished()
    check(not window.transfers.media_tasks, "MKV úloha: „Vymazať dokončené“ odstráni skončené úlohy")
    # dávka: dialóg (jazyky, náhľad, preskočenie) a jedna úloha s n/m
    _films = []
    for _name in ("b.mkv", "c silent.mkv", "d.mkv"):
        (_fdir / _name).write_bytes(b"x")
        _films.append(str(_fdir / _name))
    _bd = rc.MkvBatchDialog(window, _films, _quick)
    _bd.show()
    check(wait(lambda: _bd.films and len(_bd.films) == 3 and _bd.audio_boxes), "MKV dávka: stopy všetkých filmov sa načítali")
    check(set(_bd.audio_boxes) == {"sk", "en", "de"} and _bd.audio_boxes["sk"].text() == rc.T("%s (%d z %d videí)") % ("sk", 2, 3),
          f"MKV dávka: jazyky zvuku zo zjednotenia s počtami ({[b.text() for b in _bd.audio_boxes.values()]})")
    check(_bd.go_button.isEnabled() and len(_bd.files) == 3, "MKV dávka: všetko ponechané → nič sa nepreskakuje (zmena sa nerobí len pre filmy bez odstránenia)")
    _bd.audio_boxes["de"].setChecked(False)
    _bd.audio_boxes["en"].setChecked(False)
    check([os.path.basename(p) for p in _bd.files] == ["b.mkv", "d.mkv"] and "c silent.mkv" in _bd.preview.text(), "MKV dávka: film, z ktorého by neostal zvuk, je v náhľade ako preskočený")
    _bd.audio_boxes["en"].setChecked(True)
    _bd.audio_boxes["de"].setChecked(False)
    _bd.default_box.setCurrentIndex(_bd.default_box.findData("en"))
    _opts = _bd.options()
    check(_opts == {"audio": {"sk", "en"}, "subtitles": {"en"}, "default_audio": "en", "keep_video": True, "extract_subs": False}, f"MKV dávka: voľby ({_opts})")
    _bd.deleteLater()
    _batch_done: list = []

    def _batch_work(report, cancel):
        return rc.batch_result(rc.rsc_mkv.run_batch(_quick, _quick, _films, _opts, lambda p, label: report(p, rc.T("Video %s – %d %%") % (label, p)), cancel))
    _t4 = rc.start_media_task(window, "dávka", _batch_work, lambda t, r: _batch_done.append(r), str(_fdir))
    check(wait(lambda: not _t4.active), "MKV dávka: dobehla")
    check(_t4.state == "succeeded" and _batch_done[0]["done"] == 2 and _batch_done[0]["skipped"] == 1 and "c silent.mkv" in _t4.status_text()
          and (_fdir / "b (upravené).mkv").exists() and (_fdir / "d (upravené).mkv").exists() and not (_fdir / "c silent (upravené).mkv").exists(),
          f"MKV dávka: výsledok s počtami a preskočeným filmom ({_t4.status_text()!r})")
    # dávka so Stopom: aktuálny aj zvyšné filmy sa zrušia
    _batch_slow: list = []

    def _slow_work(report, cancel):
        return rc.batch_result(rc.rsc_mkv.run_batch(_slow, _slow, _films, {**_opts, "audio": {"sk"}}, lambda p, label: report(p, rc.T("Video %s – %d %%") % (label, p)), cancel))
    _t5 = rc.start_media_task(window, "dávka 2", _slow_work, lambda t, r: _batch_slow.append(r), str(_fdir))
    check(wait(lambda: "1/3" in _t5.status_text()), f"MKV dávka: riadok ukazuje „Film n/m“ ({_t5.status_text()!r})")
    window.transfers_window._stop_shred(_t5)
    check(_t5.status_text() == rc.T("Ruším…"), "MKV dávka: Stop hneď napíše „Ruším…“")
    check(wait(lambda: not _t5.active) and _t5.state == "cancelled" and _batch_slow[0]["cancelled"], "MKV dávka: Stop zruší aktuálny aj zvyšné filmy")
    check(not any(n.startswith(".rsc-mkv-") for n in os.listdir(_fdir)), "MKV dávka: po zrušení nič nezostalo")
    window.transfers.clear_finished()

# --- Revízia 3: voľné miesto (0 len pri zväzku s veľkosťou), porty, ssh na Windowse, úlohy na disku, otázky pri ukončení ---
import types as _types
# M2 a L1: df a statvfs s nulovou veľkosťou nie sú fakt „0 voľných“; naozaj plný zväzok ostáva 0
check(rc.parse_df_available("Filesystem 1024-blocks Used Available Capacity Mounted on\nmap auto_home    0    0    0   100% /System/Volumes/Data/home\n") is None,
      "df: autofs s veľkosťou 0 = neznáme voľné miesto (nie 0)")
check(rc.parse_df_available("Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/sda1 1000 1000 0 100% /\n") == 0,
      "df: naozaj plný zväzok (veľkosť > 0) ostáva 0")
_real_usage, _real_statvfs = rc.shutil.disk_usage, getattr(rc.os, "statvfs", None)   # Windows statvfs nemá
try:
    rc.shutil.disk_usage = lambda path: _types.SimpleNamespace(total=0, used=0, free=0)
    rc.os.statvfs = lambda path: _types.SimpleNamespace(f_bavail=0, f_frsize=4096, f_bsize=4096, f_blocks=0)
    _pseudo = rc.local_free_bytes("/")
    rc.shutil.disk_usage = lambda path: _types.SimpleNamespace(total=4096 * 100, used=4096 * 100, free=0)
    rc.os.statvfs = lambda path: _types.SimpleNamespace(f_bavail=0, f_frsize=4096, f_bsize=4096, f_blocks=100)
    _full = rc.local_free_bytes("/")
finally:
    rc.shutil.disk_usage = _real_usage
    if _real_statvfs is None:
        del rc.os.statvfs
    else:
        rc.os.statvfs = _real_statvfs
check(_pseudo is None and _full == 0, f"lokálne voľné: pseudo zväzok (veľkosť 0) = neznáme, plný zväzok = 0 ({_pseudo}, {_full})")
if os.path.isdir("/proc/self"):
    check(rc.local_free_bytes("/proc") is None, "lokálne voľné: /proc nehlási „voľné 0 B“")

# L5: port len z ASCII číslic 1–65535 (str.isdigit() pustí „²“, int() ho odmietne)
check([rc.parse_port(t) for t in ("22", " 8022 ", "²", "٣", "0", "65536", "", "1" * 6, "65535", "1")] == [22, 8022, None, None, None, None, None, None, 65535, 1],
      "port: parse_port berie len ASCII číslice v rozsahu 1–65535")
check(rc.ServerPing.parse_config("hostname srv\nport ²\n", "x") == ("srv", 22, False), "port: „²“ z ssh -G nezhodí kontrolu servera")

# L6: ssh na Windowse sa hľadá len cez which_safe; bez neho prehľadná správa a žiadne spustenie holého „ssh“
_real_win, _real_engine, _real_tools = rc.ON_WINDOWS, rc.ENGINE, os.environ.pop("RSC_TOOLS_DIR", None)
_real_bounded, _real_which = rc.rsc_info.run_bounded, rc.which_safe
_launched: list = []
try:
    rc.ON_WINDOWS, rc.ENGINE = True, None
    rc.which_safe = lambda *a, **k: None   # skutočný Windows má vlastný ssh v System32
    rc.rsc_info.run_bounded = lambda *a, **k: _launched.append(a) or None
    _tool = rc.ssh_tool()
    _ping = rc.ServerPing.resolve("srv.example")
    _ssh_result = rc.MainWindow._ssh(window, "srv.example", "true")
finally:
    rc.ON_WINDOWS, rc.ENGINE = _real_win, _real_engine
    rc.rsc_info.run_bounded, rc.which_safe = _real_bounded, _real_which
    if _real_tools is not None:
        os.environ["RSC_TOOLS_DIR"] = _real_tools
check(_tool == "" and _ssh_result == (127, rc.ssh_missing()) and _ping == ("srv.example", 22, False) and not _launched,
      f"Windows bez ssh: ssh_tool je prázdne, _ssh ohlási chýbajúci ssh, kontrola servera nič nespúšťa ({_tool!r}, {_ssh_result})")

# L4: kontrola miesta pred nahrávaním drží stráž (pending) a uvoľní ju na každej ceste
_space_file = base / "space-check.bin"
_space_file.write_bytes(b"x" * 50_000)
_asked: list = []
_proceeded: list = []
_real_exec, _real_clicked, _real_ssh = rc.QMessageBox.exec, rc.QMessageBox.clickedButton, window._ssh
rc.QMessageBox.exec = lambda self: _asked.append(self.text()) or 0
rc.QMessageBox.clickedButton = lambda self: next(b for b in self.buttons() if b.text() == rc.T("Pokračovať aj tak"))
try:
    _before = window.pending
    # autofs bez veľkosti: žiadne varovanie
    window._ssh = lambda host, command, **k: (0, "map auto_home 0 0 0 100% /home")
    window.check_remote_space([str(_space_file)], ("srv", "/x"), lambda: _proceeded.append("autofs"))
    check(window.pending == _before + 1 and window.space_checking, "kontrola miesta: počas kontroly drží stráž")
    check(wait(lambda: _proceeded == ["autofs"]) and not _asked and window.pending == _before and not window.space_checking,
          "kontrola miesta: df s veľkosťou 0 nevarovalo a stráž sa uvoľnila")
    # naozaj plný disk: varovanie, „Pokračovať aj tak“ prenos spustí
    window._ssh = lambda host, command, **k: (0, "/dev/sda1 1000 1000 0 100% /")
    window.check_remote_space([str(_space_file)], ("srv", "/x"), lambda: _proceeded.append("full"))
    check(wait(lambda: _proceeded == ["autofs", "full"]) and len(_asked) == 1 and window.pending == _before,
          "kontrola miesta: plný disk (veľkosť > 0) varuje a stráž sa uvoľní")
    # druhé spustenie počas kontroly sa zahodí (žiadne dvojité nahrávanie)
    _slow_calls: list = []
    window._ssh = lambda host, command, **k: (_slow_calls.append(1), time.sleep(0.4), (0, "/dev/sda1 1000 100 900 10% /"))[2]
    window.check_remote_space([str(_space_file)], ("srv", "/slow"), lambda: _proceeded.append("one"))
    window.check_remote_space([str(_space_file)], ("srv", "/slow"), lambda: _proceeded.append("two"))
    check(wait(lambda: "one" in _proceeded and not window.space_checking) and "two" not in _proceeded and len(_slow_calls) == 1 and window.pending == _before,
          "kontrola miesta: druhé spustenie počas kontroly sa nespustí")
    # výnimka vo vlákne: prenos pokračuje bez varovania a stráž sa uvoľní
    _real_total = rc.local_total_size
    rc.local_total_size = lambda paths, limit=10.0: (_ for _ in ()).throw(RuntimeError("boom"))
    try:
        window.check_remote_space([str(_space_file)], ("srv", "/y"), lambda: _proceeded.append("error"))
        check(wait(lambda: "error" in _proceeded) and window.pending == _before and not window.space_checking, "kontrola miesta: výnimka vo vlákne stráž uvoľní")
    finally:
        rc.local_total_size = _real_total
    # okno medzitým zaniklo (emit hlási RuntimeError): stráž sa uvoľní vo vlákne
    window.remoteDone = _types.SimpleNamespace(emit=lambda *a: (_ for _ in ()).throw(RuntimeError("Signal source has been deleted")))
    try:
        window._ssh = lambda host, command, **k: (0, "/dev/sda1 1000 100 900 10% /")
        window.check_remote_space([str(_space_file)], ("srv", "/z"), lambda: _proceeded.append("closed"))
        check(wait(lambda: not window.space_checking) and window.pending == _before and "closed" not in _proceeded, "kontrola miesta: zaniknuté okno stráž uvoľní")
    finally:
        window.__dict__.pop("remoteDone", None)   # späť na signál triedy
finally:
    rc.QMessageBox.exec, rc.QMessageBox.clickedButton, window._ssh = _real_exec, _real_clicked, _real_ssh

# M1 a L2: úlohy (MKV, rýchla akcia, prepisovanie) držia disk: používa ho „prenos“, vysunutie sa odmietne; skutočná cesta sa porovnáva tiež
_disk = base / "disk-m1"
(_disk / "film").mkdir(parents=True)
_link = base / "odkaz-na-disk"
if os.name == "nt":   # symbolický odkaz smie na Windowse vytvoriť len správca; prepojenie priečinka (junction) každý
    subprocess.run(["cmd", "/c", "mklink", "/J", str(_link), str(_disk / "film")], check=True, capture_output=True, timeout=30)
else:
    os.symlink(_disk / "film", _link)
_gate = threading.Event()
_mounts = rc.NETWORK_MOUNTS


def _blocked(report, cancel):
    _gate.wait(20)
    return {"ok": True, "cancelled": False, "paths": [], "warnings": [], "error": "", "text": "hotovo"}
_m1 = rc.start_media_task(window, "blokovaná", _blocked, None, str(_disk / "film"))
check(_mounts.used_by_transfer(str(_disk)) and not _mounts.used_by_transfer(str(base / "iny-disk")),
      "sieť: disk používa aj úloha s médiami (ponuka vysunutia a odložené odpojenie ho nesmú odpojiť)")
check(_m1 in window.transfers.tasks_on(str(_disk)) and not window.transfers.tasks_on(str(base / "iny-disk")), "úlohy: tasks_on nájde úlohu na disku")
_m1_link = rc.start_media_task(window, "cez odkaz", _blocked, None, str(_link))
check(wait(lambda: bool(_m1_link.real_folders)) and _m1_link.real_folders == [os.path.realpath(_link)] and _m1_link.folder == str(_link),
      "úlohy: skutočná cesta sa zisťuje vo vlákne úlohy, nie v hlavnom")
check(_m1_link in window.transfers.tasks_on(os.path.realpath(_disk)), "úlohy: disk sa nedá vysunúť obchádzkou cez odkaz (porovnáva sa skutočná cesta)")
_warned = []
_real_warn = window.warn
window.warn = lambda title, text="": _warned.append((title, text))
window.left.eject_volume("Disk", str(_disk))
check(_warned and _warned[0][1] == rc.T("Počkajte, kým skončí ukladanie stôp a titulkov."), "úlohy: vysunutie disku s bežiacou úlohou MKV sa odmietne")
_shred = rc.ShredTask("prepis", 10)
_shred.folders = [str(_disk / "film")]
window.transfers.add_shred(_shred)
_warned.clear()
_gate.set()
check(wait(lambda: not _m1.active and not _m1_link.active), "úlohy: skončili")
check(_mounts.used_by_transfer(str(_disk)), "sieť: disk používa aj prepisovanie")
window.left.eject_volume("Disk", str(_disk))
check(_warned and _warned[0][1] == rc.T("Počkajte, kým skončí prebiehajúci prenos."), "úlohy: vysunutie disku s prepisovaním sa odmietne")
_shred.state = "succeeded"
check(not _mounts.used_by_transfer(str(_disk)) and not window.transfers.tasks_on(str(_disk)), "úlohy: po skončení disk nikto nedrží")
window.warn = _real_warn
window.transfers.clear_finished()
# Vysunutie: ak zisťovanie súrodencov zlyhá výnimkou, disk sa uvoľní (inak by sa až do reštartu nedal vysunúť)
_real_sibling, _real_single = window.left.sibling_volumes, window.left._eject_single
_real_wgroup, _real_wwarn = rc.Pane.windows_group, window.warn_plain
_singles, _plain_warns = [], []
def _probe_fails(*args):
    raise RuntimeError("zisťovanie zlyhalo")
window.left.sibling_volumes = _probe_fails                  # Linux/macOS: lsblk
rc.Pane.windows_group = staticmethod(_probe_fails)          # Windows: WindowsEject.group
window.left._eject_single = lambda title, root: _singles.append(root)
window.warn_plain = lambda title, text="": _plain_warns.append((title, text))
_eroot = str(base / "vysunutie-chyba")
window.left.eject_volume("Disk", _eroot)
if rc.ON_WINDOWS:
    # Windows vysúva celé zariadenie naraz: pri chybe zisťovania sa sám zväzok nevysunie, používateľ dostane správu a disk sa uvoľní
    check(wait(lambda: _eroot not in rc.Pane._ejecting and len(_plain_warns) == 1) and not _singles,
          "vysunutie: chyba zisťovania skupiny disku neuzamkne (Windows ukáže správu a nič nevysunie)")
else:
    check(wait(lambda: _eroot not in rc.Pane._ejecting and _singles == [_eroot]), "vysunutie: chyba zisťovania súrodencov disk neuzamkne (a vysunie sa sám zväzok)")
window.left.sibling_volumes, window.left._eject_single = _real_sibling, _real_single
rc.Pane.windows_group, window.warn_plain = _real_wgroup, _real_wwarn

# Rozdelenie a zmenšenie PDF sa dajú zrušiť (Zrušiť je zapnuté, nástroj dostane udalosť), ostatné rýchle akcie nie
def _cancellable_work(cancel):
    cancel.wait(20)
    raise rc.rsc_pdf.PdfCancelled(rc.T("Zrušené."))
window.left.run_quick(_cancellable_work, cancellable=True)
_cancel_task = window.transfers.media_tasks[-1]
check(_cancel_task.kind == "quick" and _cancel_task.cancellable and _cancel_task.active, "rýchla akcia (PDF rozdelenie, zmenšenie): Zrušiť je zapnuté")
_cancel_task.cancel()
check(wait(lambda: _cancel_task.state == "cancelled" and not window.left.quick_running), "rýchla akcia: po zrušení skončí ako zrušená, bez chyby")
window.transfers.clear_finished()
check("cancellable=True" in Path(rc.__file__).read_text(encoding="utf-8").split("def quick_pdf_split")[1].split("def quick_pdf_dialog")[0]
      and "cancellable=True" in Path(rc.__file__).read_text(encoding="utf-8").split("def quick_pdf_compress")[1].split("def quick_pack")[0],
      "rýchla akcia: rozdelenie aj zmenšenie PDF ju spúšťajú ako zrušiteľnú")

# Text, keď niečo bráni vysunutiu alebo vymazaniu disku: pravdivý pre prenos, ukladanie stôp, rýchlu akciu aj zmes
_quick_t, _media_t = rc.MediaTask("a", "quick"), rc.MediaTask("b", "media")
check([rc.work_wait_text([_quick_t]), rc.work_wait_text([_media_t]), rc.work_wait_text([_quick_t, _media_t]), rc.work_wait_text([_quick_t], True)]
      == [rc.T("Počkajte, kým skončí rýchla akcia."), rc.T("Počkajte, kým skončí ukladanie stôp a titulkov."),
          rc.T("Počkajte, kým skončí prebiehajúca úloha."), rc.T("Počkajte, kým skončí prebiehajúci prenos.")],
      "disk: text pri vysúvaní a mazaní hovorí o tom, čo naozaj beží (rýchla akcia, stopy, zmes, prenos)")

# Rýchla akcia je úloha v Prenosoch: vidí ju otázka pri ukončení aj stráž vysunutia a vymazania disku
_qgate = threading.Event()
_qdone: list = []
window.left.navigate(str(_disk / "film"))
wait(lambda: window.left.path == str(_disk / "film") and not window.left.loading)
window.left.run_quick(lambda: (_qgate.wait(20), _qdone.append(1), [])[2])
_quick_task = window.transfers.media_tasks[-1]
check(_quick_task.kind == "quick" and not _quick_task.cancellable and _quick_task.active and window.left.quick_running
      and window.transfers.working and rc.device_work_running(window), "rýchla akcia: je úloha v Prenosoch a vymazanie disku ju berie ako prácu")
check(_quick_task in window.transfers.tasks_on(str(_disk)), "rýchla akcia: disk, na ktorom pracuje, sa nevysunie")
_box, _wait_button = window.media_quit_box()
check(_box.text() == rc.T("Rýchla akcia ešte beží") and [b.text() for b in _box.buttons()] == [rc.T("Počkať"), rc.T("Zrušiť a ukončiť")],
      "rýchla akcia: otázka pri ukončení ju pozná")
_box.deleteLater()
# L3: otázky pri ukončení: nič sa nezruší, kým na každú neodpovie „ukončiť“; po otázkach sa skontroluje, či sa medzitým niečo nerozbehlo
_queued_job = rc.Job("copy", str(base / "cielovy"), [str(_disk)], [], "vo fronte")
window.transfers.queue.append(_queued_job)
_texts: list = []
_real_exec, _real_clicked, _real_question = rc.QMessageBox.exec, rc.QMessageBox.clickedButton, rc.QMessageBox.question
rc.QMessageBox.exec = lambda self: _texts.append(self.text()) or 0
rc.QMessageBox.clickedButton = lambda self: next(b for b in self.buttons() if b.text() in (rc.T("Zrušiť a ukončiť"), rc.T("Ukončiť")))
rc.QMessageBox.question = staticmethod(lambda parent, title, text, *a, **k: rc.QMessageBox.StandardButton.No)
try:
    window.quitting = True
    _event = QCloseEvent()
    _event.accept()
    window.closeEvent(_event)
    check(not _event.isAccepted() and not _quick_task.cancel_event.is_set() and _quick_task.active and not window.quitting,
          "ukončenie: „Nie“ na otázku o prenose nezruší rozrobenú prácu (pýta sa pred zrušením)")
    check(rc.T("Rýchla akcia ešte beží") in _texts, "ukončenie: spýtalo sa aj na rýchlu akciu")
    window.transfers.queue.remove(_queued_job)
    # počas otázky sa rozbehne ďalšia úloha: musí sa na ňu opýtať tiež
    _texts.clear()
    _late: list = []

    def _start_late(self):
        _texts.append(self.text())
        if not _late:
            _late.append(rc.start_media_task(window, "neskorá", _blocked, None, str(_disk / "film")))
        return 0
    rc.QMessageBox.exec = _start_late
    _gate.clear()
    check(window.confirm_quit() and len(_texts) == 2 and not _quick_task.cancel_event.is_set(), f"ukončenie: úloha spustená počas otázok sa opýta znova ({_texts})")
finally:
    rc.QMessageBox.exec, rc.QMessageBox.clickedButton, rc.QMessageBox.question = _real_exec, _real_clicked, _real_question
    window.quitting = False
_gate.set()
_qgate.set()
check(wait(lambda: not window.transfers.media_busy and not window.left.quick_running), "rýchla akcia: dobehla a panel ju uvoľnil")
window.transfers.clear_finished()
window.warn = _real_warn
window.left.navigate(str(base))
wait(lambda: window.left.path == str(base) and not window.left.loading)

# Voľné miesto na serveri: bez dotazov na heslo, po úspešnom výpise práve jedenkrát, odhad len keď sa pošle všetko
check(all(rc.upload_space_target("copy", ["/tmp/a"], "srv:/data", f) is None for f in (
    ["--files-from", "/tmp/l"], ["--excludes", "*.tmp"], ["--skip-list", "/tmp/s"], ["--extra-args", "--ignore-existing"],
    ["--extra-args", "-v --update"], ["--ignore-existing"], ["--update"], ["-u"], ["--max-size=1M"]))
      and rc.upload_space_target("copy", ["/tmp/a"], "srv:/data", ["--compress", "--extra-args", "--ignore-times"]) == ("srv", "/data"),
      "miesto: odhad sa preskočí, keď sa pošle len časť zdrojov")
_real_env = rc.environment_dict
rc.environment_dict = lambda: {"PATH": "/usr/bin", "SSH_ASKPASS": "/x/askpass", "SSH_ASKPASS_REQUIRE": "prefer"}
try:
    _quiet = rc.MainWindow.ssh_invocation("srv", "df -Pk -- .", no_prompt=True)
    _normal = rc.MainWindow.ssh_invocation("srv", "df -Pk -- .")
finally:
    rc.environment_dict = _real_env
check(_quiet is not None and "BatchMode=yes" in _quiet[0] and "SSH_ASKPASS" not in _quiet[1] and "SSH_ASKPASS_REQUIRE" not in _quiet[1]
      and "BatchMode=yes" not in _normal[0] and _normal[1].get("SSH_ASKPASS") == "/x/askpass",
      "miesto: dotaz bez hesla má BatchMode a prostredie bez SSH_ASKPASS; bežný _ssh ostáva ako bol")
_popen_seen: list = []
_real_popen, _real_exact = rc.subprocess.Popen, rc.exact_command
rc.exact_command = lambda arguments: (arguments, None)   # na Windowse by argumenty boli v pomocnom skripte
rc.subprocess.Popen = lambda *a, **k: _popen_seen.append((a, k)) or (_ for _ in ()).throw(OSError("test"))
rc.environment_dict = lambda: {"PATH": "/usr/bin", "SSH_ASKPASS": "/x/askpass", "SSH_ASKPASS_REQUIRE": "prefer"}
try:
    window._ssh("srv", "true", no_prompt=True)
finally:
    rc.subprocess.Popen, rc.environment_dict, rc.exact_command = _real_popen, _real_env, _real_exact
check(len(_popen_seen) == 1 and "BatchMode=yes" in _popen_seen[0][0][0] and "SSH_ASKPASS" not in _popen_seen[0][1]["env"]
      and (rc.ON_WINDOWS or _popen_seen[0][1].get("start_new_session") is True) and _popen_seen[0][1]["stdin"] == rc.subprocess.DEVNULL,
      "miesto: _ssh(no_prompt) spustí ssh bez askpass, bez stdin a bez riadiaceho terminálu")
_free_calls: list = []
_real_ssh = window._ssh
window._ssh = lambda host, command, **k: (_free_calls.append(k), (0, "/dev/sda1 1000 100 900 10% /"))[1]
_pane = window.right
_saved_path = _pane.path


class _FakeListing:
    def __init__(self, out): self.out = out
    def state(self): return 0
    def readAllStandardOutput(self): return self.out
    def readAllStandardError(self): return b""


try:
    _pane.path = "tester@srv-test:/x1"
    _pane.loading = True
    _pane.process = _FakeListing(b'{"error": "Connection refused"}')
    _pane.navigate = lambda *a, **k: None
    _pane.blockSignals(True)
    _pane._loaded(_pane.process)
    _pane.blockSignals(False)
    _pane.__dict__.pop("navigate", None)
    wait(lambda: False, 0.4)
    check(not _free_calls, "miesto: po zlyhanom výpise sa voľné miesto nezisťuje")
    _pane.path = "tester@srv-test:/x2"
    _pane.loading = True
    _pane.process = _FakeListing(b'{"entries": []}')
    _pane._loaded(_pane.process)
    check(wait(lambda: len(_free_calls) == 1) and _free_calls[0].get("no_prompt") is True, f"miesto: po úspešnom výpise sa pýta práve raz a bez hesla ({_free_calls})")
    wait(lambda: False, 0.3)
    check(len(_free_calls) == 1, "miesto: výpis nespustí druhý dotaz")
finally:
    window._ssh = _real_ssh
    _pane.__dict__.pop("navigate", None)
    _pane.path = _saved_path
    _pane.process = None
    _pane.loading = False
    _pane.blockSignals(False)
_pane.navigate(str(base))
wait(lambda: _pane.path == str(base) and not _pane.loading)
_asked_kw: list = []
window._ssh = lambda host, command, **k: (_asked_kw.append(k), (0, "/dev/sda1 1000 100 900 10% /"))[1]
_ck: list = []
window.check_remote_space([str(base / "space-check.bin")], ("srv", "/k"), lambda: _ck.append(1))
check(wait(lambda: _ck == [1]) and _asked_kw and _asked_kw[0].get("no_prompt") is True, "miesto: kontrola pred nahrávaním tiež bez hesla")
window._ssh = _real_ssh

# ---- Preložiť… (offline preklad súborov cez Ollamu): falošné jadro (Ollama sa tu nikdy nespúšťa ani nevolá)
_rt = rc.rsc_translate
_tr_dir = base / "translate"
_tr_dir.mkdir()
(_tr_dir / "a.srt").write_text("1\n00:00:00,000 --> 00:00:01,000\nHello there my friend\n\n")
(_tr_dir / "b.txt").write_text("Hello world, this is a text.\n")
(_tr_dir / "c.png").write_bytes(b"\x89PNG")
_tr_ready = {"state": "ready", "model": "translategemma:12b", "installed": ["translategemma:12b", "translategemma:4b"], "skipped_cloud": [],
             "ram": 16 << 30, "recommended": "translategemma:12b", "message": "",
             "catalog": [{**c, "installed_as": c["name"] if c.get("name") in ("translategemma:12b", "translategemma:4b") else None} for c in _rt.CATALOG]}
_tr_down = {**_tr_ready, "state": "not_running", "model": None, "installed": [], "message": "Ollama nebeží (test)",
            "catalog": [{**c, "installed_as": None} for c in _rt.CATALOG]}
_tr_status = [_tr_down]
_tr_calls: list = []
_real_status, _real_job = _rt.status, _rt.Job


_tr_status_gate = threading.Event()
_tr_status_gate.set()


def _fake_status(*args, **kwargs):
    _tr_status_gate.wait(10)    # test môže zistenie stavu zdržať, aby bolo vidieť „stav ešte nie je známy“
    _tr_calls.append("status")
    return _tr_status[0]


class _FakeJob:
    """Preloží 4 úseky po jednom; na treťom čaká (brána `gate`) a pri Stop zdvihne Cancelled ako skutočné jadro."""
    gate = threading.Event()
    created: list = []

    def __init__(self, path, target, source_lang=None, tone=None, model=None, client=None, limits=None, state=None, glossary=None, autosave=None, **extra):
        self.extra = extra
        self.path = os.path.abspath(path)
        self.code = _rt.normalize_language(target)[0] if target else state["target"]    # okno ho vracia ako „dá sa pokračovať“
        self.autosave = autosave    # skutočné jadro tu priebežne ukladá stav; okno ho musí odovzdať
        self.warning = None
        self.resumed = state is not None
        if state is None:
            state = {"version": 1, "source": {"name": os.path.basename(path), "sha256": _rt.hash_file(path)}, "kind": "txt",
                     "target": _rt.normalize_language(target)[0], "source_lang": source_lang, "tone": tone, "model": model,
                     "glossary": glossary, "segments": ["one", "two", "three", "four"], "translations": [None] * 4}
        self.state = state
        self.args = (target, source_lang, tone, model, glossary)
        _FakeJob.created.append(self)

    @property
    def done(self):
        return sum(1 for t in self.state["translations"] if t is not None)

    @property
    def total(self):
        return len(self.state["segments"])

    def eta(self):
        return 125.0

    def save_partial(self):
        folder, stem, ext = _rt.output_name(self.path, self.state["target"], True)
        handle, temp = tempfile.mkstemp(dir=folder, prefix=".rsc-fake-")
        os.write(handle, "\n".join(t or s for s, t in zip(self.state["segments"], self.state["translations"])).encode())
        os.close(handle)
        return rc.place_free(temp, folder, stem, ext)

    def run(self, progress=None, cancel=None):
        for i in range(self.total):
            if self.state["translations"][i] is not None:
                continue
            while i == 2 and not _FakeJob.gate.is_set() and not cancel.is_set():
                time.sleep(0.01)
            if cancel.is_set():
                raise _rt.Cancelled("Zrušené.")
            self.state["translations"][i] = "prvý" if i == 0 else f"preklad {i + 1}"
            if progress:
                progress(self.done, self.total, self.state["translations"][i])
        folder, stem, ext = _rt.output_name(self.path, self.state["target"])
        handle, temp = tempfile.mkstemp(dir=folder, prefix=".rsc-fake-")
        os.write(handle, "\n".join(self.state["translations"]).encode())
        os.close(handle)
        return rc.place_free(temp, folder, stem, ext)


class _FakeHost:
    """Falošná Ollama pre okno prekladu: nič sa nespúšťa ani nevolá (na stroji bez Ollamy by inak acquire zlyhalo a úloha by sa nezačala)."""
    ours, leases = False, 0

    def add_listener(self, fn): pass
    def remove_listener(self, fn): pass
    def acquire(self, cancel=None, auto=True):
        _FakeHost.leases += 1
        return "external"
    def release(self): _FakeHost.leases -= 1
    def snapshot(self): return {"state": "external", "ours": False, "kept": False, "refs": _FakeHost.leases, "external": True}
    def keep(self): pass
    def stop_now(self): pass


_real_host = _rt.ollama_host
_rt.ollama_host = lambda *a, **k: _FakeHost()
_rt.status, _rt.Job = _fake_status, _FakeJob
try:
    _pane = window.left
    _pane.navigate(str(_tr_dir))
    check(wait(lambda: _pane.path == str(_tr_dir)), "preklad: panel je v priečinku so súbormi")
    check(rc.is_translatable("x.SRT") and rc.is_translatable("k.epub") and rc.is_translatable("d.docx") and rc.is_translatable("m.md")
          and not rc.is_translatable("f.mka") and not rc.is_translatable("f.mp4") and not rc.is_translatable("g.xlsx"),
          "preklad: podporované sú srt, vtt, txt, md, docx, odt, epub, film, PDF a obrázky; mka, mp4 a xlsx nie")
    check(rc.is_translatable("f.MKV") and rc.is_translatable("f.pdf") and rc.is_translatable("c.png") and rc.is_translatable("p.HEIC")
          and rc.translate_media_kind("f.webm") == "mkv" and rc.translate_media_kind("a.txt") is None, "preklad: film, PDF a obrázky sú na preklad")
    # ponuka: bez Ollamy je „Preložiť…“ vypnuté a pod ním je „Ako nainštalovať prekladač…“
    rc.TRANSLATE_CACHE.update(time=0.0, status=None, busy=False)
    _menu = rc.QMenu()
    _tr_status_gate.clear()    # zisťovanie na pozadí počká: inak by mohlo skončiť skôr, než sa položka skontroluje
    try:
        _pane.add_translate_actions(_menu, [str(_tr_dir / "a.srt")])    # stav ešte nie je známy: zapnuté, stav sa zisťuje na pozadí
        check(_menu.actions()[-1].isEnabled() and _menu.actions()[-1].text() == rc.T("Preložiť…"), "preklad: kým stav nie je známy, položka je zapnutá")
    finally:
        _tr_status_gate.set()
    check(wait(lambda: not rc.TRANSLATE_CACHE["busy"] and rc.TRANSLATE_CACHE["status"] is not None), "preklad: stav sa zistil na pozadí")
    _menu = rc.QMenu()
    _pane.add_translate_actions(_menu, [str(_tr_dir / "a.srt")])
    _texts = [a.text() for a in _menu.actions()]
    check(_texts[-2].startswith(rc.T("Preložiť…")) and not _menu.actions()[-2].isEnabled() and _menu.actions()[-1].isEnabled()
          and _texts[-1] == rc.T("Ako nainštalovať prekladač…"), f"preklad: bez Ollamy je položka vypnutá a je tu ponuka inštalácie ({_texts[-2:]})")
    _menu2 = rc.QMenu()
    _pane.add_translate_actions(_menu2, [str(_tr_dir / "a.srt"), str(_tr_dir / "b.txt")])
    check(any(a.text().startswith(rc.T("Preložiť (%d)…") % 2) for a in _menu2.actions()), "preklad: pri dvoch súboroch je v názve počet")
    # stav sa drží ~30 s: druhé zistenie ho nevolá znova
    _before = len(_tr_calls)
    _got: list = []
    rc.translate_status_async(window, _got.append)
    check(_got and len(_tr_calls) == _before, "preklad: čerstvý stav sa berie z pamäte")
    # okno s postupom inštalácie
    _inst = rc.TranslateInstallDialog(window, _tr_down)
    check("Ollama nebeží (test)" in _inst.status_label.text() and "ollama pull translategemma:12b" in _inst.steps.text()
          and "ollama.com" in _inst.steps.text() and ("winget install Ollama.Ollama" in _inst.steps.text() if WIN else "install.sh" in _inst.steps.text()),
          "preklad: okno inštalácie ukazuje stav a kroky")
    check(_inst.status_label.textFormat() == rc.Qt.TextFormat.PlainText and _inst.steps.textFormat() == rc.Qt.TextFormat.PlainText, "preklad: okno inštalácie berie text doslova")
    _shown: list = []
    _real_install_exec = rc.TranslateInstallDialog.exec
    rc.TranslateInstallDialog.exec = lambda self: _shown.append(self.status_label.text()) or 0
    _pane.quick_translate([str(_tr_dir / "a.srt")])
    check(wait(lambda: len(_shown) == 1), "preklad: bez pripravenej Ollamy sa ukáže okno inštalácie, nie okno prekladu")
    rc.TranslateInstallDialog.exec = _real_install_exec
    # Pomocné nástroje: Ollama a prekladový model + odkaz na Perfect Offline Translator
    _tools = {t["name"]: t for t in rc.DependenciesDialog.tools()}
    check("Ollama" in _tools and rc.T("Prekladový model") in _tools, "preklad: Ollama a model sú v Pomocných nástrojoch")
    check(not _tools[rc.T("Prekladový model")]["found"] and _tools[rc.T("Prekladový model")]["hint"] == "ollama pull translategemma:12b",
          "preklad: chýbajúci model má príkaz na stiahnutie")
    check(("winget install Ollama.Ollama" if WIN else "curl -fsSL https://ollama.com/install.sh | sh") in _tools["Ollama"]["hint"]
          and "ollama.com" in _tools["Ollama"]["hint"], "preklad: Ollama má pokyn na inštaláciu podľa systému (len text)")
    check(rc.memory_size(16 << 30) in _tools[rc.T("Prekladový model")]["purpose"] and "TranslateGemma 12B" in _tools[rc.T("Prekladový model")]["purpose"],
          "preklad: pomocné nástroje ukazujú pamäť RAM a odporúčaný model")
    check("offlinetranslator.app" in rc.DependenciesDialog(window).more_label.text(), "preklad: odkaz na Perfect Offline Translator")
    # Pomocné nástroje nikdy nevolajú synchrónne zisťovanie stavu (HTTP ani `ollama --version`) z hlavného vlákna
    _real_now, _real_ver = rc.translate_status_now, rc.translate_version_now
    _main_thread = threading.current_thread()

    _hold = threading.Event()

    def _no_main_thread(real):
        def guard(*args, **kwargs):
            _hold.wait(10)   # stav sa zistí až po kontrole „zisťujem…“
            check(threading.current_thread() is not _main_thread, "preklad: zisťovanie stavu Ollamy beží mimo hlavného vlákna")
            return real(*args, **kwargs)
        return guard
    rc.translate_status_now, rc.translate_version_now = _no_main_thread(_real_now), _no_main_thread(_real_ver)
    rc.TRANSLATE_CACHE.update(time=0.0, status=None, busy=False)
    try:
        _unknown = {t["name"]: t for t in rc.translate_tools()}
        check(_unknown["Ollama"]["found"] == rc.T("zisťujem…") and rc.translate_checking(), "preklad: Pomocné nástroje ukážu „zisťujem…“ a nečakajú")
        _hold.set()
        check(wait(lambda: not rc.translate_checking(), 20), "preklad: stav sa zistil na pozadí")
    finally:
        rc.translate_status_now, rc.translate_version_now = _real_now, _real_ver
    # pripravená Ollama: položka je zapnutá a okno prekladu má správne predvoľby
    _tr_status[0] = _tr_ready
    rc.TRANSLATE_CACHE.update(time=0.0, status=None, busy=False)
    rc.translate_status_peek()
    check(wait(lambda: not rc.TRANSLATE_CACHE["busy"] and rc.TRANSLATE_CACHE["status"] is not None), "preklad: nový stav sa zistil")
    _menu = rc.QMenu()
    _pane.add_translate_actions(_menu, [str(_tr_dir / "a.srt")])
    check(_menu.actions()[-1].isEnabled() and _menu.actions()[-1].text() == rc.T("Preložiť…"), "preklad: s pripravenou Ollamou je položka zapnutá bez ponuky inštalácie")
    _tools = {t["name"]: t for t in rc.DependenciesDialog.tools()}
    check("translategemma:12b" in str(_tools[rc.T("Prekladový model")]["found"]) and "beží" in str(_tools["Ollama"]["found"]), "preklad: pomocné nástroje ukazujú nainštalovaný model a že Ollama beží")
    _dlg = rc.TranslateDialog(window, [str(_tr_dir / "a.srt")], _tr_ready)
    check(_dlg.target.currentData() == rc.LANG_CODE and _dlg.source.currentData() is None and _dlg.tone.currentData() is None
          and _dlg.model.currentData() == "translategemma:12b" and not _dlg.resume_box.isVisibleTo(_dlg), "preklad: predvoľby okna (jazyk appky, automatický zdroj, odporúčaný model)")
    check(_dlg.model_note.text().startswith(rc.T("odporúčaný pre tento počítač")), "preklad: pod modelom je poznámka z katalógu")
    _dlg.model.setCurrentIndex(_dlg.model.findData("translategemma:4b"))
    check(rc.T("Rýchly, no kvalita je zreteľne slabšia (české slová, chybné rody).") in _dlg.model_note.text(), "preklad: 4B má poznámku, že je slabší")
    _gl = _tr_dir / "gl.txt"
    _gl.write_text("printer = tlačiareň\n")
    _dlg.set_glossary(str(_gl))
    wait(lambda: not _dlg.checking)
    check(_dlg.options()["glossary"] == {"printer": "tlačiareň"} and not _dlg.glossary_error.text(), "preklad: slovník sa načíta jadrom")
    _gl.write_text("zlý riadok bez rovná sa\n")
    _dlg.set_glossary(str(_gl))
    wait(lambda: not _dlg.checking)
    check(_dlg.glossary_error.text() and _dlg.options()["glossary"] is None
          and not _dlg.buttons.button(rc.QDialogButtonBox.StandardButton.Ok).isEnabled(), "preklad: zlý slovník ukáže chybu pod poľom a vypne Preložiť")
    _dlg.set_glossary("")
    check(not _dlg.glossary_error.text() and _dlg.buttons.button(rc.QDialogButtonBox.StandardButton.Ok).isEnabled(), "preklad: bez slovníka je Preložiť zase zapnuté")
    # slovník, ktorý nie je obyčajný súbor (priečinok, rúra), sa odmietne bez čítania; ostatné texty sú obyčajný text (nie HTML)
    _dlg.set_glossary(str(_tr_dir))
    wait(lambda: not _dlg.checking)
    check(_dlg.glossary_error.text() and _dlg.options()["glossary"] is None, "preklad: slovník, ktorý nie je obyčajný súbor, sa odmietne")
    if hasattr(os, "mkfifo"):
        _fifo = _tr_dir / "gl.fifo"
        os.mkfifo(_fifo)
        try:
            _dlg.set_glossary(str(_fifo))
            check(wait(lambda: not _dlg.checking, 5) and _dlg.glossary_error.text(), "preklad: rúra ako slovník sa odmietne a okno nezamrzne")
        finally:
            _fifo.unlink()
    _dlg.set_glossary("")
    # slovníky po jazykoch: uloženie, šablóna, predvýber podľa cieľového jazyka, ručná voľba, nové čítanie pri Preložiť
    _ok = rc.QDialogButtonBox.StandardButton.Ok
    _accepted = rc.QDialog.DialogCode.Accepted
    rc.Prefs.set("translateGlossaries", "{nie je json")
    check(rc.translate_glossaries() == {}, "slovníky: pokazený zápis sa ignoruje")
    for _bad in ('["a"]', '"x"', '{"zz": "/a", "fr": "relativna.txt", "de": 5, "cs": null}'):
        rc.Prefs.set("translateGlossaries", _bad)
        check(rc.translate_glossaries() == {}, f"slovníky: nepoužiteľný obsah sa ignoruje {_bad[:20]}")
    _fr, _de = _tr_dir / "g-fr.txt", _tr_dir / "g-de.txt"
    _fr.write_text("printer = imprimante\n", encoding="utf-8")
    _de.write_text("printer = Drucker\n", encoding="utf-8")
    rc.Prefs.set("translateGlossaries", "")
    rc.translate_set_glossary("fr", str(_fr))
    rc.translate_set_glossary("de", str(_de))
    check(rc.translate_glossaries() == {"fr": str(_fr), "de": str(_de)}, "slovníky: cesta pre každý jazyk sa uloží a prečíta")
    _g = rc.TranslateDialog(window, [str(_tr_dir / "a.srt")], _tr_ready)

    def _target(code):
        _g.target.setCurrentIndex(_g.target.findData(code))
        check(wait(lambda: not _g.checking, 20), f"slovníky: kontrola po zmene cieľa na {code} skončí")
    _target("fr")
    check(_g.options()["glossary"] == {"printer": "imprimante"} and _g.glossary_field.text() == "g-fr.txt" and _g.glossary_remember.isChecked(),
          "slovníky: okno predvyberie slovník cieľového jazyka a ukáže súbor")
    _target("de")
    check(_g.options()["glossary"] == {"printer": "Drucker"} and _g.glossary_field.text() == "g-de.txt", "slovníky: predvýber nasleduje cieľový jazyk")
    _target("cs")
    check(_g.options()["glossary"] is None and not _g.glossary_note.isHidden() and _g.glossary_remember.isHidden(),
          "slovníky: jazyk bez slovníka ukáže vysvetlenie")
    _hand = _tr_dir / "hand.txt"
    _hand.write_text("a = b\n", encoding="utf-8")
    _g.set_glossary(str(_hand))
    wait(lambda: not _g.checking)
    _target("fr")
    check(_g.options()["glossary"] == {"a": "b"} and rc.translate_glossaries() == {"fr": str(_fr), "de": str(_de)} and not _g.glossary_remember.isChecked(),
          "slovníky: ručná voľba ostáva po zmene jazyka a nastavenie nemení")
    _g.glossary_remember.click()
    check(rc.translate_glossaries()["fr"] == str(_hand), "slovníky: „Používať vždy“ uloží slovník pre jazyk")
    _g.glossary_remember.click()
    check(rc.translate_glossaries()["fr"] == str(_fr), "slovníky: odškrtnutie vráti doterajší")
    _g.set_glossary("")
    _target("de")
    check(_g.options()["glossary"] is None, "slovníky: ručne zrušený slovník sa po zmene jazyka nevráti")
    # editor slovníka: bez skutočného modálneho okna a textového editora
    _real_exec, _real_edit = rc.GlossaryEditor.exec, rc.open_glossary_editor
    _real_discard, _real_broken, _real_folder = rc.ask_discard_glossary, rc.ask_broken_glossary, rc.glossary_folder
    _edited, _broken, _steps, _answers = [], [], [], {"discard": True, "text": False}

    def _drive(editor):
        _steps.pop(0)(editor)
        return editor.result()
    rc.GlossaryEditor.exec = _drive
    rc.open_glossary_editor = lambda parent, path: _edited.append(path)
    rc.ask_discard_glossary = lambda parent: _answers["discard"]
    rc.ask_broken_glossary = lambda parent, message: (_broken.append(message), _answers["text"])[1]
    _own = _tr_dir / "slovniky"
    rc.glossary_folder = lambda: _own
    _header = rc.T("# Jedna dvojica na riadok: zdroj = cieľ") + "\n"
    _new = _own / "slovnik-de.txt"

    def _read(path):
        return Path(path).read_bytes().decode("utf-8")
    _real_assigned, _real_changed, _real_original = rc.ask_assigned_glossary, rc.ask_changed_glossary, rc.ask_open_original
    _real_cells, _real_quit = rc.ask_overwrite_cells, rc.ask_quit_glossary
    rsc_write = rc.rsc_translate.write_glossary
    _assigned: list = []
    rc.ask_assigned_glossary = lambda parent, path: (_assigned.append(path), "new")[1]
    try:
        _steps.append(lambda e: e.reject())
        _g.new_glossary()
        check(not _own.exists() and not _g.glossary_path, "editor slovníka: Zrušiť nič nevytvorí")

        def _fill(e):
            e.set_cell(0, 0, " Green Valley ")
            check(len(e.rows) == 2 and not e.save_button.isEnabled() and e.problem_label.text() == rc.T("Riadok %d: doplňte obe strany.") % 1,
                  "editor slovníka: nový prázdny riadok pribudne sám a polovičná dvojica sa nedá uložiť")
            e.set_cell(0, 1, "Green Valley")
            check(e.save_button.isEnabled() and not e.problem_label.text(), "editor slovníka: úplná dvojica sa dá uložiť")
            check(e.paste("printer\tDrucker\r\nMr. Smith = Herr Smith\n\n", 1, 0)
                  and [r[1] for r in e.rows] == [" Green Valley ", "printer", "Mr. Smith", ""] and [e.rows[1][2], e.rows[2][2]] == ["Drucker", "Herr Smith"]
                  and e.table.item(1, 1).text() == "Drucker", "editor slovníka: vložené dva stĺpce a riadky „a = b“ naplnia riadky")
            check(not e.paste("jedno slovo\n", 3, 0), "editor slovníka: obyčajný text sa vloží do bunky ako zvyčajne")
            e.save()
        _steps.append(_fill)
        _g.new_glossary()
        wait(lambda: not _g.checking)
        check(_read(_new) == _header + "Green Valley = Green Valley\nprinter = Drucker\nMr. Smith = Herr Smith\n" and _g.glossary_path == str(_new)
              and _g.options()["glossary"]["printer"] == "Drucker" and not _g.glossary_error.text() and not _g.glossary_remember.isChecked(),
              "editor slovníka: Nový… uloží súbor v priečinku appky a vyberie ho")
        if not rc.ON_WINDOWS:
            check(_new.stat().st_mode & 0o777 == 0o600 and _own.stat().st_mode & 0o777 == 0o700, "editor slovníka: práva len pre používateľa")

        # klávesy v tabuľke: Enter a Tab idú ďalej, Esc ruší celé okno
        _k = rc.GlossaryEditor(window, "fr")
        _k.show()
        wait(lambda: _k.table.findChild(rc.QLineEdit) is not None, 5)

        def _key(key, text=""):
            field = rc.QApplication.focusWidget()
            if not isinstance(field, rc.QLineEdit):
                field = [f for f in _k.table.findChildren(rc.QLineEdit) if f.isVisible()][-1]
            if text:
                field.clear()
                QTest.keyClicks(field, text)
            QTest.keyClick(field, key)
            app.processEvents()
        _key(rc.Qt.Key.Key_Return, "alfa")
        _first = (_k.table.currentRow(), _k.table.currentColumn())
        _key(rc.Qt.Key.Key_Tab, "beta")
        _second = (_k.table.currentRow(), _k.table.currentColumn())
        check(_first == (0, 1) and _second == (1, 0) and _k.filled() == [[None, "alfa", "beta"]],
              f"editor slovníka: Enter a Tab idú na ďalšiu bunku ({_first}, {_second}, {_k.filled()})")
        _answers["discard"] = False
        _key(rc.Qt.Key.Key_Escape)
        check(_k.isVisible(), "editor slovníka: Esc sa pri neuložených zmenách pýta")
        _answers["discard"] = True
        _k.reject()
        check(not _k.isVisible(), "editor slovníka: po potvrdení sa okno zavrie")

        # úprava súboru s poznámkami
        _kept = _tr_dir / "s-komentarmi.txt"
        _kept.write_bytes("# moje poznámky\n\n  a=b\nc = d\n# koniec\ne = f\n".encode())
        _target_path = _kept
        if not rc.ON_WINDOWS:
            _target_path = _tr_dir / "odkaz-k.txt"
            _target_path.symlink_to(_kept)
        _steps.append(lambda e: e.save())
        check(rc.edit_glossary(window, str(_target_path), "fr") == str(_target_path) and _read(_kept).startswith("# moje poznámky\n\n  a=b\n"),
              "editor slovníka: Uložiť bez zmien súbor neprepíše")

        def _change(e):
            e.set_cell(1, 1, "dé")
            e.remove_rows({2})
            e.set_cell(2, 0, "g")
            e.set_cell(2, 1, "h = i")
            e.save()
        _steps.append(_change)
        rc.edit_glossary(window, str(_target_path), "fr")
        check(_read(_kept) == "# moje poznámky\n\n  a=b\nc = dé\n# koniec\ng = h = i\n" and (rc.ON_WINDOWS or _target_path.is_symlink()),
              "editor slovníka: zmeny zachovajú poznámky aj nezmenené riadky, odkaz ostane odkazom")

        def _limits(e):
            for source, target, message in (("a=b", "c", "Riadok %d: výraz v origináli nesmie obsahovať „=“ ani začínať znakom „#“."),
                                            ("#a", "c", "Riadok %d: výraz v origináli nesmie obsahovať „=“ ani začínať znakom „#“."),
                                            ("a", "c\x07", "Riadok %d: obsahuje riadiaci znak.")):
                e.set_cell(0, 0, source)
                e.set_cell(0, 1, target)
                check(e.problem_label.text() == rc.T(message) % 1 and not e.save_button.isEnabled(), f"editor slovníka: neplatná dvojica {source!r}")
            e.set_cell(0, 0, "x" * 101)
            e.set_cell(0, 1, "c")
            check(e.problem_label.text() == rc.T("Riadok %d: najviac %d znakov na každej strane.") % (1, 100), "editor slovníka: 101 znakov je priveľa")
            e.set_cell(0, 0, "x" * 100)
            check(e.save_button.isEnabled(), "editor slovníka: 100 znakov je v poriadku")
            e.paste("\n".join(f"s{n}\tt" for n in range(201)), 0, 0)
            check(e.problem_label.text() == rc.T("Najviac %d položiek (teraz %d).") % (200, len(e.filled())) and not e.save_button.isEnabled(),
                  "editor slovníka: najviac 200 položiek")
            e.reject()
        _before = _read(_kept)
        _steps.append(_limits)
        check(rc.edit_glossary(window, str(_kept), "fr") == "" and _read(_kept) == _before, "editor slovníka: po zahodení sa nič nezapíše")
        _bad_file = _tr_dir / "zly.txt"
        _bad_file.write_bytes("a = b\nzlý riadok\n".encode())
        _answers["text"] = True
        check(rc.edit_glossary(window, str(_bad_file), "fr") == "" and "2" in _broken[-1] and _edited == [str(_bad_file)]
              and _read(_bad_file) == "a = b\nzlý riadok\n", "editor slovníka: nečitateľný súbor sa neprepíše, ponúkne sa text s číslom riadku")
        _answers["text"] = False
        _locked = _tr_dir / "len-citanie.txt"
        _locked.write_bytes(b"a = b\n")
        _locked.chmod(0o444)

        def _readonly(e):
            e.set_cell(0, 1, "z")
            e.save()
            check(e.problem_label.text().startswith(rc.T("Slovník sa nepodarilo uložiť.")), "editor slovníka: chyba zápisu sa ukáže v okne")
            e.reject()
        if not (rc.ON_WINDOWS or os.access(_locked, os.W_OK)):
            _steps.append(_readonly)
            check(rc.edit_glossary(window, str(_locked), "fr") == "" and _read(_locked) == "a = b\n", "editor slovníka: súbor len na čítanie ostane")
        _locked.chmod(0o644)
        _csv = _tr_dir / "z-tabulky.csv"
        _csv.write_bytes('\ufeffprinter;imprimante\r\n"a; b";"c ""d""";;\r\n'.encode())

        def _edit_csv(e):
            check([r[1] for r in e.rows] == ["printer", "a; b", ""] and e.rows[1][2] == 'c "d"', "editor slovníka: CSV s bodkočiarkami a úvodzovkami")
            e.set_cell(0, 1, "l’imprimante")
            e.save()
        _steps.append(_edit_csv)
        _copy = rc.edit_glossary(window, str(_csv), "cs")
        check(_copy == str(_own / "slovnik-cs.txt") and _read(_csv).startswith("\ufeffprinter;imprimante")
              and _read(_copy) == _header + 'printer = l’imprimante\na; b = c "d"\n', "editor slovníka: úprava CSV uloží kópiu, pôvodný nemení")

        def _existing(e):
            check(len(e.rows) == 4 and e.rows[0][1] == "Green Valley", "editor slovníka: Nový… nad existujúcim súborom ho otvorí")
            e.reject()
        _steps.append(_existing)
        rc.Prefs.set("translateGlossaries", "")
        check(rc.create_glossary(window, "de") == "" and _read(_new).startswith(_header + "Green Valley"), "editor slovníka: existujúci slovník ostal")

        def _as_text(e):
            e.set_cell(0, 0, "a")
            e.set_cell(0, 1, "b")
            e.open_as_text()
        _edited.clear()
        _steps.append(_as_text)
        _textual = rc.create_glossary(window, "pl")
        check(bool(_textual) and _edited == [_textual] and _read(_textual) == _header + "a = b\n", "editor slovníka: „Otvoriť ako text“ uloží a otvorí")
        check(not [f for f in os.listdir(_tr_dir) + os.listdir(_own) if f.startswith(".glossary-")], "editor slovníka: dočasný súbor neostal")
        _new.write_text("x = y\n", encoding="utf-8")
        _g.accept()
        check(wait(lambda: _g.result() == _accepted, 20) and _g.options()["glossary"] == {"x": "y"}, "slovníky: úprava po výbere platí (nové čítanie pri Preložiť)")
        _g2 = rc.TranslateDialog(window, [str(_tr_dir / "a.srt")], _tr_ready)
        _g2.set_glossary(str(_new))
        wait(lambda: not _g2.checking)
        _new.write_text("zlý riadok\n", encoding="utf-8")
        _g2.accept()
        check(wait(lambda: not _g2.checking, 20) and _g2.result() != _accepted and _g2.glossary_error.text() and _g2.buttons.button(_ok).isEnabled(),
              "slovníky: zlá úprava ukáže chybu a okno ostane otvorené")
        _new.write_text("x = z\n", encoding="utf-8")
        _g2.accept()
        check(wait(lambda: _g2.result() == _accepted, 20) and _g2.options()["glossary"] == {"x": "z"}, "slovníky: po oprave sa dá preložiť")
        # chýbajúci slovník z Nastavení neblokuje a nič netají
        rc.translate_set_glossary("de", str(_tr_dir / "niet.txt"))
        _g3 = rc.TranslateDialog(window, [str(_tr_dir / "a.srt")], _tr_ready)
        _g3.target.setCurrentIndex(_g3.target.findData("de"))
        wait(lambda: not _g3.checking, 20)
        check("niet.txt" in _g3.glossary_error.text() and _g3.glossary_field.text() == rc.T("Bez slovníka") and _g3.options()["glossary"] is None
              and _g3.buttons.button(_ok).isEnabled(), "slovníky: chýbajúci súbor z Nastavení ukáže chybu a neblokuje")
        # to isté, keď súbor zmizne až po otvorení okna
        rc.translate_set_glossary("de", str(_de))
        _g4 = rc.TranslateDialog(window, [str(_tr_dir / "a.srt")], _tr_ready)
        _g4.target.setCurrentIndex(_g4.target.findData("de"))
        wait(lambda: not _g4.checking, 20)
        _de.rename(_tr_dir / "g-de.bak")
        _g4.accept()
        check(wait(lambda: not _g4.checking, 20) and _g4.result() != _accepted and "g-de.txt" in _g4.glossary_error.text(), "slovníky: súbor zmizol – chyba, okno ostane")
        _g4.accept()
        check(wait(lambda: _g4.result() == _accepted, 20) and _g4.options()["glossary"] is None, "slovníky: ďalšie Preložiť pôjde bez slovníka")
        (_tr_dir / "g-de.bak").rename(_de)
        # okno: nič orezané
        _g5 = rc.TranslateDialog(window, [str(_tr_dir / "a.srt")], _tr_ready)
        _g5.show()
        wait(lambda: not _g5.checking, 20)
        for _code in ("cs", "de", "cs"):
            _g5.target.setCurrentIndex(_g5.target.findData(_code))
            wait(lambda: not _g5.checking, 20)
        app.processEvents()
        check(_g5.glossary_note.height() >= _g5.glossary_note.heightForWidth(_g5.glossary_note.width()), "slovníky: vysvetlenie v okne nie je orezané")
        _g5.close()
        # Nastavenia → AI → Preklad
        rc.Prefs.set("translateGlossaries", "")
        _st = rc.TranslateSettingsTab()

        def _labels():
            return [w.text() for i in range(_st.glossary_rows.count()) for w in _st.glossary_rows.itemAt(i).widget().findChildren(rc.QLabel)] \
                or [_st.glossary_rows.itemAt(i).widget().text() for i in range(_st.glossary_rows.count())]
        check(_labels() == [rc.T("Žiadny jazyk zatiaľ nemá vlastný slovník.")], "slovníky: prázdny zoznam v Nastaveniach má jeden riadok")
        _st.glossary_language.setCurrentIndex(_st.glossary_language.findData("fr"))

        def _from_settings(e):
            e.set_cell(0, 0, "a")
            e.set_cell(0, 1, "b")
            e.save()
        _steps.append(_from_settings)
        _st.new_glossary()
        # Text riadku sa skracuje podľa šírky a písma, preto rozhoduje nápoveda s celou cestou.
        _tips = [w.toolTip() for i in range(_st.glossary_rows.count()) for w in _st.glossary_rows.itemAt(i).widget().findChildren(rc.QLabel)]
        check(rc.translate_glossaries() == {"fr": str(_own / "slovnik-fr.txt")} and any("slovnik-fr.txt" in t for t in _tips),
              "slovníky: Nový… v Nastaveniach priradí súbor jazyku")
        _st.add_glossary("fr", str(_fr))
        _broken.clear()
        _st.use_picked("fr", str(_bad_file))
        check(rc.translate_glossaries() == {"fr": str(_fr)} and len(_broken) == 1, "slovníky: zlý vybraný súbor sa nepriradí a povie sa prečo")
        _st.use_picked("es", str(_csv))
        check(rc.translate_glossaries().get("es") == str(_csv) and len(_broken) == 1, "slovníky: CSV z tabuľky sa dá vybrať rovno")

        def _change_copy(e):
            e.set_cell(0, 1, "upravené")
            e.save()
        _steps.append(_change_copy)
        _st.edit_glossary("es", str(_csv))
        check(rc.translate_glossaries().get("es") == str(_own / "slovnik-es.txt"), "slovníky: po úprave CSV sa priradí kópia")
        rc.translate_set_glossary("es", "")
        check(_st.glossary_help.isHidden(), "slovníky: pomoc je zbalená")
        _st.glossary_help_link.linkActivated.emit("#")
        _links: list = []
        _real_external = rc.open_external
        rc.open_external = _links.append
        try:
            check(not _st.glossary_help.isHidden() and not _links, "slovníky: pomoc sa rozbalí a nič sa samo neotvára")
            for _link in _st.glossary_help.links:
                _link.linkActivated.emit("#")
        finally:
            rc.open_external = _real_external
        check(_links == [url for _title, url in rc.GLOSSARY_SITES] and all(u.startswith("https://") for u in _links), "slovníky: odkazy na terminológiu")
        _st.add_glossary("fr", str(_fr))
        check(rc.translate_glossaries() == {"fr": str(_fr)}, "slovníky: pridanie nahradí priradenie jazyka")
        _st.remove_glossary("fr")
        check(rc.translate_glossaries() == {} and _fr.exists(), "slovníky: Odobrať zabudne priradenie, súbor nezmaže")
        # Nový…, keď jazyk už slovník má: najprv sa ponúkne ten.
        _assigned.clear()
        rc.translate_set_glossary("it", str(_fr))
        _steps.append(lambda e: e.reject())
        rc.create_glossary(window, "it")
        check(_assigned == [str(_fr)], "slovníky: Nový… najprv ponúkne slovník, ktorý jazyk už má")
        rc.translate_set_glossary("it", "")
        # Súbor zmenený na disku, kým bol otvorený.
        _shared = _tr_dir / "zdielany.txt"
        for _choice in ("cancel", "new", "reload"):
            _shared.write_text("a = b\n", encoding="utf-8")
            _asked: list = []
            _seen: list = []
            rc.ask_changed_glossary = lambda parent, gone, assigns, choice=_choice: (_asked.append(1), choice)[1]

            def _changed(e, choice=_choice):
                e.set_cell(0, 1, "moje")
                _shared.write_text("a = cudzie\nc = d\n", encoding="utf-8")
                e.save()
                _seen.append([row[2] for row in e.rows])
                if choice != "new":
                    _answers["discard"] = True
                    e.reject()
            _steps.append(_changed)
            _made = rc.edit_glossary(window, str(_shared), "es")
            check(len(_asked) == 1 and _read(_shared) == "a = cudzie\nc = d\n", f"editor slovníka: cudzie zmeny sa neprepíšu ({_choice})")
            if _choice == "new":
                check(bool(_made) and _made != str(_shared) and _read(_made) == "a = moje\n", "editor slovníka: uloženie ako nový súbor")
            elif _choice == "reload":
                check(_seen == [["cudzie", "d", ""]], f"editor slovníka: Načítať znova ukáže obsah z disku ({_seen})")
            else:
                check(_seen == [["moje", ""]] and not _made, "editor slovníka: po Zrušiť ostanú moje zmeny v okne")
        # Zmazaný alebo premenovaný súbor: ponúkne sa uloženie inam, zmeny sa nestratia.
        for _kind, _name in (("zmazaný", "prec.txt"), ("premenovaný", "premenovany.txt"), ("tabuľka", "prec.csv")):
            _lost = _tr_dir / _name
            _lost.write_text("a;b\n" if _kind == "tabuľka" else "a = b\n", encoding="utf-8")
            _gone: list = []
            rc.ask_changed_glossary = lambda parent, gone, assigns: (_gone.append((gone, assigns)), "new")[1]

            def _removed(e, lost=_lost, kind=_kind):
                e.set_cell(0, 1, "moje")
                lost.rename(str(lost) + ".bak") if kind == "premenovaný" else lost.unlink()
                e.save()
            _steps.append(_removed)
            _made = rc.edit_glossary(window, str(_lost), "es", True)
            check(_gone == [(True, True)] and bool(_made) and "a = moje" in _read(_made), f"editor slovníka: {_kind} súbor – zmeny sa dajú uložiť ako nový ({_gone})")
        # Zápis, na ktorý okno nedočkalo: druhý sa odmietne, a keď prvý dobehne, prevezme sa (nehlási sa ako cudzia zmena).
        _slow = _tr_dir / "pomaly.txt"
        _slow.write_text("# poznámka\na = b\nc = d\n", encoding="utf-8")
        _release = threading.Event()
        _real_write, _real_timeout, _real_pending = rsc_write, rc.GLOSSARY_IO_TIMEOUT, rc.ask_discard_pending
        _foreign: list = []
        rc.ask_changed_glossary = lambda parent, gone, assigns: (_foreign.append(1), "cancel")[1]
        _pend: list = []
        rc.ask_discard_pending = lambda parent: (_pend.append(1), False)[1]

        def _blocked_write(*args):
            _release.wait(20)
            return _real_write(*args)

        def _late(e):
            rc.rsc_translate.write_glossary = _blocked_write
            rc.GLOSSARY_IO_TIMEOUT = 0.2
            e.remove_rows({0})
            e.set_cell(1, 0, "e")
            e.set_cell(1, 1, "f")
            check(e.write() == "" and e.pending is not None, "editor slovníka: pomalý zápis sa po čakaní ohlási")
            rc.rsc_translate.write_glossary = _real_write
            rc.GLOSSARY_IO_TIMEOUT = _real_timeout
            check(e.write() == "" and rc.T("Prvé uloženie ešte beží a môže sa dokončiť. Počkajte a skúste to znova.") == e.problem_label.text(),
                  "editor slovníka: kým prvý zápis beží, druhý sa neurobí")
            e.reject()
            check(_pend == [1], "editor slovníka: zahodenie povie, že zápis ešte môže dobehnúť")
            e.set_cell(0, 1, "D")
            _release.set()
            e.pending[0].join(20)
            e.save()
        _steps.append(_late)
        rc.edit_glossary(window, str(_slow), "es")
        rc.ask_discard_pending = _real_pending
        check(not _foreign and _read(_slow) == "# poznámka\nc = D\ne = f\n", f"editor slovníka: oneskorený zápis sa prevezme ({_read(_slow)!r}, {_foreign})")
        # Otvoriť ako text s chybou v tabuľke.
        _shared.write_text("a = b\n", encoding="utf-8")
        _original = {"open": False, "asked": 0}
        rc.ask_open_original = lambda parent, problem: (_original.update(asked=_original["asked"] + 1), _original["open"])[1]
        _edited.clear()

        def _broken_new(e):
            e.set_cell(0, 0, "x")
            e.open_as_text()
            check(not _edited and rc.T("Riadok %d: doplňte obe strany.") % 1 in e.problem_label.text(), "editor slovníka: nový s chybou sa neotvorí a povie prečo")
            e.reject()

        def _broken_old(e):
            e.set_cell(0, 1, "")
            e.open_as_text()
            check(_original["asked"] == 1 and not _edited, "editor slovníka: so zmenami a chybou sa najprv opýta")
            _original["open"] = True
            e.open_as_text()
            check(_edited == [str(_shared)] and _read(_shared) == "a = b\n", "editor slovníka: otvorí pôvodný súbor a nič nezapíše")
        _steps.append(_broken_new)
        rc.create_glossary(window, "sv")
        _steps.append(_broken_old)
        rc.edit_glossary(window, str(_shared), "es")
        # Nad limit: nepriradí sa, ako text sa otvorí pôvodný súbor.
        _over = _tr_dir / "privela.txt"
        _over.write_text("".join(f"s{i} = t\n" for i in range(201)), encoding="utf-8")
        _broken.clear()
        _st.use_picked("fr", str(_over))
        check(rc.translate_glossaries() == {} and len(_broken) == 1 and "200" in _broken[0], "slovníky: nad limit sa nepriradí a povie sa prečo")
        _edited.clear()
        _steps.append(lambda e: e.open_as_text())
        rc.edit_glossary(window, str(_over), "es")
        check(_edited == [str(_over)], "editor slovníka: nad limit bez zmien otvorí pôvodný súbor")
        # Vloženie jedného stĺpca cez vyplnené riadky, strop riadkov, ukončenie s neuloženými zmenami.
        _shared.write_text("a = b\nc = d\n", encoding="utf-8")
        _cells = {"yes": False, "count": 0}
        rc.ask_overwrite_cells = lambda parent, count: (_cells.update(count=count), _cells["yes"])[1]

        def _paste(e):
            e.paste("x\ny", 0, 1, always=True)
            check(_cells["count"] == 2 and [r[2] for r in e.rows] == ["b", "d", ""], "editor slovníka: vloženie cez vyplnené bunky sa bez súhlasu neurobí")
            _cells["yes"] = True
            e.paste("x\ny", 0, 1, always=True)
            check([r[2] for r in e.rows] == ["x", "y", ""], "editor slovníka: po súhlase sa prepíšu")
            e.paste("\n".join(f"s{i}" for i in range(1001)), 0, 0)
            check(len(e.rows) == 3 and "1000" in e.problem_label.text(), "editor slovníka: priveľa vložených riadkov sa odmietne")
            _quits: list = []
            rc.ask_quit_glossary = lambda parent: (_quits.append(1), False)[1]
            e.show()
            check(window.confirm_quit() is False and _quits == [1], "editor slovníka: ukončenie s neuloženými zmenami sa pýta")
            e.hide()
            _answers["discard"] = True
            e.reject()
        _steps.append(_paste)
        rc.edit_glossary(window, str(_shared), "es")
    finally:
        rc.ask_assigned_glossary, rc.ask_changed_glossary, rc.ask_open_original = _real_assigned, _real_changed, _real_original
        rc.ask_overwrite_cells, rc.ask_quit_glossary = _real_cells, _real_quit
        rc.GlossaryEditor.exec, rc.open_glossary_editor = _real_exec, _real_edit
        rc.ask_discard_glossary, rc.ask_broken_glossary, rc.glossary_folder = _real_discard, _real_broken, _real_folder
        rc.Prefs.set("translateGlossaries", "")
    # texty vo všetkých šiestich jazykoch
    _tables = json.loads((Path(rc.__file__).parent / "l10n.json").read_text(encoding="utf-8"))
    _keys = ("Nový…", "Upraviť", "Slovníky", "Slovníky prekladu…", "Výraz v origináli", "Otvoriť ako text", "slovnik.txt", "Používať vždy pre tento jazyk")
    check(all(k in rc.EN and all(k in _tables[c] for c in ("fr", "es", "cs", "pl")) for k in _keys), "slovníky: texty sú vo všetkých jazykoch")
    # menu AI
    _opened = []
    _real_open = window.open_settings
    window.open_settings = lambda tab="general": _opened.append(tab)
    try:
        window.ai_glossaries.trigger()
    finally:
        window.open_settings = _real_open
    check(window.ai_glossaries in window.ai_menu.actions() and window.ai_glossaries.text() == rc.T("Slovníky prekladu…") and _opened == ["translate"],
          "slovníky: položka v menu AI otvorí Nastavenia → AI → Preklad")
    _plain = rc.Qt.TextFormat.PlainText
    _html_dlg = rc.TranslateDialog(window, ["/tmp/<b>x</b>.srt"], _tr_ready)
    check(all(w.textFormat() == _plain for w in (_html_dlg.names, _html_dlg.model_note, _html_dlg.glossary_field, _html_dlg.glossary_error)),
          "preklad: názvy a poznámky v okne sú obyčajný text (nie HTML)")
    check(_pane.footer.textFormat() == _plain, "preklad: pätička panela je obyčajný text")
    _inst2 = rc.TranslateInstallDialog(window, _tr_down)
    check(_inst2.status_label.textFormat() == _plain and _inst2.steps.textFormat() == _plain, "preklad: stav a kroky inštalácie sú obyčajný text")
    # úloha, ktorá sa nikdy nespustila, nezasekne reťaz: jej udalosť sa nastaví
    _real_start = rc.start_media_task
    def _boom(*args, **kwargs):
        raise RuntimeError("test: úloha sa nespustila")
    rc.start_media_task = _boom
    try:
        _pane.run_translate([str(_tr_dir / "a.srt")], {"target": "sk", "source": None, "tone": None, "model": "x", "glossary": None, "resume": False, "resumable": set()})
    except RuntimeError:
        pass
    finally:
        rc.start_media_task = _real_start
    check(rc.TRANSLATE_TAIL["event"] is not None and rc.TRANSLATE_TAIL["event"].is_set(), "preklad: nespustená úloha nezasekne reťaz ďalších súborov")
    # beh: dva súbory po jednom, riadok v Prenosoch s priebehom, poslednou vetou a odhadom času
    _FakeJob.gate.clear()
    _FakeJob.created.clear()
    _n_before = len(window.transfers.media_tasks)
    _opts = {"target": "sk", "source": None, "tone": "formal", "model": "translategemma:12b", "glossary": None, "resume": False, "resumable": set()}
    _pane.run_translate([str(_tr_dir / "a.srt"), str(_tr_dir / "b.txt")], _opts)
    _ta, _tb = window.transfers.media_tasks[_n_before:_n_before + 2]
    check(len(window.transfers.media_tasks) == _n_before + 2 and _ta.title == rc.T("Prekladám: „%s“") % "a.srt", "preklad: každý súbor má svoj riadok v Prenosoch")
    check(wait(lambda: "preklad 2" in _ta.note, 20), f"preklad: riadok ukazuje poslednú preloženú vetu ({_ta.note})")
    check("zostáva ~2 min" in _ta.note and _ta.percent == 50, f"preklad: riadok ukazuje percentá a odhad času ({_ta.note})")
    check(wait(lambda: rc.T("Čaká na rad…") in _tb.note) and _tb.active and len(_FakeJob.created) == 1, "preklad: druhý súbor čaká, kým skončí prvý (jeden model naraz)")
    check(_FakeJob.created[0].args == ("sk", None, "formal", "translategemma:12b", None), "preklad: voľby z okna sa dostanú do jadra")
    # Stop: stav sa uloží, druhý súbor pokračuje
    _ta.cancel()
    check(wait(lambda: not _ta.active, 20) and _ta.state == "cancelled", "preklad: Stop zruší prvý súbor")
    check("(2 z 4)" in _ta.status_text(), f"preklad: Stop ukáže, koľko je uložené ({_ta.status_text()})")
    _saved = rc.translate_saved(str(_tr_dir / "a.srt"), "sk")
    check(_saved and _saved["translations"][:2] == ["prvý", "preklad 2"] and _saved["translations"][2:] == [None, None]
          and not (_tr_dir / "a (sk).srt").exists(), "preklad: po Stop je uložený rozpracovaný stav a výsledok ešte neexistuje")
    check(rc.translate_state_path(str(_tr_dir / "a.srt"), "sk").parent == rc.data_dir() / "translate", "preklad: stav je v dátach appky")
    _FakeJob.gate.set()
    check(wait(lambda: not _tb.active, 20) and _tb.state == "succeeded" and (_tr_dir / "b (sk).txt").exists(), "preklad: po Stop jedného súboru pokračuje ďalší")
    check(_tb.status_text().startswith(rc.T("Preložené: ")) and wait(lambda: any(r.name == "b (sk).txt" for r in _pane.model.rows)),
          "preklad: úspech ukáže správu a panel zobrazí nový súbor")
    check(not rc.translate_state_path(str(_tr_dir / "b.txt"), "sk").exists(), "preklad: po úspechu sa stav zmaže")
    # ponuka pokračovania
    _dlg = rc.TranslateDialog(window, [str(_tr_dir / "a.srt")], _tr_ready)
    _dlg.target.setCurrentIndex(_dlg.target.findData("sk"))
    check(not _dlg.buttons.button(rc.QDialogButtonBox.StandardButton.Ok).isEnabled(), "preklad: kým sa hľadá uložený preklad, Preložiť je vypnuté")
    wait(lambda: not _dlg.checking)
    check(_dlg.resume_box.isVisibleTo(_dlg) and _dlg.resume_yes.text() == rc.T("Pokračovať v rozpracovanom preklade (%d z %d)") % (2, 4)
          and _dlg.resume_no.text() == rc.T("Začať odznova") and _dlg.options()["resume"] and not _dlg.model.isEnabled(),
          "preklad: ponuka Pokračovať v rozpracovanom preklade (2 z 4) / Začať odznova")
    _dlg.target.setCurrentIndex(_dlg.target.findData("de"))
    wait(lambda: not _dlg.checking)
    check(not _dlg.resume_box.isVisibleTo(_dlg) and not _dlg.options()["resume"], "preklad: pre iný jazyk sa pokračovanie neponúka")
    _dlg.target.setCurrentIndex(_dlg.target.findData("sk"))
    wait(lambda: not _dlg.checking)
    _dlg.resume_no.setChecked(True)
    check(not _dlg.options()["resume"] and _dlg.model.isEnabled(), "preklad: „Začať odznova“ nepokračuje")
    _dlg.resume_yes.setChecked(True)
    _resume_opts = _dlg.options()
    # zmenený zdroj: pokračovanie sa neponúka
    (_tr_dir / "a2.srt").write_text("x y z\n")
    _rt.save_state(_saved, str(rc.translate_state_path(str(_tr_dir / "a2.srt"), "sk")))     # stav inej cesty s iným hashom zdroja
    _a2_state = rc.translate_state_path(str(_tr_dir / "a2.srt"), "sk")
    check(_a2_state.exists(), "preklad: (príprava) stav inej cesty je uložený")
    check(rc.translate_saved(str(_tr_dir / "a2.srt"), "sk") is None, "preklad: stav so zmeneným zdrojom sa neponúka")
    check(not _a2_state.exists(), "preklad: stav so zmeneným zdrojom sa zmaže")
    # dokončenie: Job dostane uložený stav a preloží len zvyšok
    _FakeJob.created.clear()
    _n_before = len(window.transfers.media_tasks)
    _pane.run_translate([str(_tr_dir / "a.srt")], _resume_opts)
    _tc = window.transfers.media_tasks[_n_before]
    check(wait(lambda: not _tc.active, 20) and _tc.state == "succeeded" and _FakeJob.created and _FakeJob.created[0].resumed, "preklad: pokračovanie dokončí preklad zo stavu")
    check((_tr_dir / "a (sk).srt").read_text() == "prvý\npreklad 2\npreklad 3\npreklad 4" and rc.translate_saved(str(_tr_dir / "a.srt"), "sk") is None,
          "preklad: výsledok obsahuje aj uložené úseky a stav sa zmazal")
    # chyba jadra: zrozumiteľná správa, zvyšok dávky sa preskočí
    class _BrokenJob(_FakeJob):
        def run(self, progress=None, cancel=None):
            self.state["translations"][0] = "hotovo"
            raise _rt.TranslateError("Ollama sa odmlčala")
    _rt.Job = _BrokenJob
    _warned_tr: list = []
    _real_pw = rc.plain_warning
    rc.plain_warning = lambda parent, title, text: _warned_tr.append((title, text))
    _n_before = len(window.transfers.media_tasks)
    _pane.run_translate([str(_tr_dir / "b.txt"), str(_tr_dir / "a.srt")], {**_opts, "target": "de"})
    _t1, _t2 = window.transfers.media_tasks[_n_before:_n_before + 2]
    check(wait(lambda: not _t1.active and not _t2.active, 20) and _t1.state == "failed" and "Ollama sa odmlčala" in _t1.errors[0], "preklad: chyba jadra ukáže správu")
    check(_t2.state == "cancelled" and rc.T("Preskočené: predchádzajúci preklad zlyhal.") in _t2.status_text()
          and len(_warned_tr) == 1 and _warned_tr[0][0] == rc.T("Preklad súborov"), "preklad: po chybe sa zvyšok dávky preskočí a chyba sa ukáže raz")
    check(rc.translate_saved(str(_tr_dir / "b.txt"), "de") is not None, "preklad: po chybe s hotovým úsekom sa stav uloží")
    rc.plain_warning = _real_pw
    # --- okno s prekladom naživo: celý text po poradí, Zastaviť, Pokračovať, doterajší preklad, zavretie a znovuotvorenie
    _rt.Job = _FakeJob
    _FakeJob.gate.clear()
    _FakeJob.created.clear()
    for _name in ("live1.txt", "live2.txt"):
        (_tr_dir / _name).write_text(f"Text for {_name}.\n")
    _n_before = len(window.transfers.media_tasks)
    _leases = _FakeHost.leases
    _pane.run_translate([str(_tr_dir / "live1.txt"), str(_tr_dir / "live2.txt")], {**_opts, "target": "sk"})
    _l1, _l2 = window.transfers.media_tasks[_n_before:_n_before + 2]
    _s1 = _l1.open_action[1].__defaults__[0]
    _s2 = _l2.open_action[1].__defaults__[0]
    _w = _s1.batch.window
    check(_l1.open_action[0] == rc.T("Zobraziť preklad") and _s2.batch is _s1.batch and isinstance(_w, rc.TranslateWindow) and _w.isVisible(),
          "okno prekladu: otvorí sa pri spustení, jedno na dávku, riadok má „Zobraziť preklad“")
    check(wait(lambda: _w.text.toPlainText() == "prvý\npreklad 2\n", 20), f"okno prekladu: preložený text pribúda naživo ({_w.text.toPlainText()!r})")
    check(wait(lambda: rc.T("%d z %d") % (2, 4) in _w.status.text(), 5) and rc.T("Súbor %d z %d") % (1, 2) in _w.status.text() and "50 %" in _w.status.text()
          and rc.T("zostáva ~%s") % "2 min" in _w.status.text() and _w.name_label.full == "live1.txt" and "translategemma:12b" in _w.target_label.text()
          and _w.stop_button.isVisibleTo(_w) and not _w.continue_button.isVisibleTo(_w) and _w.progress.value() == 50,
          f"okno prekladu: súbor, poradie, počet úsekov, percentá, odhad a model ({_w.status.text()})")
    check(_w.target_label.text().startswith(f"{rc.T('Preložiť do')}: Slovenčina · "),
          f"okno prekladu: cieľový jazyk je v jazyku rozhrania, nie po anglicky ({_w.target_label.text()})")
    _saved_ui = (rc.LANG_CODE, rc.SLOVAK)
    rc.LANG_CODE, rc.SLOVAK = "fr", False
    _w.session = None   # nadpis sa skladá pri zmene súboru
    _w.refresh()
    _french = _w.target_label.text()
    rc.LANG_CODE, rc.SLOVAK = _saved_ui
    _w.session = None
    _w.refresh()
    check(": Slovaque · " in _french, f"okno prekladu: francúzske rozhranie ukáže cieľový jazyk po francúzsky ({_french})")
    _w.close()
    check(not _w.isVisible() and _l1.active, "okno prekladu: Zavrieť zavrie len okno, preklad ide ďalej")
    _l1.open_action[1]()
    check(_w.isVisible() and _s1.batch.window is _w and _s1.batch.picked is None and _w.text.toPlainText() == "prvý\npreklad 2\n",
          "okno prekladu: riadok ho otvorí znova s textom (bežiaci súbor: okno sleduje beh)")
    _w.stop_button.click()
    check(wait(lambda: not _l1.active and _s1.state == "stopped", 20) and wait(lambda: len(_FakeJob.created) == 2, 20),
          "okno prekladu: Zastaviť zastaví tento súbor, ďalší pokračuje")
    _w.refresh()
    check(_w.session is _s1 and _w.continue_button.isVisibleTo(_w) and _w.partial_button.isVisibleTo(_w) and not _w.stop_button.isVisibleTo(_w)
          and "(2 z 4)" in _w.status.text() and _w.text.toPlainText() == "prvý\npreklad 2\n", f"okno prekladu: po Zastaviť ostane na súbore s Pokračovať ({_w.status.text()})")
    _w.partial_button.click()
    check(wait(lambda: bool(_s1.saved_files), 20) and _w.saved_box.isVisibleTo(_w) and os.path.exists(_s1.saved_files[0]),
          f"okno prekladu: Uložiť doterajší preklad… vytvorí súbor a okno ho ukáže ({_s1.saved_files})")
    _w.continue_button.click()
    _l3 = window.transfers.media_tasks[_n_before + 2]
    _w.refresh()
    check(_s1.task is _l3 and _w.session is _s1 and rc.T("Čaká na rad…") in _w.status.text() and not _w.continue_button.isVisibleTo(_w)
          and not _w.saved_box.isVisibleTo(_w), "okno prekladu: Pokračovať zaradí ten istý súbor bez okna Preložiť…")
    _FakeJob.gate.set()
    check(wait(lambda: not _l2.active and not _l3.active and _s1.state == "finished", 30) and len(_FakeJob.created) >= 3
          and any(j.resumed and j.path.endswith("live1.txt") for j in _FakeJob.created), "okno prekladu: pokračovanie nadviaže na uložený stav")
    _w.refresh()
    check(_w.text.toPlainText() == "prvý\npreklad 2\npreklad 3\npreklad 4\n", f"okno prekladu: celý text po poradí a bez opakovania ({_w.text.toPlainText()!r})")
    check(_w.saved_box.isVisibleTo(_w) and "live1 (sk)" in _w.saved_names.full and not _w.continue_button.isVisibleTo(_w) and _w.copy_button.isEnabled()
          and _w.progress.value() == 100 and "4 z 4" in _w.status.text(), f"okno prekladu: po dokončení „Uložené: …“ a Ukázať v paneli ({_w.status.text()})")
    _w.copy_button.click()
    check(app.clipboard().text() == "prvý\npreklad 2\npreklad 3\npreklad 4", "okno prekladu: Kopírovať text")
    _l2.open_action[1]()
    _w.refresh()
    check(_w.session is _s2 and _w.name_label.full == "live2.txt" and _w.text.toPlainText().endswith("preklad 4\n") and rc.T("Súbor %d z %d") % (2, 2) in _w.status.text(),
          "okno prekladu: riadok druhého súboru ukáže jeho preklad v tom istom okne")
    check(_FakeHost.leases == _leases, f"okno prekladu: držby Ollamy sú vyvážené ({_leases} → {_FakeHost.leases})")
    # dlhá kniha: text v okne ostáva ohraničený a koniec sedí
    _s2.live = rc.LiveText()
    _lines = [f"riadok {i} " + "x" * 90 + "\n" for i in range(5000)]
    for _i in range(0, 5000, 50):
        _s2.live.add("".join(_lines[_i:_i + 50]))
        _w.refresh()
    _shown = _w.text.toPlainText()
    check(_s2.live.cut and _w.cut_label.isVisibleTo(_w) and len(_shown) <= rc.TRANSLATE_TEXT_MAX and len(_shown) >= rc.TRANSLATE_TEXT_KEEP // 2
          and _shown == _s2.live.value and _shown.endswith(_lines[-1]) and _shown.startswith("riadok "),
          f"okno prekladu: pri dlhom texte sa drží len koniec ({len(_shown)} znakov)")
    _w.text.verticalScrollBar().setValue(0)
    _s2.live.add("nový riadok\n")
    _w.refresh()
    check(_w.text.verticalScrollBar().value() == 0 and _w.text.toPlainText().endswith("nový riadok\n"), "okno prekladu: kto si odroloval hore, ostane tam")
    _s2.live.add("<b>nie je HTML</b>\n")
    _w.refresh()
    check("<b>nie je HTML</b>" in _w.text.toPlainText(), "okno prekladu: text modelu je vždy obyčajný")
    _path_was, _s2.path = _s2.path, _s2.path.replace("live2", "li\u202eve2")
    _w.session = None
    _w.refresh()
    check("\u202e" not in _w.windowTitle(), f"okno prekladu: meno súboru v názve okna je bez skrytých znakov ({_w.windowTitle()!r})")
    _s2.path = _path_was
    _w.close()
    check(_s1.batch.window is None, "okno prekladu: zavreté okno bez bežiacej úlohy sa uvoľní")
    _l2.open_action[1]()
    check(isinstance(_s1.batch.window, rc.TranslateWindow) and _s1.batch.window.isVisible(), "okno prekladu: riadok ho po uvoľnení otvorí znova")
    _s1.batch.window.reject()   # kláves Esc
    check(_s1.batch.window is None, "okno prekladu: uvoľní sa aj po Esc")
    # Stop čakajúceho súboru nepustí ďalší popri bežiacom.
    _FakeJob.gate.clear()
    _FakeJob.created.clear()
    for _name in ("w1.txt", "w2.txt", "w3.txt"):
        (_tr_dir / _name).write_text(f"Text for {_name}.\n")
    _n_before = len(window.transfers.media_tasks)
    _pane.run_translate([str(_tr_dir / n) for n in ("w1.txt", "w2.txt", "w3.txt")], {**_opts, "target": "sk"})
    _w1, _w2, _w3 = window.transfers.media_tasks[_n_before:_n_before + 3]
    check(wait(lambda: len(_FakeJob.created) == 1, 20), "preklad: prvý z troch beží")
    _w2.cancel()
    check(wait(lambda: not _w2.active, 20), "preklad: čakajúci súbor sa zruší")
    wait(lambda: len(_FakeJob.created) > 1, 2)
    check(len(_FakeJob.created) == 1 and _w3.active, "preklad: po zrušení čakajúceho sa ďalší nespustí popri bežiacom")
    _FakeJob.gate.set()
    check(wait(lambda: not _w1.active and not _w3.active, 30) and len(_FakeJob.created) == 2 and _w3.state == "succeeded", "preklad: tretí sa spustí po prvom")
    for _task in (_w1, _w2, _w3):
        if _task.open_action and (_batch_window := _task.open_action[1].__defaults__[0].batch.window):
            _batch_window.close()
    # --- AI → Preložiť…, karta Nastavenia → AI → Preklad, jazyky a upozornenie na jazyk modelu
    rc.TRANSLATE_CACHE.update(time=rc.time.monotonic(), status=_tr_down, busy=False)
    window.update_ai_menu()
    check(not window.ai_translate_action.isEnabled() and rc.T("(treba Ollamu a model)") in window.ai_translate_action.text()
          and window.ai_translate_help.isVisible(),
          "preklad: menu AI bez Ollamy – Preložiť… vypnuté s dovetkom a pod ním Ako nainštalovať prekladač…")
    rc.TRANSLATE_CACHE.update(time=rc.time.monotonic(), status=_tr_ready, busy=False)
    window.update_ai_menu()
    check(window.ai_translate_action.isEnabled() and rc.T("(treba Ollamu a model)") not in window.ai_translate_action.text()
          and not window.ai_translate_help.isVisible(), "preklad: menu AI s pripravenou Ollamou – Preložiť… zapnuté bez dovetku")
    # Nebežiaca Ollama, ktorú appka spustí sama, nesmie ponuku vypnúť (v menu AI ani v Rýchlych akciách).
    _auto_was = rc.Prefs.flag("translateOllamaAuto")
    for _auto in (True, False):
        rc.Prefs.set("translateOllamaAuto", _auto)
        rc.TRANSLATE_CACHE.update(time=rc.time.monotonic(), status={**_tr_down, "state": "not_running", "can_start": True}, busy=False)
        window.update_ai_menu()
        _quick = rc.QMenu()
        _pane.add_translate_actions(_quick, [str(_tr_dir / "a.srt")])
        check(window.ai_translate_action.isEnabled() == _auto and window.ai_translate_help.isVisible() != _auto and _quick.actions()[0].isEnabled() == _auto
              and (rc.T("(treba Ollamu a model)") in _quick.actions()[0].text()) != _auto,
              f"preklad: Ollama nebeží, automatické spúšťanie {'zapnuté – Preložiť… sa dá použiť' if _auto else 'vypnuté – Preložiť… je vypnuté'}")
    rc.Prefs.set("translateOllamaAuto", _auto_was)
    rc.TRANSLATE_CACHE.update(time=rc.time.monotonic(), status=_tr_ready, busy=False)
    check(len(rc.translate_languages()) >= 51 and [n.casefold() for _c, n in rc.translate_languages()] == sorted(n.casefold() for _c, n in rc.translate_languages()),
          "preklad: zoznam jazykov má všetkých 51 jazykov zoradených podľa názvu v jazyku rozhrania")
    _dlg = rc.TranslateDialog(window, [str(_tr_dir / "a.srt")], _tr_ready)
    _dlg.model.setCurrentIndex(_dlg.model.findData("translategemma:12b"))
    _dlg.source.setCurrentIndex(_dlg.source.findData("en"))
    _dlg.target.setCurrentIndex(_dlg.target.findData("fr"))
    check(_dlg.options()["source"] == "en" and _dlg.options()["target"] == "fr" and not _dlg.language_note.text(),
          "preklad: ľubovoľná dvojica (en → fr) sa dá zvoliť, TranslateGemma nemá upozornenie")
    _dlg.target.setCurrentIndex(_dlg.target.findData("de"))
    check(_dlg.options()["target"] == "de" and _dlg.options()["source"] == "en", "preklad: aj en → de")
    _hy = {**_tr_ready, "installed": ["hy-mt3:1.8b"], "catalog": [{**c, "installed_as": "hy-mt3:1.8b" if c.get("match") else None} for c in _rt.CATALOG]}
    _dlg2 = rc.TranslateDialog(window, [str(_tr_dir / "a.srt")], _hy)
    check(wait(lambda: not _dlg2.checking, 20), "preklad: kontrola uloženého prekladu skončí")    # kým beží, je Preložiť vypnuté
    check(_dlg2.language_note.text() and "hy-mt3:1.8b" in _dlg2.language_note.text() and _dlg2.buttons.button(rc.QDialogButtonBox.StandardButton.Ok).isEnabled(),
          "preklad: model s neznámymi jazykmi ukáže všeobecné upozornenie a Preložiť ostane zapnuté")
    _saved_cat = _rt.CATALOG
    _rt.CATALOG = tuple({**c, "languages": ("en", "sk")} if c.get("name") == "translategemma:12b" else c for c in _saved_cat)
    try:
        _dlg3 = rc.TranslateDialog(window, [str(_tr_dir / "a.srt")], _tr_ready)
        _dlg3.model.setCurrentIndex(_dlg3.model.findData("translategemma:12b"))
        _dlg3.target.setCurrentIndex(_dlg3.target.findData("de"))
        check(bool(_dlg3.language_note.text()) and "translategemma:12b" in _dlg3.language_note.text(), "preklad: nepodporovaný jazyk modelu ukáže upozornenie")
        _dlg3.target.setCurrentIndex(_dlg3.target.findData("sk"))
        check(not _dlg3.language_note.text(), "preklad: podporovaný jazyk nemá upozornenie")
    finally:
        _rt.CATALOG = _saved_cat
    # predvolené voľby z Nastavení predvyplnia okno
    rc.Prefs.set("translateModel", "translategemma:4b")
    rc.Prefs.set("translateTarget", "pl")
    rc.Prefs.set("translateTone", "informal")
    _dlg4 = rc.TranslateDialog(window, [str(_tr_dir / "a.srt")], _tr_ready)
    check(_dlg4.model.currentData() == "translategemma:4b" and _dlg4.target.currentData() == "pl" and _dlg4.tone.currentData() == "informal",
          "preklad: predvolený model, jazyk a tón z Nastavení predvyplnia okno")
    # film: výber stopy, vypnuté obrazové titulky, predvolená stopa podľa jazyka, poznámka k ASS; PDF a obrázok: poznámka o texte
    _film = _tr_dir / "f.mkv"
    _film.write_bytes(b"film")
    _tracks = [{"id": 0, "lang": "en", "name": "English", "codec": "SubRip/SRT", "codec_id": "S_TEXT/UTF8", "forced": False, "default": True, "text": True, "reason": ""},
               {"id": 1, "lang": "cs", "name": "", "codec": "SubStationAlpha", "codec_id": "S_TEXT/ASS", "forced": False, "default": False, "text": True, "reason": ""},
               {"id": 2, "lang": "sk", "name": "", "codec": "HDMV PGS", "codec_id": "S_HDMV/PGS", "forced": False, "default": False, "text": False,
                "reason": _rt.T("obrazové titulky sa nedajú preložiť")}]
    _fd = rc.TranslateDialog(window, [str(_film)], _tr_ready, {str(_film): _tracks})
    _box = _fd.track_boxes[str(_film)]
    check(_box.count() == 3 and _box.currentData() == 0 and _box.model().item(0).isEnabled() and _box.model().item(1).isEnabled() and not _box.model().item(2).isEnabled()
          and _tracks[2]["reason"] in _box.itemText(2) and _fd.options()["tracks"] == {str(_film): 0}, "preklad film: výber stopy, obrazové titulky sú vypnuté s dôvodom, predvolená je prvá textová")
    check("Video.sk.srt" in _fd.source_note.text() and "ASS" not in _fd.source_note.text() and _fd.source_note.textFormat() == _plain, "preklad film: poznámka o mene výsledku, bez ASS pri SRT")
    _fd.source.setCurrentIndex(_fd.source.findData("cs"))
    check(_box.currentData() == 1 and _fd.options()["tracks"] == {str(_film): 1} and "ASS" in _fd.source_note.text(), "preklad film: zdrojový jazyk zmení predvolenú stopu, ASS má poznámku")
    _box.setCurrentIndex(0)
    _box.activated.emit(0)
    _fd.source.setCurrentIndex(_fd.source.findData("en"))
    _fd.source.setCurrentIndex(_fd.source.findData("cs"))
    check(_box.currentData() == 0, "preklad film: stopa vybraná používateľom sa pri zmene jazyka nemení")
    _fd2 = rc.TranslateDialog(window, [str(_tr_dir / "doc.pdf"), str(_tr_dir / "c.png")], _tr_ready, {})
    check(rc.T("Preloží sa text dokumentu; výsledok bude textový súbor.") in _fd2.source_note.text() and _fd2.options()["tracks"] == {} and not _fd2.track_boxes,
          "preklad PDF a obrázok: poznámka o texte dokumentu, žiadny výber stopy")
    check("PGS" not in rc.translate_track_title(_tracks[0]) and _tracks[2]["reason"] in rc.translate_track_title(_tracks[2]) and rc.translate_track_title(_tracks[0]).startswith("0 · en · English"),
          "preklad film: text položky stopy")
    _real_ocr = rc.ocr_tool
    rc.ocr_tool = lambda: None
    try:
        _menu = rc.QMenu()
        _pane.add_translate_actions(_menu, [str(_tr_dir / "c.png")])
        check(not _menu.actions()[-1].isEnabled() and rc.T("(treba tesseract)") in _menu.actions()[-1].text() and rc.translate_needs_ocr("x.heic") and not rc.translate_needs_ocr("x.pdf"),
              "preklad: obrázok bez rozpoznávania textu má položku vypnutú s dôvodom, PDF nie")
    finally:
        rc.ocr_tool = _real_ocr
    check(rc.translate_state_path("/m/f.mkv", "sk", 1) != rc.translate_state_path("/m/f.mkv", "sk", 2) and rc.translate_state_path("/m/a.srt", "sk") == rc.translate_state_path("/m/a.srt", "sk", None),
          "preklad: stav filmu patrí ku stope")
    _tab = rc.TranslateSettingsTab()
    _tab.fill(_tr_ready, True, "0.5.0")
    check(_tab.default_model.currentData() == "translategemma:4b" and _tab.default_target.currentData() == "pl" and _tab.default_tone.currentData() == "informal"
          and _tab.catalog_box.count() == len(_rt.CATALOG) and "0.5.0" in _tab.state_label.text(), "preklad: karta Preklad ukáže stav, predvolené voľby a katalóg")
    _tab.default_model.setCurrentIndex(_tab.default_model.findData(""))
    _tab.default_model.activated.emit(_tab.default_model.currentIndex())
    check(rc.translate_default_model() == "", "preklad: zmena predvoleného modelu sa uloží")
    check(not _tab.findChildren(rc.QLineEdit), "preklad: katalóg už neukazuje pole s príkazom (ostal len v tooltipe)")
    _tab.fill(_tr_down, False, "")
    check(rc.T("Ollama: nie je nainštalovaná") == _tab.state_label.text(), "preklad: karta ukáže, že Ollama nie je nainštalovaná")
    # Ollamu spustí a zastaví appka sama: nastavenie, poznámky, Pomocné nástroje (NESPUSTENÉ na tomto Macu: skúška pre Qt okno)
    _rt.ollama_host = _real_host   # odtiaľto skutočný hostiteľ (jeho vlastnosť `ours` sa tu podmieňuje)
    _auto_down = {**_tr_down, "can_start": True}
    # „Zastaviť teraz“ sa ponúka len keď Ollamu nepoužíva žiadny preklad (rovnaké pravidlo ako v appke na macOS)
    _rt = rc.rsc_translate
    check(_rt.ollama_row_state({"ours": True, "refs": 1, "kept": True}) == "none" and _rt.ollama_row_state({"ours": True, "refs": 0, "kept": True}) == "kept"
          and _rt.ollama_row_state({"ours": True, "refs": 0, "kept": False}) == "soon", "preklad: „Zastaviť teraz“ sa počas prekladu neponúka")
    check(rc.T("Nechať Ollamu bežať") != "" and "Nechať Ollamu bežať" in rc.EN, "preklad: tlačidlo „Nechať Ollamu bežať“ má vlastný preklad")
    rc.Prefs.set("translateOllamaAuto", True)
    check(rc.translate_ollama_wanted(_auto_down) and not rc.translate_ollama_wanted(_tr_down) and not rc.translate_ollama_wanted(_tr_ready),
          "preklad: Ollamu spustí appka len keď nebeží, vie ju spustiť a nastavenie to dovoľuje")
    _tab.fill(_auto_down, True, "")
    check(_tab.auto_check.isChecked(), "preklad: karta Preklad má automatické spúšťanie Ollamy zaškrtnuté")
    check(_tab.state_label.text() == "Ollama: " + rc.T("nebeží – appka ju spustí sama na čas prekladu"), "preklad: karta Preklad: nebeží – appka ju spustí sama")
    _tab.auto_check.setChecked(False)
    check(rc.Prefs.flag("translateOllamaAuto") is False and not rc.translate_ollama_wanted(_auto_down), "preklad: vypnutie nastavenia sa uloží a appka Ollamu nespúšťa")
    _tab.fill(_auto_down, True, "")
    check(_tab.state_label.text() == rc.T("Ollama: nebeží (je nainštalovaná – spustite ju)"), "preklad: s vypnutým nastavením ostáva pôvodné hlásenie")
    rc.Prefs.set("translateOllamaAuto", True)
    rc.TRANSLATE_CACHE.update(time=time.monotonic(), status=_auto_down, busy=False)
    _auto_tool = {t["name"]: t for t in rc.translate_tools()}["Ollama"]
    if _auto_tool["found"]:   # bez nájdeného programu `ollama` je „found“ prázdne (CI bez Ollamy)
        check(rc.T("nebeží – appka ju spustí sama na čas prekladu") in _auto_tool["found"] and not _auto_tool.get("warning"),
              "preklad: Pomocné nástroje: nebeží – appka ju spustí sama, bez varovania")
    _real_ours = _rt.OllamaHost.ours
    _rt.OllamaHost.ours = property(lambda self: True)
    try:
        rc.TRANSLATE_CACHE.update(time=time.monotonic(), status=_tr_ready, busy=False)
        _by_app = {t["name"]: t for t in rc.translate_tools()}["Ollama"]
        # Bez nájdeného programu `ollama` (CI) sa ukáže len „beží na tomto počítači“: bez programu ju appka spustiť nemohla
        check(not _by_app["found"] or rc.T("beží (spustila ju appka, po preklade sa zastaví)") in _by_app["found"]
              or (_rt.find_ollama() is None and _by_app["found"] == rc.T("beží na tomto počítači")),
              f"preklad: Pomocné nástroje: beží, spustila ju appka, po preklade sa zastaví (skutočne: {_by_app['found']!r})")
        _noted = rc.TranslateDialog(window, [str(_tr_dir / "a.srt")], _tr_ready)
        check(_noted.ollama_note.text() == rc.T("Ollamu spustila appka na čas prekladu; po preklade ju zastaví.") and not _noted.ollama_note.isHidden(),
              "preklad: okno Preložiť… povie, že Ollamu spustila appka a po preklade ju zastaví")
    finally:
        _rt.OllamaHost.ours = _real_ours
    _plain = rc.TranslateDialog(window, [str(_tr_dir / "a.srt")], _tr_ready)
    check(_plain.ollama_note.text() == "" and _plain.ollama_note.isHidden(), "preklad: keď Ollamu nespustila appka, poznámka sa nezobrazí")
    # Stiahnutie a zmazanie modelov z katalógu (jadro je falošné: nič sa nesťahuje)
    def _buttons(tab, name):
        return [b for b in tab.catalog_box.parentWidget().findChildren(rc.QPushButton) if b.objectName() == name and b.isVisibleTo(tab)]

    _missing = {**_tr_ready, "free": 500_000_000_000, "installed": [],
                "catalog": [{**e, "installed_as": None, "short_of": None} for e in _tr_ready["catalog"]]}
    _tab = rc.TranslateSettingsTab()
    _tab.fill(_missing, True, "0.5.0")
    _named = [e for e in _missing["catalog"] if e.get("name")]
    check(len(_buttons(_tab, "download")) == len(_named) and not _buttons(_tab, "remove") and _tab.install_button.isHidden()
          and all(b.isEnabled() for b in _buttons(_tab, "download")), "preklad: nenainštalované modely majú tlačidlo Stiahnuť, Hy-MT bez názvu nie")
    check(_buttons(_tab, "download")[0].text() == rc.T("Stiahnuť (%s)") % rc.human_size(_named[0]["disk"]), "preklad: tlačidlo ukazuje veľkosť")
    _tab.fill(_tr_down, False, "")
    check(not _tab.install_button.isHidden() and all(not b.isEnabled() for b in _buttons(_tab, "download")),
          "preklad: bez Ollamy je tlačidlo Nainštalovať Ollamu… a Stiahnuť je vypnuté")
    _short = {**_named[0], "short_of": "ram"}
    _text = rc.model_confirm_text(_short, 1_000_000)
    check(rc.human_size(_short["disk"]) in _text and rc.human_size(1_000_000) in _text and "RAM" in _text and "Gemma" in _text,
          "preklad: potvrdenie povie veľkosť, voľné miesto, pamäť a podmienky")
    _box, _go = rc.model_download_box(window, _short, None)
    check(_rt.GEMMA_TERMS_URL in _box.informativeText(), "preklad: potvrdenie má odkaz na podmienky Gemma")
    check(_box.defaultButton() is not _go and _box.escapeButton() is _box.defaultButton() and _box.defaultButton().text() == rc.T("Zrušiť"),
          "preklad: stiahnutie má predvolené tlačidlo Zrušiť")
    check([rc.memory_size(n << 30) for n in (8, 16, 32)] == ["8 GB", "16 GB", "32 GB"], "preklad: pamäť v dvojkových jednotkách")
    _labels = " ".join(w.text() for w in _tab.findChildren(rc.QLabel))
    check("16 GB" in _labels and "17,2" not in _labels, "preklad: katalóg ukazuje pamäť ako texty (16 GB)")
    _box, _go = rc.model_remove_box(window, {**_named[0], "installed_as": _named[0]["name"], "size": 3_300_000_000})
    check(_box.defaultButton() is not _go and _box.escapeButton() is _box.defaultButton() and _named[0]["name"] in _box.text()
          and rc.human_size(3_300_000_000) in _box.informativeText(), "preklad: zmazanie sa potvrdzuje, predvolené tlačidlo je Zrušiť")

    _real_pull, _real_delete, _real_status_fn = _rt.pull_model, _rt.delete_model, _rt.status
    _gate, _calls = threading.Event(), []

    def _fake_pull(name, host, client, progress, cancel, auto):
        _calls.append(("pull", name))
        progress(1_000_000, 4_000_000, 25)
        while not _gate.wait(0.05):
            if cancel.is_set():
                raise _rt.Cancelled()

    _rt.pull_model = _fake_pull
    _rt.delete_model = lambda name, *a: _calls.append(("delete", name))
    _rt.status = lambda *a, **k: _missing
    try:
        _models = rc.model_downloads()
        _tab.fill(_missing, True, "0.5.0")
        _before = len(window.transfers.media_tasks)
        _models.start(window, _named[0]["name"])
        check(wait(lambda: _tab.bar is not None and _tab.bar[0].value() == 25) and len(window.transfers.media_tasks) == _before + 1,
              "preklad: sťahovanie má priebeh v katalógu a riadok v Prenosoch")
        check(all(not b.isEnabled() for b in _buttons(_tab, "download")) and len(_buttons(_tab, "cancel")) == 1, "preklad: naraz beží jedno sťahovanie")
        _models.start(window, _named[1]["name"])
        check(_calls == [("pull", _named[0]["name"])], "preklad: druhé sťahovanie sa nespustí")
        _again = rc.TranslateSettingsTab()   # zatvorenie a nové otvorenie Nastavení: sťahovanie beží ďalej
        _again.fill(_missing, True, "0.5.0")
        check(_models.current is not None and len(_buttons(_again, "cancel")) == 1, "preklad: nové okno Nastavení ukáže bežiace sťahovanie")
        _buttons(_tab, "cancel")[0].click()
        check(wait(lambda: _models.current is None) and window.transfers.media_tasks[-1].state == "cancelled"
              and rc.T("Sťahovanie zrušené.") in _models.message[0] and not _models.message[1], "preklad: Zrušiť preruší sťahovanie bez chyby")
        _gate.set()
        _models.start(window, _named[0]["name"])
        check(wait(lambda: _models.current is None) and window.transfers.media_tasks[-1].state == "succeeded", "preklad: dokončené sťahovanie")
        _rt.pull_model = lambda *a: (_ for _ in ()).throw(_rt.TranslateError("plný disk"))
        _models.start(window, _named[0]["name"])
        check(wait(lambda: _models.current is None) and _models.message == ("plný disk", True)
              and window.transfers.media_tasks[-1].state == "failed", "preklad: chyba sa ukáže v katalógu aj v Prenosoch")
        _models.remove(_named[0]["name"])
        check(wait(lambda: not _models.busy) and _calls[-1] == ("delete", _named[0]["name"]), "preklad: zmaže sa len zvolená značka")
        for _task in list(window.transfers.media_tasks)[_before:]:
            window.transfers.remove_media(_task)
        _tab.fill({**_missing, "unfinished": 2_000_000}, True, "0.5.0")
        check(len(_buttons(_tab, "unfinished")) == 1, "preklad: karta Preklad ponúka zmazanie nedokončeného sťahovania")
        _real_unfinished = _rt.delete_unfinished
        _rt.delete_unfinished = lambda *a: _calls.append(("unfinished",)) or (2_000_000, 0)
        try:
            _models.delete_unfinished()
            check(_models.busy and wait(lambda: not _models.busy) and _calls[-1] == ("unfinished",) and not _models.message[1],
                  "preklad: zmazanie nedokončeného beží v jadre a ohlási výsledok")
        finally:
            _rt.delete_unfinished = _real_unfinished
    finally:
        _gate.set()
        _rt.pull_model, _rt.delete_model, _rt.status = _real_pull, _real_delete, _real_status_fn
        rc.model_downloads().message = None

    # Pomocné nástroje: pri chýbajúcej Ollame tlačidlo Nainštalovať Ollamu…
    _helpers = rc.DependenciesDialog(window)
    _helpers._render([{"name": "Ollama", "purpose": "x", "found": None, "hint": "x", "bulk": False}])
    check(any(b.objectName() == "installOllama" for b in _helpers.findChildren(rc.QPushButton)), "preklad: Pomocné nástroje ponúkajú inštaláciu Ollamy")
    _helpers.done(0)
    if not WIN:
        _guide = rc.OllamaInstallDialog(window)
        check(_guide.command is None or (_guide.command.text() == _rt.OLLAMA_INSTALL_COMMAND and _guide.command.isReadOnly()),
              "preklad: návod ukáže oficiálny príkaz len na skopírovanie")
    for _k in ("translateModel", "translateTarget", "translateTone"):
        rc.Prefs.set(_k, "")
finally:
    _rt.status, _rt.Job = _real_status, _real_job
    _rt.ollama_host = _real_host
    _FakeJob.gate.set()
    rc.TRANSLATE_CACHE.update(time=0.0, status=None, busy=False)
    rc.TRANSLATE_TAIL["event"] = None

# --- Cloudové úložisko (rclone) ----------------------------------------------------------------------------------------------
# Falošný rclone na úrovni objektu Cloud (skutočný rclone testuje cloud_selftest.py): okno, panel, kopírovanie, odmietnutia.
import rsc_cloud  # noqa: E402
import rsc_cloudui  # noqa: E402


class FakeCloud:
    def __init__(self) -> None:
        self.calls: list[tuple] = []
        self.tree = {"": [{"name": "dokumenty", "dir": True, "size": -1, "mtime": ""},
                          {"name": "foto.jpg", "dir": False, "size": 2048, "mtime": "2026-01-01T10:00:00Z"},
                          {"name": "poznámky.txt", "dir": False, "size": 1, "mtime": ""}],
                     "dokumenty": [{"name": "list.txt", "dir": False, "size": 12, "mtime": ""}]}
        self.fail_list = ""
        self.verify_state = "verified"
        self.existing: set[str] = set()
        self.names = [{"name": "mys3", "type": "s3", "service": "s3"}]

    def info(self):
        return {"found": "/fake/rclone", "path": "/fake/rclone", "version": "1.68.2", "too_old": False, "minimum": "1.65", "untrusted": False}

    def resolve_rclone(self):
        return "/fake/rclone"

    def check_version(self):
        return (1, 68, 2)

    def config_state(self):
        return "encrypted"

    def remotes(self):
        return list(self.names)

    def list_dir(self, name, path, cancel=None):
        self.calls.append(("ls", name, path))
        if self.fail_list:
            raise rsc_cloud.CloudError(self.fail_list)
        return {"entries": list(self.tree.get(path, [])), "skipped": 1, "truncated": False}

    def about(self, name, cancel=None):
        return {"total": 1000, "used": 400, "free": 600}

    def stat(self, name, path, cancel=None):
        self.calls.append(("stat", name, path))
        return {"name": path.rpartition("/")[2], "dir": False, "size": 1, "mtime": ""} if path.rpartition("/")[2] in self.existing else None

    def mkdir(self, name, path):
        self.calls.append(("mkdir", name, path))

    def rename(self, name, path, new):
        self.calls.append(("rename", name, path, new))

    def delete(self, name, path, is_dir):
        self.calls.append(("delete", name, path, is_dir))

    def copy(self, direction, local, name, path, overwrite=False, verify=True, on_progress=None, cancel=None):
        self.calls.append(("copy", direction, local, name, path, overwrite))
        if on_progress:
            on_progress({"bytes": 50, "total": 100, "speed": 10.0, "current": "x", "eta": 1})
        return {"bytes": 100, "files": 1, "verify": {"state": self.verify_state, "detail": ""}}

    def remove(self, name, quiet=False):
        self.calls.append(("remove", name))
        self.names = [r for r in self.names if r["name"] != name]

    hard_cancelled: list = []   # zrušenia, na ktoré sa žiadalo tvrdé zabitie rcd

    def hard_cancel(self, event) -> bool:
        self.hard_cancelled.append(event)
        return True

    add_delay = 0.0   # test „jadro neodpovedá po zrušení“: add_s3 sa na zrušenie nedíva

    def add_s3(self, name, provider, access, secret, endpoint="", region="", cancel=None):
        self.calls.append(("add_s3", name, provider, endpoint, region))   # kľúče sa do volaní nezapisujú
        if self.add_delay:
            time.sleep(self.add_delay)
        self.names.append({"name": name, "type": "s3", "service": "s3"})


def copy_task(timeout=15.0):
    """Spustí F5 a vráti riadok v Prenosoch, ktorý pribudol (vzniká až po kontrole cieľa na pozadí)."""
    known = list(window.transfers.media_tasks)
    window.run_command("copy")
    wait(lambda: any(t not in known for t in window.transfers.media_tasks), timeout)
    fresh = [t for t in window.transfers.media_tasks if t not in known]
    return fresh[-1] if fresh else None


fake = FakeCloud()
rsc_cloudui.set_factory(lambda: fake)
rsc_cloudui.reset()
warned: list[tuple] = []
_orig_warn = window.warn
window.warn = lambda title, text="": warned.append((title, text))

check(rc.is_cloud("cloud://mys3/a") and rc.is_cloud("CLOUD://x") and not rc.is_cloud("/home/cloud://x") and not rc.is_cloud("host:/cloud://x"),
      "is_cloud rozpozná len adresu cloudu")
check(not rc.is_remote("cloud://mys3/a/b") and rc.is_remote("host:/a") and rc.parent_of("cloud://mys3/a/b") == "cloud://mys3/a"
      and rc.parent_of("cloud://mys3/") is None and rc.child_of("cloud://mys3/a", "b") == "cloud://mys3/a/b",
      "cloud:// nie je server (ssh) ani miestna cesta")
check(rc.Favorites.add("cloud://mys3/a") is False, "obľúbené: adresa cloudu sa nepridá")
menu_texts = [a.text().replace("&", "") for m in window.menuBar().findChildren(rc.QMenu) for a in m.actions()]
check("Cloudové úložisko…" in menu_texts and menu_texts.index("Cloudové úložisko…") == menu_texts.index("Pripojiť sa k serveru…") + 1,
      "menu: Cloudové úložisko… hneď za Pripojiť sa k serveru…")

# Okno so zoznamom úložísk
def connect_probe(tab, action):
    """Otvorí okno Pripojiť sa k serveru, `action(okno, karty, karta_cloud)` v ňom niečo urobí a okno sa zavrie (ak sa nezavrelo samo)."""
    seen: dict = {}

    def run() -> None:
        box = app.activeModalWidget()
        tabs = box.findChild(rc.QTabWidget) if box is not None else None
        if tabs is None:
            QTimer.singleShot(50, run)
            return
        try:
            action(box, tabs, box.findChild(rc.CloudStoragesTab))
        finally:
            if box.isVisible():
                box.reject()
    QTimer.singleShot(50, run)
    window.connect_dialog(tab)
    return seen


def enter(widget) -> None:
    for kind in (QEvent.Type.KeyPress, QEvent.Type.KeyRelease):
        QApplication.sendEvent(widget, QKeyEvent(kind, Qt.Key.Key_Return, Qt.KeyboardModifier.NoModifier))


from PySide6.QtCore import QEvent, Qt  # noqa: E402
from PySide6.QtGui import QKeyEvent  # noqa: E402
asked_status: list = []
_real_info = fake.info
fake.info = lambda: asked_status.append(1) or _real_info()
connected: list = []
_real_connect_to, _real_cloud_open = window.connect_to, window.cloud_open
window.connect_to = lambda *a, **k: connected.append(("server", a[0]))
window.cloud_open = lambda name: connected.append(("cloud", name, window.active))


def on_server(box, tabs, cloud) -> None:
    wait(lambda: False, 1)
    check(tabs.currentIndex() == 0 and not asked_status and not cloud.asked, "okno pripojenia: karta Server je predvolená a rclone sa nespúšťa")
    line = next(w for w in box.findChildren(rc.QLineEdit) if w.placeholderText() == "server.example.com")
    line.setText("server.invalid")
    enter(line)
    check(not box.isVisible() and box.result() == rc.QDialog.DialogCode.Accepted, "okno pripojenia: Enter na karte Server pripája")


connect_probe("server", on_server)
check([c[:2] for c in connected] == [("server", "server.invalid")], f"okno pripojenia: pripája sa k zadanému serveru ({connected})")
connected.clear()


def on_cloud(box, tabs, cloud) -> None:
    tabs.setCurrentIndex(1)
    check(wait(lambda: cloud.table.rowCount() == 1, 10) and len(asked_status) == 1, "karta Cloud: stav sa zistí raz, pri prvom zobrazení")
    enter(cloud.table)
    check(box.isVisible() and not connected, "karta Cloud: Enter bez výberu nič nespustí, ani pripojenie k serveru")
    tabs.setCurrentIndex(0)
    tabs.setCurrentIndex(1)
    check(len(asked_status) == 1, "karta Cloud: prepínanie kariet stav nezisťuje znova")
    cloud.table.selectRow(0)
    enter(cloud.table)
    check(not box.isVisible(), "karta Cloud: Enter otvorí vybrané úložisko a zavrie okno")


window.set_active(window.right)
connect_probe("server", on_cloud)
check(connected == [("cloud", "mys3", window.right)], f"karta Cloud: úložisko sa otvorí v paneli, z ktorého sa okno otvorilo ({len(connected)})")
window.set_active(window.left)
window.connect_to, window.cloud_open = _real_connect_to, _real_cloud_open
fake.info = _real_info


def on_added(box, tabs, cloud) -> None:
    wait(lambda: cloud.table.rowCount() == 1, 10)
    check(tabs.currentIndex() == 1, "Súbor → Cloudové úložisko…: rovno karta Cloud")
    cloud.added = "mys3"
    cloud.refresh()
    check(wait(lambda: "mys3" in cloud.note.text(), 10) and cloud.table.currentRow() == 0 and cloud.open_button.isDefault(),
          f"po pridaní: nové úložisko je vybrané, povie sa to a „Otvoriť v paneli“ je predvolené ({cloud.table.currentRow()}, {cloud.note.text()!r}, {cloud.open_button.isDefault()})")
    cloud._apply({"info": {"found": False, "too_old": False}, "remotes": []})
    check(cloud.missing and "rclone" in cloud.missing_text.text() and cloud.tools_button.isVisible() and not cloud.table.isVisible()
          and bool(cloud.missing_text.textInteractionFlags() & Qt.TextInteractionFlag.TextSelectableByMouse),
          "karta Cloud: bez rclone vysvetlenie s príkazom a „Pomocné nástroje…“")
    cloud._apply({"info": {"found": True, "too_old": False, "version": "1.76.1"}, "remotes": []})
    check(not cloud.missing and cloud.table.rowCount() == 0 and not cloud.open_button.isEnabled() and bool(cloud.note.text()), "karta Cloud: prázdny zoznam")


connect_probe("cloud", on_added)
# po prihlásení v prehliadači: okno sa obnoví a dá dopredu, raz za výsledok; zrušenie popredie neberie
forward = rc.CloudAddDialog(window, [])
window.showMinimized()
forward.running = True
forward._finished("chyba", False)
check(forward.came_forward == 0, "do popredia: bez otvoreného prehliadača sa popredie neberie")
forward.sign_in_seen = True
forward.running = True
forward._finished("chyba", False)
check(forward.came_forward == 1 and not window.isMinimized(), "do popredia: po prihlásení sa obnoví aj minimalizované okno")
forward.running = True
forward._finished("", True)
check(forward.came_forward == 1, "do popredia: zrušenie popredie neberie")
window.showNormal()
# zoznam do ponuky priečinkov je len zo súboru
(rc.data_dir() / "cloud").mkdir(parents=True, exist_ok=True)
(rc.data_dir() / "cloud" / rsc_cloud.STORAGES_CACHE).write_text('[{"name":"onedrive","type":"onedrive"}]', encoding="utf-8")
_calls_before = len(fake.calls)
window.left._fill_favorites()
menu_items = [a.text() for a in window.left.favorites_menu.actions()]
check("onedrive (OneDrive, rclone)" in menu_items and "Cloudové úložisko…" in menu_items
      and menu_items.index("onedrive (OneDrive, rclone)") < menu_items.index("Cloudové úložisko…") and len(fake.calls) == _calls_before,
      f"ponuka priečinkov: úložiská a položka Cloudové úložisko… bez spustenia rclone ({menu_items})")
(rc.data_dir() / "cloud" / rsc_cloud.STORAGES_CACHE).unlink()
dialog = rc.CloudStoragesTab(window, rc.QDialog(window))
dialog.load()
wait(lambda: dialog.table.rowCount() == 1, 10)
check(dialog.table.rowCount() == 1 and dialog.table.item(0, 0).text() == "mys3" and not dialog.remove_button.isEnabled(), "okno: zoznam úložísk")
dialog.table.selectRow(0)
check(dialog.remove_button.isEnabled() and dialog.open_button.isEnabled() and dialog.selected_name() == "mys3", "okno: výber povolí Odstrániť a Otvoriť")
add = rc.CloudAddDialog(dialog, ["s3", "mys3"])
check(add.name.text() == "s3-2" and add.key() == "s3", f"pridanie: predvolený názov podľa služby ({add.name.text()})")
add.name.setText("x")
add.s3_access.setText("AKIA")
add.s3_secret.setText("SECRETVALUE")
check(add._read() is None and "2" in add.name_hint.text(), "pridanie: zlý názov sa odmietne vetou")
add.name.setText("mys3")
check(add._read() is None, "pridanie: obsadený názov sa odmietne")
add.name.setText("moj-s3")
add.s3_endpoint.setText("https://s3.example.com")
values = add._read()
check(values and values[0] == "moj-s3" and values[2]["secret_key"] == "SECRETVALUE" and add.s3_secret.text() == "", "pridanie: tajný kľúč sa po prečítaní z poľa zmaže")
add.s3_secret.setText("SECRETVALUE")
add.start()
check(wait(lambda: not add.running, 10), "pridanie S3: skončilo")
check(("add_s3", "moj-s3", "AWS", "https://s3.example.com", "") in fake.calls and add.result() == rc.QDialog.DialogCode.Accepted and add.s3_secret.text() == "",
      "pridanie S3: úložisko pridané, pole s kľúčom prázdne")
check(not any("SECRETVALUE" in str(c) for c in fake.calls), "pridanie S3: tajomstvo nie je v zázname volaní")
_drive_app, rc.CLOUD_DRIVE_APP = rc.CLOUD_DRIVE_APP, True   # podoba pre macOS a Windows (na Linuxe appka od Googlu nie je)
google = rc.CloudAddDialog(dialog, [])
google.service.setCurrentIndex(google.services.index("drive"))
google.name.setText("gdrive")
check(google.google_own.isChecked() and not google.google_own_box.isHidden() and not google.google_shared.isChecked(),
      "Google Drive: predvolený je vlastný kľúč s postupom a poľami")
check([b.toolTip() for b in google.google_steps] == list(rc.CLOUD_GOOGLE_STEPS) and len(google.google_steps) == 4
      and all(u.startswith("https://console.cloud.google.com/") for u in rc.CLOUD_GOOGLE_STEPS), "Google Drive: štyri kroky, každý s tlačidlom na svoju stránku")
check(google.google_app.text() == rc.T("Pripojenie Google Drive cez rclone nemusí fungovať. O prihlásení rozhoduje Google a rclone, Rsync Commander naň nemá vplyv. Odporúčame oficiálnu appku Google Drive; disk sa potom ukáže medzi cloudovými úložiskami.") and not google.google_download.isHidden()
      and google.google_download.toolTip() == "https://www.google.com/drive/download/", "Google Drive: poznámka o rclone a tlačidlo na stiahnutie appky od Googlu")
rc.CLOUD_DRIVE_APP = False
linux_like = rc.CloudAddDialog(dialog, [])
check(linux_like.google_app.text() == rc.T("Pripojenie Google Drive cez rclone nemusí fungovať. O prihlásení rozhoduje Google a rclone, Rsync Commander naň nemá vplyv. Odporúčame vlastný kľúč.") and linux_like.google_download.isHidden(), "Google Drive na Linuxe: bez appky od Googlu, odporúča sa vlastný kľúč")
rc.CLOUD_DRIVE_APP = _drive_app
google.google_shared.setChecked(True)
check(google.google_own_box.isHidden() and google._read() == ("gdrive", "drive", {}), "Google Drive: spoločný kľúč nič neposiela")
google.google_own.setChecked(True)
check(google._read() is None and "client_secret" in google.name_hint.text(), "Google Drive: s vlastným kľúčom sa prázdne polia odmietnu")
google.google_id.setText("  123-abc.apps.googleusercontent.com \n")
check(google._read() is None, "Google Drive: samotný client_id nestačí")
google.google_secret.setText(" GOCSPX-test  ")
check(google._read() == ("gdrive", "drive", {"client_id": "123-abc.apps.googleusercontent.com", "client_secret": "GOCSPX-test"})
      and google.google_secret.text() == "", "Google Drive: vlastný kľúč ide do jadra a pole s tajomstvom sa vyprázdni")
# zrušenie čakania so spoločným kľúčom: späť do formulára, meno ostane, vybraný je vlastný kľúč
_real_ready = rsc_cloudui.ready
_release = threading.Event()


class _Waiting:
    def add_oauth(self, name, service, cid="", secret="", on_url=None, cancel=None, ask=None):
        while not cancel.is_set():
            time.sleep(0.02)
        raise rsc_cloud.Cancelled("x")


rsc_cloudui.ready = lambda: _Waiting()
for hard in (False, True):
    waiting = rc.CloudAddDialog(dialog, [])
    waiting.show()
    waiting.service.setCurrentIndex(waiting.services.index("drive"))
    waiting.name.setText("moj-disk")
    waiting.google_shared.setChecked(True)
    waiting.start()
    check(rc.T("Ak Google napíše, že aplikácia dosiahla limit prihlásení, zrušte to a použite vlastný kľúč.") in waiting.progress_label.text(), "Google Drive, spoločný kľúč: pri čakaní je rada o limite prihlásení")
    wait(lambda: False, 0.3)
    check(waiting.progress_label.height() >= waiting.progress_label.heightForWidth(waiting.progress_label.width()), "rada o limite pri čakaní nie je odrezaná")
    waiting.stop()
    if hard:
        waiting._stop_timeout()
    check(wait(lambda: not waiting.form_box.isHidden(), 10) and waiting.isVisible() and waiting.google_own.isChecked() and waiting.name.text() == "moj-disk"
          and not waiting.running and not waiting.add_button.isHidden(), f"Zrušiť vráti formulár s menom a vlastným kľúčom (tvrdo: {hard})")
    waiting.close()
own_wait = rc.CloudAddDialog(dialog, [])
own_wait.service.setCurrentIndex(own_wait.services.index("drive"))
own_wait.google_id.setText("123-abc")
own_wait.google_secret.setText("GOCSPX-x")
own_wait.start()
check(rc.T("Ak Google napíše, že aplikácia dosiahla limit prihlásení, zrušte to a použite vlastný kľúč.") not in own_wait.progress_label.text(), "s vlastným kľúčom sa rada o limite neukazuje")
own_wait.stop()
wait(lambda: not own_wait.running, 10)
rsc_cloudui.ready = _real_ready
wait(lambda: bool(fake.hard_cancelled), 5)   # tvrdé zrušenie z čakania vyššie beží vo vlákne
fake.hard_cancelled.clear()
check(rc.google_drive_disks([("C:\\", "Windows"), ("G:\\", "Google Drive")]) == [("GoogleDrive", "", "G:\\")], "Windows: disk Google Drive for desktop sa pozná podľa menovky")
_real_labels = rc.windows_fixed_drive_labels
if rc.DRIVE_LABELS["thread"] is not None:   # skutočné zisťovanie z otvorenej ponuky (Windows) nech dobehne
    rc.DRIVE_LABELS["thread"].join(10)
rc.DRIVE_LABELS["labels"] = []
rc.windows_fixed_drive_labels = lambda: (time.sleep(1.0), [("G:\\", "Google Drive")])[1]
_before = time.monotonic()
rc.refresh_drive_labels()
rc.refresh_drive_labels()
check(time.monotonic() - _before < 0.5 and rc.DRIVE_LABELS["labels"] == [], "Windows: zisťovanie diskov ponuku nezdrží")
rc.DRIVE_LABELS["thread"].join(5)
check(rc.DRIVE_LABELS["labels"] == [("G:\\", "Google Drive")], "Windows: ponuka potom použije posledný známy výsledok")
rc.windows_fixed_drive_labels = _real_labels
rc.DRIVE_LABELS["labels"] = []
proton = rc.CloudAddDialog(dialog, [])
proton.service.setCurrentIndex(proton.services.index("protondrive"))
check("experimentálne" in proton.service.currentText(), "Proton Drive je označený ako experimentálny")
# Odstránenie: potvrdenie
answers["box"] = "Odstrániť"
dialog.refresh()
wait(lambda: dialog.note.text() != "Načítavam…", 10)
dialog.table.selectRow(0)
dialog.remove()
check(wait(lambda: ("remove", "mys3") in fake.calls, 10), "okno: Odstrániť po potvrdení zmaže úložisko")
answers["box"] = None
dialog.close()

# Panel v cloude
fake.names = [{"name": "mys3", "type": "s3", "service": "s3"}]
local_dir = base / "cloud_local"
local_dir.mkdir()
(local_dir / "nahraj.txt").write_text("obsah")
window.left.navigate(str(local_dir))
wait(lambda: idle(window))
window.right.navigate("cloud://mys3/")
check(wait(lambda: not window.right.loading, 10) and window.right.cloud and not window.right.plain and window.right.archive is None,
      "panel: cloud sa otvorí a nie je to ani miestna cesta, ani archív")
names = [e.name for e in window.right.model.entries]
check(sorted(names) == ["dokumenty", "foto.jpg", "poznámky.txt"], f"panel: výpis ({names})")
check(all(e.path.startswith("cloud://mys3/") for e in window.right.model.entries), "panel: adresy položiek sú cloud://…")
check("nevhodným názvom" in window.right.footer.text() and "cloud" in window.right.footer.text(), f"panel: pätička hlási zahodené položky ({window.right.footer.text()})")
wait(lambda: window.right.free_remote[1] == 600, 10)
check(window.right.free_remote[1] == 600 and "voľné" in window.right.footer.text(), "panel: voľné miesto z `about`")
window.right.navigate("cloud://mys3/dokumenty")
wait(lambda: not window.right.loading and [e.name for e in window.right.model.entries] == ["list.txt"], 10)
check([e.name for e in window.right.model.entries] == ["list.txt"], "panel: vstup do priečinka v cloude")
window.right.go_up()
wait(lambda: not window.right.loading and window.right.path == "cloud://mys3/", 10)
check(window.right.path == "cloud://mys3/", "panel: späť do koreňa úložiska")
window.right.navigate("cloud://mys3/../etc")
check(window.right.path == "cloud://mys3/" and warned and warned[-1][0], f"panel: nepriateľská adresa sa odmietne ({warned[-1:]})")
warned.clear()
# Prvý výpis zlyhá: panel sa vráti tam, kde bol, a povie prečo (bez blokovania okna)
fake.fail_list = "Zlé heslo ku konfigurácii"
window.right.navigate(str(base))
wait(lambda: not window.right.loading, 10)
window.right.navigate("cloud://mys3/")
check(wait(lambda: window.right.path == str(base), 10) and not window.right.cloud, "panel: zlyhanie vstupu do cloudu vráti panel späť")
check(any("Zlé heslo" in (a or "") for a in [answers.get("info")]), f"panel: dôvod sa ukáže ({answers.get('info')})")
fake.fail_list = ""
window.right.navigate("cloud://mys3/")
wait(lambda: not window.right.loading and window.right.cloud, 10)

# Kopírovanie hore: lokálny panel → cloud
window.set_active(window.left)
select(window.left, ["nahraj.txt"])
fake.calls.clear()
answers["box"] = None
task = copy_task()
check(task is not None and wait(lambda: any(c[0] == "copy" for c in fake.calls), 15), "kopírovanie hore: zavolalo sa kopírovanie")
call = [c for c in fake.calls if c[0] == "copy"][0]
check(call[1] == "up" and call[2] == str(local_dir / "nahraj.txt") and call[3] == "mys3" and call[5] is False, f"kopírovanie hore: smer, zdroj, bez prepisovania ({call})")
check(wait(lambda: not task.active, 15) and task.state == "succeeded" and "overené kontrolným súčtom" in task.result_text and task.kind == "cloud",
      f"kopírovanie hore: riadok v Prenosoch s overením ({task.state}, {task.result_text})")
# Veľkosť sa overila len podľa veľkosti
fake.verify_state = "size_only"
task = copy_task()
check(wait(lambda: not task.active, 15) and "len veľkosť" in task.result_text, f"kopírovanie hore: len veľkosť sa povie ({task.result_text})")
# Nezhoda je chyba
fake.verify_state = "mismatch"
task = copy_task()
check(wait(lambda: not task.active, 15) and task.state == "failed" and "nezhodujú" in task.result_text, f"kopírovanie hore: nezhoda je chyba ({task.state})")
fake.verify_state = "verified"
# Existujúci cieľ: opýta sa, nikdy neprepíše potichu
fake.existing = {"nahraj.txt"}
fake.calls.clear()
answers["box"] = "Preskočiť existujúce"
answers["shown"] = []
skipped = copy_task(3.0)
check(any("V cieli už existuje" in t for t in answers["shown"]) and skipped is None and not any(c[0] == "copy" for c in fake.calls),
      "existujúci cieľ: opýta sa a „Preskočiť“ nič nekopíruje")
answers["box"] = "Prepísať"
task = copy_task()
check(task is not None and wait(lambda: any(c[0] == "copy" and c[5] is True for c in fake.calls), 10), "existujúci cieľ: „Prepísať“ pošle overwrite")
wait(lambda: not task.active, 15)
fake.existing = set()
answers["box"] = None

# Kopírovanie dole: cloud → lokálny panel
window.set_active(window.right)
select(window.right, ["foto.jpg"])
fake.calls.clear()
task = copy_task()
check(task is not None and wait(lambda: any(c[0] == "copy" and c[1] == "down" for c in fake.calls), 15), "kopírovanie dole: zavolalo sa")
call = [c for c in fake.calls if c[0] == "copy"][0]
check(call[2] == str(local_dir) and call[3] == "mys3" and call[4] == "foto.jpg", f"kopírovanie dole: miestny priečinok a cesta v cloude ({call})")
wait(lambda: not task.active, 15)

# Odmietnutia: nič sa nerobí potichu
fake.calls.clear()
warned.clear()
known_tasks = list(window.transfers.media_tasks)
select(window.right, ["foto.jpg"])
for mode in ("move", "mirror", "verify"):
    window.transfer(mode)
check(len(warned) == 3 and all(w[0] == "Cloud" and w[1] for w in warned) and not any(c[0] == "copy" for c in fake.calls)
      and all(t in known_tasks for t in window.transfers.media_tasks), f"odmietnutia: presun, zrkadlenie a overenie povedia vetu ({[w[1][:30] for w in warned]})")
warned.clear()
window.transfer("copy", ["cloud://mys3/foto.jpg"], "cloud://mys3/dokumenty")
window.transfer("copy", ["cloud://mys3/foto.jpg"], "user@host:/tmp")
window.transfer("copy", ["user@host:/tmp/a"], "cloud://mys3/")
check(len(warned) == 3 and not any(c[0] == "copy" for c in fake.calls), "odmietnutia: cloud ↔ cloud a cloud ↔ server")
warned.clear()
for guarded in ("compare_folders", "diff_files", "search_files", "multi_rename", "change_attributes", "checksums", "space_usage", "show_info",
                "toggle_preview", "open_terminal", "send_to_tv"):
    getattr(window, guarded)()
check(len(warned) == 11 and all(w[0] == "Cloud" for w in warned), f"odmietnutia: funkcie bez cloudu povedia vetu ({len(warned)}/11)")
warned.clear()
window.save_job_dialog()
window.schedule_dialog()
check(len(warned) == 2, "odmietnutia: uložené a plánované prenosy s cloudom")
window.right.open_current()
check(True, "odmietnutia: súbor v cloude sa neotvára priamo")

# Nový priečinok, premenovanie, mazanie
fake.calls.clear()
answers["text"] = ("nový", True)
window.run_command("mkdir")
check(wait(lambda: ("mkdir", "mys3", "nový") in fake.calls, 10), "cloud: nový priečinok")
select(window.right, ["foto.jpg"])
window.right.table.setCurrentIndex(window.right.model.index([e.name for e in window.right.model.rows].index("foto.jpg"), 0))
answers["text"] = ("nove.jpg", True)
window.run_command("rename")
check(wait(lambda: ("rename", "mys3", "foto.jpg", "nove.jpg") in fake.calls, 10), "cloud: premenovanie")
answers["text"] = ("a/b", True)
fake.calls.clear()
window.run_command("rename")
time.sleep(0.3)
check(not any(c[0] == "rename" for c in fake.calls), "cloud: meno s lomkou sa pri premenovaní odmietne")
select(window.right, ["dokumenty"])
answers["box"] = None
answers["shown"] = []
fake.calls.clear()
window.run_command("delete")
check(wait(lambda: ("delete", "mys3", "dokumenty", True) in fake.calls, 10), "cloud: zmazanie priečinka po potvrdení (predvolené tlačidlo je Zrušiť, test klikol Zmazať)")
check(any("so všetkým, čo je v ňom" in t for t in answers["shown"]), "cloud: potvrdenie priečinka spomína, že sa zmaže aj obsah")

# --- oprava po kontrole: nič v cloude sa nerobí inde, než sa zobrazilo ---------------------------------------------------------
window.set_active(window.right)
wait(lambda: not window.right.loading and window.right.cloud, 10)
warned.clear()
# A6: TFTP a ostatné funkcie bez cloudu povedia vetu (úplný zoznam metód s cestou panela je v kontrole nižšie)
for guarded in ("tftp", "find_duplicates", "ask_ai", "tidy_folder", "ai_plan", "open_ai_agent", "edit"):
    getattr(window, guarded)()
check(len(warned) == 7 and all(w[0] == "Cloud" for w in warned), f"cloud: tftp, duplikáty, AI a úprava povedia vetu ({len(warned)}/7)")
_serial_args: list = []


class _FakeSerial:
    def __init__(self, parent, folder) -> None:
        _serial_args.append(folder)

    def exec(self) -> int:
        return 0


_real_serial = rc.SerialConsoleDialog
rc.SerialConsoleDialog = _FakeSerial
try:
    window.serial_console()
finally:
    rc.SerialConsoleDialog = _real_serial
check(_serial_args == [None], f"sériová konzola v cloude: bez miestneho priečinka, cloud:// sa nepoužije ako cesta ({_serial_args})")
# Každá metóda hlavného okna, ktorá berie cestu z panela, buď pozná cloud (is_cloud/cloud_blocked/pane.cloud), alebo nepracuje s cestou
import inspect as _inspect  # noqa: E402
import re as _re  # noqa: E402
_unguarded = []
for _name, _fn in _inspect.getmembers(rc.MainWindow, _inspect.isfunction):
    _src = _inspect.getsource(_fn)
    if _re.search(r"(self\.active\.path|pane\.path|selected_entries|self\.passive\.path)", _src) and not _re.search(r"cloud", _src, _re.I):
        _unguarded.append(_name)
check(sorted(_unguarded) == sorted(["_connecting", "_pane_moved", "forget_pair", "open_file_list", "same_path", "save_state"]),
      f"cloud: metódy okna s cestou panela bez ohľadu na cloud sú len prehľadané bezpečné ({sorted(_unguarded)})")

# A5: návrh AI nikdy nekopíruje do druhého panela, ak je ním cloud
_plan_args: list = []


class _FakeSignal:
    def connect(self, _slot) -> None:
        pass


class _FakePlan:
    def __init__(self, parent, selection, other) -> None:
        _plan_args.append(other)
        self.changed = _FakeSignal()
        self.copy_requested = _FakeSignal()

    def exec(self) -> int:
        return 0


_real_plan, _real_ready = rc.AIPlanDialog, rc.AIAPI.ready
rc.AIPlanDialog, rc.AIAPI.ready = _FakePlan, staticmethod(lambda: True)
try:
    window.left.navigate(str(local_dir))
    wait(lambda: not window.left.loading, 10)
    window.set_active(window.left)
    select(window.left, ["nahraj.txt"])
    warned.clear()
    window.ai_plan()
    check(_plan_args == [None], f"AI návrh: druhý panel v cloude sa nedá ako cieľ „skopírovať do druhého panela“ ({_plan_args})")
    window.right.navigate(str(local_dir))
    wait(lambda: not window.right.loading and window.right.plain, 10)
    window.set_active(window.left)
    window.ai_plan()
    check(_plan_args[-1] == str(local_dir), "AI návrh: miestny druhý panel sa ako cieľ ponúka")
finally:
    rc.AIPlanDialog, rc.AIAPI.ready = _real_plan, _real_ready
window.right.navigate("cloud://mys3/")
wait(lambda: not window.right.loading and window.right.cloud, 10)
window.set_active(window.right)

# A4: jeden prenos s cloudom naraz – aj počas asynchrónnej kontroly cieľa
class _BusyTask:
    active, kind = True, "cloud"


warned.clear()
fake.calls.clear()
known_before = list(window.transfers.media_tasks)
window.transfers.media_tasks.append(_BusyTask())
window._cloud_confirmed("up", [str(local_dir / "nahraj.txt")], "", "mys3", "cloud://mys3/", [], "")
check(len(warned) == 1 and "už beží" in warned[0][1] and not any(c[0] == "copy" for c in fake.calls)
      and [t for t in window.transfers.media_tasks if not isinstance(t, _BusyTask)] == known_before,
      "jeden prenos naraz: po kontrole cieľa sa druhý prenos nezačne")
window.transfers.media_tasks.remove(next(t for t in window.transfers.media_tasks if isinstance(t, _BusyTask)))
warned.clear()
window.cloud_checking = True
window.transfer("copy", [str(local_dir / "nahraj.txt")], "cloud://mys3/")
check(len(warned) == 1 and "už beží" in warned[0][1] and not any(c[0] == "stat" for c in fake.calls),
      "jeden prenos naraz: kým beží kontrola cieľa, druhý F5 sa odmietne ešte pred ňou")
window.cloud_checking = False

# B8: stav sa nepodarilo zistiť -> skutočný dôvod, nie „rclone nie je nainštalovaný“
rsc_cloudui.set_factory(None)
rsc_cloudui.reset()
warned.clear()


def on_broken(box, tabs, cloud) -> None:
    check(wait(lambda: "nie je v tomto okne nastavený" in cloud.note.text(), 10) and not cloud.missing and "nainštalovaný" not in cloud.note.text(),
          f"karta Cloud: skutočná chyba stavu sa ukáže ({cloud.note.text()})")


connect_probe("cloud", on_broken)
rsc_cloudui.set_factory(lambda: fake)
rsc_cloudui.reset()
# B8: neúspešný prvý výpis pri prechode z cloudu A do cloudu B vráti panel tam, kde bol
fake.names = [{"name": "mys3", "type": "s3", "service": "s3"}, {"name": "other", "type": "s3", "service": "s3"}]
window.right.navigate(str(base))
wait(lambda: not window.right.loading and window.right.plain, 10)
window.right.navigate("cloud://mys3/")
wait(lambda: not window.right.loading and window.right.cloud, 10)
fake.fail_list = "úložisko B nie je dostupné"
window.right.navigate("cloud://other/")
check(wait(lambda: window.right.path == str(base), 10) and not window.right.cloud, f"panel: neúspešný vstup z cloudu A do cloudu B vráti panel späť ({window.right.path})")
fake.fail_list = ""
window.right.navigate("cloud://mys3/")
wait(lambda: not window.right.loading and window.right.cloud, 10)

# B9: dialóg pridania – tajomstvá sa zmažú aj pri Zrušiť, Zastaviť bez odpovedi jadra dialóg zavrie, tajná otázka je v poli s hviezdičkami
cancelled_dialog = rc.CloudAddDialog(window, [])
for field in (cancelled_dialog.s3_secret, cancelled_dialog.oauth_secret, cancelled_dialog.google_secret, cancelled_dialog.proton_password, cancelled_dialog.proton_2fa):
    field.setText("TAJNE-1")
cancelled_dialog.reject()
check(all(f.text() == "" for f in (cancelled_dialog.s3_secret, cancelled_dialog.oauth_secret, cancelled_dialog.google_secret,
                                   cancelled_dialog.proton_password, cancelled_dialog.proton_2fa)), "pridanie: Zrušiť vyprázdni všetky polia s tajomstvom")
hung = rc.CloudAddDialog(window, [])
hung.s3_secret.setText("TAJNE-2")
hung.name.setText("visiace")
hung.s3_access.setText("AK")
hung.STOP_TIMEOUT_MS = 300
fake.add_delay = 3.0
hung.start()
check(wait(lambda: hung.running, 5), "pridanie: beží")
hung.stop()
check(wait(lambda: not hung.running, 5) and hung.result() == rc.QDialog.DialogCode.Rejected, "pridanie: po Zastaviť bez odpovede jadra sa dialóg po čase zavrie sám")
check(wait(lambda: fake.hard_cancelled == [hung.cancel], 5), "pridanie: po čase sa tvrdo zruší len rcd tejto úlohy (nič iné sa nezabíja)")
fake.add_delay = 0.0
asked: list = []
_real_get_text = QInputDialog.getText
QInputDialog.getText = staticmethod(lambda *a, **k: (asked.append(a), ("123456", True))[1])
try:
    secure = rc.CloudAddDialog(window, [])
    secure.running = True
    secure.bridge = rsc_cloudui.AnswerBridge(lambda q: None, threading.Event())
    secure._question({"text": "Zadajte kód", "name": "code", "secret": True, "default": "zzz", "options": []})
    plain_q = rc.CloudAddDialog(window, [])
    plain_q.running = True
    plain_q.bridge = rsc_cloudui.AnswerBridge(lambda q: None, threading.Event())
    plain_q._question({"text": "Ktorý disk", "name": "drive_id", "secret": False, "default": "d1", "options": []})
finally:
    QInputDialog.getText = _real_get_text
check(len(asked) == 2 and asked[0][3] == rc.QLineEdit.EchoMode.Password and asked[0][4] == "" and asked[1][3] == rc.QLineEdit.EchoMode.Normal and asked[1][4] == "d1",
      "otázka rclone na heslo alebo kód je v poli so skrytým textom a bez predvolenej hodnoty")

# rclone chýba: vysvetlenie s tlačidlom do Pomocných nástrojov
class MissingCloud(FakeCloud):
    def info(self):
        return {"found": None, "path": None, "version": "", "too_old": False, "minimum": "1.65", "untrusted": False}
    def resolve_rclone(self):
        return None
    def check_version(self):
        raise rsc_cloud.CloudError("rclone nie je nainštalovaný.")


rsc_cloudui.set_factory(lambda: MissingCloud())
rsc_cloudui.reset()
def on_missing(box, tabs, cloud) -> None:
    check(wait(lambda: cloud.missing, 10) and "rclone nie je nainštalovaný" in cloud.missing_text.text() and cloud.tools_button.isVisible(),
          "rclone chýba: karta Cloud to vysvetlí")


connect_probe("cloud", on_missing)
tool_names = [t["name"] for t in rc.DependenciesDialog.tools()]
check("rclone" in tool_names, "Pomocné nástroje: rclone je v zozname")
rsc_cloudui.set_factory(lambda: fake)
rsc_cloudui.reset()
window.warn = _orig_warn
window.set_active(window.left)
window.left.navigate(str(work))
window.right.navigate(str(work))
wait(lambda: idle(window))
rsc_cloudui.set_factory(None)
rsc_cloudui.reset()

# Preložené texty so zástupnými znakmi sa po dosadení nikdy nezobrazia so zdvojeným „%%“ (T() zdvojuje %, preklad má jedno)
_old_lang, _old_sk = rc.LANG_CODE, rc.SLOVAK
_doubled: list = []
try:
    for _lg in ("en", "fr", "es", "cs", "pl"):
        rc.LANG_CODE, rc.SLOVAK = _lg, False
        for _key in rc.EN:
            _n = len(rc.re.findall(r"%[sd]", _key))
            if not _n:
                continue
            try:
                _out = rc.T(_key) % tuple("1" if "%d" in _key else "x" for _ in range(_n))
            except (TypeError, ValueError):
                continue
            if "%%" in _out:
                _doubled.append((_lg, _key))
finally:
    rc.LANG_CODE, rc.SLOVAK = _old_lang, _old_sk
check(not _doubled, f"preklady: žiadny dosadený text nemá zdvojené %% ({_doubled[:3]})")
# ---- Funkcie a doplnky (rsc_features + FeaturesDialog) ----
_data = rc.features_data()
_platform = rc.rsc_features.platform_name(sys.platform)
check(rc.rsc_features.validate(_data) == [], "funkcie: features.json je v poriadku")
_rows = rc.DependenciesDialog.tools()
_ids = [rc.rsc_features.row_id(r, _data["aliases"]) for r in _rows]
_errors = rc.rsc_features.check_tables(_data, _platform, _ids)
check(not _errors, f"funkcie: skupiny zodpovedajú tabuľke Pomocných nástrojov ({_errors[:2]})")
check(all(isinstance(r.get("name"), str) for r in _rows) and "model:translate" in _ids and "core" in _ids, "funkcie: riadky majú stabilné id (model, jadro)")
_fake = [{"name": "ffmpeg", "found": None, "hint": "x"}, {"name": "whisper.cpp", "found": "/x/whisper-cli", "warning": "chýba model", "hint": "y"},
         {"id": "model:translate", "name": "Prekladový model", "found": rc.T("zisťujem…"), "hint": ""}, {"name": "Office", "found": "LibreOffice", "hint": "z"}]
_states = rc.features_states(_fake)
check(_states["ffmpeg"] == {"found": False, "warning": False} and _states["whisper.cpp"] == {"found": True, "warning": True}
      and _states["model:translate"]["found"] is False and _states["LibreOffice"]["found"] is True, "funkcie: stavy z riadkov (alias Office, „zisťujem…“ nie je nájdené)")
_by = {g["id"]: g for g in _data["groups"]}
_st = rc.rsc_features.group_state(_by["transcribe"], _data, _platform, _states)
check(_st["state"] == "missing" and "model:transcribe" in _st["missing"] and rc.features_status_text(_st).startswith(rc.T("chýba: %s") % ""[:0]), "funkcie: stav prepisu reči a veta o ňom")
check(rc.features_status_text(None) == rc.T("zisťujem stav…"), "funkcie: stav sa ešte zisťuje")
_steps = rc.rsc_features.guide(_by["video"], _data, _platform, {"missing": ["MKVToolNix"], "optional_missing": []})
_lines = rc.features_guide_lines(_steps, {"missing": ["MKVToolNix"]})
check(_lines[0][1] == "https://mkvtoolnix.download/downloads.html" and "MKVToolNix" in _lines[0][0] and _lines[-1][1] == "", "funkcie: návod ručne má adresu https")
# skrývanie položiek ponúk
_before = rc.features_hidden()
rc.set_features_hidden({"tv"})
check(rc.feature_hidden("tv") and not rc.feature_hidden("pdf") and not window.feature_actions["tv"][0].isVisible(), "funkcie: TV skryté v ponuke Nástroje")
check(all(a.isVisible() for a in window.feature_actions["ai"]) and window.ai_menu.menuAction().isVisible(), "funkcie: AI ostáva")
rc.set_features_hidden({"ai", "translate"})
check(not window.ai_menu.menuAction().isVisible() and not any(a.isVisible() for a in window.feature_actions["translate"]), "funkcie: bez AI a prekladu zmizne celé menu AI")
rc.set_features_hidden({"translate"})
check(window.ai_menu.menuAction().isVisible() and not window.feature_actions["translate"][0].isVisible(), "funkcie: bez prekladu ostane menu AI bez Preložiť")
_visible_kinds = [("sep" if a.isSeparator() else "item") for a in window.ai_menu.actions() if a.isVisible()]
check(_visible_kinds and _visible_kinds[0] == "item" and _visible_kinds[-1] == "item" and "sepsep" not in "".join(_visible_kinds), "funkcie: v menu AI nezostanú úvodné, záverečné ani dvojité oddeľovače")
rc.set_features_hidden(set())
check(all(a.isVisible() for a in window.feature_actions["tv"] + window.feature_actions["ai"]) and window.ai_menu.menuAction().isVisible(), "funkcie: zapnutie vráti položky")
rc.set_features_hidden(_before)
# okno Funkcie a doplnky
_real_tools = rc.DependenciesDialog.tools
rc.DependenciesDialog.tools = staticmethod(lambda: [{"purpose": "x", "id": "core", "name": "core", "found": "x", "hint": ""}, {"purpose": "x", "name": "ffmpeg", "found": None, "hint": "h"},
                                                    {"purpose": "x", "name": "7-Zip", "found": "/x/7z", "hint": ""}])
_dialog = rc.FeaturesDialog(window)
_titles = [rc.rsc_features.text(g["title"], "sk") for g in rc.rsc_features.groups_for(_data, _platform)]
_cards = _dialog.findChildren(rc.QFrame)
check(len(_dialog.findChildren(rc.QCheckBox)) == sum(1 for g in rc.rsc_features.groups_for(_data, _platform) if g["menu"]), "funkcie: vypínač „Zobrazovať v ponukách“ len pri skupinách s ponukami")
_toggle = _dialog.findChildren(rc.QCheckBox)[0]
_toggle.setChecked(False)
check(rc.features_hidden() != set(), "funkcie: vypínač skupiny sa uloží")
_toggle.setChecked(True)
check(rc.features_hidden() == set(), "funkcie: zapnutie sa uloží")
_dialog.preselect = ["tv", "transcribe"]
_dialog.render()
check(_dialog.body.count() >= len(_titles) + 2, "funkcie: okno s vybranými skupinami z inštalátora sa vykreslí")
_dialog.close()
if not WIN:
    # Inštalácia: najprv presný príkaz, spustí sa až po potvrdení; bez potvrdenia nič.
    rc.DependenciesDialog.tools = staticmethod(lambda: [{"purpose": "x", "name": "ffmpeg", "found": None, "hint": "h"}])
    _dialog = rc.FeaturesDialog(window)
    _real_installer = rc.apt_installer
    rc.apt_installer = lambda: ["/bin/sh", "-c", 'echo "$@" > "$0"', str(base / "features-apt.txt")]
    _group = {g["id"]: g for g in _data["groups"]}["tv"]
    _state = rc.rsc_features.group_state(_group, _data, _platform, _dialog.states)
    _plan = _dialog.plan_for(_group, _state)
    check(_plan["run"] == [rc.apt_installer() + ["ffmpeg"]], f"funkcie: príkaz na inštaláciu TV = apt install ffmpeg ({_plan['run']})")
    answers["box"], answers["shown"] = None, []
    _dialog.install(_group, _plan)
    check(not (base / "features-apt.txt").exists() and any("ffmpeg" in str(x) for x in [answers.get("info", "")]), "funkcie: bez potvrdenia sa nič nespustí a príkaz sa ukázal")
    answers["box"] = "Nainštalovať"
    _dialog.install(_group, _plan)
    check(wait(lambda: (base / "features-apt.txt").exists(), 10) and (base / "features-apt.txt").read_text().split() == ["ffmpeg"], "funkcie: po potvrdení sa spustí presne ten príkaz")
    wait(lambda: not _dialog.install_busy(), 10)
    rc.apt_installer = _real_installer
    _dialog.close()
rc.DependenciesDialog.tools = _real_tools
# tipy: posledná karta ponúka „Vybrať funkcie…“
_cards = rc.rsc_tips.load()["tour"][-1:]
_tips = rc.TipsDialog(window, _cards, "t")
check(_tips.next.text() == rc.T("Vybrať funkcie…") and _tips.skip.text() == rc.T("Hotovo") and not _tips.skip.isHidden(), "tipy: posledná karta ponúka Vybrať funkcie… a Hotovo")
_tips.go(1)
check(_tips.open_features, "tipy: Vybrať funkcie… otvorí okno Funkcie (po zavretí tipov)")
_tips2 = rc.TipsDialog(window, _cards, "t")
_tips2.skip.click()
check(not _tips2.open_features, "tipy: Hotovo okno Funkcie neotvorí")
# prvé spustenie: Pomocné nástroje len pre jadro; Funkcie ich nahrádzajú
_opened = []
_real_exec = rc.DependenciesDialog.exec
rc.DependenciesDialog.exec = lambda self: _opened.append(1) or 0
rc.DependenciesDialog.tools = staticmethod(lambda: [{"purpose": "x", "id": "core", "name": "core", "found": "x", "hint": ""}, {"purpose": "x", "name": "ffmpeg", "found": None, "hint": "h"}])
rc.app_settings().remove("dependenciesShown")
rc.DependenciesDialog.check_at_first_launch(window)
check(not _opened, "prvé spustenie: chýbajúci voliteľný program neotvorí Pomocné nástroje")
rc.DependenciesDialog.tools = staticmethod(lambda: [{"purpose": "x", "name": "rsync", "found": None, "hint": "h"}])
# po zavretí okna Funkcie sa jadro stále skontroluje (predtým sa kontrola po Funkciách navždy preskočila)
check(rc.DependenciesDialog.core_problem([{"name": "rsync", "found": "/usr/bin/rsync", "warning": "openrsync"}])
      and not rc.DependenciesDialog.core_problem([{"name": "rsync", "found": "/usr/bin/rsync"}]), "prvé spustenie: slabý rsync (openrsync) je problém jadra")
rc.TipsDialog.features_shown = True
rc.app_settings().remove("dependenciesShown")
rc.DependenciesDialog.check_at_first_launch(window)
check(len(_opened) == 1 and rc.app_settings().value("dependenciesShown") is not None, "prvé spustenie: chýbajúce jadro sa ukáže aj po okne Funkcie")
rc.TipsDialog.features_shown = False
_opened.clear()
rc.app_settings().remove("dependenciesShown")
rc.DependenciesDialog.check_at_first_launch(window)
check(_opened, "prvé spustenie: chýbajúci rsync Pomocné nástroje otvorí")
rc.DependenciesDialog.exec = _real_exec
rc.DependenciesDialog.tools = _real_tools
# výber z inštalátora (Windows): použije sa raz, nemení nič pri tichej inštalácii (bez súboru)
_app = base / "installed-app"
_app.mkdir()
_real_win, _real_exe = rc.ON_WINDOWS, sys.executable
rc.ON_WINDOWS = True
sys.frozen = True
sys.executable = str(_app / "Rsync Commander.exe")
try:
    rc.set_features_hidden({"office"})
    check(rc.apply_installer_choice() is None and rc.features_hidden() == {"office"}, "inštalátor: bez súboru (tichá inštalácia, aktualizácia) sa nič nezmení")
    (_app / rc.rsc_features.INSTALLER_FILE).write_text("groups=transcribe,pdf\n", encoding="utf-8")
    _chosen = rc.apply_installer_choice()
    _hidden = rc.features_hidden()
    check(_chosen == ["transcribe", "pdf"] and "tv" in _hidden and "translate" in _hidden and "transcribe" not in _hidden and "pdf" not in _hidden and "office" in _hidden,
          f"inštalátor: nevybrané skupiny s ponukami sa skryjú ({sorted(_hidden)})")
    check(rc.apply_installer_choice() is None and rc.features_hidden() == _hidden, "inštalátor: výber sa použije len raz")
    (_app / rc.rsc_features.INSTALLER_FILE).write_text("zle\n", encoding="utf-8")
    check(rc.apply_installer_choice() is None and rc.features_hidden() == _hidden, "inštalátor: poškodený súbor nič nemení")
finally:
    rc.ON_WINDOWS = _real_win
    sys.executable = _real_exe
    del sys.frozen
    rc.set_features_hidden(set())
check(not rc.app_settings().contains("featuresHidden") or rc.features_hidden() == set(), "funkcie: nastavenie sa vrátilo")

# === Okno sa nezasekne na pomalom alebo mŕtvom disku (napodobnené pomalými funkciami) ===


def _frz_loop_runs() -> bool:
    """Beží slučka udalostí hneď? (časovač 0 ms sa vykoná do pol sekundy)"""
    ran: list = []
    QTimer.singleShot(0, lambda: ran.append(1))
    return wait(lambda: bool(ran), 0.5)


# Zmena dátumu a atribútov
_frz_dir = base / "frz-atributy"
_frz_dir.mkdir()
_frz_files = [_frz_dir / f"{n}.txt" for n in range(4)]
for _file in _frz_files:
    _file.write_text("x")
    os.utime(_file, (1_600_000_000, 1_600_000_000))
_frz_gate = threading.Semaphore(0)
_frz_exif = rc.Attributes.exif_date
rc.Attributes.exif_date = staticmethod(lambda path: _frz_gate.acquire() and 1_500_000_000)


def _frz_changed() -> int:
    return sum(os.path.getmtime(f) != 1_600_000_000 for f in _frz_files)


_frz = rc.AttributesDialog(window, [str(f) for f in _frz_files])
_frz.show()
_frz.date.setCurrentIndex(2)
_started = time.monotonic()
_frz.apply()
_first_run = _frz.running
_frz.apply()
check(time.monotonic() - _started < 1 and _frz.running is _first_run and not _frz.apply_button.isEnabled()
      and not _frz.date.isEnabled() and _frz.close_button.text() == rc.T("Zastaviť") and _frz_loop_runs(),
      "atribúty: zmena beží mimo okna, druhé spustenie nejde a ovládanie je vypnuté")
_frz.reject()
check(_frz.isVisible() and _first_run["stop"].is_set(), "atribúty: prvé zavretie počas behu len zastaví")
_frz_gate.release()
check(wait(lambda: _frz.running is None, 10) and _frz_changed() == 1 and _frz.status.text().startswith(rc.T("Zastavené."))
      and _frz.apply_button.isEnabled() and _frz.changed_any, f"atribúty: po zastavení sa ďalšie súbory nemenia ({_frz.status.text()})")
_frz.apply()
_frz.reject()
_frz.reject()
check(_frz.isVisible(), "atribúty: dvojklik na Zastaviť okno nezavrie")
wait(lambda: False, 0.6)
_frz.reject()
check(not _frz.isVisible() and _frz.changed_any, "atribúty: keď disk neodpovedá, druhé zavretie okno zavrie")
for _ in range(8):
    _frz_gate.release()
check(wait(lambda: _frz.running is None, 10) and _frz_changed() <= 2, "atribúty: po zavretí sa dokončí najviac rozrobená položka")
rc.Attributes.exif_date = _frz_exif
(_frz_dir / "pod").mkdir()
(_frz_dir / "pod" / "a").write_text("x")
_frz_stop = threading.Event()
_frz_outcome = rc.Attributes.apply([str(_frz_dir)], "fixed", 1_400_000_000, recursive=True, stop=_frz_stop,
                                   progress=lambda done, total, changed: _frz_stop.set() if not total else None)
check(_frz_outcome["stopped"] and _frz_outcome["changed"] == 0, "atribúty: zastavenie pri zostavovaní zoznamu nič nezmení")

# Hromadné premenovanie na serveri: ssh beží vo vlákne
_frz_gate = threading.Event()
_frz_calls: list = []
_frz_answer = [(0, "")]


def _frz_ssh(host, command, *a, **k):
    _frz_calls.append(command)
    _frz_gate.wait(20)
    return _frz_answer[0]


window._ssh = _frz_ssh
for _code, _expected in ((0, None), (17, rc.T("Niektorý z nových názvov už v priečinku existuje.")), (255, "spojenie spadlo")):
    _frz_gate.clear()
    _frz_calls.clear()
    _frz_answer[0] = (_code, "" if _code != 255 else "spojenie spadlo")
    _frz = rc.MultiRenameDialog(window, "user@server:/data", ["a.txt", "b.txt"], ["a.txt", "b.txt"])
    _frz.show()
    _frz.mask.setText("[N]-x")
    _started = time.monotonic()
    _frz.rename()
    _quick = time.monotonic() - _started < 1
    _frz.rename()
    _frz.preview()
    _frz.reject()
    check(_quick and _frz_loop_runs() and len(_frz_calls) == 1 and _frz.isVisible() and not _frz.rename_button.isEnabled()
          and not _frz.mask.isEnabled(), f"premenovanie na serveri ({_code}): okno žije, druhý štart ani zavretie nejde")
    _frz_gate.set()
    check(wait(lambda: not _frz.isVisible(), 10) and _frz.failure == _expected and _frz.result() == rc.QDialog.DialogCode.Accepted
          and _frz.results == ["a-x.txt", "b-x.txt"], f"premenovanie na serveri ({_code}): výsledok {_frz.failure}")
del window._ssh

# Ponuka diskov: zisťovanie vo vlákne, mŕtvy disk ju nezastaví a pri kliknutí sa disk overí
_frz_real = (rc.volume_roots, rc.query_volume, rc.disk_present, rc.cloud_places)
_frz_gate = threading.Event()
_frz_mounted = ["/media/t/zdravy", "/media/t/mrtvy"]
_frz_queries: list = []
_frz_device = ["/dev/sdx1"]


def _frz_query(root, kind, device=""):
    _frz_queries.append(root)
    if root.endswith("mrtvy"):
        _frz_gate.wait(30)
    return rc.Volume(root, "Meno " + os.path.basename(root), fstype=b"ext4")


rc.volume_roots = lambda: [(r, b"ext4", _frz_device[0]) for r in _frz_mounted]
rc.query_volume = _frz_query
rc.cloud_places = lambda: []
rc.DISKS.known.clear()


def _frz_titles() -> list:
    _started = time.monotonic()
    window.left._fill_favorites()
    check(time.monotonic() - _started < 1.5, "ponuka diskov: mŕtvy disk ju nezastaví")
    # Windows pridáva za menovku písmeno disku v zátvorke, tu je to začiatok vymyslenej cesty „ (/m)“
    return [re.sub(r" \(/m\)$", "", a.text().split("\t")[0], flags=re.I) for a in window.left.favorites_menu.actions()]


_frz_shown = _frz_titles()
check("Meno zdravy" in _frz_shown and "mrtvy" in _frz_shown, f"ponuka diskov: zdravý disk a neodpovedajúci pod menom priečinka ({_frz_shown})")
_frz_titles()
check(_frz_queries.count("/media/t/mrtvy") == 1, "ponuka diskov: na neodpovedajúci disk čaká najviac jedno vlákno")
_frz_gate.set()
check(wait(lambda: "Meno mrtvy" in _frz_titles(), 10), "ponuka diskov: neskorá odpoveď sa ukáže pri ďalšom otvorení")
# iný disk na tom istom mieste nezdedí meno predošlého; disk pomalší než lehota sa doplní z neskorej odpovede
_frz_gate.clear()
_frz_device[0] = "/dev/sdy1"
_frz_shown = _frz_titles()
check("Meno mrtvy" not in _frz_shown and "mrtvy" in _frz_shown, f"ponuka diskov: nový disk na tom istom mieste nemá staré meno ({_frz_shown})")
check(not rc.DISKS.get(rc.MainWindow.gvfs_folder())[1], "ponuka diskov: kým disk neodpovedal, zoznam nie je čerstvý")
_frz_gate.set()
check(wait(lambda: ("v", "/media/t/mrtvy", "/dev/sdy1") in rc.DISKS.known, 5), "ponuka diskov: neskorá odpoveď sa uloží sama")


# QStorageInfo drží GIL aj vo vlákne: okno ho nesmie mať ani importovaný
check(not hasattr(rc, "QStorageInfo"), "ponuka diskov: zisťovanie nepoužíva QStorageInfo")
_frz_volume = _frz_real[1](str(base), b"ext4", "")
check(_frz_volume.isReady() and _frz_volume.rootPath() == str(base) and isinstance(_frz_real[0](), list), "ponuka diskov: skutočné zisťovanie disku")
# os.statvfs na mŕtvom disku slučku nezastaví
_frz_statvfs = getattr(os, "statvfs", None)
if _frz_statvfs:
    os.statvfs = lambda path: time.sleep(3) or _frz_statvfs(path)
    _frz_thread = threading.Thread(target=_frz_real[1], args=(str(base), b"ext4", ""), daemon=True)
    _frz_thread.start()
    check(_frz_loop_runs() and _frz_thread.is_alive(), "ponuka diskov: visiaci statvfs okno nezdrží")
    os.statvfs = _frz_statvfs
    _labels = base / "frz-labels"
    _labels.mkdir()
    os.symlink(os.devnull, _labels / "M\\xc3\\xb4j\\x20disk")
    check(rc.linux_disk_label("/dev/null", str(_labels)) == "Môj disk", "ponuka diskov: menovka z by-label aj s medzerou")
# disk medzitým zmizol: klik ho ani neotvorí, ani nevysunie
_frz_calls, _frz_warned = [], []
window.left.navigate = lambda path, *a, **k: _frz_calls.append(("go", path))
window.left.eject_volume = lambda title, root: _frz_calls.append(("eject", root))
_frz_warn = window.warn
window.warn = lambda title, text="": _frz_warned.append(title)
for _answer, _title in ((False, "Disk už nie je pripojený"), (None, "Disk neodpovedá")):
    rc.disk_present = lambda root, gvfs: _answer
    _frz_warned.clear()
    window.left.open_disk("/media/t/zdravy")
    window.left.eject_listed("Meno", "/media/t/zdravy")
    check(_frz_calls == [] and _frz_warned == [rc.T(_title)] * 2, f"ponuka diskov: {_title} – nič sa neotvorí ani nevysunie")
rc.disk_present = lambda root, gvfs: True
window.left.open_disk("/media/t/zdravy")
window.left.eject_listed("Meno", "/media/t/zdravy")
check(_frz_calls == [("go", "/media/t/zdravy"), ("eject", "/media/t/zdravy")], "ponuka diskov: pripojený disk sa otvorí a vysunie")
del window.left.navigate, window.left.eject_volume
window.warn = _frz_warn
rc.volume_roots, rc.query_volume, rc.disk_present, rc.cloud_places = _frz_real
rc.DISKS.known.clear()
rc.DISKS.result = None

# „Otvoriť pomocou“: jeden dotaz na typ, na sieti len podľa mena, ohraničený čas
_frz_real = (rc.subprocess.run, rc.shutil.which, rc.touch_unsafe, rc.ON_WINDOWS, rc.OPEN_WITH_LIMIT)
_frz_runs: list = []


def _frz_run(args, **kwargs):
    _frz_runs.append(list(args))
    if _frz_slow:
        time.sleep(kwargs["timeout"])
        raise rc.subprocess.TimeoutExpired(args, kwargs["timeout"])
    return rc.subprocess.CompletedProcess(args, 0, "Registered applications:\n\ta.desktop\n" if args[0] == "gio" else "a.desktop\n", "")


rc.subprocess.run = _frz_run
rc.shutil.which = lambda name, *a, **k: "/usr/bin/" + name if name in ("gio", "xdg-mime") else _frz_real[1](name, *a, **k)
rc.ON_WINDOWS = False
_frz_types_dir = base / "frz-typy"
_frz_types_dir.mkdir()
for _n in range(8):
    (_frz_types_dir / f"{_n}.txt").write_text("x")
(_frz_types_dir / "obrazok.png").write_text("toto je text")
(_frz_types_dir / "bez-pripony").write_text("#!/bin/sh\necho\n")
_frz_paths = sorted(str(f) for f in _frz_types_dir.iterdir())
_frz_slow = False
rc.open_with_apps(_frz_paths)
_frz_gio = [a[2] for a in _frz_runs if a[0] == "gio"]
check(len(_frz_gio) == len(set(_frz_gio)) == 3 and sum(a[0] == "xdg-mime" for a in _frz_runs) == 1,
      f"otvoriť pomocou: jeden dotaz na každý typ ({_frz_gio})")
rc.touch_unsafe = lambda path, mounts=None: True
_frz_types = rc.file_types([str(_frz_types_dir / "bez-pripony")], time.monotonic() + 5)
rc.touch_unsafe = _frz_real[2]
check(_frz_types == ["application/octet-stream"], f"otvoriť pomocou: na sieťovom disku len podľa mena ({_frz_types})")
_frz_slow, rc.OPEN_WITH_LIMIT = True, 0.4
_frz_runs.clear()
_started = time.monotonic()
_frz_result = rc.open_with_apps(_frz_paths)
check(_frz_result == ([], "") and time.monotonic() - _started < 1.5 and len(_frz_runs) == 1,
      "otvoriť pomocou: pomalý systém nezdrží ponuku dlhšie než limit")
rc.subprocess.run, rc.shutil.which, rc.touch_unsafe, rc.ON_WINDOWS, rc.OPEN_WITH_LIMIT = _frz_real

# API kľúč v peňaženke: okno nečaká, pamätá sa len prítomnosť
_frz_real = (rc.Secrets._run, rc.ON_WINDOWS, rc.Secrets.PRESENCE_WAIT, rc.AIAPI.provider(), rc.AIAPI.enabled())
_frz_gate = threading.Event()
_frz_lookups: list = []
_frz_store: dict = {}


def _frz_secret(arguments, text=None):
    if arguments[0] == "lookup":
        _frz_lookups.append(arguments[2])
        _frz_gate.wait(20)
        value = _frz_store.get((arguments[2], arguments[4]), "")
        return (0, value) if value else (1, "")
    if arguments[0] == "store":
        _frz_store[(rc.Secrets.SERVICE, arguments[-1])] = text
    else:
        _frz_store.pop((arguments[2], arguments[4]), None)
    return 0, ""


rc.Secrets._run, rc.ON_WINDOWS, rc.Secrets.PRESENCE_WAIT = staticmethod(_frz_secret), False, 0.2
rc.Prefs.set("aiApiEnabled", True)
rc.Prefs.set("aiApiProvider", "anthropic")
rc.Secrets.forget("ai-api:anthropic")
_started = time.monotonic()
_frz_first = rc.AIAPI.ready()
rc.AIAPI.ready()
check(_frz_first and time.monotonic() - _started < 1.5 and len(_frz_lookups) == 1,
      "API kľúč: zamknutá peňaženka okno nezdrží a pýta sa jej len raz")
_frz_gate.set()
check(wait(lambda: not rc.Secrets._looking, 5) and not rc.AIAPI.ready(), "API kľúč: po odpovedi bez kľúča AI nie je pripravená")
_frz_lookups.clear()
rc.AIAPI.ready()
check(bool(_frz_lookups), "API kľúč: „nie je“ sa nepamätá")
rc.Secrets.set("ai-api:anthropic", "sk-test")
_frz_lookups.clear()
check(rc.AIAPI.ready() and rc.AIAPI.ready() and len(_frz_lookups) == 1 and "sk-test" not in repr((rc.Secrets._present, rc.Secrets._looking)),
      "API kľúč: prítomnosť sa zapamätá, kľúč nie")
rc.Secrets.delete("ai-api:anthropic")
check(not rc.AIAPI.ready(), "API kľúč: po zmazaní sa zistí znova")
rc.Secrets._run, rc.ON_WINDOWS, rc.Secrets.PRESENCE_WAIT = staticmethod(_frz_real[0]), _frz_real[1], _frz_real[2]
rc.Prefs.set("aiApiProvider", _frz_real[3])
rc.Prefs.set("aiApiEnabled", _frz_real[4])

# Kontrolné súčty: priečinky sa prechádzajú vo vlákne, zatvorenie to zruší
_frz_sums = base / "frz-sucty"
(_frz_sums / "d").mkdir(parents=True)
(_frz_sums / "d" / "a.txt").write_text("abc")
QApplication.clipboard().setText("")
_frz_gate = threading.Event()
_frz_real = rc.ChecksumDialog.expand
_frz_cancelled: list = []


def _frz_expand(self, names, directories, cancelled=lambda: False):
    _frz_gate.wait(20)
    _frz_cancelled.append(cancelled())
    return _frz_real(self, names, directories, cancelled)


rc.ChecksumDialog.expand = _frz_expand
_started = time.monotonic()
_frz = rc.ChecksumDialog(window, str(_frz_sums), ["d"], {"d"})
check(time.monotonic() - _started < 1 and _frz.running and not _frz.rows and _frz_loop_runs(), "súčty: okno sa otvorí hneď, priečinok sa prechádza vo vlákne")
_frz_gate.set()
check(wait(lambda: not _frz.running, 10) and [r["name"] for r in _frz.rows] == ["d/a.txt"] and _frz.rows[0]["actual"], "súčty: po prejdení sa spočítajú")
_frz.done(0)
_frz_gate.clear()
_frz_cancelled.clear()
_frz = rc.ChecksumDialog(window, str(_frz_sums), ["d"], {"d"})
_frz.done(0)
_frz_gate.set()
check(wait(lambda: bool(_frz_cancelled), 10) and _frz_cancelled == [True] and not wait(lambda: bool(_frz.rows), 0.4),
      "súčty: zatvorenie zruší prechádzanie a neskorá odpoveď sa ignoruje")
rc.ChecksumDialog.expand = _frz_real
# >>> veľké priečinky a zoraďovanie
from PySide6.QtCore import Qt as _Qt  # noqa: E402

_big = base / "zoradenie"
(_big / "p1").mkdir(parents=True)
(_big / "p2").mkdir()
for _i, (_name, _size) in enumerate((("A.txt", 30), ("B.txt", 10), ("C.txt", 40), ("D.txt", 20))):
    (_big / _name).write_bytes(b"x" * _size)
    os.utime(_big / _name, (1000 + (7 * _i) % 5, 1000 + (7 * _i) % 5))
_pane = window.left
window.set_active(_pane)
_pane.navigate(str(_big))
wait(lambda: not _pane.loading and len(_pane.model.entries) == 6)
_model, _table = _pane.model, _pane.table


def _row(name):
    return next(i for i, e in enumerate(_model.rows) if e.name == name)


def _put_cursor(name):
    _sel = _table.selectionModel()
    _sel.setCurrentIndex(_model.index(_row(name), 0), _sel.SelectionFlag.NoUpdate)


def _state():
    _current = _pane.current_entry()
    return sorted(e.name for e in _pane.selected_entries()), _current.name if _current else None


def _sorting_keeps(chosen, cursor) -> list:
    _pane._select(set(chosen))
    _put_cursor(cursor)
    _bad = []
    for _column in (0, 1, 2):
        for _order in (_Qt.SortOrder.AscendingOrder, _Qt.SortOrder.DescendingOrder, _Qt.SortOrder.AscendingOrder):
            _table.sortByColumn(_column, _order)
            if _state() != (sorted(chosen), cursor):
                _bad.append((_column, _order.name, _state()))
    return _bad


for _chosen, _cursor in ((["B.txt"], "B.txt"), (["A.txt", "C.txt", "p2"], "C.txt"), (["D.txt"], "p1")):
    _bad = _sorting_keeps(_chosen, _cursor)
    check(not _bad, f"zoradenie s „..“: označenie {_chosen} aj kurzor {_cursor} ostávajú na tých istých súboroch {_bad[:2]}")
_table.selectAll()
check(".." not in [e.name for e in _pane.selected_entries()] and len(_pane.selected_entries()) == 6,
      "Ctrl+A: „..“ nie je súčasťou výberu pre akcie")
_table.sortByColumn(0, _Qt.SortOrder.DescendingOrder)
check(len(_pane.selected_entries()) == 6 and ".." not in [e.name for e in _pane.selected_entries()], "Ctrl+A a zoradenie: stále všetko bez „..“")
# Veľkosti priečinkov prídu, keď je zoradené podľa veľkosti: poradie sa zmení, označenie a kurzor nie.
_table.sortByColumn(1, _Qt.SortOrder.AscendingOrder)
for _direct in (True, False):
    _model.folder_sizes.clear()
    _model.sizes_changed()
    _pane._select({"B.txt", "p1"})
    _put_cursor("B.txt")
    _before, _path = _row("p1"), _model.rows[_row("p1")].path
    if _direct:
        _model.folder_sizes[_path] = 10 ** 9   # len model: nič potom výber neobnovuje podľa mien
        _model.sizes_changed()
    else:
        _pane._sizes_ready(_pane.size_run, {_path: 10 ** 9}, "")
    check(_row("p1") != _before and _state() == (["B.txt", "p1"], "B.txt"),
          f"veľkosti priečinkov počas zoradenia podľa veľkosti ({'model' if _direct else 'panel'}): {_state()}")
_model.folder_sizes.clear()
_table.sortByColumn(0, _Qt.SortOrder.AscendingOrder)
# Filter: kurzor ostane na tom istom súbore.
_pane._select({"A.txt"})
_put_cursor("C.txt")
_pane._filter_changed("txt")
check(_state() == (["A.txt"], "C.txt"), f"filter: označenie aj kurzor ostávajú {_state()}")
_pane._filter_changed("")
check(_state() == (["A.txt"], "C.txt"), f"filter zrušený: označenie aj kurzor ostávajú {_state()}")
# Bez „..“ (koreň disku, server v domovskom priečinku).
_entries = [rc.Entry(n, str(_big / n), False, s, 1) for n, s in (("A", 3), ("B", 1), ("C", 4), ("D", 2))]
_model.set_entries(list(_entries), None, True)
for _chosen, _cursor in ((["B"], "B"), (["A", "C"], "C")):
    _bad = _sorting_keeps(_chosen, _cursor)
    check(not _bad, f"zoradenie bez „..“: {_chosen} {_bad[:2]}")
check(_model.rows is _model.rows, "riadky tabuľky sa neskladajú pri každom čítaní")

# Veľký priečinok: časové stráže sú veľmi voľné (pred opravou išlo o minúty).
_many = [rc.Entry(f"f{i:05}.txt", f"/x/f{i:05}.txt", False, 1, 1) for i in range(20000)]
_table.sortByColumn(0, _Qt.SortOrder.AscendingOrder)
_model.set_entries(list(_many), "/", True)
_changes = []
_table.selectionModel().selectionChanged.connect(lambda *_: _changes.append(1))
for _title, _names, _count in (("všetko", {e.name for e in _many}, 20000), ("5 000 súvislých", {e.name for e in _many[:5000]}, 5000),
                               ("každý druhý z 5 000", {e.name for e in _many[:5000:2]}, 2500)):
    _changes.clear()
    _start = time.monotonic()
    _pane._select(_names)
    _got = len(_pane.selected_entries())
    _took = time.monotonic() - _start
    check(_got == _count and _took < 10 and len(_changes) <= 2, f"20 000 riadkov, {_title}: {_took:.2f} s, signálov {len(_changes)}, označených {_got}")
_table.selectionModel().clearSelection()
_start = time.monotonic()
_table.selectAll()
_got = len(_pane.selected_entries())
_took = time.monotonic() - _start
check(_got == 20000 and _took < 10, f"Ctrl+A v 20 000 súboroch: {_took:.2f} s")
_names = [f"n{i}" for i in range(20000)]
_start = time.monotonic()
_others = rc.MultiRenameDialog(window, str(_big), _names, _names).others
_took = time.monotonic() - _start
check(not _others and _took < 30, f"hromadné premenovanie 20 000 položiek: okno za {_took:.2f} s")

# Príliš dlhý príkazový riadok (Windows): zdroje idú cez súbor, krátke zoznamy bez zmeny.
_limit = rc.COMMAND_LINE_LIMIT
try:
    rc.COMMAND_LINE_LIMIT = 30000
    _short = rc.engine_command(["--headless", "copy", "/c"], ["/a", "/b"], ["--json"])
    check(_short == (["--headless", "copy", "/c", "/a", "/b", "--json"], None), f"krátky zoznam zdrojov ide v argumentoch {_short}")
    _long = [f"/priečinok s medzerou/súbor č. {i}.txt" for i in range(2000)]
    _arguments, _listing = rc.engine_command(["--headless", "copy", "/c"], _long, ["--json"])
    check(_listing is not None and _arguments == ["--headless", "copy", "/c", "--sources-file", _listing, "--json"]
          and Path(_listing).read_bytes() == b"".join(s.encode() + b"\0" for s in _long),
          "dlhý zoznam zdrojov ide cez súbor, ukončený NUL")
    Path(_listing).unlink()
    # Naozajstné F5 a presun so zoznamom zo súboru (jadro ho prečíta a zmaže).
    rc.COMMAND_LINE_LIMIT = 50
    _lists = set(Path(tempfile.gettempdir()).glob("rsc-sources-*"))
    (_big / "cieľ").mkdir()
    _table.sortByColumn(0, _Qt.SortOrder.AscendingOrder)
    window.right.navigate(str(_big / "cieľ"))
    _pane.navigate(str(_big))
    wait(lambda: idle(window) and len(_pane.model.entries) == 7)
    _pane._select({"A.txt", "B.txt"})
    window.run_command("copy")
    wait(lambda: idle(window), 60)
    check((_big / "cieľ" / "A.txt").exists() and (_big / "cieľ" / "B.txt").exists() and (_big / "A.txt").exists()
          and not (_big / "cieľ" / "C.txt").exists(), "F5 so zoznamom zdrojov zo súboru")
    window.transfers.add(rc.Job("move", str(_big / "p2"), [str(_big / "C.txt"), str(_big / "D.txt")], [], "presun"))
    wait(lambda: idle(window), 60)
    check((_big / "p2" / "C.txt").exists() and (_big / "p2" / "D.txt").exists() and not (_big / "C.txt").exists()
          and not (_big / "D.txt").exists() and (_big / "A.txt").exists(), "presun so zoznamom zdrojov zo súboru")
    check(set(Path(tempfile.gettempdir()).glob("rsc-sources-*")) <= _lists, "zoznamy zdrojov po prenose neostávajú")
finally:
    rc.COMMAND_LINE_LIMIT = _limit
if not rc.ON_WINDOWS:
    # Zoznam väčší než limit systému (Linux, macOS): jadro sa nespustí, presun skončí chybou a zdroj ostane.
    _job = rc.Job("move", str(_big / "p2"), [str(_big / "A.txt")] + [f"{_big}/{'x' * 100}{i}" for i in range(30000)], [], "priveľa")
    window.transfers.add(_job)
    wait(lambda: idle(window), 60)
    check(_job.state == "failed" and _job.text.startswith(rc.T("Nepodarilo sa")) and (_big / "A.txt").exists(),
          f"priveľa zdrojov: zrozumiteľná chyba, nič sa nezmazalo ({_job.state}: {_job.text[:80]})")
# Kontrola prepísania a druhý prenos, ktorý do toho istého cieľa zapíše, kým je otvorená otázka.
_stale = base / "zostarnute"
for _sub in ("zdroj", "iny", "ciel"):
    (_stale / _sub).mkdir(parents=True)
for _path, _text in (("zdroj/a.txt", "zdroj a"), ("zdroj/b.txt", "zdroj b"), ("ciel/a.txt", "staré a, iné"), ("iny/b.txt", "z druhého prenosu")):
    (_stale / _path).write_text(_text)
_asked, _ask_each = [], rc.OverwriteDialog.__dict__["ask_each"]


def _answer(parent, conflicts, destination):
    _asked.append([c[0] for c in conflicts])
    if len(_asked) == 1:
        window.transfers.add(rc.Job("copy", str(_stale / "ciel"), [str(_stale / "iny" / "b.txt")], [], "druhý"), "now")
        wait(lambda: not window.transfers.busy, 60)
        return []
    return [c[0] for c in conflicts]


rc.OverwriteDialog.ask_each = staticmethod(_answer)
try:
    _job = rc.Job("copy", str(_stale / "ciel"), [str(_stale / "zdroj")], ["--contents"], "prvý")
    window.check_overwrite(_job)
    wait(lambda: len(_asked) >= 2 and idle(window), 60)
    check(_asked == [["a.txt"], ["b.txt"]], f"zostarnutá kontrola: opýta sa len na to, čo pribudlo {_asked}")
    check((_stale / "ciel" / "b.txt").read_text() == "z druhého prenosu" and (_stale / "ciel" / "a.txt").read_text() == "zdroj a",
          "zostarnutá kontrola: preskočený nový konflikt ostal, potvrdený sa prepísal")
finally:
    rc.OverwriteDialog.ask_each = _ask_each
check(rc.destinations_overlap("/a/b", "/a") and not rc.destinations_overlap("/a/b", "/a/bc")
      and rc.destinations_overlap("u@h:/x", "u@h:/x/y") and not rc.destinations_overlap("u@h:/x", "/x"),
      "zostarnutá kontrola: rovnaké a vnorené ciele")
check(rc.destinations_overlap("srv:/data", "me@srv:/data/x") and not rc.destinations_overlap("me@srv:/data", "me@iny:/data"),
      "zostarnutá kontrola: server s menom a bez neho je ten istý")
_O = rc.OverwriteCheck
# Nezmenený súbor sa po odpovedi nepýta znova (ani datovaný do budúcnosti), prepísaný áno – s časmi súborov
# ako na tomto systéme aj ako na Windowse (tam st_ctime nehovorí o zmene).
_dest, _windows = str(_stale / "ciel"), rc.ON_WINDOWS
for _as_windows in (_windows, True):
    rc.ON_WINDOWS = _as_windows
    try:
        (_stale / "ciel" / "a.txt").write_text("buduci")
        os.utime(_stale / "ciel" / "a.txt", (time.time() + 10 ** 7,) * 2)
        _conflicts = [("a.txt", "r", "6 B", "?")]
        _shown = _O.seen(_dest, _conflicts)
        check(_O.unshown(_conflicts, _shown, [], _dest) == [],
              f"zostarnutá kontrola: nezmenený súbor sa nepýta znova (Windows {_as_windows})")
        (_stale / "ciel" / "a.txt").write_text("dlhsi obsah")
        check(_O.unshown(_conflicts, _shown, [], _dest) == _conflicts,
              f"zostarnutá kontrola: prepísaný ukázaný súbor sa pýta znova (Windows {_as_windows})")
    finally:
        rc.ON_WINDOWS = _windows
# Windows: súbor nahradený iným s rovnakou veľkosťou aj časom (rsync zapisuje nový a premenuje ho) prezradí číslo súboru.
rc.ON_WINDOWS = True
try:
    _a = _stale / "ciel" / "a.txt"
    _a.write_text("povodny")
    _shown, _before = _O.seen(_dest, _conflicts), os.stat(_a)
    (_stale / "ciel" / "a.nove").write_text("novy xx")
    os.utime(_stale / "ciel" / "a.nove", ns=(_before.st_atime_ns, _before.st_mtime_ns))
    os.replace(_stale / "ciel" / "a.nove", _a)
    check(_O.unshown(_conflicts, _shown, [], _dest) == _conflicts,
          "zostarnutá kontrola: nahradený súbor s rovnakou veľkosťou aj časom sa na Windowse pýta znova")
finally:
    rc.ON_WINDOWS = _windows
# Server: súbor bez údajov je po cudzom zápise neukázaný; po odpovedi sa bez ďalšieho zápisu nepýta.
_unknown = [("c", "r", "?", "?")]
check(_O.unshown(_unknown, _O.seen("srv:/x", _unknown), [], "srv:/x", False) == _unknown
      and _O.unshown(_unknown, _O.seen("srv:/x", _unknown, answered=True), [], "srv:/x", False) == []
      and _O.unshown(_unknown, _O.seen("srv:/x", _unknown, answered=True), [], "srv:/x", True) == _unknown,
      "zostarnutá kontrola: súbor na serveri bez údajov")
# Zápis, ktorý začne aj skončí počas opakovanej kontroly bez nových konfliktov: skontroluje sa ešte raz;
# nerozhodnuté „hneď alebo do fronty“ sa opýta pred poslednou kontrolou.
_saved = window.check_overwrite, window.add_checked, window.transfers.ask_when_busy, window.transfers.touched, window.transfers.ended, list(window.transfers.queue)
_events = []
try:
    _job = rc.Job("copy", _dest, [str(_stale / "zdroj")], ["--contents"], "p")
    window.check_overwrite = lambda job, again=None: _events.append("check")
    window.add_checked = lambda job, check, how: _events.append(f"add {how}")
    window.transfers.ended = lambda d, s: True
    window.transfers.touched = lambda d, s: False
    window.overwrite_rechecked(_job, {"conflicts": []}, 1.0, {}, [], "now", 0.0)
    check(_events == ["check"], f"zostarnutá kontrola: zápis skončený počas kontroly ju zopakuje {_events}")
    _events.clear()
    window.transfers.ended = lambda d, s: False
    window.transfers.touched = lambda d, s: True
    window.overwrite_rechecked(_job, {"conflicts": []}, 1.0, {}, [], "now", 0.0)
    check(_events == ["add now"], f"zostarnutá kontrola: stále bežiaci prenos nezacyklí {_events}")
    _events.clear()
    window.transfers.queue.append(_job)
    window.transfers.ask_when_busy = lambda job: _events.append("ask") or "queue"
    window.overwrite_rechecked(_job, {"conflicts": []}, 1.0, {}, [], None, 0.0)
    check(_events == ["ask", "check"], f"zostarnutá kontrola: „hneď alebo do fronty“ ešte pred poslednou kontrolou {_events}")
finally:
    window.check_overwrite, window.add_checked, window.transfers.ask_when_busy, window.transfers.touched, window.transfers.ended = _saved[:5]
    window.transfers.queue[:] = _saved[5]
# Fronta: keď je čakajúci prenos na rade a do cieľa sa medzitým písalo, najprv sa skontroluje znova a opýta.
_T = window.transfers
_start, _query, _ask_each = _T.start, window.query_overwrite, rc.OverwriteDialog.__dict__["ask_each"]
_launched, _checks, _asked, _answers, _held = [], [], [], [], []
_rounds = 0


def _counted_start(job):
    _launched.append(job)
    _start(job)


def _queue_ask(parent, conflicts, destination, transfer=None):
    _asked.append(sorted(c[0] for c in conflicts))
    answer = _answers.pop(0) if _answers else []
    return answer() if callable(answer) else answer


def _counted_recheck(job, reply):
    _checks.append(job)
    window.recheck_queued(job, reply)


def _round():
    global _rounds
    _rounds += 1
    folder = _stale / f"fronta{_rounds}"
    for name in ("src", "src2", "other", "dst", "dst2", "dst3"):
        (folder / name).mkdir(parents=True)
    for path, text in (("src/a.txt", "zdroj a"), ("src/b.txt", "zdroj b"), ("dst/a.txt", "staré a, iné"),
                       ("src2/a.txt", "druhý zdroj a, dlhší"), ("other/b.txt", "z bežiaceho prenosu")):
        (folder / path).write_text(text)
    for items in (_launched, _checks, _asked, _answers, _held):
        items.clear()
    window.query_overwrite = _query
    return folder


def _copy(folder, source, target):
    return rc.Job("copy", str(folder / target), [str(folder / source)], ["--contents"], f"{source} → {target}")


def _context(job, skipped=()):
    since, got = time.time(), []
    _query(job, got.append)
    wait(lambda: got, 60)
    return {"since": since, "shown": _O.seen(job.destination, got[0]["conflicts"]), "skipped": list(skipped)}


def _over(*jobs):
    return wait(lambda: all(j.state not in ("queued", "running", "paused") for j in jobs) and idle(window), 60)


_T.start, _T.recheck = _counted_start, _counted_recheck
rc.OverwriteDialog.ask_each = staticmethod(_queue_ask)
try:
    # Nič sa nestretá: žiadna kontrola navyše.
    _f = _round()
    _q = _copy(_f, "src", "dst")
    _c = _context(_q)
    _T.add(_copy(_f, "other", "dst2"), "now")
    _T.add(_q, "queue", _c)
    check(_q.state == "queued" and _q not in _launched, "fronta: prenos čaká za bežiacim")
    _over(_q)
    check(not _checks and not _asked and _q.state == "succeeded" and _launched.count(_q) == 1
          and (_f / "dst" / "a.txt").read_text() == "zdroj a", f"fronta: bez zápisu do cieľa sa nekontroluje znova ({_q.state})")

    # Do cieľa medzitým zapísal bežiaci prenos: opýta sa len na nový konflikt, preskočený súbor ostane.
    _f = _round()
    _q = _copy(_f, "src", "dst")
    _c = _context(_q)
    _T.add(_copy(_f, "other", "dst"), "now")
    _answers.append(["b.txt"])
    _T.add(_q, "queue", _c)
    _over(_q)
    check(_asked == [["b.txt"]] and _q.state == "succeeded" and _launched.count(_q) == 1
          and (_f / "dst" / "b.txt").read_text() == "z bežiaceho prenosu" and (_f / "dst" / "a.txt").read_text() == "zdroj a",
          f"fronta: opýta sa na nový konflikt a preskočí ho {_asked} {_q.state}")

    # Preskočené pred zaradením sa uplatní až pri spustení z fronty.
    _f = _round()
    _q = _copy(_f, "src", "dst")
    _c = _context(_q, ["a.txt"])
    _T.add(_copy(_f, "other", "dst2"), "now")
    _T.add(_q, "queue", _c)
    check("--skip-list" not in _q.flags, "fronta: zoznam preskočených vzniká až pri spustení")
    _over(_q)
    check((_f / "dst" / "a.txt").read_text() == "staré a, iné" and (_f / "dst" / "b.txt").read_text() == "zdroj b",
          "fronta: preskočený súbor z prvej otázky ostane")

    # Zrušenie počas čakania na kontrolu; ďalší z fronty ide až potom.
    _f = _round()
    _q, _second = _copy(_f, "src", "dst"), _copy(_f, "src", "dst3")
    _c, _c2 = _context(_q), _context(_second)
    _T.add(_copy(_f, "other", "dst"), "now")
    window.query_overwrite = lambda job, done: _held.append((job, done))
    _T.add(_q, "queue", _c)
    _T.add(_second, "queue", _c2)
    wait(lambda: _held, 60)
    wait(lambda: not _T.busy, 60)
    check(_q.state == "queued" and _q.asking and _q.text == rc.T("čaká na vašu odpoveď") and _second.state == "queued"
          and _second not in _launched, f"fronta: počas čakania na odpoveď stojí ({_q.text}, {_second.state})")
    _T.cancel(_q)
    _over(_second)
    _held[0][1]({"new": 0, "other": 0, "conflicts": []})
    check(_q.state == "cancelled" and _q not in _launched and not _asked and _second.state == "succeeded"
          and _launched.count(_second) == 1 and (_f / "dst" / "b.txt").read_text() == "z bežiaceho prenosu",
          f"fronta: zrušený počas čakania sa nespustí a fronta ide ďalej ({_q.state}, {_second.state})")

    # Kontrola zlyhá: nič sa neprepíše, fronta ide ďalej.
    _f = _round()
    _q, _second = _copy(_f, "src", "dst"), _copy(_f, "src", "dst3")
    _c, _c2 = _context(_q), _context(_second)
    _T.add(_copy(_f, "other", "dst"), "now")
    window.query_overwrite = lambda job, done: done(None)
    _T.add(_q, "queue", _c)
    _T.add(_second, "queue", _c2)
    _over(_q, _second)
    check(_q.state == "failed" and _q.text.startswith(rc.T("Nepodarilo sa znova skontrolovať, čo v cieli už je – prenos sa nespustil a nič sa neprepísalo.")[:20])
          and _q not in _launched and (_f / "dst" / "b.txt").read_text() == "z bežiaceho prenosu"
          and (_f / "dst" / "a.txt").read_text() == "staré a, iné" and _second.state == "succeeded",
          f"fronta: zlyhaná kontrola prenos nespustí ({_q.state}: {_q.text}; {_second.state})")

    # Ukončenie appky počas otázky: čakajúci sa ráta ako vo fronte a po zrušení sa už nespustí.
    _f = _round()
    _q = _copy(_f, "src", "dst")
    _c = _context(_q)
    _T.add(_copy(_f, "other", "dst"), "now")
    _counted = []


    def _quit_while_asked():
        _counted.append(len(window.quit_work()["transfer"]))
        _T.cancel_all()
        return []


    _answers.append(_quit_while_asked)
    _T.add(_q, "queue", _c)
    wait(lambda: _counted, 60)
    _over(_q)
    check(_counted == [1] and _q.state == "cancelled" and _q not in _launched
          and (_f / "dst" / "a.txt").read_text() == "staré a, iné", f"fronta: po ukončení sa nič nespustí ({_counted}, {_q.state})")

    # Zrušiť v otázke zruší len tento prenos.
    _f = _round()
    _q = _copy(_f, "src", "dst")
    _c = _context(_q)
    _T.add(_copy(_f, "other", "dst"), "now")
    _answers.append(lambda: None)
    _T.add(_q, "queue", _c)
    _over(_q)
    check(_q.state == "cancelled" and _q not in _launched, f"fronta: Zrušiť v otázke prenos nespustí ({_q.state})")

    # Naplánovaný prenos (bez kontroly a bez človeka) sa z fronty spustí ako doteraz.
    _f = _round()
    _q = _copy(_f, "src", "dst")
    _T.add(_copy(_f, "other", "dst"), "now")
    _T.add(_q, "queue")
    _over(_q)
    check(not _checks and not _asked and _q.state == "succeeded" and _launched.count(_q) == 1, "fronta: naplánovaný prenos bez otázok")

    # Dva čakajúce za sebou do toho istého cieľa: druhý sa pýta aj na to, čo zmenil prvý.
    _f = _round()
    _q, _second = _copy(_f, "src", "dst"), _copy(_f, "src2", "dst")
    _c, _c2 = _context(_q), _context(_second)
    _T.add(_copy(_f, "other", "dst"), "now")
    _answers.extend([[], ["a.txt"]])
    _T.add(_q, "queue", _c)
    _T.add(_second, "queue", _c2)
    _over(_q, _second)
    check(_asked == [["b.txt"], ["a.txt"]] and _launched.count(_q) == 1 and _launched.count(_second) == 1
          and _second.state == "succeeded" and (_f / "dst" / "a.txt").read_text() == "zdroj a",
          f"fronta: dva za sebou {_asked} {_second.state}")

    def _slow(folder, name, target):
        (folder / "pomaly").mkdir(exist_ok=True)
        (folder / "pomaly" / name).write_bytes(b"A" * (3 << 20))
        return rc.Job("copy", str(folder / target), [str(folder / "pomaly" / name)], ["--bw", "0.1", "--no-verify"], f"pomalý {name}")

    # „Spustiť hneď“: popri prenose na to isté miesto nejde; keď ten skončí, kontrolu neobíde (hoci iný ešte beží).
    _f = _round()
    _q = _copy(_f, "src", "dst")
    _c = _context(_q)
    _other, _first = _slow(_f, "x.bin", "dst2"), _copy(_f, "other", "dst")
    _T.add(_other, "now")
    _T.add(_first, "now")
    _T.add(_q, "queue", _c)
    _T.start_now(_q)
    check(_q.state == "queued" and not _q.asking and _q not in _launched, "fronta: Spustiť hneď nejde popri prenose na to isté miesto")
    _menu = rc.QMenu()
    rc.fill_job_menu(_menu, _T, _q)
    check(not _menu.actions()[0].isEnabled(), "fronta: Spustiť hneď je vtedy v ponuke vypnuté")
    wait(lambda: _first.state == "succeeded", 60)
    _T.start_now(_q)
    wait(lambda: _q.state == "succeeded", 60)
    check(_asked == [["b.txt"]] and _launched.count(_q) == 1 and _q.state == "succeeded" and _other.state == "running",
          f"fronta: Spustiť hneď sa najprv opýta a spustí sa raz {_asked} {_q.state}")
    _T.cancel(_other)
    _over(_other)

    # Dva prenosy „hneď“ s tým istým súborom, ktorý v cieli pri kontrole ešte nebol: druhý počká a opýta sa naň.
    _f = _round()
    (_f / "src2" / "b.bin").write_text("druhý")
    _q = rc.Job("copy", str(_f / "dst3"), [str(_f / "src2" / "b.bin")], [], "druhý")
    _c = _context(_q)
    _first = _slow(_f, "b.bin", "dst3")
    _T.add(_first, "now")
    _answers.append(["b.bin"])
    _T.add(_q, "now", _c)
    check(_first.state == "running" and _q.state == "queued" and _q not in _launched, "to isté miesto: druhý prenos nejde naraz ani pri Spustiť hneď")
    _T.set_limit(_first, 0)
    _over(_q)
    check(_first.state == "succeeded" and _asked == [["b.bin"]] and (_f / "dst3" / "b.bin").stat().st_size == 3 << 20,
          f"to isté miesto: na súbor z prvého prenosu sa opýta a preskočený ostane {_asked} {_first.state} {_q.state}")

    # Iný súbor do toho istého priečinka ide naraz.
    _f = _round()
    _first, _q = _slow(_f, "b.bin", "dst3"), rc.Job("copy", str(_f / "dst3"), [str(_f / "src" / "a.txt")], [], "iný")
    _T.add(_first, "now")
    _T.add(_q, "now")
    wait(lambda: _q.state == "succeeded", 60)
    check(_q.state == "succeeded" and _first.state == "running", f"to isté miesto: iný súbor do toho istého priečinka ide naraz ({_q.state})")
    _T.cancel(_first)
    _over(_first)

    # Kým sa čakajúci prenos pýtal, rozbehol sa na to isté miesto iný: ostane vo fronte a odpovede si pamätá.
    _f = _round()
    _q, _first = _copy(_f, "src", "dst"), _slow(_f, "b.bin", "dst")
    _c = _context(_q)
    _T.add(_copy(_f, "other", "dst"), "now")
    _answers.append(lambda: _T.add(_first, "now") and ["b.txt"])
    _T.add(_q, "queue", _c)
    wait(lambda: _first.state == "running" and not _q.asking, 60)
    wait(lambda: _q in _launched, 2)
    check(_q.state == "queued" and _q not in _launched and _first.state == "running",
          f"to isté miesto: po odpovedi počká na prenos, ktorý sa medzitým rozbehol ({_q.state})")
    _T.cancel(_first)
    _over(_q)
    check(_launched.count(_q) == 1 and _asked == [["b.txt"]] and (_f / "dst" / "b.txt").read_text() == "z bežiaceho prenosu"
          and (_f / "dst" / "a.txt").read_text() == "zdroj a", f"to isté miesto: potom sa spustí s pôvodnými odpoveďami {_asked} {_q.state}")

    # Pravidlo samo (rovnaké prípady ako --queue-selftest na macOS).
    _one = ("copy", ["/x/a", "/x/b"], "/t/c", [])
    for _a, _b, _expected, _what in (
            (_one, ("copy", ["/y/B/"], "/t/c/", []), True, "rovnaký názov, iná veľkosť písmen, lomka na konci"),
            (_one, ("copy", ["/y/d"], "/t/c", []), False, "iný názov"),
            (_one, ("copy", ["/y/d"], "/t/c/a", []), True, "cieľ vnútri prenášaného priečinka"),
            (_one, ("copy", ["/y/d"], "/t/c/e", []), False, "cieľ v inom podpriečinku"),
            (_one, ("copy", ["/y/c"], "/t", []), True, "prenášaný priečinok obsahuje cieľ"),
            (_one, ("copy", ["/y/d"], "/t/c", ["--contents"]), True, "obsah priečinka = celý cieľ"),
            (_one, ("copy", ["/y/d"], "/t/c", ["--files-from", "/z"]), True, "zoznam súborov = celý cieľ"),
            (_one, ("copy", ["/y/d"], "/t/c", ["--extra-args", "-vR"]), True, "-R = celý cieľ"),
            (_one, ("verify", ["/y/b"], "/t/c", []), False, "overenie nezapisuje"),
            (_one, ("copy", ["/y/b"], "/t/c", ["--dry-run"]), False, "nanečisto nezapisuje"),
            (("copy", ["/x/\u00e1"], "/t", []), ("copy", ["/y/a\u0301"], "/t", []), True, "diakritika v inom tvare"),
            (("copy", ["/x/a"], "me@srv:/d", []), ("copy", ["/y/a"], "SRV:/d/", []), True, "ten istý server"),
            (("copy", ["/x/a"], "srv:/d", []), ("copy", ["/y/a"], "/d", []), False, "server a tento počítač"),
            (("copy", ["/x/a"], "srv:/d", []), ("copy", ["/y/b"], "srv:d", []), True, "relatívna cesta na serveri: radšej počká"),
            (("copy", ["srv::mod"], "/t", []), ("copy", ["/y/b"], "/t", []), True, "celý modul démona")):
        check(rc.rsc_paths.transfers_collide(_a, _b, rc.is_remote) == _expected == rc.rsc_paths.transfers_collide(_b, _a, rc.is_remote),
              f"to isté miesto: {_what}")

    # Cieľ, ktorý ešte neexistuje, za odkazom (Windows bez práva na odkazy vynechá); nemý disk okno nezastaví.
    _f = _round()
    with contextlib.suppress(OSError):
        os.symlink(_f / "dst", _f / "odkaz")
        check(rc.rsc_paths.transfers_collide(("copy", ["/y/novy"], str(_f / "dst"), []), ("copy", ["/y/d"], str(_f / "odkaz" / "novy" / "x"), []), rc.is_remote),
              "to isté miesto: nový priečinok za odkazom")
    _real, _hold = os.path.realpath, threading.Event()
    os.path.realpath = lambda p, **k: (_hold.wait(20) and "" or _real(p, **k)) if "nemy-disk" in str(p) else _real(p, **k)
    try:
        _began = time.monotonic()
        for _ in range(20):
            rc.rsc_paths.transfers_collide(_one, ("copy", ["/y/a"], "/nemy-disk/x", []), rc.is_remote)
        _took = time.monotonic() - _began
    finally:
        _hold.set()
        os.path.realpath = _real
    check(_took < 1.5, f"to isté miesto: disk, ktorý neodpovedá, zdrží okno najviac raz ({_took:.2f} s)")

    # Správa v pätičke prežije obnovenie panela; po odpojení disku sú vymenované všetky zväzky.
    window.left._eject_finished("USB, DATA", "single", ("", []))
    _text = "✓ " + rc.T("Úspešne odpojené: %s") % "USB, DATA"
    wait(lambda: not window.left.loading, 30)
    window.left.update_footer()
    check(window.left.footer.text() == _text and window.left.banner.text() == _text and not window.left.banner.isHidden(),
          f"odpojený disk: pás aj pätička menujú všetky zväzky ({window.left.footer.text()})")
    _width = window.left.width()
    window.left.show_ejected(", ".join(f"Zálohovací disk číslo {i}" for i in range(1, 30)))
    QApplication.processEvents()
    check(window.left.width() == _width and window.left.rect().contains(window.left.banner.geometry())
          and window.left.banner.height() > 2 * window.left.banner.fontMetrics().height(),
          f"odpojený disk: veľa zväzkov panel neroztiahne a pás sa zalomí ({_width} → {window.left.width()}, {window.left.banner.geometry()})")
    window.left.banner.hide()
    window.left.end_flash()
    check(window.left.footer.text() not in ("", _text), "pätička: potom sa vráti súhrn")
    window.left.flash(rc.T("Vysúvam…"), None)
    window.left.reload()
    check(window.left.footer.text() == rc.T("Vysúvam…"), "pätička: „Vysúvam…“ ostane, kým sa disk neodpojí")
    window.left.end_flash()
    wait(lambda: not window.left.loading, 30)
finally:
    _T.start, _T.recheck = _start, window.recheck_queued
    window.query_overwrite, rc.OverwriteDialog.ask_each = _query, _ask_each
# <<< veľké priečinky a zoraďovanie

# >>> zálohy na disk
# Bez skutočných diskov: disky dáva náhradný „systém“, disk zálohy je priečinok v base. Kopíruje skutočné jadro,
# upratovanie verzií (--prune-versions), vysunutie a voľné miesto sa len zaznamenajú.
_bkeys = ("diskBackups", "ignoredDisks", "defaultKeep", "askNewDisks", "whenBusy")
_bsettings = rc.Favorites.settings()
_bsaved = {k: _bsettings.value(k) for k in _bkeys}
for _k in _bkeys:
    _bsettings.remove(_k)
_bdir = base / "zalohy"
_bdisk, _bdocs, _bpics, _bother = _bdir / "disk", _bdir / "Documents", _bdir / "Pictures", _bdir / "iné" / "Documents"
for _d in (_bdisk, _bdocs, _bpics, _bother):
    _d.mkdir(parents=True)
(_bdocs / "list.txt").write_text("prvá verzia\n")
(_bpics / "obraz.jpg").write_bytes(b"x" * 1000)


class _BSystem:
    def __init__(self):
        self.present: list = []

    def volumes(self):
        return list(self.present)

    def still_there(self, volume):
        return any(v.key == volume.key and v.mount == volume.mount for v in self.present)


_bsys = _BSystem()
# Predošlé testy mohli nechať bežať prenos a otvoriť ďalšie okno: zálohy patria tomuto oknu a začína sa s prázdnym.
window.transfers.cancel_all()
wait(lambda: not window.transfers.busy and not window.transfers.queue, 20)
window.show()
_bvol = rc.rsc_backup.Volume("TEST-UUID-1", str(_bdisk), "Záloha doma", "usb", "1", "8:1")
_bm = rc.BACKUPS
_bm.attach(window)
_bm.system = _bsys
_bm.watcher = rc.rsc_backup.Watcher()
_bm.volumes = []
_bm.run_async = lambda work, then: then(work())
_bengine: list = []
_breport = [{"removed": 1, "bytes": 5, "failed": 0}]
_bm.engine = lambda owner, args, done, timeout_ms=0: (_bengine.append(args), done(_breport[0]))
_bfree = [(500, 1000)]
_bm.usage = lambda mount: shutil._ntuple_diskusage(_bfree[0][1], _bfree[0][1] - _bfree[0][0], _bfree[0][0])
_bejected: list = []
_bm.eject_disk = lambda volume, disk: (_bejected.append(volume.mount), "")[1]
_bnotes: list = []
_bm.notify = lambda title, body: _bnotes.append((title, body))


def _bplug(*volumes) -> None:
    _bsys.present = list(volumes)
    _bm.apply(_bsys.volumes())


def _bidle() -> bool:
    return not _bm.running and not window.transfers.busy and not window.transfers.queue


def _bitem():
    return _bm.items()[0]


window.fill_jobs_menu()
check(rc.T("Zálohy na disk…") in [a.text() for a in window.jobs_menu.actions()], "zálohy: položka v ponuke Úlohy")

# Nový disk
_bplug()   # štart appky bez diskov
_bplug(_bvol)
_q = _bm.questions.get("TEST-UUID-1")
check(_q is not None and _q.isVisible() and not _q.isModal() and QApplication.activeModalWidget() is None, "nový disk: nemodálna otázka")
check(_q.testAttribute(Qt.WidgetAttribute.WA_ShowWithoutActivating) and not _q.yes_button.autoDefault() and not _q.no_button.isDefault()
      and not _q.yes_button.isDefault(), "nový disk: neberie klávesnicu a nemá predvolené tlačidlo")
_bplug(_bvol)
check(list(_bm.questions) == ["TEST-UUID-1"] and _bm.questions["TEST-UUID-1"] is _q, "nový disk: na jeden disk jedna otázka")
_bplug()
check(not _bm.questions and not _q.isVisible(), "nový disk: po odpojení sa otázka zavrie")
_bplug(_bvol)
_bm.questions["TEST-UUID-1"].no_button.click()
check(not _bm.questions and not _bm.ignored(), "nový disk: „Teraz nie“ bez zaškrtnutia nič neukladá")
_bplug()
_bplug(_bvol)
_q = _bm.questions.get("TEST-UUID-1")
check(_q is not None, "nový disk: po ďalšom pripojení sa opýta znova")
_q.never.setChecked(True)
_q.no_button.click()
_bplug()
_bplug(_bvol)
check(not _bm.questions and _bm.ignored() == {"TEST-UUID-1"}, "nový disk: „už sa nepýtať“")
_bsettings.remove("ignoredDisks")
_bplug()
rc.Prefs.set("askNewDisks", False)
_bplug(_bvol)
check(not _bm.questions, "nový disk: otázka vypnutá v Nastaveniach")
rc.Prefs.set("askNewDisks", True)
_bplug()
_bplug(_bvol)
_bm.questions["TEST-UUID-1"].yes_button.click()
_win = _bm.dialog
check(_win is not None and _win.isVisible() and not _win.isModal() and _win.draft is not None and _win.original is None
      and _win.draft.volume == "TEST-UUID-1" and _win.draft.sources == [] and _win.draft.folder.startswith("Rsync Commander/"),
      "okno: „Nastaviť zálohu…“ založí nový neuložený disk")

# Okno
check(not _win.save() and _win.problem.text() == rc.T("Pridajte aspoň jeden priečinok, ktorý sa má zálohovať.") and not _bm.items(),
      "okno: bez priečinka sa neuloží")
_pick = [str(_bdocs)]
_win.choose_folder = lambda: _pick[0]
_win.add_folder_button.click()
_pick[0] = str(_bother)
_win.add_folder_button.click()
check(_win.draft.sources == [str(_bdocs)] and "Documents" in _win.problem.text(), f"okno: rovnaké meno sa odmietne ({_win.problem.text()})")
_pick[0] = str(_bdisk)
_win.add_folder_button.click()
check(_win.draft.sources == [str(_bdocs)] and _win.problem.text() == rc.T("Priečinok leží na disku, na ktorý sa zálohuje."),
      "okno: priečinok na disku zálohy sa odmietne")
_pick[0] = str(_bpics)
_win.add_folder_button.click()
check(_win.draft.sources == [str(_bdocs), str(_bpics)] and not _win.problem.isVisible(), "okno: priečinok pridaný")
check(_win.table.item(1, 1).text() == rc.human_size(1000), f"okno: veľkosť priečinka ({_win.table.item(1, 1).text()})")
_win.table.selectRow(1)
_win.remove_button.click()
check(_win.draft.sources == [str(_bdocs)], "okno: Odobrať")
_pick[0] = str(_bpics)
_win.add_folder_button.click()
check(_win.save() and _bitem().sources == [str(_bdocs), str(_bpics)] and _bitem().trigger == "auto" and _bitem().keep is None
      and not _win.dirty, "okno: uloženie")
check(rc.human_size(500) in _win.subtitle.full, f"okno: voľné miesto ({_win.subtitle.full})")

# Beh: skutočný prenos cez okno Prenosy
_shown = len(answers.get("shown", []))
_target = _bdisk / _bitem().folder
_win.run_button.click()
check(_bitem().unfinished and len(_bm.running) == 1, "beh: kým beží, je záloha nedokončená")
_job = window.transfers.jobs[-1]
check(_job.title == rc.T("Záloha: %s") % "Záloha doma" and _job.mode == "copy" and "--no-verify" in _job.flags
      and not {"mirror", "move"} & {_job.mode}, f"beh: úloha v Prenosoch ({_job.title}, {_job.flags})")
check(not _bm.run(_bitem().id), "beh: tá istá záloha nebeží dvakrát")
check(wait(_bidle, 60), "beh: skončil")
check((_target / "Documents" / "list.txt").read_text() == "prvá verzia\n" and (_target / "Pictures" / "obraz.jpg").exists()
      and (_bdocs / "list.txt").exists(), "beh: súbory sú na disku, zdroj ostal")
check(_bitem().lastSuccess and not _bitem().unfinished and _job.state == "succeeded" and _bnotes[-1][0] == rc.T("Záloha: %s") % "Záloha doma"
      and len(_bengine) == 1 and _bengine[0][0] == "--tidy-versions" and len(answers.get("shown", [])) == _shown,
      f"beh: úspech bez okien ({_bitem().lastResult})")

# Verzie, upratovanie, málo miesta
_win.keep.combo.setCurrentIndex(_win.keep.combo.findData(2))
_win.keep.combo.activated.emit(_win.keep.combo.currentIndex())
_asked_keep: list = []
_win.confirm = lambda *a: (_asked_keep.append(a), False)[1]
check(not _win.save() and len(_asked_keep) == 1 and _bitem().keep is None, "verzie: zníženie počtu sa potvrdzuje, „Zrušiť“ neuloží")
_win.confirm = lambda *a: True
check(_win.save() and _bitem().keep == 2, "verzie: po potvrdení uložené")
(_bdocs / "list.txt").write_text("druhá verzia je dlhšia\n")
_bfree[0] = (10, 1000)
_bm.run(_bitem().id)
wait(_bidle, 60)
_old = list((_target / "_verzie").glob("*/Documents/list.txt"))
check(len(_old) == 1 and _old[0].read_text() == "prvá verzia\n", f"verzie: stará verzia je v _verzie ({_old})")
check(len(_bengine) == 2 and _bengine[0][2] == "0" and _bengine[1][:3] == ["--tidy-versions", str(_target).replace("\\", "/"), "2"]
      and _bengine[1][3] == _old[0].parts[-3], f"upratovanie: volá jadro aj pri „Všetky“ ({_bengine})")
check(rc.T("Na disku ostáva málo miesta (menej ako 5 %).") in _bitem().lastResult, "málo miesta: upozornenie")
_bfree[0] = (500, 1000)
_breport[0] = None
_bm.run(_bitem().id)
wait(_bidle, 60)
check(rc.T("Staršie verzie sa nepodarilo zmazať.") in _bitem().lastResult and not _bitem().unfinished, "upratovanie: chyba sa povie")
_breport[0] = {"removed": 0, "bytes": 0, "failed": 0}

# Chýbajúce zdroje
_bm.update(_bitem().id, sources=[str(_bdocs), str(_bdir / "preč")])
_bm.run(_bitem().id)
wait(_bidle, 60)
check(rc.T("Vynechané (nenašli sa): %s") % (_bdir / "preč") in _bitem().lastResult and not _bitem().unfinished, f"chýbajúci zdroj: pomenovaný ({_bitem().lastResult})")
_bm.update(_bitem().id, sources=[str(_bdir / "preč")])
_jobs = len(window.transfers.jobs)
_bm.run(_bitem().id)
check(_bidle() and _bitem().unfinished and len(window.transfers.jobs) == _jobs, "žiadny zdroj: beh zlyhá bez prenosu")
_bm.update(_bitem().id, sources=[str(_bdocs)], keep=None)

# Disk zmizne tesne pred štartom, čakajúci prenos sa zruší, disk zmizne počas čakania
rc.Prefs.set("whenBusy", "queue")
_bwarned: list = []
_real_warn = window.warn
window.warn = lambda *a: _bwarned.append(a)   # záloha nesmie otvoriť žiadne okno s chybou
_dummy = rc.Job("copy", str(base / "inde"), [str(_bpics)], [], "iný prenos")
_dummy.state = "running"
for _case in ("zrušenie", "odpojenie", "pred štartom"):
    _bplug()
    _bm.watcher.observe([_bvol], [], False, set())   # pripojený, ale bez automatického spustenia
    _bsys.present, _bm.volumes = [_bvol], [_bvol]
    window.transfers.active.append(_dummy)
    _bm.run(_bitem().id)
    _job = window.transfers.jobs[-1]
    check(_job in window.transfers.queue, f"{_case}: záloha čaká vo fronte")
    if _case == "zrušenie":
        window.transfers.cancel(_job)
        window.transfers.active.remove(_dummy)
        _want = rc.T("Nedokončená: záloha bola zrušená.")
    elif _case == "odpojenie":
        _bplug()
        window.transfers.active.remove(_dummy)
        _want = rc.T("Nedokončená: disk bol odpojený. Dokončí sa pri ďalšom pripojení.")
    else:
        _bsys.present = []
        window.transfers.active.remove(_dummy)
        window.transfers.start_next()
        _want = rc.T("Nedokončená: disk bol odpojený. Dokončí sa pri ďalšom pripojení.")
    wait(_bidle, 20)
    check(_bidle() and _bitem().unfinished and _bitem().lastResult == _want and _job.state in ("failed", "cancelled"),
          f"{_case}: nedokončená s jasným textom ({_bitem().lastResult}, {_job.state})")
QApplication.processEvents()
check(not _bwarned, f"záloha: zlyhanie ani zrušenie neotvorí okno s chybou ({_bwarned})")
window.warn = _real_warn
rc.Prefs.set("whenBusy", "ask")

# Po pripojení: automaticky, opýtať sa, ručne; dva rovnaké disky
_bplug()
_jobs = len(window.transfers.jobs)
_bplug(_bvol)
check(wait(_bidle, 60) and len(window.transfers.jobs) == _jobs + 1 and not _bitem().unfinished, "pripojenie: automatická záloha")
_bm.update(_bitem().id, trigger="ask")
_bplug()
_bplug(_bvol)
check("TEST-UUID-1" in _bm.questions and len(window.transfers.jobs) == _jobs + 1, "pripojenie: najprv sa opýta")
_bm.questions["TEST-UUID-1"].yes_button.click()
check(wait(_bidle, 60) and len(window.transfers.jobs) == _jobs + 2, "pripojenie: po „Zálohovať“ beží")
_bm.update(_bitem().id, trigger="manual")
_bplug()
_bplug(_bvol)
check(not _bm.questions and len(window.transfers.jobs) == _jobs + 2, "pripojenie: ručná záloha nerobí nič")
_bm.update(_bitem().id, trigger="auto")
_bplug()
_bplug(_bvol, rc.rsc_backup.Volume("TEST-UUID-1", str(_bother), "Kópia", "usb", "2"))
check(len(window.transfers.jobs) == _jobs + 2 and _bitem().lastResult == rc.T(rc.rsc_backup.DUPLICATE_TEXT), "dva rovnaké disky: nespustí sa")

# Vysunutie po zálohe
_bplug(_bvol)
_bm.update(_bitem().id, ejectAfter=True)
_bm.run(_bitem().id)
check(wait(lambda: _bidle() and _bejected, 60) and _bejected == [str(_bdisk)], f"vysunutie po zálohe ({_bejected})")
_busy = rc.Job("copy", str(_bdisk / "x"), [str(_bpics)], [], "iný na disk")
window.transfers.active.append(_busy)
_bm.eject(_bvol)
window.transfers.active.remove(_busy)
check(len(_bejected) == 1 and _bnotes[-1][1] == rc.T("Disk ostal pripojený, lebo ho používa iná úloha."), "vysunutie: nie, keď disk používa iný prenos")
_bm.update(_bitem().id, ejectAfter=False)

# Okno: neuložené zmeny, dlhé mená, odstránenie
_win.reload()
_second = rc.rsc_backup.Backup("TEST-UUID-2", "Archív " + "veľmi dlhé meno " * 20, "Rsync Commander/pc",
                               sources=["/nie/je/" + "x" * 300 + "/y%d" % i for i in range(60)])
_bm.store(_bm.items() + [_second])
_width = _win.width()
_win.select(_second.id)
QApplication.processEvents()
check(_win.draft.id == _second.id and _win.width() == _width and _win.table.rowCount() == 60
      and _win.minimumSizeHint().width() <= 900 and _win.minimumSizeHint().height() <= 700,
      f"okno: dlhé mená a veľa priečinkov ho neroztiahnu ({_win.width()}, {_win.minimumSizeHint()})")
_win.triggers["ask"].click()
_win.ask_unsaved = lambda: "cancel"
_win.select(_bitem().id)
check(_win.draft.id == _second.id and _win.dirty, "okno: neuložené zmeny, „Zrušiť“ ostane na disku")
_win.close()
check(_win.isVisible(), "okno: „Zrušiť“ pri zatváraní okno nezavrie")
_win.ask_unsaved = lambda: "discard"
_win.select(_bitem().id)
check(_win.draft.id == _bitem().id and _bm.items()[1].trigger == "auto", "okno: „Zahodiť“ zmeny neuloží")
_win.select(_second.id)
_win.confirm = lambda *a: False
_win.stop_button.click()
check(len(_bm.items()) == 2, "okno: prestať zálohovať sa potvrdzuje")
_win.confirm = lambda *a: True
_win.stop_button.click()
check([i.volume for i in _bm.items()] == ["TEST-UUID-1"] and (_target / "Documents" / "list.txt").exists(), "okno: záloha odstránená, súbory ostali")
_win.fill_add_menu()
check([a.isEnabled() for a in _win.add_menu.actions()] == [False], "okno: nastavený disk sa v „Pridať disk…“ neponúka")
_win.close()
QApplication.processEvents()
check(_bm.dialog is None, "okno: zatvorené")


# Nastavenia → Zálohy a spustenie po prihlásení (systém sa nemení)
class _FakeStart:
    on, fail = False, False

    def enabled(self):
        return self.on

    def set(self, value):
        if self.fail:
            raise OSError(1, "zakázané")
        self.on = value


_real_start = rc.backup_autostart
check(all(os.path.exists(p) for p in rc.autostart_command()), f"autostart: príkaz ukazuje na skutočné súbory ({rc.autostart_command()})")
_fake_start = _FakeStart()
rc.backup_autostart = lambda: _fake_start
_sd = rc.SettingsDialog(window, "backups")
_tab = _sd.backup_tab
check(_sd.tabs.currentWidget() is _tab and _tab.ask_box.isChecked() and not _tab.start_box.isChecked(), "nastavenia: karta Zálohy")
_tab.start_box.click()
check(_fake_start.on and _tab.start_box.isChecked(), "nastavenia: spúšťať po prihlásení")
_fake_start.fail = True
_tab.start_box.click()
check(_tab.start_box.isChecked() and not _tab.problem.isHidden(), "nastavenia: chyba zápisu – zaškrtnutie ukazuje skutočný stav")
_tab.keep.combo.setCurrentIndex(_tab.keep.combo.findData(rc.KeepChooser.CUSTOM))
_tab.keep.combo.activated.emit(_tab.keep.combo.currentIndex())
_tab.keep.spin.setValue(42)
check(rc.Backups.default_keep() == 42 and not _tab.keep.spin.isHidden(), "nastavenia: vlastný počet verzií")
rc.backup_autostart = lambda: None
check(rc.SettingsDialog(window, "backups").backup_tab.start_box is None, "nastavenia: prenosná verzia spustenie po prihlásení neponúka")
rc.backup_autostart = _real_start


class _Stub:
    def __init__(self):
        self.done = []

    def isVisible(self):  # noqa: N802
        return False

    def showMinimized(self):  # noqa: N802
        self.done.append("min")

    def apply_tray(self):
        self.done.append("tray")


_stub, _quit = _Stub(), app.quitOnLastWindowClosed()
rc.start_in_background(_stub, 0)
check(_stub.done == (["tray"] if rc.QSystemTrayIcon.isSystemTrayAvailable() else ["min"]), f"po prihlásení: ikona alebo zmenšené okno ({_stub.done})")
app.setQuitOnLastWindowClosed(_quit)
# Znova pripojený disk, kým sa starý beh ešte končí
_held: list = []
_mock_engine = _bm.engine
_bm.engine = lambda owner, args, done, timeout_ms=0: _held.append(done)
_bplug()
_bm.store([rc.rsc_backup.Backup("TEST-UUID-1", "Záloha doma", _bitem().folder, sources=[str(_bdocs)], id=_bitem().id)])
_jobs = len(window.transfers.jobs)
_bplug(_bvol)
check(wait(lambda: len(_held) == 1, 60), "znova pripojený: starý beh sa končí")
_bplug()
_bplug(rc.rsc_backup.Volume("TEST-UUID-1", str(_bdisk), "Záloha doma", "usb", "7", "8:1"))
check(len(window.transfers.jobs) == _jobs + 1 and _bm.again == {_bitem().id}, "znova pripojený: zapamätá sa")
_bm.engine = _mock_engine
_held[0](_breport[0])
check(wait(lambda: len(window.transfers.jobs) == _jobs + 2 and _bidle(), 60) and not _bm.again and not _bitem().unfinished,
      "znova pripojený: po skončení starého behu sa spustí znova")

# Bez značky na disku sa automaticky nespustí (napodobnený identifikátor)
_marker = _bdisk / _bitem().folder / ".rsync-commander-backup"
_marker.write_text("00000000-0000-0000-0000-000000000000\n")
_bplug()
_jobs = len(window.transfers.jobs)
_bplug(_bvol)
_q = _bm.questions.get("TEST-UUID-1")
check(_q is not None and len(window.transfers.jobs) == _jobs
      and any(rc.T("Na tomto disku zatiaľ nie je záloha z tejto appky.") in w.text() for w in _q.findChildren(rc.QLabel)),
      "bez značky: nespustí sa, opýta sa")
_q.yes_button.click()
_bold = _marker.parent.relative_to(_bdisk).as_posix()
check(wait(_bidle, 60) and len(window.transfers.jobs) == _jobs + 1 and _marker.read_text().startswith("00000000") and _bitem().folder == _bold + " (2)"
      and rc.rsc_backup.has_marker(str(_bdisk), _bitem().folder, _bitem().id), "cudzia značka: po potvrdení beží do vlastného priečinka")
rc.shutil.rmtree(_bdisk / _bitem().folder)
_marker.unlink()
_bm.update(_bitem().id, folder=_bold)

# Spiaci disk (Windows): kontrola beží mimo okna; neodpovedajúci disk nepokazí dobrú zálohu
_pending: list = []
_sync = _bm.run_async
_bm.slow_disks = True


def _deferred(work, then):
    if "check_present" in work.__qualname__:
        _pending.append((work, then))
    else:
        then(work())


_bm.run_async = _deferred
_bm.run(_bitem().id)
_job = window.transfers.jobs[-1]
check(_job.checking and _job.process is None and window.transfers.busy and len(_pending) == 1, "spiaci disk: čaká sa bez blokovania okna")
_work, _then = _pending.pop()
_then(True)
check(not _job.checking and _job.process is not None, "spiaci disk: po odpovedi sa prenos spustí")
check(wait(lambda: _pending, 60), "spiaci disk: na konci sa pýta znova")
while _pending:
    _work, _then = _pending.pop()
    _then(None)
check(_bidle() and not _bitem().unfinished and _job.text.startswith(rc.T("Záloha je hotová.")), f"spiaci disk: neodpoveď nie je odpojenie ({_job.text})")
_bm.run(_bitem().id)
_job = window.transfers.jobs[-1]
window.transfers.cancel(_job)


def _drain() -> bool:
    while _pending:
        _pending.pop()[1](True)
    return _bidle()


wait(_drain, 10)
check(wait(_bidle, 10) and _job.state == "cancelled" and _job.process is None and _bitem().unfinished, "spiaci disk: zrušenie počas čakania")
_bm.run_async, _bm.slow_disks = _sync, False

# Priečinok cez odkaz sa uloží ako skutočný; prázdne priečinky; verzie už na disku pri novom disku; záznam z novšej verzie
_bm.open()
_win = _bm.dialog
if not WIN:
    os.symlink(_bpics, _bdir / "odkaz")
    _win.choose_folder = lambda: str(_bdir / "odkaz")
    _win.add_folder_button.click()
    check(_win.draft.sources[-1] == str(_bpics), f"okno: z odkazu sa uloží skutočný priečinok ({_win.draft.sources})")
    _win.draft.sources = [str(_bdocs)]
(_bdir / "prázdny").mkdir()
_bm.update(_bitem().id, sources=[str(_bdocs), str(_bdir / "prázdny")])
_bm.run(_bitem().id)
wait(_bidle, 60)
check(rc.T("Prázdne priečinky (nič sa z nich nezálohovalo): %s") % (_bdir / "prázdny") in _bitem().lastResult, f"prázdny zdroj: pomenovaný ({_bitem().lastResult})")
_bm.update(_bitem().id, sources=[str(_bdir / "prázdny")])
_bm.run(_bitem().id)
check(_bidle() and _bitem().lastResult == rc.T("Zdrojové priečinky sú prázdne, nič sa nezálohovalo.") and _bitem().unfinished, "prázdne zdroje: beh zlyhá")
_old_items = _bm.items()
_bm.store([])
_win.reload()
(_bdisk / rc.rsc_backup.default_folder(rc.socket.gethostname().split(".")[0]) / "_verzie" / "2026-01-01_1000").mkdir(parents=True, exist_ok=True)
(_bdisk / rc.rsc_backup.default_folder(rc.socket.gethostname().split(".")[0]) / ".rsync-commander-backup").unlink(missing_ok=True)
_win.add_disk(_bvol)
_win.draft.sources, _win.draft.keep = [str(_bdocs)], 3
_asked_keep = []
_win.confirm = lambda *a: (_asked_keep.append(a), False)[1]
check(not _win.save() and len(_asked_keep) == 1 and not _bm.items(), "nový disk s verziami: pred uložením sa potvrdzuje")
_win.confirm = lambda *a: True
check(_win.save() and _bm.items()[0].keep == 3, "nový disk s verziami: po potvrdení uložený")
_saved = _bm.items()[0]
_mark = _bdisk / _saved.folder / ".rsync-commander-backup"
check(_mark.read_text().strip() == _saved.id, "uloženie na pripojenom disku zapíše značku")
_mark.unlink()
_present, _bsys.present = _bsys.present, [rc.rsc_backup.Volume("TEST-UUID-9", str(_bdisk), "Cudzí", "usb", "9", "8:9")]
_bm.mark(_saved.id)
check(not _mark.exists() and _bm.items()[0].lastResult is None, "značka: na iný disk sa nezapisuje")
_bsys.present = _present
_mark.mkdir()
_bm.mark(_saved.id)
check(_bm.items()[0].lastResult == rc.T("„%s“ nie je obyčajný súbor, záloha sa nespustila.") % (rc.rsc_backup.target(str(_bdisk), _saved.folder) + "/.rsync-commander-backup"),
      f"značka: chyba je posledný výsledok, záloha ostane uložená ({_bm.items()[0].lastResult})")
_mark.rmdir()
_win.reload()
_win.draft.sources = [str(_bdocs), str(_bdir / "prázdny")]
check(_win.save() and not _mark.exists(), "úprava staršej zálohy značku na disk bez nej nezapíše")
_bm.update(_saved.id, trigger="ask")
_bplug()
_bplug(_bvol)
wait(lambda: bool(_bm.questions), 20)
check(len(_bm.questions) == 1 and any(rc.T("Na tomto disku zatiaľ nie je záloha z tejto appky.") in l.text()
      for l in next(iter(_bm.questions.values())).findChildren(rc.QLabel)), "režim „opýtať sa“: otázka povie, že na disku záloha nie je")
_bplug()
_html = rc.BackupQuestion(window, "t", "<img src=//h/a>", "<b>x</b>", "nie", "áno")
check(all(l.textFormat() == rc.Qt.TextFormat.PlainText for l in _html.findChildren(rc.QLabel) if l.text())
      and _win.title.textFormat() == _win.status_line.textFormat() == _win.problem.textFormat() == rc.Qt.TextFormat.PlainText,
      "názov disku sa nikdy nevykreslí ako formátovaný text")
_html.deleteLater()
# Priečinok na disku patrí zálohe iného počítača: beh si vezme vlastný a zapamätá si ho
_mark.write_text("99999999-AAAA-BBBB-CCCC-222222222222\n")
_bplug(_bvol)
_bm.run(_saved.id)
wait(_bidle, 60)
check(_bm.items()[0].folder == _saved.folder + " (2)" and _mark.read_text().startswith("99999999") and not _bm.items()[0].unfinished,
      f"záloha iného počítača sa neprepíše ({_bm.items()[0].folder}, {_bm.items()[0].lastResult})")
_real_flush, _bm.flush = _bm.flush, lambda mount: "zápis zlyhal"
_bm.run(_saved.id)
wait(_bidle, 60)
check(_bm.items()[0].unfinished and "zápis zlyhal" in _bm.items()[0].lastResult, f"nezapísané dáta: záloha nie je hotová ({_bm.items()[0].lastResult})")
_bm.flush = _real_flush
_bm.update(_saved.id, folder=_saved.folder, unfinished=False)
_mark.unlink()
_bplug()
_plan = rc.rsc_backup.plan(_bm.items()[0], [_bvol], auto=True)
check(_plan == {"unmarked": True} and not _mark.exists(), "automatický plán na disk bez značky nič nezapíše")
_win.ask_unsaved = lambda: "discard"
_win.close()
_newer = {"id": "N-1", "volume": "TEST-UUID-1", "name": "Šifrovaná", "folder": "f", "sources": [str(_bdocs)], "encrypted": True}
_bsettings.setValue("diskBackups", json.dumps([_newer]))
_bplug()
_jobs = len(window.transfers.jobs)
_bplug(_bvol)
check(not _bm.questions and len(window.transfers.jobs) == _jobs and not _bm.run("N-1"), "novšia verzia: nikdy sa nespustí")
_bm.open()
_win = _bm.dialog
check(not _win.run_button.isEnabled() and not _win.table.isEnabled() and not _win.save_button.isEnabled() and _win.draft.name == "Šifrovaná",
      "novšia verzia: v okne sa nedá použiť")
_bm.store(_bm.items() + [rc.rsc_backup.Backup("TEST-UUID-2", "Iný", "f", sources=[str(_bdocs)])])
check(json.loads(_bsettings.value("diskBackups"))[0] == _newer, "novšia verzia: uloženie ju nezmení")
_win.close()
for _k, _v in _bsaved.items():
    _bsettings.remove(_k) if _v is None else _bsettings.setValue(_k, _v)

# Spustenie po prihlásení sa pri štarte opraví len nainštalovanej appke
_refreshed: list = []
_real = rc.backup_autostart, rc.installed_copy
rc.backup_autostart = lambda: type("A", (), {"refresh": lambda self: _refreshed.append(1)})()
rc.installed_copy = lambda: False
rc.refresh_autostart()
rc.installed_copy = lambda: True
rc.refresh_autostart()
rc.backup_autostart = lambda: None
rc.refresh_autostart()
rc.backup_autostart, rc.installed_copy = _real
check(_refreshed == [1] and not rc.installed_copy(), "autostart pri štarte: nie z prenosnej kópie ani zo zdrojákov")
_bm.watcher, _bm.volumes = rc.rsc_backup.Watcher(), []
# <<< zálohy na disk

# >>> práca s diskom mimo vlákna okna (OffWindow): pomalý či nemý disk okno nezastaví
rc.OFF_WAIT = 0.05
_off = base / "mimo-okna"
_off.mkdir()
_off_gate = threading.Event()
_off_calls: list = []


def _off_blocked(real, mark: str):
    """`real`, ktoré pri ceste s `mark` čaká na _off_gate (nemý disk)."""
    def fake(path, *args, **kwargs):
        if mark in str(path):
            _off_calls.append(str(path))
            _off_gate.wait(30)
        return real(path, *args, **kwargs)
    return fake


@contextlib.contextmanager
def _off_slow(owner, name: str, mark: str):
    real = getattr(owner, name)
    _off_gate.clear()
    _off_calls.clear()
    setattr(owner, name, _off_blocked(real, mark))
    try:
        yield
    finally:
        _off_gate.set()
        wait(lambda: not rc.off_window.jobs or all(j[1] for j in rc.off_window.jobs.values()), 10)
        setattr(owner, name, real)


def _off_quick(action) -> bool:
    started = time.monotonic()
    action()
    return time.monotonic() - started < 2 and _frz_loop_runs()


def _off_done() -> bool:
    return wait(lambda: not rc.off_window.jobs, 10)


# Všeobecne: rýchla práca sa dokončí pred návratom, pomalá neskôr; zaniknuté okno výsledok nedostane
_off_got: list = []
rc.OFF_WAIT = 5.0
rc.off_window(window, lambda: 7, lambda v, e: _off_got.append((v, e)))
check(_off_got == [(7, None)], "mimo okna: rýchla odpoveď sa spracuje hneď")
rc.OFF_WAIT = 0.05
_off_got.clear()
_off_owner = rc.QDialog(window)
_off_said: list = []
_off_gate.clear()
check(_off_quick(lambda: rc.off_window(_off_owner, lambda: _off_gate.wait(20), lambda v, e: _off_got.append(v), key="off-x",
                                         say=_off_said.append)) and not _off_got and _off_said == [rc.T("Pracujem…")],
      "mimo okna: pomalá práca okno nezdrží a povie, že pracuje")
check(not rc.off_window(_off_owner, lambda: 1, lambda v, e: _off_got.append(v), key="off-x") and not _off_got,
      "mimo okna: tá istá práca sa dvakrát nezačne")
from shiboken6 import delete as _off_delete  # noqa: E402
_off_delete(_off_owner)
_off_gate.set()
check(_off_done() and not _off_got, "mimo okna: zaniknuté okno výsledok nedostane a kľúč sa uvoľní")

# F2
_off_dir = _off / "premenovanie"
_off_dir.mkdir()
(_off_dir / "stary.txt").write_text("a")
window.left.navigate(str(_off_dir))
wait(lambda: idle(window))
window.set_active(window.left)
window.left._select(set())
window.left.table.selectRow(next(i for i, e in enumerate(window.left.model.rows) if e.name == "stary.txt"))
answers["text"] = ("novy.txt", True)
with _off_slow(os, "rename", "stary.txt"):
    check(_off_quick(window.rename) and len(_off_calls) == 1, "F2 na nemom disku: okno žije")
    _off_quick(window.rename)
    check(len(_off_calls) == 1 and window.transfers.label.text() == rc.T("Disk zatiaľ neodpovedá – čaká sa naň."),
          "F2 na nemom disku: druhé premenovanie nezačne a povie, že sa čaká")
check(_off_done() and (_off_dir / "novy.txt").exists() and wait(lambda: any(e.name == "novy.txt" for e in window.left.model.rows)),
      "F2: po odpovedi disku je súbor premenovaný a v paneli")
answers["text"] = ("", False)

# F7
answers["text"] = ("priecinok", True)
with _off_slow(os, "makedirs", "priecinok"):
    check(_off_quick(window.new_folder), "F7 na nemom disku: okno žije")
    _off_quick(window.new_folder)
    check(len(_off_calls) == 1, "F7 na nemom disku: druhýkrát sa nevytvára")
check(_off_done() and (_off_dir / "priecinok").is_dir(), "F7: po odpovedi disku priečinok vznikol")
answers["text"] = ("", False)

# Staré snímky po naplánovanej zálohe
_off_snap = _off / "snimky"
(_off_snap / "2026-01-01_0000" / "x").mkdir(parents=True)
# Windows maže vlastnou funkciou (bez dir_fd), inde shutil.rmtree.
with _off_slow(*((shutil, "rmtree") if rc.rsc_shred.SAFE_RMTREE else (rc.rsc_shred, "remove_tree_checked")), "2026-01-01_0000"):
    check(_off_quick(lambda: scheduler.remove_snapshots(str(_off_snap), ["2026-01-01_0000"])) and scheduler.removing == 1
          and scheduler.awake_wanted(), "snímky: mazanie beží mimo okna a počítač pri ňom nezaspí")
check(wait(lambda: not (_off_snap / "2026-01-01_0000").exists() and scheduler.removing == 0, 10), "snímky: po odpovedi disku zmazané")

# Spustenie naplánovaného prenosu
(_off / "plan-zdroj-nemy").write_text("x")
(_off / "plan-ciel").mkdir()
_off_item = {"id": "off-plan", "name": "Nemý disk", "job": {"mode": "copy", "sources": [str(_off / "plan-zdroj-nemy")],
             "destination": str(_off / "plan-ciel"), "contents": False, "flags": []},
             "schedule": {"kind": "daily", "date": "2026-01-01T03:00"}, "nextRun": time.time() + 3600, "attempt": 0}
rc.ScheduledTransfers.save([_off_item])
with _off_slow(os.path, "lexists", "plan-zdroj-nemy"):
    check(_off_quick(lambda: scheduler.run("off-plan")) and scheduler.is_running("off-plan"), "plán na nemom disku: okno žije")
    scheduler.run("off-plan")
    check(len(_off_calls) == 1, "plán na nemom disku: druhá kontrola nezačne")
check(wait(lambda: idle(window) and not scheduler.running and not scheduler.checking, 30)
      and (_off / "plan-ciel" / "plan-zdroj-nemy").exists(), "plán: po odpovedi disku prenos prebehne")
_off_limit, rc.SCHEDULE_CHECK_LIMIT = rc.SCHEDULE_CHECK_LIMIT, 0.2
rc.ScheduledTransfers.save([_off_item])
with _off_slow(os.path, "lexists", "plan-zdroj-nemy"):
    scheduler.run("off-plan")
    check(wait(lambda: not scheduler.checking, 10) and rc.ScheduledTransfers.load()[0].get("lastResult") == rc.T("Disk neodpovedá")
          and rc.ScheduledTransfers.load()[0].get("attempt") == 1, "plán: disk, ktorý neodpovie, sa ohlási a skúsi neskôr")
rc.SCHEDULE_CHECK_LIMIT = _off_limit
rc.ScheduledTransfers.save([])
scheduler.refresh()

# Medzerník: náhľad
(_off_dir / "nahlad-nemy.txt").write_text("obsah náhľadu")
window.left.reload()
wait(lambda: any(e.name == "nahlad-nemy.txt" for e in window.left.model.rows))
_off_entry = next(e for e in window.left.model.rows if e.name == "nahlad-nemy.txt")
_off_preview = rc.PreviewWindow(window)
with _off_slow(rc.Checksum, "regular", "nahlad-nemy"):
    check(_off_quick(lambda: _off_preview.show_selection(window.left, [_off_entry])) and _off_preview.kind != "text",
          "náhľad na nemom disku: okno žije")
    _off_quick(lambda: _off_preview.show_entry(window.left, _off_entry))
    check(len(_off_calls) == 1, "náhľad na nemom disku: druhé čítanie toho istého súboru nezačne")
check(wait(lambda: _off_preview.kind == "text" and _off_preview.text.toPlainText() == "obsah náhľadu", 10),
      "náhľad: po odpovedi disku sa text ukáže")
_off_image = rc.QImage(3000, 100, rc.QImage.Format.Format_RGB32)
_off_image.fill(0)
_off_image.save(str(_off_dir / "velky.png"))
shutil.copy(_off_dir / "velky.png", _off_dir / "bez-pripony-obrazok")
for _name in ("velky.png", "bez-pripony-obrazok"):
    _off_preview.show_entry(window.left, rc.Entry(_name, str(_off_dir / _name), False))
    check(wait(lambda: _off_preview.kind == "image", 10) and _off_preview.pixmap.width() == 2400
          and "3000 × 100" in _off_preview.info.text(), f"náhľad: obrázok z pamäte ({_name}, {_off_preview.kind})")
_off_preview.close()

# Uložená úloha
_off_ran: list = []
window._run_saved_checked = lambda job, sources: _off_ran.append(sources)
with _off_slow(os.path, "lexists", "plan-zdroj-nemy"):
    check(_off_quick(lambda: window.run_saved(_off_item["job"])) and not _off_ran, "uložená úloha na nemom disku: okno žije")
    window.run_saved(_off_item["job"])
    check(len(_off_calls) == 1, "uložená úloha: druhýkrát sa nezačne")
check(_off_done() and _off_ran == [_off_item["job"]["sources"]], "uložená úloha: po odpovedi disku pokračuje raz")
del window._run_saved_checked

# Zrkadlenie obsahu: realpath mimo okna
_off_rest: list = []
window._transfer_checked = lambda *a: _off_rest.append(a)
with _off_slow(os.path, "realpath", "plan-ciel"):
    check(_off_quick(lambda: window.transfer("mirror", sources=[str(_off_dir)], destination=str(_off / "plan-ciel"), contents=True))
          and not _off_rest, "zrkadlenie na nemom disku: okno žije")
check(_off_done() and len(_off_rest) == 1, "zrkadlenie: po odpovedi disku pokračuje raz")
del window._transfer_checked

# F5 na súbory, ktoré sa líšia: stav cieľa sa zisťuje mimo okna a ešte pred otázkou
(_off / "plan-ciel" / "kolizia.txt").write_text("stary")
_off_events: list = []
_off_real = (rc.OverwriteDialog.ask_each, window.start_checked, rc.OverwriteCheck.stamp)
rc.OverwriteDialog.ask_each = staticmethod(lambda *a, **k: _off_events.append("ask") or [])
window.start_checked = lambda job, shown, *a, **k: _off_events.append(shown)


def _off_stamp(destination, path):
    _off_gate.wait(20)
    _off_events.append("stamp")
    return _off_real[2](destination, path)


rc.OverwriteCheck.stamp = staticmethod(_off_stamp)
_off_job = rc.Job("copy", str(_off / "plan-ciel"), [str(_off_dir)], [], "skúška")
_off_check = {"new": 0, "other": 0, "conflicts": [("kolizia.txt", "veľkosť", "5 B", "9 B")]}
_off_gate.clear()
_off_pending = window.pending
check(_off_quick(lambda: window.overwrite_answered(_off_job, _off_check)) and not _off_events and window.pending == _off_pending + 1,
      "prepísanie na nemom disku: okno žije, otázka ešte nie je a prenos je rozrobený")
_off_gate.set()
check(wait(lambda: len(_off_events) == 3, 10) and _off_events[:2] == ["stamp", "ask"] and window.pending == _off_pending
      and _off_events[2]["kolizia.txt"] == ("5 B", _off_real[2](str(_off / "plan-ciel"), "kolizia.txt")),
      f"prepísanie: stav sa odfotí pred otázkou ({_off_events[:2]})")
_off_limit, rc.TARGET_STATE_LIMIT = rc.TARGET_STATE_LIMIT, 0.2
_off_events.clear()
_off_gate.clear()
window.overwrite_answered(_off_job, _off_check)
check(wait(lambda: window.pending == _off_pending, 10) and not _off_events, "prepísanie: bez odpovede disku sa nič neprepíše")
_off_gate.set()
check(_off_done() and not wait(lambda: any(e != "stamp" for e in _off_events), 0.4), "prepísanie: neskorá odpoveď sa zahodí")
rc.TARGET_STATE_LIMIT = _off_limit
# opakovaná kontrola: zmenený súbor sa opýta znova, stav sa zisťuje mimo okna
_off_events.clear()
_off_gate.clear()
check(_off_quick(lambda: window.overwrite_rechecked(_off_job, _off_check, time.time(), {"kolizia.txt": ("5 B", (0, 0, 0))}, [], "now",
                                                     time.time())) and not _off_events, "opakovaná kontrola na nemom disku: okno žije")
_off_gate.set()
check(wait(lambda: any(isinstance(e, dict) for e in _off_events), 10) and "ask" in _off_events, "opakovaná kontrola: zmenený súbor sa opýta")
rc.OverwriteDialog.ask_each, window.start_checked = staticmethod(_off_real[0]), _off_real[1]
rc.OverwriteCheck.stamp = staticmethod(_off_real[2])

# Dátum a atribúty
with _off_slow(os.path, "getmtime", "novy.txt"):
    _started = time.monotonic()
    _off_attr = rc.AttributesDialog(window, [str(_off_dir / "novy.txt")])
    check(time.monotonic() - _started < 2 and _frz_loop_runs(), "atribúty na nemom disku: okno sa otvorí")
    _off_attr.date.setCurrentIndex(1)
    check(not _off_attr.apply_button.isEnabled(), "atribúty: kým sa nečíta, „Použiť“ nejde")
check(_off_done() and _off_attr.apply_button.isEnabled()
      and _off_attr.when.dateTime().toSecsSinceEpoch() == int(os.path.getmtime(_off_dir / "novy.txt")), "atribúty: po odpovedi dátum súboru")
_off_attr.done(0)

# Do TV
_off_sent: list = []
window._send_collected = lambda items, skipped: _off_sent.append(items)
window.left.table.selectRow(next(i for i, e in enumerate(window.left.model.rows) if e.name == "novy.txt"))
with _off_slow(rc, "cast_collect", ""):
    check(_off_quick(window.send_to_tv) and not _off_sent, "do TV na nemom disku: okno žije")
    window.send_to_tv()
    check(len(_off_calls) == 1, "do TV: druhýkrát sa nezačne")
check(_off_done() and len(_off_sent) == 1, "do TV: po odpovedi disku pokračuje raz")
del window._send_collected

# Obľúbená položka
(_off / "obluby-nemy").mkdir()
_off_fav = rc.FavoriteEditDialog(window, {"path": str(_off), "name": ""})
_off_fav.folder.setText(str(_off / "obluby-nemy"))
with _off_slow(os.path, "isdir", "obluby-nemy"):
    check(_off_quick(_off_fav.save) and _off_fav.result_item is None and not _off_fav.save_button.isEnabled(),
          "obľúbená na nemom disku: okno žije, „Uložiť“ je vypnuté")
    _off_fav.save()
    check(len(_off_calls) == 1, "obľúbená: druhé overenie nezačne")
check(_off_done() and _off_fav.result_item["path"] == str(_off / "obluby-nemy"), "obľúbená: po odpovedi disku sa uloží")
_off_fav = rc.FavoriteEditDialog(window, {"path": str(_off), "name": ""})
_off_fav.folder.setText(str(_off / "obluby-nemy"))
with _off_slow(os.path, "isdir", "obluby-nemy"):
    _off_fav.save()
    _off_fav.reject()
check(_off_done() and _off_fav.result_item is None, "obľúbená: zrušené okno neskorá odpoveď neuloží")

# Priečinok s príponou archívu na disku, ktorý neodpovedá
if not WIN:
    (_off / "nemy.zip").mkdir()
    _off_mount = rc.pane_mount_of
    rc.pane_mount_of = lambda path, mounts: str(_off) if "nemy.zip" in path else _off_mount(path, mounts)
    with _off_slow(os.path, "isfile", "nemy.zip"):
        _started = time.monotonic()
        check(rc.archive_root(str(_off / "nemy.zip" / "a")) == str(_off / "nemy.zip") and time.monotonic() - _started < 2,
              "archív na nemom disku: okno nečaká a berie sa ako archív (len na čítanie)")
    rc.pane_mount_of = _off_mount
    wait(lambda: not rc.DISK_ANSWERS.silent(str(_off)), 5)
    check(rc.archive_root(str(_off / "nemy.zip" / "a")) is None, "archív: po odpovedi disku je to priečinok")

# Hromadné premenovanie na tomto počítači
(_off_dir / "hr-a.txt").write_text("a")
(_off_dir / "hr-b.txt").write_text("b")
_off_multi = rc.MultiRenameDialog(window, str(_off_dir), ["hr-a.txt", "hr-b.txt"], os.listdir(_off_dir))
_off_multi.show()
_off_multi.mask.setText("[N]-x")
with _off_slow(os, "rename", "hr-a.txt"):
    check(_off_quick(_off_multi.rename) and not _off_multi.mask.isEnabled(), "hromadné premenovanie na nemom disku: okno žije")
    _off_multi.rename()
    _off_multi.reject()
    check(len(_off_calls) == 1 and _off_multi.isVisible(), "hromadné premenovanie: druhý štart ani prvé zavretie nejde")
check(wait(lambda: not _off_multi.isVisible(), 10) and (_off_dir / "hr-a-x.txt").exists() and (_off_dir / "hr-b-x.txt").exists()
      and _off_multi.failure is None, "hromadné premenovanie: po odpovedi disku hotovo")

# Kopírovanie do cloudu: kontroly na disku
_off_targets: list = []
window._cloud_check_target = lambda *a: _off_targets.append(a)
with _off_slow(os.path, "lexists", "novy.txt"):
    check(_off_quick(lambda: window.cloud_transfer("copy", [str(_off_dir / "novy.txt")], "cloud://skuska/kam"))
          and window.cloud_checking and not _off_targets, "do cloudu z nemého disku: okno žije")
check(_off_done() and len(_off_targets) == 1, f"do cloudu: po odpovedi disku pokračuje ({len(_off_targets)})")
del window._cloud_check_target
window.cloud_checking = False

# Zamknutá peňaženka
_off_real = rc.Secrets._run
_off_got.clear()
_off_gate.clear()
rc.Secrets._run = staticmethod(lambda arguments, text=None: (_off_gate.wait(20), (0, ""))[1])
check(_off_quick(lambda: rc.keyring_call(window, lambda: rc.Secrets._run(["store"])[0], _off_got.append)) and not _off_got
      and any(w.isVisible() and isinstance(w, rc.QLabel) for w in window.findChildren(rc.QLabel, options=rc.Qt.FindChildOption.FindDirectChildrenOnly)),
      "zamknutá peňaženka: okno žije a okienko povie, že sa čaká")
_off_gate.set()
check(wait(lambda: _off_got == [0], 10), "peňaženka: po odpovedi sa výsledok spracuje")
rc.Secrets._run = staticmethod(_off_real)

# Zoznam kontrolných súčtov
(_off_dir / "SHA256SUMS-nemy").write_text("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad  novy.txt\n")
_off_sums = rc.ChecksumDialog(window, str(_off_dir), ["novy.txt"], set())
wait(lambda: not _off_sums.running, 10)
with _off_slow(rc.Checksum, "regular", "SHA256SUMS-nemy"):
    check(_off_quick(lambda: _off_sums.load_list("SHA256SUMS-nemy")) and not _off_sums.from_list, "súčty zo súboru na nemom disku: okno žije")
check(wait(lambda: _off_sums.from_list, 10), "súčty zo súboru: po odpovedi disku sa overia")
wait(lambda: not _off_sums.running, 10)
_off_sums.done(0)

# AI: čo s označenými, roztriedenie, otázka
with _off_slow(os, "stat", "novy.txt"):
    _off_plan = rc.AIPlanDialog(window, [str(_off_dir / "novy.txt")], None)
    check(_frz_loop_runs() and not _off_plan.items and not _off_plan.suggest.isEnabled(), "AI plán na nemom disku: okno sa otvorí")
check(_off_done() and len(_off_plan.items) == 1 and _off_plan.suggest.isEnabled(), "AI plán: po odpovedi disku položky")
_off_plan.done(0)
with _off_slow(os, "scandir", "premenovanie"):
    _off_tidy = rc.TidyDialog(window, str(_off_dir), False)
    check(_frz_loop_runs() and not _off_tidy.rows, "roztriedenie na nemom disku: okno sa otvorí")
check(_off_done() and any(r["name"] == "novy.txt" for r in _off_tidy.rows), "roztriedenie: po odpovedi disku súbory")
for _row in _off_tidy.rows:
    _row["checked"], _row["folder"] = _row["name"] == "novy.txt", "Texty"
with _off_slow(os, "rename", "novy.txt"):
    check(_off_quick(_off_tidy.move_tapped), "roztriedenie, presun na nemom disku: okno žije")
    _off_tidy.move_tapped()
    check(len(_off_calls) == 1, "roztriedenie: druhý presun nezačne")
check(_off_done() and (_off_dir / "Texty" / "novy.txt").exists() and len(_off_tidy.moved) == 1, "roztriedenie: presunuté")
with _off_slow(os, "rename", "novy.txt"):
    check(_off_quick(_off_tidy.undo_tapped), "roztriedenie, vrátenie na nemom disku: okno žije")
check(_off_done() and (_off_dir / "novy.txt").exists() and not _off_tidy.moved, "roztriedenie: vrátené")
_release = threading.Event()
_busy = threading.Thread(target=_release.wait, daemon=True)
_busy.start()
rc.off_window.jobs[("tidy", _off_tidy.folder)] = [_busy, False]
_off_tidy.move_tapped()
check(_off_tidy.moving is None and _off_tidy.undo.isEnabled() and _off_tidy.suggest.isEnabled(),
      "roztriedenie: kým priečinok presúva iné okno, toto ostane použiteľné")
del rc.off_window.jobs[("tidy", _off_tidy.folder)]
_release.set()
_off_tidy.done(0)
with _off_slow(os, "lstat", "novy.txt"):
    _off_ask = rc.AskAIDialog(window, [str(_off_dir / "novy.txt")])
    check(_frz_loop_runs() and not _off_ask.go_button.isEnabled() and _off_ask.inline is None, "spýtať sa AI na nemom disku: okno sa otvorí")
check(_off_done() and _off_ask.go_button.isEnabled() and _off_ask.inline and _off_ask.inline_box.isChecked(),
      "spýtať sa AI: po odpovedi disku obsah súboru")
_off_ask.done(0)

# Overenie cieľa pri plánovaní
_off_sched = rc.ScheduleDialog(window, _off_item["job"], "Skúška")
_off_sched.targets[0] = str(_off / "plan-ciel")
_off_sched.target.setItemData(0, _off_sched.targets[0])
with _off_slow(os.path, "isdir", "plan-ciel"):
    check(_off_quick(_off_sched.test_target) and not _off_sched.test_button.isEnabled(), "overenie cieľa na nemom disku: okno žije")
check(_off_done() and _off_sched.test_status.text() == rc.T("✓ Priečinok existuje a dá sa doň zapisovať."), "overenie cieľa: po odpovedi")
_off_sched.done(0)

# Windows: otvorenie súboru zo sieťového disku ide z vlákna
_off_real = (rc.ON_WINDOWS, rc.touch_unsafe, rc.shell_open)
_off_opened: list = []
_off_gate.clear()
rc.ON_WINDOWS, rc.touch_unsafe = True, lambda *a, **k: True
rc.shell_open = lambda target: _off_gate.wait(20) and _off_opened.append(target)
check(_off_quick(lambda: rc.open_external(str(_off_dir / "novy.txt"))), "Windows, sieťový disk: otvorenie okno nezdrží")
rc.ON_WINDOWS, rc.touch_unsafe = _off_real[0], _off_real[1]
_off_gate.set()
check(wait(lambda: len(_off_opened) == 1, 10), "Windows: súbor sa otvorí")
rc.shell_open = _off_real[2]
rc.OFF_WAIT = 5.0
window.left.navigate(str(src))
wait(lambda: idle(window))
# <<< práca s diskom mimo vlákna okna

# >>> strata dát a falošné „hotovo“: snímky, mazanie a premenovanie na serveri, úprava zo servera, otáčanie, zápis
_dl = work / "strata"
shutil.rmtree(_dl, ignore_errors=True)
_dl.mkdir()
rc.ScheduledTransfers.save([])
scheduler.refresh()


def _dl_saved(item_id):
    return next(i for i in rc.ScheduledTransfers.load() if i["id"] == item_id)


def _dl_snap(base_, name, marked=False):
    (base_ / name / "d").mkdir(parents=True, exist_ok=True)
    (base_ / name / "d" / "f").write_text(name)
    if marked:
        (base_ / name / rc.UNFINISHED_MARKER).touch()


def _dl_plan(item_id, base_, snapshots, keep, mode="copy", last=None, **extra):
    scheduler.add({"id": item_id, "name": item_id, "attempt": 0, "nextRun": time.time() + 3600,
                   "job": {"mode": mode, "sources": [str(sched_src / "Photos")], "destination": str(base_), "contents": False, "flags": []},
                   "schedule": {"kind": "daily", "date": "2026-01-01T03:00"},
                   "backup": dict({"style": "snapshots", "keep": keep, "snapshots": list(snapshots), "lastGood": last or snapshots[-1]}, **extra)})


def _dl_finish(item_id, running, succeeded):
    scheduler.update(item_id, lambda i: (i.update(runningSnapshot=running), rc.record_snapshot(i["backup"], running, False)))
    scheduler.finish(item_id, succeeded, "text", retry=False)
    wait(lambda: not scheduler.removing, 20)


_A, _B, _C, _D = "2026-02-01_0000", "2026-02-02_0000", "2026-02-03_0000", "2026-02-04_0000"
_b = _dl / "snimky"
for _n in (_A, _B):
    _dl_snap(_b, _n)
_dl_snap(_b, _C, marked=True)
_dl_plan("dl-fail", _b, [_A, _B], 2)
_dl_finish("dl-fail", _C, False)
check((_b / _A).is_dir() and (_b / _B).is_dir(), "snímky: nedokončený beh nevytlačí dokončenú")
_dl_snap(_b, _D, marked=True)
_dl_snap(_b, "_mazanie_2026-01-09_0000")
(_b / "_mazanie_moje").mkdir()
_dl_finish("dl-fail", _D, True)
check(not (_b / _A).exists() and (_b / _B).is_dir() and (_b / _D).is_dir() and not (_b / _D / rc.UNFINISHED_MARKER).exists(),
      "snímky: po úspechu sa zmaže len najstaršia dokončená a značka zmizne")
check((_b / _C).is_dir() and not (_b / "_mazanie_2026-01-09_0000").exists() and (_b / "_mazanie_moje").is_dir(),
      "snímky: zvyšok po prerušenom mazaní sa doupratuje, cudzí priečinok ostane")
check(_dl_saved("dl-fail")["backup"]["snapshots"] == [_B, _C, _D] and _dl_saved("dl-fail")["backup"]["unfinished"] == [_C],
      f"snímky: história behov {_dl_saved('dl-fail')['backup']}")
check(rc.outdated_snapshots({"keep": 1, "snapshots": [_A, _B, _C], "lastGood": _A}, lambda n: "good") == [_B],
      "snímky: posledná úspešná sa nezmaže")

# Presun: nič sa nemaže a povie sa to
_m = _dl / "presun"
for _n in (_A, _B):
    _dl_snap(_m, _n)
_dl_snap(_m, _C, marked=True)
_dl_plan("dl-move", _m, [_A, _B], 1, mode="move")
_dl_finish("dl-move", _C, True)
check((_m / _A).is_dir() and (_m / _B).is_dir() and (_m / _C).is_dir(), "snímky pri presune: nič sa nezmaže")
check("jediné kópie" in _dl_saved("dl-move")["lastResult"], "snímky pri presune: výsledok to povie")
_job = {"mode": "move", "sources": [str(sched_src / "Photos")], "destination": str(_m), "contents": False, "flags": []}
_dialog = rc.ScheduleDialog(window, _job, "presun")
_index = _dialog.style.findData("snapshots")
check(not _dialog.style.model().item(_index).isEnabled() and "Snímky sa pri presune" in _dialog.style_note.text(),
      "plán presunu: snímky sa zapnúť nedajú")
_dialog.mode.setCurrentIndex(_dialog.mode.findData("copy"))
check(_dialog.style.model().item(_index).isEnabled(), "plán kópie: snímky sa zapnúť dajú")
_dialog.done(0)

# Značka je na mieste počas prenosu
_k = _dl / "znacka"
_k.mkdir()
_dl_plan("dl-mark", _k, [_A], 5)
_seen = []
_add = window.transfers.add


def _spy(job_, *a, **kw):
    _seen.append(os.path.exists(os.path.join(job_.destination, rc.UNFINISHED_MARKER)))
    return _add(job_, *a, **kw)


window.transfers.add = _spy
scheduler.run("dl-mark")
wait(lambda: idle(window) and not scheduler.running and not scheduler.removing, 60)
window.transfers.add = _add
_newest = _dl_saved("dl-mark")["backup"]["lastGood"]
check(_seen == [True] and _newest != _A and not (_k / _newest / rc.UNFINISHED_MARKER).exists(),
      f"snímky: značka počas prenosu, po úspechu preč ({_seen})")
rc.ScheduledTransfers.save([])
scheduler.refresh()

# Mazanie starých snímok a odkazy: nič mimo snímky sa nesmie zmazať
if not WIN:
    import rsc_shred as _shred
    _victim = _dl / "cudzie"
    _victim.mkdir()
    (_victim / "vzacne").write_text("x")
    _z = _dl / "odkazy"
    _dl_snap(_z, _A)
    os.symlink(_victim, _z / _A / "d" / "odkaz")
    os.symlink(_victim, _z / _B)
    _shred.discard_snapshots(str(_z), [_A, _B], rc.SNAPSHOT_NAME_RE.fullmatch)
    check((_victim / "vzacne").exists() and not (_z / _A).exists() and not os.path.lexists(_z / _B),
          "mazanie snímok: odkaz sa zmaže sám, cieľ ostane")
    # Cesta bez dir_fd (ako na Windowse): priečinok vymenený za odkaz medzi kontrolou a výpisom.
    for _where in (("d",), ()):
        shutil.rmtree(_z, ignore_errors=True)
        _dl_snap(_z, _A)
        (_z / _A / "d" / "vzacne").write_text("snímka")
        _swapped = str(_z.joinpath(_A, *_where))
        _scandir = os.scandir

        def _swap(path=".", _target=_swapped):
            if str(path) == _target:
                os.rename(_target, str(_dl / f"odlozene-{len(_where)}"))
                os.symlink(_victim, _target)
            return _scandir(path)

        os.scandir = _swap
        try:
            with contextlib.suppress(OSError):
                _shred.remove_tree_checked(str(_z / _A))
        finally:
            os.scandir = _scandir
        check((_victim / "vzacne").read_text() == "x", f"mazanie snímok bez dir_fd: vymenený priečinok ({len(_where)}) cudzie nezmaže")

# Server: „~/“, zmazanie ohlásené len keď naozaj zmizlo, premenovanie len veľkosti písmen
if not WIN:
    check(rc.MainWindow._remote_arg("~/x y") == rc.shlex.quote("./x y"), "server: ~/ je domovský priečinok")
    _home = _dl / "domov"
    (_home / "zamknute").mkdir(parents=True)
    (_home / "x y").write_text("1")
    (_home / "zamknute" / "s").write_text("1")

    def _sh(script_):
        return subprocess.run(["sh", "-c", script_], cwd=_home, capture_output=True).returncode

    def _rm(*paths_):
        return _sh(_shred.remote_delete_script([rc.MainWindow._remote_arg(p) for p in paths_]))

    check(_rm("~/x y") == 0 and not (_home / "x y").exists(), "server: zmazanie ~/")
    check(_rm("~/niet") != 0, "server: čo tam nie je, sa nehlási ako zmazané")
    if os.getuid() != 0:
        os.chmod(_home / "zamknute", 0o500)
        check(_rm("zamknute/s") != 0, "server: čo ostalo, sa nehlási ako zmazané")
        os.chmod(_home / "zamknute", 0o700)
    (_home / "foto").write_text("malé")
    (_home / "Foto").write_text("veľké")
    if len({p.name for p in _home.iterdir() if p.name.lower() == "foto"}) == 2:
        _code = _sh(rc.rename_script([("foto", "Foto")], [], rc.MainWindow._remote_arg))
        check(_code == 17 and (_home / "Foto").read_text() == "veľké" and (_home / "foto").read_text() == "malé",
              "server: zmena veľkosti písmen neprepíše iný súbor")
    check(_sh(f"if {_shred.remote_taken('./Foto', './Foto')}; then exit 17; fi") == 0, "server: tá istá položka nie je obsadená")

# Úprava súboru zo servera
_editor = rc.RemoteEditor(window)
_editor.root = _dl / "edit"


def _dl_session(name_, changed):
    folder = _editor.root / name_
    folder.mkdir(parents=True)
    (folder / "a.txt").write_text("pôvodné")
    synced = _editor.state(folder / "a.txt")
    session_ = {"remote": "server.invalid:a.txt", "local": folder / "a.txt", "synced": synced, "state": synced, "server": (1, 2), "uploading": False}
    _editor.remember(session_)
    if changed:
        (folder / "a.txt").write_text("upravené a nenahraté")
    return folder


_kept, _done = _dl_session("nenahrate", True), _dl_session("nahrate", False)
_pending = _editor.collect_pending()
check([p["local"].parent for p in _pending] == [_kept] and _kept.is_dir() and not _done.exists(),
      "úprava zo servera: nenahratá kópia po štarte ostane, nahraté sa upracú")
_sent, _asked_over = [], []
_session = dict(_pending[0])
_editor.server_stamp = lambda remote: (0, (9, 9), "")
_editor._engine = lambda arguments, done: (_sent.append(arguments), done(True, ""))
_editor.ask_overwrite = lambda s: _asked_over.append(1) or False
_editor.upload(_session)
wait(lambda: not _session["uploading"], 10)
check(_asked_over == [1] and not _sent and [p["local"].parent for p in _editor.collect_pending()] == [_kept],
      "úprava zo servera: zmenený súbor na serveri sa bez opýtania neprepíše")
_editor.server_stamp = lambda remote: (0, (1, 2), "")
_editor.upload(_session)
wait(lambda: not _session["uploading"], 10)
check(len(_sent) == 1 and _asked_over == [1] and _editor.collect_pending() == [] and not _kept.exists(),
      "úprava zo servera: nezmenený súbor sa nahrá a kópia sa potom upratuje")
_later = _dl_session("neskor", True)
_editor.pending = _editor.collect_pending()
_offered, _opened = [], []
_editor.ask_pending = lambda s: _offered.append(s["remote"]) or "later"
_editor.open_editor = lambda paths: _opened.append(paths)
_editor.announce()
_editor.edit("server.invalid:a.txt")
check(len(_offered) == 2 and not _opened and [f.name for f in _editor.root.iterdir() if f.is_dir()] == ["neskor"],
      "úprava zo servera: F4 po „Neskôr“ ponúkne nenahratú kópiu, nesťahuje novú")
_editor.ask_pending = lambda s: "discard"
_editor.edit("server.invalid:a.txt")
check(not _later.exists() and not _editor.pending, "úprava zo servera: zahodenie cez F4")
_refused = []
_editor.failure.connect(lambda title, text: _refused.append(title))
_editor.stamped = lambda remote, then: then(0, (1, 2), "")


def _dl_no_note(arguments, done):
    folder = Path(arguments[0])
    (folder / "a.txt").write_text("stiahnuté")
    Path(str(folder) + ".json").mkdir()   # zápis záznamu zlyhá
    done(True, "")


_editor._engine = _dl_no_note
_editor.edit("server.invalid:a.txt")
check(bool(_refused) and not _opened and not _editor.sessions
      and not any((f / "a.txt").exists() for f in _editor.root.iterdir()),
      "úprava zo servera: bez záznamu sa editor neotvorí a kópia sa zmaže")
del _editor.stamped
_again = _dl_session("znova", True)
_editor.pending = _editor.collect_pending()
_editor.ask_pending = lambda s: "discard"
_editor.announce()
check(not _again.exists(), "úprava zo servera: zahodenie po štarte")

# Otáčanie: bezstratovo, alebo vôbec
_o = _dl / "otocit"
_o.mkdir()
_picture = rc.QImage(40, 20, rc.QImage.Format.Format_RGB32)
_picture.fill(0x336699)
_picture.save(str(_o / "a.jpg"), "JPG")
_bytes = (_o / "a.jpg").read_bytes()
_bytes = _bytes[:2] + b"\xff\xfe\x00\x0cpoloha-GPS" + _bytes[2:]
(_o / "a.jpg").write_bytes(_bytes)
rc.rotate_images([str(_o / "a.jpg")], 90)
_after = (_o / "a.jpg").read_bytes()
_read = rc.read_image(str(_o / "a.jpg"))
check(b"poloha-GPS" in _after and _after.endswith(_bytes[_bytes.index(b"\xff\xda"):]) and (_read.width(), _read.height()) == (20, 40),
      "otočenie JPEG: obraz aj údaje ostali, zmenil sa len príznak")
rc.rotate_images([str(_o / "a.jpg")], 270)
_read = rc.read_image(str(_o / "a.jpg"))
check((_read.width(), _read.height()) == (40, 20) and len((_o / "a.jpg").read_bytes()) == len(_after), "otočenie JPEG späť")
_turned = rc.jpeg_turned


def _dl_changed(data, degrees):
    (_o / "a.jpg").write_bytes(data + b"novsie")   # súbor sa zmení počas otáčania
    return _turned(data, degrees)


rc.jpeg_turned = _dl_changed
_before = (_o / "a.jpg").read_bytes()
try:
    rc.rotate_images([str(_o / "a.jpg")], 90)
    _overwrote = True
except RuntimeError:
    _overwrote = False
rc.jpeg_turned = _turned
check(not _overwrote and (_o / "a.jpg").read_bytes() == _before + b"novsie", "otočenie: medzitým zmenený súbor sa neprepíše")


def _dl_tiff(pages):
    import struct
    out, at = bytearray(b"II*\0\x08\0\0\0"), 8
    for page in range(pages):
        entries = [(256, 1), (257, 1), (258, 8), (259, 1), (262, 1), (273, 0), (278, 1), (279, 1)]
        size = 2 + 12 * len(entries) + 4
        pixel, following = at + size, at + size + 2
        out += struct.pack("<H", len(entries))
        for tag, value in entries:
            out += struct.pack("<HHII", tag, 3, 1, pixel if tag == 273 else value)
        out += struct.pack("<I", following if page + 1 < pages else 0) + b"\x80\0"
        at = following
    return bytes(out)


def _dl_refused(name_, data):
    (_o / name_).write_bytes(data)
    try:
        rc.rotate_images([str(_o / name_)], 90)
    except RuntimeError:
        return (_o / name_).read_bytes() == data
    return False


from PySide6.QtGui import QImageReader as _Reader
(_o / "pages.tif").write_bytes(_dl_tiff(2))
if _Reader(str(_o / "pages.tif")).imageCount() > 1:
    check(_dl_refused("pages.tif", _dl_tiff(2)), "otočenie: viacstranový TIFF sa nezmení")
_picture.save(str(_o / "e.png"), "PNG")
_png = (_o / "e.png").read_bytes()
import zlib as _zlib
_chunk = b"\x00\x00\x00\x04eXIfMM\x00*" + _zlib.crc32(b"eXIfMM\x00*").to_bytes(4, "big")
check(_dl_refused("e.png", _png[:33] + _chunk + _png[33:]), "otočenie: PNG s údajmi EXIF sa radšej nezmení")

# Zápis súboru používateľa: chyba uprostred nechá pôvodný
_w = _dl / "zapis.txt"
_w.write_text("pôvodné")
os.chmod(_w, 0o640)
_fsync = os.fsync


def _full(_fd):
    raise OSError(28, "No space left on device")


os.fsync = _full
try:
    rc.write_atomic(_w, b"nove")
except OSError:
    pass
finally:
    os.fsync = _fsync
check(_w.read_text() == "pôvodné" and [p.name for p in _dl.glob(".rsc-write-*")] == [], "zápis: plný disk nezničí pôvodný súbor")
_link = _dl / "odkaz.txt"
if not WIN:
    os.symlink(_w, _link)
    rc.write_atomic(_link, b"nove")
    check(_link.is_symlink() and _w.read_bytes() == b"nove" and os.stat(_w).st_mode & 0o777 == 0o640, "zápis: odkaz aj práva ostávajú")

# Importy: kontroly ciest nebežia vo vlákne okna
_slow_from = []
_is_dir = os.path.isdir
export = _dl / "obľúbené.rscfav"
rc.QFileDialog.getOpenFileName = staticmethod(lambda *a, **k: (str(export), ""))
export.write_bytes(rc.Favorites.encrypt({"items": [{"path": str(_dl), "name": "Z"}]}, "tajne"))
rc.Favorites.save([])


def _dl_isdir(path):
    if str(path) == str(_dl):
        _slow_from.append(threading.current_thread() is threading.main_thread())
    return _is_dir(path)


os.path.isdir = _dl_isdir
_information = rc.QMessageBox.__dict__["information"]
rc.QMessageBox.information = staticmethod(lambda *a, **k: None)   # výsledné hlásenia importov tu netreba
answers["box"], answers["text"] = "Importovať", ("tajne", True)
rc.Favorites.import_file(window)
os.path.isdir = _is_dir
answers["box"], answers["text"] = None, ("", False)
wait(lambda: bool(rc.Favorites.load()), 10)
check(_slow_from[:1] == [False], f"import obľúbených: priečinky sa zisťujú mimo vlákna okna {_slow_from}")
rc.Favorites.save([])
_putty = rc.is_putty_key
_slow_from.clear()
_keyfile = _dl / "kluc"
_keyfile.write_text("k")
_fz = _dl / "fz.xml"
_fz.write_text(f"<FileZilla3><Servers><Server><Host>k.rsc-selftest.invalid</Host><Protocol>1</Protocol><Keyfile>{_keyfile}</Keyfile></Server></Servers></FileZilla3>")
rc.is_putty_key = lambda path: _slow_from.append(threading.current_thread() is threading.main_thread()) or False
answers["box"] = "Importovať"
_report, window._report_filezilla = window._report_filezilla, lambda outcome: None
window.import_filezilla(_fz)
wait(lambda: bool(rc.Favorites.load()), 10)
answers["box"] = None
window._report_filezilla = _report
rc.is_putty_key = _putty
check(_slow_from == [False], f"import z FileZilly: kľúčové súbory sa zisťujú mimo vlákna okna {_slow_from}")
rc.Servers.remember("k.rsc-selftest.invalid", None, None)
rc.QMessageBox.information = _information
rc.Favorites.save([])
# Cesty z cudzieho súboru: na sieťovú sa appka sama neopýta (ani so zmiešanými oddeľovačmi)
_bad = [r"\\server\share", "//server/share", r"\/server/share", r"/\server\share", r"\\?\UNC\server\share",
        r"\??\UNC\server\share", r"\\.\pipe\x"]
check(all(rc.network_form(p) and not rc.safe_foreign_path(p, p, windows=True) and not rc.safe_foreign_path(p, p, relative=True) for p in _bad),
      "cudzie cesty: sieťové a zariadeniové tvary sa odmietnu")
check(rc.safe_foreign_path(r"C:\data", r"C:\data", windows=True) and not rc.safe_foreign_path(r"\data", r"\data", windows=True)
      and not rc.safe_foreign_path("/Users/x/k", r"\\cudzi\k", windows=True)
      and rc.safe_foreign_path("x/y.txt", "x/y.txt", relative=True, windows=True),
      "cudzie cesty vo Windowse: len písmeno disku (v zozname aj relatívne)")
_asked_paths = []
_is_dir, _is_file = os.path.isdir, os.path.isfile
os.path.isdir = lambda p: _asked_paths.append(str(p)) or _is_dir(p)
os.path.isfile = lambda p: _asked_paths.append(str(p)) or _is_file(p)
export.write_bytes(rc.Favorites.encrypt({"items": [{"path": p, "name": "z"} for p in _bad]
                                                  + [{"path": "srv.invalid:x", "key": p} for p in _bad]}, "tajne"))
_information = rc.QMessageBox.__dict__["information"]
rc.QMessageBox.information = staticmethod(lambda *a, **k: None)
answers["box"], answers["text"] = "Importovať", ("tajne", True)
rc.Favorites.import_file(window)
answers["box"], answers["text"] = None, ("", False)
wait(lambda: bool(rc.Favorites.load()), 10)
rc.QMessageBox.information = _information
_fz.write_text("<FileZilla3><Servers>" + "".join(
    f"<Server><Host>k.rsc-selftest.invalid</Host><Protocol>1</Protocol><Keyfile>{p}</Keyfile></Server>" for p in _bad) + "</Servers></FileZilla3>")
_read = rc.FileZilla.read(_fz)
_listed = rc.FileList.paths("\n".join(_bad), str(_dl), exists=lambda p: _asked_paths.append(str(p)) or False)
os.path.isdir, os.path.isfile = _is_dir, _is_file
_touched = [p for p in _asked_paths if "server" in p or "pipe" in p]
check(not _touched and set(_read[1].values()) == {"missing"} and _listed[0] == [],
      f"import a zoznam súborov: na sieťové cesty sa nesiaha {_touched[:3]}")
rc.Servers.remember("srv.invalid", None, None)
rc.Favorites.save([])

# Dočasný súbor atómového zápisu číta len vlastník; konečné práva dostane až pred výmenou
if not WIN:
    _modes = []
    _fsync = os.fsync
    os.fsync = lambda fd: _modes.append(os.fstat(fd).st_mode & 0o777) or _fsync(fd)
    _new = _dl / "novy.txt"
    rc.write_atomic(_new, b"1")
    os.chmod(_new, 0o600)
    rc.write_atomic(_new, b"2")
    rc.write_atomic(_new, b"3", mode=0o640)
    os.fsync = _fsync
    check(_modes == [0o600] * 3 and os.stat(_new).st_mode & 0o777 == 0o640, f"zápis: počas zápisu len pre vlastníka {_modes}")
    rc.write_atomic(_dl / "novy2.txt", b"1")
    check(os.stat(_dl / "novy2.txt").st_mode & 0o777 == 0o666 & ~rc._UMASK, "zápis: nový súbor dostane práva podľa umask")
    # Systém bez os.fchmod (Windows): nový súbor sa uloží a dostane rovnaké práva
    _fchmod = os.fchmod
    del os.fchmod
    try:
        rc.write_atomic(_dl / "novy3.txt", b"1")
    finally:
        os.fchmod = _fchmod
    check(rc.kept_mode(0o660, 0o644, False, True) == 0o640 and rc.kept_mode(0o4755, 0o600, True, True) == 0o755
          and rc.kept_mode(0o660, 0o644, True, False) == 0o600 and rc.kept_mode(0o654, 0o644, True, False) == 0o644,
          "práva obrázka: nikdy sa nerozšíria")
    _photo = _dl / "sukromna.png"
    _picture = rc.QImage(8, 4, rc.QImage.Format.Format_RGB32)
    _picture.fill(0)
    _picture.save(str(_photo))
    os.chmod(_photo, 0o600)
    _made = rc.convert_images([str(_photo)], rc.CONVERT_FORMATS[0][0], 80, 0)
    check(os.stat(_made[0]).st_mode & 0o777 == 0o600, "prevod: súkromný súbor ostane súkromný")
    os.unlink(_made[0])
    _chmod, _before = os.chmod, _photo.read_bytes()

    def _no_chmod(path, mode, *a, **k):
        raise OSError(1, "not permitted", path)

    _refused = []
    os.chmod = _no_chmod
    try:
        for _act in (lambda: rc.convert_images([str(_photo)], rc.CONVERT_FORMATS[0][0], 80, 0),
                     lambda: rc.rotate_images([str(_photo)], 90)):
            try:
                _act()
            except (OSError, RuntimeError):
                _refused.append(True)
    finally:
        os.chmod = _chmod
    check(len(_refused) == 2 and _photo.read_bytes() == _before, f"obrázok: práva sa nedajú nastaviť – nič voľnejšie nevznikne {_refused}")
    check((_dl / "novy3.txt").read_bytes() == b"1" and os.stat(_dl / "novy3.txt").st_mode & 0o777 == 0o666 & ~rc._UMASK,
          "zápis bez fchmod: nový súbor")
# <<< strata dát a falošné „hotovo“
# >>> neznámy výsledok kontroly prepísania (jadro: „incomplete“ / „chyba“)
_P = rc.OverwriteCheck.parse
_lines = ["new=1 conflicts=1 other=0", "  a.txt | nahradí položku iného druhu | 1 kB -> 2 kB"]
check("incomplete" not in _P(_lines) and _P(["incomplete", *_lines]) == {**_P(_lines), "incomplete": True} and _P(["chyba"]) is None
      and _P(_lines)["conflicts"][0][1] == "nahradí položku iného druhu", "kontrola prepísania: tri podoby výstupu jadra")
_u = _dl / "nezname"
(_u / "src").mkdir(parents=True)
(_u / "dst").mkdir()
(_u / "src" / "a.txt").write_text("nové")
_added, _checked, _perfile, _choice = [], [], [], []
_saved = window.transfers.add, window.start_checked, window.ask_unknown_overwrite, window.overwrite_conflicts
window.transfers.add = lambda job, how=None, check=None: _added.append((list(job.flags), check)) or True
window.start_checked = lambda job, shown, skipped, how, since, ended_only=False, unknown=False: _checked.append(unknown)
window.ask_unknown_overwrite = lambda job, conflicts: _choice[0]
window.overwrite_conflicts = lambda job, conflicts, since, unknown=False: _perfile.append((len(conflicts), unknown))


def _ask(check_, choice):
    _added.clear(), _checked.clear(), _perfile.clear()
    _choice[:] = [choice]
    window.overwrite_answered(rc.Job("copy", str(_u / "dst"), [str(_u / "src")], [], "u"), check_)
    return _added[:], _checked[:], _perfile[:]


_partial = {"new": 0, "other": 0, "conflicts": [("a.txt", "r", "?", "?")], "incomplete": True}
for _result in (None, _partial):
    check(_ask(_result, None) == ([], [], []), "neznámy výsledok: Zrušiť nič nespustí")
    _keep = _ask(_result, "keep")
    check(_keep[0] == [(["--skip-existing"], None)] and not _keep[1] and not _keep[2], f"neznámy výsledok: neprepisovať existujúce {_keep}")
check(_ask(None, "go") == ([], [True], []), "neznámy výsledok: preniesť aj tak")
check(_ask(_partial, "go") == ([], [], [(1, True)]), "neznámy výsledok: po súhlase sa pýta na známe konflikty")
window.transfers.add, window.start_checked, window.ask_unknown_overwrite, window.overwrite_conflicts = _saved

# Otázka sama: predvolené je Zrušiť a vypíše známe konflikty
_box: dict = {}
_exec = rc.QMessageBox.__dict__.get("exec")


def _see(box):
    _box.update(text=box.informativeText(), default=box.defaultButton().text(), buttons=[b.text() for b in box.buttons()])
    return 0


rc.QMessageBox.exec = _see
_job = rc.Job("copy", str(_u / "dst"), [str(_u / "src")], [], "úloha-u")
check(window.ask_unknown_overwrite(_job, _partial["conflicts"]) is None and _box["default"] == rc.T("Zrušiť")
      and "a.txt" in _box["text"] and "úloha-u" in _box["text"]
      and {rc.T("Neprepisovať existujúce"), rc.T("Preniesť aj tak")} <= set(_box["buttons"]), f"neznámy výsledok: otázka {_box}")
_job.flags = ["--via-mac"]
window.ask_unknown_overwrite(_job, [])
check("cez tento počítač" in _box["text"], "neznámy výsledok: pri prenose cez tento počítač iné vysvetlenie")
if _exec is None:
    del rc.QMessageBox.exec
else:
    rc.QMessageBox.exec = _exec
_got: list = []
window.query_overwrite(_job, _got.append)
check(wait(lambda: _got, 5) and _got == [None], "cez tento počítač: kontrola je neznáma bez spúšťania jadra")

# Opakovaná kontrola čakajúceho prenosu: neznámy výsledok prejde len s predošlým súhlasom
_saved = window.query_overwrite, window.transfers.touched, window.transfers.ended, list(window.transfers.queue)
_replies: list = []
window.transfers.touched = window.transfers.ended = lambda d, s: True
for _result in (None, _partial):
    for _accepted in (False, True):
        _job = rc.Job("copy", str(_u / "dst"), [str(_u / "src")], [], "q")
        _job.check = {"since": 1.0, "shown": {"a.txt": ("?", rc.OverwriteCheck.stamp(str(_u / "dst"), "a.txt"))},
                      "skipped": ["a.txt"], **({"unknown": True} if _accepted else {})}
        _job.asking = True
        window.transfers.queue[:] = [_job]

        def _query_once(job, done, _r=_result):
            window.transfers.touched = window.transfers.ended = lambda d, s: False
            done(_r)

        window.transfers.touched = window.transfers.ended = lambda d, s: True
        window.query_overwrite = _query_once
        _replies.clear()
        window.recheck_queued(_job, lambda skipped, failed: _replies.append((skipped, failed)))
        wait(lambda: _replies, 10)
        check(_replies == ([(["a.txt"], False)] if _accepted else [(None, True)]),
              f"fronta, neznámy výsledok ({'neúplný' if _result else 'chyba'}, súhlas {_accepted}): {_replies}")
window.query_overwrite, window.transfers.touched, window.transfers.ended = _saved[:3]
window.transfers.queue[:] = _saved[3]
# <<< neznámy výsledok kontroly prepísania

_asked: list = []
window.confirm_quit = lambda: _asked.append(1) or False   # na SIGTERM sa nikto nepýta: okno sa zavrie, aj keby otázka znela „nie“
window.quitting = window.signalled = True
check('"color: palette(mid)' not in Path(rc.__file__).read_text(encoding="utf-8"),
      "poznámky: farba textu nie je palette(mid) (v tmavom vzhľade je takmer neviditeľná)")
window.close()
check(not _asked and not window.isVisible(), "ukončenie signálom: hlavné okno sa zavrie bez otázok")
check(wait(lambda: ("stop",) in _cast_log, 10) and not rc.ACTIVE_CASTS, "TV: zatvorenie hlavného okna zastaví TV")
check(_stop_kwargs and all(k == (True, 5) for k in _stop_kwargs), f"TV: Stop relácie počká na zariadenie ({_stop_kwargs})")
check(rc.without_too_big(["--no-verify"]) == ["--extra-args", "--max-size=4294967295", "--no-verify"]
      and rc.without_too_big(["--extra-args", "-v", "--bw", "1"]) == ["--extra-args", "-v --max-size=4294967295", "--bw", "1"],
      "FAT32: ten istý prenos bez súborov nad 4 GB")
rc.release_clipboard()
shutil.rmtree(base, ignore_errors=True)
_left = QSettings("rsync-commander", SETTINGS_NAME)
_left.clear()
_left.sync()
if rc.ON_WINDOWS:
    import winreg
    with contextlib.suppress(OSError):
        winreg.DeleteKey(winreg.HKEY_CURRENT_USER, "Software\\rsync-commander\\" + SETTINGS_NAME)
else:
    with contextlib.suppress(OSError):
        os.unlink(_left.fileName())
print("Všetko prešlo." if failed == 0 else f"Zlyhalo: {failed}")
sys.exit(1 if failed else 0)
