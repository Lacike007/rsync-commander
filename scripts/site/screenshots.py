#!/usr/bin/env python3
"""Snímky obrazovky Qt okna pre README a web (docs/screenshots/<jazyk>/*.png) s ukážkovými dátami.

Beží v kontajneri, ktorý pripraví scripts/site/screenshots.sh (ukážkový používateľ „anna“, žiadne skutočné cesty
ani mená). Ručne:  RSYNCCOMMANDER_LANG=en QT_QPA_PLATFORM=offscreen python3 screenshots.py <appka> <výstup>
kde <appka> je priečinok s rsync_commander.py (napr. /usr/lib/rsync-commander z balíka .deb).

Odpovede AI sú vymyslené ukážky – nič sa nikam neposiela (sieť v kontajneri je vypnutá).
"""
import os
import sys
import time
from pathlib import Path

APP, OUT = Path(sys.argv[1]), Path(sys.argv[2])
OUT.mkdir(parents=True, exist_ok=True)
LANG = os.environ.get("RSYNCCOMMANDER_LANG", "en")
EN = LANG == "en"
sys.path.insert(0, str(APP))

HOME = Path.home()
PICS = HOME / "Pictures" / "Iceland 2026"
BACKUP = Path("/mnt/backup/Pictures/Iceland 2026")


def fill(path: Path, size: int, stamp: float | None = None) -> None:
    """Súbor so skutočnou veľkosťou na disku (Čo zaberá miesto počíta obsadené bloky) a jedinečným obsahom."""
    head = (str(path) + "\n").encode()
    with open(path, "wb") as handle:
        handle.write(head)
        handle.write(b"\x00" * max(0, size - len(head)))
    if stamp:
        os.utime(path, (stamp, stamp))


def demo_files() -> None:
    """Ukážkové priečinky: fotky z dovolenky, dokumenty, záloha na externom disku (riedke súbory, nič veľké)."""
    day = 24 * 3600
    base = time.mktime((2026, 9, 24, 16, 12, 0, 0, 0, -1))
    sizes = [4.4, 4.4, 4.7, 3.2, 4.8, 4.6, 4.3, 4.4, 3.8, 4.6, 4.4, 4.4, 3.8, 2.8]
    for folder in (PICS, BACKUP):
        folder.mkdir(parents=True, exist_ok=True)
    for number, size in enumerate(sizes, start=1):
        name = f"IMG_{4000 + number}.jpg"
        stamp = base + number * 1380 + (day if number > 9 else 0)   # 24. a 25. septembra, pár minút po sebe
        for folder in (PICS, BACKUP) if number <= 9 else (PICS,):
            fill(folder / name, int(size * 1024 * 1024), stamp)
            # Záloha je presná kópia (rovnaký obsah ako originál).
            if folder == BACKUP:
                (folder / name).write_bytes((PICS / name).read_bytes())
                os.utime(folder / name, (stamp, stamp))
    docs = HOME / "Documents"
    docs.mkdir(exist_ok=True)
    for name, size in (("Invoice 2026-11.pdf", 182_000), ("Lease agreement.pdf", 1_240_000), ("Budget 2027.xlsx", 64_000),
                       ("Trip plan.docx", 38_000), ("Notes.txt", 2_400)):
        fill(docs / name, size, base - 30 * day)
    for folder, files in (("Downloads", 6), ("Music", 4), ("Projects", 3), ("Desktop", 2)):
        (HOME / folder).mkdir(exist_ok=True)
        for number in range(files):
            fill(HOME / folder / f"file-{number + 1}.bin", 1_000_000 * (number + 1) * (5 if folder == "Downloads" else 2),
                 base - number * day)
    # Duplicity: tá istá fotka dvakrát, obrázok na ploche aj v Obrázkoch.
    dup = (HOME / "Downloads" / "IMG_4003 (1).jpg")
    dup.write_bytes((PICS / "IMG_4003.jpg").read_bytes())
    os.utime(dup, (base + 3 * 1380, base + 3 * 1380))
    for path in (HOME / "Pictures" / "sunset.png", HOME / "Desktop" / "sunset copy.png"):
        path.write_bytes(b"\x89PNG" + b"s" * 900_000)
        os.utime(path, (base - 5 * day, base - 5 * day))


demo_files()

from PySide6.QtCore import QEventLoop, QTimer  # noqa: E402
from PySide6.QtGui import QPainter  # noqa: E402
from PySide6.QtWidgets import QApplication, QDialog, QMenu  # noqa: E402

import rsync_commander as rc  # noqa: E402

app = QApplication(sys.argv)
app.setStyleSheet("QMenuBar { color: palette(window-text); }")   # offscreen kreslí text ponuky tmavý
rc.Secrets.get = staticmethod(lambda account: "demo-key" if account.startswith("ai-api:") else None)
for key, value in (("aiApiEnabled", True), ("aiApiProvider", "anthropic")):
    rc.Prefs.set(key, value)


def settle(ms: int = 400) -> None:
    for _ in range(3):
        app.processEvents()
    loop = QEventLoop()
    QTimer.singleShot(ms, loop.quit)
    loop.exec()
    app.processEvents()


def save(image, name: str) -> None:
    if image.isNull() or not image.save(str(OUT / f"{name}.png")):
        raise SystemExit(f"cannot save {name}")
    print(f"ok {name} ({image.width()}x{image.height()})", flush=True)


# Dialógy otvárané cez exec(): ukázať, počkať, odfotiť, zavrieť.
pending: dict = {}


