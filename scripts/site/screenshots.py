#!/usr/bin/env python3
"""Snímky obrazovky Qt okna pre README a web (docs/screenshots/<jazyk>/*.png) s ukážkovými dátami.

Beží v kontajneri, ktorý pripraví scripts/site/screenshots.sh (ukážkový používateľ „anna“, žiadne skutočné cesty
ani mená). Ručne:  RSYNCCOMMANDER_LANG=en QT_QPA_PLATFORM=offscreen python3 screenshots.py <appka> <výstup>
kde <appka> je priečinok s rsync_commander.py (napr. /usr/lib/rsync-commander z balíka .deb).

Odpovede AI sú vymyslené ukážky – nič sa nikam neposiela (sieť v kontajneri je vypnutá).
"""
import datetime
import os
import socket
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
        "tv": ("Living room TV", "Meeting room projector", "Bedroom TV"), "commentary": "Director’s commentary", "commit": "Update the price list",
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
        "tv": ("Televízor v obývačke", "Projektor v zasadačke", "Televízor v spálni"), "commentary": "Komentár režiséra", "commit": "Aktualizovať cenník",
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
        "tv": ("Televize v obýváku", "Projektor v zasedačce", "Televize v ložnici"), "commentary": "Komentář režiséra", "commit": "Aktualizovat ceník",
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
        "tv": ("TV du salon", "Projecteur de la salle de réunion", "TV de la chambre"), "commentary": "Commentaire du réalisateur", "commit": "Mettre à jour la liste de prix",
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
        "tv": ("TV del salón", "Proyector de la sala de reuniones", "TV del dormitorio"), "commentary": "Comentarios del director", "commit": "Actualizar la lista de precios",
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
        "tv": ("Telewizor w salonie", "Projektor w sali konferencyjnej", "Telewizor w sypialni"), "commentary": "Komentarz reżysera", "commit": "Zaktualizuj cennik",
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
    # Videá (riedke súbory, na disku nezaberajú nič) a priečinok webu (na okno Informácie).
    videos = HOME / "Videos"
    videos.mkdir(exist_ok=True)
    for name, size in (("Boat trip.mkv", 1_474_000_000), ("Garden walk.mp4", 312_000_000)):
        with open(videos / name, "wb") as handle:
            handle.write((str(videos / name) + "\n").encode())
            handle.truncate(size)
        os.utime(videos / name, (base - 40 * day, base - 40 * day))
    site = HOME / "Projects" / "website"
    (site / "images").mkdir(parents=True, exist_ok=True)
    for name, size in (("index.html", 14_200), ("prices.html", 9_800), ("style.css", 6_300), ("images/hero.jpg", 380_000),
                       ("images/logo.png", 22_000), ("images/team.jpg", 540_000)):
        fill(site / name, size, base - 3 * day)
    os.utime(site, (base - 3 * day, base - 3 * day))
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

import rsc_cast  # noqa: E402
import rsc_cloudui  # noqa: E402
import rsc_info  # noqa: E402
import rsc_mkv  # noqa: E402
import rsc_translate  # noqa: E402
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
            if isinstance(widget, rc.ElidedPathLabel):   # skrátený text: nahradiť treba celý
                widget.set_full(clean(widget.full))
            elif isinstance(widget, (QLabel, QLineEdit, QAbstractButton)) and SHOTS_ROOT in widget.text():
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

import json as _json  # noqa: E402

# ---- Nové v 3.5: preklad súborov, prepis reči, cloud, Funkcie a doplnky, Pomocné nástroje, vysunutie disku ----
# Ollama, rclone, disky a programy sa nepoužijú: ich stav je vymyslený, na snímkach sú len ukážkové dáta.
NEW = {
    "en": {"clouds": ("work", "family-archive"), "file": "Contract draft.docx",
           "speech": ["Good morning and welcome to the meeting.", "First we look at the plan for next month.",
                      "The new price list will be ready on Friday.", "Anna will send the photos to the customer.",
                      "The backup runs every evening at eight.", "Thank you, see you next week."]},
    "sk": {"clouds": ("praca", "rodinny-archiv"), "file": "Návrh zmluvy.docx",
           "speech": ["Dobré ráno a vitajte na porade.", "Najprv sa pozrieme na plán na budúci mesiac.",
                      "Nový cenník bude hotový v piatok.", "Anna pošle fotky zákazníkovi.",
                      "Záloha sa spúšťa každý večer o ôsmej.", "Ďakujem, vidíme sa o týždeň."]},
    "cs": {"clouds": ("prace", "rodinny-archiv"), "file": "Návrh smlouvy.docx",
           "speech": ["Dobré ráno a vítejte na poradě.", "Nejprve se podíváme na plán na příští měsíc.",
                      "Nový ceník bude hotový v pátek.", "Anna pošle fotky zákazníkovi.",
                      "Záloha se spouští každý večer v osm.", "Děkuji, uvidíme se za týden."]},
    "fr": {"clouds": ("travail", "archives-famille"), "file": "Projet de contrat.docx",
           "speech": ["Bonjour et bienvenue à la réunion.", "Regardons d’abord le programme du mois prochain.",
                      "La nouvelle liste de prix sera prête vendredi.", "Anna enverra les photos au client.",
                      "La sauvegarde démarre chaque soir à vingt heures.", "Merci, à la semaine prochaine."]},
    "es": {"clouds": ("trabajo", "archivo-familiar"), "file": "Borrador del contrato.docx",
           "speech": ["Buenos días y bienvenidos a la reunión.", "Primero veremos el plan del mes que viene.",
                      "La nueva lista de precios estará lista el viernes.", "Anna enviará las fotos al cliente.",
                      "La copia de seguridad se hace cada tarde a las ocho.", "Gracias, hasta la semana que viene."]},
    "pl": {"clouds": ("praca", "archiwum-rodzinne"), "file": "Projekt umowy.docx",
           "speech": ["Dzień dobry, witam na spotkaniu.", "Najpierw spójrzmy na plan na przyszły miesiąc.",
                      "Nowy cennik będzie gotowy w piątek.", "Anna wyśle zdjęcia do klienta.",
                      "Kopia zapasowa uruchamia się codziennie o ósmej.", "Dziękuję, do zobaczenia za tydzień."]},
}
N = NEW.get(LANG, NEW["en"])


