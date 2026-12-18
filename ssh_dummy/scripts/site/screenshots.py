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

# Ukážkové texty (požiadavka, návrh krokov a odpoveď AI sú vymyslené) v jazyku snímok.
DEMO = {
    "en": {
        "hint": "Get these ready to send to a customer", "folder": "For the customer",
        "why_folder": "Keeps the chosen photos together", "why_jpeg": "Smaller copies that fit in an e-mail",
        "why_zip": "One attachment instead of five", "why_copy": "Backup on the external disk",
        "question": "Which of these photos are worth keeping, and how should I name the folder?",
        "answer": "All five are from the same evening at Jökulsárlón (24–25 September), judging by the names and dates.\n\n"
                  "• IMG_4010 – IMG_4013 are a burst of four shots; keep the sharpest one and the widest one.\n"
                  "• IMG_4014 is smaller (2.8 MB), probably cropped or edited – keep it as a separate version.\n\n"
                  "Folder name: \"2026-09 Iceland – Jökulsárlón\". Dates first sort well in any file manager.\n\n"
                  "Tip: verify the backup copy on /mnt/backup with checksums before you delete anything from the card.",
        "note": "Only the question and the file names were sent to api.anthropic.com.",
    },
    "sk": {
        "hint": "Priprav to na odoslanie zákazníkovi", "folder": "Pre zákazníka",
        "why_folder": "Vybrané fotky budú spolu", "why_jpeg": "Menšie kópie, ktoré sa zmestia do e-mailu",
        "why_zip": "Jedna príloha namiesto piatich", "why_copy": "Záloha na externom disku",
        "question": "Ktoré z týchto fotiek stojí za to nechať a ako pomenovať priečinok?",
        "answer": "Podľa mien a dátumov je všetkých päť z toho istého večera pri Jökulsárlóne (24. – 25. septembra).\n\n"
                  "• IMG_4010 – IMG_4013 sú štyri zábery za sebou; nechajte najostrejší a najširší.\n"
                  "• IMG_4014 je menší (2,8 MB), asi orezaný alebo upravený – nechajte ho ako samostatnú verziu.\n\n"
                  "Názov priečinka: „2026-09 Island – Jökulsárlón“. Dátum na začiatku sa dobre radí v každom správcovi súborov.\n\n"
                  "Tip: pred mazaním z karty overte zálohu na /mnt/backup kontrolnými súčtami.",
        "note": "Do api.anthropic.com išla len otázka a mená súborov.",
    },
    "cs": {
        "hint": "Připrav to k odeslání zákazníkovi", "folder": "Pro zákazníka",
        "why_folder": "Vybrané fotky budou pohromadě", "why_jpeg": "Menší kopie, které se vejdou do e-mailu",
        "why_zip": "Jedna příloha místo pěti", "why_copy": "Záloha na externím disku",
        "question": "Které z těchto fotek stojí za to nechat a jak pojmenovat složku?",
        "answer": "Podle názvů a dat je všech pět ze stejného večera u Jökulsárlónu (24.–25. září).\n\n"
                  "• IMG_4010 – IMG_4013 jsou čtyři snímky za sebou; nechte nejostřejší a nejširší.\n"
                  "• IMG_4014 je menší (2,8 MB), nejspíš oříznutý nebo upravený – nechte ho jako samostatnou verzi.\n\n"
                  "Název složky: „2026-09 Island – Jökulsárlón“. Datum na začátku se dobře řadí v každém správci souborů.\n\n"
                  "Tip: před mazáním z karty ověřte zálohu na /mnt/backup kontrolními součty.",
        "note": "Na api.anthropic.com se odeslala jen otázka a názvy souborů.",
    },
    "fr": {
        "hint": "Prépare ça pour l’envoyer à un client", "folder": "Pour le client",
        "why_folder": "Garde les photos choisies ensemble", "why_jpeg": "Copies plus petites qui passent par e-mail",
        "why_zip": "Une pièce jointe au lieu de cinq", "why_copy": "Sauvegarde sur le disque externe",
        "question": "Lesquelles de ces photos valent la peine d’être gardées, et comment nommer le dossier ?",
        "answer": "D’après les noms et les dates, les cinq viennent de la même soirée à Jökulsárlón (24–25 septembre).\n\n"
                  "• IMG_4010 – IMG_4013 forment une rafale de quatre photos ; gardez la plus nette et la plus large.\n"
                  "• IMG_4014 est plus petite (2,8 Mo), sans doute recadrée ou retouchée – gardez-la comme version à part.\n\n"
                  "Nom du dossier : « 2026-09 Islande – Jökulsárlón ». La date en tête se trie bien dans tout gestionnaire de fichiers.\n\n"
                  "Conseil : vérifiez la sauvegarde sur /mnt/backup par sommes de contrôle avant de supprimer quoi que ce soit de la carte.",
        "note": "Seuls la question et les noms de fichiers ont été envoyés à api.anthropic.com.",
    },
    "es": {
        "hint": "Prepara esto para enviarlo a un cliente", "folder": "Para el cliente",
        "why_folder": "Mantiene juntas las fotos elegidas", "why_jpeg": "Copias más pequeñas que caben en un correo",
        "why_zip": "Un adjunto en lugar de cinco", "why_copy": "Copia de seguridad en el disco externo",
        "question": "¿Cuáles de estas fotos merece la pena conservar y cómo llamo a la carpeta?",
        "answer": "Por los nombres y las fechas, las cinco son de la misma tarde en Jökulsárlón (24–25 de septiembre).\n\n"
                  "• IMG_4010 – IMG_4013 son una ráfaga de cuatro tomas; conserva la más nítida y la más amplia.\n"
                  "• IMG_4014 es más pequeña (2,8 MB), probablemente recortada o editada: consérvala como versión aparte.\n\n"
                  "Nombre de la carpeta: «2026-09 Islandia – Jökulsárlón». Con la fecha delante se ordena bien en cualquier gestor de archivos.\n\n"
                  "Consejo: verifica la copia en /mnt/backup con sumas de comprobación antes de borrar nada de la tarjeta.",
        "note": "A api.anthropic.com solo se enviaron la pregunta y los nombres de los archivos.",
    },
    "pl": {
        "hint": "Przygotuj to do wysłania klientowi", "folder": "Dla klienta",
        "why_folder": "Wybrane zdjęcia będą razem", "why_jpeg": "Mniejsze kopie, które zmieszczą się w e-mailu",
        "why_zip": "Jeden załącznik zamiast pięciu", "why_copy": "Kopia zapasowa na dysku zewnętrznym",
        "question": "Które z tych zdjęć warto zostawić i jak nazwać folder?",
        "answer": "Sądząc po nazwach i datach, wszystkie pięć pochodzi z tego samego wieczoru nad Jökulsárlón (24–25 września).\n\n"
                  "• IMG_4010 – IMG_4013 to seria czterech ujęć; zostaw najostrzejsze i najszersze.\n"
                  "• IMG_4014 jest mniejsze (2,8 MB), pewnie przycięte lub poprawione – zostaw je jako osobną wersję.\n\n"
                  "Nazwa folderu: „2026-09 Islandia – Jökulsárlón”. Data na początku dobrze się sortuje w każdym menedżerze plików.\n\n"
                  "Wskazówka: przed usunięciem czegokolwiek z karty sprawdź kopię na /mnt/backup sumami kontrolnymi.",
        "note": "Do api.anthropic.com wysłano tylko pytanie i nazwy plików.",
    },
}
D = DEMO.get(LANG, DEMO["en"])
sys.path.insert(0, str(APP))