def fake_exec(self) -> int:
    name, wait, prepare = pending.pop("next", (None, 0, None))
    self.show()
    settle(wait or 600)
    if prepare:
        prepare(self)
        settle(300)
    if name:
        save(self.grab(), name)
    self.close()
    return 0


QDialog.exec = fake_exec

window = rc.MainWindow()
window.resize(1200, 820)
window.show()
settle(800)


def main_window(select: set[str]) -> None:
    window.left.navigate(str(PICS), select)
    window.right.navigate(str(BACKUP))
    window.left.table.setFocus()
    settle(900)


def with_menu(menu: QMenu, name: str) -> None:
    """Okno s otvorenou ponukou (offscreen: ponuka je samostatné okno, zložíme obe do jedného obrázka)."""
    bar = window.menuBar()
    action = menu.menuAction()
    spot = bar.actionGeometry(action).bottomLeft()
    menu.popup(bar.mapToGlobal(spot))
    settle(500)
    image = window.grab()
    painter = QPainter(image)
    painter.drawPixmap(bar.mapTo(window, spot), menu.grab())
    painter.end()
    menu.hide()
    settle(200)
    save(image, name)


SELECTED = {f"IMG_{n}.jpg" for n in range(4010, 4015)}
main_window(SELECTED)
save(window.grab(), "main")
with_menu(window.tools_menu, "tools")
with_menu(window.ai_menu, "ai-menu")

# Čo s označenými? (AI) – návrh krokov, ako by ho vrátila AI (ukážka, nič sa neodoslalo).
paths = [str(PICS / name) for name in sorted(SELECTED)]
plan = rc.AIPlanDialog(window, paths, str(BACKUP))
plan.hint.setText("Get these ready to send to a customer" if EN else "Priprav to na odoslanie zákazníkovi")
Step = rc.AIPlan.Step
plan.show_steps([
    Step("folder", (0, 1, 2, 3, 4), "For the customer" if EN else "Pre zákazníka",
         "Keeps the chosen photos together" if EN else "Vybrané fotky budú spolu"),
    Step("jpeg", (0, 1, 2, 3, 4), "", "Smaller copies that fit in an e-mail" if EN else "Menšie kópie, ktoré sa zmestia do e-mailu"),
    Step("zip", (0, 1, 2, 3, 4), "", "One attachment instead of five" if EN else "Jedna príloha namiesto piatich"),
    Step("copy_other", (0, 1, 2, 3, 4), "", "Backup on the external disk" if EN else "Záloha na externom disku"),
])
plan.resize(820, 460)
plan.show()
settle(600)
plan.suggest.setFocus()
plan.hint.deselect()
settle(200)
save(plan.grab(), "ai-plan")
plan.close()

# Odpoveď AI priamo v appke (vlastný API kľúč).
question = ("Which of these photos are worth keeping, and how should I name the folder?" if EN else
            "Ktoré z týchto fotiek stojí za to nechať a ako pomenovať priečinok?")
answer_text = (
    "All five are from the same evening at Jökulsárlón (24–25 September), judging by the names and dates.\n\n"
    "• IMG_4010 – IMG_4013 are a burst of four shots; keep the sharpest one and the widest one.\n"
    "• IMG_4014 is smaller (2.8 MB), probably cropped or edited – keep it as a separate version.\n\n"
    "Folder name: \"2026-09 Iceland – Jökulsárlón\". Dates first sort well in any file manager.\n\n"
    "Tip: verify the backup copy on /mnt/backup with checksums before you delete anything from the card."
    if EN else
    "Podľa mien a dátumov je všetkých päť z toho istého večera pri Jökulsárlóne (24. – 25. septembra).\n\n"
    "• IMG_4010 – IMG_4013 sú štyri zábery za sebou; nechajte najostrejší a najširší.\n"
    "• IMG_4014 je menší (2,8 MB), asi orezaný alebo upravený – nechajte ho ako samostatnú verziu.\n\n"
    "Názov priečinka: „2026-09 Island – Jökulsárlón“. Dátum na začiatku sa dobre radí v každom správcovi súborov.\n\n"
    "Tip: pred mazaním z karty overte zálohu na /mnt/backup kontrolnými súčtami.")
answer = rc.AIAnswerDialog(window, question, paths, str(PICS), note=(
    "Only the question and the file names were sent to api.anthropic.com." if EN else
    "Do api.anthropic.com išla len otázka a mená súborov."))
answer.answer.setStyleSheet("")
answer.answer.setPlainText(answer_text)
answer.stop_button.hide()
answer.status.setText(rc.T("Hotovo"))
answer.show()
settle(600)
save(answer.grab(), "ai-answer")
answer.close()

# Nastavenia → AI → AI s kľúčom (vlastný kľúč, služby) a MCP (Claude Desktop a Claude Code)
pending["next"] = ("settings-ai", 700, None)
rc.SettingsDialog(window, "aiapi").exec()
pending["next"] = ("settings-mcp", 700, lambda dialog: dialog.ai_tabs.setCurrentWidget(dialog.mcp_tab))
rc.SettingsDialog(window, "aiapi").exec()

# Nástroje
window.right.navigate(str(BACKUP))
pending["next"] = ("compare", 2500, lambda dialog: dialog.resize(1000, 540))
window.compare_folders()
window.left.navigate(str(HOME))
settle(500)
pending["next"] = ("space", 2500, None)
window.space_usage()
pending["next"] = ("duplicates", 3000, None)
window.find_duplicates()
pending["next"] = ("serial", 800, None)
window.serial_console()
print("done", flush=True)