# Nič z tohto počítača na snímkach (aj bez kontajnera): voľné miesto a disky sú vymyslené a sieť je zakázaná.
def _no_network(sock, address):
    if sock.family != socket.AF_UNIX:
        raise OSError("network is disabled while taking screenshots")
    return _connect(sock, address)


_connect = socket.socket.connect
socket.socket.connect = socket.socket.connect_ex = _no_network
rc.local_free_bytes = lambda path: 231_000_000_000
rc.office_others_note = lambda: ""


# Vymyslené disky; skutočné disky stroja, kde snímky vznikajú, sa nečítajú.
_VOLUMES = [rc.Volume("/media/anna/PHOTOS", "PHOTOS", fstype=b"exfat"), rc.Volume("/mnt/backup", "Backup", fstype=b"ext4")]
rc.DISKS.get = lambda gvfs: ((_VOLUMES, []), True)

# Stav Ollamy a modelov: 32 GB RAM, nainštalovaný TranslateGemma 12B, Ollamu appka spustí sama.
_RAM = 32 * (1 << 30)


def _demo_status(*_args, **_ignored) -> dict:
    catalog = [dict(item, installed_as="translategemma:12b" if item["id"] == "translategemma:12b" else None, short_of=None)
               for item in rsc_translate.CATALOG]
    return {"state": "ready", "model": "translategemma:12b", "installed": ["translategemma:12b"], "skipped_cloud": [], "ram": _RAM,
            "recommended": "translategemma:12b", "message": "", "catalog": catalog, "can_start": True, "app_only": False,
            "free": 231_000_000_000}


def _demo_translate_status() -> dict:
    status = _demo_status()
    rc.TRANSLATE_CACHE.update(time=time.monotonic() + 3600, status=status, version="0.12.3")
    return status


rc.translate_status_now = _demo_translate_status
rc.translate_version_now = lambda: "0.12.3"
rc.ollama_installed = lambda: True
_demo_translate_status()

# Pomocné nástroje: texty sú z appky, nájdené programy vymyslené (nie to, čo je naozaj na stroji, kde snímky vznikajú).
_tools_base = rc.DependenciesDialog.tools_base
_MISSING = {"MKVToolNix"}


def _demo_tools() -> list[dict]:
    rows = _tools_base()
    for row in rows:
        name = row.get("id") or row["name"]
        row.pop("warning", None)
        row.pop("path", None)
        if name in _MISSING:
            row["found"] = None
        elif name == "core":
            row["found"] = "/usr/lib/rsync-commander/rsynccommander"
        elif name == "rsync":
            row["found"] = "3.4.1 – /usr/bin/rsync"
        elif name == "Ollama":
            row["found"] = rc.T("verzia %s") % "0.12.3" + " – /usr/local/bin/ollama · " + rc.T("beží")
        elif name == "model:translate":
            row["found"] = "translategemma:12b"
        elif name == "LibreOffice":
            row["found"] = "LibreOffice"
        else:
            program = {"Ghostscript": "gs", "7-Zip": "7z", "udisks2": "udisksctl", "exfatprogs": "mkfs.exfat", "dosfstools": "mkfs.vfat",
                       "ntfs-3g": "ntfslabel", "libheif": "heif-convert", "whisper.cpp": "whisper-cli"}.get(name, name)
            row["found"] = f"/usr/bin/{program}"
    return rows


rc.DependenciesDialog.tools_base = staticmethod(_demo_tools)
rc.DependenciesDialog.enrich_prepare = lambda self, tools: []   # verzie programov sa nezisťujú

# Cloud: dve vymyslené úložiská; výpis priečinka je vymyslený, rclone sa nespúšťa.
_STORAGES = [{"name": N["clouds"][0], "type": "onedrive", "service": "onedrive"},
             {"name": N["clouds"][1], "type": "s3", "service": "s3"}]
rsc_cloudui.status = lambda: {"info": {"found": "/usr/bin/rclone", "too_old": False, "version": "1.71.2"},
                              "remotes": list(_STORAGES), "message": ""}


class _DemoCloud:
    def list_dir(self, name, path="", cancel=None) -> dict:
        entries = [{"name": str(year), "dir": True, "size": -1, "mtime": f"{year}-12-01T10:00:00Z"} for year in (2024, 2025)]
        entries += [{"name": f"IMG_{4000 + n}.jpg", "dir": False, "size": 4_200_000 + n * 70_000,
                     "mtime": f"2026-09-24T{14 + n // 4:02d}:{n % 4 * 13 + 5:02d}:00Z"} for n in range(1, 13)]
        entries.append({"name": N["file"], "dir": False, "size": 38_000, "mtime": "2026-10-02T09:15:00Z"})
        return {"entries": entries, "skipped": 0, "truncated": False}

    def about(self, name, cancel=None) -> dict:
        return {"free": 812_000_000_000}