HOME = Path.home()
PICS = HOME / "Pictures" / "Iceland 2026"
# Bez kontajnera (RSC_SHOTS_ROOT=/tmp/x, HOME=/tmp/x/home/anna): ukážkový strom je pod týmto priečinkom a na snímkach
# sa jeho predpona z textov odstráni, takže cesty vyzerajú rovnako ako v kontajneri (/home/anna, /mnt/backup).
SHOTS_ROOT = os.environ.get("RSC_SHOTS_ROOT", "").rstrip("/")
BACKUP = Path(SHOTS_ROOT + "/mnt/backup/Pictures/Iceland 2026")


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


def scrub() -> None:
    """Odstráni predponu RSC_SHOTS_ROOT z viditeľných textov (popisy, polia, tlačidlá, položky zoznamov a stromov)."""
    if not SHOTS_ROOT:
        return
    from PySide6.QtWidgets import (QAbstractButton, QComboBox, QLabel, QLineEdit, QListWidget, QPlainTextEdit,
                                   QTableWidget, QTextEdit, QTreeWidget, QTreeWidgetItemIterator)
    clean = lambda text: text.replace(SHOTS_ROOT, "")
    for widget in app.allWidgets():
        try:
            widget.blockSignals(True)
            if isinstance(widget, (QLabel, QLineEdit, QAbstractButton)) and SHOTS_ROOT in widget.text():
                widget.setText(clean(widget.text()))
            elif isinstance(widget, QComboBox):
                for row in range(widget.count()):
                    if SHOTS_ROOT in widget.itemText(row):
                        widget.setItemText(row, clean(widget.itemText(row)))
            elif isinstance(widget, (QPlainTextEdit, QTextEdit)) and SHOTS_ROOT in widget.toPlainText():
                widget.setPlainText(clean(widget.toPlainText()))
            elif isinstance(widget, QListWidget):
                for row in range(widget.count()):
                    widget.item(row).setText(clean(widget.item(row).text()))
            elif isinstance(widget, QTableWidget):
                for row in range(widget.rowCount()):
                    for column in range(widget.columnCount()):
                        if widget.item(row, column):
                            widget.item(row, column).setText(clean(widget.item(row, column).text()))
            elif isinstance(widget, QTreeWidget):
                walker = QTreeWidgetItemIterator(widget)
                while walker.value():
                    for column in range(widget.columnCount()):
                        walker.value().setText(column, clean(walker.value().text(column)))
                    walker += 1
            if SHOTS_ROOT in widget.windowTitle():
                widget.setWindowTitle(clean(widget.windowTitle()))
        finally:
            widget.blockSignals(False)