rsc_cloudui.ready = lambda: _DemoCloud()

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
# Kábel je vymyslený (nezobrazí sa skutočný USB prevodník stroja, na ktorom snímky vznikajú).
rc.SerialConsole.ports = staticmethod(lambda: [("/dev/ttyUSB0", "USB-Serial Adapter – ttyUSB0")])
pending["next"] = ("serial", 800, None)
window.serial_console()
# ---- Nové v 3.4: Informácie, Poslať do TV, PDF v rýchlych akciách, zvukové stopy a titulky (MKV) ----
# Nástroje (ffprobe, git, mkvmerge) a sieť sa nepoužijú: ich výsledky sú vymyslené ukážky podstrčené do rsc_info,
# rsc_mkv a rsc_cast, takže na snímkach sú len ukážkové dáta.
import json as _json  # noqa: E402
import threading  # noqa: E402
from PySide6.QtCore import QPoint, QSettings  # noqa: E402

DAY = 24 * 3600
_basic = rsc_info.basic_info
rsc_info.basic_info = lambda path, with_disk=True: dict(_basic(path, with_disk), owner="anna", group="anna", atime=_basic(path, False)["mtime"])
rsc_info.disk_info = lambda path: {"mount": "/", "fstype": "ext4", "disk_total": 512_000_000_000, "disk_free": 231_000_000_000}
rsc_info.find_git = lambda finder: "git"
rsc_info.git_info = lambda path, git, cancel=None, emit=None: {
    "branch": "main", "upstream": "origin/main", "ahead": 2, "behind": 0, "status": {"changed": 3, "staged": 1, "untracked": 2},
    "commit": ("a3f9c21", "2026-12-17 09:42", D["commit"])}
_extras = rsc_info.file_extras


def _demo_extras(path, ffprobe, cancel=None):
    name = os.path.basename(path)
    if name == "Boat trip.mkv":
        return {"media": {"duration": 6138.0, "container": "matroska", "subs": ["eng", "deu", "fra", "eng"],
                          "video": [{"codec": "hevc", "width": 1920, "height": 1080, "fps": 23.976, "bitrate": 8_400_000}],
                          "audio": [{"codec": "dts", "channels": 6, "layout": "5.1(side)", "language": "eng"},
                                    {"codec": "ac3", "channels": 2, "layout": "stereo", "language": "deu"},
                                    {"codec": "aac", "channels": 2, "layout": "stereo", "language": "fra"}]},
                "media_missing": False, "image": None}
    if name == "IMG_4012.jpg":
        return {"media": None, "media_missing": False, "image": {"size": (6000, 4000), "taken": "2026-09-25 20:48"}}
    return _extras(path, None, cancel)


rsc_info.file_extras = _demo_extras


def entries_named(pane, *names):
    return [e for e in pane.model.rows if e.name in names]


def info_shot(pane, name_in_pane, out, size=(620, 520), wait=1500):
    info = rc.InfoWindow(window)
    info.show()
    info.show_for(pane, entries_named(pane, name_in_pane))
    info.resize(*size)
    settle(wait)
    save(grab(info), out)
    info.close()


window.left.navigate(str(HOME / "Videos"))
settle(700)
info_shot(window.left, "Boat trip.mkv", "info", (640, 440))
window.left.navigate(str(HOME / "Projects"))
settle(700)
info_shot(window.left, "website", "info-folder", (640, 420))

# Poslať do TV alebo projektora: vymyslené zariadenia, nič sa v sieti nehľadá.
_devices = [{"id": "dlna:demo-1", "kind": "dlna", "name": D["tv"][0], "model": "BrightView LX55", "host": "192.0.2.10", "port": 49152},
            {"id": "dlna:demo-2", "kind": "dlna", "name": D["tv"][1], "model": "ProView 300", "host": "192.0.2.11", "port": 49152},
            {"id": "cast:demo-3", "kind": "chromecast", "name": D["tv"][2], "model": "CastStick 2", "host": "192.0.2.12", "port": 8009}]


def _demo_discover(timeout=3.0, on_device=None, **_ignored):
    for device in _devices:
        time.sleep(0.15)
        if on_device:
            on_device(device)
    return list(_devices)


rsc_cast.discover = _demo_discover
cast = rc.CastDeviceDialog(window, QSettings(str(HOME / "cast-demo.ini"), QSettings.Format.IniFormat),
                           [(str(HOME / "Videos" / "Boat trip.mkv"), "video")])
cast.resize(560, 330)
cast.show()
settle(1500)
cast.list.setCurrentRow(0)
settle(300)
save(grab(cast), "send-tv")
cast.gen += 1
cast.close()

# Zvukové stopy a titulky (MKV): stopy ako z `mkvmerge -J`, mkvmerge sa nespúšťa.
_MKV = {"container": {"recognized": True, "type": "Matroska"}, "tracks": [
    {"id": 0, "type": "video", "codec": "HEVC/H.265/MPEG-H", "properties": {"codec_id": "V_MPEGH/ISO/HEVC", "pixel_dimensions": "1920x1080", "language": "eng"}},
    {"id": 1, "type": "audio", "codec": "DTS", "properties": {"codec_id": "A_DTS", "audio_channels": 6, "language": "eng", "default_track": True}},
    {"id": 2, "type": "audio", "codec": "AC-3", "properties": {"codec_id": "A_AC3", "audio_channels": 2, "language": "ger"}},
    {"id": 3, "type": "audio", "codec": "AAC", "properties": {"codec_id": "A_AAC", "audio_channels": 2, "language": "fre"}},
    {"id": 4, "type": "audio", "codec": "AAC", "properties": {"codec_id": "A_AAC", "audio_channels": 2, "language": "eng", "track_name": D["commentary"]}},
    {"id": 5, "type": "subtitles", "codec": "SubRip/SRT", "properties": {"codec_id": "S_TEXT/UTF8", "language": "eng", "default_track": True}},
    {"id": 6, "type": "subtitles", "codec": "SubRip/SRT", "properties": {"codec_id": "S_TEXT/UTF8", "language": "ger"}},
    {"id": 7, "type": "subtitles", "codec": "SubRip/SRT", "properties": {"codec_id": "S_TEXT/UTF8", "language": "fre"}},
    {"id": 8, "type": "subtitles", "codec": "SubRip/SRT", "properties": {"codec_id": "S_TEXT/UTF8", "language": "eng", "forced_track": True}}]}
rsc_mkv.load_tracks = lambda mkvmerge, path, cancel=None: rsc_mkv.parse_tracks(_json.dumps(_MKV))
mkv = rc.MkvTracksDialog(window, str(HOME / "Videos" / "Boat trip.mkv"), "mkvmerge", "mkvextract")
mkv.resize(800, 470)
mkv.show()
settle(900)
mkv.table.item(2, 0).setCheckState(rc.Qt.CheckState.Unchecked)   # nepotrebné stopy odškrtnuté, ako pri skutočnom výbere
mkv.table.item(4, 0).setCheckState(rc.Qt.CheckState.Unchecked)
mkv.table.item(6, 0).setCheckState(rc.Qt.CheckState.Unchecked)
settle(300)
save(grab(mkv), "mkv-tracks")
mkv.close()

# Pravý klik: ponuky sa kreslia samostatne a skladajú do jedného obrázka.


def sub_menu(menu, title):
    action = next(a for a in menu.actions() if a.menu() is not None and a.text() == title)
    return action, action.menu()


def context_shot(folder: Path, names: tuple, chain: tuple, out: str) -> None:
    """Pravý klik na súbor `names[0]` (označené sú všetky `names`) s otvorenou reťazou podponúk `chain`.

    Pravý klik je otvorená ponuka (exec); jej podponuky sa kreslia samostatne, preto ich zložíme do jedného obrázka."""
    window.left.navigate(str(folder), set(names))
    window.right.navigate(str(BACKUP))
    window.left.table.setFocus()
    settle(900)
    row = next(i for i, e in enumerate(window.left.model.rows) if e.name == names[0])
    where = window.left.table.visualRect(window.left.model.index(row, 0)).center()
    spot = window.left.table.mapTo(window, where)
    failed: list[str] = []

    def compose() -> None:
        root_menu = QApplication.activePopupWidget()
        try:
            menus, actions = [root_menu], []
            for title in chain:
                action, menu = sub_menu(menus[-1], title)
                actions.append(action)
                menus.append(menu)
            for menu in menus:
                menu.ensurePolished()
                menu.resize(menu.sizeHint())
            image = grab(window)
            width = sum(m.width() for m in menus) - 2 * (len(menus) - 1)
            x = max(0, min(spot.x() + 20, image.width() - width - 8))
            y = 40
            painter = QPainter(image)
            for menu, action in zip(menus, [*actions, None]):
                if menu.height() > image.height() - 8 or x + menu.width() > image.width():
                    failed.append(f"{out}: menu does not fit ({menu.width()}x{menu.height()} at {x})")
                y = min(y, max(0, image.height() - menu.height() - 8))
                if action is not None:
                    menu.setActiveAction(action)
                painter.drawPixmap(QPoint(x, y), menu.grab())
                if action is not None:
                    x, y = x + menu.width() - 2, y + menu.actionGeometry(action).y() - 4
            painter.end()
            save(image, out)
        except Exception as problem:  # noqa: BLE001
            failed.append(f"{out}: {problem!r}")
        finally:
            root_menu.close()

    QTimer.singleShot(1500, compose)
    window.left._context_menu(where)
    if failed:
        raise SystemExit("; ".join(failed))


rc.ocr_tool = lambda: "tesseract"
context_shot(HOME / "Documents", ("Lease agreement.pdf",), (rc.T("Rýchle akcie"), "PDF"), "pdf-menu")


def fit_cards(dialog, scroll, count: int | None = None) -> None:
    """Výška okna tak, aby posúvaný obsah končil celou kartou (prvých `count` kariet), alebo sa zmestil celý."""
    content = scroll.widget()
    if count is None:
        need = content.heightForWidth(scroll.viewport().width()) if content.hasHeightForWidth() else content.sizeHint().height()
    else:
        frames = [content.layout().itemAt(i).widget() for i in range(content.layout().count())]
        frames = [w for w in frames if isinstance(w, rc.QFrame) and w.frameShape() == rc.QFrame.Shape.StyledPanel]
        need = frames[count - 1].geometry().bottom() + 4
    dialog.resize(dialog.width(), dialog.height() + need - scroll.viewport().height())
    settle(300)


def shoot(dialog, name: str) -> None:
    save(grab(dialog), name)
    dialog.close()