def grab(widget):
    scrub()
    if SHOTS_ROOT:
        settle(80)
    return widget.grab()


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
        save(grab(self), name)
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
    image = grab(window)
    painter = QPainter(image)
    painter.drawPixmap(bar.mapTo(window, spot), grab(menu))
    painter.end()
    menu.hide()
    settle(200)
    save(image, name)


SELECTED = {f"IMG_{n}.jpg" for n in range(4010, 4015)}
main_window(SELECTED)
save(grab(window), "main")
with_menu(window.tools_menu, "tools")
with_menu(window.ai_menu, "ai-menu")

# Čo s označenými? (AI) – návrh krokov, ako by ho vrátila AI (ukážka, nič sa neodoslalo).
paths = [str(PICS / name) for name in sorted(SELECTED)]
plan = rc.AIPlanDialog(window, paths, str(BACKUP))
plan.hint.setText(D["hint"])
Step = rc.AIPlan.Step
plan.show_steps([
    Step("folder", (0, 1, 2, 3, 4), D["folder"],
         D["why_folder"]),
    Step("jpeg", (0, 1, 2, 3, 4), "", D["why_jpeg"]),
    Step("zip", (0, 1, 2, 3, 4), "", D["why_zip"]),
    Step("copy_other", (0, 1, 2, 3, 4), "", D["why_copy"]),
])
plan.resize(820, 460)
plan.show()
settle(600)
plan.suggest.setFocus()
plan.hint.deselect()
settle(200)
save(grab(plan), "ai-plan")
plan.close()

# Odpoveď AI priamo v appke (vlastný API kľúč).
question = D["question"]
answer_text = D["answer"]
answer = rc.AIAnswerDialog(window, question, paths, str(PICS), note=D["note"])
answer.answer.setStyleSheet("")
answer.answer.setPlainText(answer_text)
answer.stop_button.hide()
answer.status.setText(rc.T("Hotovo"))
answer.show()
settle(600)
save(grab(answer), "ai-answer")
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