def new_in_35() -> None:
    # Preložiť… – titulky, model 12B
    subtitles = HOME / "Videos" / "Boat trip.en.srt"
    subtitles.write_text("1\n00:00:01,000 --> 00:00:03,500\nThe harbour is quiet tonight.\n", encoding="utf-8")
    translate = rc.TranslateDialog(window, [str(subtitles)], _demo_status())
    translate.resize(560, 10)
    translate.show()
    translate.source.setCurrentIndex(translate.source.findData("en"))
    if EN:   # anglické titulky sa neprekladajú do angličtiny
        translate.target.setCurrentIndex(translate.target.findData("de"))
    settle(1200)
    translate.resize(560, translate.sizeHint().height())
    settle(300)
    shoot(translate, "translate")

    # Nastavenia → AI → Preklad (katalóg modelov)
    def whole_tab(dialog) -> None:
        dialog.resize(max(dialog.width(), 800), dialog.height())
        settle(300)
        fit_cards(dialog, dialog.translate_tab.findChild(rc.QScrollArea))

    # dva vymyslené slovníky, aby časť „Slovníky“ nebola prázdna (okno Preložiť… vyššie je bez slovníka)
    documents = HOME / "Documents"
    documents.mkdir(exist_ok=True)
    for code in ("fr", "de"):
        glossary = documents / rc.glossary_file_name(code)
        glossary.write_text("printer = imprimante\n" if code == "fr" else "printer = Drucker\n", encoding="utf-8")
        rc.translate_set_glossary(code, str(glossary))
    pending["next"] = ("settings-translate", 900, whole_tab)
    rc.SettingsDialog(window, "translate").exec()

    # Prepis reči: hotový prepis, „Uložené: …“ a Ukázať v paneli
    records = HOME / "Recordings"
    records.mkdir(exist_ok=True)
    fill(records / "meeting.m4a", 1_800_000)
    session = rc.TranscribeSession(str(records / "meeting.m4a"), {})
    session.segments = [(i * 7000, i * 7000 + 6500, text) for i, text in enumerate(N["speech"])]
    session.duration_ms = session.done_ms = 42_000
    session.percent, session.state = 100, "finished"
    (records / "meeting.txt").write_text("\n".join(N["speech"]) + "\n", encoding="utf-8")
    session.saved_files = [str(records / "meeting.txt")]
    transcript = rc.TranscribeWindow(window, session, window.left)
    transcript.resize(640, 440)
    transcript.show()
    settle(900)
    shoot(transcript, "transcribe")

    # Pripojiť sa k serveru → karta Cloud
    def pick_first(dialog) -> None:
        tab = dialog.findChild(rc.CloudStoragesTab)
        dialog.resize(max(dialog.width(), 600), dialog.height())
        tab.table.setColumnWidth(0, 220)
        tab.table.selectRow(0)

    pending["next"] = ("cloud", 1000, pick_first)
    window.connect_dialog("cloud")

    # Priečinok v cloude v ľavom paneli
    window.right.navigate(str(BACKUP))
    window.left.navigate(f"cloud://{N['clouds'][0]}/Iceland 2026")
    settle(1500)
    window.left._select({"IMG_4003.jpg", "IMG_4004.jpg", "IMG_4005.jpg"})
    window.activateWindow()
    window.left.table.setFocus()
    window.left.update_footer()
    settle(600)
    save(grab(window), "cloud-pane")

    # Funkcie a doplnky (päť celých kariet)
    features = rc.FeaturesDialog(window)
    features.resize(700, 800)
    features.show()
    settle(900)
    fit_cards(features, features.findChild(rc.QScrollArea), 5)
    shoot(features, "features")
    # Ponuka priečinkov a diskov: ⏏ pri vysunuteľnom disku (disky a úložiská sú vymyslené)
    cloud_dir = rc.data_dir() / "cloud"
    cloud_dir.mkdir(parents=True, exist_ok=True)
    (cloud_dir / "storages.json").write_text(_json.dumps([{"name": s["name"], "type": s["type"]} for s in _STORAGES]), encoding="utf-8")
    window.left.navigate(str(PICS))
    main_window(SELECTED)
    menu = window.left.favorites_menu
    button = window.left.favorites_button
    spot = button.mapTo(window, QPoint(0, button.height()))
    menu.popup(window.mapToGlobal(spot))
    settle(600)
    stick = next((a for a, title, _root in window.left._eject_rows if title == "PHOTOS"), None)
    if stick is None or stick not in menu.ejectable_actions():
        raise SystemExit("eject button is missing in the folder menu")
    menu.setActiveAction(stick)
    settle(300)
    image = grab(window)
    painter = QPainter(image)
    painter.drawPixmap(spot, grab(menu))
    painter.end()
    menu.hide()
    save(image, "eject-menu")


# ---- Ponuky (pravý klik, Súbor, Panel), Nastavenia, Pomocné nástroje a ďalšie kroky s AI --------------------------
# Verzie programov, nájdené cesty a „novšia verzia“ sú vymyslené (nie stav stroja, na ktorom snímky vznikajú); tlačidlá
# a riadky k nim kreslí appka sama. Ukážkové súbory sú vymyslené a neutrálne.
import rsc_paths  # noqa: E402
import rsc_toolupdates  # noqa: E402

# Ukážkové texty: priečinky pre Roztriediť (AI) a výrazy slovníka (originál je po anglicky).
MORE = {
    "en": {"tidy": ("Invoices", "Photos", "Recordings", "Documents"), "glossary": "de",
           "terms": ("Rechnung", "Lieferschein", "Garantie", "Preisliste", "Herr Smith")},
    "sk": {"tidy": ("Faktúry", "Fotky", "Nahrávky", "Dokumenty"), "glossary": "sk",
           "terms": ("faktúra", "dodací list", "záruka", "cenník", "pán Smith")},
    "cs": {"tidy": ("Faktury", "Fotky", "Nahrávky", "Dokumenty"), "glossary": "cs",
           "terms": ("faktura", "dodací list", "záruka", "ceník", "pan Smith")},
    "fr": {"tidy": ("Factures", "Photos", "Enregistrements", "Documents"), "glossary": "fr",
           "terms": ("facture", "bon de livraison", "garantie", "liste de prix", "M. Smith")},
    "es": {"tidy": ("Facturas", "Fotos", "Grabaciones", "Documentos"), "glossary": "es",
           "terms": ("factura", "albarán", "garantía", "lista de precios", "Sr. Smith")},
    "pl": {"tidy": ("Faktury", "Zdjęcia", "Nagrania", "Dokumenty"), "glossary": "pl",
           "terms": ("faktura", "dowód dostawy", "gwarancja", "cennik", "pan Smith")},
}
M = MORE.get(LANG, MORE["en"])

# Pomocné nástroje: verzie a balíky, novšie verzie a jedna vlastná cesta.
_VERSIONS = {"rsync": ((3, 4, 1), "rsync"), "Ghostscript": ((10, 5, 0), "ghostscript"), "qpdf": ((11, 9, 0), "qpdf"),
             "ffmpeg": ((6, 1, 1), "ffmpeg"), "7-Zip": ((23, 1), "7zip"), "rclone": ((1, 71, 2), "rclone"),
             "tesseract": ((5, 3, 4), "tesseract-ocr")}
_NEWER = {"ffmpeg": "6.1.2", "7-Zip": "24.07"}
_OWN = {"whisper-cli": "/home/anna/whisper.cpp/build/bin/whisper-cli"}


def _demo_prepare(self, tools: list) -> list:
    items = []
    for tool in tools:
        name = tool.get("name")
        if tool.get("tool_id") in _OWN:
            tool["found"] = _OWN[tool["tool_id"]]
        if name in _VERSIONS and tool.get("found"):
            tool["spec"], tool["real_path"], tool["pending"] = rsc_toolupdates.SPECS[name], f"/usr/bin/{name}", True
            items.append((tool, tool["spec"], tool["real_path"]))
    return items


def _demo_gather(self, pairs, winget=None) -> list:
    return [rsc_toolupdates.Info(*_VERSIONS[spec.name]) for spec, _path in pairs]


def helper_tools() -> None:
    rc.DependenciesDialog.enrich_prepare = _demo_prepare
    rsc_toolupdates.LookupCache.gather = _demo_gather
    rsc_toolupdates.latest_for = lambda entries, winget=None, run_rc=None: {
        e["name"]: rsc_toolupdates.Latest("newer", _NEWER[e["name"]]) if e["name"] in _NEWER else rsc_toolupdates.Latest("current")
        for e in entries}
    rc.refresh_tool_minimums = lambda stored: None
    rsc_paths.custom_status = lambda tool, uid=None: (_OWN.get(tool), None)
    rsc_paths.custom_shared = lambda tool: False
    for tab, out in (("base", "helper-base"), ("docs", "helper-docs"), ("media", "helper-media"), ("net", "helper-tools")):
        helpers = rc.DependenciesDialog(window, tab)
        helpers.show()
        settle(900)
        helpers.check_latest()
        for _ in range(40):
            settle(150)
            if not helpers.latest_busy:
                break
        settle(300)
        helpers.setMaximumSize(900, 2000)   # ukázať celú kartu, aj keď by sa na nízku obrazovku nezmestila
        fit_cards(helpers, helpers.scrolls[tab])
        shoot(helpers, out)


def settings_shot(out: str, outer: int, inner=None, prepare=None) -> None:
    def choose(dialog) -> None:
        dialog.tabs.setCurrentIndex(outer)
        if inner is not None:
            (dialog.files_tabs if outer == 2 else dialog.ai_tabs).setCurrentIndex(inner)
        if prepare:
            prepare(dialog)

    pending["next"] = (out, 900, choose)
    rc.SettingsDialog(window).exec()


def menus_and_settings() -> None:
    # Ponuky v hornej lište
    main_window(SELECTED)
    with_menu(window.file_menu, "menu-file")
    with_menu(next(a.menu() for a in window.menuBar().actions() if a.text() == rc.T("Panel")), "menu-panel")

    # Pravý klik; vymyslený server v obľúbených, aby bolo vidno aj „Odoslať na server“.
    server = "anna@backup.example.org:/srv/backup"
    rc.Favorites.add(server)
    others_note, rc.office_menu_note = rc.office_menu_note, lambda paths: ""   # balík na dokumenty → PDF je „nainštalovaný“
    quick = rc.T("Rýchle akcie")
    photos = ("IMG_4010.jpg", "IMG_4011.jpg", "IMG_4012.jpg")
    context_shot(HOME / "Documents", ("Trip plan.docx",), (quick,), "context-menu")
    context_shot(PICS, photos, (quick,), "context-image")
    context_shot(PICS, photos, (rc.T("AI"),), "context-ai")
    lectures = HOME / "Lectures"
    lectures.mkdir(exist_ok=True)
    for name, size in (("Lecture 04.mkv", 690_000_000), ("Lecture 05.mkv", 720_000_000), ("Lecture 05.m4a", 58_000_000)):
        with open(lectures / name, "wb") as handle:
            handle.write((str(lectures / name) + "\n").encode())
            handle.truncate(size)
    context_shot(lectures, ("Lecture 05.mkv",), (quick,), "context-media")
    rc.office_menu_note = others_note
    rc.Favorites.remove([server])

    # Nastavenia
    rc.Recents.record(str(BACKUP).replace(SHOTS_ROOT, "") if SHOTS_ROOT else str(BACKUP))
    settings_shot("settings-files", 2, 0)
    rc.Recents.clear()

    # Vzhľad: okno v téme Norton / Volkov Commander a nad ním karta, kde sa téma vyberá.
    main_window(SELECTED)
    rc.Prefs.set("themeID", "norton")
    window.apply_theme()
    settle(600)
    looks = rc.SettingsDialog(window)
    looks.tabs.setCurrentIndex(1)
    looks.show()
    settle(600)
    looks.resize(max(looks.width(), 560), min(looks.sizeHint().height(), 700))
    settle(400)
    image, front = grab(window), grab(looks)
    painter = QPainter(image)
    x, y = image.width() - front.width() - 40, image.height() - front.height() - 40
    if y < 0:
        raise SystemExit(f"settings-appearance: the dialog does not fit ({front.width()}x{front.height()})")
    painter.drawPixmap(x, y, front)
    painter.setPen(rc.QColor("#7f8c8d"))
    painter.drawRect(x, y, front.width() - 1, front.height() - 1)
    painter.end()
    looks.close()
    save(image, "settings-appearance")
    rc.Prefs.set("themeID", "system")
    window.apply_theme()
    settle(600)

    # AI → Základ: nájdený agent a terminál sú vymyslené.
    locate, installed = rc.AI.locate, rc.Terminals.installed
    rc.AI.locate = staticmethod(lambda agent: "/usr/local/bin/claude")
    rc.Terminals.installed = staticmethod(lambda: [("konsole", "Konsole")])
    settings_shot("settings-ai-basic", 6, 0)
    rc.AI.locate, rc.Terminals.installed = staticmethod(locate), staticmethod(installed)

    # AI → Prepis reči: whisper.cpp, ffmpeg a jeden stiahnutý model sú vymyslené.
    model = str(HOME / ".cache" / "whisper.cpp" / "ggml-large-v3-turbo-q5_0.bin")
    keep = (rc.whisper_tool, rc.whisper_model, rc.whisper_installed_models, rc.whisper_can_delete)
    rc.whisper_tool = lambda name: {"whisper-cli": "/usr/local/bin/whisper-cli", "ffmpeg": "/usr/bin/ffmpeg"}.get(name)
    rc.whisper_model = lambda: model
    rc.whisper_installed_models = lambda: [model]
    rc.whisper_can_delete = lambda path: True

    def tall(dialog) -> None:
        dialog.resize(max(dialog.width(), 760), dialog.height())
        settle(300)
        fit_cards(dialog, dialog.whisper_tab.findChild(rc.QScrollArea))

    settings_shot("settings-whisper", 6, 3, tall)
    rc.whisper_tool, rc.whisper_model, rc.whisper_installed_models, rc.whisper_can_delete = keep

    # Roztriediť priečinok (AI): ukážkový návrh, nič sa neodoslalo ani nepresunulo.
    inbox = HOME / "Inbox"
    inbox.mkdir(exist_ok=True)
    invoices, photos_dir, recordings, documents = M["tidy"]
    files = {"Contract draft.docx": documents, "IMG_4021.jpg": photos_dir, "IMG_4022.jpg": photos_dir,
             "Invoice 2026-10.pdf": invoices, "Invoice 2026-11.pdf": invoices, "Lecture 05.m4a": recordings,
             "Meeting notes.txt": documents, "Price list.xlsx": documents}
    for number, name in enumerate(files):
        fill(inbox / name, 20_000 + number * 9_000)
    tidy = rc.TidyDialog(window, str(inbox), False)
    for row in tidy.rows:
        row["folder"], row["checked"] = files[row["name"]], True
    tidy.fill()
    tidy._say(rc.T("Návrh: %d súborov do %d priečinkov. Skontrolujte ho – stĺpec „Presunúť do“ sa dá upraviť, odznačené ostanú na mieste.")
              % (len(files), len(set(files.values()))))
    tidy.resize(720, 540)
    tidy.show()
    settle(600)
    shoot(tidy, "ai-tidy")

    # Preklad naživo: rozpracovaný preklad dokumentu (text je ukážkový).
    batch = rc.TranslateBatch()
    session = rc.TranslateSession(str(HOME / "Documents" / "Meeting minutes.docx"), {"target": LANG, "model": "translategemma:12b"}, batch)
    batch.sessions.append(session)
    session.live.add("\n".join(N["speech"][:4]) + "\n")
    session.state, session.done, session.total, session.eta = "running", 4, 9, 40.0
    live = rc.TranslateWindow(window, batch, window.left)
    live.resize(640, 440)
    live.show()
    settle(900)
    shoot(live, "translate-live")

    # Slovník prekladu ako tabuľka
    source = ("invoice", "delivery note", "warranty", "price list", "Mr. Smith")
    editor = rc.GlossaryEditor(window, M["glossary"], rows=[[None, a, b] for a, b in zip(source, M["terms"])])
    editor.show()
    settle(900)
    shoot(editor, "glossary")


def deleting() -> None:
    """Okno priebehu mazania: úloha sa nikdy nespustí, nič sa nemaže."""
    folder = HOME / "Pictures" / "2019"
    job = rc.DeleteJob("trash", [str(folder / f"IMG_{4000 + n}.jpg") for n in range(12480)])
    job.processed, job.current = 7315, str(folder / "IMG_11315.jpg")
    dialog = rc.DeleteProgressDialog(window, job)
    dialog.show()
    settle(400)
    dialog.refresh()
    shoot(dialog, "delete-progress")


# ---- Nové v 3.6: Zálohy na disk (okno a Nastavenia → Zálohy), ponuka Úlohy a okno Prenosy --------------------------
# Disky sú vymyslené (skutočné sa nečítajú). Prenosy sú skutočné: jadro kopíruje ukážkové súbory v ukážkovom strome.
JOBS = {"en": ("Photos to the backup disk", "Website to the server"), "sk": ("Fotky na zálohovací disk", "Web na server"),
        "cs": ("Fotky na zálohovací disk", "Web na server"), "fr": ("Photos vers le disque de sauvegarde", "Site web vers le serveur"),
        "es": ("Fotos al disco de copia", "Web al servidor"), "pl": ("Zdjęcia na dysk z kopiami", "Strona na serwer")}


def new_in_36() -> None:
    import collections

    saved, nightly = JOBS.get(LANG, JOBS["en"])
    server = "anna@backup.example.org:/srv/backup"
    rc.SavedJobs.save([{"name": saved, "mode": "copy", "sources": [str(PICS)], "destination": str(BACKUP.parent), "flags": []},
                       {"name": nightly, "mode": "mirror", "sources": [str(HOME / "Projects" / "website")], "destination": server,
                        "flags": []}])
    main_window(SELECTED)
    with_menu(window.jobs_menu, "menu-jobs")

    # Zálohy na disk: dva vymyslené disky, jeden pripojený.
    disk = rc.rsc_backup.Volume("demo-disk", str(BACKUP.parent.parent), "Backup", "disk")

    class _Disks:
        def volumes(self) -> list:
            return [disk]

        def still_there(self, _volume) -> bool:
            return True

    manager = rc.BACKUPS
    manager.system = _Disks()
    manager.volumes = [disk]
    manager.usage = lambda mount: collections.namedtuple("Usage", "total used free")(
        1_000_000_000_000, 769_000_000_000, 231_000_000_000)
    yesterday = time.time() - 24 * 3600
    manager.store([
        rc.rsc_backup.Backup("demo-disk", "Backup", "anna-pc", sources=[str(PICS), str(HOME / "Documents"), str(HOME / "Videos")],
                             trigger="auto", ejectAfter=True, keep=5, lastRun=time.time() - 600, lastSuccess=time.time() - 600,
                             lastResult=rc.rsc_backup.outcome({"ok": True}, None, False)[1]),
        rc.rsc_backup.Backup("demo-stick", "PHOTOS", "anna-pc", sources=[str(PICS)], trigger="ask",
                             lastRun=yesterday, lastSuccess=yesterday),
    ])
    manager.open()
    dialog = manager.dialog
    dialog.resize(900, 720)
    settle(1500)
    save(grab(dialog), "backups")
    dialog.close()
    settle(300)
    settings_shot("settings-backups", 3)

    # Prenosy: hotový, bežiaci (obmedzená rýchlosť, aby bolo vidno priebeh), čakajúci vo fronte a naplánovaný.
    def job(sources: list, destination: str, flags: list):
        # Nadpis hneď bez predpony: inak by podľa nej appka rozvrhla riadok širší ako okno.
        title = f"{rc.T('Kopírovať → F5').split(' ')[0]}: {', '.join(os.path.basename(s) for s in sources)} → " \
                f"{destination.removeprefix(SHOTS_ROOT)}"
        return rc.Job("copy", destination, sources, flags, title)

    target = BACKUP.parent.parent
    done = job([str(HOME / "Documents")], str(target), [])
    window.transfers.add(done, "now")
    for _ in range(100):
        settle(100)
        if done.state not in ("queued", "running"):
            break
    if done.state != "succeeded":
        raise SystemExit(f"transfers: the first copy did not finish ({done.state}: {done.text})")
    running = job([str(HOME / "Videos" / "Boat trip.mkv")], str(target), ["--bw", "100"])
    window.transfers.add(running, "now")
    waiting = job([str(HOME / "Music")], str(target), [])
    window.transfers.add(waiting, "queue")
    tonight = datetime.datetime.now().replace(hour=21, minute=0, second=0, microsecond=0) + datetime.timedelta(days=1)
    rc.SCHEDULER.add({"id": "demo-scheduled", "name": saved,
                      "job": {"mode": "copy", "sources": [str(PICS)], "destination": str(target), "flags": []},
                      "schedule": {"kind": "daily", "date": tonight.isoformat(), "weekdays": [], "hours": 1},
                      "nextRun": tonight.timestamp()})
    window.show_transfers()
    transfers = window.transfers_window
    transfers.resize(720, 500)
    settle(5000)
    if running.state != "running" or not running.percent:
        raise SystemExit(f"transfers: no running transfer to show ({running.state} {running.percent}: {running.text})")
    save(grab(transfers), "transfers")
    for item in (waiting, running):
        window.transfers.cancel(item)
    for _ in range(100):
        settle(100)
        if not window.transfers.busy:
            break
    transfers.close()
    rc.SCHEDULER.remove("demo-scheduled")
    rc.SavedJobs.save([])
    rc.Recents.clear()


menus_and_settings()
deleting()
new_in_35()
new_in_36()
helper_tools()
print("done", flush=True)
